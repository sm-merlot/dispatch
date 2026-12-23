import 'package:moxxmpp/moxxmpp.dart';

import 'link.dart';

const receiptsNs = 'urn:xmpp:receipts';
const markersNs = 'urn:xmpp:chat-markers:0';
const statesNs = 'http://jabber.org/protocol/chatstates';
const reactionsNs = 'urn:xmpp:reactions:0';
const correctNs = 'urn:xmpp:message-correct:0';
const retractNs = 'urn:xmpp:message-retract:1';
const stanzaIdNs = 'urn:xmpp:sid:0';
const oobNs = 'jabber:x:oob';
const hintsNs = 'urn:xmpp:hints';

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
    this.displayed,
    this.typing,
    this.error,
  });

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

  final bool? typing;

  /// The message with this [id] was turned away.
  final String? error;

  /// Reads a live message, or an archived one when [archiveId] and
  /// [archivedAt] are given. Null when it isn't part of a chat.
  static Incoming? parse(XMLNode message, {required String account, String? archiveId, DateTime? archivedAt}) {
    var m = message;
    var sender = m.attributes['from'] as String?;
    for (final direction in ['sent', 'received']) {
      final copy = m.firstTag(direction, xmlns: 'urn:xmpp:carbons:2');
      if (copy == null) continue;
      // Only our own server may pass on copies: anyone else could put words
      // in someone's mouth. And the archive holds no copies.
      if (sender != account || archiveId != null) return null;
      final inner = copy.firstTag('forwarded', xmlns: 'urn:xmpp:forward:0')?.firstTag('message');
      if (inner == null) return null;
      m = inner;
      sender = m.attributes['from'] as String?;
      break;
    }
    final to = m.attributes['to'] as String?;
    final type = m.attributes['type'];
    if (sender == null || type == 'groupchat' || type == 'headline') return null;
    final mine = bare(sender) == account;
    final chat = mine ? bare(to ?? account) : bare(sender);
    final at = archivedAt ?? _delay(m, account) ?? DateTime.now().toUtc();
    final id = m.attributes['id'] as String?;
    if (type == 'error') {
      // Comes back from the other side, about a message of ours.
      final text = m.firstTag('error')?.firstTag('text')?.innerText() ?? '';
      return Incoming(chat: chat, mine: true, at: at, id: id, error: text.isEmpty ? 'Not delivered' : text);
    }

    String? about(String tag, String ns) => m.firstTag(tag, xmlns: ns)?.attributes['id'] as String?;
    final retracts = about('retract', retractNs);
    final reactions = m.firstTag('reactions', xmlns: reactionsNs);
    final body = m.firstTag('body')?.innerText() ?? '';
    final urls = {for (final x in m.findTags('x', xmlns: oobNs)) x.firstTag('url')?.innerText().trim() ?? ''};
    final state = m.children.where((c) => c.xmlns == statesNs).firstOrNull?.tag;
    // The body of a reaction or a retraction is for apps that know neither.
    final aside = retracts != null || reactions != null;
    return Incoming(
      chat: chat,
      mine: mine,
      at: at,
      id: id,
      archiveId: archiveId ??
          m
              .findTags('stanza-id', xmlns: stanzaIdNs)
              // Anyone can add one; ours is the one that counts.
              .where((s) => s.attributes['by'] == account)
              .firstOrNull
              ?.attributes['id'] as String?,
      body: aside ? '' : body,
      urls: aside ? const [] : [for (final u in urls) if (u.isNotEmpty) u],
      replaces: aside ? null : about('replace', correctNs),
      retracts: retracts,
      reactsTo: reactions?.attributes['id'] as String?,
      reactions: [for (final r in reactions?.findTags('reaction') ?? const <XMLNode>[]) r.innerText().trim()],
      received: about('received', receiptsNs),
      displayed: about('displayed', markersNs),
      typing: state == null && body.isEmpty ? null : state == 'composing',
    );
  }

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

/// The files' addresses are in the body too, for apps that show only that.
Stanza textMessage(String to, String id, String body, {List<String> urls = const []}) => _message(to, id, [
      XMLNode(tag: 'body', text: body),
      for (final url in urls) XMLNode.xmlns(tag: 'x', xmlns: oobNs, children: [XMLNode(tag: 'url', text: url)]),
      XMLNode.xmlns(tag: 'request', xmlns: receiptsNs),
      XMLNode.xmlns(tag: 'markable', xmlns: markersNs),
      XMLNode.xmlns(tag: 'origin-id', xmlns: stanzaIdNs, attributes: {'id': id}),
    ]);

Stanza reactionMessage(String to, String id, String target, List<String> emojis) => _message(to, id, [
      XMLNode.xmlns(tag: 'reactions', xmlns: reactionsNs, attributes: {'id': target}, children: [
        for (final e in emojis) XMLNode(tag: 'reaction', text: e),
      ]),
      XMLNode.xmlns(tag: 'store', xmlns: hintsNs),
    ]);

/// Says the chat was read up to [target]; the account's other devices get it
/// too.
Stanza displayedMessage(String to, String id, String target) => _message(to, id, [
      XMLNode.xmlns(tag: 'displayed', xmlns: markersNs, attributes: {'id': target}),
      XMLNode.xmlns(tag: 'store', xmlns: hintsNs),
    ]);
