# board-server

## 0.39.0

### Minor Changes

- 3834895: Live games: go back to your chats and stay in the game and its voice chat. A bar at the top leads back. A live game stays at the top of its chat, with who is in the room, and there is one at a time. Whoever sent the invitation can close the room for everyone, and you can't end up in a room twice any more. During a game you see who is in the voice chat, who is muted and who is speaking.
- bd876fd: Missed the start of a live game? Watch it, join the voice chat, and play along in the next round.

## 0.38.0

### Minor Changes

- ecfb5da: Reminders: a list of everything that you or an agent wants to be reminded of, behind the clock button above the agents. When one is due, it starts its agent with the text, tells you with a message, or both: you choose for each. They come once, or every day, week or month. Agents set their own with `session.sh remind` and read the list with `session.sh reminders`.

## 0.37.1

### Patch Changes

- 53315f0: The page of a project opens at once with what was last known, and is read faster. Builds are green when they passed, red when they failed and blue while they run, in every theme.

## 0.37.0

### Minor Changes

- 8ddfa9c: `SITES` names the websites of agents and projects, for the apps to link to: `SITES=shop=https://shop.example.org`. A project without any there has the website that its repository on GitHub names.

## 0.36.0

### Minor Changes

- 1c1ecff: Tells the app whether one of its accounts can chat with the agents: set `CHAT_ACCOUNTS`, or `CHAT_USER` with `CHAT_HOST`.

## 0.35.0

### Minor Changes

- bb3c7a5: Runs without Alertmanager, and tells the app that there are no alerts. `CHAT_HOST` can name the chat server.

## 0.34.0

### Minor Changes

- 5755547: A project's page lists the versions of each part, such as the app and its server, under its own heading.

## 0.33.0

### Minor Changes

- 33fe263: Tells the app which versions a version pull request will release.

## 0.32.0

### Minor Changes

- 29e9fb7: Merges a pull request whose builds have passed, and asks for a release with the `/release` comment, when the GitHub App may write (`PROJECT_MERGES` for repositories that don't squash). Repositories that are forks are shown too, and the version of an app comes before that of its server.

## 0.31.0

### Minor Changes

- 3b43e92: Shows the builds, open pull requests and newest versions of the repositories that a GitHub App may read (`GITHUB_APP_DIR`, `PROJECT_AGENTS`, `PROJECT_IMAGES`), with a page for each at `/v1/projects/<repo>`.

## 0.30.0

### Minor Changes

- 1674fc6: Small improvements to chats with bots.

## 0.29.1

### Patch Changes

- 4fdd227: No longer counts games that the app doesn't have any more.

## 0.29.0

### Minor Changes

- c3652a9: Who left a live game can come back into it, and who leaves on purpose is gone at once

## 0.28.0

### Minor Changes

- ce01b22: A live game can begin with one person, against bots

## 0.27.0

### Minor Changes

- e71b2b6: Talk while you play: turn on the microphone in the waiting room of a live game, and hear everybody else who did, also during the game. The sound goes straight from phone to phone

## 0.26.0

### Minor Changes

- 755788d: The usage counts tell how many different chat servers the app is used with, by a short code for each.

## 0.25.1

### Patch Changes

- 580fc19: Dispatch speaks German: all of the app, the quiz questions, and the emojis are found by German words. On a device set to German it does so by itself; Settings, Language has the choice.

## 0.25.0

### Minor Changes

- d7c20de: What somebody presses in a fast game says for which moment it is meant, so that their app can show it at once and is right.

## 0.24.0

### Minor Changes

- b009ebc: Lets up to eight people play fast games together (`/v1/play/{room}`, a WebSocket): it tells all of them sixty times a second what each one presses. Open to who gets a password from the chat server, as the map is.

## 0.23.0

### Minor Changes

- 0373392: A new game for two to six: Rent day. Buy streets, build houses, trade with each other, and have the others pay. The rules are yours to choose: how long it goes on, the money at the start, auctions, whether fines wait in the park, and double for landing right on the start line.
- fe55879: The app counts how often things like stickers, calls and games are used, and sends the numbers once a day: only the numbers, with no names, no chats and nothing that was written. In the settings it can be turned off.

## 0.22.0

### Minor Changes

- 6b20e82: Notifications without the text of a message are in the language of the device, on iPhone and Mac.

## 0.21.0

### Minor Changes

- 42c4f5a: Takes devices of people on other chat servers, and tells the chat server when one is gone.

## 0.20.0

### Minor Changes

- 1fb49ef: An agent says how its wrap-up ended to the agent server, which passes it on to the apps, instead of sending a message.

## 0.19.0

### Minor Changes

- 0dd0246: An app can now get notifications for more than one account. Each notification says which account it is for.

## 0.18.1

### Patch Changes

- 170895c: New versions are noticed within ten minutes, not an hour.

## 0.18.0

### Minor Changes

- What changed in each version of the app and the servers can be read in the settings: tap a version.
- 122027e: An agent's questions come as a card above the text field, with the choices to tap and room for words of your own. A message written instead calls them off.

## 0.17.0

### Minor Changes

- 43bea8d: While an agent works, a line above the text field tells what it does now. Tapped, it shows the agent's steps, what runs in the background and its subagents, each with its output, and a button to stop it: beside the chat where there is room, else on a page.

## 0.16.0

### Minor Changes

- d7ee142: Places open on a map in the app: a live location moves on it, with the picture of whoever shares it, and so do all others in that chat. The map is OpenStreetMap's, fetched through the board server, which keeps the pieces: so OpenStreetMap sees none of the devices.

## 0.15.0

### Minor Changes

- f20de87: iPhones and iPads ring for a call with the system's own call screen, also when they are locked or the app is closed. This needs the board server of the same release.

## 0.14.0

### Minor Changes

- c1d3228: Prometheus can see which versions of the app and the servers are in use.

## 0.13.0

### Minor Changes

- 2daf0f4: The agent server does everything for the agents: it also lists them, sets their line on the board and their title, and opens a new one for a first message. What was only there for the change-over is gone: TIMERS (always on), -print and the idle-minutes file, and the board server's BOARD_CMD.

## 0.12.0

### Minor Changes

- f0c9486: Settings shows the agent server's version, and when a newer one is out.

## 0.11.0

### Minor Changes

- a2ca9e2: The chat bot and the board no longer need session.sh: GET /v1/agents/<name>/seen, POST .../open, and the board server asks the agent server when BOARD_CMD is not set. The agent server also gives agents their line back after a permission question, and keeps the registry in step with where they run.

## 0.10.0

### Minor Changes

- 6774ea4: An agent can be asked to wrap up now: `POST /v1/agents/<name>/wrapup`. In the middle of a turn, the request waits until the turn is over. The board server passes it on from the app to the agent server (`AGENT_URL`, `AGENT_TOKEN`).

## 0.9.0

### Minor Changes

- 45abc9a: Notifications for everyone with an account on the chat server, apart from the board owner's

## 0.8.0

### Minor Changes

- dbba11b: The server no longer passes answers on to agents. Apps from 0.9.0 on answer in the chat.

## 0.7.0

### Minor Changes

- d52ad44: Settings says whether the app and the server are up to date.

## 0.6.0

### Minor Changes

- b52db28: Notifications when a person writes, with a switch of their own in Settings.
