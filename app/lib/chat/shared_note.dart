import 'package:moxxmpp/moxxmpp.dart' show Stanza, XMLNode;

import '../xmpp/forms.dart';
import '../xmpp/link.dart';

const _pubsub = 'http://jabber.org/protocol/pubsub';

/// A text that the server keeps with the account, for its own devices alone.
class SharedNote {
  SharedNote(this.node, {required this.account, required this._link});
  final String node, account;
  final ChatLink _link;

  /// It may have changed: also after each new connection.
  void Function()? onNews;

  /// Null when there is none. Throws [LinkError].
  Future<String?> fetch() async {
    try {
      final reply = await _link.request(Stanza.iq(type: 'get', children: [
        XMLNode.xmlns(tag: 'pubsub', xmlns: _pubsub, children: [XMLNode(tag: 'items', attributes: {'node': node})]),
      ]));
      return reply.firstTag('pubsub')?.firstTag('items')?.findTags('item').lastOrNull?.firstTag('note')?.innerText();
    } on LinkError catch (e) {
      if (e.message == 'item-not-found') return null;
      rethrow;
    }
  }

  /// Throws [LinkError].
  Future<void> put(String text) => _link.request(Stanza.iq(type: 'set', children: [
        XMLNode.xmlns(tag: 'pubsub', xmlns: _pubsub, children: [
          XMLNode(tag: 'publish', attributes: {'node': node}, children: [
            // Always the same item: the new one takes the place of the old.
            XMLNode(tag: 'item', attributes: {'id': 'current'}, children: [XMLNode.xmlns(tag: 'note', xmlns: node, text: text)]),
          ]),
          XMLNode(tag: 'publish-options', children: [privateList]),
        ]),
      ]));

  /// True when [message] is about it.
  bool heard(XMLNode message) {
    final items = message.firstTag('event', xmlns: '$_pubsub#event')?.firstTag('items');
    if (items?.attributes['node'] != node) return false;
    if (bare('${message.attributes['from'] ?? account}') == account) onNews?.call();
    return true;
  }
}
