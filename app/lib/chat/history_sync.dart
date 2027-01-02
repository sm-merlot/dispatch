import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:moxxmpp/moxxmpp.dart' show Stanza, XMLNode;
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../files/kept.dart';
import '../omemo/files.dart';
import '../omemo/omemo.dart';
import '../xmpp/forms.dart';
import '../xmpp/link.dart';
import '../xmpp/message.dart';
import 'store.dart';

/// Another device of the account that wants the messages from before it was there.
typedef AskingDevice = ({int id, String name, DateTime at});

/// A new device can't read what was written before it had its keys. It gets that
/// from the account's other devices, through a list on the chat server that is
/// for this account alone:
///
/// - `ask-7`, by device 7: it wants the messages. Says its name and since when.
/// - `give-7`, for device 7: where they are, encrypted for that device.
/// - `files-7-…`: the same for some of the files that the server has deleted.
///
/// What is given is a file like any in an encrypted chat, with a key of its own.
/// The one who asks takes away what it has read. A device only gives when its
/// user said yes, or chose that it always does: whoever has the password could
/// ask too.
class HistorySync {
  HistorySync({required this.account, required this._store, required this._link, required this._omemo, required this._model, required this._changed});

  final String account;
  final ChatStore _store;
  final ChatLink _link;
  final Omemo _omemo;

  /// What this device is, such as "Google Pixel 8".
  final Future<String> Function() _model;
  final void Function() _changed;
  Future<Uint8List> Function(String url) fetch = _fetch;

  /// Whether data costs right now: files wait then.
  Future<bool> Function() metered = () async => false;

  static const _pubsub = 'http://jabber.org/protocol/pubsub';

  /// As much as is encrypted and sent at once.
  static const _part = 16 * 1024 * 1024;

  /// The server deletes files after 30 days. These are as good as gone.
  static const _gone = Duration(days: 28);

  static Future<Uint8List> _fetch(String url) => fetchSealed(url, keep: false);

  /// Those the user is to be asked about.
  List<AskingDevice> asking = const [];

  /// The messages are being taken in, or sent, right now.
  bool taking = false, giving = false;

  /// This device waits for the others.
  bool get waits => _store.historyAsked != null;

  bool _closed = false, _running = false, _again = false;
  void close() => _closed = true;

  /// The user wants the messages of the other devices here.
  Future<void> ask() {
    _store.historyAsked = DateTime.now().toUtc();
    _changed();
    return check();
  }

  /// What the user says to [device].
  Future<void> answer(AskingDevice device, {required bool yes}) {
    _store.setHistoryAnswer(device.id, yes: yes, asked: device.at);
    asking = [for (final a in asking) if (a.id != device.id) a];
    _changed();
    return check();
  }

  /// Looks what there is to do: when connected, and after each change of the list.
  Future<void> check() async {
    _again = true;
    if (_running) return;
    _running = true;
    try {
      while (_again && !_closed) {
        _again = false;
        await _check();
      }
    } on LinkError {
      // The next connection does it.
    } on SealError {
      // Signed out, or that device is gone.
    } on SealedFileError {
      // Couldn't be fetched now.
    } on FileSystemException {
      // No room, perhaps.
    } on StateError {
      if (!_closed) rethrow; // else the database is gone
    } finally {
      _running = taking = giving = false;
      if (!_closed) _changed();
    }
  }

  Future<void> _check() async {
    final me = _omemo.keys.id;
    if (me == null) return;
    final items = await _items();
    final others = {for (final id in await _omemo.ownDevices()) if (id != me) id};
    if (_closed) return;
    if (_store.historyAsked case final at?) {
      if (others.isEmpty) {
        _store.historyAsked = null; // nobody to ask
      } else if (items['ask-$me']?.attributes['at'] != at.toIso8601String() && !items.containsKey('give-$me')) {
        final name = await _model();
        await _put('ask-$me', XMLNode(tag: 'ask', attributes: {'name': name, 'at': at.toIso8601String()}));
      }
    }
    await _take(me, items);
    await _give(others, items);
  }

  // --------------------------------------------------------------- asking

  Future<void> _take(int me, Map<String, XMLNode> items) async {
    final mine = {
      for (final MapEntry(:key, :value) in items.entries)
        if (key == 'give-$me' || key.startsWith('files-$me-')) key: value,
    };
    for (final MapEntry(:key, :value) in mine.entries) {
      if (_store.historyParts.containsKey(key)) continue;
      // It can be decrypted only once, so it is kept until all of it is here.
      await _omemo.inTurn(() async {
        final sealed = value.firstTag('encrypted', xmlns: omemoNs);
        final opened = sealed == null ? null : await _omemo.open(sealed, account);
        if (opened != null && opened.secrecy == Secrecy.encrypted && _wanted(key)) _store.keepHistoryPart(key, opened.text);
        _omemo.keys.commit();
      });
      if (!_store.historyParts.containsKey(key)) await _drop([key]);
    }
    for (final MapEntry(:key, value: text) in _store.historyParts.entries) {
      if (_closed) return;
      final files = key.startsWith('files-');
      if (files && await metered()) continue;
      taking = !files;
      if (taking) _changed();
      final Object? said = jsonDecode(text);
      if (said case {'urls': final List<Object?> urls}) {
        final all = BytesBuilder(copy: false);
        try {
          for (final url in urls) {
            all.add(await fetch('$url'));
          }
          if (_closed) return;
          files ? await _keep(said['files'], all.takeBytes()) : _read(await Isolate.run(_unpacking(all.takeBytes())));
        } on FormatException {
          // Of a newer version of the app, or damaged: asking again would not help.
        } on SealedFileError catch (e) {
          // Deleted meanwhile: then it is asked for again.
          if (!e.gone) rethrow;
          if (!files) _store.dropHistoryPart(key);
          await _drop([key]);
          _again = true;
          if (!files) return;
        }
      }
      if (_closed) return;
      _store.dropHistoryPart(key);
      if (!files) _store.historyAsked = null;
      taking = false;
      // The question first, or it would be answered once more.
      await _drop([if (!files) 'ask-$me', key]);
      _changed();
    }
  }

  /// Files come after the messages, which this device asked for.
  bool _wanted(String key) => key.startsWith('files-') || _store.historyAsked != null;

  static Map<String, Object?> Function() _unpacking(Uint8List bytes) =>
      () => jsonDecode(utf8.decode(gzip.decode(bytes))) as Map<String, Object?>;

  void _read(Map<String, Object?> what) {
    if (what['account'] != account) throw const FormatException();
    _store.import(what);
  }

  Future<void> _keep(Object? files, Uint8List bytes) async {
    final folder = await keptFiles.folder();
    if (folder == null || files is! List) return;
    var at = 0;
    for (final f in files) {
      if (f case [final String name, final int length] when KeptFiles.isName.hasMatch(name) && length >= 0 && at + length <= bytes.length) {
        final to = File(p.join(folder.path, name));
        if (!await to.exists()) {
          // Whole, or not at all.
          final part = await File('${to.path}.part').writeAsBytes(Uint8List.sublistView(bytes, at, at + length), flush: true);
          await part.rename(to.path);
        }
        at += length;
      } else {
        throw const FormatException();
      }
    }
  }

  // --------------------------------------------------------------- giving

  Future<void> _give(Set<int> others, Map<String, XMLNode> items) async {
    final all = <AskingDevice>[];
    if (_store.hasReadableMessages) {
      for (final id in others) {
        final ask = items['ask-$id'], at = DateTime.tryParse('${ask?.attributes['at']}');
        if (ask == null || at == null || items.containsKey('give-$id')) continue;
        final name = '${ask.attributes['name'] ?? ''}'.trim();
        final device = (id: id, name: name.length > 60 ? name.substring(0, 60) : name, at: at.toUtc());
        final answer = _store.historyAnswer(id);
        if (_store.givesHistory || (answer?.yes ?? false)) {
          try {
            await _messages(id);
          } on SealError {
            continue; // that one can't be reached
          }
          _store
            ..setHistoryAnswer(id, yes: true, asked: device.at)
            ..startHistoryFiles(id);
        } else if (answer == null || answer.asked.isBefore(device.at)) {
          all.add(device);
        }
      }
    }
    asking = all;
    giving = false;
    _changed();
    for (final id in _store.historyFilesFor) {
      if (_closed) return;
      if (!others.contains(id)) {
        _store.endHistoryFiles(id);
      } else {
        if (await metered()) return;
        try {
          await _files(id);
        } on SealError {
          continue;
        }
      }
    }
  }

  Future<void> _messages(int id) async {
    giving = true;
    _changed();
    final json = jsonEncode({'account': account, ..._store.export()});
    final packed = await Isolate.run(_packing(json));
    final urls = await _upload(packed);
    await _send('give-$id', id, {'urls': urls});
  }

  static Uint8List Function() _packing(String json) => () => Uint8List.fromList(gzip.encode(utf8.encode(json)));

  /// The files that only the devices still have.
  Future<void> _files(int id) async {
    final sent = _store.historyFilesSent(id);
    final wanted = <String>{};
    for (final url in _store.sealedFiles(before: DateTime.now().subtract(_gone))) {
      wanted
        ..add(await KeptFiles.nameOf(url))
        ..add(await KeptFiles.nameOf(KeptFiles.frameOf(url)));
    }
    final files = [for (final f in await keptFiles.all()) if (wanted.contains(p.basename(f.path)) && !sent.contains(p.basename(f.path))) f];
    var names = <List<Object>>[];
    var bytes = BytesBuilder(copy: false);
    Future<void> send() async {
      if (names.isEmpty || _closed) return;
      final urls = await _upload(bytes.takeBytes());
      await _send('files-$id-${const Uuid().v4()}', id, {'urls': urls, 'files': names});
      _store.addHistoryFilesSent(id, [for (final [name, _] in names) name as String]);
      names = [];
      bytes = BytesBuilder(copy: false);
    }

    for (final f in files) {
      if (_closed) return;
      final what = await f.readAsBytes();
      // The names have to fit in one item of the list.
      if (names.isNotEmpty && (bytes.length + what.length > _part || names.length >= 400)) await send();
      bytes.add(what);
      names.add([p.basename(f.path), what.length]);
    }
    await send();
    if (!_closed) _store.endHistoryFiles(id);
  }

  Future<List<String>> _upload(Uint8List bytes) async {
    // With the 16 bytes that prove that it is whole.
    final part = math.min(_part, (await _link.maxFileSize() ?? _part) - 16), urls = <String>[];
    for (var at = 0; at < bytes.length; at += part) {
      if (_closed) throw const SealError('');
      final sealed = await sealFile(Uint8List.sublistView(bytes, at, math.min(at + part, bytes.length)));
      urls.add(sealedAddress(await _link.upload('${const Uuid().v4()}.bin', sealed.bytes, 'application/octet-stream'), sealed.key));
    }
    return urls;
  }

  Future<void> _send(String item, int device, Map<String, Object?> what) async {
    final sealed = await _omemo.sealFor(device, jsonEncode(what));
    await _put(item, XMLNode(tag: 'give', attributes: {}, children: [sealed]));
  }

  // ------------------------------------------------------------- the list

  Future<Map<String, XMLNode>> _items() async {
    try {
      final reply = await _link.request(Stanza.iq(type: 'get', children: [
        XMLNode.xmlns(tag: 'pubsub', xmlns: _pubsub, children: [XMLNode(tag: 'items', attributes: {'node': historyNode})]),
      ]));
      return {
        for (final i in reply.firstTag('pubsub')?.firstTag('items')?.findTags('item') ?? const <XMLNode>[])
          '${i.attributes['id']}': ?i.children.firstOrNull,
      };
    } on LinkError catch (e) {
      if (e.message == 'item-not-found') return const {};
      rethrow;
    }
  }

  Future<void> _put(String item, XMLNode what) => _link.request(Stanza.iq(type: 'set', children: [
        XMLNode.xmlns(tag: 'pubsub', xmlns: _pubsub, children: [
          XMLNode(tag: 'publish', attributes: {'node': historyNode}, children: [
            XMLNode(tag: 'item', attributes: {'id': item}, children: [
              XMLNode.xmlns(tag: what.tag, xmlns: historyNode, attributes: what.attributes.cast<String, String>(), children: what.children),
            ]),
          ]),
          XMLNode(tag: 'publish-options', children: [privateList]),
        ]),
      ]));

  Future<void> _drop(List<String> items) async {
    for (final item in items) {
      try {
        await _link.request(Stanza.iq(type: 'set', children: [
          XMLNode.xmlns(tag: 'pubsub', xmlns: _pubsub, children: [
            XMLNode(tag: 'retract', attributes: {'node': historyNode, 'notify': 'true'}, children: [
              XMLNode(tag: 'item', attributes: {'id': item}),
            ]),
          ]),
        ]));
      } on LinkError catch (e) {
        if (e.message != 'item-not-found') rethrow;
      }
    }
  }

  /// True when [message] is about it.
  bool heard(XMLNode message) {
    final items = message.firstTag('event', xmlns: '$_pubsub#event')?.firstTag('items');
    if (items?.attributes['node'] != historyNode) return false;
    if (bare('${message.attributes['from'] ?? account}') == account) unawaited(check());
    return true;
  }
}
