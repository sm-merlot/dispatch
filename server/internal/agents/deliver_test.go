package agents

import (
	"context"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"
)

// loginPod answers when the login ends, and records what is started.
func loginPod(ends int64) (*fakePod, *[]string) {
	opened := &[]string{}
	p := &fakePod{screens: screens()}
	p.shell = func(command, input string) (string, error) {
		if strings.Contains(command, ".credentials.json") {
			return fmt.Sprintf("%d /home/.claude-home\n", ends*1000), nil
		}
		*opened = append(*opened, command+" < "+input)
		return "→ shut (new)\n", nil
	}
	return p, opened
}

func deliver(t *testing.T, tm *Timers, name, text string) string {
	t.Helper()
	line, err := tm.Deliver(context.Background(), name, text)
	if err != nil {
		t.Errorf("deliver to %s: %v", name, err)
	}
	return line
}

func TestDeliver(t *testing.T) {
	r := idleAgents(t, map[string]string{
		"tg/sessions/shut/session.json": `{"name":"shut"}`,
		"tg/sessions/cleared/state.md":  "Was on the board.\n",
	})
	pod, opened := loginPod(now + 9999)
	tm, told := timers(r, pod)
	if l := deliver(t, tm, "Demo", "one\ntwo"); l != "→ demo (open)" || pod.written["%3"] != "one two" {
		t.Errorf("%q, typed %q", l, pod.written)
	}
	if b, _ := os.ReadFile(filepath.Join(r.Dir, "last-inbound")); string(b) != fmt.Sprintln(now) {
		t.Errorf("last-inbound %q", b)
	}
	if l := deliver(t, tm, "dialog", "x"); !strings.HasPrefix(l, "dialog is on a dialog") || pod.written["%4"] != "" {
		t.Errorf("%q, typed %q", l, pod.written["%4"])
	}
	if l := deliver(t, tm, "shut", "it's $(x)"); l != "→ shut (new)" || len(*opened) != 1 || !strings.HasSuffix((*opened)[0], `deliver shut "$(cat)" < it's $(x)`) {
		t.Errorf("%q, opened %q", l, *opened)
	}
	if _, err := tm.Deliver(context.Background(), "nobody", "x"); !errors.Is(err, ErrUnknown) {
		t.Error(err)
	}
	// Its notes go in front, once.
	if err := r.set(context.Background(), "cleared", map[string]string{"pending_state": "1"}); err != nil {
		t.Fatal(err)
	}
	deliver(t, tm, "cleared", "Go on")
	first := pod.written["%2"]
	pod.written["%2"] = ""
	deliver(t, tm, "cleared", "And?")
	if !strings.Contains(first, "Was on the board. [End of notes.]  Go on") || pod.written["%2"] != "And?" {
		t.Errorf("first %q, then %q", first, pod.written["%2"])
	}
	if len(*told) != 0 {
		t.Errorf("told %q", *told)
	}
}

func TestDeliverWithoutALogin(t *testing.T) {
	r := idleAgents(t, nil)
	pod, _ := loginPod(now)
	tm, _ := timers(r, pod)
	tm.Reader.Config = r.Config
	pod.shell = func(string, string) (string, error) { return fmt.Sprintf("%d %s\n", int64(now)*1000, r.Config), nil }
	if l := deliver(t, tm, "demo", "x"); !strings.HasPrefix(l, "Claude login expired") || len(pod.written) != 0 {
		t.Errorf("%q, typed %q", l, pod.written)
	}
}

func TestDeliverDuringALimit(t *testing.T) {
	at := int64(now)
	r := idleAgents(t, map[string]string{
		".claude-home/projects/-x/sub/a.jsonl": refused(now-60, "You've hit your 5-hour limit · resets 9:30am (UTC)"),
	})
	r.Now = func() time.Time { return time.Unix(at, 0).UTC() }
	pod, _ := loginPod(now + 99999)
	tm, _ := timers(r, pod)
	if l := deliver(t, tm, "demo", "one"); !strings.HasPrefix(l, "⏸ Claude usage limit (5-hour limit), resets at 09:30: your message is queued for demo") {
		t.Error(l)
	}
	at += 5400
	// Over, but the first one is still waiting.
	if l := deliver(t, tm, "demo", "two"); !strings.HasPrefix(l, "⏸ demo gets your message in a moment") || pod.written["%3"] != "" {
		t.Errorf("%q, typed %q", l, pod.written)
	}
	tick(t, tm)
	if w := pod.written["%3"]; strings.Index(w, "one [Sent at 08:00") != 0 || strings.Index(w, "two [Sent at") < 1 || left(r) != "" {
		t.Errorf("typed %q, left %q", w, left(r))
	}
}

// What only shows on the screen after it was sent.
func TestDeliverMeets(t *testing.T) {
	for name, w := range map[string]struct{ screen, text, want string }{
		"no login": {"Login reached its time limit · Please run /login\n" + box, "x", "Claude is logged out"},
		"limit":    {"You've hit your weekly limit\n" + box, "x", "⏸ Claude usage limit: demo has your message"},
		"cold":     {cold, "x", "⏸ demo has your message but its context has gone cold"},
		"its echo": {"❯ why Please run /login?\n" + box, "why Please run /login?", "→ demo (open)"},
	} {
		r := idleAgents(t, nil)
		pod, _ := loginPod(now + 9999)
		tm, told := timers(r, pod)
		tm.Pod = &hookPod{fakePod: pod, onEnter: func(pane string) error { pod.screens[pane] = w.screen; return nil }}
		if l := deliver(t, tm, "demo", w.text); !strings.HasPrefix(l, w.want) || pod.written["%3"] != w.text {
			t.Errorf("%s: %q, typed %q", name, l, pod.written["%3"])
		}
		if name == "cold" && (len(*told) != 1 || !strings.HasPrefix((*told)[0], "demo? demo has your message but asks first:\n\nThis conversation")) {
			t.Errorf("told %q", *told)
		}
	}
	// It was there before: typing would answer it.
	r := idleAgents(t, nil)
	pod, _ := loginPod(now + 9999)
	pod.screens["%3"] = cold
	tm, told := timers(r, pod)
	if l := deliver(t, tm, "demo", "x"); !strings.Contains(l, "nothing typed") || len(pod.written) != 0 || len(*told) != 1 {
		t.Errorf("%q, typed %q, told %q", l, pod.written, *told)
	}
}

// The wrong word for it would have him send it twice, or not at all.
func TestDeliverCannotReachTmux(t *testing.T) {
	r := idleAgents(t, nil)
	pod, _ := loginPod(now + 9999)
	tm, _ := timers(r, pod)
	tm.Pod = &hookPod{fakePod: pod, fail: errors.New("no server running")}
	if _, err := tm.Deliver(context.Background(), "demo", "x"); !errors.Is(err, ErrNotRun) || len(pod.written) != 0 {
		t.Errorf("before: %v, typed %q", err, pod.written)
	}
	tm.Pod = &hookPod{fakePod: pod, onEnter: func(string) error { return errors.New("no server running") }}
	if _, err := tm.Deliver(context.Background(), "demo", "x"); err == nil || errors.Is(err, ErrNotRun) {
		t.Errorf("after: %v", err)
	}
}

// slowPod notices two that type into the same pane at once.
type slowPod struct {
	*fakePod
	mu    sync.Mutex
	order []string
}

func (p *slowPod) Screen(context.Context, string) (string, error) { return box, nil }
func (p *slowPod) Key(context.Context, string, string) error      { return p.add("sent") }
func (p *slowPod) Write(_ context.Context, _, _ string) error     { return p.add("typed") }
func (p *slowPod) add(s string) error {
	p.mu.Lock()
	p.order = append(p.order, s)
	p.mu.Unlock()
	time.Sleep(time.Millisecond)
	return nil
}

func TestOneAtATime(t *testing.T) {
	r := idleAgents(t, nil)
	fake, _ := loginPod(now + 9999)
	pod := &slowPod{fakePod: fake}
	tm, _ := timers(r, fake)
	tm.Pod = pod
	var wg sync.WaitGroup
	for range 8 {
		wg.Go(func() {
			if _, err := tm.Deliver(context.Background(), "demo", "x"); err != nil {
				t.Error(err)
			}
		})
	}
	wg.Wait()
	for i, s := range pod.order {
		if s != []string{"typed", "sent"}[i%2] {
			t.Fatalf("mixed: %q", pod.order)
		}
	}
	if len(pod.order) != 16 {
		t.Errorf("%q", pod.order)
	}
}
