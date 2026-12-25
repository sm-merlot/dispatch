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
      verified INTEGER NOT NULL DEFAULT 0, listed INTEGER NOT NULL DEFAULT 0, blocked INTEGER NOT NULL DEFAULT 0, PRIMARY KEY(address, device)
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
CREATE TABLE omemo_added(address TEXT NOT NULL, device INTEGER NOT NULL, at INTEGER NOT NULL);
CREATE TABLE previews(chat TEXT NOT NULL, mine INTEGER NOT NULL, id TEXT NOT NULL, json TEXT NOT NULL, PRIMARY KEY(chat, mine, id));
CREATE TRIGGER preview_gone AFTER DELETE ON messages BEGIN
          DELETE FROM previews WHERE chat = OLD.chat AND mine = OLD.mine AND id = OLD.id;
        END;
CREATE TRIGGER preview_retracted AFTER UPDATE OF retracted ON messages WHEN NEW.retracted = 1 BEGIN
          DELETE FROM previews WHERE chat = NEW.chat AND mine = NEW.mine AND id = NEW.id;
        END;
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
INSERT INTO omemo_me VALUES(1761878013, x'0a21058f967dd753a3d9dc71ac31927d8e93dc5fcb1c36d6de4ebd72ddba2dfa2d610c122040fb781f3ef65417ec67a718af9d55fbfaa7b7a15925acff408a02471265e262', x'0801122105cd0ce11192b1bdfad36a153caa9729af4531fbab0c6db869f308b0106a39ef2e1a20e031f66638561a06f0845690e12d11ff4ce01a514cd3df6406927afb7d7cc64d22401403570f4739e21ffde715e4eafacd35e1477546b4523595f8f465e9e215ebd1376ed046bb8c282b73d3de0f4c3ee704a899e8910124dbbc9991e3e11b179009297ea694aea2010000', 4, 0);
INSERT INTO omemo_prekeys VALUES(1, x'08011221050267e2a80853c4523247b2eaf979f9cd065e9f3502cd25483d27f095225903541a2000a6a458ecccbfbcef72c86651722ce8426fbf65dc067f2dc1af2e7bb4693940', NULL);
INSERT INTO omemo_prekeys VALUES(2, x'080212210551aee445db1469448542eb2e589ff12dda47d1ce46deebde8daf29a171b7a5121a20001a23a82eb909acf3e592eab15d92820ba2140431634301ea48405199123d5e', NULL);
INSERT INTO omemo_prekeys VALUES(3, x'0803122105fd240d6ca6f70ca778e3a8c3e5b7055609b0118e0d16fb39e2fe0a5675832f2b1a2078ca532a7811206d2e9e051c6b9eb629ba3299115490ab6d335241b0a4c7895f', NULL);
INSERT INTO omemo_devices VALUES('ana@example.net', 10, NULL, 0, 1, 0);
INSERT INTO omemo_devices VALUES('ana@example.net', 171, NULL, 0, 1, 0);
INSERT INTO changes VALUES('ana@example.net', 'two', 'c1', 'two, better');
INSERT INTO reactions VALUES('ana@example.net', 'two', 0, '👍
🎉', '');
INSERT INTO reactions VALUES('ana@example.net', 'one', 1, '❤️', '');
PRAGMA user_version = 12;
