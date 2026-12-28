"""Claude agents as XMPP contacts, for one owner.

A Prosody component (claude.<the chat server's name>) beside it. Every agent
in the registry is a contact, <name>@claude.<name>.

- Presence is the status board: available = working, away = idle,
  extended away (xa) = closed; the status text is the session's last status line.
  Refreshed every POLL_SECONDS from the agent server (server/cmd/agent-server);
  while that is away, the contacts stay as they are.
- The owner writes in a session's chat -> the agent server types it into the
  session, and starts a closed one. yes / always / no presses its permission
  prompt when it is on one.
- The ticks of their messages: delivery receipt (XEP-0184) once it is typed into the
  session, read (XEP-0333 displayed) once Claude takes it in (a message
  queued behind a busy turn stays unread until the turn picks it up), then "typing" (XEP-0085) until the session goes idle.
- They change a message (XEP-0308) -> the agent server swaps it while it waits,
  or gives the session the new text in its place.
- A reaction on a permission prompt answers it. On any other message of a
  session it is passed on as a short note; for a closed session it waits for
  their next message, so that a thumbs-up does not start one.
- HTTP on :8080, without a password: only the agents' containers may reach it:
    POST /send          {"name", "text", "kind", "reply"}  from notify-send.sh
    POST /upload?name=&filename=  the file as the body, from notify-send.sh:
                        uploaded to the upload component (XEP-0363) and sent
                        as a link with an OOB element (XEP-0066), so clients
                        show it inline
    POST /retract       {"name", "id"}  take back a message a contact sent
    GET  /healthz
- GET /metrics on :8081, for Prometheus: numbers only.
"""

import asyncio
import base64
import hashlib
import io
import json
import logging
import os
import re
import time
from bisect import bisect_left
from collections import defaultdict
from urllib.parse import quote, unquote, urlsplit
from xml.etree import ElementTree as ET

import aiohttp
from aiohttp import web
from PIL import Image
from slixmpp import Iq, Presence
from slixmpp.componentxmpp import ComponentXMPP
from slixmpp.exceptions import IqError, IqTimeout
from slixmpp.plugins.xep_0054.stanza import VCardTemp
from slixmpp.plugins.xep_0153.stanza import VCardTempUpdate
from slixmpp.xmlstream import register_stanza_plugin
from slixmpp.xmlstream.handler import CoroutineCallback
from slixmpp.xmlstream.matcher import MatchXPath, StanzaPath

DOMAIN = os.environ["COMPONENT_JID"]
OWNER = os.environ["OWNER_JID"]
OWNER_NAME = os.environ["OWNER_NAME"]  # what the agents call them
STATE_FILE = os.environ.get("STATE_FILE", "/var/lib/prosody/bot-state.json")
# The agent server.
AGENT_URL = os.environ["AGENT_URL"].rstrip("/")
AGENT_TOKEN = os.environ.get("AGENT_TOKEN", "").strip()
# A message can wait 5 minutes for the queue of a usage limit and 6 for typing;
# starting an agent takes up to 5.
DELIVER_TIMEOUT = float(os.environ.get("DELIVER_TIMEOUT", "720"))
PRESS_TIMEOUT = float(os.environ.get("PRESS_TIMEOUT", "30"))
# How long a message waits for a server that is not there (it restarts).
AGENT_RETRY = float(os.environ.get("AGENT_RETRY", "60"))
AGENT_RETRY_EVERY = float(os.environ.get("AGENT_RETRY_EVERY", "3"))
UNREACHABLE = "the agent server can't be reached; nothing was done"
# What deliver, open and press give, next to 0.
UNKNOWN_AGENT, NO_PROMPT, REFUSED = 3, 4, 5
UNSURE = -100  # it may have arrived: never send it again without the owner
POLL = int(os.environ.get("POLL_SECONDS", "60"))
PREFIX = "[Respond with notify skill]"
ANSWERS = {"yes", "y", "ok", "always", "no", "n", *"123456789"}  # digits: an option of the "Resume this conversation?" dialog
# A reaction (XEP-0444) on a session's newest permission prompt answers it.
REACTIONS = {"👍": "yes", "❤": "always", "❤️": "always", "👎": "no"}
REACT_NS = "urn:xmpp:reactions:0"
CORRECT_NS = "urn:xmpp:message-correct:0"
# A reaction reaches the session this long after the last change to it, so
# that a slip can be taken back.
REACTION_DELAY = float(os.environ.get("REACTION_DELAY", "4"))
REPLY_NS = "urn:xmpp:reply:0"
FALLBACK_NS = "urn:xmpp:fallback:0"
SEND_AS_NS = "urn:merlot:send-as"  # mod_send_as, for replies on a notification
CLEAR_NS = "urn:merlot:clear-chat:0"  # mod_clear_chat.lua
QUOTE_MAX = 300  # characters of the message a reply is about
NUMBERS_KEPT = 200  # of the owner's messages per session that it can reply to
SAID_KEPT = 50  # messages per session kept to say what a reaction is about
MARKERS_NS = "urn:xmpp:chat-markers:0"
RECEIPTS_NS = "urn:xmpp:receipts"
CHATSTATES_NS = "http://jabber.org/protocol/chatstates"
# How often the bot asks whether undelivered-to-Claude messages were taken in,
# while any are waiting; and when it gives up on one.
SEEN_SECONDS = int(os.environ.get("SEEN_SECONDS", "5"))
PENDING_MAX_AGE = 24 * 3600
# End-to-end encrypted payloads the bot can't read: OMEMO (legacy and v2),
# OpenPGP (XEP-0373 and legacy XEP-0027). XEP-0380 tags any of them.
ENCRYPTED = ("{eu.siacs.conversations.axolotl}encrypted", "{urn:xmpp:omemo:2}encrypted",
             "{urn:xmpp:openpgp:0}openpgp", "{jabber:x:encrypted}x", "{urn:xmpp:eme:0}encryption")
ENCRYPTED_REPLY = ("🔒 That message was end-to-end encrypted (OMEMO), and I can't read it, "
                   "so it was not delivered. Turn encryption off for this chat (lock icon) "
                   "and send it again.")
# Notifications in the Dispatch app (the board server). Held for a moment: a message
# read at once on one device should not ring the others.
PUSH_URL = os.environ.get("PUSH_URL", "")
PUSH_DELAY = 3
# The Dispatch app makes its buttons from this line (app/lib/chat/client.dart).
PROMPT_HELP = "\n\nAnswer yes / always / no, or react 👍 / ❤️ / 👎."
PROMPT_HELP_ONCE = "\n\nAnswer yes / no, or react 👍 / 👎."
# The same in the words of the permission hook (hooks/dispatch-prompts.sh), which these replace.
# Not every prompt has an "always" option: only the hook knows.
HOOK_HELP = re.compile(r"\s*Reply yes(, always)? or no, or react [^\n]*$")
# Files from sessions go to Prosody's own upload component (it lets this
# component's host upload: http_file_share_access in prosody.cfg.lua). The
# PUT goes straight to Prosody's HTTP port in this container, with the public
# host name in Host so it reaches the component.
UPLOAD_JID = os.environ.get("UPLOAD_JID", "upload." + OWNER.partition("@")[2])
UPLOAD_NS = "urn:xmpp:http:upload:0"
PROSODY_HTTP = os.environ.get("PROSODY_HTTP", "http://127.0.0.1:5280")
UPLOAD_MAX = 50 * 1024 * 1024  # http_file_share_size_limit

# Each contact's picture: an emoji (Twemoji PNG), served as a vCard photo
# (XEP-0153) with its hash in every presence. Others get 🤖.
EMOJI = {
    "home": "🏠", "general": "🧭", "dashboards": "📈", "media": "🎬",
    "cooking": "🍽️", "workshop": "🪚", "music": "🎸",
}
# What each emoji sits on: a full colour away from the drawing's own colours.
BACKGROUND = {
    "🏠": "#2F6FDE", "🧭": "#0F766E", "📈": "#4338CA", "🎬": "#C2264B",
    "🍽️": "#C2410C", "🪚": "#2E7D46", "🎸": "#0E7490", "🤖": "#334155",
}
OTHER_BACKGROUND = "#475569"
# An agent for an app can have the app's own icon instead: ICON_DIR/<name>.png.
ICON_DIR = os.environ.get("ICON_DIR", "/icons")
TWEMOJI = "https://cdn.jsdelivr.net/gh/jdecked/twemoji@latest/assets/72x72/{}.png"
PS = "http://jabber.org/protocol/pubsub"
PS_EVENT = PS + "#event"
AV_DATA = "urn:xmpp:avatar:data"
AV_META = "urn:xmpp:avatar:metadata"
# The Dispatch app asks for the same two with this added. It once got a
# picture without a background there; now every app gets the same one.
PLAIN = "#plain"
OOB_NS = "jabber:x:oob"
AVATAR_DIR = os.path.join(os.path.dirname(STATE_FILE), "avatars")

log = logging.getLogger("bot")


class Metrics:
    """What Prometheus asks for (optional). Each
    series starts at 0: Prometheus sees no increase in a first value."""
    BUCKETS = (5, 10, 30, 60, 120, 300, 600, 1800, 3600, 10800)
    ANSWERS = ("yes", "always", "no", "other")

    def __init__(self):
        self.pickup = {}  # agent -> [count per bucket and above the last, sum]
        self.prompts = {}  # agent -> how many permission prompts
        self.answers = dict.fromkeys(self.ANSWERS, 0)
        self.answer = self.empty()

    def empty(self):
        return [[0] * (len(self.BUCKETS) + 1), 0.0]

    def know(self, agent):
        self.pickup.setdefault(agent, self.empty())
        self.prompts.setdefault(agent, 0)

    def observe(self, histogram, seconds):
        seconds = max(0.0, seconds)
        histogram[0][bisect_left(self.BUCKETS, seconds)] += 1
        histogram[1] += seconds

    def picked_up(self, agent, seconds):
        self.know(agent)
        self.observe(self.pickup[agent], seconds)

    def asked(self, agent):
        self.know(agent)
        self.prompts[agent] += 1

    def answered(self, answer, seconds):
        answer = {"y": "yes", "ok": "yes", "n": "no"}.get(answer, answer)
        self.answers[answer if answer in self.ANSWERS else "other"] += 1
        self.observe(self.answer, seconds)

    def histogram(self, name, labels, histogram):
        counts, total = histogram
        n = 0
        for le, count in zip((*self.BUCKETS, "+Inf"), counts):
            n += count
            yield f'{name}_bucket{{{labels}{"," if labels else ""}le="{le}"}} {n}'
        braces = f"{{{labels}}}" if labels else ""
        yield f"{name}_sum{braces} {total:.3f}"
        yield f"{name}_count{braces} {n}"

    def text(self):
        def label(agent):
            return 'agent="' + re.sub(r'[\\"\n]', "_", agent) + '"'
        out = ["# HELP chat_bot_pickup_seconds From the owner's message until the agent takes it in.",
               "# TYPE chat_bot_pickup_seconds histogram"]
        for agent, h in sorted(self.pickup.items()):
            out += self.histogram("chat_bot_pickup_seconds", label(agent), h)
        out += ["# HELP chat_bot_prompts_total Permission prompts sent to the owner.",
                "# TYPE chat_bot_prompts_total counter"]
        out += [f"chat_bot_prompts_total{{{label(a)}}} {n}" for a, n in sorted(self.prompts.items())]
        out += ["# HELP chat_bot_prompt_answers_total Permission prompts answered in the chat or on a notification.",
                "# TYPE chat_bot_prompt_answers_total counter"]
        out += [f'chat_bot_prompt_answers_total{{answer="{a}"}} {n}' for a, n in self.answers.items()]
        out += ["# HELP chat_bot_prompt_answer_seconds From a permission prompt until its answer there.",
                "# TYPE chat_bot_prompt_answer_seconds histogram"]
        out += self.histogram("chat_bot_prompt_answer_seconds", "", self.answer)
        return "\n".join(out) + "\n"


def on_colour(png, colour, size=192, scale=0.68):
    """Centres an emoji on a square of one colour. The app rounds it off."""
    img = Image.open(io.BytesIO(png)).convert("RGBA")
    side = int(size * scale)
    img = img.resize((side, side), Image.LANCZOS)
    out = Image.new("RGBA", (size, size), colour)
    out.alpha_composite(img, ((size - side) // 2, (size - side) // 2))
    return to_png(out)


def app_icon(png):
    """An app's own icon, filling the square: an empty margin is cut off and
    see-through corners get the colour found just inside the left edge."""
    img = Image.open(io.BytesIO(png)).convert("RGBA")
    if img.getextrema()[3][0] == 255:
        return png
    img = img.crop(img.getchannel("A").point(lambda a: 255 if a > 200 else 0).getbbox())
    r, g, b, _ = img.getpixel((img.width // 12, img.height // 2))
    out = Image.new("RGBA", img.size, (r, g, b, 255))
    out.alpha_composite(img)
    return to_png(out)


def to_png(img):
    buf = io.BytesIO()
    img.convert("RGB").save(buf, "PNG", optimize=True)
    return buf.getvalue()


def shorten(text, most=QUOTE_MAX):
    text = text.strip()
    return text if len(text) <= most else text[:most].rstrip() + "…"


def split_reply(xml, body):
    """(text, id, sender, quote) of a message that answers another (XEP-0461),
    else (body, None, None, ""). The quote is the part of the body for apps
    that don't know replies (XEP-0428, counted in code points, like Python)."""
    reply = xml.find(f"{{{REPLY_NS}}}reply")
    if reply is None or not reply.get("id"):
        return body, None, None, ""
    quote = ""
    for f in xml.findall(f"{{{FALLBACK_NS}}}fallback"):
        part = f.find(f"{{{FALLBACK_NS}}}body")
        if f.get("for") != REPLY_NS or part is None:
            continue
        try:
            start, end = int(part.get("start", "")), int(part.get("end", ""))
        except ValueError:
            continue
        if 0 <= start < end <= len(body):
            quote = "\n".join(re.sub(r"^> ?", "", line) for line in body[start:end].splitlines())
            body = body[:start] + body[end:]
        break
    return body.strip(), reply.get("id"), (reply.get("to") or "").split("/")[0], quote.strip()


def with_files(body, urls):
    """The text for the session. Dispatch sends one message with a text and
    any number of files, whose addresses are also lines of the body."""
    urls = [u for u in dict.fromkeys(urls) if u]
    if not urls:
        return body
    text = "\n".join(line for line in body.splitlines() if line.strip() not in urls).strip()
    if text:
        return "\n".join([text, *(f"(file: {u})" for u in urls)])
    if len(urls) == 1:
        return f"{OWNER_NAME} sent a file: {urls[0]}. Fetch it with curl, then check it."
    return "\n".join([f"{OWNER_NAME} sent {len(urls)} files. Fetch them with curl, then check them:", *urls])


def with_help(text):
    """A permission prompt with how to answer it, and only what it offers."""
    hook = HOOK_HELP.search(text)
    return HOOK_HELP.sub("", text) + (PROMPT_HELP if hook and hook[1] else PROMPT_HELP_ONCE)


def strip_html(text):
    """HTML (notify-send.sh --html) as plain text, with code marked the way Dispatch and
    other XMPP apps (XEP-0393) show it."""
    def block(m):
        lang = re.search(r'class="language-([\w+#.-]+)"', m[0])
        code = re.sub(r"<[^>]+>", "", m[1]).strip("\n")
        return f"\n```{lang[1] if lang else ''}\n{code}\n```\n"
    text = re.sub(r"\n?<pre[^>]*>(.*?)</pre>\n?", block, text, flags=re.S)
    text = re.sub(r"<code[^>]*>([^\n]*?)</code>", r"`\1`", text)
    text = re.sub(r"<br\s*/?>", "\n", text)
    text = re.sub(r"<[^>]+>", "", text)
    return text.replace("&lt;", "<").replace("&gt;", ">").replace("&quot;", '"').replace("&amp;", "&")


async def agent_get(path, timeout=20):
    """GETs JSON from the agent server. None when it gave none: then nothing is
    known, which is not the same as nothing being there."""
    try:
        async with aiohttp.ClientSession() as http:
            async with http.get(
                    f"{AGENT_URL}/v1/{path}", headers={"Authorization": f"Bearer {AGENT_TOKEN}"},
                    allow_redirects=False,
                    timeout=aiohttp.ClientTimeout(total=timeout, sock_connect=5)) as r:
                text = await r.text()
                if r.status == 200:
                    return json.loads(text)
                log.warning("agent server, %s: HTTP %s: %s", path, r.status, text.strip()[-200:])
    except (aiohttp.ClientError, asyncio.TimeoutError, ValueError) as e:
        log.warning("agent server, %s: %r", path, e)
    return None


async def agent_post(name, what, body, timeout):
    """POSTs to the agent server: (HTTP status, its text or result). Status 0:
    it was not reached, so nothing was done. UNSURE: it was, but gave no answer."""
    try:
        async with aiohttp.ClientSession() as http:
            async with http.post(
                    f"{AGENT_URL}/v1/agents/{quote(name, safe='')}/{what}", json=body,
                    headers={"Authorization": f"Bearer {AGENT_TOKEN}"}, allow_redirects=False,
                    timeout=aiohttp.ClientTimeout(total=timeout, sock_connect=5)) as r:
                text = (await r.text()).strip()
                if r.status == 200:
                    return 200, str(json.loads(text)["result"])
                if r.status == 404 and text == "404 page not found":
                    return 0, UNREACHABLE  # a server from before 0.8.0
                return r.status, text or f"HTTP {r.status}"
    except (aiohttp.ClientConnectorError, aiohttp.ConnectionTimeoutError) as e:
        log.warning("agent server, %s for %s: no connection: %s", what, name, e)
        return 0, UNREACHABLE
    except (aiohttp.ClientError, asyncio.TimeoutError, ValueError, KeyError, TypeError) as e:
        log.warning("agent server, %s for %s: no answer: %r", what, name, e)
        return UNSURE, "it is not known whether that worked"


class Bot(ComponentXMPP):
    def __init__(self):
        super().__init__(DOMAIN, os.environ["COMPONENT_SECRET"], "127.0.0.1", 5347)
        for p in ("xep_0030", "xep_0066", "xep_0172", "xep_0184", "xep_0199", "xep_0308"):
            self.register_plugin(p)
        # slixmpp's own receipts carry no 'from', which Prosody punishes by
        # dropping the component connection (and anything sent meanwhile,
        # like a reaction a second later): on_message sends them instead.
        self.plugin["xep_0184"].auto_ack = False
        # None: slixmpp leaves subscription requests to on_subscribe. False
        # would make it answer the owner's requests with "unsubscribed", which
        # turned the owner's contacts back to one-way ("from") and hid their status.
        self.roster.auto_authorize = None
        self.roster.auto_subscribe = False
        # slixmpp's own roster never learns that the owner is subscribed, so its
        # probe handler answers every probe (each time they log in) with
        # "unsubscribed", turning the contacts one-way again. This bot keeps
        # its own subscription state: drop slixmpp's presence bookkeeping.
        for event, handler in (
                ("presence_probe", self._handle_probe),
                ("presence_subscribe", self._handle_subscribe),
                ("presence_subscribed", self._handle_subscribed),
                ("presence_unsubscribe", self._handle_unsubscribe),
                ("presence_unsubscribed", self._handle_unsubscribed),
                ("roster_subscription_request", self._handle_new_subscription)):
            self.del_event_handler(event, handler)
        self.state = self.load_state()
        self.metrics = Metrics()
        self.presence = {}   # local part -> (show, status, nick, available)
        self.started = False
        self.avatars = {}    # emoji -> (png, sha1 hex)
        register_stanza_plugin(Iq, VCardTemp)
        register_stanza_plugin(Presence, VCardTempUpdate)
        self.register_handler(CoroutineCallback(
            "vcard", StanzaPath("iq@type=get/vcard_temp"), self.on_vcard))
        # Conversations only takes contact pictures from PEP (XEP-0084): a
        # metadata event, then it asks the contact for the data.
        self.register_handler(CoroutineCallback(
            "pep-avatar", MatchXPath(f"{{{self.default_ns}}}iq/{{{PS}}}pubsub"), self.on_pubsub))
        self.pep_sent = set()
        # slixmpp's "message" event needs a <body>; reactions have none.
        self.register_handler(CoroutineCallback(
            "reactions", MatchXPath(f"{{{self.default_ns}}}message/{{{REACT_NS}}}reactions"),
            self.on_reaction_message))
        self.register_handler(CoroutineCallback(
            "displayed", MatchXPath(f"{{{self.default_ns}}}message/{{{MARKERS_NS}}}displayed"),
            self.on_displayed))
        self.register_handler(CoroutineCallback(
            "cleared", MatchXPath(f"{{{self.default_ns}}}message/{{{CLEAR_NS}}}cleared"),
            self.on_cleared))
        # Encrypted messages often have no <body> either, so they never
        # reach on_message: catch them here and say so instead of dropping.
        # One handler for all messages, so a stanza with several markers
        # (OMEMO plus EME) gets one reply.
        self.register_handler(CoroutineCallback(
            "encrypted", MatchXPath(f"{{{self.default_ns}}}message"), self.on_encrypted))
        # the owner's messages to one agent are handled one at a time, in order of
        # arrival (asyncio.Lock is first come, first served). One lock per
        # agent: a slow one does not hold up the others.
        self.inbound = defaultdict(asyncio.Lock)
        self.resent = {}     # client full JID -> when it last got the resend
        self.typing = {}     # contact -> session it is "typing" for (XEP-0085)
        self.unread = {}  # name: {message id: its notification's task}
        self.reacting = {}   # (session, message id) -> task that will pass the reaction on
        self.add_event_handler("session_start", self.on_start)
        self.add_event_handler("message", self.on_message)
        self.add_event_handler("presence_probe", self.on_probe)
        self.add_event_handler("presence_available", self.on_owner_online)
        self.add_event_handler("presence_subscribe", self.on_subscribe)
        self.add_event_handler("presence_subscribed", self.on_subscribed)
        self.add_event_handler("presence_unsubscribed", self.on_unsubscribed)
        # Trial debugging: every IQ get a client sends a contact.
        self.register_handler(CoroutineCallback(
            "iq-log", StanzaPath("iq@type=get"), self.log_iq))

    async def log_iq(self, iq):
        if iq["from"].bare == OWNER:
            log.info("iq get %s -> %s: %s", iq["from"], iq["to"],
                     [c.tag for c in iq.xml])

    # ------------------------------------------------------------- state
    def load_state(self):
        try:
            with open(STATE_FILE) as f:
                state = json.load(f)
        except (OSError, ValueError):
            state = {"subscribed": [], "asked": []}
        # session -> the owner's messages delivered to it that it has not taken
        # in yet, oldest first: {id, to, contact, at, key, received (no
        # receipt owed), markable}
        state.setdefault("pending", {})
        # session -> the owner's last messages to it, by the number it was given
        # with each, so that it can say which one it answers: {next, kept:
        # [[number, id, start of the text]]}
        state.setdefault("numbers", {})
        state.setdefault("prompts", {})  # session -> id of its newest permission prompt
        state.setdefault("prompt_at", {})  # session -> when that was sent, until it is answered
        # session -> its last messages, oldest first: [id, start of the text,
        # whether it is a permission prompt]
        state.setdefault("said", {})
        # session -> reactions to pass on with the next message
        state.setdefault("held_reactions", {})
        return state

    def save_state(self):
        tmp = STATE_FILE + ".tmp"
        with open(tmp, "w") as f:
            json.dump(self.state, f)
        os.replace(tmp, STATE_FILE)

    def jid(self, name):
        return f"{name}@{DOMAIN}"

    # ------------------------------------------------------------- avatars
    def emoji(self, name):
        """The picture's key: "file:<name>" for an app icon, else an emoji."""
        name = name.lower()
        if os.path.isfile(os.path.join(ICON_DIR, os.path.basename(name) + ".png")):
            return "file:" + name
        return EMOJI.get(name, "🤖")

    async def load_avatar(self, emoji):
        if emoji in self.avatars:
            return
        if emoji.startswith("file:"):
            try:
                with open(os.path.join(ICON_DIR, emoji[5:] + ".png"), "rb") as f:
                    self.keep_avatar(emoji, app_icon(f.read()))
            except Exception as e:
                log.warning("icon %s: %r", emoji[5:], e)
            return
        code = "-".join(f"{ord(c):x}" for c in emoji if ord(c) != 0xFE0F)
        path = os.path.join(AVATAR_DIR, code + ".png")
        try:
            with open(path, "rb") as f:
                raw = f.read()
        except OSError:
            try:
                async with aiohttp.ClientSession() as http:
                    async with http.get(TWEMOJI.format(code), timeout=aiohttp.ClientTimeout(total=20)) as r:
                        r.raise_for_status()
                        raw = await r.read()
                os.makedirs(AVATAR_DIR, exist_ok=True)
                with open(path, "wb") as f:
                    f.write(raw)
            except Exception as e:
                log.warning("avatar %s: %s", emoji, e)
                return
        self.keep_avatar(emoji, on_colour(raw, BACKGROUND.get(emoji, OTHER_BACKGROUND)))

    def keep_avatar(self, emoji, png):
        self.avatars[emoji] = (png, hashlib.sha1(png).hexdigest())

    async def on_vcard(self, iq):
        name = iq["to"].user or ""
        log.info("vcard request for %s from %s", name, iq["from"])
        reply = iq.reply(clear=True)
        nick = self.presence.get(name, ("", "", name, False))[2]
        reply["vcard_temp"]["FN"] = nick
        reply["vcard_temp"]["NICKNAME"] = nick
        e = self.emoji(name)
        await self.load_avatar(e)
        if e in self.avatars:
            reply["vcard_temp"]["PHOTO"]["TYPE"] = "image/png"
            reply["vcard_temp"]["PHOTO"]["BINVAL"] = self.avatars[e][0]
        reply.send()

    def send_avatar_event(self, name, to=OWNER):
        avatar = self.avatars.get(self.emoji(name))
        if not avatar:
            return
        png, h = avatar
        msg = self.make_message(mto=to, mfrom=self.jid(name), mtype="headline")
        ev = ET.SubElement(msg.xml, f"{{{PS_EVENT}}}event")
        items = ET.SubElement(ev, f"{{{PS_EVENT}}}items", node=AV_META)
        item = ET.SubElement(items, f"{{{PS_EVENT}}}item", id=h)
        meta = ET.SubElement(item, f"{{{AV_META}}}metadata")
        ET.SubElement(meta, f"{{{AV_META}}}info", id=h, bytes=str(len(png)), type="image/png")
        msg.send()
        self.pep_sent.add(name)

    async def on_pubsub(self, iq):
        if iq["type"] != "get":
            return
        name = iq["to"].user or ""
        items = iq.xml.find(f"{{{PS}}}pubsub/{{{PS}}}items")
        node = items.get("node") if items is not None else ""
        log.info("pubsub %s for %s from %s", node, name, iq["from"])
        e = self.emoji(name)
        await self.load_avatar(e)
        kind = node.removesuffix(PLAIN)
        if kind not in (AV_DATA, AV_META) or e not in self.avatars:
            iq.reply(clear=True).error().set_payload(
                ET.fromstring('<error xmlns="jabber:client" type="cancel"><item-not-found '
                              'xmlns="urn:ietf:params:xml:ns:xmpp-stanzas"/></error>'))
            return
        png, h = self.avatars[e]
        reply = iq.reply(clear=True)
        ps = ET.SubElement(reply.xml, f"{{{PS}}}pubsub")
        its = ET.SubElement(ps, f"{{{PS}}}items", node=node)
        item = ET.SubElement(its, f"{{{PS}}}item", id=h)
        if kind == AV_DATA:
            ET.SubElement(item, f"{{{AV_DATA}}}data").text = base64.b64encode(png).decode()
        else:
            meta = ET.SubElement(item, f"{{{AV_META}}}metadata")
            ET.SubElement(meta, f"{{{AV_META}}}info", id=h, bytes=str(len(png)), type="image/png")
        reply.send()

    # ------------------------------------------------------------- presence
    def send_pres(self, name):
        show, status, nick, available = self.presence.get(name, ("", "", name, False))
        if available:
            pres = self.make_presence(pto=OWNER, pfrom=self.jid(name), pshow=show or None,
                                      pstatus=status or None, pnick=nick)
        else:
            pres = self.make_presence(pto=OWNER, pfrom=self.jid(name), ptype="unavailable",
                                      pstatus=status or None)
        avatar = self.avatars.get(self.emoji(name))
        pres["vcard_temp_update"]["photo"] = avatar[1] if avatar else ""
        pres.send()

    def title(self, name):
        """The contact's display name: the board's title, else the name."""
        for s in (getattr(self, "board", None) or {}).get("sessions", []):
            if s["name"] == name:
                return s["title"]
        return self.presence.get(name, ("", "", name, False))[2]

    def ensure_contact(self, name, nick):
        """Asks the owner once to add the contact (they accept it in their client)."""
        if name in self.state["subscribed"] or name in self.state["asked"]:
            return
        self.send_presence(pto=OWNER, pfrom=self.jid(name), ptype="subscribe", pnick=nick)
        self.state["asked"].append(name)
        self.save_state()

    def set_pres(self, name, show, status, nick, available):
        new = (show, status, nick, available)
        if self.emoji(name) not in self.avatars:
            self.presence.pop(name, None)  # resend once the picture is in
        self.ensure_contact(name, nick)
        if self.presence.get(name) != new:
            self.presence[name] = new
            self.send_pres(name)
        if name not in self.pep_sent:
            self.send_avatar_event(name)

    def on_probe(self, pres):
        name = pres["to"].user
        if name and pres["from"].bare == OWNER:
            self.send_pres(name)
            self.send_avatar_event(name)

    def on_owner_online(self, pres):
        """One of the owner's clients came online: give it every contact's
        presence and picture event (headline events are not stored for
        offline clients, so one sent earlier never reached it)."""
        if pres["from"].bare != OWNER:
            return
        # His presence reaches every contact, so this fires once per contact:
        # resend once per client per minute.
        full, now = str(pres["from"]), time.time()
        if now - self.resent.get(full, 0) < 60:
            return
        self.resent[full] = now
        log.info("%s online: resending presence and pictures", pres["from"])
        for name in list(self.presence):
            self.send_pres(name)
            self.send_avatar_event(name, to=pres["from"])

    def on_subscribe(self, pres):
        name = pres["to"].user
        if not name or pres["from"].bare != OWNER:
            return
        self.send_presence(pto=OWNER, pfrom=self.jid(name), ptype="subscribed")
        if name not in self.state["subscribed"]:
            # Ask back, so the subscription goes both ways.
            self.send_presence(pto=OWNER, pfrom=self.jid(name), ptype="subscribe",
                               pnick=self.title(name))
        self.send_pres(name)

    def on_subscribed(self, pres):
        name = pres["to"].user
        if name and pres["from"].bare == OWNER and name not in self.state["subscribed"]:
            self.state["subscribed"].append(name)
            self.save_state()
            self.send_pres(name)

    def on_unsubscribed(self, pres):
        name = pres["to"].user
        if name and pres["from"].bare == OWNER:
            for k in ("subscribed", "asked"):
                if name in self.state[k]:
                    self.state[k].remove(name)
            self.save_state()

    async def poll(self):
        while True:
            try:
                await self.refresh()
            except Exception:  # keep polling whatever happens
                log.exception("refresh failed")
            await asyncio.sleep(POLL)

    async def refresh(self):
        board = await agent_get("board")
        if board is None:
            return  # not known: everybody stays as they were
        self.board = board
        for name in [s["name"] for s in board["sessions"]]:
            await self.load_avatar(self.emoji(name))
        for s in board["sessions"]:
            self.metrics.know(s["name"])
            if s["state"] == "working":
                show, line = "", "working"
            elif s["state"] == "idle":
                show, line = "away", f"idle {s['idle']}"
            elif s["state"] == "background":
                show, line = "away", f"background work, idle {s['idle']}"
            else:
                # Closed shows as "not available" (xa), not offline: some apps
                # only loads a contact's picture from an available presence.
                show, line = "xa", f"closed {s['idle']}" if s.get("idle") else "closed"
            status = line + (f" · {s['status']}" if s.get("status") else "")
            self.set_pres(s["name"], show, status, s["title"], True)
        states = {s["name"]: s["state"] for s in board["sessions"]}
        for contact, target in list(self.typing.items()):
            if states.get(target) != "working":
                self.chat_state(contact, "active")
                self.typing.pop(contact, None)

    async def on_displayed(self, msg):
        """A read marker."""
        if msg["from"].bare == OWNER:
            self.read(msg["to"].user, msg.xml.find(f"{{{MARKERS_NS}}}displayed").get("id"))

    # ------------------------------------------------------------- messages
    def number(self, name, msg_id, text):
        """The number a session knows this message of the owner's by."""
        n = self.state["numbers"].setdefault(name, {"next": 1, "kept": []})
        number = n["next"]
        n["next"] += 1
        n["kept"] = [*n["kept"], [number, msg_id, shorten(text)]][-NUMBERS_KEPT:]
        self.save_state()
        return number

    def say(self, name, text, prompt=False, reply=None):
        """reply: the number of the message of the owner's this answers."""
        about = next((k for k in self.state["numbers"].get(name, {}).get("kept", []) if k[0] == reply and k[2]), None)
        quote = "".join(f"> {line}\n" for line in about[2].splitlines()) if about else ""
        msg = self.make_message(mto=OWNER, mfrom=self.jid(name), mbody=quote + text, mtype="chat")
        msg["id"] = self.new_id()
        if about:
            ET.SubElement(msg.xml, f"{{{REPLY_NS}}}reply", {"to": OWNER, "id": about[1]})
            mark = ET.SubElement(msg.xml, f"{{{FALLBACK_NS}}}fallback", {"for": REPLY_NS})
            ET.SubElement(mark, f"{{{FALLBACK_NS}}}body", {"start": "0", "end": str(len(quote))})
        msg.send()
        self.notify(name, msg["id"], text.removesuffix(PROMPT_HELP).removesuffix(PROMPT_HELP_ONCE), "prompt" if prompt else "message")
        if name in self.typing:  # a message ends "typing" in the client: still at it
            self.chat_state(name, "composing")
        return msg["id"]

    def say_file(self, name, url):
        """A file link with an OOB element: the body is the URL alone, which
        is what Conversations and others need to show it inline."""
        msg = self.make_message(mto=OWNER, mfrom=self.jid(name), mbody=url, mtype="chat")
        msg["id"] = self.new_id()
        msg["oob"]["url"] = url
        msg.send()
        self.notify(name, msg["id"], "Sent a file: " + unquote(urlsplit(url).path.rsplit("/", 1)[-1]))
        if name in self.typing:
            self.chat_state(name, "composing")
        return msg["id"]

    # -------------------------------------------------------- notifications
    def notify(self, name, msg_id, text, kind="message"):
        if not PUSH_URL:
            return
        text = re.sub(r"^```.*\n?", "", text, flags=re.M).strip()
        note = {"kind": kind, "session": name, "id": msg_id, "title": self.title(name), "body": text}
        unread = self.unread.setdefault(name, {})
        unread[msg_id] = asyncio.ensure_future(self.push(note, PUSH_DELAY))
        while len(unread) > 50:
            unread.pop(next(iter(unread)))

    async def push(self, note, delay=0):
        await asyncio.sleep(delay)
        try:
            async with aiohttp.ClientSession(timeout=aiohttp.ClientTimeout(total=10)) as http:
                async with http.post(PUSH_URL, json=note) as r:
                    if r.status != 202:
                        log.warning("push for %s: HTTP %s", note["session"], r.status)
        except (aiohttp.ClientError, asyncio.TimeoutError) as e:
            log.warning("push for %s failed: %r", note["session"], e)

    def read(self, name, upto=None):
        """The owner has read this chat, up to a message or all of it: what was
        still held is not sent, and what was is taken off their devices."""
        unread = self.unread.get(name)
        if not unread or (upto and upto not in unread):
            return
        sent = False
        for msg_id in list(unread):
            task = unread.pop(msg_id)
            sent = sent or task.done()
            task.cancel()
            if msg_id == upto:
                break
        if unread:
            return  # newer ones stay, and the older with them
        self.unread.pop(name)
        if sent:
            asyncio.ensure_future(self.push({"kind": "clear", "session": name}))

    async def upload(self, name, filename, data, ctype):
        """Asks the upload component for a slot (XEP-0363), PUTs the file
        and returns its public GET URL."""
        iq = self.make_iq_get(ito=UPLOAD_JID, ifrom=self.jid(name))
        ET.SubElement(iq.xml, f"{{{UPLOAD_NS}}}request",
                      {"filename": filename, "size": str(len(data)), "content-type": ctype})
        res = await iq.send(timeout=30)
        slot = res.xml.find(f"{{{UPLOAD_NS}}}slot")
        get_url = slot.find(f"{{{UPLOAD_NS}}}get").get("url")
        put = slot.find(f"{{{UPLOAD_NS}}}put")
        headers = {h.get("name"): h.text for h in put.findall(f"{{{UPLOAD_NS}}}header")}
        url = urlsplit(put.get("url"))
        headers.update({"Host": url.netloc, "Content-Type": ctype})
        target = PROSODY_HTTP + url.path + (f"?{url.query}" if url.query else "")
        async with aiohttp.ClientSession() as http:
            async with http.put(target, data=data, headers=headers,
                                timeout=aiohttp.ClientTimeout(total=300)) as r:
                if r.status >= 300:
                    raise RuntimeError(f"PUT {r.status}: {(await r.text())[:200]}")
        return get_url

    # ------------------------------------------------------------- ticks
    def marker(self, name, to, tag, ns, msg_id):
        """A receipt (XEP-0184 received) or chat marker (XEP-0333 displayed)
        from contact <name> for the owner's message <msg_id>. Type chat, so it
        reaches their other clients when the one that sent it is gone, and
        stored for those offline."""
        msg = self.make_message(mto=to, mfrom=self.jid(name), mtype="chat")
        ET.SubElement(msg.xml, f"{{{ns}}}{tag}", id=msg_id)
        ET.SubElement(msg.xml, "{urn:xmpp:hints}store")
        msg.send()

    def chat_state(self, name, state):
        msg = self.make_message(mto=OWNER, mfrom=self.jid(name), mtype="chat")
        ET.SubElement(msg.xml, f"{{{CHATSTATES_NS}}}{state}")
        ET.SubElement(msg.xml, "{urn:xmpp:hints}no-store")
        msg.send()

    @staticmethod
    def match_key(text):
        """What to look for in the session's transcript: the start of their
        message, whitespace squeezed (newlines are typed as spaces)."""
        return re.sub(r"\s+", " ", text).strip()[:150]

    def track(self, target, contact, msg, body, received, at):
        if not msg["id"]:
            return
        self.state["pending"].setdefault(target, []).append({
            "id": msg["id"], "to": str(msg["from"]), "contact": contact, "at": int(at),
            "key": self.match_key(body), "received": received,
            "markable": msg.xml.find(f"{{{MARKERS_NS}}}markable") is not None,
        })
        self.save_state()

    def mark_seen(self, target, upto):
        """Messages pending[target][0:upto] were taken in: receipts for those
        without one, one displayed marker (it covers the ones before it) per
        chat, and "typing" until the session goes idle."""
        done, rest = self.state["pending"][target][:upto], self.state["pending"][target][upto:]
        last = {}
        for p in done:
            self.metrics.picked_up(target, time.time() - p["at"])
            if not p["received"]:
                self.marker(p["contact"], p["to"], "received", RECEIPTS_NS, p["id"])
            if p["markable"]:
                last[p["contact"]] = p
        for contact, p in last.items():
            self.marker(contact, p["to"], "displayed", MARKERS_NS, p["id"])
        for contact in {p["contact"] for p in done}:
            if contact not in self.typing:
                self.typing[contact] = target
                self.chat_state(contact, "composing")
        if rest:
            self.state["pending"][target] = rest
        else:
            self.state["pending"].pop(target, None)
        self.save_state()
        log.info("%s took in %d message(s); %d still waiting", target, len(done), len(rest))

    async def watch_seen(self):
        while True:
            await asyncio.sleep(SEEN_SECONDS)
            try:
                await self.check_seen()
            except Exception:
                log.exception("seen check failed")

    async def check_seen(self):
        now = time.time()
        states = {s["name"]: s["state"] for s in (getattr(self, "board", None) or {}).get("sessions", [])}
        for target in list(self.state["pending"]):
            pending = [p for p in self.state["pending"][target] if now - p["at"] < PENDING_MAX_AGE]
            if not pending:
                self.state["pending"].pop(target, None)
                self.save_state()
                continue
            self.state["pending"][target] = pending
            # A margin before the first one: Claude may log a prompt before
            # the bot stamped it (clock skew between the pods).
            seen = await agent_get(f"agents/{quote(target, safe='')}/seen?since={pending[0]['at'] - 30}")
            if seen is None:
                continue  # not known: asked again in SEEN_SECONDS
            prompts = [re.sub(r"\s+", " ", x) for x in seen["prompts"]]
            # Claude takes queued messages in the order they came, so the
            # newest one found covers those before it.
            upto = 0
            for i, p in enumerate(pending):
                if any(p["key"] in x for x in prompts):
                    upto = i + 1
            # Idle (board, up to a poll old) with a message there for a
            # while: it went through in a form the match missed.
            if upto < len(pending) and states.get(target) == "idle":
                upto = max(upto, sum(1 for p in pending if now - p["at"] > 2 * POLL + 30))
            if upto:
                self.mark_seen(target, upto)

    def react(self, name, msg_id, emoji):
        msg = self.make_message(mto=OWNER, mfrom=self.jid(name), mtype="chat")
        msg["id"] = self.new_id()
        r = ET.SubElement(msg.xml, f"{{{REACT_NS}}}reactions", id=msg_id)
        ET.SubElement(r, f"{{{REACT_NS}}}reaction").text = emoji
        ET.SubElement(msg.xml, "{urn:xmpp:hints}store")
        msg.send()

    async def on_reaction_message(self, msg):
        if msg["from"].bare != OWNER or msg["body"]:
            return  # with a body (fallback text) it comes through on_message
        await self.on_reaction(msg["to"].user, msg.xml.find(f"{{{REACT_NS}}}reactions"))

    async def on_cleared(self, msg):
        """The owner cleared this chat (clear-chat.lua): forget what was in it. The
        numbers and ids stay, for answers still to come and an open prompt."""
        if msg["from"].bare != OWNER:
            return
        name = msg["to"].user
        for kept in self.state["numbers"].get(name, {}).get("kept", []):
            kept[2] = ""
        for said in self.state["said"].get(name, []):
            said[1] = ""
        self.save_state()

    def remember(self, name, msg_id, text, prompt=False):
        said = self.state["said"].setdefault(name, [])
        said.append([msg_id, re.sub(r"\s+", " ", text).strip()[:200], prompt])
        del said[:-SAID_KEPT]
        if prompt:
            self.state["prompts"][name] = msg_id
            self.state["prompt_at"][name] = time.time()
            self.metrics.asked(name)
        self.save_state()

    async def on_reaction(self, name, el):
        target = el.get("id")
        emojis = [x.text.strip() for x in el.findall(f"{{{REACT_NS}}}reaction") if (x.text or "").strip()]
        if not name or not target:
            return
        said = next((x for x in self.state["said"].get(name, []) if x[0] == target), None)
        newest = self.state["prompts"].get(name) == target
        if not newest and not (said and said[2]):
            self.pass_on(name, target, emojis, said[1] if said else "")
            return
        answer = REACTIONS.get(emojis[-1]) if emojis else None
        if not answer:
            return  # removed, or not an answer
        if not newest:
            # Never passed on: the session could take it for a yes to
            # something else.
            self.say(name, "Not answered: that prompt is no longer open.")
            return
        await self.answer_prompt(name, target, answer)

    def prompt_answered(self, name, answer):
        """Counts it, once. Not known here: one that is answered in the terminal."""
        at = self.state["prompt_at"].pop(name, None)
        if at is not None:
            self.metrics.answered(answer, time.time() - at)
            self.save_state()

    async def answer_prompt(self, name, target, answer):
        rc, out = await self.press(name, answer)
        log.info("%s to the %s prompt: %s", answer, name, out)
        if rc == 0:
            self.react(name, target, "👌")
            self.state["prompts"].pop(name, None)
            self.save_state()
            self.prompt_answered(name, answer)
        else:
            self.say(name, f"Not answered: {out}")
        return rc == 0

    async def http_answer(self, request):
        """POST /answer {"session", "id", "answer"}, from a notification's
        buttons (the board server). Only for the prompt it was shown for.
        With "text" instead of "answer": a reply typed on a notification."""
        d = await request.json()
        if "text" in d:
            return await self.http_reply(d)
        name, target, answer = d.get("session"), d.get("id"), d.get("answer")
        if not name or not target or answer not in ("yes", "always", "no"):
            return web.json_response({"ok": False, "error": "session, id and answer"}, status=400)
        if self.state["prompts"].get(name) != target:
            self.say(name, "Not answered: that prompt is no longer open.")
            return web.json_response({"ok": False, "error": "no longer open"}, status=409)
        self.read(name)
        ok = await self.answer_prompt(name, target, answer)
        return web.json_response({"ok": ok}, status=200 if ok else 409)

    async def http_reply(self, d):
        """Goes into the chat as a message of the owner's own (send-as.lua), and
        from there to the session like the others."""
        name, text = d.get("session"), str(d.get("text") or "").strip()
        if not text or name not in self.state["subscribed"] + self.state["asked"]:
            return web.json_response({"ok": False, "error": "a known session and text"}, status=400)
        iq = self.make_iq_set(ito=OWNER.partition("@")[2], ifrom=self.jid(name))
        send = ET.SubElement(iq.xml, f"{{{SEND_AS_NS}}}send")
        msg = ET.SubElement(send, "{jabber:client}message", {"to": self.jid(name), "type": "chat", "id": self.new_id()})
        ET.SubElement(msg, "{jabber:client}body").text = text
        ET.SubElement(msg, f"{{{RECEIPTS_NS}}}request")
        ET.SubElement(msg, "{urn:xmpp:chat-markers:0}markable")
        try:
            await iq.send(timeout=10)
        except (IqError, IqTimeout) as e:
            log.warning("reply to %s not sent: %r", name, e)
            return web.json_response({"ok": False, "error": "not sent"}, status=502)
        return web.json_response({"ok": True})

    def pass_on(self, name, target, emojis, text):
        """Passes a reaction on after REACTION_DELAY; a newer one on the same
        message, or taking it away, replaces it."""
        old = self.reacting.pop((name, target), None)
        if old:
            old.cancel()
        self.unhold(name, target)
        if emojis:
            self.reacting[(name, target)] = asyncio.ensure_future(
                self.deliver_reaction(name, target, " ".join(emojis), text))

    def unhold(self, name, target):
        held = self.state["held_reactions"].get(name, [])
        kept = [h for h in held if h[0] != target]
        if len(kept) != len(held):
            self.state["held_reactions"][name] = kept
            self.save_state()

    @staticmethod
    def reaction_note(emojis, text):
        about = f'your message "{text}"' if text else "an older message of yours"
        return f"{OWNER_NAME} reacted {emojis} to {about}"

    async def deliver_reaction(self, name, target, emojis, text):
        await asyncio.sleep(REACTION_DELAY)
        # From here on it is on its way, and no longer to be cancelled.
        self.reacting.pop((name, target), None)
        note = self.reaction_note(emojis, text)
        states = {s["name"]: s["state"] for s in (getattr(self, "board", None) or {}).get("sessions", [])}
        async with self.inbound[name]:
            if states.get(name) not in ("working", "idle", "background"):
                self.state["held_reactions"].setdefault(name, []).append([target, note])
                self.save_state()
                log.info("reaction %s for %s held: it is closed", emojis, name)
                return
            # Without the text it could be about anything, an old permission
            # prompt too: then it is no go-ahead.
            meaning = ("If that answers a question of yours, act on it. Otherwise just take note: "
                       "a reaction needs no reply." if text else "Just take note of it.")
            rc, out = await self.deliver(name, f"{PREFIX} [{note}. {meaning}]")
        log.info("reaction %s -> %s: %s", emojis, name, out.splitlines()[-1] if out else rc)
        if rc == UNSURE:
            self.say(name, f"Your reaction {emojis}: {out}")
        elif not out.startswith(("→", "⏸")):
            self.say(name, f"Reaction not delivered: {out or rc}")

    @staticmethod
    def is_encrypted(msg):
        return any(msg.xml.find(path) is not None for path in ENCRYPTED)

    async def on_encrypted(self, msg):
        if not self.is_encrypted(msg):
            return
        if msg["type"] not in ("chat", "normal") or msg["from"].bare != OWNER:
            return
        for ns in ("eu.siacs.conversations.axolotl", "urn:xmpp:omemo:2"):
            el = msg.xml.find(f"{{{ns}}}encrypted")
            if el is not None and el.find(f"{{{ns}}}payload") is None and not msg["body"]:
                return  # OMEMO key transport (session setup): nothing was written
        log.info("encrypted message to %s from %s: not delivered", msg["to"], msg["from"])
        self.send_message(mto=OWNER, mfrom=msg["to"], mtype="chat", mbody=ENCRYPTED_REPLY)

    async def deliver(self, name, text):
        """(0, line for the owner), where "→" means the agent has it and "⏸" that it
        waits; or UNKNOWN_AGENT, REFUSED or UNSURE and why."""
        return await self.hand_over(name, "messages", text)

    async def open(self, name, text):
        """The same for an agent that is not registered: starts it with text."""
        return await self.hand_over(name, "open", text)

    @staticmethod
    async def hand_over(name, what, text):
        until = time.monotonic() + AGENT_RETRY
        while True:
            status, out = await agent_post(name, what, {"text": text}, DELIVER_TIMEOUT)
            # Only when nothing was done: a second try could type it twice.
            if status != 0 or time.monotonic() >= until:
                break
            await asyncio.sleep(AGENT_RETRY_EVERY)
        if status == 200:
            return 0, out
        if status == 404:
            return UNKNOWN_AGENT, out
        if status == UNSURE or (status >= 500 and status != 503):
            return UNSURE, f"It is not known whether {name} got this; look before you send it again."
        return REFUSED, out

    @staticmethod
    async def press(name, answer):
        """(0, what was pressed), or why not: NO_PROMPT when there was nothing
        to answer, so that it can be a message; else it must not become one."""
        status, out = await agent_post(name, "answer", {"answer": answer}, PRESS_TIMEOUT)
        if status == 200:
            return 0, f"pressed {out}"
        # 404: it left the registry, and a message opens it again. A 409 is also
        # for something half-typed in the input box.
        if status == 404 or status == 409 and ("not on a permission prompt" in out or "already closed" in out):
            return NO_PROMPT, out
        return REFUSED, out

    async def on_message(self, msg):
        if msg["type"] not in ("chat", "normal") or msg["from"].bare != OWNER:
            return
        async with self.inbound[msg["to"].user]:
            await self.handle_message(msg)

    async def handle_message(self, msg):
        if self.is_encrypted(msg):
            return  # on_encrypted answers it; the body is only fallback text
        # The receipt waits for the session to have the message (below).
        wants_receipt = bool(msg["request_receipt"] and msg["id"])
        name = msg["to"].user
        self.read(name)
        reaction = msg.xml.find(f"{{{REACT_NS}}}reactions")
        if reaction is not None:
            await self.on_reaction(name, reaction)
            return
        body, reply_id, reply_to, quote = split_reply(msg.xml, msg["body"] or "")
        body = with_files(body.strip(), [
            (x.findtext(f"{{{OOB_NS}}}url") or "").strip() for x in msg.xml.findall(f"{{{OOB_NS}}}x")])
        if not body:
            return  # chat states, receipts
        if not name:
            self.send_message(mto=OWNER, mfrom=DOMAIN, mtype="chat",
                              mbody="Write to an agent's contact (home@, stitches@, …).")
            return
        about = ""
        if reply_id:
            whose = "their own message" if reply_to == OWNER else "your message"
            about = f"[In reply to {whose}: \"{shorten(quote)}\"] " if quote else f"[In reply to an older message ({whose}).] "
        replaces = msg.xml.find(f"{{{CORRECT_NS}}}replace")
        if replaces is not None:
            await self.on_edit(name, replaces.get("id"), body, about)
            return
        target, text = name, f"{PREFIX} {about}{body}"
        answer = body.lower().strip(" .!")
        # A "yes" that answers another message is not for the prompt.
        for_prompt = not reply_id or reply_id == self.state["prompts"].get(name)
        if target == name and answer in ANSWERS and for_prompt:
            rc, out = await self.press(name, answer)
            if rc == 0:
                self.prompt_answered(name, answer)
                if wants_receipt:
                    self.marker(name, msg["from"], "received", RECEIPTS_NS, msg["id"])
                self.say(name, f"✓ {out}")
                return
            if rc == REFUSED:
                self.say(name, f"Not answered: {out}")
                return
        if target == name and msg["id"]:
            text = text.replace(PREFIX, f"{PREFIX} [#{self.number(name, msg['id'], body)}]", 1)
        held = self.state["held_reactions"].pop(target, [])
        if held:
            text += "\n[Before this: " + "; ".join(h[1] for h in held) + ".]"
            self.save_state()
        # Stamped before deliver: it types the message, then waits a few
        # seconds (login and usage-limit checks) while Claude may take it in.
        at = time.time()
        rc, out = await self.deliver(target, text)
        if rc == UNKNOWN_AGENT:  # registry entry gone (done): start it again
            rc, out = await self.open(target, text)
        log.info("%s -> %s: %s", name, target, out.splitlines()[-1] if out else rc)
        if rc == UNSURE:
            self.say(name, out)
        elif out.startswith("→"):  # in the session: delivered, unread until it takes it in
            if wants_receipt:
                self.marker(name, msg["from"], "received", RECEIPTS_NS, msg["id"])
            self.track(target, name, msg, body, received=True, at=at)
        elif out.startswith("⏸"):  # held for Claude's usage limit
            # Not in the session yet: no receipt, both ticks once it is read.
            self.track(target, name, msg, body, received=not wants_receipt, at=at)
            self.say(name, out.splitlines()[0])
        else:
            self.say(name, f"Not delivered: {out or rc}")

    async def on_edit(self, name, target, body, about):
        """The new text (XEP-0308) of a message of the owner's to an agent. The
        agent server knows whether the agent can still do something with it."""
        kept = next((k for k in self.state["numbers"].get(name, {}).get("kept", []) if k[1] == target), None)
        if kept is None:
            self.say(name, "Not changed: that message can't be changed any more.")
            return
        waiting = next((p for p in self.state["pending"].get(name, []) if p["id"] == target), None)
        mark = f"{PREFIX} [#{kept[0]}]"
        status, out = await agent_post(
            name, "edit", {"mark": mark, "text": f"{mark} {about}{body}", "unread": waiting is not None}, DELIVER_TIMEOUT)
        log.info("edit of #%s -> %s: %s", kept[0], name, out.splitlines()[-1] if out else status)
        if status == UNSURE or (status >= 500 and status != 503):
            self.say(name, f"It is not known whether {name} got the new text; look before you change it again.")
        elif status != 200 or not out.startswith(("✎", "→", "⏸")):
            self.say(name, f"Not changed: {out or status}")
        else:
            kept[2] = shorten(body)
            if waiting:  # it is read once the new text is
                waiting["key"] = self.match_key(body)
            self.save_state()
            if out.startswith("⏸"):
                self.say(name, out.splitlines()[0])

    # ------------------------------------------------------------- HTTP
    async def http_send(self, request):
        d = await request.json()
        name = d.get("name") or "general"
        text = d.get("text") or ""
        if d.get("html"):
            text = strip_html(text)
        if d.get("kind") == "permission":
            text = with_help(text)
        if not text:
            return web.json_response({"ok": False, "error": "no text"}, status=400)
        await self.contact_ready(name)
        prompt = d.get("kind") == "permission"
        reply = d.get("reply")
        msg_id = self.say(name, text, prompt, int(reply) if str(reply or "").isdigit() else None)
        self.remember(name, msg_id, text, prompt)
        return web.json_response({"ok": True})

    async def contact_ready(self, name):
        if name not in self.state["subscribed"] and name not in self.state["asked"]:
            # A new session's first message usually beats the next board poll.
            # Some apps name a contact only from the subscription request's
            # nick, so ask with the session's title, not the bare name.
            try:
                await self.refresh()
            except Exception:
                log.exception("refresh before first contact failed")
        self.ensure_contact(name, self.title(name))

    async def http_upload(self, request):
        """POST /upload?name=&filename= with the file as the body."""
        name = request.query.get("name") or "general"
        filename = os.path.basename(request.query.get("filename") or "file")
        filename = re.sub(r"[^\w.+-]", "_", filename) or "file"
        ctype = request.content_type or "application/octet-stream"
        data = await request.read()
        if not data:
            return web.json_response({"ok": False, "error": "empty body"}, status=400)
        await self.contact_ready(name)
        try:
            url = await self.upload(name, filename, data, ctype)
        except Exception as e:
            log.exception("upload of %s for %s failed", filename, name)
            return web.json_response({"ok": False, "error": str(e)}, status=502)
        self.remember(name, self.say_file(name, url), f"the file {filename}")
        return web.json_response({"ok": True, "url": url})

    async def http_retract(self, request):
        """Takes back a message a contact sent (XEP-0424): {"name", "id"}."""
        d = await request.json()
        if not d.get("name") or not d.get("id"):
            return web.json_response({"ok": False, "error": "name and id"}, status=400)
        self.retract(d["name"], d["id"])
        return web.json_response({"ok": True})

    def retract(self, name, msg_id):
        """XEP-0424. The body is fallback text for clients without retraction
        (an empty fallback element marks all of it, so the ones that do
        support it hide it). Archived, so a client that was offline still
        removes the message when it catches up."""
        msg = self.make_message(mto=OWNER, mfrom=self.jid(name), mtype="chat",
                                mbody="(retracted a message)")
        msg["id"] = self.new_id()
        ET.SubElement(msg.xml, "{urn:xmpp:message-retract:1}retract", id=msg_id)
        ET.SubElement(msg.xml, "{urn:xmpp:fallback:0}fallback", {"for": "urn:xmpp:message-retract:1"})
        ET.SubElement(msg.xml, "{urn:xmpp:hints}store")
        msg.send()

    async def on_start(self, _):
        if self.started:  # reconnects fire this again
            for name in self.presence:
                self.send_pres(name)
            return
        self.started = True
        app = web.Application(client_max_size=UPLOAD_MAX + 1024 * 1024)
        app.router.add_post("/send", self.http_send)
        app.router.add_post("/upload", self.http_upload)
        app.router.add_post("/retract", self.http_retract)
        app.router.add_post("/answer", self.http_answer)
        app.router.add_get("/healthz", lambda _: web.Response(text="ok"))
        runner = web.AppRunner(app)
        await runner.setup()
        await web.TCPSite(runner, "0.0.0.0", 8080).start()
        # On a port of its own: Prometheus must not reach /send and /answer.
        numbers = web.Application()
        numbers.router.add_get("/metrics", lambda _: web.Response(text=self.metrics.text()))
        runner = web.AppRunner(numbers)
        await runner.setup()
        await web.TCPSite(runner, "0.0.0.0", 8081).start()
        asyncio.ensure_future(self.poll())
        asyncio.ensure_future(self.watch_seen())
        log.info("connected as %s; the agent server is %s%s", DOMAIN, AGENT_URL,
                 "" if AGENT_TOKEN else ", but there is no AGENT_TOKEN")


if __name__ == "__main__":
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")
    logging.getLogger("slixmpp").setLevel(logging.WARNING)
    bot = Bot()
    # Prosody may still be starting, or restart under us: keep trying.
    retry = lambda _=None: bot.loop.call_later(5, bot.connect)
    bot.add_event_handler("connection_failed", retry)
    bot.add_event_handler("disconnected", retry)
    bot.connect()
    bot.loop.run_forever()
