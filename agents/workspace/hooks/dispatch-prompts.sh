#!/usr/bin/env bash
# Claude Code hook for UserPromptSubmit and PermissionRequest: permission
# prompts go to the owner in Dispatch while they write from there. Registered in
# managed-settings.json.
#
# UserPromptSubmit: remember whether this session's latest prompt came from
#   the app (the bot prefixes "[Respond with notify skill]"): a
#   per-session flag.
#   A message from another session ("[From home] ...") says nothing about
#   where the owner is, so it leaves the flag alone, unless it carries the
#   dispatcher's "Reply in Dispatch." or "no Dispatch messages".
#   So do the prompts that Claude Code submits itself, such as the report of a
#   subagent or of a background task, and the request to wrap up.
#   A reminder counts as from the phone: nobody is at the terminal for it.
# PermissionRequest: if the flag is set, they are not at the terminal, so send
#   the request with the actual command; their reply (yes / always / no) is
#   pressed in the dialog by the agent server.
# Never prints anything and always exits 0: the normal dialog still shows,
# and a UserPromptSubmit hook's output would be added to the prompt.
set -uo pipefail

FLAGS=${DISPATCH_FLAG_DIR:-/data/workspace/.agents/in-dispatch}
CFG=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
SEND=${NOTIFY_SEND:-$CFG/skills/notify/scripts/notify-send.sh}
SESSION_SH=$CFG/skills/session/scripts/session.sh

in=$(cat)
event=$(jq -r '.hook_event_name // empty' <<<"$in" 2>/dev/null)
sid=$(jq -r '.session_id // empty' <<<"$in" 2>/dev/null)
[ -n "$sid" ] || exit 0

case "$event" in
  UserPromptSubmit)
    mkdir -p "$FLAGS" 2>/dev/null || exit 0
    find "$FLAGS" -type f -mtime +30 -delete 2>/dev/null   # of conversations long gone
    case "$(jq -r '
      # Long ones come wrapped as pasted text, the first one of a fresh agent
      # after its notes.
      (.prompt // "") | sub("^\\s*(<pasted_content[^>]*>\\s*)?"; "")
      | if startswith("[Session ") and contains("[End of notes.]")
        then (split("[End of notes.]")[1:] | join("[End of notes.]")) | sub("^\\s+"; "") else . end
      | if startswith("[Respond with notify skill]") then "on"
        elif startswith("[From ") then
          if contains("no Dispatch messages") then "off" elif contains("Reply in Dispatch.") then "on" else "keep" end
        elif test("^\\[Reminder [0-9]") then "on"
        elif . == "" or test("^(<[a-z][a-z-]*[ >]|\\[(Wrap-up from session\\.sh|SYSTEM NOTIFICATION|Subagent hand-back|Your previous response)|This session is being continued)") then "keep"
        else "off" end' <<<"$in" 2>/dev/null)" in
      on) touch "$FLAGS/$sid" ;;
      off) rm -f "$FLAGS/$sid" ;;
    esac
    ;;
  PermissionRequest)
    [ -f "$FLAGS/$sid" ] && [ -x "$SEND" ] || exit 0
    tool=$(jq -r '.tool_name // "a tool"' <<<"$in")
    detail=$(jq -r '
      .tool_input as $i
      | if $i.command then ($i.command + (if $i.description then "\n(" + $i.description + ")" else "" end))
        elif $i.file_path then $i.file_path
        elif $i.notebook_path then $i.notebook_path
        elif $i.url then $i.url
        elif $i.query then $i.query
        else ($i | tostring) end' <<<"$in" 2>/dev/null | cut -c1-1500)
    name=""
    [ -n "${TMUX_PANE:-}" ] && [ -x "$SESSION_SH" ] && name=$("$SESSION_SH" name-of "$TMUX_PANE" 2>/dev/null)
    [ -n "$name" ] || name=$(tmux display -p -t "${TMUX_PANE:-}" '#W' 2>/dev/null || echo "an agent")
    # The dialog offers "Yes, and don't ask again" only when Claude Code has
    # a rule to suggest (none for compound commands, heredocs...): offer
    # "always" only then, or their ❤ has nothing to press.
    if jq -e '(.permission_suggestions // []) | length > 0' <<<"$in" >/dev/null 2>&1; then
      how="Reply yes, always or no, or react 👍 yes, ❤ always, 👎 no."
    else
      how="Reply yes or no, or react 👍 yes, 👎 no. (No \"always\" option on this one.)"
    fi
    msg="$name needs permission for $tool:
$detail

$how"
    # In the background: the dialog must not wait on the send.
    ( NOTIFY_KIND=permission setsid "$SEND" "$msg" </dev/null >/dev/null 2>&1 & )
    ;;
esac
exit 0
