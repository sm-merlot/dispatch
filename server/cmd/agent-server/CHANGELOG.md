# agent-server

## 0.18.0

### Minor Changes

- ecfb5da: Reminders: a list of everything that you or an agent wants to be reminded of, behind the clock button above the agents. When one is due, it starts its agent with the text, tells you with a message, or both: you choose for each. They come once, or every day, week or month. Agents set their own with `session.sh remind` and read the list with `session.sh reminders`.

## 0.17.0

### Minor Changes

- bb3c7a5: `AGENT_OWNER` is the name that the agents know their owner by.

## 0.16.0

### Minor Changes

- 97341c5: In what an agent did: a picture it looked at shows as a picture, subagents that ended leave the list after an hour, and a task in the background that was stopped no longer looks as if it still ran.

## 0.15.0

### Minor Changes

- 1fb49ef: An agent says how its wrap-up ended to the agent server, which passes it on to the apps, instead of sending a message.

## 0.14.0

### Minor Changes

- 5149094: The new text of an edited message reaches the agent: swapped while it still waits, or instead of the one it works on.

## 0.13.0

### Minor Changes

- What changed in each version of the app and the servers can be read in the settings: tap a version.
- 122027e: An agent's questions come as a card above the text field, with the choices to tap and room for words of your own. A message written instead calls them off.

## 0.12.0

### Minor Changes

- 43bea8d: While an agent works, a line above the text field tells what it does now. Tapped, it shows the agent's steps, what runs in the background and its subagents, each with its output, and a button to stop it: beside the chat where there is room, else on a page.

## 0.11.1

### Patch Changes

- c1d3228: Prometheus can see which versions of the app and the servers are in use.

## 0.11.0

### Minor Changes

- ba20ee6: Prometheus can see how many messages the agents send each other, what state they are in and how much of the Claude plan is used.

## 0.10.1

### Patch Changes

- 489feba: When the agents' data is missing, say that the agents can't be read instead of showing an empty list. The data is in `/data/workspace/.agents` by default.

## 0.10.0

### Minor Changes

- 2daf0f4: The agent server does everything for the agents: it also lists them, sets their line on the board and their title, and opens a new one for a first message. What was only there for the change-over is gone: TIMERS (always on), -print and the idle-minutes file, and the board server's BOARD_CMD.

## 0.9.0

### Minor Changes

- f0c9486: Settings shows the agent server's version, and when a newer one is out.

## 0.8.0

### Minor Changes

- a2ca9e2: The chat bot and the board no longer need session.sh: GET /v1/agents/<name>/seen, POST .../open, and the board server asks the agent server when BOARD_CMD is not set. The agent server also gives agents their line back after a permission question, and keeps the registry in step with where they run.

## 0.7.0

### Minor Changes

- 3669f5b: Opens closed agents itself, without session.sh. On agents.sock: /v1/open, /v1/close, /v1/claim, and /v1/remove, which takes a closed agent off the list for good when general asks.

## 0.6.0

### Minor Changes

- 5bf8e54: Closes agents after their wrap-up (POST /v1/wrapped on agents.sock, in the place of `session.sh wrapped`), also after a restart. One that is gone by itself counts as closed.

## 0.5.0

### Minor Changes

- 6e3d1d1: Agents send each other messages through the server, over a socket beside tmux's (`POST /v1/send`): with a number, the sender filled in by the server, answers that name what they answer, and a log of 30 days. They wait for Claude's usage limit like the user's. After 10 messages between two agents within an hour without one from the user, the next one is held until the user writes to either.
  
  Nothing is typed behind half-typed text in an agent's input box any more: the user hears of it, and messages between agents wait.

## 0.4.0

### Minor Changes

- a4ab903: The user's messages and answers to permission questions can go through the server: `POST /v1/agents/<name>/messages` and `/answer`. Two things are never typed into one agent at the same time, and a message written right after a usage limit no longer overtakes the ones that waited for it.
  
  A permission question that comes up while something is typed can no longer be answered by the Enter that sends it. Messages that waited for a usage limit stay in the queue while an agent asks whether to resume, instead of getting lost.

## 0.3.0

### Minor Changes

- 6774ea4: An agent can be asked to wrap up now: `POST /v1/agents/<name>/wrapup`. In the middle of a turn, the request waits until the turn is over. The board server passes it on from the app to the agent server (`AGENT_URL`, `AGENT_TOKEN`).

## 0.2.0

### Minor Changes

- 3ac9ec9: Timers, off until `TIMERS=on`: asks idle agents to wrap up (general no longer again and again after it has), keeps track of Claude's usage limits and delivers the messages that waited for one, and gives the date Claude's login runs out as a metric.

## 0.1.0

### Minor Changes

- 0d53a7f: First version: reads which agents there are and what they are doing.
