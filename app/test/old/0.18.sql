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
          error TEXT, quote_id TEXT, quote_mine INTEGER, quote_text TEXT, secrecy INTEGER NOT NULL DEFAULT 0, starred INTEGER NOT NULL DEFAULT 0, sender TEXT, quote_sender TEXT,
          UNIQUE(chat, mine, id)
        );
CREATE TABLE early_receipts(chat TEXT NOT NULL, id TEXT NOT NULL, PRIMARY KEY(chat, id));
CREATE TABLE chats(
          chat TEXT PRIMARY KEY,
          read_at INTEGER NOT NULL DEFAULT 0,
          their_read_at INTEGER NOT NULL DEFAULT 0,
          older_from TEXT,
          complete INTEGER NOT NULL DEFAULT 0
        , pinned INTEGER NOT NULL DEFAULT 0, archived INTEGER NOT NULL DEFAULT 0, muted_until INTEGER NOT NULL DEFAULT 0);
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
INSERT INTO messages VALUES(1, 'ana@example.net', 0, 'one', 'ar-one', 1797768060000, 'one', NULL, 1, 0, 0, NULL, NULL, NULL, NULL, 1, 0, NULL, NULL);
INSERT INTO messages VALUES(2, 'ana@example.net', 1, 'two', 'ar-two', 1797768120000, 'two, better', NULL, 1, 1, 0, NULL, 'one', 0, 'one', 1, 0, NULL, NULL);
INSERT INTO messages VALUES(3, 'ana@example.net', 0, 'file', 'ar-file', 1797768180000, 'aesgcm://f.example.org/x.jpg#k', 'aesgcm://f.example.org/x.jpg#k', 1, 0, 0, NULL, NULL, NULL, NULL, 1, 0, NULL, NULL);
INSERT INTO messages VALUES(4, 'ana@example.net', 0, 'lost', 'ar-lost', 1797768240000, '', NULL, 1, 0, 0, NULL, NULL, NULL, NULL, 2, 0, NULL, NULL);
INSERT INTO messages VALUES(5, 'home@agents.example.org', 0, 'agent', 'ar-agent', 1797768300000, 'agent', NULL, 1, 0, 0, NULL, NULL, NULL, NULL, 0, 0, NULL, NULL);
INSERT INTO messages VALUES(6, 'ana@example.net', 1, 'wait', NULL, 1797768600000, 'still to go', NULL, 0, 0, 0, NULL, NULL, NULL, NULL, 1, 0, NULL, NULL);
INSERT INTO early_receipts VALUES('home@agents.example.org', 'early');
INSERT INTO chats VALUES('ana@example.net', 1797768060000, 1797768120000, NULL, 0, 0, 0, 0);
INSERT INTO meta VALUES('caught_up_to', 'A9');
INSERT INTO meta VALUES('since', '1797768000000');
INSERT INTO contacts VALUES('ana@example.net', 'Ana', 1);
INSERT INTO omemo_me VALUES(820923565, x'0a2105037977c38b9b4a5f0e5fa63cfb42df4b4eb0abb419fb70d3b3b17ad79908e82d122098facb8c3ad18fa69dc8e7297f7b0535a1832ca937031af4d448d59389a6f373', x'0801122105bea08ea9f1bc416e2a293422a9fb58f9f6eb79ef1fed210eaf31ea848b87964c1a20d8223bdef01487fd9d3300d082d9b2b1953d6067c97e6196259885fd0366b24222400f1e9161c24165f9fe3a76c6d9e67b873bb0b3de019deee4def50e5082aba543315b44e7edb782db813f56d6dd3e826a498ed0082794adb0d74fe4ec6653030729113666a5a2010000', 4, 0);
INSERT INTO omemo_prekeys VALUES(1, x'0801122105da70425b887d208f145e8b6589791349adfa1afbf03966bba8fec83276b2bc271a2060217cbe2858dc6ad90d7003e331b44056afb4b70e7efe77d9e0e7684d67ee67');
INSERT INTO omemo_prekeys VALUES(2, x'08021221058354991b2f0f6d168bb5d757c05ce87a6ffba74a6a5a53b0efd5aef3f039044d1a20d8a7903e82d8c0320b3b31478945a8bc3cdfdf9c43dbcf9bdd99edb40a14a37e');
INSERT INTO omemo_prekeys VALUES(3, x'0803122105729e3445b744a64386fe6b9e0107c3703357e9e922b4a14f1bac1c5b690e8b3e1a20384d684f326e895f6ba7ec2d7675c1e8ff79da4815e089b23332187f068d2f73');
INSERT INTO omemo_devices VALUES('ana@example.net', 10, NULL, 0, 1);
INSERT INTO omemo_devices VALUES('ana@example.net', 171, NULL, 0, 1);
INSERT INTO changes VALUES('ana@example.net', 'two', 'c1', 'two, better');
INSERT INTO reactions VALUES('ana@example.net', 'two', 0, '👍
🎉', '');
INSERT INTO reactions VALUES('ana@example.net', 'one', 1, '❤️', '');
PRAGMA user_version = 8;
