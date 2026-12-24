# agent-server

## 0.3.0

### Minor Changes

- 6774ea4: An agent can be asked to wrap up now: `POST /v1/agents/<name>/wrapup`. In the middle of a turn, the request waits until the turn is over. The board server passes it on from the app to the agent server (`AGENT_URL`, `AGENT_TOKEN`).

## 0.2.0

### Minor Changes

- 3ac9ec9: Timers, off until `TIMERS=on`: asks idle agents to wrap up (general no longer again and again after it has), keeps track of Claude's usage limits and delivers the messages that waited for one, and gives the date Claude's login runs out as a metric.

## 0.1.0

### Minor Changes

- 0d53a7f: First version: reads which agents there are and what they are doing.
