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
/// - `level-7-9`, by device 7, for device 9 alone: what it has of each chat and
///   month, and which files it lacks. Once a day, between devices that may have
///   each other's messages.
/// - `more-9-…`: the answer, with the months that were not the same.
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

  /// How often two devices compare, and how new a message is that may still be
  /// on its way to one of them.
  static const _often = Duration(hours: 24), _fresh = Duration(days: 2);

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

  /// The user is here: looks whether it is time to compare. Not each time.
  Future<void> daily() async {
    final at = _compared;
    if (at != null && DateTime.now().difference(at) < const Duration(hours: 1)) return;
    _compared = DateTime.now();
    if (_store.historyPeers.any(_due)) await check();
  }

  DateTime? _compared;
  bool _due(int device) => switch (_store.levelled(device)) { null => true, final at => DateTime.now().toUtc().difference(at) > _often };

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
    if (_closed) return;
    await _give(others, items);
    if (_closed) return;
    await _level(me, others, items);
  }

  // --------------------------------------------------------------- asking

  Future<void> _take(int me, Map<String, XMLNode> items) async {
    final mine = {
      for (final MapEntry(:key, :value) in items.entries)
        if (key == 'give-$me' || key.startsWith('files-$me-') || key.startsWith('more-$me-') || key.startsWith('level-') && key.endsWith('-$me')) key: value,
    };
    for (final MapEntry(:key, :value) in mine.entries) {
      if (_store.historyParts.containsKey(key)) continue;
      // It can be decrypted only once, so it is kept until all of it is here.
      await _omemo.inTurn(() async {
        final sealed = value.firstTag('encrypted', xmlns: omemoNs);
        final opened = sealed == null ? null : await _omemo.open(sealed, account);
        if (opened != null && opened.secrecy == Secrecy.encrypted) {
          // Who wrote it is known by the keys it was read with.
          final from = int.parse('${sealed!.firstTag('header')!.attributes['sid']}');
          _store.keepHistoryPart(key, jsonEncode({...jsonDecode(opened.text) as Map<String, Object?>, 'from': from}));
        }
        _omemo.keys.commit();
      });
      if (!_store.historyParts.containsKey(key)) await _drop([key]);
    }
    // The messages first: who gave them is known from then on.
    final parts = _store.historyParts.entries.toList()..sort((a, b) => (b.key.startsWith('give-') ? 1 : 0) - (a.key.startsWith('give-') ? 1 : 0));
    for (final MapEntry(:key, value: text) in parts) {
      if (_closed) return;
      final files = key.startsWith('files-'), given = key.startsWith('give-');
      var said = jsonDecode(text) as Map<String, Object?>;
      final from = said['from']! as int;
      if (given ? _store.historyAsked == null : !_store.historyPeers.contains(from)) {
        _store.dropHistoryPart(key);
        await _drop([key]);
        continue;
      }
      if (said case {'packed': final List<Object?> urls}) {
        try {
          final all = BytesBuilder(copy: false);
          for (final url in urls) {
            all.add(await fetch('$url'));
          }
          said = await Isolate.run(_unpacking(all.takeBytes()));
        } on SealedFileError catch (e) {
          if (!e.gone) rethrow;
          _store.dropHistoryPart(key);
          await _drop([key]);
          continue;
        }
      }
      if (key.startsWith('level-')) {
        await _answerLevel(from, said);
        if (_closed) return;
        _store.dropHistoryPart(key);
        await _drop([key]);
        continue;
      }
      if (files && await metered()) continue;
      taking = given;
      if (taking) _changed();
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
          _store.dropHistoryPart(key);
          await _drop([key]);
          if (!given) continue;
          _again = true;
          return;
        }
      }
      if (_closed) return;
      _store.dropHistoryPart(key);
      if (given) {
        _store
          ..historyAsked = null
          ..setHistoryAnswer(from, yes: true, asked: DateTime.now().toUtc());
      }
      taking = false;
      // The question first, or it would be answered once more.
      await _drop([if (given) 'ask-$me', key]);
      _changed();
    }
  }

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
    await _sendFiles(
        id,
        [for (final f in await keptFiles.all()) if (wanted.contains(p.basename(f.path)) && !sent.contains(p.basename(f.path))) f],
        (names) => _store.addHistoryFilesSent(id, names));
    if (!_closed) _store.endHistoryFiles(id);
  }

  Future<void> _sendFiles(int id, List<File> files, [void Function(List<String> names)? sent]) async {
    var names = <List<Object>>[];
    var bytes = BytesBuilder(copy: false);
    Future<void> send() async {
      if (names.isEmpty || _closed) return;
      final urls = await _upload(bytes.takeBytes());
      await _send('files-$id-${const Uuid().v4()}', id, {'urls': urls, 'files': names});
      if (_closed) return;
      sent?.call([for (final [name, _] in names) name as String]);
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

  /// In letters: the server ends the connection when one says too much at once.
  static int mostInList = 60000;

  Future<void> _send(String item, int device, Map<String, Object?> what) async {
    var text = jsonEncode(what);
    if (text.length > mostInList) text = jsonEncode({'packed': await _upload(await Isolate.run(_packing(text)))});
    final sealed = await _omemo.sealFor(device, text);
    await _put(item, XMLNode(tag: 'give', attributes: {}, children: [sealed]));
  }

  // ------------------------------------------------------------ comparing

  Future<void> _level(int me, Set<int> others, Map<String, XMLNode> items) async {
    final peers = {for (final id in _store.historyPeers) if (others.contains(id) && _due(id)) id};
    if (peers.isEmpty || _store.historyAsked != null) return;
    final until = DateTime.now().toUtc().subtract(_fresh), months = _store.months(until: until);
    // Not what is on its way, nor where data costs.
    final coming = items.keys.followedBy(_store.historyParts.keys).any((k) => k.startsWith('files-$me-'));
    final lacks = coming || await metered() ? const <String>[] : await _lacking();
    for (final id in peers) {
      if (_closed) return;
      // It hasn't read the last one yet.
      if (!items.containsKey('level-$me-$id')) {
        try {
          await _send('level-$me-$id', id, {
            'until': until.toIso8601String(), 'months': months, 'lacks': lacks, //
            'peers': [..._store.historyPeers.where(others.contains)],
          });
        } on SealError {
          continue;
        }
      }
      if (!_closed) _store.setLevelled(id, DateTime.now().toUtc());
    }
  }

  static const _short = 16;

  /// The files that the server has no more, nor this device, by the beginning
  /// of their names.
  Future<List<String>> _lacking() async {
    if (await keptFiles.folder() == null) return const [];
    final here = {for (final f in await keptFiles.all()) p.basename(f.path)}, lacks = <String>[];
    for (final url in _store.sealedFiles(before: DateTime.now().subtract(_gone), after: _store.filesRemoved)) {
      final name = await KeptFiles.nameOf(url);
      if (!here.contains(name)) lacks.add(name.substring(0, _short));
      if (lacks.length >= 1000) break; // the rest another day
    }
    return lacks;
  }

  /// Sends [device] what it is missing.
  Future<void> _answerLevel(int device, Map<String, Object?> said) async {
    if (said case {'until': final String at, 'months': final Map<String, Object?> theirs, 'lacks': final List<Object?> lacks, 'peers': final List<Object?> peers}) {
      // Whom the user let have the messages there may have them here too.
      for (final id in peers.whereType<int>()) {
        if (id != _omemo.keys.id && _store.historyAnswer(id) == null) _store.setHistoryAnswer(id, yes: true, asked: DateTime.now().toUtc());
      }
      final until = DateTime.parse(at), sent = _store.levelSent(device);
      final differ = {
        for (final MapEntry(key: month, value: mine) in _store.months(until: until).entries)
          if (theirs[month] != mine && sent[month] != '${theirs[month]} $mine') month: '${theirs[month]} $mine',
      };
      if (differ.isNotEmpty) {
        final json = jsonEncode({'account': account, ..._store.export(months: {...differ.keys})});
        final urls = await _upload(await Isolate.run(_packing(json)));
        await _send('more-$device-${const Uuid().v4()}', device, {'urls': urls});
        if (_closed) return;
        _store.addLevelSent(device, differ);
      }
      final wanted = {...lacks.whereType<String>()};
      if (wanted.isEmpty || await metered()) return;
      await _sendFiles(device, [for (final f in await keptFiles.all()) if (wanted.contains(p.basename(f.path).substring(0, _short))) f]);
    }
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
