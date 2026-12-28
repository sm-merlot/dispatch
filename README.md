# Dispatch

One app for macOS, iOS and Android: a live board of Claude sessions, the alerts firing now, and chat with the sessions over XMPP. Chats with people are encrypted end to end (OMEMO, `app/lib/omemo`).

- `app/`: the Flutter app (Dart package `client`).
- `server/`: `board-server`, a Go service that reads the agents (from the agent server) and Alertmanager, and streams both to the app as Server-Sent Events.
- `server/cmd/agent-server`: a second service, which runs the agents themselves: it starts and closes them, types messages into them and has idle ones wrap up. They live in tmux in code-server; it reaches them over tmux's socket. `session.sh` in dotfiles is how the agents talk to it.
- `design/icon/`: the icon. `scripts/icons.py` makes the platforms' icons from it.

## The chats

Each session is an XMPP contact, `<name>@<CHAT_DOMAIN>`; the bot behind them is home's `apps/xmpp/bot.py`. The board server tells the app the domain, and the app signs in with the user's own XMPP account.

- `app/lib/xmpp/`: the connection (`link.dart`), the archive and the reading of messages, over our copy of moxxmpp (`app/packages/moxxmpp/VENDORED.md`).
- `app/lib/chat/`: what is kept on the device (`store.dart`, SQLite) and what keeps it in step with the server's archive (`client.dart`).

## The name

`scripts/rename.py "Name" com.example.id` sets the name and the bundle id everywhere the app holds them. `com.scme0.dispatch` is not registered with Apple or Firebase yet: once it is, it can't change.

## Work on it

Flutter and Go run in pods (`k8s-dev`, with the images pinned in `.github/workflows`):

```sh
flutter analyze && flutter test                      # in app/
sh ../dev/prosody/up.sh                              # in a pod of its own: a private XMPP server, then
XMPP_TEST=/tmp/certs/localhost.crt flutter test test/xmpp
SHOTS=/some/folder flutter test --name pictures      # screenshots with made-up data
go vet ./... && go test -race ./...                  # in server/
```

`server/cmd/board-server/main.go` and `server/cmd/agent-server/main.go` list the servers' settings.

## Releases

Versions come from changesets, as in the other projects: see [.changeset/README.md](.changeset/README.md).

## Licence

[GPL-3.0](LICENSE): the encryption (`libsignal_protocol_dart`) is under it, and so is the app. Our copy of moxxmpp is MIT, the fonts are under the Open Font License. Bring your own chat server: [docs/own-server.md](docs/own-server.md). Run your own Claude agents: [docs/own-agents.md](docs/own-agents.md).
