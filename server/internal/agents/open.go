package agents

import (
	"cmp"
	"context"
	"crypto/rand"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"time"
)

const (
	workspace = "/data/workspace"
	claudeBin = "/data/home/.local/bin/claude"
	// afterClaude keeps the window when Claude ends.
	afterClaude = "zsh -l"
)

// errOpen: somebody else opened it meanwhile, and nothing was given to it.
var errOpen = errors.New("it is open already")

// quotable: a path that can go between single quotes in a command, also one
// that tmux runs.
func quotable(path string) bool {
	return filepath.IsAbs(path) && !strings.ContainsAny(path, "'#\n\r\x00")
}

// Opening is what to open.
type Opening struct {
	Name string `json:"name"`
	// Dir is where it works; "" is where it did last, or its folder in the
	// workspace.
	Dir  string `json:"dir"`
	Text string `json:"text"` // its first message
}

// Open starts a closed agent, or registers and starts a new one. The answer is a
// line for the caller.
func (t *Timers) Open(ctx context.Context, o Opening) (string, error) {
	name, how, err := t.open(ctx, o)
	if err == errOpen && o.Text != "" {
		return "", Refusal(name + " is open already, so it did not get that text; send it a message")
	} else if err == errOpen {
		return name + " (open)", nil
	}
	return how, err
}

// open does so, or gives errOpen. name is as it is registered.
func (t *Timers) open(ctx context.Context, o Opening) (name, how string, err error) {
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), 5*time.Minute)
	defer cancel()
	name, _, _, err = t.which(ctx, o.Name)
	if err != nil && err != ErrUnknown {
		return "", "", err
	}
	defer t.typing.lock(name)()
	how, err = t.start(ctx, name, o.Dir, o.Text)
	return name, how, err
}

// which finds an agent and whether it runs. After ErrUnknown the name is usable
// for a new one.
func (t *Timers) which(ctx context.Context, asked string) (name string, reg map[string]entry, running map[string]claude, err error) {
	if t.Dry {
		return "", nil, nil, fmt.Errorf("%w: %w", ErrNotRun, ErrOff)
	}
	if !safeName.MatchString(asked) {
		return "", nil, nil, Refusal("a name has letters, digits, - and _ only")
	}
	if reg, err = t.Reader.registry(); err != nil {
		return "", nil, nil, fmt.Errorf("%w: %w", ErrNotRun, err)
	}
	if running, err = t.Reader.running(ctx, reg); err != nil {
		return "", nil, nil, fmt.Errorf("%w: %w", ErrNotRun, err)
	}
	name, ok := find(reg, asked)
	if !ok && strings.EqualFold(asked, "scott") {
		return "", nil, nil, Refusal("that name is taken") // its messages would look like his
	}
	if !ok {
		return asked, reg, running, ErrUnknown
	}
	return name, reg, running, nil
}

// start opens a closed agent: always a new conversation, from its notes and the
// text, since going on with the old one would load all of it again. Whoever
// calls it holds the agent's typing lock.
func (t *Timers) start(ctx context.Context, name, dir, text string) (line string, err error) {
	if !safeName.MatchString(name) {
		return "", Refusal(fmt.Sprintf("unusable name %q", name))
	}
	// session.sh takes the same lock, and may have been first.
	lock := filepath.Join(t.Reader.Dir, "sessions", ".open-"+name+".lock")
	began := false
	err = locked(ctx, lock, 2*time.Minute, func() error {
		began = true
		line, err = t.startNow(ctx, name, dir, text)
		return err
	})
	if err != nil && !began {
		err = fmt.Errorf("%w: another start of %s: %w", ErrNotRun, name, err)
	}
	return line, err
}

func (t *Timers) startNow(ctx context.Context, name, dir, text string) (string, error) {
	r := t.Reader
	reg, err := r.registry()
	if err != nil {
		return "", fmt.Errorf("%w: %w", ErrNotRun, err)
	}
	running, err := r.running(ctx, reg)
	if err != nil {
		return "", fmt.Errorf("%w: %w", ErrNotRun, err)
	}
	if _, ok := running[name]; ok {
		return "", errOpen
	}
	e := reg[name]
	config := r.config(e)
	dir = filepath.Clean(cmp.Or(dir, e.Dir, filepath.Join(workspace, name)))
	general := isGeneral(name, e)
	if name == "general" {
		dir = workspace
	}
	if !quotable(dir) || !quotable(config) {
		return "", Refusal(fmt.Sprintf("unusable folder %q or %q", dir, config))
	}
	role := filepath.Join(r.Config, "general-role.md")
	there, err := t.Pod.Shell(ctx, fmt.Sprintf("[ -d '%s' ] && echo dir; [ -f '%s' ] && echo role; true", dir, role), "")
	if err != nil {
		return "", fmt.Errorf("%w: %w", ErrNotRun, err)
	}
	if !strings.Contains(there, "dir\n") {
		return "", Refusal(fmt.Sprintf("there is no folder %s: name another one", dir))
	}
	old, err := t.leftOver(ctx, name, running)
	if err != nil {
		return "", fmt.Errorf("%w: %w", ErrNotRun, err)
	}

	how, first := "new", text
	if r.hasNotes(name) {
		how, first = "new, from state.md", r.withNotes(name, cmp.Or(text, "Read them; then wait for the next task."))
	}
	session := newID()
	command := fmt.Sprintf("cd '%s' && CLAUDE_CONFIG_DIR='%s' '%s' --session-id '%s'", dir, config, cmp.Or(t.Claude, claudeBin), session)
	fields := with(unasked, map[string]string{
		"name": name, "session": session, "claude_pid": "", "config_dir": config, "cwd": dir, "window": name, "pending_state": "",
	})
	if general && strings.Contains(there, "role\n") {
		command += fmt.Sprintf(` --append-system-prompt "$(cat '%s')"`, role)
		fields["role"] = "general"
	}
	if strings.HasPrefix(first, "-") {
		first = " " + first // or Claude takes it for an option
	}
	if first != "" {
		// Read and deleted before Claude starts, so that the text does not stay
		// behind when the window is closed. As a file: tmux takes 16 KB at most.
		file := filepath.Join(r.Dir, "prompt-"+session)
		if err := os.WriteFile(file, []byte(first), 0o600); err != nil {
			return "", fmt.Errorf("%w: %w", ErrNotRun, err)
		}
		defer os.Remove(file)
		command = fmt.Sprintf(`first=$(cat '%[1]s'); rm -f '%[1]s'; %[2]s "$first"`, file, command)
	}
	pane, err := t.Pod.New(ctx, name, command+"; exec "+afterClaude)
	if err != nil {
		return "", fmt.Errorf("window of %s: %w", name, err) // it may be there
	}
	for _, p := range old {
		if err := t.Pod.Close(ctx, p); err != nil {
			t.Log.Warn("old window", "agent", name, "err", err)
		}
	}
	fields["pane"] = pane
	if err := r.register(ctx, name, fields); err != nil {
		t.Log.Error("opened, but not noted", "agent", name, "err", err) // its window has its name
	}
	t.reopened(ctx, name)
	t.Log.Info("opened", "agent", name, "how", how)
	switch t.comesUp(ctx, name, dir, entry{Pane: pane, Config: config}) {
	case up:
		return fmt.Sprintf("%s (%s)", name, how), nil
	case stuck:
		return fmt.Sprintf("%s (%s, but waiting on a startup screen; Scott was told)", name, how), nil
	}
	return "", errExited
}

// leftOver gives the windows with an agent's name in which no agent runs any
// more: Claude ended there and left a shell.
func (t *Timers) leftOver(ctx context.Context, name string, running map[string]claude) (panes []string, err error) {
	all, err := t.Reader.Terminal.Panes(ctx)
	if err != nil {
		return nil, err
	}
	used := map[string]bool{}
	for _, c := range running {
		used[c.pane] = true
	}
	for _, p := range all {
		if p.Window == name && !used[p.ID] {
			panes = append(panes, p.ID)
		}
	}
	return panes, nil
}

// errExited: Claude ended right after it was started.
var errExited = Refusal("Claude exited during startup")

// newID is a random UUID.
func newID() string {
	var b [16]byte
	rand.Read(b[:])
	b[6], b[8] = b[6]&0x0f|0x40, b[8]&0x3f|0x80
	return fmt.Sprintf("%x-%x-%x-%x-%x", b[:4], b[4:6], b[6:8], b[8:10], b[10:])
}

// reopened takes away the time it closed.
func (t *Timers) reopened(ctx context.Context, name string) {
	if err := t.Reader.setLine(ctx, name, map[string]any{"closed": "", "closed_at": ""}); err != nil {
		t.Log.Error("closing time", "agent", name, "err", err)
	}
}

const (
	up = iota
	stuck
	exited
)

var (
	trustPrompt = regexp.MustCompile(`Is this a project you created or one you trust|trust this folder`)
	trustYes    = regexp.MustCompile(`(?m)^ *❯ *Yes, I trust this folder`)
)

// comesUp waits until a new Claude is at its input box, and notes its process.
// The trust dialog is accepted in Scott's own repos, the folders in the
// workspace. Any other dialog is left alone, and Scott is told.
func (t *Timers) comesUp(ctx context.Context, name, dir string, e entry) int {
	r := t.Reader
	noted, trusted := false, false
	screen := ""
	for i := range 120 {
		running, err := r.running(ctx, map[string]entry{name: e})
		c, alive := running[name]
		if alive && !noted {
			noted = true
			if err := r.set(ctx, name, map[string]string{"claude_pid": strconv.Itoa(c.PID)}); err != nil {
				t.Log.Error("process id", "agent", name, "err", err)
			}
		}
		// It takes a moment to start.
		if err == nil && !alive && (noted || i >= 20) {
			return exited
		}
		s, err := t.Pod.Screen(ctx, e.Pane)
		if err == nil {
			screen = s
		}
		if ready, _ := inputBox(s); err == nil && alive && ready {
			return up
		}
		if err == nil && trustPrompt.MatchString(s) && !trusted {
			if !strings.HasPrefix(dir, workspace+"/") {
				t.tell(ctx, fmt.Sprintf("Agent %s started in %s and is waiting on the folder trust prompt in tmux window %[1]s. Nothing was typed into it.", name, dir))
				return stuck
			}
			if !t.trust(ctx, e.Pane) {
				t.tell(ctx, fmt.Sprintf("Agent %s (%s) is on the folder trust prompt and I could not select Yes; tmux window %[1]s. Nothing was typed into it.", name, dir))
				return stuck
			}
			trusted = true
		}
		t.Sleep(500 * time.Millisecond)
	}
	var last []string
	for l := range strings.Lines(screen) {
		if l = strings.TrimSpace(l); l != "" {
			last = append(last, l)
		}
	}
	t.tell(ctx, fmt.Sprintf("Agent %s (%s) did not reach its input box within a minute; tmux window %[1]s shows: %[3]s", name, dir, cut(strings.Join(last[max(0, len(last)-4):], " "), 300)))
	return stuck
}

// trust accepts the trust dialog. Its cursor starts on No: Enter only once it
// is seen on Yes.
func (t *Timers) trust(ctx context.Context, pane string) bool {
	for range 10 {
		s, err := t.Pod.Screen(ctx, pane)
		if err != nil {
			return false
		}
		if trustYes.MatchString(s) {
			return t.Pod.Key(ctx, pane, "Enter") == nil
		}
		if !trustPrompt.MatchString(s) || t.Pod.Key(ctx, pane, "Down") != nil {
			return false
		}
		t.Sleep(500 * time.Millisecond)
	}
	return false
}

// Shut closes an agent's window now, whatever it is doing. Its notes and its
// entry stay.
func (t *Timers) Shut(ctx context.Context, asked string) (string, error) {
	name, _, _, err := t.which(ctx, asked)
	if err != nil {
		return "", err
	}
	defer t.typing.lock(name)()
	_, reg, running, err := t.which(ctx, name) // as it is now
	if err != nil {
		return "", err
	}
	c, ok := running[name]
	panes, err := t.leftOver(ctx, name, running)
	if err != nil {
		return "", fmt.Errorf("%w: %w", ErrNotRun, err)
	}
	if ok {
		panes = append(panes, c.pane)
	}
	for _, p := range panes {
		if err := t.Pod.Close(ctx, p); err != nil {
			return "", err
		}
	}
	e := reg[name]
	e.Closing = "" // its notes stay, also when it was about to leave with "done"
	if err := t.closed(ctx, name, e); err != nil {
		return "", err
	}
	if !ok {
		return name + " was closed already", nil
	}
	return "closed: " + name, nil
}

// Claim is a Claude that Scott started by hand, and that wants to be an agent.
type Claim struct {
	Pane   string `json:"pane"`
	PID    int    `json:"pid"` // of the Claude that asks, 0 if it does not know
	Name   string `json:"name"`
	Dir    string `json:"dir"`
	Config string `json:"config"`
	// Session is its conversation, for when its own file does not say.
	Session string `json:"session"`
}

// Claim registers it. A name that a running agent has gets a number; a closed
// one's is taken over, with its notes.
func (t *Timers) Claim(ctx context.Context, l Claim) (string, error) {
	t.claiming.Lock()
	defer t.claiming.Unlock()
	asked, reg, running, err := t.which(ctx, l.Name)
	if err != nil && err != ErrUnknown {
		return "", err
	}
	if !quotable(l.Dir) || !quotable(l.Config) {
		return "", Refusal(fmt.Sprintf("unusable folder %q or %q", l.Dir, l.Config))
	}
	const me = "\x00" // no agent's name
	own, err := t.Reader.running(ctx, map[string]entry{me: {Pane: l.Pane, Config: l.Config}})
	if err != nil {
		return "", fmt.Errorf("%w: %w", ErrNotRun, err)
	}
	c, ok := own[me]
	if l.Pane == "" || !ok {
		return "", Refusal("run this from a Claude in tmux")
	}
	// One that an agent started inherits the pane, but is someone else.
	if l.PID != 0 && l.PID != c.PID {
		return "", Refusal(fmt.Sprintf("pane %s belongs to another Claude (process %d, not %d)", l.Pane, c.PID, l.PID))
	}
	lines := map[string]line{}
	if _, err := readJSON(filepath.Join(t.Reader.Dir, "topic-map.json"), &lines); err != nil {
		return "", fmt.Errorf("%w: %w", ErrNotRun, err)
	}
	for n, e := range reg {
		// With a closing time it only looks so: sync found this Claude in the
		// window of an agent that closed.
		if e.Pane == l.Pane && string(e.PID) == strconv.Itoa(c.PID) && lines[n].ClosedAt == "" {
			return "already registered as " + n, nil
		}
	}
	// One whose Claude is this very one is not: it was found by the window's
	// name only, and is a closed agent whose window Scott uses again.
	taken := func(running map[string]claude, n string) bool {
		o, on := running[n]
		return on && o.pane != l.Pane
	}
	name := asked
	for i := 2; ; i++ {
		if n, ok := find(reg, name); !ok {
			break
		} else if !taken(running, n) {
			name = n
			break
		}
		name = asked + strconv.Itoa(i)
	}
	defer t.typing.lock(name)()
	if _, _, now, err := t.which(ctx, name); err != nil && err != ErrUnknown {
		return "", err
	} else if taken(now, name) {
		return "", Refusal(name + " was opened just now; try again")
	}
	if err := t.Reader.register(ctx, name, with(unasked, map[string]string{
		"name": name, "session": cmp.Or(c.Session, l.Session), "pane": l.Pane, "claude_pid": strconv.Itoa(c.PID),
		"config_dir": l.Config, "cwd": l.Dir, "window": name, "pending_state": "",
	})); err != nil {
		return "", err
	}
	if err := t.Pod.Rename(ctx, l.Pane, name); err != nil {
		t.Log.Error("window name", "agent", name, "err", err)
	}
	t.reopened(ctx, name)
	t.Log.Info("claimed", "agent", name)
	line := "claimed " + name
	if t.Reader.hasNotes(name) {
		line += fmt.Sprintf("\nNotes from this project's previous session: %s (read them).", t.Reader.notes(name))
	}
	return line, nil
}

// Removal is an agent to take off the list for good.
type Removal struct {
	Pane string `json:"pane"` // of who asks
	Name string `json:"name"`
}

// Remove forgets a closed agent, with its notes. Only general does so, when
// Scott asks for it.
func (t *Timers) Remove(ctx context.Context, l Removal) (string, error) {
	name, _, _, err := t.which(ctx, l.Name)
	if err != nil {
		return "", err
	}
	defer t.typing.lock(name)()
	_, reg, running, err := t.which(ctx, name)
	if err != nil {
		return "", err
	}
	if c := running["general"]; l.Pane == "" || c.pane != l.Pane {
		return "", Refusal("only general removes an agent, when Scott asks for it")
	}
	if isGeneral(name, reg[name]) {
		return "", Refusal("general can't be removed")
	}
	if _, on := running[name]; on {
		return "", Refusal(name + " is running: close it first")
	}
	if t.waiting(queued{Name: name, ID: 1}) {
		return "", Refusal("messages still wait for " + name)
	}
	// Those that the brake holds would go nowhere, or come from nobody.
	if err := t.mail(func(b *mailbox) error {
		for i, m := range b.Messages {
			if m.State == held && (m.From == name || m.To == name) {
				b.Messages[i].State = notSent
			}
		}
		return nil
	}); err != nil {
		return "", err
	}
	// The line first: with the entry gone, nobody could ask for it again.
	if err := t.Reader.dropLine(ctx, name); err != nil {
		return "", err
	}
	if err := os.RemoveAll(filepath.Join(t.Reader.Dir, "sessions", name)); err != nil {
		return "", err
	}
	t.dropScratch(ctx, name)
	t.Log.Info("removed", "agent", name)
	return "removed: " + name, nil
}

func (r *Reader) notes(name string) string {
	return filepath.Join(r.Dir, "sessions", name, "state.md")
}

func (r *Reader) hasNotes(name string) bool {
	_, err := os.Stat(r.notes(name))
	return err == nil
}

// register makes an agent's entry, or changes the one it has.
func (r *Reader) register(ctx context.Context, name string, fields map[string]string) error {
	return locked(ctx, filepath.Join(r.Dir, "sessions", ".lock"), 10*time.Second, func() error {
		f := filepath.Join(r.Dir, "sessions", name, "session.json")
		if err := os.MkdirAll(filepath.Dir(f), 0o755); err != nil {
			return err
		}
		e := map[string]any{}
		if _, err := readJSON(f, &e); err != nil {
			return err
		}
		for k, v := range fields {
			e[k] = v
		}
		e["updated"] = r.Now().UTC().Format(time.RFC3339)
		return writeJSON(f, e)
	})
}
