---
"agent-server": minor
"board-server": minor
---

The chat bot and the board no longer need session.sh: GET /v1/agents/<name>/seen, POST .../open, and the board server asks the agent server when BOARD_CMD is not set. The agent server also gives agents their line back after a permission question, and keeps the registry in step with where they run.
