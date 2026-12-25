import 'package:moxxmpp/moxxmpp.dart' show XMLNode;

/// A filled-in form (XEP-0004).
XMLNode filledForm(String kind, Map<String, String> fields) =>
    XMLNode.xmlns(tag: 'x', xmlns: 'jabber:x:data', attributes: {'type': 'submit'}, children: [
      XMLNode(tag: 'field', attributes: {'var': 'FORM_TYPE', 'type': 'hidden'}, children: [XMLNode(tag: 'value', text: kind)]),
      for (final MapEntry(:key, :value) in fields.entries)
        XMLNode(tag: 'field', attributes: {'var': key}, children: [XMLNode(tag: 'value', text: value)]),
    ]);

/// For a list that the server keeps for the account alone.
final privateList = filledForm('http://jabber.org/protocol/pubsub#publish-options', {
  'pubsub#persist_items': 'true',
  'pubsub#max_items': 'max',
  'pubsub#send_last_published_item': 'never',
  'pubsub#access_model': 'whitelist',
});
