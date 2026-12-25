package agents

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

type fakeTerminal struct {
	panes []Pane
	procs map[int]Proc
	err   error
}

func (f fakeTerminal) Panes(context.Context) ([]Pane, error)       { return f.panes, f.err }
func (f fakeTerminal) Procs(context.Context) (map[int]Proc, error) { return f.procs, f.err }

const now = 1_800_000_000

// setup writes files, by path under a new directory, and gives a reader of it.
func setup(t *testing.T, term Terminal, files map[string]string) *Reader {
	t.Helper()
	dir := t.TempDir()
	for name, text := range files {
		p := filepath.Join(dir, name)
		if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(p, []byte(strings.ReplaceAll(text, "$DIR", dir)), 0o644); err != nil {
			t.Fatal(err)
		}
		if err := os.Chtimes(p, time.Unix(now, 0), time.Unix(now, 0)); err != nil {
			t.Fatal(err)
		}
	}
	return &Reader{Dir: filepath.Join(dir, "tg"), Config: filepath.Join(dir, ".claude-home"), Terminal: term,
		Now: func() time.Time { return time.Unix(now, 0).UTC() }}
}

func read(t *testing.T, r *Reader) map[string]Agent {
	t.Helper()
	b, err := r.Read(context.Background())
	if err != nil {
		t.Fatal(err)
	}
	by := map[string]Agent{}
	for _, a := range b.Agents {
		by[a.Name] = a
	}
	return by
}

func claudeFile(pid int, start, status string, since int64) string {
	return fmt.Sprintf(`{"pid":%d,"procStart":"%s","status":"%s","statusUpdatedAt":%d}`, pid, start, status, since*1000+7)
}

func value(p *int64) int64 {
	if p == nil {
		return 0
	}
	return *p
}

func TestStates(t *testing.T) {
	term := fakeTerminal{
		panes: []Pane{{"%1", 10, "general"}, {"%2", 20, "home"}, {"%3", 30, "scan"}, {"%4", 40, "media"}, {"%5", 50, "stitches"}, {"%6", 60, "zsh"}},
		procs: map[int]Proc{
			11: {11, 10, "claude", "111"}, 20: {20, 1, "claude", "222"}, 31: {31, 30, "claude", "333"},
			41: {41, 40, "node", "999"}, 52: {52, 51, "claude", "555"}, 61: {61, 60, "claude", "666"},
		},
	}
	r := setup(t, term, map[string]string{
		"tg/sessions/general/session.json":  `{"pane":"%1","claude_pid":"11","wrapup_sent":""}`,
		"tg/sessions/home/session.json":     `{"pane":"%2","claude_pid":20,"title":"Home Lab"}`,
		"tg/sessions/scan/session.json":     `{"pane":"%9","claude_pid":"5","config_dir":"$DIR/.claude-work"}`,
		"tg/sessions/media/session.json":    `{"pane":"%4","claude_pid":"41"}`,
		"tg/sessions/stitches/session.json": `{"pane":"%5","claude_pid":"52"}`,
		"tg/sessions/asked/session.json":    `{"pane":"%6","claude_pid":"61","wrapup_sent":"1799999000"}`,
		"tg/topic-map.json": `{"general":{"status":"First\nsecond"},"home":{"title":"Home"},"media":{"closed_at":"1799990000"},
			"get-chops":{"closed_at":1799700000,"status":"Out"}}`,
		".claude-home/sessions/11.json": claudeFile(11, "111", "idle", now-600),
		".claude-home/sessions/20.json": claudeFile(20, "222", "busy", now-5),
		".claude-work/sessions/31.json": claudeFile(31, "333", "shell", now-7200),
		// The id was given to another program since.
		".claude-home/sessions/41.json": claudeFile(41, "444", "idle", now-600),
		// Started by the agent itself, deeper in its pane.
		".claude-home/sessions/52.json": claudeFile(52, "555", "busy", now-1),
		".claude-home/sessions/61.json": claudeFile(61, "666", "idle", now-3000),
		".claude-home/sessions/77.json": `{"pid":77,"proc`, // being written
	})
	got := read(t, r)
	for _, w := range []struct {
		name, title, state, idle, status string
		since, wrapup, sent              int64
	}{
		{"general", "General", Idle, "10m", "First", now - 600, now - 600 + 45*60, 0},
		{"home", "Home Lab", Working, "", "", now - 5, 0, 0},
		{"scan", "Scan", Background, "2h", "", now - 7200, 0, 0}, // found by its window
		{"media", "Media", Closed, "2h", "", 1799990000, 0, 0},
		{"stitches", "Stitches", Closed, "", "", 0, 0, 0},
		{"get-chops", "Get Chops", Closed, "3d", "Out", 1799700000, 0, 0},
		{"asked", "Asked", Idle, "50m", "", now - 3000, 0, 1799999000},
	} {
		a, ok := got[w.name]
		if !ok {
			t.Errorf("%s is missing", w.name)
			continue
		}
		if a.Title != w.title || a.State != w.state || a.Idle != w.idle || a.Status != w.status ||
			value(a.Since) != w.since || value(a.WrapupAt) != w.wrapup || value(a.WrapupSent) != w.sent {
			t.Errorf("%s: got %+v (since %d, wrap-up %d, sent %d), want %+v", w.name, a, value(a.Since), value(a.WrapupAt), value(a.WrapupSent), w)
		}
	}
	if len(got) != 7 {
		t.Errorf("%d agents, want 7", len(got))
	}
}

func TestOnlyTheRegisteredClaudeCounts(t *testing.T) {
	// Another Claude runs in the pane that "demo" had: tmux gives pane ids anew
	// after a restart.
	term := fakeTerminal{panes: []Pane{{"%1", 10, "other"}}, procs: map[int]Proc{11: {11, 10, "claude", "1"}}}
	r := setup(t, term, map[string]string{
		"tg/sessions/demo/session.json": `{"pane":"%1","claude_pid":"99"}`,
		".claude-home/sessions/11.json": claudeFile(11, "1", "idle", now),
	})
	if a := read(t, r)["demo"]; a.State != Closed {
		t.Errorf("got %+v, want closed", a)
	}
}

func TestClaudeWithoutAStateFileRuns(t *testing.T) {
	// On the question whether the folder is trusted, or just started; the file
	// of 21 is from an earlier process with that id, the one of 31 half-written.
	term := fakeTerminal{
		panes: []Pane{{"%1", 10, "new"}, {"%2", 20, "reused"}, {"%3", 30, "half"}},
		procs: map[int]Proc{11: {11, 10, "claude", "1"}, 21: {21, 20, "claude", "2"}, 31: {31, 30, "claude", "3"}},
	}
	r := setup(t, term, map[string]string{
		"tg/sessions/new/session.json":    `{"pane":"%1"}`,
		"tg/sessions/reused/session.json": `{"pane":"%2","claude_pid":"21"}`,
		"tg/sessions/half/session.json":   `{"pane":"%3","claude_pid":"31"}`,
		".claude-home/sessions/21.json":   claudeFile(21, "999", "idle", now-9000),
		".claude-home/sessions/31.json":   `{"pid":31,"procSt`,
	})
	for name, a := range read(t, r) {
		if a.State != Working || a.Since != nil || a.WrapupAt != nil {
			t.Errorf("%s: got %+v, want working, without a time", name, a)
		}
	}
}

func TestNoTerminalIsAnError(t *testing.T) {
	r := setup(t, fakeTerminal{err: errors.New("no server")}, map[string]string{"tg/sessions/a/session.json": `{}`})
	if b, err := r.Read(context.Background()); err == nil {
		t.Errorf("got %+v, want an error", b)
	}
}

func TestLimitAndUsage(t *testing.T) {
	term := fakeTerminal{panes: []Pane{{"%1", 10, "a"}}, procs: map[int]Proc{11: {11, 10, "claude", "1"}}}
	files := map[string]string{
		"tg/sessions/a/session.json":    `{"pane":"%1","claude_pid":"11"}`,
		".claude-home/sessions/11.json": claudeFile(11, "1", "idle", now-1000),
		"tg/claude-limit/home.json":     `{"start":1799998900,"reset":1799999500,"label":"5-hour limit","end":1799999500}`,
		"tg/claude-usage/home.json": `{"five_hour":{"used_percentage":9.7,"resets_at":1800007800},
			"seven_day":{"used_percentage":25,"resets_at":1799999999},"at":1800000000}`,
	}
	r := setup(t, term, files)
	b, err := r.Read(context.Background())
	if err != nil {
		t.Fatal(err)
	}
	// The limit was on for the first 500 of its idle seconds.
	if got, want := value(b.Agents[0].WrapupAt), int64(now-1000+45*60+500); got != want {
		t.Errorf("wrap-up at %d, want %d", got, want)
	}
	if want := "🤖 Claude: 5h 9% (resets 2h10m) · 7d 0%"; b.Usage != want {
		t.Errorf("usage %q, want %q", b.Usage, want)
	}

	used := ""
	for _, u := range r.Used() {
		used += fmt.Sprintf("%s %s %.3f ", u.Account, u.Window, u.Ratio)
	}
	if used != "home five_hour 0.097 home seven_day 0.000 " {
		t.Errorf("used %s", used)
	}

	files["tg/claude-limit/home.json"] = `{"start":1799999900,"reset":1800003600,"label":"5-hour limit","end":""}`
	files["tg/claude-usage/work.json"] = `{"seven_day":{"used_percentage":3},"at":1799996400}`
	b, err = setup(t, term, files).Read(context.Background())
	if err != nil {
		t.Fatal(err)
	}
	if got := setup(t, term, files).Used(); len(got) != 2 { // work's is an hour old
		t.Errorf("used %v", got)
	}
	if b.Agents[0].WrapupAt != nil {
		t.Error("a wrap-up is planned while the limit is on")
	}
	for _, l := range []string{"", `{"start":1799999900,"reset":1800003600}`} { // half-written; without an end
		files["tg/claude-limit/home.json"] = l
		if a := read(t, setup(t, term, files))["a"]; a.WrapupAt == nil {
			t.Errorf("limit file %q counts as on", l)
		}
	}
	if want := "🤖 Claude (home): 5h 9% (resets 2h10m) · 7d 0% · ⏸ limit until 09:00\n🤖 Claude (work): 7d 3% as of 1h ago"; b.Usage != want {
		t.Errorf("usage\n%s\nwant\n%s", b.Usage, want)
	}
}

func TestParseProcs(t *testing.T) {
	stat := "7 (a (b) c) S 3 " + strings.Repeat("0 ", 17) + "4242 0 0\n"
	got, err := parseProcs(stat + "end\n")
	if err != nil || got[7] != (Proc{7, 3, "a (b) c", "4242"}) {
		t.Errorf("got %+v, %v", got, err)
	}
	if _, err := parseProcs(stat); err == nil {
		t.Error("a list that is cut off passed")
	}
}

// Against a real tmux: a process is seen with the start time it has in /proc,
// and the pane is left as it was.
func TestTmux(t *testing.T) {
	if _, err := exec.LookPath("tmux"); err != nil {
		t.Skip("no tmux here")
	}
	dir := t.TempDir()
	tm := &Tmux{Socket: filepath.Join(dir, "sock")}
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	if _, err := tm.Panes(ctx); err == nil {
		t.Error("no tmux server, and no error")
	}
	if _, err := tm.run(ctx, "-f", "/dev/null", "new-session", "-d", "-s", "main", "-n", "two words", "sleep 60"); err != nil {
		t.Fatal(err)
	}
	defer tm.run(context.Background(), "kill-server")
	if _, err := tm.run(ctx, "new-session", "-d", "-s", "main2", "sleep 60"); err != nil {
		t.Fatal(err)
	}
	panes, err := tm.Panes(ctx)
	if err != nil || len(panes) != 1 || panes[0].Window != "two words" {
		t.Fatalf("panes %+v, %v", panes, err)
	}
	if client, server, err := tm.Versions(ctx); err != nil || client == "" || client != server {
		t.Errorf("versions %q and %q, %v", client, server, err)
	}
	pid := panes[0].PID
	procs, err := tm.Procs(ctx)
	if err != nil {
		t.Fatal(err)
	}
	stat, err := os.ReadFile(fmt.Sprintf("/proc/%d/stat", pid))
	if err != nil {
		t.Fatal(err)
	}
	if p := procs[pid]; len(procs) < 2 || p.PID != pid || strings.Fields(string(stat))[21] != p.Start {
		t.Errorf("got %+v, want the start time of %s", procs, stat)
	}
	if mode, err := tm.run(ctx, "display", "-p", "-t", "=main:", "#{pane_in_mode}"); err != nil || strings.TrimSpace(mode) != "0" {
		t.Errorf("pane in mode %q, %v", mode, err)
	}
	stale, fresh := filepath.Join(dir, tempPrefix+"1"), filepath.Join(dir, tempPrefix+"2")
	for _, d := range []string{stale, fresh} {
		if err := os.Mkdir(d, 0o700); err != nil {
			t.Fatal(err)
		}
	}
	if err := os.Chtimes(stale, time.Time{}, time.Now().Add(-time.Hour)); err != nil {
		t.Fatal(err)
	}
	tm.CleanUp()
	if _, err := os.Stat(fresh); err != nil {
		t.Error("removed the directory of a read that may still run")
	}
	os.Remove(fresh)
	left, _ := filepath.Glob(filepath.Join(dir, tempPrefix+"*"))
	if len(left) > 0 {
		t.Errorf("left behind: %v", left)
	}
}

func TestJSONKeepsItsShape(t *testing.T) {
	at := int64(5)
	b, _ := json.Marshal(Board{Agents: []Agent{{Name: "a", Title: "A", State: Idle, Idle: "1m", Since: &at}}})
	want := `{"sessions":[{"name":"a","title":"A","state":"idle","idle":"1m","status":"","since":5,"wrapup_at":null,"wrapup_sent":null}],"usage":""}`
	if string(b) != want {
		t.Errorf("got %s\nwant %s", b, want)
	}
}
