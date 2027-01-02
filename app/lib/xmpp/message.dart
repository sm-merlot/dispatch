import 'package:moxxmpp/moxxmpp.dart';

import '../omemo/files.dart' show isSealedFile;
import '../omemo/omemo.dart' show omemoFallback;
import 'link.dart';

const receiptsNs = 'urn:xmpp:receipts';
const markersNs = 'urn:xmpp:chat-markers:0';

/// In a group: that messages arrived, and that who read them may be shown.
const seenNs = 'urn:dispatch:seen:0';
const statesNs = 'http://jabber.org/protocol/chatstates';
const reactionsNs = 'urn:xmpp:reactions:0';
const correctNs = 'urn:xmpp:message-correct:0';
const retractNs = 'urn:xmpp:message-retract:1';
const stanzaIdNs = 'urn:xmpp:sid:0';
const oobNs = 'jabber:x:oob';
/// The name that people give themselves (XEP-0172).
const nickNs = 'http://jabber.org/protocol/nick';
const mucUserNs = 'http://jabber.org/protocol/muc#user';
const inviteNs = 'jabber:x:conference';
const hintsNs = 'urn:xmpp:hints';
const replyNs = 'urn:xmpp:reply:0';
const fallbackNs = 'urn:xmpp:fallback:0';

/// Of the module on our server that clears a chat.
const clearNs = 'urn:merlot:clear-chat:0';

/// Of the picture bot: asks what it can do, and its answer. Not to be shown.
const menuNs = 'urn:merlot:imagebot:0';

/// About a call: see Calls. Sealed in an element of its own, so that an app
/// that doesn't know it shows nothing.
const callNs = 'urn:dispatch:call:0';

/// About a link in the message: see LinkPreview. Sealed in an element of its
/// own, so that other apps show nothing of it.
const previewNs = 'urn:dispatch:preview:0';

/// Encryption, in the version Conversations and others use.
const omemoNs = 'eu.siacs.conversations.axolotl';
const devicesNode = '$omemoNs.devicelist';

/// Where an account keeps its themes, for its own devices.
const themesNode = 'urn:dispatch:themes:0';

/// Where a new device of an account gets its older messages: HistorySync.
const historyNode = 'urn:dispatch:history:0';

/// How private a message was on its way.
enum Secrecy {
  plain,
  encrypted,

  /// Encrypted, but this device can't read it: it was written for others, or
  /// something went wrong.
  unreadable,

  /// Encrypted by a device that the user switched off.
  unverified,
}

/// What was in the encrypted part of a message.
typedef Opened = ({String text, Secrecy secrecy, String? preview});

/// The message another one answers.
class Quote {
  const Quote({required this.id, required this.mine, this.text = '', this.sender, this.picture});
  final String id;

  /// Who wrote it, in a group.
  final String? sender;

  /// Written by this account.
  final bool mine;

  /// How it starts. It may be older than what is on this device. Empty when
  /// the other app didn't say.
  final String text;

  /// The address of its picture, with the key: for the picture bot, which
  /// forgets its own. Only ever inside an encrypted text.
  final String? picture;
}

/// The message itself, when this is the server's copy of one that another
/// device of the [account] sent or got. Null for a copy from anyone else, who
/// could put words in someone's mouth.
XMLNode? uncopied(XMLNode message, String account) {
  for (final direction in ['sent', 'received']) {
    final copy = message.firstTag(direction, xmlns: 'urn:xmpp:carbons:2');
    if (copy == null) continue;
    if (message.attributes['from'] != account) return null;
    return copy.firstTag('forwarded', xmlns: 'urn:xmpp:forward:0')?.firstTag('message');
  }
  return message;
}

/// What one message stanza says: something to read, or news about an earlier
/// message.
class Incoming {
  const Incoming({
    required this.chat,
    required this.mine,
    required this.at,
    this.id,
    this.archiveId,
    this.body = '',
    this.urls = const [],
    this.replaces,
    this.retracts,
    this.reactsTo,
    this.reactions = const [],
    this.received,
    this.got,
    this.displayed,
    this.typing,
    this.error,
    this.quote,
    this.wantsReceipt = false,
    this.secrecy = Secrecy.plain,
    this.sealed,
    this.sender,
    this.invite,
    this.cleared,
    this.sealedPreview,
    this.preview,
  });

  /// About a link in it, still encrypted, and as it was written.
  final XMLNode? sealedPreview;
  final String? preview;

  /// The chat the user emptied on the server, and when: what was in it until
  /// then is to go from this device too. [live]: that was just now.
  final ({String chat, DateTime at, bool live})? cleared;

  /// In a group, who wrote it, unless it was this account.
  final String? sender;

  /// The group the sender added this account to.
  final String? invite;

  final Secrecy secrecy;

  /// The encrypted part of a message that is still to be read.
  final XMLNode? sealed;

  /// The sender would like to know that it arrived.
  final bool wantsReceipt;

  /// The message this one answers.
  final Quote? quote;

  /// The other side's address.
  final String chat;

  /// Sent by this account, from here or from another device.
  final bool mine;
  final DateTime at;
  final String? id;
  final String? archiveId;

  final String body;

  /// The addresses of the files that came with it.
  final List<String> urls;

  /// The ids of the messages it is about.
  final String? replaces;
  final String? retracts;
  final String? reactsTo;
  final List<String> reactions;
  final String? received;
  final String? displayed;

  /// In a group: all up to this message arrived at [sender].
  final String? got;

  final bool? typing;

  /// The message with this [id] was turned away.
  final String? error;

  /// Reads a live message, or an archived one when [archiveId] and
  /// [archivedAt] are given. Null when it isn't part of a chat. An encrypted
  /// one has [sealed]; parsed again with what was in it, it is like any other.
  /// One from the archive of a group is given with the [room].
  static Incoming? parse(XMLNode message,
      {required String account, String? archiveId, DateTime? archivedAt, Opened? opened, String? room}) {
    final m = uncopied(message, account);
    // The archive holds no copies.
    if (m == null || archiveId != null && !identical(m, message)) return null;
    var sender = m.attributes['from'] as String?;
    final to = m.attributes['to'] as String?;
    final type = m.attributes['type'];
    if (room != null) {
      // The server adds who it was, after all that the sender put there.
      final who = m.findTags('x', xmlns: mucUserNs).lastOrNull?.firstTag('item')?.attributes['jid'] as String?;
      if (type != 'groupchat' || who == null) return null;
      sender = bare(who).toLowerCase();
    } else if (type == 'groupchat') {
      return null;
    }
    if (sender == null || type == 'headline' || m.firstTag('menu', xmlns: menuNs) != null) return null;
    final mine = bare(sender) == account;
    final chat = room ?? (mine ? bare(to ?? account) : bare(sender));
    archiveId ??= m
        .findTags('stanza-id', xmlns: stanzaIdNs)
        // Anyone can add one; ours is the one that counts.
        .where((s) => s.attributes['by'] == account)
        .firstOrNull
        ?.attributes['id'] as String?;
    // The time here is only that of its arrival, which can be much later: a
    // phone sleeps.
    final live = archivedAt == null && _delay(m, account) == null;
    final at = archivedAt ?? _delay(m, account) ?? timeOfId(archiveId) ?? DateTime.now().toUtc();
    final id = m.attributes['id'] as String?;
    if (type == 'error') {
      // Comes back from the other side, about a message of ours.
      final text = m.firstTag('error')?.firstTag('text')?.innerText() ?? '';
      return Incoming(chat: chat, mine: true, at: at, id: id, error: text.isEmpty ? 'Not delivered' : text);
    }

    // Only the account itself and its server write in its name.
    if (m.firstTag('cleared', xmlns: clearNs)?.attributes case {'with': final String chat, 'stamp': final String stamp}
        when mine && room == null && bare(to ?? account) == account) {
      final until = DateTime.tryParse(stamp);
      if (until == null) return null;
      return Incoming(chat: account, mine: true, at: at, archiveId: archiveId, cleared: (chat: chat.toLowerCase(), at: until.toUtc(), live: live));
    }

    String? about(String tag, String ns) => m.firstTag(tag, xmlns: ns)?.attributes['id'] as String?;
    final retracts = about('retract', retractNs);
    final reactions = m.firstTag('reactions', xmlns: reactionsNs);
    final sealed = m.firstTag('encrypted', xmlns: omemoNs);
    // What is outside the encrypted part, anyone on the way could have added.
    final clear = sealed == null ? m.firstTag('body')?.innerText() ?? '' : opened?.text ?? '';
    final (:body, :quote) = _unquote(m, clear, account);
    final urls = sealed == null
        ? {for (final x in m.findTags('x', xmlns: oobNs)) x.firstTag('url')?.innerText().trim() ?? ''}
        : {for (final l in body.split('\n')) if (isSealedFile(l.trim())) l.trim()};
    final state = m.children.where((c) => c.xmlns == statesNs).firstOrNull?.tag;
    // The body of a reaction or a retraction is for apps that know neither.
    final aside = retracts != null || reactions != null;
    final invite = room != null ? null : m.firstTag('x', xmlns: inviteNs)?.attributes['jid'] as String?;
    return Incoming(
      chat: chat,
      mine: mine,
      at: at,
      id: id,
      archiveId: archiveId,
      body: aside ? '' : body,
      quote: aside ? null : quote,
      urls: aside ? const [] : [for (final u in urls) if (u.isNotEmpty) u],
      replaces: aside ? null : about('replace', correctNs),
      retracts: retracts,
      reactsTo: reactions?.attributes['id'] as String?,
      reactions: [for (final r in reactions?.findTags('reaction') ?? const <XMLNode>[]) r.innerText().trim()],
      received: about('received', receiptsNs),
      got: room != null && !mine ? about('got', seenNs) : null,
      // In a group only from those who let it be shown. The marker is there
      // without that too, for their other devices.
      displayed: room != null && !mine && m.firstTag('shown', xmlns: seenNs) == null ? null : about('displayed', markersNs),
      sender: room == null || mine ? null : sender,
      invite: invite?.toLowerCase(),
      wantsReceipt: !mine && !aside && body.isNotEmpty && m.firstTag('request', xmlns: receiptsNs) != null,
      secrecy: sealed == null || aside ? Secrecy.plain : opened?.secrecy ?? Secrecy.unreadable,
      sealed: opened == null ? sealed : null,
      sealedPreview: opened == null ? m.firstTag('preview', xmlns: previewNs)?.firstTag('encrypted', xmlns: omemoNs) : null,
      preview: aside ? null : opened?.preview,
      typing: state == null && body.isEmpty ? null : state == 'composing',
    );
  }

  /// The body without the quote that is there for apps that don't know
  /// replies (XEP-0461, XEP-0428), and what it answers.
  static ({String body, Quote? quote}) _unquote(XMLNode m, String body, String account) {
    final reply = m.firstTag('reply', xmlns: replyNs);
    final id = reply?.attributes['id'] as String?;
    if (id == null || id.isEmpty) return (body: body, quote: null);
    var text = '', rest = body;
    final part = m.findTags('fallback', xmlns: fallbackNs).where((f) => f.attributes['for'] == replyNs).firstOrNull?.firstTag('body');
    final start = int.tryParse('${part?.attributes['start']}'), end = int.tryParse('${part?.attributes['end']}');
    final letters = body.runes.toList(); // counted in code points
    if (start != null && end != null && 0 <= start && start < end && end <= letters.length) {
      text = String.fromCharCodes(letters.sublist(start, end)).replaceAll(RegExp('^> ?', multiLine: true), '').split('\n').where((l) => !isSealedFile(l.trim())).join('\n').trim();
      rest = String.fromCharCodes([...letters.take(start), ...letters.skip(end)]);
    }
    final author = bare(reply!.attributes['to'] as String? ?? '');
    return (body: rest, quote: Quote(id: id, mine: author == account, text: text, sender: author.isEmpty ? null : author));
  }

  /// When the server got the message with this archive id. Prosody's are UUIDs
  /// of version 7, which begin with the time. Null for any other.
  static DateTime? timeOfId(String? id) {
    if (id == null || !_uuid7.hasMatch(id)) return null;
    final at = DateTime.fromMillisecondsSinceEpoch(int.parse(id.substring(0, 8) + id.substring(9, 13), radix: 16), isUtc: true);
    return at.year < 2020 || at.year > 2100 ? null : at;
  }

  static final _uuid7 = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[0-9a-f]{4}-[0-9a-f]{12}$');

  /// When the server held the message back, the time it got it.
  static DateTime? _delay(XMLNode m, String account) {
    final domain = account.substring(account.indexOf('@') + 1);
    for (final d in m.findTags('delay', xmlns: 'urn:xmpp:delay')) {
      final from = d.attributes['from'];
      if (from == null || from == domain || from == account) return DateTime.tryParse('${d.attributes['stamp']}')?.toUtc();
    }
    return null;
  }
}

Stanza _message(String to, String id, List<XMLNode> children) =>
    Stanza.message(to: to, type: 'chat', id: id, children: children);

/// The text as it is before encryption: with what it answers as a quote.
String quotedText(String body, Quote? quote) => '${_quoted(quote)}$body';
String _quoted(Quote? quote) =>
    [if (quote != null && quote.text.isNotEmpty) ...quote.text.split('\n'), ?quote?.picture].map((l) => '> $l\n').join();

/// The files' addresses are in the body too, for apps that show only that.
/// So is what it answers, as a quote; [account] is who writes. With [sealed], the
/// encrypted text, none of it is readable, and [body] is for apps that can't
/// decrypt it. With [replaces] it is the new text of that message.
Stanza textMessage(String to, String id, String body,
    {List<String> urls = const [], Quote? quote, String account = '', XMLNode? sealed, XMLNode? preview, String? replaces}) {
  final quoted = _quoted(quote);
  return _message(to, id, [
      XMLNode(tag: 'body', text: sealed == null ? '$quoted$body' : body),
      if (sealed != null) ...[
        sealed,
        XMLNode.xmlns(tag: 'encryption', xmlns: 'urn:xmpp:eme:0', attributes: {'namespace': omemoNs, 'name': 'OMEMO'}),
        if (preview != null) XMLNode.xmlns(tag: 'preview', xmlns: previewNs, children: [preview]),
        XMLNode.xmlns(tag: 'store', xmlns: hintsNs),
      ],
      if (quote != null)
        XMLNode.xmlns(tag: 'reply', xmlns: replyNs, attributes: {'to': quote.mine ? account : quote.sender ?? to, 'id': quote.id}),
      if (quoted.isNotEmpty)
        XMLNode.xmlns(tag: 'fallback', xmlns: fallbackNs, attributes: {'for': replyNs}, children: [
          XMLNode(tag: 'body', attributes: {'start': '0', 'end': '${quoted.runes.length}'}),
        ]),
      if (sealed == null) for (final url in urls) XMLNode.xmlns(tag: 'x', xmlns: oobNs, children: [XMLNode(tag: 'url', text: url)]),
      if (replaces != null)
        XMLNode.xmlns(tag: 'replace', xmlns: correctNs, attributes: {'id': replaces})
      else ...[
        XMLNode.xmlns(tag: 'request', xmlns: receiptsNs),
        XMLNode.xmlns(tag: 'markable', xmlns: markersNs),
      ],
      XMLNode.xmlns(tag: 'origin-id', xmlns: stanzaIdNs, attributes: {'id': id}),
    ]);
}

/// Takes a message back. The text is for apps that don't know how.
Stanza retractMessage(String to, String id, String target) => _message(to, id, [
      XMLNode.xmlns(tag: 'retract', xmlns: retractNs, attributes: {'id': target}),
      XMLNode.xmlns(tag: 'fallback', xmlns: fallbackNs, attributes: {'for': retractNs}),
      XMLNode(tag: 'body', text: 'I deleted a message, but your app can\'t do that.'),
      XMLNode.xmlns(tag: 'store', xmlns: hintsNs),
    ]);

/// Says that something is being written, or no longer. Nothing to keep.
Stanza typingMessage(String to, String id, {required bool typing}) => _message(to, id, [
      XMLNode.xmlns(tag: typing ? 'composing' : 'paused', xmlns: statesNs),
      XMLNode.xmlns(tag: 'no-store', xmlns: hintsNs),
    ]);

/// Only for devices that are there now: not to be kept.
///
/// With [rings] the server may tell a phone where the app is closed that this
/// account calls, and with [over] that it need not ring any more. It learns no
/// more than that.
Stanza callMessage(String to, String id, XMLNode sealed, {bool rings = false, bool over = false, bool last = false}) => _message(to, id, [
      XMLNode.xmlns(tag: 'call', xmlns: callNs, attributes: {if (rings) 'rings': 'true', if (over) 'over': 'true', if (last) 'last': 'true'}, children: [sealed]),
      for (final hint in ['no-store', 'no-permanent-store']) XMLNode.xmlns(tag: hint, xmlns: hintsNs),
    ]);

/// Asks the picture bot what it can do. Nothing to keep, nor for the
/// account's other devices: an older app would show it.
Stanza menuMessage(String to, String id, XMLNode sealed) => _message(to, id, [
      XMLNode(tag: 'body', text: omemoFallback),
      sealed,
      XMLNode.xmlns(tag: 'encryption', xmlns: 'urn:xmpp:eme:0', attributes: {'namespace': omemoNs, 'name': 'OMEMO'}),
      XMLNode.xmlns(tag: 'menu', xmlns: menuNs),
      XMLNode.xmlns(tag: 'private', xmlns: 'urn:xmpp:carbons:2'),
      for (final hint in ['no-copy', 'no-store', 'no-permanent-store']) XMLNode.xmlns(tag: hint, xmlns: hintsNs),
    ]);

/// Tells someone that they are in a group now (XEP-0249).
Stanza inviteMessage(String to, String id, String room) => _message(to, id, [
      XMLNode.xmlns(tag: 'x', xmlns: inviteNs, attributes: {'jid': room}),
      XMLNode.xmlns(tag: 'store', xmlns: hintsNs),
    ]);

/// Brings another device keys, and nothing to read.
Stanza keyMessage(String to, XMLNode sealed) => _message(to, sealed.hashCode.toRadixString(16), [
      sealed,
      XMLNode.xmlns(tag: 'store', xmlns: hintsNs),
    ]);

Stanza reactionMessage(String to, String id, String target, List<String> emojis) => _message(to, id, [
      XMLNode.xmlns(tag: 'reactions', xmlns: reactionsNs, attributes: {'id': target}, children: [
        for (final e in emojis) XMLNode(tag: 'reaction', text: e),
      ]),
      XMLNode.xmlns(tag: 'store', xmlns: hintsNs),
    ]);

/// Says that [target] arrived.
Stanza receivedMessage(String to, String id, String target) => _message(to, id, [
      XMLNode.xmlns(tag: 'received', xmlns: receiptsNs, attributes: {'id': target}),
      XMLNode.xmlns(tag: 'store', xmlns: hintsNs),
    ]);

/// Says to a group that all up to [target] arrived.
Stanza gotMessage(String to, String id, String target) => _message(to, id, [
      XMLNode.xmlns(tag: 'got', xmlns: seenNs, attributes: {'id': target}),
      XMLNode.xmlns(tag: 'store', xmlns: hintsNs),
    ]);

/// Says the chat was read up to [target]; the account's other devices get it
/// too. [shown]: the others in the group may see it.
Stanza displayedMessage(String to, String id, String target, {bool shown = false}) => _message(to, id, [
      XMLNode.xmlns(tag: 'displayed', xmlns: markersNs, attributes: {'id': target}),
      if (shown) XMLNode.xmlns(tag: 'shown', xmlns: seenNs),
      XMLNode.xmlns(tag: 'store', xmlns: hintsNs),
    ]);
