package agents

import (
	"context"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func send(t *testing.T, tm *Timers, l Letter) string {
	t.Helper()
	line, err := tm.Send(context.Background(), l)
	if err != nil {
		t.Errorf("%+v: %v", l, err)
	}
	return line
}

func states(t *testing.T, r *Reader) string {
	t.Helper()
	var b mailbox
	if _, err := readJSON(filepath.Join(r.Dir, "agent-messages.json"), &b); err != nil {
		t.Fatal(err)
	}
	s := ""
	for _, m := range b.Messages {
		s += fmt.Sprintf("%d %s ", m.ID, m.State)
	}
	return strings.TrimSpace(s)
}

func TestSend(t *testing.T) {
	r := idleAgents(t, map[string]string{"tg/sessions/shut/session.json": `{"name":"shut"}`})
	pod, opened := loginPod(now + 9999)
	tm, told := timers(r, pod)
	// demo is %3, fresh %5.
	if l := send(t, tm, Letter{Pane: "%5", As: "scott", To: "Demo", Text: "hi\nthere"}); l != "sent to demo (message 1)" || pod.written["%3"] != "[From fresh] [message 1] hi there" {
		t.Errorf("%q, typed %q", l, pod.written["%3"])
	}
	send(t, tm, Letter{Pane: "%3", To: "fresh", Text: "yes", Reply: 1})
	if pod.written["%5"] != "[From demo] [message 2, in reply to your message 1] yes" {
		t.Errorf("typed %q", pod.written["%5"])
	}
	if l := send(t, tm, Letter{As: "nightly-job", To: "shut", Text: "x"}); l != "sent to shut (message 3)" || len(*opened) != 1 || !strings.HasSuffix((*opened)[0], "< [From nightly-job] [message 3] x") {
		t.Errorf("%q, opened %q", l, *opened)
	}
	for _, c := range []struct {
		l    Letter
		want string
	}{
		{Letter{Pane: "%3", To: "demo", Text: "x"}, "that is you"},
		{Letter{As: "demo", To: "fresh", Text: "x"}, "demo is an agent"},
		{Letter{As: "Scott", To: "fresh", Text: "x"}, "that name is taken"},
		{Letter{Pane: "%3", To: "fresh", Text: " "}, "no text"},
		{Letter{Pane: "%3", To: "fresh", Text: "x", Reply: 2}, "there is no message 2 from fresh to you"}, // its own
		{Letter{Pane: "%3", To: "dialog", Text: "x"}, "dialog is on a dialog"},
	} {
		var no Refusal
		if _, err := tm.Send(context.Background(), c.l); !errors.As(err, &no) || !strings.HasPrefix(err.Error(), c.want) {
			t.Errorf("%+v: %v", c.l, err)
		}
	}
	// Neither the job's nor the refused ones.
	if n := tm.Exchanged(); len(n) != 2 || n["demo"] != (Exchange{1, 1}) || n["fresh"] != (Exchange{1, 1}) {
		t.Errorf("counted %v", n)
	}
	if s := states(t, r); s != "1 typed 2 typed 3 typed 4 failed" || len(*told) != 0 {
		t.Errorf("%s, told %q", s, *told)
	}
}

// A project that has a folder needs no agent yet.
func TestSendToNew(t *testing.T) {
	r := idleAgents(t, nil)
	pod, opened := loginPod(now + 9999)
	tm, _ := timers(r, pod)
	shell := pod.shell
	pod.shell = func(command, input string) (string, error) {
		if strings.Contains(command, "/nofolder'") {
			return "", nil
		}
		return shell(command, input)
	}
	var no Refusal
	if _, err := tm.Send(context.Background(), Letter{Pane: "%3", To: "nofolder", Text: "x"}); !errors.As(err, &no) || !strings.Contains(err.Error(), "there is no folder") {
		t.Error(err)
	}
	if len(*opened) != 0 || states(t, r) != "" {
		t.Errorf("opened %q, %s", *opened, states(t, r))
	}
	if l := send(t, tm, Letter{Pane: "%3", To: "project", Text: "x"}); l != "sent to project (message 1)" || len(*opened) != 1 || pod.written["%6"] != "[From demo] [message 1] x" {
		t.Errorf("%q, opened %q, typed %q", l, *opened, pod.written["%6"])
	}
}

// Claude writes a message into its transcript when it takes it in.
func TestTakenIn(t *testing.T) {
	transcript := ".claude-home/projects/-x/s-demo.jsonl"
	r := idleAgents(t, map[string]string{transcript: said(now, "[From fresh] [message 11] other")})
	pod, _ := loginPod(now + 9999)
	tm, _ := timers(r, pod)
	send(t, tm, Letter{Pane: "%5", To: "demo", Text: "hi"})
	tick(t, tm)
	if s := states(t, r); s != "1 typed" {
		t.Error(s)
	}
	appendTo(t, filepath.Join(r.Config, "projects/-x/s-demo.jsonl"), said(now, "[From fresh] [message 1] hi"))
	tick(t, tm)
	if s := states(t, r); s != "1 read" {
		t.Error(s)
	}
}

func TestSendDuringALimit(t *testing.T) {
	at := int64(now)
	r := idleAgents(t, map[string]string{
		".claude-home/projects/-x/sub/a.jsonl": refused(now-60, "You've hit your 5-hour limit · resets 9:30am (UTC)"),
	})
	r.Now = func() time.Time { return time.Unix(at, 0).UTC() }
	pod, _ := loginPod(now + 99999)
	tm, _ := timers(r, pod)
	if l := send(t, tm, Letter{Pane: "%5", To: "demo", Text: "hi"}); !strings.HasPrefix(l, "queued for demo (message 1)") || states(t, r) != "1 queued" {
		t.Errorf("%q, %s", l, states(t, r))
	}
	at += 5400
	tick(t, tm)
	if !strings.HasPrefix(pod.written["%3"], "[From fresh] [message 1] hi [Sent at 08:00") || states(t, r) != "1 typed" {
		t.Errorf("typed %q, %s", pod.written["%3"], states(t, r))
	}
}

func TestBrake(t *testing.T) {
	at := int64(now)
	r := idleAgents(t, nil)
	r.Now = func() time.Time { return time.Unix(at, 0).UTC() }
	pod, _ := loginPod(now + 99999)
	tm, told := timers(r, pod)
	tm.Brake = 4
	tm.Notify = func(context.Context, string) error { return errors.New("the chat server is away") }
	for i := range 6 {
		at++
		l := send(t, tm, Letter{Pane: []string{"%3", "%5"}[i%2], To: []string{"fresh", "demo"}[i%2], Text: fmt.Sprintf("m%d.", i+1)})
		if strings.HasPrefix(l, "held: ") != (i >= 4) {
			t.Errorf("message %d: %s", i+1, l)
		}
	}
	at++
	if l := send(t, tm, Letter{Pane: "%3", To: "late", Text: "x"}); !strings.HasPrefix(l, "sent") {
		t.Errorf("to a third: %s", l)
	}
	tm.Notify = func(_ context.Context, s string) error { *told = append(*told, s); return nil }
	tick(t, tm)
	tick(t, tm)
	if s := strings.Join(*told, "|"); strings.Count(s, "sent each other 4 messages") != 1 || !strings.Contains(s, "from demo to fresh:\n\nm5.") || !strings.Contains(s, "in Dispatch") {
		t.Errorf("told %q", *told)
	}
	at++
	deliver(t, tm, "demo", "go on")
	tick(t, tm)
	if w := pod.written["%5"] + pod.written["%3"]; strings.Count(w, "m5.") != 1 || strings.Count(w, "m6.") != 1 || !strings.Contains(w, "held until Scott wrote to one of you") {
		t.Errorf("typed %q", w)
	}
	if s := states(t, r); strings.Contains(s, "held") || strings.Contains(s, "sending") {
		t.Error(s)
	}
	// The held ones too, and once.
	if n := tm.Exchanged(); n["demo"] != (Exchange{4, 3}) || n["fresh"] != (Exchange{3, 3}) {
		t.Errorf("counted %v", n)
	}
	// Counted from Scott's message on.
	at++
	if l := send(t, tm, Letter{Pane: "%3", To: "fresh", Text: "x"}); !strings.HasPrefix(l, "sent") {
		t.Error(l)
	}
}

// Never sent twice, and not lost: the sender knows.
func TestSendCannotReachTmux(t *testing.T) {
	r := idleAgents(t, nil)
	pod, _ := loginPod(now + 9999)
	tm, _ := timers(r, pod)
	tm.Pod = &hookPod{fakePod: pod, fail: errors.New("no server running")}
	if _, err := tm.Send(context.Background(), Letter{Pane: "%5", To: "demo", Text: "x"}); !errors.Is(err, ErrNotRun) || states(t, r) != "1 failed" {
		t.Errorf("%v, %s", err, states(t, r))
	}
	tm.Pod = &hookPod{fakePod: pod, onEnter: func(string) error { return errors.New("no server running") }}
	if _, err := tm.Send(context.Background(), Letter{Pane: "%5", To: "demo", Text: "x"}); err == nil || errors.Is(err, ErrNotRun) || states(t, r) != "1 failed 2 sending" {
		t.Errorf("%v, %s", err, states(t, r))
	}
}

func TestOldMessagesGo(t *testing.T) {
	r := idleAgents(t, map[string]string{"tg/agent-messages.json": fmt.Sprintf(`{"last":7,"messages":[{"id":6,"at":%d,"state":"read"},{"id":7,"at":%d,"state":"read"}]}`, now-31*86400, now-86400)})
	pod, _ := loginPod(now + 9999)
	tm, _ := timers(r, pod)
	send(t, tm, Letter{Pane: "%5", To: "demo", Text: "x"})
	if s := states(t, r); s != "7 read 8 typed" {
		t.Error(s)
	}
}

func appendTo(t *testing.T, path, s string) {
	t.Helper()
	f, err := os.OpenFile(path, os.O_APPEND|os.O_WRONLY, 0)
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	if _, err := f.WriteString(s); err != nil {
		t.Fatal(err)
	}
}

// A window can have any name.
func TestNobodyIsScott(t *testing.T) {
	r := idleAgents(t, nil)
	term := r.Terminal.(fakeTerminal)
	term.panes = append(term.panes, Pane{"%8", 80, "Scott"}, Pane{"%9", 90, "notes"})
	r.Terminal = term
	pod, _ := loginPod(now + 9999)
	tm, _ := timers(r, pod)
	send(t, tm, Letter{Pane: "%8", To: "demo", Text: "a"})
	send(t, tm, Letter{Pane: "%9", To: "fresh", Text: "b"})
	if a, b := pod.written["%3"], pod.written["%5"]; !strings.HasPrefix(a, "[From another session] ") || !strings.HasPrefix(b, "[From notes] ") {
		t.Errorf("%q, %q", a, b)
	}
}

// It may be in the box: sent again, it could arrive twice.
func TestQuestionWhileTyping(t *testing.T) {
	r := idleAgents(t, nil)
	pod, _ := loginPod(now + 9999)
	tm, _ := timers(r, pod)
	tm.Pod = &promptPod{pod}
	var no Refusal
	if _, err := tm.Send(context.Background(), Letter{Pane: "%5", To: "demo", Text: "x"}); err == nil || errors.As(err, &no) || errors.Is(err, ErrNotRun) || states(t, r) != "1 sending" {
		t.Errorf("%v, %s", err, states(t, r))
	}
	// Claude had it after all.
	if err := os.WriteFile(filepath.Join(r.Config, "projects/-x/s-demo.jsonl"), []byte(said(now, "[From fresh] [message 1] x")), 0o644); err != nil {
		t.Fatal(err)
	}
	tick(t, tm)
	tm.mark(1, typedIn) // late
	if s := states(t, r); s != "1 read" {
		t.Error(s)
	}
}

// The server stops, or tmux is away, while held messages go out.
func TestHeldStayHeld(t *testing.T) {
	log := fmt.Sprintf(`{"last":3,"messages":[{"id":1,"from":"demo","to":"fresh","text":"m1","at":%[1]d,"state":"held","told":true},{"id":2,"from":"fresh","to":"demo","text":"m2","at":%[1]d,"state":"held"}]}`, now-60)
	r := idleAgents(t, map[string]string{"tg/agent-messages.json": log})
	if err := r.set(context.Background(), "demo", map[string]string{"scott_at": fmt.Sprint(now)}); err != nil {
		t.Fatal(err)
	}
	pod, _ := loginPod(now + 9999)
	tm, told := timers(r, pod)
	ctx, cancel := context.WithCancel(context.Background())
	tm.Pod = &hookPod{fakePod: pod, onEnter: func(string) error { cancel(); return nil }}
	tm.letters(ctx)
	if s := states(t, r); s != "1 typed 2 held" || len(*told) != 0 {
		t.Errorf("%s, told %q", s, *told)
	}
	tm.Pod = &hookPod{fakePod: pod, fail: errors.New("no server running")}
	if err := tm.letters(context.Background()); !errors.Is(err, ErrNotRun) || states(t, r) != "1 typed 2 held" || len(*told) != 0 {
		t.Errorf("%v, %s, told %q", err, states(t, r), *told)
	}
	tm.Pod = pod
	tick(t, tm)
	if s := states(t, r); s != "1 typed 2 typed" {
		t.Error(s)
	}
}

// The log is only written when something changed.
func TestLogIsLeftAlone(t *testing.T) {
	r := idleAgents(t, nil)
	pod, _ := loginPod(now + 9999)
	tm, _ := timers(r, pod)
	send(t, tm, Letter{Pane: "%5", To: "demo", Text: "x"})
	f := filepath.Join(r.Dir, "agent-messages.json")
	old := time.Unix(1000, 0)
	os.Chtimes(f, old, old)
	tick(t, tm)
	if i, err := os.Stat(f); err != nil || !i.ModTime().Equal(old) {
		t.Errorf("written: %v", err)
	}
}

func TestPlain(t *testing.T) {
	for in, want := range map[string]string{
		// Claude 2.1.357, with a message queued.
		"\x1b[38;5;248m❯\u00a0\x1b[2m\x1b[39mPress up to edit queued messages\x1b[0m\x1b[39m\x1b[49m\n": "❯ \n",
		"\x1b[1mbold\x1b[0m \x1b[2mdim\x1b[22m\n":                                                       "bold dim\n",
		"❯\u00a0\x1b[7mP\x1b[0m\x1b[2mress up to edit queued messages\x1b[0m\n":                         "❯ \n",
		"❯ \x1b[2mTry \"fix it\"\x1b[0m\n":                                                              "❯ \n",
		"❯ \x1b[38;5;2mgreen \x1b[48;2;1;2;3mtext\x1b[0m\x1b[7m \x1b[0m\n":                              "❯ green text \n",
		"❯ ab\x1b[7mc\x1b[27md\n":                                                                       "❯ abcd\n",
		"\x1b[7m❯\x1b[0m 1. Yes\n":                                                                      "❯ 1. Yes\n",
	} {
		if got := plain(in); got != want {
			t.Errorf("%q: %q, want %q", in, got, want)
		}
	}
}
