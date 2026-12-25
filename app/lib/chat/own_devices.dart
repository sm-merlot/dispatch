import 'package:moxxmpp/moxxmpp.dart' show Stanza, XMLNode;

import '../xmpp/forms.dart';
import '../xmpp/link.dart';

/// One of the account's devices, as it says itself.
class OwnDevice {
  const OwnDevice({required this.name, required this.renamed, required this.at});

  /// "Google Pixel 8", or what the user calls it.
  final String name;
  final bool renamed;

  /// When it was last used, to the hour.
  final DateTime at;
}

/// What the account's devices are called and when they were used, kept on the
/// chat server for this account alone. The list of devices itself is Omemo's,
/// which everyone can read: so nothing of this is in there.
class OwnDevices {
  OwnDevices({required this._link, required this._id, required this._model});

  final ChatLink _link;

  /// This device's number, once it has one.
  final int? Function() _id;

  /// What this device is, such as "Google Pixel 8".
  final Future<String> Function() _model;

  static const _node = 'urn:dispatch:devices:0';
  static const _pubsub = 'http://jabber.org/protocol/pubsub';
  static const _most = 60;

  DateTime? _told;

  /// The user is at this device. Tells it at most once an hour.
  Future<void> used() async {
    final id = _id(), now = DateTime.now().toUtc();
    if (id == null || _told != null && now.difference(_told!) < const Duration(hours: 1)) return;
    _told = now;
    try {
      final known = (await all())[id];
      await _put(id, OwnDevice(name: known != null && known.renamed ? known.name : await _model(), renamed: known?.renamed ?? false, at: now));
    } on LinkError {
      _told = null; // the next time
    }
  }

  /// By their numbers. Throws [LinkError].
  Future<Map<int, OwnDevice>> all() async {
    final XMLNode reply;
    try {
      reply = await _link.request(Stanza.iq(type: 'get', children: [
        XMLNode.xmlns(tag: 'pubsub', xmlns: _pubsub, children: [XMLNode(tag: 'items', attributes: {'node': _node})]),
      ]));
    } on LinkError catch (e) {
      if (e.message != 'item-not-found') rethrow;
      return const {};
    }
    return {
      for (final i in reply.firstTag('pubsub')?.firstTag('items')?.findTags('item') ?? const <XMLNode>[])
        if ((int.tryParse('${i.attributes['id']}'), i.firstTag('device', xmlns: _node)) case (final int id, final XMLNode d))
          if (DateTime.tryParse('${d.attributes['at']}') case final at?)
            id: OwnDevice(name: '${d.attributes['name'] ?? ''}', renamed: d.attributes['renamed'] == 'true', at: at.toUtc()),
    };
  }

  /// Throws [LinkError].
  Future<void> rename(int id, OwnDevice device, String name) {
    final short = name.trim();
    return _put(id, OwnDevice(name: short.length > _most ? short.substring(0, _most) : short, renamed: true, at: device.at));
  }

  /// Those that were removed. Throws [LinkError].
  Future<void> forget(Iterable<int> ids) async {
    try {
      await _link.request(Stanza.iq(type: 'set', children: [
        XMLNode.xmlns(tag: 'pubsub', xmlns: _pubsub, children: [
          XMLNode(tag: 'retract', attributes: {'node': _node}, children: [
            for (final id in ids) XMLNode(tag: 'item', attributes: {'id': '$id'}),
          ]),
        ]),
      ]));
    } on LinkError catch (e) {
      if (e.message != 'item-not-found') rethrow; // it never said anything
    }
  }

  Future<void> _put(int id, OwnDevice d) => _link.request(Stanza.iq(type: 'set', children: [
        XMLNode.xmlns(tag: 'pubsub', xmlns: _pubsub, children: [
          XMLNode(tag: 'publish', attributes: {'node': _node}, children: [
            XMLNode(tag: 'item', attributes: {'id': '$id'}, children: [
              XMLNode.xmlns(tag: 'device', xmlns: _node, attributes: {
                'name': d.name,
                if (d.renamed) 'renamed': 'true',
                'at': d.at.toIso8601String(),
              }),
            ]),
          ]),
          XMLNode(tag: 'publish-options', children: [privateList]),
        ]),
      ]));
}
