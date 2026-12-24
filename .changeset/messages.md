---
"agent-server": minor
---

Scott's messages and his answers to permission questions can go through the server: `POST /v1/agents/<name>/messages` and `/answer`. Two things are never typed into one agent at the same time, and a message written right after a usage limit no longer overtakes the ones that waited for it.

A permission question that comes up while something is typed can no longer be answered by the Enter that sends it. Messages that waited for a usage limit stay in the queue while an agent asks whether to resume, instead of getting lost.
