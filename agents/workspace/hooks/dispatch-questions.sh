#!/usr/bin/env bash
# Claude Code hook for PreToolUse of AskUserQuestion: while the owner writes
# from Dispatch (the flag of dispatch-prompts.sh), the questions go to the app as a
# card, through the agent server (dispatch, server/internal/agents/asks.go).
# This waits for the answers and gives them to Claude, which then shows no form.
#
# Whatever goes wrong, and when nobody answers for hours: no output, and the
# form shows in the terminal as usual.
set -uo pipefail

FLAGS=${DISPATCH_FLAG_DIR:-/data/workspace/.agents/in-dispatch}
SOCK=${AGENT_SOCKET:-/data/home/.tmux-socket/tmux-1000/agents.sock}
RETRY=${AGENT_WAIT:-60}   # seconds, while the server restarts
MOST=21000                # below the hook's timeout in settings.json

in=$(cat)
sid=$(jq -r '.session_id // empty' <<<"$in" 2>/dev/null)
[ -n "$sid" ] && [ -f "$FLAGS/$sid" ] && [ -n "${TMUX_PANE:-}" ] || exit 0
[ "$(jq -r '.tool_name // empty' <<<"$in")" = AskUserQuestion ] || exit 0

out=$(mktemp) || exit 0
curl=
# When Claude is stopped, the card has to go: the server sees curl hang up.
trap '[ -z "$curl" ] || kill "$curl" 2>/dev/null; rm -f "$out"' EXIT
trap 'exit 0' TERM INT HUP

again=false end=$((SECONDS + RETRY))
while :; do
  body=$(jq -c --arg p "$TMUX_PANE" --argjson a "$again" \
    '{id: (.tool_use_id // .session_id), pane: $p, again: $a, questions: .tool_input.questions}' <<<"$in") || exit 0
  began=$SECONDS
  curl -sS --unix-socket "$SOCK" --max-time "$MOST" -o "$out" -w '%{http_code}' \
    -H 'Content-Type: application/json' --data-binary @- http://agents/v1/ask <<<"$body" >"$out.code" 2>/dev/null &
  curl=$!
  wait "$curl"; rc=$?
  curl=
  code=$(cat "$out.code" 2>/dev/null); rm -f "$out.code"
  [ "$rc:$code" = 0:200 ] && break
  # Away, cut off, or about to stop. Otherwise it can't be done.
  case "$rc:$code" in
    7:*) ;;
    52:* | 56:* | 0:503)
      again=true
      [ $((SECONDS - began)) -lt 5 ] || end=$((SECONDS + RETRY)) ;;
    *) exit 0 ;;
  esac
  [ "$SECONDS" -lt "$end" ] || exit 0
  sleep 1
done

if jq -e '.answers | length > 0' "$out" >/dev/null 2>&1; then
  jq -c --slurpfile o "$out" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "allow",
    updatedInput: (.tool_input + {answers: $o[0].answers})}}' <<<"$in"
else
  # The turn ends here, or Claude would wonder aloud before it has the message.
  jq -cn '{continue: false, stopReason: "A message comes instead of the filled in form.",
    hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny",
      permissionDecisionReason: "The form was closed: a message comes instead."}}'
fi
exit 0
