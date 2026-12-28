#!/usr/bin/env bash
# Send the owner a message in Dispatch, in the chat of the agent that calls this.
#
#   notify-send.sh "message text"
#   notify-send.sh --html "<b>Merged</b> 6 PRs"
#   printf '%s' "$body" | notify-send.sh -
#   notify-send.sh --photo shot.png "caption"
#   notify-send.sh --photo a.png --photo b.png "caption"
#   notify-send.sh --video clip.mp4 "caption"
#   notify-send.sh --file report.pdf          # any file; the three differ in name only
#   notify-send.sh --reply 12 "message text"  # answers their message [#12]
#
# It posts to the bot of the chat server (agents/chat), whose address is in
# /data/workspace/.agents/xmpp.json. The text goes first, then each
# file. Prints "sent"; when the text or any file did not go out it says which
# on stderr and exits 1.
#
# NOTIFY_AS=<name> speaks for that agent when the caller has no tmux pane of
# its own (a cron job). With neither, the message
# lands in general's chat.
# NOTIFY_KIND=permission marks a permission prompt: Dispatch shows buttons.
set -euo pipefail

CFG=${NOTIFY_CONFIG:-/data/workspace/.agents/xmpp.json}
SESSION_SH=${SESSION_SH:-${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skills/session/scripts/session.sh}
NAME=${NOTIFY_AS:-}
KIND=${NOTIFY_KIND:-session}
TRIES=${NOTIFY_TRIES:-10}   # while the chat server restarts, 3 s apart
MAX_TEXT=20000
MAX_FILE=$((50 * 1024 * 1024))   # Prosody's limit

die() { echo "notify-send: $1" >&2; exit "${2:-1}"; }

HTML=false REPLY="" FILES=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --html) HTML=true; shift ;;
    --reply)
      REPLY=${2:-}; REPLY=${REPLY#"#"}
      [[ "$REPLY" =~ ^[0-9]+$ ]] || die "--reply takes the number of their message, as in [#12]" 2
      shift 2 ;;
    --photo|--video|--file|--document)
      [[ -r "${2:-}" && -f "${2:-}" ]] || die "cannot read file: ${2:-}" 2
      (( $(stat -Lc %s "$2") > 0 )) || die "file is empty: $2" 2
      (( $(stat -Lc %s "$2") <= MAX_FILE )) || die "file is over 50 MB: $2" 2
      FILES+=("$2"); shift 2 ;;
    *) break ;;
  esac
done

if [[ "${1:-}" == - ]]; then TEXT=$(cat); else TEXT=${1:-}; fi
[[ -n "$TEXT" || ${#FILES[@]} -gt 0 ]] || die "no message text" 2
(( ${#TEXT} <= MAX_TEXT )) || TEXT="${TEXT:0:$((MAX_TEXT - 20))}"$'\n\n[truncated]'

URL=$(jq -r '.url // empty' "$CFG" 2>/dev/null || true)
[[ -n "$URL" ]] || die "no address for the chat server in $CFG"

if [[ -z "$NAME" && -n "${TMUX_PANE:-}" && -x "$SESSION_SH" ]]; then
  NAME=$("$SESSION_SH" name-of "$TMUX_PANE" 2>/dev/null || true)
fi

# An answer to a prompt is pressed in the agent whose chat it is in: in
# general's, "yes" would answer something else.
[[ -n "$NAME" || "$KIND" != permission ]] || die "a permission prompt needs an agent: this one is not registered" 2

# One POST. Tried again only when the server could not be reached at all.
# Returns 1 when it did not take the message, 2 when it was reached but never
# answered: then the message may have arrived, and sending again shows twice.
post() {  # path, curl arguments...
  local path=$1 try rc connected; shift
  for (( try = 1; ; try++ )); do
    rc=0
    : > "$ANSWER"
    connected=$(curl -sS --fail-with-body --globoff --connect-timeout 5 -o "$ANSWER" -w '%{time_connect}' \
      -X POST "$URL$path" "$@" 2>"$ERROR") || rc=$?
    (( rc == 0 )) && return 0
    # No connection was made: time_connect is 0.
    [[ "$connected" =~ ^[0.]*$ ]] && connected=""
    if [[ -z "$connected" ]] && (( (rc == 6 || rc == 7 || rc == 28) && try < TRIES )); then
      sleep "${NOTIFY_WAIT:-3}"; continue
    fi
    echo "notify-send: $(cat "$ERROR" "$ANSWER")" >&2
    [[ -n "$connected" ]] && (( rc == 28 || rc == 52 || rc == 56 )) && return 2
    return 1
  done
}

send_text() {  # text reply
  # The body on stdin: a long text is no argument, and never read as a file.
  printf '%s' "$1" | jq -Rs --arg n "$NAME" --arg k "$KIND" --argjson h "$HTML" --arg r "$2" \
      '{name: $n, text: ., kind: $k, html: $h} + (if $r != "" then {reply: ($r | tonumber)} else {} end)' > "$BODY"
  post /send --max-time "${NOTIFY_TIME:-20}" -H 'Content-Type: application/json' --data-binary "@$BODY"
}

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
BODY=$TMP/body ANSWER=$TMP/answer ERROR=$TMP/error
if [[ -n "$TEXT" ]]; then
  rc=0; send_text "$TEXT" "$REPLY" || rc=$?
  case $rc in
    0) ;;
    2) die "no answer from the chat server: the message may or may not have arrived" ;;
    *) die "the message was NOT sent" ;;
  esac
fi

FAILED=()
for f in "${FILES[@]}"; do
  mime=$(python3 -c 'import mimetypes, sys; print(mimetypes.guess_type(sys.argv[1])[0] or "application/octet-stream")' "$f" 2>/dev/null || echo application/octet-stream)
  query=$(jq -rn --arg n "$NAME" --arg f "${f##*/}" '"name=\($n|@uri)&filename=\($f|@uri)"')
  # -T streams the file (--data-binary would read it into memory first).
  rc=0; post "/upload?$query" --max-time "${NOTIFY_UPLOAD_TIME:-300}" -H "Content-Type: $mime" -T "$f" || rc=$?
  case $rc in
    0) ;;
    2) FAILED+=("${f##*/} (no answer: it may have arrived)") ;;
    *) FAILED+=("${f##*/}") ;;
  esac
done

# The board's line for this agent: what it said last.
if [[ -n "$NAME" && -x "$SESSION_SH" ]]; then
  if [[ "$KIND" == permission ]]; then LINE="waiting: permission prompt"
  else LINE=$(sed -E 's/<[^>]+>//g' <<<"${TEXT:-Sent ${FILES[0]##*/}}" | grep -m1 . || true); fi
  [[ -z "$LINE" ]] || ( setsid "$SESSION_SH" status --name "$NAME" "$LINE" </dev/null >/dev/null 2>&1 & ) || true
fi

(( ${#FAILED[@]} == 0 )) || die "NOT sent: ${FAILED[*]}"
echo "sent"
