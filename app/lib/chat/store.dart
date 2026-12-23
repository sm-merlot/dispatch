import 'package:sqlite3/sqlite3.dart';

import '../omemo/keys.dart';
import '../xmpp/message.dart';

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
  });

  final Secrecy secrecy;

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

/// A message that is still to be sent.
/// An edit or a deletion that is still to be sent: [body] is null for the
/// latter.
typedef WaitingChange = ({String chat, String id, String target, String? body, Quote? quote});

typedef WaitingMessage = ({String chat, String id, String body, List<String> urls, Quote? quote});

/// A person on the account's contact list.
class Contact {
  const Contact({required this.address, this.name = '', this.accepted = false});
  final String address;

  /// As the user named them; may be empty.
  final String name;

  /// They agreed to be a contact.
  final bool accepted;

  String get title => name.isNotEmpty ? name : address.split('@').first;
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
  }

  final Database _db;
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

  String? get caughtUpTo => _meta('caught_up_to');

  /// Starts keeping up from here. Older messages count as read.
  void startFrom(String archiveId, DateTime now) => _together(() {
        _setMeta('caught_up_to', archiveId);
        if (_meta('since') == null) _setMeta('since', '${now.millisecondsSinceEpoch}');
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

  /// Forgets all but what still has to be sent: the archive no longer goes
  /// back to where this device was.
  void startOver() => _together(() {
        _db
          ..execute('DELETE FROM messages WHERE delivery NOT IN (?, ?)', [Delivery.waiting.index, Delivery.failed.index])
          ..execute('DELETE FROM reactions')
          ..execute('DELETE FROM early_receipts')
          ..execute('UPDATE chats SET older_from = NULL, complete = 0')
          ..execute("DELETE FROM meta WHERE key = 'caught_up_to'");
      });

  /// Leaves nothing behind on the device.
  void wipe() {
    _together(() {
      for (final table in ['messages', 'changes', 'reactions', 'early_receipts', 'chats', 'pictures', 'contacts', 'meta', ...KeyStore.tables]) {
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
    if (m.error != null) {
      _db.execute('UPDATE messages SET delivery = ?, error = ? WHERE chat = ? AND mine = 1 AND id = ?',
          [Delivery.failed.index, m.error, m.chat, id]);
      return;
    }
    if (m.received case final target?) {
      if (m.mine) return;
      _db.execute('UPDATE messages SET delivery = ? WHERE chat = ? AND mine = 1 AND id = ?',
          [Delivery.delivered.index, m.chat, target]);
      // Read backwards, a chat gives the receipt before the message.
      if (_db.updatedRows == 0) _db.execute('INSERT OR IGNORE INTO early_receipts VALUES(?, ?)', [m.chat, target]);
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
          'INSERT INTO reactions VALUES(?, ?, ?, ?) ON CONFLICT DO UPDATE SET emojis = excluded.emojis',
          [m.chat, target, m.mine ? 1 : 0, m.reactions.join('\n')]);
      return;
    }
    if (m.retracts case final target?) {
      _db.execute("UPDATE messages SET retracted = 1, body = '', url = NULL WHERE chat = ? AND mine = ? AND id = ?",
          [m.chat, m.mine ? 1 : 0, target]);
      if (_db.updatedRows > 0) return;
      // Read backwards, a chat gives this before the message.
      _insert(Incoming(chat: m.chat, mine: m.mine, at: m.at), target, at);
      _db.execute('UPDATE messages SET retracted = 1 WHERE chat = ? AND mine = ? AND id = ?', [m.chat, m.mine ? 1 : 0, target]);
      return;
    }
    if (id == null || m.body.isEmpty && m.urls.isEmpty && m.secrecy != Secrecy.unreadable) return;
    if (m.replaces case final target?) {
      if (m.secrecy == Secrecy.unreadable) return; // rather the text it had
      _db.execute(
          'UPDATE messages SET body = ?, url = ?, secrecy = ?, edited = 1 WHERE chat = ? AND mine = ? AND id = ? AND retracted = 0',
          [m.body, _lines(m.urls), m.secrecy.index, m.chat, m.mine ? 1 : 0, target]);
      if (_db.updatedRows > 0) return;
      final gone = _db.select('SELECT 1 FROM messages WHERE chat = ? AND mine = ? AND id = ?',
          [m.chat, m.mine ? 1 : 0, target]).isNotEmpty;
      if (gone) return;
      _insert(m, target, at, edited: true);
      return;
    }
    _insert(m, id, at);
  }

  void _insert(Incoming m, String id, int at, {bool edited = false}) {
    final early = m.mine && _db.select('SELECT 1 FROM early_receipts WHERE chat = ? AND id = ?', [m.chat, id]).isNotEmpty;
    // The same message again: a copy from the archive has the server's time,
    // and shows that a message still waiting here did arrive.
    if (m.archiveId != null &&
        _db.select('SELECT 1 FROM messages WHERE archive_id = ?', [m.archiveId]).isNotEmpty) {
      return;
    }
    _db.execute(
      'INSERT INTO messages(chat, mine, id, archive_id, at, body, url, delivery, edited, quote_id, quote_mine, quote_text, secrecy) '
      'VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) '
      'ON CONFLICT(chat, mine, id) DO UPDATE SET archive_id = coalesce(archive_id, excluded.archive_id), '
      'at = CASE WHEN excluded.archive_id IS NULL THEN at ELSE excluded.at END, '
      'delivery = CASE WHEN delivery = ${Delivery.waiting.index} THEN excluded.delivery ELSE delivery END',
      [
        m.chat, m.mine ? 1 : 0, id, edited ? null : m.archiveId, at, m.body, _lines(m.urls),
        (early ? Delivery.delivered : Delivery.sent).index, edited ? 1 : 0,
        ..._quoted(m.quote), m.secrecy.index,
      ],
    );
  }

  /// A message written here.
  void addWaiting(String chat, String id, String body, DateTime at, {List<String> urls = const [], Quote? quote, bool encrypted = false}) => _db.execute(
        'INSERT INTO messages(chat, mine, id, at, body, url, delivery, quote_id, quote_mine, quote_text, secrecy) '
        'VALUES(?, 1, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [chat, id, at.millisecondsSinceEpoch, body, _lines(urls), Delivery.waiting.index, ..._quoted(quote), (encrypted ? Secrecy.encrypted : Secrecy.plain).index],
      );

  static List<Object?> _quoted(Quote? q) => q == null ? const [null, null, null] : [q.id, q.mine ? 1 : 0, q.text];
  static Quote? _quote(Row r) => r['quote_id'] == null
      ? null
      : Quote(id: r['quote_id'] as String, mine: r['quote_mine'] == 1, text: r['quote_text'] as String? ?? '');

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
                : 'UPDATE messages SET edited = 1, body = ? WHERE chat = ? AND mine = 1 AND id = ? AND retracted = 0',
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

  /// The newest messages of these chats that contain [words], in lower case.
  /// SQLite only knows the case of plain letters, so it is done here.
  List<FoundMessage> search(String words, Set<String> chats, {int most = 100}) {
    final all = _db.prepare('SELECT m.*, NULL AS theirs, NULL AS ours, NULL AS changing FROM messages m '
        "WHERE retracted = 0 AND body <> '' AND body NOT LIKE 'geo:%' ORDER BY at DESC, seq DESC");
    try {
      final found = <FoundMessage>[];
      final rows = all.selectCursor();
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
        for (final r in _db.select('SELECT c.*, m.quote_id, m.quote_mine, m.quote_text FROM changes c '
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

  /// True when that changed anything.
  bool confirm(String id) {
    _db.execute('UPDATE messages SET delivery = ? WHERE id = ? AND mine = 1 AND delivery = ?',
        [Delivery.sent.index, id, Delivery.waiting.index]);
    if (_db.updatedRows > 0) return true;
    _db.execute('DELETE FROM changes WHERE id = ?', [id]);
    return _db.updatedRows > 0;
  }

  void retry(String chat, String id) => _db.execute(
      'UPDATE messages SET delivery = ?, error = NULL WHERE chat = ? AND id = ? AND mine = 1 AND delivery = ?',
      [Delivery.waiting.index, chat, id, Delivery.failed.index]);

  void react(String chat, String target, String? emoji) => _add(Incoming(
      chat: chat, mine: true, at: DateTime.now().toUtc(), reactsTo: target, reactions: [?emoji]));

  /// The newest [limit] messages, newest first.
  List<ChatMessage> messages(String chat, {int limit = 60}) {
    final theirRead = _db.select('SELECT their_read_at FROM chats WHERE chat = ?', [chat]).firstOrNull?['their_read_at'] as int? ?? 0;
    return [
      for (final r in _db.select(
          'SELECT m.*, t.emojis AS theirs, o.emojis AS ours, c.id AS changing FROM messages m '
          'LEFT JOIN changes c ON c.chat = m.chat AND c.target = m.id AND m.mine = 1 '
          'LEFT JOIN reactions t ON t.chat = m.chat AND t.target = m.id AND t.mine = 0 '
          'LEFT JOIN reactions o ON o.chat = m.chat AND o.target = m.id AND o.mine = 1 '
          'WHERE m.chat = ? ORDER BY m.at DESC, m.seq DESC LIMIT ?',
          [chat, limit]))
        _read(r, theirRead),
    ];
  }

  int count(String chat) => _db.select('SELECT count(*) AS n FROM messages WHERE chat = ?', [chat]).first['n'] as int;

  /// A message's files are kept as lines of its url column.
  static String? _lines(List<String> urls) => urls.isEmpty ? null : urls.join('\n');
  static List<String> _split(Object? s) => [for (final l in (s as String? ?? '').split('\n')) if (l.isNotEmpty) l];

  static ChatMessage _read(Row r, int theirRead) {
    final delivery = Delivery.values[r['delivery'] as int];
    final at = r['at'] as int;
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
    );
  }

  ({String? from, bool complete}) olderFrom(String chat) {
    final r = _db.select('SELECT older_from, complete FROM chats WHERE chat = ?', [chat]).firstOrNull;
    return (from: r?['older_from'] as String?, complete: r?['complete'] == 1);
  }

  static const _unread = 'm.mine = 0 AND m.retracted = 0 AND m.at > '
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
        for (final r in _db.select('SELECT * FROM contacts'))
          Contact(address: r['address'] as String, name: r['name'] as String, accepted: r['accepted'] == 1),
      ];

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

  void removePicture(String address) => _db.execute('DELETE FROM pictures WHERE address = ?', [address]);

  void setPicture(String address, String hash, List<int> png) => _db.execute(
      'INSERT INTO pictures VALUES(?, ?, ?) ON CONFLICT DO UPDATE SET hash = excluded.hash, png = excluded.png',
      [address, hash, png]);
}
