package agents

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

const (
	rule    = "────────────────────\n"
	box     = "● Done.\n\n" + rule + "❯ \n" + rule + "  5h: 64% | 7d: 33%\n  ⏵⏵ auto mode on (shift+tab to cycle)\n"
	typed   = "● Done.\n\n" + rule + "❯ half a thought\n" + rule + "  5h: 64%\n"
	ask     = rule + " Bash command\n   rm x\n Do you want to proceed?\n ❯ 1. Yes\n   2. No\n"
	menu    = rule + "❯ 1. Yes\n  2. No\n"
	trust   = rule + " Is this a project you created or one you trust?\n ❯ No, exit\n   Yes, I trust this folder\n"
	listed  = rule + "❯ \n" + rule + "  5h: 64%\n  ● main\n  ◯ Explore  look around\n"
	inSub   = rule + "❯ Message @Explore…\n" + rule + "  5h: 64%\n  ◯ main\n  ● Explore  look around\n"
	onMainC = rule + "❯ \n" + rule + "❯ ● main\n  ◯ Explore  look around\n"
	onSub   = rule + "❯ \n" + rule + "  ● main\n❯ └ ◯ Explore  look around\n"
	inBox   = rule + "❯ \n" + rule + "❯ └ ◯ Explore  look around\n" // the keys stay in the list
	toMain  = rule + "❯ Message @Explore…\n" + rule + "❯ ◯ main\n  ● Explore  look around\n"
)

func TestScreens(t *testing.T) {
	for name, w := range map[string]struct {
		screen       string
		ready, empty bool
		key          string
	}{
		"box":              {box, true, true, ""},
		"half-typed":       {typed, true, false, ""},
		"permission":       {ask, false, false, ""},
		"menu under rule":  {menu, false, false, ""},
		"trust":            {trust, false, false, ""},
		"list, main shown": {listed, true, true, ""},
		"subagent shown":   {inSub, true, false, "Down"},
		"cursor on main":   {onMainC, true, true, "Up"},
		"cursor on sub":    {onSub, true, true, "Up"},
		"main not shown":   {toMain, true, false, "Enter"},
		"nothing":          {"", false, false, ""},
	} {
		ready, empty := inputBox(w.screen)
		if key := focusKey(w.screen); ready != w.ready || empty != w.empty || key != w.key {
			t.Errorf("%s: ready %v, empty %v, key %q; want %v, %v, %q", name, ready, empty, key, w.ready, w.empty, w.key)
		}
	}
}

// fakePod is the agents' container, with one screen per pane.
type fakePod struct {
	screens map[string]string
	used    time.Time
	looked  func() // runs when somebody asks who used a pane
	keys    []string
	written map[string]string
	closed  []string
	onClose func(pane string)
	onNew   func(window, command string) (string, error)
	renamed []string
	shell   func(command, input string) (string, error)
}

func (p *fakePod) Screen(_ context.Context, pane string) (string, error) { return p.screens[pane], nil }
func (p *fakePod) Key(_ context.Context, pane, key string) error {
	p.keys = append(p.keys, pane+" "+key)
	if key == "Enter" {
		p.screens[pane] = strings.Replace(p.screens[pane], "❯ (typed)\n", "❯ \n", 1)
	}
	return nil
}
func (p *fakePod) Write(_ context.Context, pane, text string) error {
	p.written[pane] += text
	p.screens[pane] = strings.Replace(p.screens[pane], "❯ \n", "❯ (typed)\n", 1)
	return nil
}
func (p *fakePod) LastUsed(context.Context, string) (time.Time, error) {
	if p.looked != nil {
		p.looked()
	}
	return p.used, nil
}
func (p *fakePod) Close(_ context.Context, pane string) error {
	p.closed = append(p.closed, pane)
	if p.onClose != nil {
		p.onClose(pane)
	}
	return nil
}
func (p *fakePod) New(_ context.Context, window, command string) (string, error) {
	return p.onNew(window, command)
}
func (p *fakePod) Rename(_ context.Context, pane, window string) error {
	p.renamed = append(p.renamed, pane+" "+window)
	return nil
}
func (p *fakePod) Shell(_ context.Context, command, input string) (string, error) {
	return p.shell(command, input)
}

// timers answers the login question itself; the rest of the shell is the pod's.
func timers(r *Reader, pod *fakePod) (*Timers, *[]string) {
	told := &[]string{}
	if pod.written == nil {
		pod.written = map[string]string{}
	}
	return &Timers{Reader: r, Pod: pod, Question: func(_ context.Context, name, s string) error { *told = append(*told, name+"? "+s); return nil }, Log: slog.New(slog.DiscardHandler), Sleep: func(time.Duration) {},
		Notify: func(_ context.Context, s string) error { *told = append(*told, s); return nil }}, told
}

func tick(t *testing.T, tm *Timers) {
	t.Helper()
	if err := tm.Tick(context.Background()); err != nil {
		t.Fatal(err)
	}
}

// field reads one field of an agent's registry entry.
func field(t *testing.T, r *Reader, name, key string) any {
	t.Helper()
	m := map[string]any{}
	if _, err := readJSON(filepath.Join(r.Dir, "sessions", name, "session.json"), &m); err != nil {
		t.Fatal(err)
	}
	return m[key]
}

func stamp(at int64) string { return time.Unix(at, 0).UTC().Format("2006-01-02T15:04:05.000Z") }

func said(at int64, text string) string {
	return fmt.Sprintf(`{"type":"user","timestamp":%q,"origin":{"kind":"human"},"message":{"role":"user","content":%q}}`+"\n", stamp(at), text)
}

func answer(at int64) string {
	return fmt.Sprintf(`{"type":"assistant","timestamp":%q,"message":{"content":[{"type":"text","text":"ok"}]}}`+"\n", stamp(at))
}

func refused(at int64, text string) string {
	return fmt.Sprintf(`{"type":"assistant","isApiErrorMessage":true,"timestamp":%q,"message":{"content":[{"type":"text","text":%q}]}}`+"\n", stamp(at), text)
}

const cleared = `{"type":"user","isMeta":true,"message":{"content":"<local-command-caveat>x"}}
{"type":"user","message":{"content":"<command-name>/clear</command-name>"}}
{"type":"user","origin":{"kind":"task-notification"},"message":{"content":"a task ended"}}
`

// six agents, each in its own pane, idle for an hour.
func idleAgents(t *testing.T, more map[string]string) *Reader {
	term := fakeTerminal{procs: map[int]Proc{}}
	files := map[string]string{}
	for i, n := range []string{"busy", "cleared", "demo", "dialog", "fresh", "late"} {
		pid, pane := 10*(i+1), fmt.Sprintf("%%%d", i+1)
		term.panes = append(term.panes, Pane{pane, pid, n})
		term.procs[pid] = Proc{pid, 1, "claude", "1"}
		status, since, extra := "idle", int64(now-3600), ""
		switch n {
		case "busy":
			status = "busy"
		case "cleared":
			extra = `,"role":"general"`
		case "fresh":
			since = now - 60
		case "late":
			extra = fmt.Sprintf(`,"wrapup_sent":"%d"`, now-1000)
		}
		files["tg/sessions/"+n+"/session.json"] = fmt.Sprintf(`{"name":%q,"pane":%q,"claude_pid":"%d","cwd":"/x"%s}`, n, pane, pid, extra)
		files[fmt.Sprintf(".claude-home/sessions/%d.json", pid)] = strings.Replace(claudeFile(pid, "1", status, since), "{", `{"sessionId":"s-`+n+`",`, 1)
	}
	files[".claude-home/projects/-x/s-cleared.jsonl"] = cleared
	for k, v := range more {
		files[k] = v
	}
	return setup(t, term, files)
}

func screens() map[string]string {
	return map[string]string{"%1": box, "%2": box, "%3": box, "%4": ask, "%5": box, "%6": box}
}

func TestWrapUps(t *testing.T) {
	r, pod := idleAgents(t, nil), &fakePod{screens: screens()}
	tm, told := timers(r, pod)
	tick(t, tm)
	if len(pod.written) != 1 || !strings.HasPrefix(pod.written["%3"], wrapupMark) || strings.Contains(pod.written["%3"], "\n") ||
		!strings.Contains(pod.written["%3"], "wrapped demo waiting") || strings.Contains(pod.written["%3"], "%!") {
		t.Errorf("typed %q, want only demo asked", pod.written)
	}
	if s := field(t, r, "demo", "wrapup_sent"); s != fmt.Sprint(now) || field(t, r, "demo", "cwd") != "/x" {
		t.Errorf("wrapup_sent is %v; the other fields must stay", s)
	}
	if len(*told) != 1 || !strings.Contains((*told)[0], "Agent late was asked to wrap up 16 min ago") {
		t.Errorf("told %q", *told)
	}
	// All of it once.
	tick(t, tm)
	if len(*told) != 1 || strings.Count(pod.written["%3"], wrapupMark) != 1 {
		t.Errorf("a second time: told %q, typed %q", *told, pod.written)
	}
	// The countdown agrees: nothing is due for an empty conversation.
	a := read(t, r)
	if a["cleared"].State != Idle || a["cleared"].WrapupAt != nil || value(a["fresh"].WrapupAt) != now-60+45*60 {
		t.Errorf("cleared: %+v, fresh: %+v", a["cleared"], a["fresh"])
	}
}

func TestClearedAgentIsAskedOnceSpokenTo(t *testing.T) {
	for text, want := range map[string]bool{
		"[From home] all done": true,
		"\n<pasted_content id=\"1\">\n" + wrapupMark + ": this session is idle": false,
	} {
		r := idleAgents(t, map[string]string{".claude-home/projects/-x/s-cleared.jsonl": cleared + said(now-3700, text)})
		pod := &fakePod{screens: screens()}
		tm, _ := timers(r, pod)
		tick(t, tm)
		if got := pod.written["%2"] != ""; got != want {
			t.Errorf("after %q: asked %v, want %v", text, got, want)
		}
	}
}

func TestAskedMeanwhileBySomebodyElse(t *testing.T) {
	r, pod := idleAgents(t, nil), &fakePod{screens: screens()}
	pod.looked = func() {
		if err := r.set(context.Background(), "demo", map[string]string{"wrapup_sent": "5"}); err != nil {
			t.Fatal(err)
		}
	}
	tm, _ := timers(r, pod)
	tick(t, tm)
	if len(pod.written) != 0 {
		t.Errorf("typed %q", pod.written)
	}
}

// late runs "session.sh wrapped" while demo is asked.
func TestAnsweredMeanwhile(t *testing.T) {
	r, pod := idleAgents(t, nil), &fakePod{screens: screens()}
	pod.looked = func() {
		if err := r.set(context.Background(), "late", map[string]string{"wrapup_sent": ""}); err != nil {
			t.Fatal(err)
		}
	}
	tm, told := timers(r, pod)
	tick(t, tm)
	if len(*told) != 0 {
		t.Errorf("told %q", *told)
	}
}

// Transcripts of one config dir that cannot be read stop only its agents.
func TestUnreadableTranscripts(t *testing.T) {
	r := idleAgents(t, map[string]string{
		"tg/sessions/demo/session.json":  `{"pane":"%3","claude_pid":"30","config_dir":"$DIR/.claude-work"}`,
		".claude-work/sessions/30.json":  claudeFile(30, "1", "idle", now-3600),
		"tg/sessions/fresh/session.json": `{"pane":"%5","claude_pid":"50"}`,
		".claude-home/sessions/50.json":  claudeFile(50, "1", "idle", now-3600),
	})
	pod := &fakePod{screens: screens()}
	tm, _ := timers(r, pod)
	if err := tm.Tick(context.Background()); err == nil || !strings.Contains(err.Error(), "usage limit of work") {
		t.Errorf("error %v", err)
	}
	if pod.written["%3"] != "" || pod.written["%5"] == "" {
		t.Errorf("typed %q, want only fresh asked", pod.written)
	}
}

func TestNobodyIsDisturbed(t *testing.T) {
	r, pod := idleAgents(t, nil), &fakePod{screens: screens(), used: time.Unix(now-120, 0)}
	tm, _ := timers(r, pod)
	tick(t, tm)
	pod.used, pod.screens["%3"] = time.Time{}, typed
	tick(t, tm)
	if len(pod.written)+len(pod.keys) != 0 {
		t.Errorf("typed %q, pressed %q", pod.written, pod.keys)
	}
}

func TestDryRunChangesNothing(t *testing.T) {
	r := idleAgents(t, map[string]string{
		".claude-home/projects/-x/other.jsonl": refused(now-60, "You've hit your 5-hour limit · resets 11am (UTC)"),
		"tg/claude-limit/queue.jsonl":          `{"name":"demo","text":"x","at":"1"}` + "\n",
	})
	pod := &fakePod{screens: screens()}
	tm, told := timers(r, pod)
	tm.Dry = true
	var log strings.Builder
	tm.Log = slog.New(slog.NewTextHandler(&log, nil))
	tick(t, tm)
	os.Remove(filepath.Join(r.Config, "projects/-x/other.jsonl"))
	tm.scanners = nil
	tick(t, tm)
	tick(t, tm)
	if len(pod.written)+len(pod.keys)+len(*told) != 0 || field(t, r, "demo", "wrapup_sent") != nil {
		t.Errorf("typed %q, told %q", pod.written, *told)
	}
	if _, err := os.Stat(filepath.Join(r.Dir, "claude-limit/home.json")); err == nil {
		t.Error("recorded the limit")
	}
	for _, want := range []string{"record the 5-hour limit until 11:00", "ask it to wrap up", "wrap-up is unanswered", "deliver the queue"} {
		if strings.Count(log.String(), want) != 1 {
			t.Errorf("want %q once in\n%s", want, &log)
		}
	}
}

// A limit from start to end, with messages waiting for it.
func TestLimit(t *testing.T) {
	at := int64(now)
	r := idleAgents(t, map[string]string{
		".claude-home/projects/-x/sub/a.jsonl": answer(now-7200) + refused(now-60, "You've hit your 5-hour limit · resets 9:30am (UTC)"),
		"tg/sessions/shut/session.json":        `{"name":"shut"}`,
		"tg/claude-limit/queue.jsonl": `{"name":"shut","text":"first; $(x) 'q' ","at":"` + fmt.Sprint(now-30) + `"}` + "\n" +
			"broken\n" + `{"name":"gone","text":"second","at":"` + fmt.Sprint(now-20) + `"}` + "\n",
	})
	r.Now = func() time.Time { return time.Unix(at, 0).UTC() } // 08:00
	pod := &fakePod{screens: screens()}
	var delivered []string
	pod.shell = func(command, input string) (string, error) {
		return "dir\n", nil
	}
	pod.onNew = func(window, command string) (string, error) {
		delivered = append(delivered, window+" < "+firstOf(command))
		return "%3", nil
	}
	tm, told := timers(r, pod)
	tick(t, tm)
	tick(t, tm)
	if len(*told) != 1 || !strings.Contains((*told)[0], "the 5-hour limit is reached (home), it resets at 09:30.") {
		t.Errorf("told %q", *told)
	}
	if len(pod.written)+len(delivered) != 0 {
		t.Errorf("during the limit: typed %q, delivered %q", pod.written, delivered)
	}
	if l := r.limit("home"); !l.on() || l.Start != text(fmt.Sprint(now-60)) || l.Reset != text(fmt.Sprint(now+5400)) {
		t.Errorf("recorded %+v", l)
	}
	*told = nil
	at = now + 5400
	tick(t, tm)
	if len(delivered) != 1 || !strings.HasSuffix(delivered[0], `shut < first; $(x) 'q'  [Sent at 07:59, held until Claude's usage limit reset.]`) {
		t.Errorf("delivered %q", delivered)
	}
	if len(*told) != 3 || !strings.Contains((*told)[0], "could not be read") || !strings.HasSuffix((*told)[1], "was not delivered after the reset: unknown agent gone\n\nThe message:\nsecond") ||
		!strings.HasPrefix((*told)[2], "Agent late was asked to wrap up") { // 15 minutes, without those of the limit
		t.Errorf("told %q", *told)
	}
	if l := r.limit("home"); l.on() || l.End.seconds() != now+5400 {
		t.Errorf("recorded %+v", l)
	}
	if b, _ := os.ReadFile(filepath.Join(r.Dir, "claude-limit/queue.jsonl")); len(b) != 0 {
		t.Errorf("left in the queue: %s", b)
	}
	// The limit does not count as idle.
	if a := read(t, r)["fresh"]; value(a.WrapupAt) != now-60+45*60+5460 {
		t.Errorf("fresh is due at %d", value(a.WrapupAt)-now)
	}
}

func TestLimitEndsEarlyOrShowsInTheUsage(t *testing.T) {
	// Someone was answered after it.
	r := idleAgents(t, map[string]string{
		".claude-home/projects/-x/a.jsonl": refused(now-60, "You've hit your 5-hour limit · resets 11am (UTC)") + answer(now-50),
		"tg/claude-usage/home.json":        fmt.Sprintf(`{"five_hour":{"used_percentage":100,"resets_at":%d},"at":%d}`, now+100, now-9),
	})
	tm, told := timers(r, &fakePod{screens: screens()})
	tick(t, tm)
	if strings.Contains(strings.Join(*told, ""), "limit") || r.limit("home") != nil {
		t.Errorf("told %q", *told)
	}
	// No transcript shows one, the status line does. It takes the later one.
	r = idleAgents(t, map[string]string{"tg/claude-usage/home.json": fmt.Sprintf(
		`{"five_hour":{"used_percentage":100,"resets_at":%d},"seven_day":{"used_percentage":100.0,"resets_at":%d},"at":%d}`, now+100, now+200, now-9)})
	tm, told = timers(r, &fakePod{screens: screens()})
	tick(t, tm)
	if len(*told) != 1 || !strings.Contains((*told)[0], "the weekly limit is reached") {
		t.Errorf("told %q", *told)
	}
}

func TestQueueIsLeftToWhoeverDeliversIt(t *testing.T) {
	r := idleAgents(t, map[string]string{"tg/claude-limit/queue.jsonl": `{"name":"demo","text":"x","at":"1"}` + "\n"})
	tm, _ := timers(r, &fakePod{screens: screens(), shell: func(string, string) (string, error) {
		t.Error("delivered")
		return "", nil
	}})
	if err := locked(context.Background(), filepath.Join(r.Dir, "claude-limit/.lock"), 0, func() error { tick(t, tm); return nil }); err != nil {
		t.Fatal(err)
	}
}

func TestResetTime(t *testing.T) {
	paris, err := time.LoadLocation("Europe/Paris")
	if err != nil {
		t.Fatal(err)
	}
	at := time.Date(2026, 12, 30, 17, 10, 0, 0, paris)
	for text, want := range map[string]time.Time{
		"You've hit your 5-hour limit · resets 8pm (Europe/Paris)":           time.Date(2026, 12, 30, 20, 0, 0, 0, paris),
		"You've hit your 5-hour limit · resets 1:30am (Europe/Paris)":        time.Date(2026, 12, 31, 1, 30, 0, 0, paris),
		"You've hit your weekly limit · resets Jan 2, 3pm (Europe/Paris)":    time.Date(2027, 1, 2, 15, 0, 0, 0, paris),
		"You've hit your weekly limit · resets Dec 31, 3:15pm (UTC)":         time.Date(2026, 12, 31, 15, 15, 0, 0, time.UTC),
		"Usage limit reached · set to continue automatically at 5pm":         time.Date(2026, 12, 31, 17, 0, 0, 0, paris),
		"Usage limit reached again · set to continue automatically at 9 PM":  time.Date(2026, 12, 30, 21, 0, 0, 0, paris),
		"You've hit your 5-hour limit · resets at some point (Europe/Paris)": at.Add(5 * time.Hour),
		"You've hit your 5-hour limit":                                       at.Add(5 * time.Hour),
		"You've hit your weekly limit · resets Nov 30, 3pm (Europe/Paris)":   at.Add(5 * time.Hour),
	} {
		if got := resetTime(text, at); !got.Equal(want) {
			t.Errorf("%s: %s, want %s", text, got, want)
		}
	}
}

// A line that is still being written is read once it is whole.
func TestScanGoesOn(t *testing.T) {
	dir := t.TempDir()
	f := filepath.Join(dir, "projects/x/a.jsonl")
	os.MkdirAll(filepath.Dir(f), 0o755)
	line := refused(now-60, "You've hit your 5-hour limit · resets 11am (UTC)")
	add := func(s string) {
		file, err := os.OpenFile(f, os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o644)
		if err != nil {
			t.Fatal(err)
		}
		file.WriteString(s)
		file.Close()
	}
	var s scanner
	at := time.Unix(now, 0).UTC()
	for _, w := range []struct {
		add string
		on  bool
	}{{line[:80], false}, {line[80:], true}, {answer(now - 1), false}} {
		add(w.add)
		os.Chtimes(f, at, at)
		if err := s.scan(dir, at); err != nil {
			t.Fatal(err)
		}
		if on := s.limit(at) != nil; on != w.on {
			t.Errorf("after %q: on %v", w.add, on)
		}
	}
}

// Types into a program with an input box like Claude's, in a real tmux.
func TestTypingInTmux(t *testing.T) {
	if _, err := exec.LookPath("tmux"); err != nil {
		t.Skip("no tmux here")
	}
	t.Setenv("LC_ALL", "C.UTF-8") // else tmux gives "_" for the box's border
	dir := t.TempDir()
	tm := &Tmux{Socket: filepath.Join(dir, "sock")}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	script := filepath.Join(dir, "claude.sh")
	os.WriteFile(script, []byte(`stty -icanon
while :; do printf '\033[H\033[2J────\n❯\302\240'; IFS= read -r l; printf '%s\n' "$l" >> "$1"; done
`), 0o644)
	got := filepath.Join(dir, "got")
	if _, err := tm.run(ctx, "-f", "/dev/null", "new-session", "-d", "-s", "main", "-x", "200", "-y", "60", "bash "+script+" "+got); err != nil {
		t.Fatal(err)
	}
	defer tm.run(context.Background(), "kill-server")
	panes, err := tm.Panes(ctx)
	if err != nil {
		t.Fatal(err)
	}
	sleep := func(d time.Duration) { time.Sleep(d / 10) }
	// 4000 characters a piece: the first ends in ";", and é is two bytes.
	long := strings.Repeat("é", 3999) + ";" + strings.Repeat("€", 4100) + `\;`
	for _, s := range []string{"-l Enter; $(touch x) #{pane_id}\nsecond line;", long} {
		if err := (typist{tm, sleep}).send(ctx, panes[0].ID, s); err != nil {
			t.Fatal(err)
		}
	}
	want := "-l Enter; $(touch x) #{pane_id} second line;\n" + long + "\n"
	var b []byte
	for range 50 {
		if b, _ = os.ReadFile(got); string(b) == want {
			break
		}
		time.Sleep(50 * time.Millisecond)
	}
	if string(b) != want {
		t.Errorf("got %d bytes, want %d: %.80q", len(b), len(want), b)
	}
	if at, err := tm.LastUsed(ctx, panes[0].ID); err != nil || !at.IsZero() {
		t.Errorf("used at %v, %v", at, err)
	}
	if out, err := tm.Shell(ctx, `echo "$(cat)" two; false`, "one 'x' é"); err != nil || out != "one 'x' é two\n" {
		t.Errorf("shell: %q, %v", out, err)
	}
	if _, err := tm.Shell(ctx, "echo #{x}", ""); !errors.Is(err, ErrNotRun) {
		t.Errorf("took a command with a tmux format: %v", err)
	}
	// Given up while it runs: not the same as never started.
	short, cancel2 := context.WithTimeout(ctx, 300*time.Millisecond)
	defer cancel2()
	if _, err := tm.Shell(short, "sleep 1", ""); err == nil || errors.Is(err, ErrNotRun) {
		t.Errorf("given up: %v", err)
	}
	if _, err := (&Tmux{Socket: filepath.Join(dir, "none")}).Shell(ctx, "true", ""); !errors.Is(err, ErrNotRun) {
		t.Errorf("no server: %v", err)
	}
}

func TestSetKeepsWhatItDoesNotKnow(t *testing.T) {
	r := setup(t, fakeTerminal{}, map[string]string{"tg/sessions/demo/session.json": `{"cwd":"/x","n":5}`})
	if err := r.set(context.Background(), "demo", map[string]string{"pane": "%1"}); err != nil {
		t.Fatal(err)
	}
	b, _ := os.ReadFile(filepath.Join(r.Dir, "sessions/demo/session.json"))
	var got map[string]any
	if err := json.Unmarshal(b, &got); err != nil || got["cwd"] != "/x" || got["n"] != 5.0 || got["pane"] != "%1" {
		t.Errorf("got %s, %v", b, err)
	}
	if err := r.set(context.Background(), "gone", nil); err == nil {
		t.Error("wrote an agent that is not registered")
	}
	// session.sh holds the same lock.
	err := locked(context.Background(), filepath.Join(r.Dir, "sessions/.lock"), 0, func() error {
		return locked(context.Background(), filepath.Join(r.Dir, "sessions/.lock"), 0, func() error { return nil })
	})
	if !errors.Is(err, errBusy) {
		t.Errorf("took a lock that is held: %v", err)
	}
}

func TestLogins(t *testing.T) {
	r := setup(t, fakeTerminal{}, map[string]string{"tg/sessions/a/session.json": `{"config_dir":"/c/.claude-work"}`})
	pod := &fakePod{shell: func(command, _ string) (string, error) {
		if !strings.Contains(command, "'/c/.claude-work/.credentials.json'") {
			t.Errorf("command %q", command)
		}
		return "1800000000123 /c/.claude-work\n " + r.Config + "\n", nil
	}}
	at, err := r.Logins(context.Background(), pod)
	if err != nil || len(at) != 1 || at["/c/.claude-work"] != 1800000000 {
		t.Errorf("got %v, %v", at, err)
	}
}

// queuedFor gives idle agents, and closed ones for whom q has messages.
func queuedFor(t *testing.T, names ...string) *Reader {
	files := map[string]string{"tg/claude-limit/queue.jsonl": q(names...)}
	for _, n := range names {
		files["tg/sessions/"+n+"/session.json"] = fmt.Sprintf(`{"name":%q}`, n)
	}
	return idleAgents(t, files)
}

func q(names ...string) string {
	s := ""
	for i, n := range names {
		s += fmt.Sprintf(`{"name":%q,"text":"m%d","at":"1"}`+"\n", n, i)
	}
	return s
}

func left(r *Reader) string {
	b, _ := os.ReadFile(filepath.Join(r.Dir, "claude-limit/queue.jsonl"))
	return string(b)
}

// code-server restarting: tmux does not answer.
func TestTmuxDown(t *testing.T) {
	r := queuedFor(t, "one", "two", "three")
	tm, told := timers(r, &fakePod{screens: screens(), shell: func(string, string) (string, error) {
		return "", fmt.Errorf("%w: error connecting to socket", ErrNotRun)
	}})
	if err := tm.Tick(context.Background()); err == nil {
		t.Error("no error")
	}
	if left(r) != q("one", "two", "three") || len(*told) != 0 && strings.Contains((*told)[0], "sent to") {
		t.Errorf("left %q though nothing was typed; told %q", left(r), *told)
	}
}

// SIGTERM or the 20 minutes end during the first delivery.
func TestCancelled(t *testing.T) {
	r := queuedFor(t, "one", "two", "three")
	ctx, cancel := context.WithCancel(context.Background())
	calls := 0
	tm, _ := timers(r, &fakePod{screens: screens(), shell: func(string, string) (string, error) { return "dir\n", nil }, onNew: func(string, string) (string, error) {
		calls++
		cancel()
		return "", context.Canceled
	}})
	told := 0
	tm.Notify = func(ctx context.Context, s string) error {
		if ctx.Err() == nil {
			told++
		}
		return ctx.Err()
	}
	tm.Tick(ctx)
	if left(r) != q("", "two", "three")[len(q("")):] || told != 1 {
		t.Errorf("left %q; %d attempts, %d notices got out", left(r), calls, told)
	}
}

type hookPod struct {
	*fakePod
	entered bool
	onEnter func(pane string) error // error of the next Screen
	fail    error
}

func (p *hookPod) Key(ctx context.Context, pane, key string) error {
	if key == "Enter" && !p.entered {
		p.entered = true
		p.fail = p.onEnter(pane)
	}
	return p.fakePod.Key(ctx, pane, key)
}
func (p *hookPod) Screen(ctx context.Context, pane string) (string, error) {
	if err := p.fail; err != nil {
		p.fail = nil
		return "", err
	}
	return p.fakePod.Screen(ctx, pane)
}

// The prompt was sent, then one capture-pane fails.
func TestSentButNotRecorded(t *testing.T) {
	r := idleAgents(t, nil)
	pod := &hookPod{fakePod: &fakePod{screens: screens()}, onEnter: func(string) error { return errors.New("capture-pane failed") }}
	tm, _ := timers(r, pod.fakePod)
	tm.Pod = pod
	tm.Tick(context.Background())
	if pod.written["%3"] != "" && field(t, r, "demo", "wrapup_sent") == nil {
		t.Error("prompt typed and Enter pressed, wrapup_sent not recorded")
	}
}

// While demo is asked, a message arrives in fresh, which gets busy.
func TestBusyMeanwhile(t *testing.T) {
	r := idleAgents(t, map[string]string{".claude-home/sessions/50.json": claudeFile(50, "1", "idle", now-3600)})
	pod := &hookPod{fakePod: &fakePod{screens: screens()}, onEnter: func(pane string) error {
		return os.WriteFile(filepath.Join(r.Config, "sessions/50.json"), []byte(claudeFile(50, "1", "busy", now)), 0o644)
	}}
	tm, _ := timers(r, pod.fakePod)
	tm.Pod = pod
	tm.Tick(context.Background())
	if pod.written["%3"] == "" || pod.written["%5"] != "" {
		t.Errorf("demo asked: %v; fresh, busy by now, asked: %v", pod.written["%3"] != "", pod.written["%5"] != "")
	}
}

// Neither delivered nor told: it is kept.
func TestUndeliveredIsKept(t *testing.T) {
	r := queuedFor(t, "one", "two")
	tm, _ := timers(r, &fakePod{screens: screens(), shell: func(string, string) (string, error) { return "could not start", nil }})
	tm.Notify = func(context.Context, string) error { return errors.New("the chat server is away") }
	if err := tm.Tick(context.Background()); err == nil {
		t.Error("no error")
	}
	b, _ := os.ReadFile(filepath.Join(r.Dir, "claude-limit/undelivered.jsonl"))
	if string(b)+left(r) != q("one", "two") {
		t.Errorf("kept %q, left %q", b, left(r))
	}
	// Once the chat server is back.
	var told []string
	tm.Notify = func(_ context.Context, s string) error { told = append(told, s); return nil }
	tick(t, tm)
	tick(t, tm)
	if len(told) < 1 || !strings.HasSuffix(told[0], "\n\nTo one: m0") || strings.Count(strings.Join(told, ""), "m0") != 1 {
		t.Errorf("told %q", told)
	}
}

// Nothing was typed: it may be asked again.
func TestDialogComesUp(t *testing.T) {
	r, pod := idleAgents(t, nil), &fakePod{screens: screens()}
	pod.looked = func() { pod.screens["%3"] = ask }
	tm, _ := timers(r, pod)
	if err := tm.Tick(context.Background()); !errors.Is(err, ErrNotReady) || field(t, r, "demo", "wrapup_sent") != "" {
		t.Errorf("error %v, wrapup_sent %v", err, field(t, r, "demo", "wrapup_sent"))
	}
}

func TestUnreadableLimitFile(t *testing.T) {
	r := idleAgents(t, map[string]string{"tg/claude-limit/home.json": `{"start":`})
	pod := &fakePod{screens: screens()}
	tm, _ := timers(r, pod)
	if err := tm.Tick(context.Background()); err == nil || len(pod.written) != 0 {
		t.Errorf("error %v, typed %q", err, pod.written)
	}
}

func request(t *testing.T, tm *Timers, name string, want error) {
	t.Helper()
	if err := tm.Ask(context.Background(), name); !errors.Is(err, want) {
		t.Errorf("ask %s: %v, want %v", name, err, want)
	}
}

func TestScottAsksForAWrapUp(t *testing.T) {
	r, pod := idleAgents(t, nil), &fakePod{screens: screens(), used: time.Unix(now-1, 0)} // he looks at it
	tm, told := timers(r, pod)
	request(t, tm, "nobody", ErrUnknown)
	request(t, tm, "late", ErrAsked)
	request(t, tm, "cleared", ErrNoWork)
	request(t, tm, "fresh", nil) // idle for a minute only
	request(t, tm, "fresh", ErrAsked)
	if a := read(t, r)["fresh"]; value(a.WrapupSent) != now || len(pod.written) != 0 {
		t.Errorf("shows as %+v, typed %q", a, pod.written)
	}
	tick(t, tm)
	tick(t, tm)
	p := pod.written["%5"]
	if len(pod.written) != 1 || strings.Count(p, wrapupMark) != 1 || !strings.Contains(p, "Scott asked for it") || strings.Contains(p, "is idle") ||
		!strings.Contains(p, `"fresh stays open"`) || strings.Contains(p, "%!") {
		t.Errorf("typed %q", pod.written)
	}
	if field(t, r, "fresh", "wrapup_wanted") != "" || field(t, r, "fresh", "wrapup_sent") != fmt.Sprint(now) {
		t.Error("not recorded as asked")
	}
	if len(*told) != 1 { // late's
		t.Errorf("told %q", *told)
	}
}

func TestAskedInTheMiddleOfATurn(t *testing.T) {
	at := int64(now)
	r, pod := idleAgents(t, nil), &fakePod{screens: screens(), used: time.Unix(now, 0)}
	r.Now = func() time.Time { return time.Unix(at, 0).UTC() }
	tm, told := timers(r, pod)
	request(t, tm, "busy", nil)
	at += 3600 // longer than an answer may take
	tick(t, tm)
	if pod.written["%1"] != "" || strings.Contains(strings.Join(*told, ""), "Agent busy") {
		t.Errorf("typed %q, told %q", pod.written, *told)
	}
	// Over, but something runs in the background.
	status := func(s string) {
		if err := os.WriteFile(filepath.Join(r.Config, "sessions/10.json"),
			[]byte(strings.Replace(claudeFile(10, "1", s, at-5), "{", `{"sessionId":"s-busy",`, 1)), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	status("shell")
	tick(t, tm)
	if !strings.Contains(pod.written["%1"], "wrapped busy busy") || field(t, r, "busy", "wrapup_sent") != fmt.Sprint(at) {
		t.Errorf("typed %q", pod.written)
	}
	// The answer to the first request ends it.
	if err := r.set(context.Background(), "busy", map[string]string{"wrapup_sent": ""}); err != nil {
		t.Fatal(err)
	}
	delete(pod.written, "%1")
	tick(t, tm)
	if pod.written["%1"] != "" {
		t.Errorf("asked again: %q", pod.written)
	}
	// Answered before it was typed; then session.sh asks by itself.
	request(t, tm, "busy", nil)
	for _, sent := range []string{"", fmt.Sprint(at + 7)} {
		if err := r.set(context.Background(), "busy", map[string]string{"wrapup_sent": sent}); err != nil {
			t.Fatal(err)
		}
		tick(t, tm)
		if pod.written["%1"] != "" {
			t.Errorf("sent %q: asked again: %q", sent, pod.written)
		}
	}
}

// general, asked between its answer to a wrap-up and the /clear that follows.
func TestAskedAndCleared(t *testing.T) {
	r, pod := idleAgents(t, nil), &fakePod{screens: screens()}
	tm, _ := timers(r, pod)
	state := func(session, status string) {
		if err := os.WriteFile(filepath.Join(r.Config, "sessions/20.json"),
			[]byte(strings.Replace(claudeFile(20, "1", status, now-5), "{", `{"sessionId":"`+session+`",`, 1)), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	state("s-before", "busy")
	request(t, tm, "cleared", nil)
	state("s-cleared", "idle")
	tick(t, tm)
	if pod.written["%2"] != "" || field(t, r, "cleared", "wrapup_sent") != "" || field(t, r, "cleared", "wrapup_wanted") != "" {
		t.Errorf("typed %q", pod.written["%2"])
	}
}

// A permission prompt in the middle of a turn, whatever Claude calls its state.
func TestAskedOnAPermissionPrompt(t *testing.T) {
	at := int64(now)
	r, pod := idleAgents(t, nil), &fakePod{screens: screens()}
	r.Now = func() time.Time { return time.Unix(at, 0).UTC() }
	tm, told := timers(r, pod)
	request(t, tm, "busy", nil)
	at += 7200 // hours of work
	tick(t, tm)
	pod.screens["%1"] = ask
	tick(t, tm)
	at += answerTime - 1
	tick(t, tm)
	if strings.Contains(strings.Join(*told, ""), "Agent busy") {
		t.Errorf("too early: %q", *told)
	}
	at++
	tick(t, tm)
	tick(t, tm)
	if n := strings.Count(strings.Join(*told, "\n"), "Agent busy could not be asked"); n != 1 || field(t, r, "busy", "wrapup_sent") != "" || pod.written["%1"] != "" {
		t.Errorf("told %q, typed %q", *told, pod.written["%1"])
	}
}

// The box is gone by the time it is typed, each time.
func TestAskedAndNeverReady(t *testing.T) {
	at := int64(now)
	r, pod := idleAgents(t, nil), &fakePod{screens: screens()}
	r.Now = func() time.Time { return time.Unix(at, 0).UTC() }
	tm, told := timers(r, pod)
	request(t, tm, "fresh", nil)
	pod.screens["%5"] = inBox
	for range 17 {
		if err := tm.Tick(context.Background()); err != nil && !errors.Is(err, ErrNotReady) {
			t.Fatal(err)
		}
		if at < now+answerTime && field(t, r, "fresh", "wrapup_sent") != fmt.Sprint(now) {
			t.Fatal("the time of the request is lost")
		}
		at += 60
	}
	if n := strings.Count(strings.Join(*told, "\n"), "Agent fresh could not be asked"); n != 1 || pod.written["%5"] != "" {
		t.Errorf("told %q, typed %q", *told, pod.written["%5"])
	}
}

func TestAskedButOnADialog(t *testing.T) {
	at := int64(now)
	r, pod := idleAgents(t, nil), &fakePod{screens: screens(), used: time.Unix(now, 0)}
	r.Now = func() time.Time { return time.Unix(at, 0).UTC() }
	tm, told := timers(r, pod)
	request(t, tm, "dialog", nil)
	pod.screens["%3"] = typed
	request(t, tm, "demo", nil)
	tick(t, tm)
	pod.screens["%3"] = box // sent or taken away
	at += 60
	tick(t, tm)
	if pod.written["%3"] == "" || pod.written["%4"] != "" || strings.Contains(strings.Join(*told, ""), "dialog") {
		t.Errorf("typed %q, told %q", pod.written, *told)
	}
	at += answerTime
	tick(t, tm)
	tick(t, tm)
	if n := strings.Count(strings.Join(*told, "\n"), "Agent dialog could not be asked"); n != 1 || field(t, r, "dialog", "wrapup_sent") != "" || pod.written["%4"] != "" {
		t.Errorf("told %q", *told)
	}
}

// A new Claude in its place knows nothing of the request.
func TestAskedAndRestarted(t *testing.T) {
	r, pod := idleAgents(t, nil), &fakePod{screens: screens()}
	tm, _ := timers(r, pod)
	request(t, tm, "busy", nil)
	if err := r.set(context.Background(), "busy", map[string]string{"wrapup_sent": ""}); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(r.Config, "sessions/10.json"), []byte(claudeFile(10, "1", "idle", now-5)), 0o644); err != nil {
		t.Fatal(err)
	}
	tick(t, tm)
	if pod.written["%1"] != "" {
		t.Errorf("typed %q", pod.written["%1"])
	}
	tm.Dry = true
	request(t, tm, "busy", ErrOff)
}
