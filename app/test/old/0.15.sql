-- Written by make.dart.txt beside this, run with that version of the app.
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
          error TEXT, quote_id TEXT, quote_mine INTEGER, quote_text TEXT, secrecy INTEGER NOT NULL DEFAULT 0,
          UNIQUE(chat, mine, id)
        );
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
CREATE TABLE contacts(address TEXT PRIMARY KEY, name TEXT NOT NULL, accepted INTEGER NOT NULL);
CREATE TABLE omemo_me(
      id INTEGER NOT NULL, identity BLOB NOT NULL, signed_prekey BLOB NOT NULL,
      next_prekey INTEGER NOT NULL, published INTEGER NOT NULL DEFAULT 0
    );
CREATE TABLE omemo_prekeys(id INTEGER PRIMARY KEY, record BLOB NOT NULL);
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
CREATE INDEX messages_at ON messages(chat, at, seq);
INSERT INTO messages VALUES(1, 'ana@example.net', 0, 'one', 'ar-one', 1797768060000, 'one', NULL, 1, 0, 0, NULL, NULL, NULL, NULL, 1);
INSERT INTO messages VALUES(2, 'ana@example.net', 1, 'two', 'ar-two', 1797768120000, 'two, better', NULL, 1, 1, 0, NULL, 'one', 0, 'one', 1);
INSERT INTO messages VALUES(3, 'ana@example.net', 0, 'file', 'ar-file', 1797768180000, 'aesgcm://f.example.org/x.jpg#k', 'aesgcm://f.example.org/x.jpg#k', 1, 0, 0, NULL, NULL, NULL, NULL, 1);
INSERT INTO messages VALUES(4, 'ana@example.net', 0, 'lost', 'ar-lost', 1797768240000, '', NULL, 1, 0, 0, NULL, NULL, NULL, NULL, 2);
INSERT INTO messages VALUES(5, 'home@agents.example.org', 0, 'agent', 'ar-agent', 1797768300000, 'agent', NULL, 1, 0, 0, NULL, NULL, NULL, NULL, 0);
INSERT INTO messages VALUES(6, 'ana@example.net', 1, 'wait', NULL, 1797768600000, 'still to go', NULL, 0, 0, 0, NULL, NULL, NULL, NULL, 1);
INSERT INTO reactions VALUES('ana@example.net', 'two', 0, '👍
🎉');
INSERT INTO reactions VALUES('ana@example.net', 'one', 1, '❤️');
INSERT INTO early_receipts VALUES('home@agents.example.org', 'early');
INSERT INTO chats VALUES('ana@example.net', 1797768060000, 1797768120000, NULL, 0);
INSERT INTO meta VALUES('caught_up_to', 'A9');
INSERT INTO meta VALUES('since', '1797768000000');
INSERT INTO contacts VALUES('ana@example.net', 'Ana', 1);
INSERT INTO omemo_me VALUES(480351391, x'0a2105c535d7de186fedb8da5dd2c62b35d8c25b7245298da5c5e39b36f86c8a1ddd091220f05c9e0bc67e821436048fec09553a089ffe40c0f1e550845b661a8c76d20448', x'0801122105de287aa1cf37bf2da562ff0a2494186a1dea1430ffe0be1e7bc4f791f639fc5f1a2018c461040e3960ad3825ee434447a954bae79231a88e8879db9084447694286f2240e3a50b918de38faaad445158e7f8df6895b84b3c08a1d4aeebbfb8627d13b04442e8400a19aa5a6483ee82b0231e0fae00c7ed8515f24d0c1a6e54453c3022892999ba65a5a2010000', 4, 0);
INSERT INTO omemo_prekeys VALUES(1, x'08011221053d764b4aa1884885c2f7567fa6d0f3bfbb58e1febd62ead3994114575f72445a1a2070e1a119573405512e2b0a4833626019cdf35b622ca8e71145922ed9649c2173');
INSERT INTO omemo_prekeys VALUES(2, x'0802122105a818ac54b3496ff5b2ee15740bdd533118f88e8faf9f316a7f220becf63c656f1a20a82338b63053c58272cde8a462c10ca9060748c1357341f996f7f7bb48e3a04c');
INSERT INTO omemo_prekeys VALUES(3, x'0803122105249f2715d5843f0b2e4a1b0a567cf42a3e7d4a366d59bacfaef19ecbf7d1c1451a20485d54352d17b3aae6dca7bb3f70eb54e3e62ab523c32fac3db29389b5279b79');
INSERT INTO omemo_devices VALUES('ana@example.net', 10, NULL, 0, 1);
INSERT INTO omemo_devices VALUES('ana@example.net', 171, NULL, 0, 1);
INSERT INTO changes VALUES('ana@example.net', 'two', 'c1', 'two, better');
PRAGMA user_version = 5;
