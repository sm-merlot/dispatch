# Changesets

The app and the servers are versioned separately:

| Package | Folder | Ships as |
|---|---|---|
| `dispatch-app` | `app/` | TestFlight (iOS, iPadOS, macOS), Firebase App Distribution (Android) |
| `board-server` | `server/` | Container image |
| `agent-server` | `server/cmd/agent-server/` | Container image |

Add a changeset to any PR that changes what ships: `npx changeset`, pick the package(s), pick the bump, write one line for the changelog. Changes that don't ship (CI, docs, tests only) need none. Don't change the version in `app/pubspec.yaml` by hand.

While a package is on 0.x: **minor** for new features or anything an older app or server must adapt to, **patch** for fixes.

## Releasing

As in Get Chops. On every push to main, `release.yml` opens or updates a draft **chore: version packages** PR from the pending changesets. To ship, comment `/release` on it: the full suite (`test.yml`) runs on the PR, and when it passes the PR merges itself and Release tags each package whose version moved (`app-v<version>`, `server-v<version>`). A new app tag runs `app-build.yml`, which sends it to our own devices: TestFlight's internal testers, Firebase, and a pre-release on GitHub. `everyone.yml`, started by hand (`gh workflow run everyone.yml`), gives the same build to everybody else: the external testers on TestFlight, the Android download and the Windows app. `/release-tests` runs the suite without merging.

`server-image.yml` builds the server's image on every push to main that touches `server/`, and Release builds it when its version moved. The tags `<version>` and `app-<version>` on it are how the server knows the newest versions, for the app's settings. It goes live with `kubectl -n board rollout restart deploy/board-server`.

`app-build.yml` can also be run by hand to rebuild a version, for one platform, or with publish off to check the builds sign.
