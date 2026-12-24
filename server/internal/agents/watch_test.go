package agents

import (
	"context"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func status(t *testing.T, r *Reader, name string) string {
	t.Helper()
	return read(t, r)[name].Status
}

func TestLineAfterAQuestion(t *testing.T) {
	line := func(at int64) string {
		return fmt.Sprintf(`{"status":"waiting: permission prompt","status_at":"%d","status_before":"on it","title":"T"}`, at)
	}
	r := idleAgents(t, map[string]string{"tg/topic-map.json": fmt.Sprintf(
		`{"demo":%s,"dialog":%s,"fresh":%s,"gone":%s,"late":{"status":"own"}}`, line(now-20), line(now-20), line(now-5), line(now-20))})
	tm, _ := timers(r, &fakePod{screens: screens()})
	if err := tm.Settle(context.Background()); err != nil {
		t.Fatal(err)
	}
	for n, want := range map[string]string{"demo": "on it", "dialog": promptLine, "fresh": promptLine, "gone": "on it", "late": "own"} {
		if s := status(t, r, n); s != want {
			t.Errorf("%s: %q, want %q", n, s, want)
		}
	}
	if a := read(t, r)["demo"]; a.Title != "T" {
		t.Errorf("%+v", a)
	}
}

// Removed while its line was looked at.
func TestNoLineIsMade(t *testing.T) {
	r := idleAgents(t, map[string]string{"tg/topic-map.json": `{"demo":{"title":"D"}}`})
	if err := r.changeLine(context.Background(), "gone", func(l map[string]any) (map[string]any, bool) { return nil, l != nil }); err != nil {
		t.Fatal(err)
	}
	if b, _ := os.ReadFile(filepath.Join(r.Dir, "topic-map.json")); string(b) != `{"demo":{"title":"D"}}` {
		t.Errorf("%s", b)
	}
}

func TestBeginWithoutALogin(t *testing.T) {
	r, pod, windows, _ := opening(t, nil, box)
	pod.shell = func(string, string) (string, error) { return fmt.Sprintf("%d %s\n", int64(now)*1000, r.Config), nil }
	tm, _ := timers(r, pod)
	if l, err := tm.Begin(context.Background(), "new", "hi"); err != nil || !strings.HasPrefix(l, "Claude login expired") || len(*windows) != 0 || exists(r, "new", "") {
		t.Errorf("%q, %v", l, err)
	}
}

func TestSyncsTheRegistry(t *testing.T) {
	r := idleAgents(t, map[string]string{
		"tg/sessions/demo/session.json": `{"name":"demo","pane":"%99","claude_pid":"5","session":"old","cwd":"/x"}`,
	})
	tm, _ := timers(r, &fakePod{screens: screens()})
	if err := tm.sync(context.Background()); err != nil {
		t.Fatal(err)
	}
	if field(t, r, "demo", "pane") != "%3" || field(t, r, "demo", "claude_pid") != "30" || field(t, r, "demo", "session") != "s-demo" || field(t, r, "demo", "cwd") != "/x" {
		t.Error("demo is not where it runs")
	}
	f := filepath.Join(r.Dir, "sessions/demo/session.json")
	before, _ := os.Stat(f)
	if err := tm.sync(context.Background()); err != nil {
		t.Fatal(err)
	}
	if after, _ := os.Stat(f); !os.SameFile(before, after) {
		t.Error("written without need")
	}
}

func TestSeen(t *testing.T) {
	r := idleAgents(t, map[string]string{".claude-home/projects/-x/s-demo.jsonl": said(now-100, "before") + answer(now-60) + said(now-50, "one\ntwo") + said(now-40, strings.Repeat("é", 3000))})
	tm, _ := timers(r, &fakePod{screens: screens()})
	got, err := tm.Seen(context.Background(), "Demo", now-50)
	if err != nil || len(got) != 2 || got[0] != "one\ntwo" || got[1] != strings.Repeat("é", 2000) {
		t.Errorf("%.60q, %v", got, err)
	}
	for _, n := range []string{"nobody", "fresh"} {
		if got, err := tm.Seen(context.Background(), n, 0); err != nil || got == nil || len(got) != 0 {
			t.Errorf("%s: %q, %v", n, got, err)
		}
	}
}

func TestBegin(t *testing.T) {
	r, pod, windows, first := opening(t, nil, box)
	tm, _ := timers(r, pod)
	if l, err := tm.Begin(context.Background(), "new", "hi"); l != "→ new (new)" || err != nil || *first != "hi" || field(t, r, "new", "scott_at") != fmt.Sprint(now) {
		t.Errorf("%q, %v, first %q", l, err, *first)
	}
	if b, _ := os.ReadFile(filepath.Join(r.Dir, "last-inbound")); string(b) != fmt.Sprintln(now) {
		t.Errorf("last-inbound %q", b)
	}
	// Open by now: it gets the message all the same.
	inner := pod.shell
	pod.shell = func(c, in string) (string, error) {
		if strings.Contains(c, ".credentials.json") {
			return "", nil
		}
		return inner(c, in)
	}
	if l, err := tm.Begin(context.Background(), "new", "more"); l != "→ new (open)" || err != nil || pod.written["%91"] != "more" || len(*windows) != 1 {
		t.Errorf("%q, %v, typed %q", l, err, pod.written)
	}
}
