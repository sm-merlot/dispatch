---
name: notify
description: >
  Use to answer or message the owner in Dispatch: whenever a prompt starts with
  "[Respond with notify skill]", or for "let me know when it's done", "message
  me when the tests pass", "tell me in Dispatch if it fails", "notify me". It
  lands in this agent's own chat in their Dispatch app.
---

# notify: send the owner a message in Dispatch

What they write in this agent's chat is typed in here, prefixed `[Respond with
notify skill]` and numbered `[#12]`. Answer with this skill: they read it on a
phone and don't see the terminal.

```
/data/home/.claude-home/skills/notify/scripts/notify-send.sh "message text"
/data/home/.claude-home/skills/notify/scripts/notify-send.sh --reply 12 "text"   # quotes their message [#12]
/data/home/.claude-home/skills/notify/scripts/notify-send.sh --html "<b>Done</b>: <code>1.2.0</code> is out"
/data/home/.claude-home/skills/notify/scripts/notify-send.sh --photo a.png --photo b.png "caption"
/data/home/.claude-home/skills/notify/scripts/notify-send.sh --file report.pdf "caption"
/data/home/.claude-home/skills/notify/scripts/notify-send.sh --video clip.mp4
```

Call it by this full path, one command by itself: then it needs no permission.
The options go before the text. Prints `sent`; anything else says what did not
arrive. At most 50 MB a file. `--html` only for code or bold, with `&`, `<` and
`>` escaped. Its first line becomes the agent's line in the app's list.

- After answering a message from Dispatch, the whole terminal response is
  exactly: `Responded in Dispatch.` Anything they should know is in the message.
- Lead with the outcome, name the thing, quote real errors. A handful of lines.
- One message per task, at its end. Before long work, one that says what you are
  doing. No progress reports.
- `--reply` only when it is unclear which message you answer.
- A task typed in the terminal is answered there, unless they ask for a message.

## Suggesting a theme

When they ask for a theme for this chat, send exactly two lines. Dispatch shows
a card with a preview and a button:

```
/data/home/.claude-home/skills/notify/scripts/notify-send.sh $'🎨 Deep sea\ntheme: ocean, bubbles: teal, background: waves, motif: fish, shape: tailed, font: rounded'
```

`theme` is needed, the rest is optional. `theme`: classic, aurora, paper,
terminal, sunset, ocean, forest, nordic, candy, mono. `bubbles`: any theme, or
cherry, coral, peach, sunflower, lime, mint, teal, sky, royal, lavender, grape,
berry, cocoa, rainbow. `background`: any theme, or hearts, stars, blue, waves,
confetti, honeycomb, bubbles, stripes, zigzag, dawn, northern. `motif`: none, or
one to five emojis without spaces. `shape`: round, tailed, soft, square. `font`:
plain, rounded, serif, handwritten, typewriter.
