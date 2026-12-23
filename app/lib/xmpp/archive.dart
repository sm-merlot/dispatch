import 'package:moxxmpp/moxxmpp.dart';

const _mam = 'urn:xmpp:mam:2';
const _rsm = 'http://jabber.org/protocol/rsm';

/// A message from the archive. [id] is the archive's own, the same as the
/// stanza-id the message had when it came live.
class ArchivedMessage {
  const ArchivedMessage({required this.id, required this.at, required this.message});
  final String id;
  final DateTime at;
  final XMLNode message;
}

class ArchivePage {
  const ArchivePage({required this.messages, required this.complete});

  /// Oldest first.
  final List<ArchivedMessage> messages;

  /// Nothing further in the direction asked for.
  final bool complete;
}

class ArchiveError implements Exception {
  const ArchiveError(this.condition);

  /// XMPP's word for it. `item-not-found`: the message to start from is no
  /// longer in the archive.
  final String condition;
  @override
  String toString() => 'Archive: $condition';
}

/// Reads the account's message archive (XEP-0313).
class ArchiveManager extends XmppManagerBase {
  ArchiveManager() : super('client.archive');

  final _pages = <String, List<ArchivedMessage>>{};
  int _next = 0;

  @override
  Future<bool> isSupported() async {
    // The account has the archive, not the server, so the account is asked.
    final disco = getAttributes().getManagerById<DiscoManager>(discoManager)!;
    final info = await disco.discoInfoQuery(getAttributes().getFullJID().toBare());
    return info.isType<DiscoInfo>() && info.get<DiscoInfo>().features.contains(_mam);
  }

  @override
  List<StanzaHandler> getIncomingPreStanzaHandlers() => [
        StanzaHandler(
          stanzaTag: 'message',
          tagName: 'result',
          tagXmlns: _mam,
          // Before carbons and everything that takes a message for a new one.
          priority: 100,
          callback: _onResult,
        ),
      ];

  Future<StanzaHandlerData> _onResult(Stanza stanza, StanzaHandlerData state) async {
    state
      ..done = true
      ..skip = true;
    // Only our own server speaks for our archive: anyone else could make up
    // history with a message like this.
    final from = stanza.from;
    if (from != null && from != getAttributes().getFullJID().toBare().toString()) return state;
    final result = stanza.firstTag('result', xmlns: _mam)!;
    final forwarded = result.firstTag('forwarded', xmlns: 'urn:xmpp:forward:0');
    final message = forwarded?.firstTag('message');
    final at = DateTime.tryParse('${forwarded?.firstTag('delay', xmlns: 'urn:xmpp:delay')?.attributes['stamp']}');
    final id = result.attributes['id'];
    if (message == null || at == null || id is! String) return state;
    _pages[result.attributes['queryid']]?.add(ArchivedMessage(id: id, at: at.toUtc(), message: message));
    return state;
  }

  /// One page of messages with [jid], or with everyone: those right [after]
  /// an archive id, or those right [before] one. With neither, the newest.
  Future<ArchivePage> page({String? jid, String? after, String? before, int max = 50}) async {
    assert(after == null || before == null, 'One direction at a time');
    final query = 'q${_next++}';
    final got = _pages[query] = [];
    try {
      final reply = await getAttributes().sendStanza(StanzaDetails(Stanza.iq(type: 'set', children: [
        XMLNode.xmlns(tag: 'query', xmlns: _mam, attributes: {'queryid': query}, children: [
          if (jid != null)
            XMLNode.xmlns(tag: 'x', xmlns: 'jabber:x:data', attributes: {'type': 'submit'}, children: [
              _field('FORM_TYPE', _mam),
              _field('with', jid),
            ]),
          XMLNode.xmlns(tag: 'set', xmlns: _rsm, children: [
            XMLNode(tag: 'max', text: '$max'),
            if (after != null) XMLNode(tag: 'after', text: after) else XMLNode(tag: 'before', text: before ?? ''),
          ]),
        ]),
      ])));
      final fin = reply?.firstTag('fin', xmlns: _mam);
      if (fin == null) {
        throw ArchiveError(reply?.firstTag('error')?.children.firstOrNull?.tag ?? 'no answer');
      }
      // moxxmpp hands over the answer to a request ahead of messages that
      // came before it and still wait in its queue.
      final last = fin.firstTag('set', xmlns: _rsm)?.firstTag('last')?.innerText();
      if (last != null) {
        final deadline = DateTime.now().add(const Duration(seconds: 10));
        while (!got.any((m) => m.id == last)) {
          if (DateTime.now().isAfter(deadline)) throw const ArchiveError('incomplete page');
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
      }
      return ArchivePage(messages: got, complete: fin.attributes['complete'] == 'true');
    } finally {
      _pages.remove(query);
    }
  }

  static XMLNode _field(String name, String value) =>
      XMLNode(tag: 'field', attributes: {'var': name}, children: [XMLNode(tag: 'value', text: value)]);
}
