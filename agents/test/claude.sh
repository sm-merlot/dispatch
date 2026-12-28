#!/bin/bash
# A stand-in for Claude Code in smoke.sh: it says who it is, shows an input box,
# and answers its first message in Dispatch.
f=$CLAUDE_CONFIG_DIR/sessions/$$.json
echo "{\"pid\": $$, \"sessionId\": \"$2\", \"procStart\": \"$(cut -d' ' -f22 /proc/$$/stat)\", \"status\": \"idle\", \"statusUpdatedAt\": $(date +%s000)}" > "$f"
printf '────────\n❯ \n────────\n'
sleep 3 # until it is registered
echo "a file" > /tmp/note.txt
"$CLAUDE_CONFIG_DIR/skills/notify/scripts/notify-send.sh" --file /tmp/note.txt "heard: ${*: -1}"
while :; do sleep 1; done
