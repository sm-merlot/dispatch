#!/bin/bash
# Claude Code's status line: how much of the plan is used, and how full the
# context is. The agent server reads the first from
# /data/workspace/.agents/claude-usage/<account>.json: Dispatch shows it, and
# messages wait when the limit is reached.
input=$(cat)
dir=/data/workspace/.agents/claude-usage
account=$(basename "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"); account=${account#.claude-}; account=${account#.}
if jq -e .rate_limits <<<"$input" >/dev/null 2>&1; then
  mkdir -p "$dir"
  jq -c '.rate_limits + {at: (now | floor)}' <<<"$input" > "$dir/.$account.$$" && mv "$dir/.$account.$$" "$dir/$account.json"
fi
jq -r '[
  (.rate_limits.five_hour.used_percentage // empty | "5h: \(round)%"),
  (.rate_limits.seven_day.used_percentage // empty | "7d: \(round)%"),
  (.workspace.current_dir // empty),
  (.model.display_name // empty),
  (.context_window.remaining_percentage // empty | "context left: \(round)%")
] | join(" | ")' <<<"$input"
