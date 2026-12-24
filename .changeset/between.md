---
"agent-server": minor
---

Agents send each other messages through the server, over a socket beside tmux's (`POST /v1/send`): with a number, the sender filled in by the server, answers that name what they answer, and a log of 30 days. They wait for Claude's usage limit like Scott's. After 10 messages between two agents within an hour without one from Scott, the next one is held until Scott writes to either.

Nothing is typed behind half-typed text in an agent's input box any more: Scott hears of it, and messages between agents wait.
