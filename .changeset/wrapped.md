---
"agent-server": minor
---

Closes agents after their wrap-up (POST /v1/wrapped on agents.sock, in the place of `session.sh wrapped`), also after a restart. One that is gone by itself counts as closed.
