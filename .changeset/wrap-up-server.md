---
"agent-server": minor
"board-server": minor
---

An agent can be asked to wrap up now: `POST /v1/agents/<name>/wrapup`. In the middle of a turn, the request waits until the turn is over. The board server passes it on from the app to the agent server (`AGENT_URL`, `AGENT_TOKEN`).
