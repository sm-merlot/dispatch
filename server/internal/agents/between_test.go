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
		{Letter{Pane: "%3", To: "fresh", Text: " "}, "no text"},
		{Letter{Pane: "%3", To: "fresh", Text: "x", Reply: 2}, "there is no message 2 from fresh to you"}, // its own
		{Letter{Pane: "%3", To: "dialog", Text: "x"}, "dialog is on a dialog"},
	} {
		var no Refusal
		if _, err := tm.Send(context.Background(), c.l); !errors.As(err, &no) || !strings.HasPrefix(err.Error(), c.want) {
			t.Errorf("%+v: %v", c.l, err)
		}
	}
	if _, err := tm.Send(context.Background(), Letter{Pane: "%3", To: "nobody", Text: "x"}); !errors.Is(err, ErrUnknown) {
		t.Error(err)
	}
	if s := states(t, r); s != "1 typed 2 typed 3 typed 4 failed" || len(*told) != 0 {
		t.Errorf("%s, told %q", s, *told)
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
	if s := strings.Join(*told, "|"); strings.Count(s, "sent each other 4 messages") != 1 || !strings.Contains(s, "from demo to fresh:\n\nm5.") {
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
