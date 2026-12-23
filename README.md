# Switchboard (working name)

One app for macOS, iOS and Android: a live board of Claude sessions, the alerts firing now, and later chat with the sessions and with people over XMPP.

- `app/`: the Flutter app (Dart package `client`).
- `server/`: `board-server`, a Go service that reads the sessions (`session.sh board-json`, dotfiles) and Alertmanager, and streams both to the app as Server-Sent Events.
- `design/icon/`: the icon. `scripts/icons.py` makes the platforms' icons from it.

## The name

It is not settled. `scripts/rename.py "Name" com.example.id` changes it everywhere the app holds it. Until then the bundle id is a placeholder (`com.example.*`): don't register it or publish a build with it.

## Work on it

Flutter and Go run in pods (`k8s-dev`, with the images pinned in `.github/workflows`):

```sh
flutter analyze && flutter test                      # in app/
SHOTS=/some/folder flutter test --name pictures      # screenshots with made-up data
go vet ./... && go test -race ./...                  # in server/
```

`server/cmd/board-server/main.go` lists the server's settings.
