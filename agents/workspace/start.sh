#!/bin/bash
# Starts the container that the agents live in: tmux for them, and VS Code in
# the browser to look after them (compose.yaml).
set -euo pipefail

: "${PASSWORD:?the password for VS Code}"
agents=/data/workspace/.agents
sockets=$TMUX_TMPDIR/tmux-$(id -u)
mkdir -p "$agents/sessions/general" "$sockets" "$CLAUDE_CONFIG_DIR"/{skills,sessions,projects} /data/home/.local
chmod 700 "$TMUX_TMPDIR" "$sockets"

# Or zsh asks its questions for a new user in every window.
[ -e /data/home/.zshrc ] || touch /data/home/.zshrc

# Claude Code keeps itself up to date from here on.
[ -e /data/home/.local/bin/claude ] || cp -a /opt/claude-bootstrap/.local/. /data/home/.local/

# Ours, new with each version of this image. Other skills are left alone.
for skill in notify session; do
  rm -rf "$CLAUDE_CONFIG_DIR/skills/$skill"
  cp -r "/opt/dispatch/skills/$skill" "$CLAUDE_CONFIG_DIR/skills/"
done
cp /opt/dispatch/general-role.md "$CLAUDE_CONFIG_DIR/"
echo '{"url": "http://chat:8080"}' > "$agents/xmpp.json"
# The agent to begin with. A message to it starts it.
[ -e "$agents/sessions/general/session.json" ] || jq -n --arg c "$CLAUDE_CONFIG_DIR" \
  '{name: "general", session: "", claude_pid: "", config_dir: $c, cwd: "/data/workspace", window: "general", role: "general"}' \
  > "$agents/sessions/general/session.json"

rm -f "$sockets/default" # of the container before this one
tmux new-session -d -s main -c /data/workspace zsh -l
exec code-server --bind-addr 0.0.0.0:8080 --auth password --disable-telemetry --user-data-dir /data/code-server /data/workspace
