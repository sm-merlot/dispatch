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
	"testing"
	"time"
)

const (
	trustNo  = rule + " Is this a project you created or one you trust?\n ❯ No, exit\n   Yes, I trust this folder\n"
	trustYep = rule + " Is this a project you created or one you trust?\n   No, exit\n ❯ Yes, I trust this folder\n"
)

func (c *closingTerminal) add(p Pane, claude bool) {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.panes = append(slices.Clone(c.panes), p)
	name := "zsh"
	if claude {
		name = "claude"
	}
	c.procs[p.PID] = Proc{p.PID, 1, name, "1"}
}
func (c *closingTerminal) Procs(context.Context) (map[int]Proc, error) {
	c.mu.Lock()
	defer c.mu.Unlock()
	all := map[int]Proc{}
	for _, p := range c.panes {
		if q, ok := c.procs[p.PID]; ok {
			all[p.PID] = q
		}
	}
	return all, nil
}

// opening are the agents of leaving, with shut, which is closed. first gives
// what the last new Claude was told; its screen is screen.
func opening(t *testing.T, more map[string]string, screen string) (r *Reader, pod *fakePod, windows *[]string, first *string) {
	files := map[string]string{
		"tg/sessions/shut/session.json": `{"name":"shut","cwd":"/data/workspace/there","title":"Shut!","pane":"","wrapup_sent":"5"}`,
	}
	for k, v := range more {
		files[k] = v
	}
	r, pod, _ = leaving(t, files)
	windows, first = &[]string{}, new(string)
	pod.shell = func(command, _ string) (string, error) {
		if strings.Contains(command, "/missing'") {
			return "role\n", nil
		}
		return "dir\nrole\n", nil
	}
	pod.onNew = func(window, command string) (string, error) {
		*windows = append(*windows, window+": "+command)
		*first = ""
		if _, rest, ok := strings.Cut(command, "first=$(cat '"); ok {
			file, _, _ := strings.Cut(rest, "'")
			i, err := os.Stat(file)
			if err != nil || i.Mode().Perm() != 0o600 {
				t.Errorf("prompt file: %v, %v", i, err)
			}
			b, _ := os.ReadFile(file)
			*first = string(b)
		}
		pane := fmt.Sprintf("%%9%d", len(*windows))
		pod.screens[pane] = screen
		r.Terminal.(*closingTerminal).add(Pane{pane, 900 + len(*windows), window}, screen != "")
		return pane, nil
	}
	return r, pod, windows, first
}

func TestDeliverOpens(t *testing.T) {
	r, pod, windows, first := opening(t, map[string]string{
		"tg/sessions/shut/state.md": "Was on #9.\n",
		"tg/topic-map.json":         `{"shut":{"closed":"1","closed_at":"77","status":"done"}}`,
	}, box)
	pod.shell = func(command, _ string) (string, error) { return "dir\n", nil }
	tm, told := timers(r, pod)
	if l := deliver(t, tm, "Shut", "it's $(x)\nnow"); l != "→ shut (new, from state.md)" {
		t.Error(l)
	}
	if len(*windows) != 1 || !strings.HasPrefix((*windows)[0], "shut: first=$(cat '") || !strings.Contains((*windows)[0], "cd '/data/workspace/there' && CLAUDE_CONFIG_DIR='"+r.Config+"' '/data/home/.local/bin/claude' --session-id '") ||
		!strings.HasSuffix((*windows)[0], ` "$first"; exec zsh -l`) || strings.Contains((*windows)[0], "append-system") {
		t.Errorf("windows %q", *windows)
	}
	if !strings.Contains(*first, "Was on #9.\n[End of notes.]\n\nit's $(x)\nnow") {
		t.Errorf("first %q", *first)
	}
	if left, _ := filepath.Glob(filepath.Join(r.Dir, "prompt-*")); len(left) != 0 {
		t.Errorf("left %v", left)
	}
	if field(t, r, "shut", "pane") != "%91" || field(t, r, "shut", "claude_pid") != "901" || field(t, r, "shut", "wrapup_sent") != "" || field(t, r, "shut", "title") != "Shut!" {
		t.Error("registry")
	}
	if b, _ := os.ReadFile(filepath.Join(r.Dir, "topic-map.json")); !strings.Contains(string(b), `"closed_at":""`) || !strings.Contains(string(b), `"status":"done"`) {
		t.Errorf("topic-map.json: %s", b)
	}
	// The next one goes into it.
	if l := deliver(t, tm, "shut", "more"); l != "→ shut (open)" || pod.written["%91"] != "more" || len(*windows) != 1 || len(*told) != 0 {
		t.Errorf("%q, typed %q, told %q", l, pod.written, *told)
	}
}

func open(t *testing.T, tm *Timers, o Opening) (string, error) {
	t.Helper()
	return tm.Open(context.Background(), o)
}

func TestOpen(t *testing.T) {
	r, pod, windows, first := opening(t, nil, box)
	r.Terminal.(*closingTerminal).add(Pane{"%80", 800, "old"}, false) // Claude ended there
	var order []string                                                // tmux ends with its last window
	create, remove := pod.onNew, pod.onClose
	pod.onNew = func(w, c string) (string, error) { order = append(order, "new "+w); return create(w, c) }
	pod.onClose = func(p string) { order = append(order, "close "+p); remove(p) }
	tm, told := timers(r, pod)
	var no Refusal
	if l, err := open(t, tm, Opening{Name: "old"}); l != "old (new)" || err != nil || strings.Join(order, " ") != "new old close %80" || *first != "" || !strings.HasPrefix((*windows)[0], "old: cd '/data/workspace/old' &&") {
		t.Errorf("%q, %v, closed %v, windows %q", l, err, pod.closed, *windows)
	}
	if field(t, r, "old", "cwd") != "/data/workspace/old" || field(t, r, "old", "name") != "old" {
		t.Error("registry")
	}
	if l, err := open(t, tm, Opening{Name: "old"}); l != "old (open)" || err != nil {
		t.Errorf("%q, %v", l, err)
	}
	if _, err := open(t, tm, Opening{Name: "old", Text: "x"}); !errors.As(err, &no) {
		t.Errorf("its text was lost without a word: %v", err)
	}
	for _, o := range []Opening{{Name: "a b"}, {Name: "Scott"}, {Name: "x", Dir: "/data/it's"}, {Name: "x", Dir: "rel"}, {Name: "x", Dir: "/data/workspace/missing"}} {
		if _, err := open(t, tm, o); !errors.As(err, &no) {
			t.Errorf("%+v: %v", o, err)
		}
	}
	// general has its folder and its role, and is made when it is needed.
	if l := deliver(t, tm, "general", "hi"); l != "→ general (new)" || !strings.Contains((*windows)[1], "cd '/data/workspace' &&") || !strings.Contains((*windows)[1], `--append-system-prompt "$(cat '`+r.Config+`/general-role.md')" "$first"`) || field(t, r, "general", "role") != "general" {
		t.Errorf("%q, %q", l, *windows)
	}
	if len(*windows) != 2 || len(*told) != 0 {
		t.Errorf("windows %q, told %q", *windows, *told)
	}
}

func TestFirstMessageIsNoOption(t *testing.T) {
	r, pod, _, first := opening(t, nil, box)
	tm, _ := timers(r, pod)
	if l := deliver(t, tm, "shut", "- fix this"); l != "→ shut (new)" || *first != " - fix this" {
		t.Errorf("%q, %q", l, *first)
	}
}

func TestStartupScreens(t *testing.T) {
	r, pod, _, _ := opening(t, nil, trustNo)
	tm, told := timers(r, pod)
	tm.Pod = &trustPod{fakePod: pod}
	if l := deliver(t, tm, "shut", "x"); l != "→ shut (new)" || strings.Join(pod.keys, ",") != "%91 Down,%91 Enter" || len(*told) != 0 {
		t.Errorf("%q, keys %q, told %q", l, pod.keys, *told)
	}
	// Not one of Scott's repos: he decides.
	for _, dir := range []string{"/data/other", "/data/workspace", "/data/workspace/../other"} {
		r, pod, _, _ = opening(t, nil, trustNo)
		tm, told = timers(r, pod)
		if l, err := open(t, tm, Opening{Name: "new", Dir: dir}); err != nil || !strings.Contains(l, "waiting on a startup screen") || len(pod.keys) != 0 || len(*told) != 1 || !strings.Contains((*told)[0], "folder trust prompt") {
			t.Errorf("%q, %v, keys %q, told %q", l, err, pod.keys, *told)
		}
	}
	// Some other screen.
	r, pod, _, _ = opening(t, nil, ask)
	tm, told = timers(r, pod)
	if l := deliver(t, tm, "shut", "x"); !strings.Contains(l, "Scott was told") || len(pod.keys) != 0 || len(*told) != 1 || !strings.Contains((*told)[0], "shows: rm x Do you want to proceed? ❯ 1. Yes 2. No") {
		t.Errorf("%q, keys %q, told %q", l, pod.keys, *told)
	}
	// No Claude at all.
	r, pod, _, _ = opening(t, nil, "")
	tm, _ = timers(r, pod)
	if l := deliver(t, tm, "shut", "x"); l != "could not start shut: Claude exited during startup" || arrived(l) {
		t.Error(l)
	}
}

// trustPod shows the trust dialog of a new Claude, and what follows.
type trustPod struct{ *fakePod }

func (p *trustPod) Key(ctx context.Context, pane, key string) error {
	p.keys = append(p.keys, pane+" "+key)
	p.screens[pane] = map[string]string{"Down": trustYep, "Enter": box}[key]
	return nil
}

func TestShut(t *testing.T) {
	r, pod, _, _ := opening(t, map[string]string{"tg/sessions/busy/state.md": "x"}, box)
	tm, _ := timers(r, pod)
	if l, err := tm.Shut(context.Background(), "busy"); l != "closed: busy" || err != nil || fmt.Sprint(pod.closed) != "[%1]" || !exists(r, "busy", "state.md") || field(t, r, "busy", "pane") != "" || read(t, r)["busy"].State != Closed {
		t.Errorf("%q, %v, closed %v", l, err, pod.closed)
	}
	if l, err := tm.Shut(context.Background(), "shut"); l != "shut was closed already" || err != nil || len(pod.closed) != 1 {
		t.Errorf("%q, %v", l, err)
	}
	r.Terminal.(*closingTerminal).add(Pane{"%80", 800, "shut"}, false) // Claude ended there
	if l, err := tm.Shut(context.Background(), "shut"); err != nil || fmt.Sprint(pod.closed) != "[%1 %80]" {
		t.Errorf("%q, %v, closed %v", l, err, pod.closed)
	}
	if _, err := tm.Shut(context.Background(), "nobody"); !errors.Is(err, ErrUnknown) {
		t.Error(err)
	}
}

func TestClaim(t *testing.T) {
	r, pod, _, _ := opening(t, map[string]string{"tg/sessions/shut/state.md": "Was on #9.\n"}, box)
	term := r.Terminal.(*closingTerminal)
	term.add(Pane{"%70", 700, "zsh"}, true)
	term.add(Pane{"%71", 710, "zsh"}, true)
	term.add(Pane{"%72", 720, "zsh"}, false)
	tm, _ := timers(r, pod)
	claim := func(pane string, pid int, name string) (string, error) {
		return tm.Claim(context.Background(), Claim{pane, pid, name, "/data/workspace/d", r.Config, "s-sent"})
	}
	if l, err := claim("%70", 700, "Shut"); err != nil || !strings.HasPrefix(l, "claimed shut\nNotes from") || field(t, r, "shut", "claude_pid") != "700" || field(t, r, "shut", "cwd") != "/data/workspace/d" || field(t, r, "shut", "title") != "Shut!" {
		t.Errorf("%q, %v", l, err)
	}
	if l, err := claim("%70", 700, "other"); l != "already registered as shut" || err != nil {
		t.Errorf("%q, %v", l, err)
	}
	if l, err := claim("%71", 0, "demo"); l != "claimed demo2" || err != nil || fmt.Sprint(pod.renamed) != "[%70 shut %71 demo2]" || field(t, r, "demo", "pane") != "%3" {
		t.Errorf("%q, %v, renamed %v", l, err, pod.renamed)
	}
	if field(t, r, "demo2", "session") != "s-sent" {
		t.Error("its session")
	}
	// Claude ended in shut's window, and Scott started another one there.
	term.close("%70")
	term.add(Pane{"%70", 701, "shut"}, true)
	if l, err := claim("%70", 701, "shut"); err != nil || !strings.HasPrefix(l, "claimed shut\nNotes from") || field(t, r, "shut", "claude_pid") != "701" {
		t.Errorf("%q, %v", l, err)
	}
	// The same, but the timers saw it first.
	term.close("%70")
	term.add(Pane{"%70", 702, "shut"}, true)
	if err := r.setLine(context.Background(), "shut", map[string]any{"closed_at": "77"}); err != nil {
		t.Fatal(err)
	}
	if err := tm.sync(context.Background()); err != nil || field(t, r, "shut", "claude_pid") != "702" {
		t.Fatalf("%v, %v", err, field(t, r, "shut", "claude_pid"))
	}
	if l, err := claim("%70", 702, "shut"); err != nil || !strings.HasPrefix(l, "claimed shut\nNotes from") {
		t.Errorf("%q, %v", l, err)
	}
	var no Refusal
	term.add(Pane{"%73", 730, "zsh"}, true)
	if _, err := claim("%73", 0, "SCOTT"); !errors.As(err, &no) {
		t.Error(err)
	}
	for _, c := range []struct {
		pane string
		pid  int
	}{{"%72", 720}, {"", 1}, {"%3", 31}} {
		if _, err := claim(c.pane, c.pid, "x"); !errors.As(err, &no) {
			t.Errorf("%+v: %v", c, err)
		}
	}
	if exists(r, "x", "session.json") {
		t.Error("x was registered")
	}
}

func TestRemove(t *testing.T) {
	r, pod, _, _ := opening(t, map[string]string{
		"tg/sessions/general/session.json": `{"name":"general","pane":"%2","claude_pid":"20"}`,
		"tg/sessions/cleared/session.json": `{"name":"cleared"}`,
		"tg/sessions/shut/state.md":        "x",
		"tg/agent-messages.json":           `{"last":3,"messages":[{"id":1,"from":"demo","to":"shut","state":"held"},{"id":2,"from":"shut","to":"demo","state":"held"},{"id":3,"from":"demo","to":"shut","state":"typed"}]}`,
		"tg/topic-map.json":                `{"shut":{"title":"S"},"demo":{"title":"D"}}`,
	}, box)
	tm, _ := timers(r, pod)
	remove := func(pane, name string) (string, error) {
		return tm.Remove(context.Background(), Removal{pane, name})
	}
	var no Refusal
	for _, c := range [][2]string{{"%3", "shut"}, {"", "shut"}, {"%2", "demo"}, {"%2", "general"}, {"%2", "../sessions"}} {
		if _, err := remove(c[0], c[1]); !errors.As(err, &no) {
			t.Errorf("%v: %v", c, err)
		}
	}
	if l, err := remove("%2", "shut"); l != "removed: shut" || err != nil || exists(r, "shut", "") {
		t.Errorf("%q, %v", l, err)
	}
	if a := read(t, r); a["shut"].Name != "" || a["demo"].Title != "D" {
		t.Errorf("%+v", a)
	}
	if _, err := remove("%2", "shut"); !errors.Is(err, ErrUnknown) {
		t.Error(err)
	}
	if s := states(t, r); s != "1 failed 2 failed 3 typed" {
		t.Error(s)
	}
	// Nothing brings it back.
	if l, err := tm.hand(context.Background(), "shut", "x"); l != "unknown agent shut" || err != nil || exists(r, "shut", "") {
		t.Errorf("%q, %v", l, err)
	}
}

// Against a real tmux: the program gets the text as it is, in its folder, and
// nothing of it stays behind.
func TestTmuxOpens(t *testing.T) {
	if _, err := exec.LookPath("tmux"); err != nil {
		t.Skip("no tmux here")
	}
	dir := t.TempDir()
	work := filepath.Join(dir, "work")
	os.Mkdir(work, 0o755)
	program := filepath.Join(dir, "claude") // the name of its process
	script := "#!/bin/bash\nprintf '%s|' \"$PWD\" \"$CLAUDE_CONFIG_DIR\" \"$@\" > " + dir + "/got\nprintf '────────\\n❯ \\n────────\\n'\nwhile :; do sleep 0.2; done\n"
	if err := os.WriteFile(program, []byte(script), 0o755); err != nil {
		t.Fatal(err)
	}
	// The shell that stays when Claude ends.
	if err := os.WriteFile(filepath.Join(dir, "zsh"), []byte("#!/bin/bash\nsleep 60\n"), 0o755); err != nil {
		t.Fatal(err)
	}
	t.Setenv("PATH", dir+":"+os.Getenv("PATH"))
	tmux := &Tmux{Socket: filepath.Join(dir, "sock")}
	ctx, cancel := context.WithTimeout(context.Background(), 40*time.Second)
	defer cancel()
	if _, err := tmux.run(ctx, "-f", "/dev/null", "new-session", "-d", "-s", "main", "-n", "one", "sleep 60"); err != nil {
		t.Fatal(err)
	}
	defer tmux.run(context.Background(), "kill-server")
	r := setup(t, fakeTerminal{}, map[string]string{"tg/sessions/x/session.json": `{"name":"x"}`})
	r.Terminal, r.Now = tmux, time.Now
	tm, _ := timers(r, &fakePod{})
	tm.Pod, tm.Sleep, tm.Claude = tmux, time.Sleep, program
	text := "it's \"$(id)\" `id` #{pane_id} $HOME;\nsecond é " + strings.Repeat("x", 40000)
	if l, err := tm.Open(ctx, Opening{"x", work, text}); l != "x (new)" || err != nil {
		t.Fatalf("%q, %v", l, err)
	}
	b, _ := os.ReadFile(filepath.Join(dir, "got"))
	got := strings.Split(string(b), "|")
	if len(got) != 6 || got[0] != work || got[1] != r.Config || got[2] != "--session-id" || got[3] != field(t, r, "x", "session") || got[4] != text {
		t.Errorf("got %.300q", got)
	}
	if left, _ := filepath.Glob(filepath.Join(r.Dir, "prompt-*")); len(left) != 0 {
		t.Errorf("left %v", left)
	}
	if l, err := tm.Shut(ctx, "x"); l != "closed: x" || err != nil {
		t.Errorf("%q, %v", l, err)
	}
	panes, err := tmux.Panes(ctx)
	if err != nil || len(panes) != 1 || panes[0].Window != "one" {
		t.Fatalf("%+v, %v", panes, err)
	}
	// The last window: tmux goes on.
	if err := tmux.Close(ctx, panes[0].ID); err != nil {
		t.Error(err)
	}
	if now, err := tmux.Panes(ctx); err != nil || len(now) != 1 || now[0].Window != "shell" {
		t.Errorf("%+v, %v", now, err)
	}
}
