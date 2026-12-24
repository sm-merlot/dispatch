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
          error TEXT, quote_id TEXT, quote_mine INTEGER, quote_text TEXT, secrecy INTEGER NOT NULL DEFAULT 0, starred INTEGER NOT NULL DEFAULT 0, sender TEXT, quote_sender TEXT, timer INTEGER,
          UNIQUE(chat, mine, id)
        );
CREATE TABLE early_receipts(chat TEXT NOT NULL, id TEXT NOT NULL, PRIMARY KEY(chat, id));
CREATE TABLE chats(
          chat TEXT PRIMARY KEY,
          read_at INTEGER NOT NULL DEFAULT 0,
          their_read_at INTEGER NOT NULL DEFAULT 0,
          older_from TEXT,
          complete INTEGER NOT NULL DEFAULT 0
        , pinned INTEGER NOT NULL DEFAULT 0, archived INTEGER NOT NULL DEFAULT 0, muted_until INTEGER NOT NULL DEFAULT 0, timer INTEGER, timer_at INTEGER NOT NULL DEFAULT 0);
CREATE TABLE pictures(address TEXT PRIMARY KEY, hash TEXT NOT NULL, png BLOB NOT NULL);
CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT NOT NULL);
CREATE TABLE contacts(address TEXT PRIMARY KEY, name TEXT NOT NULL, accepted INTEGER NOT NULL);
CREATE TABLE omemo_me(
      id INTEGER NOT NULL, identity BLOB NOT NULL, signed_prekey BLOB NOT NULL,
      next_prekey INTEGER NOT NULL, published INTEGER NOT NULL DEFAULT 0
    );
CREATE TABLE omemo_prekeys(id INTEGER PRIMARY KEY, record BLOB NOT NULL, used_at INTEGER);
CREATE TABLE omemo_sessions(
      address TEXT NOT NULL, device INTEGER NOT NULL, record BLOB NOT NULL, PRIMARY KEY(address, device)
    );
CREATE TABLE omemo_devices(
      address TEXT NOT NULL, device INTEGER NOT NULL, identity BLOB,
      verified INTEGER NOT NULL DEFAULT 0, listed INTEGER NOT NULL DEFAULT 0, PRIMARY KEY(address, device)
    );
CREATE TABLE changes(
          chat TEXT NOT NULL, target TEXT NOT NULL, id TEXT NOT NULL, body TEXT,
          PRIMARY KEY(chat, target)
        );
CREATE TABLE forgotten(chat TEXT NOT NULL, mine INTEGER NOT NULL, id TEXT NOT NULL, PRIMARY KEY(chat, mine, id));
CREATE TABLE reactions(
          chat TEXT NOT NULL, target TEXT NOT NULL, mine INTEGER NOT NULL, emojis TEXT NOT NULL, sender TEXT NOT NULL DEFAULT '',
          PRIMARY KEY(chat, target, mine, sender)
        );
CREATE TABLE groups(
          address TEXT PRIMARY KEY, name TEXT NOT NULL, accepted INTEGER NOT NULL, members TEXT NOT NULL,
          up_to TEXT, since INTEGER NOT NULL
        );
CREATE INDEX messages_at ON messages(chat, at, seq);
INSERT INTO messages VALUES(1, 'ana@example.net', 0, 'one', 'ar-one', 1797768060000, 'one', NULL, 1, 0, 0, NULL, NULL, NULL, NULL, 1, 0, NULL, NULL, NULL);
INSERT INTO messages VALUES(2, 'ana@example.net', 1, 'two', 'ar-two', 1797768120000, 'two, better', NULL, 1, 1, 0, NULL, 'one', 0, 'one', 1, 0, NULL, NULL, NULL);
INSERT INTO messages VALUES(3, 'ana@example.net', 0, 'file', 'ar-file', 1797768180000, 'aesgcm://f.example.org/x.jpg#k', 'aesgcm://f.example.org/x.jpg#k', 1, 0, 0, NULL, NULL, NULL, NULL, 1, 0, NULL, NULL, NULL);
INSERT INTO messages VALUES(4, 'ana@example.net', 0, 'lost', 'ar-lost', 1797768240000, '', NULL, 1, 0, 0, NULL, NULL, NULL, NULL, 2, 0, NULL, NULL, NULL);
INSERT INTO messages VALUES(5, 'home@agents.example.org', 0, 'agent', 'ar-agent', 1797768300000, 'agent', NULL, 1, 0, 0, NULL, NULL, NULL, NULL, 0, 0, NULL, NULL, NULL);
INSERT INTO messages VALUES(6, 'ana@example.net', 1, 'wait', NULL, 1797768600000, 'still to go', NULL, 0, 0, 0, NULL, NULL, NULL, NULL, 1, 0, NULL, NULL, NULL);
INSERT INTO early_receipts VALUES('home@agents.example.org', 'early');
INSERT INTO chats VALUES('ana@example.net', 1797768060000, 1797768120000, NULL, 0, 0, 0, 0, NULL, 0);
INSERT INTO meta VALUES('caught_up_to', 'A9');
INSERT INTO meta VALUES('since', '1797768000000');
INSERT INTO contacts VALUES('ana@example.net', 'Ana', 1);
INSERT INTO omemo_me VALUES(843831969, x'0a210506cdfa24f1b9a9dae879f6b7763ed3fc1ff7d28c6cfa8118cddce4037a8da32b1220b0e30b6f9e9d9d77e70a44549a3ff8b563e6b58234307b5d433b70d0ffaafd74', x'08011221055bec513020ecb3dac316d264dd6e96a06e91f8cc3b58d49ca0ea3b3cdf4ded511a20c02f0ecbbe1a546ae1716e081bff443b98e8533a057cb138a0ae2544c6d5a775224033ece2071302cd7b03973e6d2e8022683c6cbcc65edfcf7c1a0a7fa5fef753303bdc56979928fadc7b115df8c5427454ecf6026f58f893b7a5ecbd74a5c8860729eca3b6a8a2010000', 4, 0);
INSERT INTO omemo_prekeys VALUES(1, x'08011221053edf413b398bbc2f71155595fdab39c5b50de87f6bafcd54901f6df8ad0080011a207007bbbcb261eec1ffd3fb23926b24e165ed343861d02dc8a9ee677c5b2ed969', NULL);
INSERT INTO omemo_prekeys VALUES(2, x'08021221051c12214d5b61e94de72135f5604d6f29ff67f63140a2d17a40d44a7fc0329c1a1a20c0d0d917ce1afef87ee140ad45288a1e0402d5e8cc35dce6144dd6e68ebfd67e', NULL);
INSERT INTO omemo_prekeys VALUES(3, x'0803122105981d85c423ff594573e054550df680fa60264eaec57b4ac8a2393db6e16350671a2078dc322b44fa927d3e02776281a9f9e7e626939fd25f62b03d6434420fbd8c6b', NULL);
INSERT INTO omemo_devices VALUES('ana@example.net', 10, NULL, 0, 1);
INSERT INTO omemo_devices VALUES('ana@example.net', 171, NULL, 0, 1);
INSERT INTO changes VALUES('ana@example.net', 'two', 'c1', 'two, better');
INSERT INTO reactions VALUES('ana@example.net', 'two', 0, '👍
🎉', '');
INSERT INTO reactions VALUES('ana@example.net', 'one', 1, '❤️', '');
PRAGMA user_version = 10;
