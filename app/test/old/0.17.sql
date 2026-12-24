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
          error TEXT, quote_id TEXT, quote_mine INTEGER, quote_text TEXT, secrecy INTEGER NOT NULL DEFAULT 0, starred INTEGER NOT NULL DEFAULT 0,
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
CREATE INDEX messages_at ON messages(chat, at, seq);
INSERT INTO messages VALUES(1, 'ana@example.net', 0, 'one', 'ar-one', 1797768060000, 'one', NULL, 1, 0, 0, NULL, NULL, NULL, NULL, 1, 0);
INSERT INTO messages VALUES(2, 'ana@example.net', 1, 'two', 'ar-two', 1797768120000, 'two, better', NULL, 1, 1, 0, NULL, 'one', 0, 'one', 1, 0);
INSERT INTO messages VALUES(3, 'ana@example.net', 0, 'file', 'ar-file', 1797768180000, 'aesgcm://f.example.org/x.jpg#k', 'aesgcm://f.example.org/x.jpg#k', 1, 0, 0, NULL, NULL, NULL, NULL, 1, 0);
INSERT INTO messages VALUES(4, 'ana@example.net', 0, 'lost', 'ar-lost', 1797768240000, '', NULL, 1, 0, 0, NULL, NULL, NULL, NULL, 2, 0);
INSERT INTO messages VALUES(5, 'home@agents.example.org', 0, 'agent', 'ar-agent', 1797768300000, 'agent', NULL, 1, 0, 0, NULL, NULL, NULL, NULL, 0, 0);
INSERT INTO messages VALUES(6, 'ana@example.net', 1, 'wait', NULL, 1797768600000, 'still to go', NULL, 0, 0, 0, NULL, NULL, NULL, NULL, 1, 0);
INSERT INTO reactions VALUES('ana@example.net', 'two', 0, '👍
🎉');
INSERT INTO reactions VALUES('ana@example.net', 'one', 1, '❤️');
INSERT INTO early_receipts VALUES('home@agents.example.org', 'early');
INSERT INTO chats VALUES('ana@example.net', 1797768060000, 1797768120000, NULL, 0, 0, 0, 0);
INSERT INTO meta VALUES('caught_up_to', 'A9');
INSERT INTO meta VALUES('since', '1797768000000');
INSERT INTO contacts VALUES('ana@example.net', 'Ana', 1);
INSERT INTO omemo_me VALUES(1723528083, x'0a2105ccadd04a0a434662a765f8176b0739632f0052f5e98db3577e46c925c7876818122028f5058810d72b1bf7848dac99a4401e206cf040c48effa535365b261590c14c', x'0801122105a41ab20cb694348bb24daa4caf5058349c9232c49e8f19a8ce7e022f4b9dd8721a20902b7a93f3b056e62344fffce81f6ad108f5851e41f593908bc4a0019310b642224019c9bc96369a1824e07fbeea379eff8d5498914303d9949791d633d2ed893ab55ce8bf80fcc615011cb9d430ecfbf5c6b6fba85f834be71eda380ad9d9a5558029251366a5a2010000', 4, 0);
INSERT INTO omemo_prekeys VALUES(1, x'08011221057fe619ad2f3d290a571d562adc456336b1f3d547b105c37a06a66077857560141a20f8534d7220461f1bdfab54b301758f46c89ff7d13996719c1862a6d7f3965971');
INSERT INTO omemo_prekeys VALUES(2, x'08021221056614a09bedbc3c4510585b1b52a8527bce4755bde319b3eb24d1cdc6310b1d2d1a2080f5fe0f2a8a5cbdbb6ec8464e9a39091bdc7a41eeea5f02f32bb26bf14b5b69');
INSERT INTO omemo_prekeys VALUES(3, x'0803122105775d45f80d0766d51e4ea8f9f1bdeaab50f01eb31cf1d0a371045ecb0db330351a2008be3368f085fc59734a537898aa62825e34fd67269c848ea032b8be9feffd51');
INSERT INTO omemo_devices VALUES('ana@example.net', 10, NULL, 0, 1);
INSERT INTO omemo_devices VALUES('ana@example.net', 171, NULL, 0, 1);
INSERT INTO changes VALUES('ana@example.net', 'two', 'c1', 'two, better');
PRAGMA user_version = 6;
