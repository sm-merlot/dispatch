# board-server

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
