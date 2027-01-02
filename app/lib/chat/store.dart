import 'dart:convert';
import 'dart:math' show min;

import 'package:cryptography/dart.dart' show DartSha256;
import 'package:sqlite3/sqlite3.dart';

import '../games/invite.dart';
import '../games/game.dart' show GameMessage;
import '../games/score.dart' show Score;
import '../omemo/keys.dart';
import '../xmpp/message.dart';
import '../words/tr.dart';

enum Delivery {
  /// Not with the server yet; sent when there is a connection.
  waiting,
  sent,
  delivered,
  read,
  failed,
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.mine,
    required this.at,
    required this.body,
    this.urls = const [],
    this.delivery = Delivery.sent,
    this.edited = false,
    this.retracted = false,
    this.error,
    this.reactions = const [],
    this.myReaction,
    this.quote,
    this.secrecy = Secrecy.plain,
    this.starred = false,
    this.sender,
  });

  /// Who wrote it, in a group. Null when it was this account.
  final String? sender;

  final Secrecy secrecy;

  /// Marked by the user, on this device.
  final bool starred;

  final String id;
  final bool mine;
  final DateTime at;
  final String body;
  final List<String> urls;

  /// How far a message of mine got.
  final Delivery delivery;
  final bool edited;
  final bool retracted;
  final String? error;

  /// The other side's.
  final List<String> reactions;
  final String? myReaction;

  /// The message this one answers.
  final Quote? quote;
}

/// Found by a search.
typedef FoundMessage = ({String chat, ChatMessage message});

/// How a chat is kept in the list, on this device.
class ChatSettings {
  const ChatSettings({this.pinned = false, this.archived = false, this.mutedUntil});
  final bool pinned, archived;
  final DateTime? mutedUntil;

  bool get muted => mutedUntil?.isAfter(DateTime.now()) ?? false;
}

/// An edit or a deletion that is still to be sent: [body] is null for the
/// latter.
typedef WaitingChange = ({String chat, String id, String target, String? body, Quote? quote});

typedef WaitingMessage = ({String chat, String id, String body, List<String> urls, Quote? quote});

/// A person on the account's contact list.
class Contact {
  const Contact({required this.address, this.name = '', this.accepted = false, this.chosen = ''});
  final String address;

  /// As the user named them; may be empty.
  final String name;

  /// As they named themselves, for whoever has no name for them.
  final String chosen;

  /// They agreed to be a contact.
  final bool accepted;

  bool get isGroup => false;

  /// The account itself: see [Me].
  bool get isMe => false;

  String get title => name.isNotEmpty ? name : chosen.isNotEmpty ? chosen : address.split('@').first;
}

/// The account's chat with itself: notes, on all its devices.
class Me extends Contact {
  const Me(String address, {super.chosen}) : super(address: address, accepted: true);
  @override
  String get title {
    final name = super.title;
    return '${name.isEmpty ? '' : name[0].toUpperCase() + name.substring(1)} (${tr('You')})';
  }

  @override
  bool get isMe => true;
}

/// A chat with several people. [accepted] while the account is in it.
class Group extends Contact {
  const Group({required super.address, super.name, super.accepted, this.members = const {}});

  /// Everyone in it with what they may do, this account included: owner,
  /// admin or member.
  final Map<String, String> members;

  @override
  bool get isGroup => true;
  @override
  String get title => name.isNotEmpty ? name : tr('Group');

  /// May add and remove people.
  bool manages(String address) => accepted && const {'owner', 'admin'}.contains(members[address]);

  Group copyWith({String? name, bool? accepted, Map<String, String>? members}) =>
      Group(address: address, name: name ?? this.name, accepted: accepted ?? this.accepted, members: members ?? this.members);
}

/// The chats of one account, kept on this device.
///
/// The server's archive is the original. [caughtUpTo] is the last archive id
/// up to which everything is here; from there on nothing is missing. How far
/// back a chat goes is its own [olderFrom].
class ChatStore {
  ChatStore(this._db) {
    _db.execute('PRAGMA journal_mode = WAL');
    final version = _db.select('PRAGMA user_version').first.values.first! as int;
    if (version == 0) {
      _db.execute('''
        BEGIN;
        CREATE TABLE messages(
          seq INTEGER PRIMARY KEY,
          chat TEXT NOT NULL,
          mine INTEGER NOT NULL,
          id TEXT NOT NULL,
          archive_id TEXT UNIQUE,
          at INTEGER NOT NULL,
          body TEXT NOT NULL,
          url TEXT,
          delivery INTEGER NOT NULL,
          edited INTEGER NOT NULL DEFAULT 0,
          retracted INTEGER NOT NULL DEFAULT 0,
          error TEXT,
          UNIQUE(chat, mine, id)
        );
        CREATE INDEX messages_at ON messages(chat, at, seq);
        CREATE TABLE reactions(
          chat TEXT NOT NULL, target TEXT NOT NULL, mine INTEGER NOT NULL, emojis TEXT NOT NULL,
          PRIMARY KEY(chat, target, mine)
        );
        CREATE TABLE early_receipts(chat TEXT NOT NULL, id TEXT NOT NULL, PRIMARY KEY(chat, id));
        CREATE TABLE chats(
          chat TEXT PRIMARY KEY,
          read_at INTEGER NOT NULL DEFAULT 0,
          their_read_at INTEGER NOT NULL DEFAULT 0,
          older_from TEXT,
          complete INTEGER NOT NULL DEFAULT 0
        );
        CREATE TABLE pictures(address TEXT PRIMARY KEY, hash TEXT NOT NULL, png BLOB NOT NULL);
        CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT NOT NULL);
        PRAGMA user_version = 1;
        COMMIT;
      ''');
    }
    if (version < 2) {
      _db.execute('''
        BEGIN;
        ALTER TABLE messages ADD COLUMN quote_id TEXT;
        ALTER TABLE messages ADD COLUMN quote_mine INTEGER;
        ALTER TABLE messages ADD COLUMN quote_text TEXT;
        PRAGMA user_version = 2;
        COMMIT;
      ''');
    }
    if (version < 3) {
      _db.execute('''
        BEGIN;
        CREATE TABLE contacts(address TEXT PRIMARY KEY, name TEXT NOT NULL, accepted INTEGER NOT NULL);
        PRAGMA user_version = 3;
        COMMIT;
      ''');
    }
    if (version < 4) {
      _db.execute('''
        BEGIN;
        ALTER TABLE messages ADD COLUMN secrecy INTEGER NOT NULL DEFAULT 0;
        ${KeyStore.schema}
        PRAGMA user_version = 4;
        COMMIT;
      ''');
    }
    if (version < 5) {
      _db.execute('''
        BEGIN;
        CREATE TABLE changes(
          chat TEXT NOT NULL, target TEXT NOT NULL, id TEXT NOT NULL, body TEXT,
          PRIMARY KEY(chat, target)
        );
        PRAGMA user_version = 5;
        COMMIT;
      ''');
    }
    if (version < 6) {
      _db.execute('''
        BEGIN;
        ALTER TABLE chats ADD COLUMN pinned INTEGER NOT NULL DEFAULT 0;
        ALTER TABLE chats ADD COLUMN archived INTEGER NOT NULL DEFAULT 0;
        ALTER TABLE chats ADD COLUMN muted_until INTEGER NOT NULL DEFAULT 0;
        ALTER TABLE messages ADD COLUMN starred INTEGER NOT NULL DEFAULT 0;
        PRAGMA user_version = 6;
        COMMIT;
      ''');
    }
    if (version < 7) {
      // Deleted on this device only: the archive still has them.
      _db.execute('''
        BEGIN;
        CREATE TABLE forgotten(chat TEXT NOT NULL, mine INTEGER NOT NULL, id TEXT NOT NULL, PRIMARY KEY(chat, mine, id));
        PRAGMA user_version = 7;
        COMMIT;
      ''');
    }
    if (version < 8) {
      // Groups: several others in one chat. Nobody's name is '' in reactions.
      _db.execute('''
        BEGIN;
        ALTER TABLE messages ADD COLUMN sender TEXT;
        ALTER TABLE messages ADD COLUMN quote_sender TEXT;
        ALTER TABLE reactions RENAME TO reactions_old;
        CREATE TABLE reactions(
          chat TEXT NOT NULL, target TEXT NOT NULL, mine INTEGER NOT NULL, emojis TEXT NOT NULL, sender TEXT NOT NULL DEFAULT '',
          PRIMARY KEY(chat, target, mine, sender)
        );
        INSERT INTO reactions(chat, target, mine, emojis) SELECT chat, target, mine, emojis FROM reactions_old;
        DROP TABLE reactions_old;
        CREATE TABLE groups(
          address TEXT PRIMARY KEY, name TEXT NOT NULL, accepted INTEGER NOT NULL, members TEXT NOT NULL,
          up_to TEXT, since INTEGER NOT NULL
        );
        PRAGMA user_version = 8;
        COMMIT;
      ''');
    }
    if (version < 9) {
      // For messages that disappeared, until version 13.
      _db.execute('''
        BEGIN;
        ALTER TABLE messages ADD COLUMN timer INTEGER;
        ALTER TABLE chats ADD COLUMN timer INTEGER;
        ALTER TABLE chats ADD COLUMN timer_at INTEGER NOT NULL DEFAULT 0;
        PRAGMA user_version = 9;
        COMMIT;
      ''');
    }
    if (version < 10) {
      _db.execute('''
        BEGIN;
        ALTER TABLE omemo_prekeys ADD COLUMN used_at INTEGER;
        PRAGMA user_version = 10;
        COMMIT;
      ''');
    }
    if (version < 11) {
      _db.execute('BEGIN; ${KeyStore.schema11}');
      _correctTimes();
      // Of devices that were not verified: that no longer means anything.
      _db.execute('UPDATE messages SET secrecy = ${Secrecy.encrypted.index} WHERE secrecy = ${Secrecy.unverified.index}; '
          'PRAGMA user_version = 11; COMMIT;');
    }
    if (version < 12) {
      _db.execute('''
        BEGIN;
        CREATE TABLE previews(chat TEXT NOT NULL, mine INTEGER NOT NULL, id TEXT NOT NULL, json TEXT NOT NULL, PRIMARY KEY(chat, mine, id));
        CREATE TRIGGER preview_gone AFTER DELETE ON messages BEGIN
          DELETE FROM previews WHERE chat = OLD.chat AND mine = OLD.mine AND id = OLD.id;
        END;
        CREATE TRIGGER preview_retracted AFTER UPDATE OF retracted ON messages WHEN NEW.retracted = 1 BEGIN
          DELETE FROM previews WHERE chat = NEW.chat AND mine = NEW.mine AND id = NEW.id;
        END;
        PRAGMA user_version = 12;
        COMMIT;
      ''');
    }
    if (version < 14) {
      _db.execute('CREATE TABLE IF NOT EXISTS chosen_names(address TEXT PRIMARY KEY, name TEXT NOT NULL)');
    }
    if (version < 13) {
      _db.execute('''
        BEGIN;
        ALTER TABLE messages DROP COLUMN timer;
        ALTER TABLE chats DROP COLUMN timer;
        ALTER TABLE chats DROP COLUMN timer_at;
        PRAGMA user_version = 13;
        COMMIT;
      ''');
    }
    if (version < 14) _db.execute('PRAGMA user_version = 14');
    if (version < 15) {
      // Who in a group has all messages until up_to, or has read them, and
      // since when.
      _db.execute('''
        BEGIN;
        CREATE TABLE seen(
          chat TEXT NOT NULL, member TEXT NOT NULL, read INTEGER NOT NULL, up_to INTEGER NOT NULL, at INTEGER NOT NULL,
          PRIMARY KEY(chat, member, read, up_to)
        );
        PRAGMA user_version = 15;
        COMMIT;
      ''');
    }
    keys.forgetUsed(DateTime.now());
  }

  final Database _db;

  /// Messages that came live had the time of their arrival here, and so could
  /// be in the wrong order. What was read stays read.
  void _correctTimes() {
    final read = {for (final r in _db.select('SELECT chat, read_at, their_read_at FROM chats')) r['chat'] as String: r};
    for (final r in _db.select('SELECT seq, chat, mine, at, archive_id FROM messages WHERE archive_id IS NOT NULL')) {
      final at = Incoming.timeOfId(r['archive_id'] as String)?.millisecondsSinceEpoch;
      if (at == null || at == r['at']) continue;
      _db.execute('UPDATE messages SET at = ? WHERE seq = ?', [at, r['seq']]);
      final column = r['mine'] == 1 ? 'their_read_at' : 'read_at';
      if (r['at'] as int <= (read[r['chat']]?[column] as int? ?? 0)) {
        _db.execute('UPDATE chats SET $column = max($column, ?) WHERE chat = ?', [at, r['chat']]);
      }
    }
  }

  late final keys = KeyStore(_db);

  void close() => _db.close();

  T _together<T>(T Function() work) {
    _db.execute('BEGIN');
    try {
      final r = work();
      _db.execute('COMMIT');
      return r;
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  String? _meta(String key) => _db.select('SELECT value FROM meta WHERE key = ?', [key]).firstOrNull?['value'] as String?;
  void _setMeta(String key, String value) =>
      _db.execute('INSERT INTO meta VALUES(?, ?) ON CONFLICT DO UPDATE SET value = excluded.value', [key, value]);

  /// What the user doesn't want others to see of them, nor then sees of them.
  bool get hidesOnline => _meta('hides_online') == '1';
  set hidesOnline(bool on) => _setMeta('hides_online', on ? '1' : '0');
  bool get hidesRead => _meta('hides_read') == '1';
  set hidesRead(bool on) => _setMeta('hides_read', on ? '1' : '0');

  // ---------------------------------------- see HistorySync

  /// Since when this device waits for the older messages of the others.
  DateTime? get historyAsked => DateTime.tryParse(_meta('history asked') ?? '');
  set historyAsked(DateTime? at) => _setMeta('history asked', at?.toIso8601String() ?? '');

  /// Whether new devices get them from this one without a question.
  bool get givesHistory => _meta('gives history') == '1';
  set givesHistory(bool on) => _setMeta('gives history', on ? '1' : '0');

  /// What the user said to a device, and when that one had asked.
  ({bool yes, DateTime asked})? historyAnswer(int device) => switch (_json('history answers')['$device']) {
        [final bool yes, final String at] => (yes: yes, asked: DateTime.parse(at)),
        _ => null,
      };
  void setHistoryAnswer(int device, {required bool yes, required DateTime asked}) =>
      _setMeta('history answers', jsonEncode({..._json('history answers'), '$device': [yes, asked.toIso8601String()]}));

  /// What was given to this device and is not taken in yet, by its name in the list.
  Map<String, String> get historyParts => _json('history parts').cast<String, String>();
  void keepHistoryPart(String name, String text) => _setMeta('history parts', jsonEncode({...historyParts, name: text}));
  void dropHistoryPart(String name) => _setMeta('history parts', jsonEncode(historyParts..remove(name)));

  /// The devices that still get files from this one, and which they have.
  List<int> get historyFilesFor => [for (final id in _json('history files').keys) int.parse(id)];
  Set<String> historyFilesSent(int device) => {...(_json('history files')['$device'] as List? ?? const []).cast<String>()};
  void startHistoryFiles(int device) => addHistoryFilesSent(device, const []);
  void addHistoryFilesSent(int device, List<String> names) =>
      _setMeta('history files', jsonEncode({..._json('history files'), '$device': [...historyFilesSent(device), ...names]}));
  void endHistoryFiles(int device) => _setMeta('history files', jsonEncode(_json('history files')..remove('$device')));

  /// The devices whose messages and this one's are to be the same.
  Set<int> get historyPeers => {
        for (final MapEntry(:key, :value) in _json('history answers').entries)
          if (value case [true, _]) int.parse(key),
      };

  /// When this one last told [device] what it has.
  DateTime? levelled(int device) => DateTime.tryParse('${_json('history levelled')['$device']}');
  void setLevelled(int device, DateTime at) =>
      _setMeta('history levelled', jsonEncode({..._json('history levelled'), '$device': at.toIso8601String()}));

  /// What [device] had of a month, and what was here, when that was sent to it.
  /// As long as both stay so, one of them doesn't want the rest.
  Map<String, String> levelSent(int device) => _json('history level $device').cast<String, String>();
  void addLevelSent(int device, Map<String, String> sent) => _setMeta('history level $device', jsonEncode({...levelSent(device), ...sent}));

  /// The user removed the files from this device then: these are not wanted again.
  DateTime? get filesRemoved => DateTime.tryParse(_meta('files removed') ?? '');
  set filesRemoved(DateTime? at) => _setMeta('files removed', at?.toIso8601String() ?? '');

  Map<String, Object?> _json(String key) => jsonDecode(_meta(key) ?? '{}') as Map<String, Object?>;

  bool get hasReadableMessages => _db.select('SELECT 1 FROM messages WHERE secrecy <> ? LIMIT 1', [Secrecy.unreadable.index]).isNotEmpty;

  /// The addresses of encrypted files in messages from before then.
  Iterable<String> sealedFiles({required DateTime before, DateTime? after}) => [
        for (final r in _db.select('SELECT url FROM messages WHERE url IS NOT NULL AND retracted = 0 AND at < ? AND at >= ?',
            [before.millisecondsSinceEpoch, after?.millisecondsSinceEpoch ?? 0]))
          for (final url in _split(r['url'])) if (url.startsWith('aesgcm://')) url,
      ];

  /// Whether links are looked at before they are sent.
  bool get noPreviews => _meta('no_previews') == '1';
  set noPreviews(bool on) => _setMeta('no_previews', on ? '1' : '0');

  /// What goes with a link in a message, as JSON. Empty when it was taken away.
  String? preview(String chat, String id, {required bool mine}) => _db.select(
      'SELECT json FROM previews WHERE chat = ? AND mine = ? AND id = ?', [chat, mine ? 1 : 0, id]).firstOrNull?['json'] as String?;

  /// Only of a message that is here and was not taken back.
  void setPreview(String chat, String id, String json, {required bool mine}) => _db.execute(
      'INSERT OR IGNORE INTO previews SELECT chat, mine, id, ? FROM messages WHERE chat = ? AND mine = ? AND id = ? AND retracted = 0',
      [json, chat, mine ? 1 : 0, id]);

  /// Takes it away, also for when the message is read again from the archive.
  void dropPreview(String chat, String id, {required bool mine}) => _db.execute(
      "INSERT INTO previews VALUES(?, ?, ?, '') ON CONFLICT DO UPDATE SET json = ''", [chat, mine ? 1 : 0, id]);

  /// What the picture bot can do, and what was chosen of it, as JSON.
  String? pictureMenu(String chat) => _meta('menu $chat');
  void setPictureMenu(String chat, String json) => _setMeta('menu $chat', json);
  bool showsHiddenLoras(String chat) => _meta('hidden loras $chat') == '1';
  void setShowsHiddenLoras(String chat, bool on) => _setMeta('hidden loras $chat', on ? '1' : '0');
  String? pictureOptions(String chat) => _meta('options $chat');
  void setPictureOptions(String chat, String json) => _setMeta('options $chat', json);

  /// The chats that this device leaves out: it keeps nothing of them.
  late final Set<String> hidden = {...jsonDecode(_meta('hidden chats') ?? '[]') as List};

  /// Also deletes what is here of [chat], even what was still to be sent.
  void hide(String chat) => _together(() {
        hidden.add(chat);
        _setMeta('hidden chats', jsonEncode([...hidden]));
        _dropped.addAll([for (final r in _db.select('SELECT url FROM messages WHERE chat = ? AND url IS NOT NULL', [chat])) ..._split(r['url'])]);
        for (final table in ['messages', 'reactions', 'changes', 'early_receipts', 'forgotten', 'chats', 'seen']) {
          _db.execute('DELETE FROM $table WHERE chat = ?', [chat]);
        }
        _db.execute('DELETE FROM meta WHERE key IN (?, ?, ?, ?)', ['menu $chat', 'options $chat', 'hidden loras $chat', 'before $chat']);
      });

  /// From here on. What came meanwhile could mostly not be read any more.
  void unhide(String chat) => _together(() {
        hidden.remove(chat);
        _setMeta('hidden chats', jsonEncode([...hidden]));
        _chat(chat);
        _db.execute('UPDATE chats SET complete = 1 WHERE chat = ?', [chat]);
      });

  String? get caughtUpTo => _meta('caught_up_to');

  /// Starts keeping up from here. Older messages count as read. [asks]: a new
  /// device wants those from the others.
  void startFrom(String archiveId, DateTime now, {bool asks = false}) => _together(() {
        _setMeta('caught_up_to', archiveId);
        if (_meta('since') != null) return;
        _setMeta('since', '${now.millisecondsSinceEpoch}');
        if (asks) historyAsked = now;
      });

  /// Takes in messages, oldest first, and notes [caughtUpTo] with them. [and]
  /// is saved together with them.
  void addAll(Iterable<Incoming> messages, {String? caughtUpTo, void Function()? and}) => _together(() {
        messages.forEach(_add);
        and?.call();
        if (caughtUpTo != null) _setMeta('caught_up_to', caughtUpTo);
      });

  /// Takes in a page of a chat's older messages.
  void addOlder(String chat, Iterable<Incoming> messages, {String? from, required bool complete, void Function()? and}) => _together(() {
        messages.forEach(_add);
        and?.call();
        _chat(chat);
        _db.execute('UPDATE chats SET older_from = coalesce(?, older_from), complete = ? WHERE chat = ?',
            [from, complete ? 1 : 0, chat]);
      });

  /// Forgets all but what is starred or still has to be sent: the archive no longer goes
  /// back to where this device was.
  void startOver() => _together(() {
        _db
          ..execute('DELETE FROM messages WHERE starred = 0 AND chat NOT IN (SELECT address FROM groups) AND delivery NOT IN (?, ?)', [Delivery.waiting.index, Delivery.failed.index])
          ..execute('DELETE FROM reactions WHERE chat NOT IN (SELECT address FROM groups)')
          ..execute('DELETE FROM early_receipts')
          ..execute('UPDATE chats SET older_from = NULL, complete = 0')
          ..execute("DELETE FROM meta WHERE key = 'caught_up_to'");
      });

  /// Leaves nothing behind on the device.
  /// Where the files of all messages are.
  Iterable<String> files() => [for (final r in _db.select('SELECT url FROM messages WHERE url IS NOT NULL')) ..._split(r['url'])];

  void wipe() {
    _together(() {
      for (final table in ['messages', 'previews', 'forgotten', 'changes', 'reactions', 'early_receipts', 'chats', 'pictures', 'contacts', 'chosen_names', 'groups', 'seen', 'meta', ...KeyStore.tables]) {
        _db.execute('DELETE FROM $table');
      }
    });
    _db
      ..execute('VACUUM')
      ..execute('PRAGMA wal_checkpoint(TRUNCATE)');
  }

  void _chat(String chat) => _db.execute('INSERT OR IGNORE INTO chats(chat) VALUES(?)', [chat]);

  void _add(Incoming m) {
    final id = m.id ?? m.archiveId;
    final at = m.at.millisecondsSinceEpoch;
    if (m.cleared case (:final chat, at: final until, :final live)?) return _clear(chat, until, live: live);
    if (m.error != null) {
      _db.execute('UPDATE messages SET delivery = ?, error = ? WHERE chat = ? AND mine = 1 AND id = ?',
          [Delivery.failed.index, m.error, m.chat, id]);
      return;
    }
    if (m.received case final target?) {
      if (m.mine) return;
      // Written here, it has this device's time. With a clock that is ahead it
      // would come after the answer.
      _db.execute('UPDATE messages SET delivery = ?, at = CASE WHEN archive_id IS NULL THEN min(at, ?) ELSE at END '
          'WHERE chat = ? AND mine = 1 AND id = ?',
          [Delivery.delivered.index, at, m.chat, target]);
      // Read backwards, a chat gives the receipt before the message.
      if (_db.updatedRows == 0) _db.execute('INSERT OR IGNORE INTO early_receipts VALUES(?, ?)', [m.chat, target]);
      return;
    }
    if (m.got ?? (m.sender == null ? null : m.displayed) case final target?) {
      final known = _db.select('SELECT at FROM messages WHERE chat = ? AND id = ?', [m.chat, target]).firstOrNull;
      _db.execute('INSERT INTO seen VALUES(?, ?, ?, ?, ?) ON CONFLICT DO UPDATE SET at = min(at, excluded.at)',
          [m.chat, m.sender, m.got == null ? 1 : 0, known?['at'] ?? at, at]);
      return;
    }
    if (m.displayed case final target?) {
      _chat(m.chat);
      final known = _db.select(
          'SELECT at FROM messages WHERE chat = ? AND id = ? AND mine = ?', [m.chat, target, m.mine ? 0 : 1]).firstOrNull;
      final column = m.mine ? 'read_at' : 'their_read_at';
      _db.execute('UPDATE chats SET $column = max($column, ?) WHERE chat = ?', [known?['at'] ?? at, m.chat]);
      return;
    }
    if (m.reactsTo case final target?) {
      _db.execute(
          'INSERT INTO reactions(chat, target, mine, emojis, sender) VALUES(?, ?, ?, ?, ?) ON CONFLICT DO UPDATE SET emojis = excluded.emojis',
          [m.chat, target, m.mine ? 1 : 0, m.reactions.join('\n'), m.sender ?? '']);
      return;
    }
    if (m.retracts case final target?) {
      _db.execute("UPDATE messages SET retracted = 1, body = '', url = NULL WHERE chat = ? AND mine = ? AND id = ? AND sender IS ?",
          [m.chat, m.mine ? 1 : 0, target, m.sender]);
      if (_db.updatedRows > 0) return;
      // Read backwards, a chat gives this before the message.
      _insert(Incoming(chat: m.chat, mine: m.mine, at: m.at, sender: m.sender), target, at);
      _db.execute('UPDATE messages SET retracted = 1 WHERE chat = ? AND mine = ? AND id = ? AND sender IS ?',
          [m.chat, m.mine ? 1 : 0, target, m.sender]);
      return;
    }
    if (id == null || m.body.isEmpty && m.urls.isEmpty && m.secrecy != Secrecy.unreadable) return;
    if (m.replaces case final target?) {
      if (m.secrecy == Secrecy.unreadable) return; // rather the text it had
      final had = _db.select('SELECT url FROM messages WHERE chat = ? AND mine = ? AND id = ? AND retracted = 0 AND sender IS ? AND url IS NOT NULL',
          [m.chat, m.mine ? 1 : 0, target, m.sender]).firstOrNull;
      if (had != null) _dropped.addAll(_split(had['url']).where((u) => !m.urls.contains(u)));
      // The same text again: it only goes without its preview from now on.
      final same = _db.select('SELECT 1 FROM messages WHERE chat = ? AND mine = ? AND id = ? AND sender IS ? AND body = ?',
          [m.chat, m.mine ? 1 : 0, target, m.sender, m.body]).isNotEmpty;
      if (same) dropPreview(m.chat, target, mine: m.mine);
      _db.execute(
          'UPDATE messages SET edited = edited OR body <> ?1, body = ?1, url = ?2, secrecy = ?3 WHERE chat = ?4 AND mine = ?5 AND id = ?6 AND retracted = 0 AND sender IS ?7',
          [m.body, _lines(m.urls), m.secrecy.index, m.chat, m.mine ? 1 : 0, target, m.sender]);
      if (_db.updatedRows > 0) return;
      final gone = _db.select('SELECT 1 FROM messages WHERE chat = ? AND mine = ? AND id = ?',
          [m.chat, m.mine ? 1 : 0, target]).isNotEmpty;
      if (gone) return;
      _insert(m, target, at, edited: true);
      return;
    }
    _insert(m, id, at);
    if (m.preview case final preview?) {
      // Read backwards, a chat gives the same text without the preview first.
      final gone = _db.select('SELECT 1 FROM messages WHERE chat = ? AND mine = ? AND id = ? AND edited = 1 AND body = ?', [m.chat, m.mine ? 1 : 0, id, m.body]).isNotEmpty;
      gone ? dropPreview(m.chat, id, mine: m.mine) : setPreview(m.chat, id, preview, mine: m.mine);
      if (gone) _db.execute('UPDATE messages SET edited = 0 WHERE chat = ? AND mine = ? AND id = ?', [m.chat, m.mine ? 1 : 0, id]);
    }
  }

  /// The chat was emptied on the server. What is still to be sent stays.
  void _clear(String chat, DateTime until, {required bool live}) {
    final at = until.millisecondsSinceEpoch;
    // Live, all that is here is older, whatever this device's clock says.
    final gone = 'FROM messages WHERE chat = ? AND delivery NOT IN (${Delivery.waiting.index}, ${Delivery.failed.index})${live ? '' : ' AND at <= $at'}';
    final last = _db.select('SELECT coalesce(max(CASE WHEN NOT mine THEN at END), max(at)) AS at $gone', [chat]).single['at'] as int?;
    if (last != null) _setMeta('before $chat', '$last');
    _dropped.addAll([for (final r in _db.select('SELECT url $gone AND url IS NOT NULL', [chat])) ..._split(r['url'])]);
    _db
      ..execute('DELETE $gone', [chat])
      ..execute('DELETE FROM early_receipts WHERE chat = ?', [chat]);
    for (final table in ['reactions', 'changes']) {
      _db.execute('DELETE FROM $table WHERE chat = ?1 AND target NOT IN (SELECT id FROM messages WHERE chat = ?1)', [chat]);
    }
    if (at > (_clearedAt(chat) ?? 0)) {
      _setMeta('cleared $chat', '$at');
      _db.execute('DELETE FROM meta WHERE key IN (?, ?)', ['options $chat', 'hidden loras $chat']);
    }
  }

  /// When the last of the cleared messages came, one of theirs if there was
  /// any. Null when this device had none: then [clearedAt] is all it knows.
  DateTime? lastCleared(String chat) => _time(int.tryParse(_meta('before $chat') ?? ''));

  DateTime? clearedAt(String chat) => _time(_clearedAt(chat));

  static DateTime? _time(int? at) => at == null ? null : DateTime.fromMillisecondsSinceEpoch(at, isUtc: true);

  int? _clearedAt(String chat) => int.tryParse(_meta('cleared $chat') ?? '');

  /// The files of messages that were cleared or have others now, once.
  List<String> takeDropped() {
    final urls = [..._dropped];
    _dropped.clear();
    return urls;
  }

  final _dropped = <String>[];

  /// The files in a chat, and which of those are in another chat too.
  ({Set<String> all, Set<String> shared}) filesOf(String chat) {
    final here = <String>{}, elsewhere = <String>{};
    for (final r in _db.select('SELECT chat, url FROM messages WHERE url IS NOT NULL')) {
      (r['chat'] == chat ? here : elsewhere).addAll(_split(r['url']));
    }
    return (all: here, shared: here.intersection(elsewhere));
  }

  void _insert(Incoming m, String id, int at, {bool edited = false}) {
    if (_forgotten(m.chat, m.mine, id)) return;
    final early = m.mine && _db.select('SELECT 1 FROM early_receipts WHERE chat = ? AND id = ?', [m.chat, id]).isNotEmpty;
    // The same message again: a copy from the archive has the server's time,
    // and shows that a message still waiting here did arrive.
    if (m.archiveId != null &&
        _db.select('SELECT 1 FROM messages WHERE archive_id = ?', [m.archiveId]).isNotEmpty) {
      return;
    }
    _db.execute(
      'INSERT INTO messages(chat, mine, id, archive_id, at, body, url, delivery, edited, quote_id, quote_mine, quote_text, quote_sender, secrecy, sender) '
      'VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) '
      'ON CONFLICT(chat, mine, id) DO UPDATE SET archive_id = coalesce(archive_id, excluded.archive_id), '
      'at = CASE WHEN excluded.archive_id IS NULL THEN at ELSE excluded.at END, '
      'delivery = CASE WHEN delivery = ${Delivery.waiting.index} THEN excluded.delivery ELSE delivery END',
      [
        m.chat, m.mine ? 1 : 0, id, edited ? null : m.archiveId, at, m.body, _lines(m.urls),
        (early ? Delivery.delivered : Delivery.sent).index, edited ? 1 : 0,
        ..._quoted(m.quote), m.secrecy.index, m.sender,
      ],
    );
  }

  /// A message written here.
  void addWaiting(String chat, String id, String body, DateTime at, {List<String> urls = const [], Quote? quote, bool encrypted = false}) => _db.execute(
        'INSERT INTO messages(chat, mine, id, at, body, url, delivery, quote_id, quote_mine, quote_text, quote_sender, secrecy) '
        'VALUES(?, 1, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [chat, id, at.millisecondsSinceEpoch, body, _lines(urls), Delivery.waiting.index, ..._quoted(quote), (encrypted ? Secrecy.encrypted : Secrecy.plain).index],
      );

  static List<Object?> _quoted(Quote? q) => q == null ? const [null, null, null, null] : [q.id, q.mine ? 1 : 0, q.text, q.sender];
  static Quote? _quote(Row r) => r['quote_id'] == null
      ? null
      : Quote(id: r['quote_id'] as String, mine: r['quote_mine'] == 1, text: r['quote_text'] as String? ?? '', sender: r['quote_sender'] as String?);

  /// Something is in this chat that can be read here.
  bool hasReadable(String chat) =>
      _db.select('SELECT 1 FROM messages WHERE chat = ? AND secrecy <> ? LIMIT 1', [chat, Secrecy.unreadable.index]).isNotEmpty;

  /// Whether this is the last message written by this account in the chat.
  bool isNewest(String chat, ChatMessage m) =>
      _db.select('SELECT id FROM messages WHERE chat = ? AND mine = 1 ORDER BY at DESC, seq DESC LIMIT 1', [chat]).firstOrNull?['id'] == m.id;

  /// How many messages are newer than this one. Null when it isn't here.
  int? newerThan(String chat, String id, {required bool mine}) => _db.select(
      'SELECT (SELECT count(*) FROM messages n WHERE n.chat = m.chat AND (n.at, n.seq) > (m.at, m.seq)) AS n '
      'FROM messages m WHERE m.chat = ? AND m.id = ? AND m.mine = ?',
      [chat, id, mine ? 1 : 0]).firstOrNull?['n'] as int?;

  List<WaitingMessage> waiting() => [
        for (final r in _db.select('SELECT * FROM messages WHERE delivery = ? AND retracted = 0 ORDER BY seq', [Delivery.waiting.index]))
          (chat: r['chat'] as String, id: r['id'] as String, body: r['body'] as String, urls: _split(r['url']), quote: _quote(r)),
      ];

  /// Changes a message written here, or with null takes it back. The others
  /// hear of it through [changes].
  void change(String chat, String target, String id, String? body) => _together(() {
        _db.execute(
            body == null
                ? "UPDATE messages SET retracted = 1, body = '', url = NULL WHERE chat = ? AND mine = 1 AND id = ? AND retracted = 0"
                : 'UPDATE messages SET edited = edited OR body <> ?1, body = ?1 WHERE chat = ?2 AND mine = 1 AND id = ?3 AND retracted = 0',
            [?body, chat, target]);
        if (_db.updatedRows == 0) return;
        _db.execute('INSERT OR REPLACE INTO changes(chat, target, id, body) VALUES(?, ?, ?, ?)', [chat, target, id, body]);
      });

  /// A message written here or on another device of the account.
  ChatMessage? mine(String chat, String id) => switch (_db.select(
        'SELECT m.*, NULL AS theirs, NULL AS ours, NULL AS changing FROM messages m WHERE chat = ? AND mine = 1 AND id = ?', [chat, id]).firstOrNull) {
        null => null,
        final r => _read(r, 0),
      };

  static const _columns = [
    'chat', 'mine', 'id', 'archive_id', 'at', 'body', 'url', 'delivery', 'edited', 'retracted', //
    'quote_id', 'quote_mine', 'quote_text', 'secrecy', 'starred', 'sender', 'quote_sender',
  ];

  /// What a backup holds of the chats. Not what still has to be sent: it would
  /// go out twice.
  /// [months]: only these, as [months] calls them, and nothing about the chats.
  Map<String, Object?> export({Set<String>? months}) {
    final messages = [
      for (final r in _db.select('SELECT ${_columns.join(', ')} FROM messages WHERE delivery NOT IN (?, ?) AND secrecy <> ?',
          [Delivery.waiting.index, Delivery.failed.index, Secrecy.unreadable.index]))
        if (months == null || months.contains(_month(r['chat'] as String, r['at'] as int))) r.values,
    ];
    final there = months == null ? null : {for (final m in messages) (m[0], m[2])};
    return {
        'messages': messages,
        'reactions': [
          for (final r in _db.select('SELECT chat, target, mine, emojis, sender FROM reactions'))
            if (there == null || there.contains((r['chat'], r['target']))) r.values,
        ],
        'chats': [if (months == null) for (final r in _db.select('SELECT chat, read_at, their_read_at, pinned, archived FROM chats')) r.values],
      };
  }

  static String _month(String chat, int at) => '$chat ${DateTime.fromMillisecondsSinceEpoch(at, isUtc: true).toIso8601String().substring(0, 7)}';

  /// What is here of each chat and month from before [until]: the same on two
  /// devices that have the same messages.
  Map<String, String> months({required DateTime until}) {
    final ids = <String, List<String>>{};
    for (final r in _db.select('SELECT chat, mine, id, at FROM messages WHERE delivery NOT IN (?, ?) AND secrecy <> ? AND at < ? ORDER BY mine, id',
        [Delivery.waiting.index, Delivery.failed.index, Secrecy.unreadable.index, until.millisecondsSinceEpoch])) {
      (ids[_month(r['chat'] as String, r['at'] as int)] ??= []).add('${r['mine']}${r['id']}');
    }
    return {
      for (final MapEntry(:key, :value) in ids.entries)
        key: base64.encode(const DartSha256().hashSync(utf8.encode(value.join('\n'))).bytes.sublist(0, 9)),
    };
  }

  /// Adds what [export] gave to what is here, which wins. Returns how many
  /// messages were new. Throws [FormatException].
  int import(Map<String, Object?> from) {
    // [older]: how much of a row an earlier version of the app wrote.
    List<List<Object?>> rows(String what, int length, int older, [Object? missing]) {
      final all = from[what];
      if (all is! List) throw const FormatException();
      return [for (final r in all) if (r is List && r.length >= older && r.length <= length) [...r, for (var i = r.length; i < length; i++) missing] else throw const FormatException()];
    }

    final messages = rows('messages', _columns.length, 15), reactions = rows('reactions', 5, 4, ''), chats = rows('chats', 5, 5);
    try {
      return _together(() {
        final before = _db.select('SELECT count(*) AS n FROM messages WHERE secrecy <> ?', [Secrecy.unreadable.index]).first['n'] as int;
        for (final m in messages) {
          if (hidden.contains(m[0])) continue;
          if (_forgotten(m[0]! as String, m[1] == 1, m[2]! as String)) continue;
          if ((m[_columns.indexOf('at')]! as int) <= (_clearedAt(m[0]! as String) ?? 0)) continue;
          // This device may have it, but not be able to read it.
          _db
            ..execute('DELETE FROM messages WHERE secrecy = ? AND (archive_id = ? OR chat = ? AND mine = ? AND id = ?)',
                [Secrecy.unreadable.index, m[3], m[0], m[1], m[2]])
            ..execute('INSERT OR IGNORE INTO messages(${_columns.join(', ')}) VALUES(${_columns.map((_) => '?').join(', ')})', m);
        }
        for (final r in reactions) {
          _db.execute('INSERT OR IGNORE INTO reactions(chat, target, mine, emojis, sender) VALUES(?, ?, ?, ?, ?)', r);
        }
        for (final [chat, read, theirs, pinned, archived] in chats) {
          _chat(chat! as String);
          _db.execute(
              'UPDATE chats SET read_at = max(read_at, ?), their_read_at = max(their_read_at, ?), '
              'pinned = max(pinned, ?), archived = max(archived, ?) WHERE chat = ?',
              [read, theirs, pinned, archived, chat]);
        }
        return (_db.select('SELECT count(*) AS n FROM messages WHERE secrecy <> ?', [Secrecy.unreadable.index]).first['n'] as int) - before;
      });
    } on SqliteException {
      throw const FormatException();
    } on TypeError {
      throw const FormatException();
    }
  }

  /// For the chats that differ from the usual.
  Map<String, ChatSettings> settings() => {
        for (final r in _db.select('SELECT * FROM chats WHERE pinned = 1 OR archived = 1 OR muted_until > 0'))
          r['chat'] as String: ChatSettings(
            pinned: r['pinned'] == 1,
            archived: r['archived'] == 1,
            mutedUntil: r['muted_until'] == 0 ? null : DateTime.fromMillisecondsSinceEpoch(r['muted_until'] as int),
          ),
      };

  void arrange(String chat, {bool? pinned, bool? archived, DateTime? mutedUntil}) => _together(() {
        _chat(chat);
        _db.execute(
            'UPDATE chats SET pinned = coalesce(?, pinned), archived = coalesce(?, archived), '
            'muted_until = coalesce(?, muted_until) WHERE chat = ?',
            [
              if (pinned == null) null else pinned ? 1 : 0,
              if (archived == null) null else archived ? 1 : 0,
              mutedUntil?.millisecondsSinceEpoch,
              chat,
            ]);
      });

  void forget(String chat, ChatMessage m) => _together(() {
        final which = [chat, m.mine ? 1 : 0, m.id];
        _db
          ..execute('INSERT OR IGNORE INTO forgotten VALUES(?, ?, ?)', which)
          ..execute('DELETE FROM messages WHERE chat = ? AND mine = ? AND id = ?', which);
      });

  bool _forgotten(String chat, bool mine, String id) =>
      _db.select('SELECT 1 FROM forgotten WHERE chat = ? AND mine = ? AND id = ?', [chat, mine ? 1 : 0, id]).isNotEmpty;

  /// Those with files, newest first.
  List<ChatMessage> withFiles(String chat) => [
        for (final r in _db.select('SELECT m.*, NULL AS theirs, NULL AS ours, NULL AS changing FROM messages m '
            'WHERE chat = ? AND url IS NOT NULL AND retracted = 0 ORDER BY at DESC, seq DESC', [chat]))
          _read(r, 0),
      ];

  void star(String chat, ChatMessage m, bool on) => _db.execute(
      'UPDATE messages SET starred = ? WHERE chat = ? AND mine = ? AND id = ?', [on ? 1 : 0, chat, m.mine ? 1 : 0, m.id]);

  /// The starred messages of these chats, newest first.
  List<FoundMessage> starred(Set<String> chats) => [
        for (final r in _db.select('SELECT m.*, NULL AS theirs, NULL AS ours, NULL AS changing FROM messages m '
            'WHERE starred = 1 AND retracted = 0 ORDER BY at DESC, seq DESC'))
          if (chats.contains(r['chat'])) (chat: r['chat'] as String, message: _read(r, 0)),
      ];

  /// The newest messages of these chats that contain [words], in lower case.
  /// SQLite only knows the case of plain letters, so it is done here.
  List<FoundMessage> search(String words, Set<String> chats, {int most = 100}) {
    final all = _db.prepare('SELECT m.*, NULL AS theirs, NULL AS ours, NULL AS changing FROM messages m '
        "WHERE retracted = 0 AND body <> '' AND body NOT LIKE 'geo:%' AND substr(body, 1, 2) <> ? ORDER BY at DESC, seq DESC");
    try {
      final found = <FoundMessage>[];
      final rows = all.selectCursor([GameMessage.hidden]);
      while (found.length < most && rows.moveNext()) {
        final r = rows.current;
        if (!chats.contains(r['chat'])) continue;
        final urls = _split(r['url']);
        final text = (r['body'] as String).split('\n').where((l) => !urls.contains(l.trim())).join('\n');
        if (text.toLowerCase().contains(words)) found.add((chat: r['chat'] as String, message: _read(r, 0)));
      }
      return found;
    } finally {
      all.close();
    }
  }

  /// Waiting, or turned away.
  bool isUnsent(String chat, String id) => _db.select(
      'SELECT 1 FROM messages WHERE chat = ? AND id = ? AND mine = 1 AND delivery IN (?, ?)',
      [chat, id, Delivery.waiting.index, Delivery.failed.index]).isNotEmpty;

  /// For a message that never went out.
  void rewrite(String chat, String id, String body) =>
      _db.execute('UPDATE messages SET body = ? WHERE chat = ? AND mine = 1 AND id = ?', [body, chat, id]);
  void drop(String chat, String id) =>
      _db.execute('DELETE FROM messages WHERE chat = ? AND mine = 1 AND id = ?', [chat, id]);

  List<WaitingChange> changes() => [
        for (final r in _db.select('SELECT c.*, m.quote_id, m.quote_mine, m.quote_text, m.quote_sender FROM changes c '
            'LEFT JOIN messages m ON m.chat = c.chat AND m.id = c.target AND m.mine = 1 ORDER BY c.rowid'))
          (chat: r['chat'] as String, id: r['id'] as String, target: r['target'] as String, body: r['body'] as String?, quote: _quote(r)),
      ];

  /// How a message written here goes out.
  void setEncrypted(String chat, String id, {required bool encrypted}) => _db.execute(
      'UPDATE messages SET secrecy = ? WHERE chat = ? AND mine = 1 AND id = ?',
      [(encrypted ? Secrecy.encrypted : Secrecy.plain).index, chat, id]);

  /// A message written here can't go out.
  void fail(String chat, String id, String why) => _db.execute(
      'UPDATE messages SET delivery = ?, error = ? WHERE chat = ? AND mine = 1 AND id = ? AND delivery = ?',
      [Delivery.failed.index, why, chat, id, Delivery.waiting.index]);

  /// The message is here, and could be read.
  bool has(Incoming m) => _db.select(
      'SELECT 1 FROM messages WHERE (archive_id = ? OR chat = ? AND mine = ? AND id = ?) AND secrecy <> ?',
      [m.archiveId, m.chat, m.mine ? 1 : 0, m.id, Secrecy.unreadable.index]).isNotEmpty;

  /// Written here, a message has this device's time until it comes back from
  /// the group. The others' have the server's: an answer could come first.
  void timed(Incoming m) {
    if (!m.mine) return;
    _db.execute('UPDATE messages SET archive_id = ?, at = ? WHERE chat = ? AND mine = 1 AND id = ? AND archive_id IS NULL',
        [m.archiveId, m.at.millisecondsSinceEpoch, m.chat, m.id]);
  }

  /// True when that changed anything.
  bool confirm(String id) {
    _db.execute('UPDATE messages SET delivery = ? WHERE id = ? AND mine = 1 AND delivery = ?',
        [Delivery.sent.index, id, Delivery.waiting.index]);
    if (_db.updatedRows > 0) {
      return true;
    }
    _db.execute('DELETE FROM changes WHERE id = ?', [id]);
    return _db.updatedRows > 0;
  }

  void retry(String chat, String id) => _db.execute(
      'UPDATE messages SET delivery = ?, error = NULL WHERE chat = ? AND id = ? AND mine = 1 AND delivery = ?',
      [Delivery.waiting.index, chat, id, Delivery.failed.index]);

  void react(String chat, String target, String? emoji) => _add(Incoming(
      chat: chat, mine: true, at: DateTime.now().toUtc(), reactsTo: target, reactions: [?emoji]));

  /// Another number after anything was written.
  int get version => _db.select('SELECT total_changes() AS n').first['n'] as int;

  /// All about games in a chat, oldest first.
  List<ChatMessage> aboutGames(String chat) => [
        for (final r in _db.select('SELECT m.*, NULL AS theirs, NULL AS ours, NULL AS changing FROM messages m '
            'WHERE chat = ? AND substr(body, 1, 2) IN (?, ?, ?) AND retracted = 0 ORDER BY at, seq',
            [chat, GameMessage.shown, GameMessage.hidden, Invite.sign]))
          _read(r, 0),
      ];

  /// The results shared in a chat, oldest first.
  List<ChatMessage> scores(String chat) => [
        for (final r in _db.select('SELECT m.*, NULL AS theirs, NULL AS ours, NULL AS changing FROM messages m '
            'WHERE chat = ? AND substr(body, 1, 2) = ? AND retracted = 0 ORDER BY at, seq',
            [chat, Score.sign]))
          _read(r, 0),
      ];

  /// The newest [limit] messages, newest first. Without [moves], those in
  /// games are left out.
  /// With the [others] of a group, a message counts as delivered or read once
  /// it is for all of them.
  List<ChatMessage> messages(String chat, {int limit = 60, bool moves = true, Iterable<String>? others}) {
    final int theirRead, theirGot;
    if (others == null) {
      theirRead = hidesRead ? 0 : _db.select('SELECT their_read_at FROM chats WHERE chat = ?', [chat]).firstOrNull?['their_read_at'] as int? ?? 0;
      theirGot = 0;
    } else {
      final upTo = {
        for (final r in _db.select('SELECT member, max(up_to) AS got, max(CASE WHEN read = 1 THEN up_to ELSE 0 END) AS read FROM seen WHERE chat = ? GROUP BY member', [chat]))
          r['member'] as String: r,
      };
      int all(String what) => others.isEmpty ? 0 : others.map((o) => upTo[o]?[what] as int? ?? 0).reduce(min);
      theirRead = hidesRead ? 0 : all('read');
      // What was read has arrived. That too isn't told with receipts off.
      theirGot = all('got');
    }
    return [
      for (final r in _db.select(
          'SELECT m.*, (SELECT group_concat(t.emojis, char(10)) FROM reactions t '
          'WHERE t.chat = m.chat AND t.target = m.id AND t.mine = 0) AS theirs, o.emojis AS ours, c.id AS changing FROM messages m '
          'LEFT JOIN changes c ON c.chat = m.chat AND c.target = m.id AND m.mine = 1 '
          'LEFT JOIN reactions o ON o.chat = m.chat AND o.target = m.id AND o.mine = 1 '
          'WHERE m.chat = ? ${moves ? '' : 'AND substr(m.body, 1, 2) <> ? '}ORDER BY m.at DESC, m.seq DESC LIMIT ?',
          [chat, if (!moves) GameMessage.hidden, limit]))
        _read(r, theirRead, theirGot),
    ];
  }

  /// When the message of [at] in a group arrived at each of the others, and
  /// when they read it, as far as that is known.
  Map<String, ({DateTime? got, DateTime? read})> whoSaw(String chat, DateTime at) {
    final saw = <String, ({DateTime? got, DateTime? read})>{};
    for (final r in _db.select('SELECT member, read, min(at) AS at FROM seen WHERE chat = ? AND up_to >= ? GROUP BY member, read ORDER BY read',
        [chat, at.millisecondsSinceEpoch])) {
      final (who, then) = (r['member'] as String, DateTime.fromMillisecondsSinceEpoch(r['at'] as int, isUtc: true));
      if (r['read'] == 0) {
        saw[who] = (got: then, read: null);
      } else {
        final got = saw[who]?.got;
        // What was read has arrived.
        saw[who] = (got: got == null || got.isAfter(then) ? then : got, read: hidesRead ? null : then);
      }
    }
    return saw;
  }

  /// Who reacted to these messages, and with what: one's own first. [sender]
  /// is only known in a group.
  List<({bool mine, String? sender, String emoji})> whoReacted(String chat, Iterable<String> ids) => [
        for (final r in _db.select(
            'SELECT mine, sender, emojis FROM reactions WHERE chat = ? AND target IN (${ids.map((_) => '?').join(', ')}) ORDER BY mine DESC, rowid',
            [chat, ...ids]))
          for (final e in _split(r['emojis']))
            (mine: r['mine'] == 1, sender: r['sender'] == '' ? null : r['sender'] as String, emoji: e),
      ];

  int count(String chat) => _db.select('SELECT count(*) AS n FROM messages WHERE chat = ?', [chat]).first['n'] as int;

  /// A message's files are kept as lines of its url column.
  static String? _lines(List<String> urls) => urls.isEmpty ? null : urls.join('\n');
  static List<String> _split(Object? s) => [for (final l in (s as String? ?? '').split('\n')) if (l.isNotEmpty) l];

  static ChatMessage _read(Row r, int theirRead, [int theirGot = 0]) {
    var delivery = Delivery.values[r['delivery'] as int];
    final at = r['at'] as int;
    if (delivery == Delivery.sent && at <= theirGot) delivery = Delivery.delivered;
    return ChatMessage(
      id: r['id'] as String,
      mine: r['mine'] == 1,
      at: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
      body: r['body'] as String,
      urls: _split(r['url']),
      delivery: r['changing'] != null ? Delivery.waiting : at <= theirRead && (delivery == Delivery.sent || delivery == Delivery.delivered) ? Delivery.read : delivery,
      edited: r['edited'] == 1,
      retracted: r['retracted'] == 1,
      error: r['error'] as String?,
      reactions: _split(r['theirs']),
      myReaction: _split(r['ours']).lastOrNull,
      quote: _quote(r),
      secrecy: Secrecy.values[r['secrecy'] as int],
      starred: r['starred'] == 1,
      sender: r['sender'] as String?,
    );
  }

  ({String? from, bool complete}) olderFrom(String chat) {
    final r = _db.select('SELECT older_from, complete FROM chats WHERE chat = ?', [chat]).firstOrNull;
    return (from: r?['older_from'] as String?, complete: r?['complete'] == 1);
  }

  // The result of a fast game is no news: it shows on the invitation.
  static const _unread = "m.mine = 0 AND m.retracted = 0 AND NOT (substr(m.body, 1, 2) = '${GameMessage.hidden}' AND instr(m.body, char(10) || 'play: ') > 0) AND m.at > "
      "max(coalesce(c.read_at, 0), coalesce((SELECT CAST(value AS INTEGER) FROM meta WHERE key = 'since'), 0))";

  /// Unread messages per chat, for the chats that have any.
  Map<String, int> unread() => {
        for (final r in _db.select('SELECT m.chat, count(*) AS n FROM messages m LEFT JOIN chats c ON c.chat = m.chat '
            'WHERE $_unread GROUP BY m.chat'))
          r['chat'] as String: r['n'] as int,
      };

  /// Marks the chat read. The id of its newest message when that was unread.
  String? markRead(String chat) {
    final newest = _db.select('SELECT m.id, m.at FROM messages m LEFT JOIN chats c ON c.chat = m.chat '
        'WHERE m.chat = ? AND $_unread ORDER BY m.at DESC, m.seq DESC LIMIT 1', [chat]).firstOrNull;
    if (newest == null) return null;
    _chat(chat);
    _db.execute('UPDATE chats SET read_at = ? WHERE chat = ?', [newest['at'], chat]);
    return newest['id'] as String;
  }

  List<Contact> contacts() => [
        for (final r in _db.select('SELECT c.*, coalesce(n.name, \'\') AS chosen FROM contacts c LEFT JOIN chosen_names n USING (address)'))
          Contact(address: r['address'] as String, name: r['name'] as String, accepted: r['accepted'] == 1, chosen: r['chosen'] as String),
      ];

  /// How people named themselves, also those who are no contacts.
  Map<String, String> chosenNames() =>
      {for (final r in _db.select('SELECT * FROM chosen_names')) r['address'] as String: r['name'] as String};
  void setChosenName(String address, String name) => name.isEmpty
      ? _db.execute('DELETE FROM chosen_names WHERE address = ?', [address])
      : _db.execute('INSERT OR REPLACE INTO chosen_names VALUES(?, ?)', [address, name]);

  void setContacts(Iterable<Contact> contacts) => _together(() {
        _db.execute('DELETE FROM contacts');
        contacts.forEach(setContact);
      });

  void setContact(Contact c) => _db.execute(
      'INSERT INTO contacts VALUES(?, ?, ?) ON CONFLICT DO UPDATE SET name = excluded.name, accepted = excluded.accepted',
      [c.address, c.name, c.accepted ? 1 : 0]);

  void removeContact(String address) => _db.execute('DELETE FROM contacts WHERE address = ?', [address]);

  ({String hash, List<int> png})? picture(String address) {
    final r = _db.select('SELECT hash, png FROM pictures WHERE address = ?', [address]).firstOrNull;
    return r == null ? null : (hash: r['hash'] as String, png: r['png'] as List<int>);
  }

  List<Group> groups() => [
        for (final r in _db.select('SELECT * FROM groups'))
          Group(
            address: r['address'] as String,
            name: r['name'] as String,
            accepted: r['accepted'] == 1,
            members: (jsonDecode(r['members'] as String) as Map).cast<String, String>(),
          ),
      ];

  /// With [since] its messages are fetched from then on.
  void setGroup(Group g, {DateTime? since}) => _together(() {
        final at = since?.millisecondsSinceEpoch;
        _db.execute(
            'INSERT INTO groups(address, name, accepted, members, since) VALUES(?, ?, ?, ?, coalesce(?, 0)) ON CONFLICT DO UPDATE SET '
            'name = excluded.name, accepted = excluded.accepted, members = excluded.members, '
            'since = coalesce(?, since), up_to = CASE WHEN ? IS NULL THEN up_to END',
            [g.address, g.name, g.accepted ? 1 : 0, jsonEncode(g.members), at, at, at]);
        _chat(g.address);
        // There is nothing older to be read.
        _db.execute('UPDATE chats SET complete = 1 WHERE chat = ?', [g.address]);
      });

  void removeGroup(String address) {
    _db.execute('DELETE FROM groups WHERE address = ?', [address]);
    removePicture(address);
  }

  /// The last of a group's archive that is here, and when that was.
  ({String? upTo, DateTime since}) groupUpTo(String address) {
    final r = _db.select('SELECT up_to, since FROM groups WHERE address = ?', [address]).firstOrNull;
    return (upTo: r?['up_to'] as String?, since: DateTime.fromMillisecondsSinceEpoch(r?['since'] as int? ?? 0, isUtc: true));
  }

  void setGroupUpTo(String address, String? upTo, DateTime since) => _db.execute(
      'UPDATE groups SET up_to = ?, since = ? WHERE address = ?', [upTo, since.millisecondsSinceEpoch, address]);

  String? get groupsHost => switch (_meta('groups_host')) { null || '' => null, final h => h };
  set groupsHost(String? host) => _setMeta('groups_host', host ?? '');

  void removePicture(String address) => _db.execute('DELETE FROM pictures WHERE address = ?', [address]);

  void setPicture(String address, String hash, List<int> png) => _db.execute(
      'INSERT INTO pictures VALUES(?, ?, ?) ON CONFLICT DO UPDATE SET hash = excluded.hash, png = excluded.png',
      [address, hash, png]);
}
