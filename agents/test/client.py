"""The app, for smoke.sh: signs in through the door and talks to an agent."""
import asyncio
import json
import os
import ssl
import sys
import time
import urllib.error
import urllib.request

from slixmpp import ClientXMPP

HOST, TOKEN = os.environ["HOST"], "0123456789abcdef0123456789abcdef"
tls = ssl.create_default_context(cafile="/ca.crt")


def get(url, **headers):
    try:
        with urllib.request.urlopen(urllib.request.Request(url, headers=headers), context=tls, timeout=10) as r:
            return r.status, r.read()
    except urllib.error.HTTPError as e:
        return e.code, e.read()


def until(what, check, seconds=60):
    end = time.time() + seconds
    while True:
        try:
            if found := check():
                print("ok:", what)
                return found
        except (OSError, ValueError, KeyError) as e:
            last = e
        else:
            last = None
        if time.time() > end:
            sys.exit(f"FAILED: {what} ({last!r})")
        time.sleep(1)


def board():
    code, body = get(f"https://{HOST}/v1/board", Authorization="Bearer " + TOKEN)
    b = json.loads(body) if code == 200 else {}
    return b if any(s["name"] == "general" for s in b.get("sessions", [])) else None


b = until("the board has the general agent", board)
assert b["chat_domain"] == "claude." + HOST and b["no_alerts"], b
assert get(f"https://{HOST}/v1/board")[0] == 401
until("the board has the usage", lambda: "12%" in json.dumps(board()))
until("VS Code asks for the password", lambda: b"password" in get(f"https://{HOST}:8443/login")[1].lower())
code, _ = get(f"https://{HOST}:8443/")
assert code == 200, code  # its sign-in page


class App(ClientXMPP):
    def __init__(self):
        super().__init__(f"sam@{HOST}", "a-long-password")
        self.ssl_context.load_verify_locations("/ca.crt")
        self.said = asyncio.Queue()
        self.register_plugin("xep_0030")
        self.add_event_handler("session_start", self.start)
        self.add_event_handler("message", lambda m: self.said.put_nowait(m["body"]) if m["body"] else None)
        self.add_event_handler("failed_auth", lambda _: sys.exit("FAILED: sign in"))

    async def start(self, _):
        self.send_presence()
        await self.get_roster()

    async def hear(self, part, seconds=90):
        end = time.time() + seconds
        heard = []
        while time.time() < end:
            try:
                heard.append(await asyncio.wait_for(self.said.get(), 5))
            except asyncio.TimeoutError:
                continue
            if part in heard[-1]:
                print("ok: heard", repr(heard[-1]))
                return heard[-1]
        sys.exit(f"FAILED: nothing with {part!r} in {heard}")


async def main(app):
    await app.wait_until("session_start", 60)
    if sys.argv[1] == "first":
        info = await app.plugin["xep_0030"].get_info(jid=f"sam@{HOST}")
        assert "urn:xmpp:push:0" in info["disco_info"]["features"], info  # notifications
        app.send_message(mto=f"general@claude.{HOST}", mbody="Hello there", mtype="chat")
        said = await app.hear("heard: ")
        assert "[Respond with notify skill]" in said and "Hello there" in said, said
        url = await app.hear(f"https://{HOST}/file_share/")
        assert get(url) == (200, b"a file\n"), url
        print("ok: the file came along")
    else:
        # The agent was closed with its container.
        app.send_message(mto=f"general@claude.{HOST}", mbody="Still there?", mtype="chat")
        await app.hear("Still there?")
    app.disconnect()


app = App()
app.connect()
app.loop.run_until_complete(asyncio.wait_for(main(app), 200))
