# Our copy of moxxmpp

From <https://codeberg.org/moxxy/moxxmpp>, `packages/moxxmpp` at `c61ddeb338cd554e878eeb31911237f2809c9db7` (2024-11-17, MIT). It has had no commit since, so we maintain this copy.

Changed:

- **OMEMO removed** (`xep_0384`): it only speaks OMEMO 2, which Conversations and Yapnest don't, and its library pins an old protobuf.
- **moxlib replaced** by `lib/src/util/result.dart`, written from how moxxmpp uses it: moxlib is GPL-3 and only hosted on its author's server.
- Build-only dependencies dropped.
- **Text and attributes are escaped** when written as XML (`stringxml.dart`). They were not: a `<` or `&` in a message broke the stream, or was read as markup.
- Upload slots: the headers to send with the file are read from `put`, where the server puts them.
- `HttpFileUploadManager.maxUploadSize`: so the app can turn a file away before reading it.
- `PresenceManager.show`: the app says when it is in the background.
- `IncomingStanzaQueue.reset`: what never ended or failed on one connection blocked all later ones until the app was restarted.
- `StreamManagementManager.resendOnNewStream`: the app sends again itself, after it has checked the archive.

The socket and the archive (XEP-0313), which moxxmpp lacks or does badly, are in the app: `lib/xmpp/`.
