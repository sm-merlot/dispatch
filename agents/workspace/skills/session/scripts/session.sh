#!/usr/bin/env bash
# How Claude agents talk to the agent server (github.com/sm-merlot/dispatch,
# server/cmd/agent-server), which starts, closes and wraps them up and passes
# their messages on. See ../SKILL.md. Nothing is done here: this only asks.
#
# Exit codes: 0 done, 1 the server can't be reached (nothing was done), 2 wrong
# use, 3 refused, 4 not known whether it was done.
set -uo pipefail

SOCK=${AGENT_SOCKET:-/data/home/.tmux-socket/tmux-1000/agents.sock}
REG=${SESSION_REGISTRY:-/data/workspace/.agents/sessions}
WAIT=${AGENT_WAIT:-60}   # seconds, while the server restarts

usage() {
  cat >&2 <<'EOF'
usage: session.sh list                                every agent: running or closed, idle time, notes, folder
       session.sh open <name> [dir] [first message]   start or reuse an agent
       session.sh send [--reply <n>] <name> <text>    a message to it (opens it if needed); <n>: the message it answers
       session.sh close <name>                        end it; it stays on the list
       session.sh remove <name>                       (general, when the owner asks) take a closed one off the list for good
       session.sh claim <name>                        register the calling Claude under <name>
       session.sh wrapped <name> waiting|done|busy ["<note>"]    (the agent itself, last step of a wrap-up)
       session.sh status [--name <name>] <text>       the calling agent's line on the board
       session.sh title <name> <title>                the name that Dispatch shows
       session.sh reminders                           everybody's reminders, with their numbers
       session.sh remind "<YYYY-MM-DD HH:MM>" [options] <text>     a reminder for the calling agent
       session.sh remind --change <n> [--at "<YYYY-MM-DD HH:MM>"] [options] [<text>]
       session.sh remind --delete <n>
                  options: --every day|week|month|once, --start|--no-start (this agent, with the text),
                           --notify|--no-notify (the owner, when it is due); both are on at first
       session.sh name-of <pane>                      the agent in a tmux pane, if any
EOF
  exit 2
}

ask() {  # what json seconds: has the server do it, prints what came of it and exits
  local answer code rc end=$((SECONDS + WAIT))
  while :; do
    rc=0
    answer=$(curl -sS --unix-socket "$SOCK" --max-time "$3" -w '\n%{http_code}' \
      -H 'Content-Type: application/json' --data-binary @- "http://agents/v1/$1" <<<"$2" 2>&1) || rc=$?
    # 7: nobody listens there, so nothing was done.
    [ "$rc" = 7 ] && [ "$SECONDS" -lt "$end" ] || break
    sleep 1
  done
  code=${answer##*$'\n'} answer=${answer%$'\n'*}
  case "$rc:$code" in
    0:200) jq -r .result <<<"$answer"; exit 0 ;;
    7:*) echo "$1: not done: the agent server can't be reached" >&2; exit 1 ;;
    0:503) echo "$1: not done: $answer" >&2; exit 1 ;;
    0:4*) echo "$1: not done: $answer" >&2; exit 3 ;;
  esac
  echo "it is not known whether that was done ($1). Look at \`session.sh list\` and tmux before you run it again" >&2
  exit 4
}

pane=${TMUX_PANE:-}
cmd=${1:-}; shift || true
case "$cmd" in
  list) ask list '{}' 20 ;;
  open)
    [ -n "${1:-}" ] || usage
    ask open "$(jq -cn --arg n "$1" --arg d "${2:-}" --arg t "${3:-}" '{name: $n, dir: $d, text: $t}')" 330 ;;
  send)
    reply=0
    if [ "${1:-}" = --reply ]; then
      reply=${2:-}; reply=${reply#"#"}
      [[ "$reply" =~ ^[0-9]+$ ]] || { echo "--reply takes the number of the message, as in [message 12]" >&2; exit 2; }
      shift 2
    fi
    [ -n "${1:-}" ] && [ -n "${2:-}" ] || usage
    name=$1; shift
    # Up to 12 minutes on its side: a queue to wait for, then typing.
    ask send "$(jq -cRs --arg p "$pane" --arg a "${NOTIFY_AS:-}" --arg n "$name" --argjson r "$reply" \
      '{pane: $p, as: $a, to: $n, text: ., reply: $r}' < <(printf '%s' "$*"))" 780 ;;
  close)
    [ -n "${1:-}" ] || usage
    ask close "$(jq -cn --arg n "$1" '{name: $n}')" 60 ;;
  remove)
    [ -n "${1:-}" ] || usage
    ask remove "$(jq -cn --arg p "$pane" --arg n "$1" '{pane: $p, name: $n}')" 60 ;;
  claim)
    [ -n "${1:-}" ] || usage
    [ -n "$pane" ] && [ -n "${CLAUDE_CODE_SESSION_ID:-}" ] || { echo "claim: run this from a Claude inside tmux" >&2; exit 2; }
    ask claim "$(jq -cn --arg p "$pane" --argjson pid "${CLAUDE_PID:-0}" --arg n "$1" --arg d "$PWD" \
      --arg c "${CLAUDE_CONFIG_DIR:-/data/home/.claude-home}" --arg s "$CLAUDE_CODE_SESSION_ID" \
      '{pane: $p, pid: $pid, name: $n, dir: $d, config: $c, session: $s}')" 60 ;;
  wrapped)
    [ -n "${1:-}" ] || usage
    case ${2:-} in waiting|done|busy) ;; *) usage ;; esac
    ask wrapped "$(jq -cn --arg p "$pane" --arg n "$1" --arg o "$2" --arg t "${3:-}" \
      '{pane: $p, name: $n, outcome: $o, note: $t}')" 30 ;;
  status)
    name=""
    [ "${1:-}" = --name ] && { name=${2:-}; shift 2; }
    [ -n "$*" ] || usage
    ask line "$(jq -cn --arg p "$pane" --arg n "$name" --arg t "$*" '{pane: $p, name: $n, text: $t}')" 20 ;;
  title)
    [ -n "${1:-}" ] && [ -n "${2:-}" ] || usage
    name=$1; shift
    ask title "$(jq -cn --arg n "$name" --arg t "$*" '{name: $n, text: $t}')" 20 ;;
  reminders) ask remind '{"list": true}' 20 ;;
  remind)
    json=$(jq -cn --arg p "$pane" '{pane: $p}')
    add() { json=$(jq -c --arg k "$1" --argjson v "$2" '.[$k] = $v' <<<"$json"); }
    str() { jq -cn --arg s "$1" '$s'; }
    case "${1:-}" in
      --change | --delete)
        [[ "${2:-}" =~ ^[1-9][0-9]*$ ]] || usage
        add id "$2"
        [ "$1" = --change ] || add delete true
        shift 2 ;;
      "" | -*) usage ;;
      *) add at "$(str "$1")"; shift ;;
    esac
    while [ $# -gt 0 ]; do
      case "$1" in
        --at | --every) [ -n "${2:-}" ] || usage; add "${1#--}" "$(str "$2")"; shift 2 ;;
        --start | --notify) add "${1#--}" true; shift ;;
        --no-start | --no-notify) add "${1#--no-}" false; shift ;;
        --) shift; break ;;
        -*) usage ;;
        *) break ;;
      esac
    done
    add text "$(str "$*")"
    ask remind "$json" 20 ;;
  name-of)
    # From the registry, which the server keeps right: messages to the owner need
    # it, also while the server is away. Pane numbers are used again after a
    # restart, so its Claude has to be there still.
    [ -n "${1:-}" ] || usage
    for f in "$REG"/*/session.json; do
      pid=$(jq -r --arg p "$1" 'select(.pane == $p) | .claude_pid // empty' "$f" 2>/dev/null)
      [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null && { basename "${f%/session.json}"; exit 0; }
    done
    exit 1 ;;
  *) usage ;;
esac
