package agents

import (
	"context"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"
)

func wrapped(t *testing.T, tm *Timers, pane, name, outcome string) string {
	t.Helper()
	line, err := tm.Wrapped(context.Background(), Leaving{Pane: pane, Name: name, Outcome: outcome})
	if err != nil {
		t.Errorf("%s of %s: %v", outcome, name, err)
	}
	tm.endings.Wait()
	return line
}

// goOn is what each Tick starts with.
func goOn(t *testing.T, tm *Timers) {
	t.Helper()
	if err := tm.finishes(context.Background()); err != nil {
		t.Error(err)
	}
	tm.endings.Wait()
}

func exists(r *Reader, name, file string) bool {
	_, err := os.Stat(filepath.Join(r.Dir, "sessions", name, file))
	return err == nil
}

// closingTerminal is one of which panes go away.
type closingTerminal struct {
	mu sync.Mutex
	fakeTerminal
}

func (c *closingTerminal) close(pane string) {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.panes = slices.DeleteFunc(slices.Clone(c.panes), func(p Pane) bool { return p.ID == pane })
}
func (c *closingTerminal) Panes(context.Context) ([]Pane, error) {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.panes, nil
}

// leaving are agents of which demo was asked to wrap up ten minutes ago.
func leaving(t *testing.T, more map[string]string) (*Reader, *fakePod, *[]string) {
	files := map[string]string{
		"tg/sessions/demo/session.json":         fmt.Sprintf(`{"name":"demo","pane":"%%3","claude_pid":"30","cwd":"/x","wrapup_sent":"%d"}`, now-600),
		"tg/sessions/demo/state.md":             "Notes.\n",
		"tg/topic-map.json":                     `{"demo":{"title":"Demo!","thread":7},"other":{"title":"O"}}`,
		".claude-home/projects/-x/s-demo.jsonl": said(now-4000, "do it") + said(now-600, wrapupMark+": x]"),
	}
	for k, v := range more {
		files[k] = v
	}
	r := idleAgents(t, files)
	shells := &[]string{}
	pod := &fakePod{screens: screens(), shell: func(c, _ string) (string, error) { *shells = append(*shells, c); return "", nil }}
	term := &closingTerminal{fakeTerminal: r.Terminal.(fakeTerminal)}
	r.Terminal, pod.onClose = term, term.close
	return r, pod, shells
}

func TestWrappedCloses(t *testing.T) {
	for _, outcome := range []string{"waiting", "done"} {
		r, pod, shells := leaving(t, nil)
		tm, told := timers(r, pod)
		tm.Scratch = "/scratch"
		if l := wrapped(t, tm, "%3", "demo", outcome); l != "ok: the window closes once this turn ends" {
			t.Error(l)
		}
		if fmt.Sprint(pod.closed) != "[%3]" || len(*told) != 0 || len(pod.written) != 0 {
			t.Errorf("%s: closed %v, told %q, typed %q", outcome, pod.closed, *told, pod.written)
		}
		if exists(r, "demo", "state.md") != (outcome == "waiting") {
			t.Errorf("%s: state.md", outcome)
		}
		for _, f := range []string{"pane", "claude_pid", "wrapup_sent", "closing", "closing_pid"} {
			if v := field(t, r, "demo", f); v != "" {
				t.Errorf("%s: %s is %v", outcome, f, v)
			}
		}
		a := read(t, r)
		if d := a["demo"]; d.State != Closed || value(d.Since) != now || d.Title != "Demo!" || a["other"].Title != "O" || field(t, r, "demo", "cwd") != "/x" {
			t.Errorf("%s: board %+v", outcome, d)
		}
		if b, _ := os.ReadFile(filepath.Join(r.Dir, "topic-map.json")); !strings.Contains(string(b), `"thread":7`) || !strings.Contains(string(b), `"closed":"1"`) {
			t.Errorf("topic-map.json: %s", b)
		}
		if len(*shells) != 1 || !strings.Contains((*shells)[0], "rm -rf --one-file-system -- '/scratch/demo'") {
			t.Errorf("scratch: %q", *shells)
		}
	}
}

func TestWrappedNote(t *testing.T) {
	r, pod, _ := leaving(t, nil)
	tm, told := timers(r, pod)
	say := func(outcome, note string) *Wrapped {
		if _, err := tm.Wrapped(context.Background(), Leaving{"%3", "demo", outcome, note}); err != nil {
			t.Fatal(err)
		}
		tm.endings.Wait()
		return read(t, r)["demo"].Wrapped
	}
	if w := say("busy", " Tests run.\n Then the release. "); w == nil || *w != (Wrapped{now, "busy", "Tests run. Then the release."}) {
		t.Errorf("busy: %+v", w)
	}
	if w := say("busy", ""); w == nil || w.Outcome != "busy" {
		t.Errorf("without a note the last one stays: %+v", w)
	}
	if w := say("waiting", strings.Repeat("é", 600)); w == nil || w.Outcome != "waiting" || len([]rune(w.Note)) != 500 {
		t.Errorf("waiting: %+v", w)
	}
	if d := read(t, r)["demo"]; d.State != Closed || d.Title != "Demo!" || len(*told) != 0 {
		t.Errorf("%+v, told %q", d, *told)
	}
}

func TestWrappedBusy(t *testing.T) {
	r, pod, _ := leaving(t, nil)
	tm, told := timers(r, pod)
	if l := wrapped(t, tm, "%3", "demo", "busy"); !strings.HasPrefix(l, "ok: staying open") {
		t.Error(l)
	}
	if field(t, r, "demo", "wrapup_sent") != "" || len(pod.closed)+len(*told) != 0 || !exists(r, "demo", "state.md") {
		t.Errorf("closed %v, told %q", pod.closed, *told)
	}
}

func TestOnlyTheAgentItself(t *testing.T) {
	r, pod, _ := leaving(t, nil)
	tm, _ := timers(r, pod)
	var no Refusal
	for _, l := range []Leaving{{"%1", "demo", "done", ""}, {"", "demo", "done", ""}, {"%3", "demo", "gone", ""}} {
		if _, err := tm.Wrapped(context.Background(), l); !errors.As(err, &no) {
			t.Errorf("%+v: %v", l, err)
		}
	}
	if _, err := tm.Wrapped(context.Background(), Leaving{Pane: "%3", Name: "nobody", Outcome: "done"}); !errors.Is(err, ErrUnknown) {
		t.Error(err)
	}
	tm.endings.Wait()
	if len(pod.closed) != 0 {
		t.Errorf("closed %v", pod.closed)
	}
}

func TestSomeoneWroteDuringTheWrapUp(t *testing.T) {
	r, pod, _ := leaving(t, map[string]string{".claude-home/projects/-x/s-demo.jsonl": said(now-600, wrapupMark+": x]") + said(now-300, "wait")})
	tm, _ := timers(r, pod)
	if l := wrapped(t, tm, "%3", "demo", "waiting"); !strings.HasPrefix(l, "not wrapped") || len(pod.closed) != 0 || field(t, r, "demo", "wrapup_sent") != "" {
		t.Errorf("%q, closed %v", l, pod.closed)
	}
	// Between its answer and the end of its turn.
	r, pod, _ = leaving(t, nil)
	tm, told := timers(r, pod)
	busy, looks := pod.screens["%3"], 0
	pod.screens["%3"] = typed
	tm.Sleep = func(time.Duration) {
		if looks++; looks == 3 {
			f := filepath.Join(r.Config, "projects/-x/s-demo.jsonl")
			b, _ := os.ReadFile(f)
			os.WriteFile(f, append(b, said(now, "one more thing")...), 0o600)
			pod.screens["%3"] = busy
		}
	}
	wrapped(t, tm, "%3", "demo", "done")
	if len(pod.closed) != 0 || !exists(r, "demo", "state.md") || field(t, r, "demo", "closing") != "" || field(t, r, "demo", "pane") != "%3" {
		t.Errorf("closed %v", pod.closed)
	}
	if len(*told) != 1 || !strings.Contains((*told)[0], "Agent demo stays open after all: someone wrote to it") {
		t.Errorf("told %q", *told)
	}
}

func TestTurnDoesNotEnd(t *testing.T) {
	r, pod, _ := leaving(t, nil)
	pod.screens["%3"] = ask
	tm, told := timers(r, pod)
	wrapped(t, tm, "%3", "demo", "done")
	if len(pod.closed) != 0 || len(*told) != 1 || !strings.Contains((*told)[0], "stays open after all: its turn did not end") || !exists(r, "demo", "state.md") {
		t.Errorf("closed %v, told %q", pod.closed, *told)
	}
}

// 2026-12-24, imagebot: Claude was gone before it was closed, and Scott was
// told that it stays open.
func TestGoneBeforeItIsClosed(t *testing.T) {
	r, pod, _ := leaving(t, nil)
	pod.screens["%3"] = typed
	tm, told := timers(r, pod)
	looks := 0
	tm.Sleep = func(time.Duration) {
		if looks++; looks == 3 {
			pod.onClose("%3")
		}
	}
	wrapped(t, tm, "%3", "demo", "done")
	if len(*told) != 0 || len(pod.closed) != 0 || exists(r, "demo", "state.md") || read(t, r)["demo"].State != Closed || field(t, r, "demo", "pane") != "" {
		t.Errorf("told %q, closed %v, pane %v", *told, pod.closed, field(t, r, "demo", "pane"))
	}
}

// A second one, or a new Claude in its place, is left alone.
func TestClosedOnce(t *testing.T) {
	r, pod, _ := leaving(t, nil)
	tm, told := timers(r, pod)
	wrapped(t, tm, "%3", "demo", "waiting")
	tm.finishLater(context.Background(), "demo")
	tm.endings.Wait()
	goOn(t, tm)
	if len(pod.closed) != 1 {
		t.Errorf("closed %v", pod.closed)
	}
	r, pod, _ = leaving(t, map[string]string{"tg/sessions/demo/session.json": `{"name":"demo","pane":"%3","claude_pid":"30","closing":"done","closing_pid":"29"}`})
	tm, told = timers(r, pod)
	goOn(t, tm)
	if len(pod.closed)+len(*told) > 1 || strings.Contains(fmt.Sprint(*told), "demo") || field(t, r, "demo", "closing") != "" || !exists(r, "demo", "state.md") {
		t.Errorf("closed %v, told %q", pod.closed, *told)
	}
}

// The server was restarted, or could not reach tmux, before the window closed.
func TestClosesAfterARestart(t *testing.T) {
	r, pod, _ := leaving(t, map[string]string{"tg/sessions/demo/session.json": fmt.Sprintf(
		`{"name":"demo","pane":"%%3","claude_pid":"30","closing":"waiting","closing_pid":"30","closing_at":"%d","wrapup_sent":"%d"}`, now-50, now-600)})
	tm, told := timers(r, pod)
	tm.Pod = &hookPod{fakePod: pod, fail: errors.New("no server running")}
	goOn(t, tm)
	if fmt.Sprint(pod.closed) != "[%3]" || strings.Contains(fmt.Sprint(*told), "demo") || pod.written["%3"] != "" {
		t.Errorf("closed %v, told %q, typed %q", pod.closed, *told, pod.written["%3"])
	}
}

func TestWrappedClearsGeneral(t *testing.T) {
	for _, outcome := range []string{"waiting", "done"} {
		r, pod, _ := leaving(t, map[string]string{"tg/sessions/cleared/state.md": "Notes.\n"})
		tm, told := timers(r, pod)
		if l := wrapped(t, tm, "%2", "cleared", outcome); l != "ok: your context is cleared once this turn ends" {
			t.Error(l)
		}
		want := map[string]any{"waiting": "1", "done": ""}[outcome]
		if pod.written["%2"] != "/clear" || len(pod.closed)+len(*told) != 0 || field(t, r, "cleared", "pending_state") != want || field(t, r, "cleared", "pane") != "%2" {
			t.Errorf("%s: typed %q, closed %v, pending %v", outcome, pod.written["%2"], pod.closed, field(t, r, "cleared", "pending_state"))
		}
		if exists(r, "cleared", "state.md") != (outcome == "waiting") {
			t.Errorf("%s: state.md", outcome)
		}
	}
}

// /clear was sent, then one look fails: general may be empty, so its notes have
// to come back.
func TestClearedButNotSeen(t *testing.T) {
	r, fake, _ := leaving(t, map[string]string{"tg/sessions/cleared/state.md": "Notes.\n"})
	tm, _ := timers(r, fake)
	tm.Pod = &hookPod{fakePod: fake, onEnter: func(string) error { return errors.New("capture-pane failed") }}
	wrapped(t, tm, "%2", "cleared", "waiting")
	if fake.written["%2"] != "/clear" || field(t, r, "cleared", "pending_state") != "1" || field(t, r, "cleared", "closing") != "" {
		t.Errorf("typed %q, pending %v, closing %v", fake.written["%2"], field(t, r, "cleared", "pending_state"), field(t, r, "cleared", "closing"))
	}
	// Nothing was typed: no notes in front of a conversation that goes on.
	r, fake, _ = leaving(t, nil)
	fake.screens["%2"] = typed
	tm, _ = timers(r, fake)
	wrapped(t, tm, "%2", "cleared", "waiting")
	if fake.written["%2"] != "" || field(t, r, "cleared", "pending_state") == "1" || field(t, r, "cleared", "closing") != "" {
		t.Errorf("typed %q, pending %v", fake.written["%2"], field(t, r, "cleared", "pending_state"))
	}
}

// A server that stops leaves the rest to the next one.
func TestStopWhileItWaits(t *testing.T) {
	r, pod, _ := leaving(t, nil)
	pod.screens["%3"] = typed
	tm, told := timers(r, pod)
	looks := 0
	tm.Sleep = func(time.Duration) {
		if looks++; looks == 3 {
			tm.stopping.Store(true)
		}
	}
	wrapped(t, tm, "%3", "demo", "done")
	tm.Stop()
	if looks != 3 || len(pod.closed)+len(*told) != 0 || field(t, r, "demo", "closing") != "done" {
		t.Errorf("%d looks, closed %v, told %q", looks, pod.closed, *told)
	}
}

// A command typed in tmux shows that someone is there.
func TestCommandDuringTheWrapUp(t *testing.T) {
	r, pod, _ := leaving(t, map[string]string{".claude-home/projects/-x/s-demo.jsonl": said(now-300, "<command-name>/model</command-name>")})
	tm, _ := timers(r, pod)
	if l := wrapped(t, tm, "%3", "demo", "waiting"); !strings.HasPrefix(l, "not wrapped") {
		t.Error(l)
	}
}

// Against a real tmux: only that window goes.
func TestTmuxClose(t *testing.T) {
	if _, err := exec.LookPath("tmux"); err != nil {
		t.Skip("no tmux here")
	}
	tm := &Tmux{Socket: filepath.Join(t.TempDir(), "sock")}
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	for _, a := range [][]string{
		{"-f", "/dev/null", "new-session", "-d", "-s", "main", "-n", "one", "sleep 60"},
		{"new-window", "-d", "-t", "main:", "-n", "two", "sleep 60"},
	} {
		if _, err := tm.run(ctx, a...); err != nil {
			t.Fatal(err)
		}
	}
	defer tm.run(context.Background(), "kill-server")
	panes, _ := tm.Panes(ctx)
	if len(panes) != 2 {
		t.Fatalf("%+v", panes)
	}
	if err := tm.Close(ctx, panes[1].ID); err != nil {
		t.Fatal(err)
	}
	if left, err := tm.Panes(ctx); err != nil || len(left) != 1 || left[0].Window != "one" {
		t.Errorf("%+v, %v", left, err)
	}
}
