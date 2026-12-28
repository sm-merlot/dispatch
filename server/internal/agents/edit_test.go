package agents

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"testing"
)

const ends = `{"type":"assistant","message":{"stop_reason":"end_turn","content":[{"type":"text","text":"Done."}]}}` + "\n"

func queuedIn(text string) string {
	return `{"type":"attachment","attachment":{"type":"queued_command","origin":{"kind":"human"},"prompt":"` + text + `"}}` + "\n"
}

func TestEdit(t *testing.T) {
	const mark, old = "[R] [#7]", "[R] [#7] Paint it red."
	c := Correction{Mark: mark, Text: mark + " Paint it blue."}
	unread := c
	unread.Unread = true
	for what, w := range map[string]struct {
		agent, transcript string
		c                 Correction
		want              error
		note, keys        string
	}{
		"works on it":            {"busy", said(now, "[R] [#6] Hi") + ends + said(now, old), c, nil, fmt.Sprintf(stoppedFor, Owner), "Escape"},
		"twice":                  {"busy", said(now, old) + said(now, mark+" "+fmt.Sprintf(stoppedFor, Owner)+" Paint it green."), c, nil, fmt.Sprintf(follows, Owner), ""},
		"works on another":       {"busy", said(now, "[R] [#6] Hi") + queuedIn(old), c, nil, fmt.Sprintf(follows, Owner), ""},
		"others came since":      {"busy", said(now, old) + queuedIn("[R] [#8] And?"), c, nil, fmt.Sprintf(follows, Owner), ""},
		"in Claude's queue":      {"busy", said(now, "[R] [#6] Hi"), unread, nil, fmt.Sprintf(follows, Owner), ""},
		"was stopped":            {"demo", said(now, old), c, nil, fmt.Sprintf(follows, Owner), ""},
		"done":                   {"demo", said(now, old) + ends, c, ErrDone, "", ""},
		"done, works on another": {"busy", said(now, old) + ends + said(now, "[R] [#8] And?"), c, ErrDone, "", ""},
		"cleared since":          {"busy", cleared, c, ErrDone, "", ""},
		"no mark":                {"busy", said(now, old), Correction{Mark: mark, Text: "x"}, Refusal("the text must start with the mark"), "", ""},
		"closed":                 {"shut", "", unread, ErrDone, "", ""},
		"nobody":                 {"nobody", "", c, ErrUnknown, "", ""},
	} {
		r := idleAgents(t, map[string]string{
			".claude-home/projects/-x/s-" + w.agent + ".jsonl": w.transcript,
			"tg/sessions/shut/session.json":                    `{"name":"shut"}`,
		})
		pod, _ := loginPod(now + 9999)
		tm, _ := timers(r, pod)
		pane := map[string]string{"busy": "%1", "demo": "%3"}[w.agent]
		line, err := tm.Edit(context.Background(), w.agent, w.c)
		if !errors.Is(err, w.want) {
			t.Errorf("%s: %q, %v", what, line, err)
		}
		typed := ""
		if w.want == nil {
			typed = mark + " " + w.note + " Paint it blue."
			if !strings.HasPrefix(line, "→ ") {
				t.Errorf("%s: %q", what, line)
			}
		}
		if pod.written[pane] != typed {
			t.Errorf("%s: typed %q", what, pod.written[pane])
		}
		var keys []string
		for _, k := range pod.keys {
			if k != pane+" Enter" {
				keys = append(keys, strings.TrimPrefix(k, pane+" "))
			}
		}
		if strings.Join(keys, ",") != w.keys {
			t.Errorf("%s: keys %q", what, keys)
		}
	}
}

// restorePod is Claude stopped before its first word: the message is back in
// the box, over more than one line.
type restorePod struct {
	*fakePod
	lines int
}

func (p *restorePod) Key(ctx context.Context, pane, key string) error {
	switch key {
	case "Escape":
		p.lines = 13
		p.screens[pane] = strings.Replace(box, "❯ \n", "❯ Paint it red.\n", 1)
	case "C-u":
		if p.lines--; p.lines == 0 {
			p.screens[pane] = box
		}
	}
	return p.fakePod.Key(ctx, pane, key)
}

func TestEditBeforeTheFirstWord(t *testing.T) {
	r := idleAgents(t, map[string]string{".claude-home/projects/-x/s-busy.jsonl": said(now, "[#7] Paint it red.")})
	pod, _ := loginPod(now + 9999)
	tm, _ := timers(r, pod)
	tm.Pod = &restorePod{fakePod: pod}
	line, err := tm.Edit(context.Background(), "busy", Correction{Mark: "[#7]", Text: "[#7] Blue."})
	if err != nil || line != "→ busy (open)" || pod.written["%1"] != "[#7] "+fmt.Sprintf(stoppedFor, Owner)+" Blue." {
		t.Errorf("%q, %v, typed %q", line, err, pod.written["%1"])
	}
}

// What somebody types in tmux stays, and the agent goes on.
func TestEditHalfTyped(t *testing.T) {
	r := idleAgents(t, map[string]string{".claude-home/projects/-x/s-busy.jsonl": said(now, "[#7] Paint it red.")})
	pod, _ := loginPod(now + 9999)
	pod.screens["%1"] = strings.Replace(box, "❯ \n", "❯ half\n", 1)
	tm, _ := timers(r, pod)
	line, err := tm.Edit(context.Background(), "busy", Correction{Mark: "[#7]", Text: "[#7] Blue."})
	if err != nil || !strings.HasPrefix(line, "something half-typed") || len(pod.keys) != 0 {
		t.Errorf("%q, %v, keys %q", line, err, pod.keys)
	}
}

func TestEditInTheQueue(t *testing.T) {
	const before, after = `{"name":"demo","text":"[#6] Hi","at":"1"}` + "\n" + `{"name":"busy","text":"[#7] Not this","at":"1"}` + "\n",
		`{"name":"demo","text":"[#70] No","at":"3"}` + "\n"
	r := idleAgents(t, map[string]string{
		"tg/claude-limit/queue.jsonl": before + `{"name":"demo","text":"[#7] Paint it red.","at":"2"}` + "\n" + after,
	})
	tm, _ := timers(r, &fakePod{screens: screens()})
	line, err := tm.Edit(context.Background(), "demo", Correction{Mark: "[#7]", Text: "[#7] Blue."})
	if err != nil || !strings.HasPrefix(line, "✎") || left(r) != before+`{"name":"demo","text":"[#7] Blue.","at":"2"}`+"\n"+after {
		t.Errorf("%q, %v, left %q", line, err, left(r))
	}
}
