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

// firstOf gives the first message that the command of a new window has for
// Claude.
func firstOf(command string) string {
	_, rest, _ := strings.Cut(command, "first=$(cat '")
	file, _, _ := strings.Cut(rest, "'")
	b, _ := os.ReadFile(file)
	return string(b)
}

// loginPod answers when the login ends, and records what is started.
func loginPod(ends int64) (*fakePod, *[]string) {
	opened := &[]string{}
	p := &fakePod{screens: screens()}
	p.shell = func(command, input string) (string, error) {
		if strings.Contains(command, ".credentials.json") {
			return fmt.Sprintf("%d /home/.claude-home\n", ends*1000), nil
		}
		return "dir\n", nil
	}
	p.onNew = func(window, command string) (string, error) {
		*opened = append(*opened, window+" < "+firstOf(command))
		return "%3", nil // where a Claude runs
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
	if l := deliver(t, tm, "shut", "it's $(x)"); l != "→ shut (new)" || len(*opened) != 1 || (*opened)[0] != "shut < it's $(x)" {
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
		if name == "cold" && (len(*told) != 1 || !strings.HasPrefix((*told)[0], "demo? demo has a message waiting but asks first:\n\nThis conversation")) {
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

func (p *slowPod) Screen(context.Context, string) (string, error) {
	p.mu.Lock()
	defer p.mu.Unlock()
	if len(p.order)%2 == 1 {
		return typed, nil
	}
	return box, nil
}
func (p *slowPod) Key(context.Context, string, string) error  { return p.add("sent") }
func (p *slowPod) Write(_ context.Context, _, _ string) error { return p.add("typed") }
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

// A question that comes up while something is typed has the keys as soon as the
// box is gone. An Enter then would approve it.
func TestNeverApproves(t *testing.T) {
	r := idleAgents(t, nil)
	pod, _ := loginPod(now + 9999)
	tm, _ := timers(r, pod)
	tm.Pod = &hookPod{fakePod: pod, onEnter: func(pane string) error { pod.screens[pane] = bash; return nil }}
	if l := deliver(t, tm, "demo", "x"); l != "→ demo (open)" || strings.Join(pod.keys, ",") != "%3 Enter" {
		t.Errorf("%q, keys %q", l, pod.keys)
	}
	// Before the first one.
	r = idleAgents(t, nil)
	pod, _ = loginPod(now + 9999)
	tm, _ = timers(r, pod)
	tm.Pod = &promptPod{pod}
	if l := deliver(t, tm, "demo", "x"); !strings.Contains(l, "was not sent") || len(pod.keys) != 0 {
		t.Errorf("%q, keys %q", l, pod.keys)
	}
}

// promptPod shows a question as soon as something is typed.
type promptPod struct{ *fakePod }

func (p *promptPod) Write(ctx context.Context, pane, text string) error {
	p.screens[pane] = bash
	return nil
}

// Text that is taller than the pane: Claude 2.1.357 hides the prompt sign.
func TestTallMessage(t *testing.T) {
	r := idleAgents(t, nil)
	pod, _ := loginPod(now + 9999)
	tm, _ := timers(r, pod)
	tm.Pod = &tallPod{pod}
	if l := deliver(t, tm, "demo", "x"); l != "→ demo (open)" || len(pod.keys) != 1 {
		t.Errorf("%q, keys %q", l, pod.keys)
	}
}

type tallPod struct{ *fakePod }

func (p *tallPod) Write(ctx context.Context, pane, text string) error {
	p.screens[pane] = "─── ↑ 10 more ─────────\n  167 168\n  199 200\n───────────\n  paste again to expand\n"
	return nil
}
func (p *tallPod) Key(ctx context.Context, pane, key string) error {
	p.screens[pane] = box
	return p.fakePod.Key(ctx, pane, key)
}

// An Enter that Claude swallowed is pressed again.
func TestSwallowedEnter(t *testing.T) {
	r := idleAgents(t, nil)
	pod, _ := loginPod(now + 9999)
	tm, _ := timers(r, pod)
	tm.Pod = &hookPod{fakePod: pod, onEnter: func(pane string) error {
		pod.screens[pane] = typed // as if nothing had happened
		return nil
	}}
	tm.Sleep = func(time.Duration) {
		if len(pod.keys) == 2 {
			pod.screens["%3"] = box
		}
	}
	if l := deliver(t, tm, "demo", "x"); l != "→ demo (open)" || len(pod.keys) != 2 {
		t.Errorf("%q, keys %q", l, pod.keys)
	}
}

// After a limit the agents are cold: the first message brings up the dialog.
func TestQueueBehindTheResumeDialog(t *testing.T) {
	r := idleAgents(t, map[string]string{"tg/claude-limit/queue.jsonl": q("demo", "demo", "fresh", "demo")})
	pod, _ := loginPod(now + 9999)
	tm, told := timers(r, pod)
	tm.Pod = &hookPod{fakePod: pod, onEnter: func(pane string) error { pod.screens[pane] = cold; return nil }}
	tick(t, tm)
	tick(t, tm)
	all := q("demo", "demo", "fresh", "demo")
	lines := strings.SplitAfter(all, "\n")
	if left(r) != lines[1]+lines[3] || !strings.HasPrefix(pod.written["%3"], "m0 ") || strings.Contains(pod.written["%3"], "m1") || !strings.HasPrefix(pod.written["%5"], "m2 ") {
		t.Errorf("left %q, typed %q", left(r), pod.written)
	}
	if n := strings.Count(strings.Join(*told, "\n"), "asks first"); n != 1 {
		t.Errorf("asked %d times: %q", n, *told)
	}
	pod.screens["%3"] = box // answered
	tick(t, tm)
	if w := pod.written["%3"]; left(r) != "" || strings.Count(w, "m1 ") != 1 || strings.Index(w, "m3 ") < strings.Index(w, "m1 ") {
		t.Errorf("left %q, typed %q", left(r), w)
	}
}

func TestPressWithTextInTheBox(t *testing.T) {
	r := idleAgents(t, map[string]string{".claude-home/sessions/30.json": claudeFile(30, "1", "waiting", now-5)})
	pod, _ := loginPod(now + 9999)
	pod.screens["%3"] = " Do you want to proceed?\n   1. Yes\n   2. No\n" + typed
	tm, _ := timers(r, pod)
	if _, err := tm.Press(context.Background(), "DEMO", "yes"); !errors.Is(err, ErrHalfTyped) || len(pod.keys) != 0 {
		t.Errorf("%v, keys %q", err, pod.keys)
	}
}

// With something half-typed in the box, both would go out as one.
func TestHalfTyped(t *testing.T) {
	r := idleAgents(t, nil)
	pod, _ := loginPod(now + 9999)
	pod.screens["%3"] = typed
	tm, _ := timers(r, pod)
	if l := deliver(t, tm, "demo", "x"); !strings.HasPrefix(l, "something half-typed is in demo's input box") || len(pod.written)+len(pod.keys) != 0 {
		t.Errorf("%q, typed %q %q", l, pod.written, pod.keys)
	}
	// An agent's waits, and Scott's does not wait for it.
	if l := send(t, tm, Letter{Pane: "%5", To: "demo", Text: "hi"}); !strings.HasPrefix(l, "queued") || states(t, r) != "1 queued" {
		t.Errorf("%q, %s", l, states(t, r))
	}
	send(t, tm, Letter{Pane: "%3", To: "fresh", Text: "hello"}) // not held up by it
	tick(t, tm)
	if s := states(t, r); s != "1 queued 2 typed" || pod.written["%3"] != "" {
		t.Errorf("%s, typed %q", s, pod.written["%3"])
	}
	pod.screens["%3"] = box
	if l := deliver(t, tm, "demo", "y"); l != "→ demo (open)" || pod.written["%3"] != "y" {
		t.Errorf("%q, typed %q", l, pod.written["%3"])
	}
	tick(t, tm)
	if s := states(t, r); s != "1 typed 2 typed" || !strings.HasPrefix(pod.written["%3"], "y[From fresh] [message 1] hi [Sent at") {
		t.Errorf("%s, typed %q", s, pod.written["%3"])
	}
}

// An agent's message waits behind the dialog. Scott hears of the dialog, not of
// a limit.
func TestDeliverWhileAnAgentsMessageWaits(t *testing.T) {
	r := idleAgents(t, nil)
	pod, _ := loginPod(now + 9999)
	pod.screens["%3"] = cold
	tm, told := timers(r, pod)
	if l := send(t, tm, Letter{Pane: "%5", To: "demo", Text: "hi"}); !strings.HasPrefix(l, "queued") || len(*told) != 1 {
		t.Errorf("%q, told %q", l, *told)
	}
	if l := deliver(t, tm, "demo", "x"); !strings.Contains(l, "Resume this conversation?") || len(*told) != 2 {
		t.Errorf("%q, told %q", l, *told)
	}
}
