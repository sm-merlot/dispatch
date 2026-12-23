# Dispatch

One app for macOS, iOS and Android: a live board of Claude sessions, the alerts firing now, and later chat with the sessions and with people over XMPP.

- `app/`: the Flutter app (Dart package `client`).
- `server/`: `board-server`, a Go service that reads the sessions (`session.sh board-json`, dotfiles) and Alertmanager, and streams both to the app as Server-Sent Events.
- `design/icon/`: the icon. `scripts/icons.py` makes the platforms' icons from it.

## The name

`scripts/rename.py "Name" com.example.id` sets the name and the bundle id everywhere the app holds them. The repo and the Go module are still called switchboard, the first working name. `com.scme0.dispatch` is not registered with Apple or Firebase yet: once it is, it can't change.

## Work on it

Flutter and Go run in pods (`k8s-dev`, with the images pinned in `.github/workflows`):

```sh
flutter analyze && flutter test                      # in app/
SHOTS=/some/folder flutter test --name pictures      # screenshots with made-up data
go vet ./... && go test -race ./...                  # in server/
```

`server/cmd/board-server/main.go` lists the server's settings.
