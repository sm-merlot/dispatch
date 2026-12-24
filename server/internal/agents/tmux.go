package agents

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"time"
)

// Pane is a tmux pane.
type Pane struct {
	ID     string // "%7"
	PID    int    // the program tmux started in it
	Window string // the window's name
}

// Proc is a process in the container where tmux runs.
type Proc struct {
	PID, Parent int
	Name        string
	Start       string // clock ticks since boot, as in Claude's procStart
}

// Tmux talks to a tmux server over its socket, from any container that has
// the socket's directory mounted.
type Tmux struct {
	// Socket's directory must have the same path on both sides: answers that
	// tmux cannot give over the socket go through a file there.
	Socket string
}

func (t *Tmux) dir() string { return filepath.Dir(t.Socket) }

func (t *Tmux) run(ctx context.Context, args ...string) (string, error) {
	cmd := exec.CommandContext(ctx, "tmux", append([]string{"-S", t.Socket}, args...)...)
	var stderr bytes.Buffer
	cmd.Stderr = &stderr
	out, err := cmd.Output()
	if err != nil {
		return "", fmt.Errorf("tmux %s: %w: %s", args[0], err, strings.TrimSpace(stderr.String()))
	}
	return string(out), nil
}

// Versions are those of the tmux here and of the server it talks to. They
// come with two images: when they part, answers may go wrong or stop.
func (t *Tmux) Versions(ctx context.Context) (client, server string, err error) {
	out, err := t.run(ctx, "-V")
	if err != nil {
		return "", "", err
	}
	client = strings.TrimPrefix(strings.TrimSpace(out), "tmux ")
	out, err = t.run(ctx, "display-message", "-p", "#{version}")
	return client, strings.TrimSpace(out), err
}

// Panes lists the panes of the session "main".
func (t *Tmux) Panes(ctx context.Context) ([]Pane, error) {
	out, err := t.run(ctx, "list-panes", "-s", "-t", "=main:", "-F", "#{pane_id} #{pane_pid} #{window_name}")
	if err != nil {
		return nil, err
	}
	var panes []Pane
	for l := range strings.Lines(out) {
		f := strings.SplitN(strings.TrimSuffix(l, "\n"), " ", 3)
		if len(f) != 3 {
			return nil, fmt.Errorf("tmux list-panes: unexpected line %q", l)
		}
		pid, err := strconv.Atoi(f[1])
		if err != nil {
			return nil, fmt.Errorf("tmux list-panes: unexpected line %q", l)
		}
		panes = append(panes, Pane{ID: f[0], PID: pid, Window: f[2]})
	}
	return panes, nil
}

const tempPrefix = ".agent-server-"

// CleanUp removes what a server that was killed while reading left behind.
func (t *Tmux) CleanUp() {
	dirs, _ := filepath.Glob(filepath.Join(t.dir(), tempPrefix+"*"))
	for _, d := range dirs {
		if i, err := os.Stat(d); err == nil && time.Since(i.ModTime()) > time.Minute {
			os.RemoveAll(d)
		}
	}
}

// Procs lists every process there. Another container's /proc is not visible
// from here, so tmux reads it. The answer goes through a file: anything
// run-shell prints, or a failing command, would put the pane Scott looks at
// into view mode.
func (t *Tmux) Procs(ctx context.Context) (map[int]Proc, error) {
	out, err := t.Shell(ctx, "cat /proc/[0-9]*/stat 2>/dev/null; echo end", "")
	if err != nil {
		return nil, err
	}
	return parseProcs(out)
}

// ErrNotRun: the command did not run, and will not.
var ErrNotRun = errors.New("not run")

// Shell runs a command in the container where tmux runs, with input on its
// stdin, and gives what it printed. The command must not hold a "#", which
// tmux reads as a format. Once started it runs on when ctx ends: after an
// error other than ErrNotRun it may have done its work.
func (t *Tmux) Shell(ctx context.Context, command, input string) (string, error) {
	if strings.ContainsAny(t.dir(), "'#") || strings.Contains(command, "#") {
		return "", fmt.Errorf("%w: unusable directory %q or command %q", ErrNotRun, t.dir(), command)
	}
	dir, err := os.MkdirTemp(t.dir(), tempPrefix)
	if err != nil {
		return "", fmt.Errorf("%w: %w", ErrNotRun, err)
	}
	defer os.RemoveAll(dir)
	in := filepath.Join(dir, "in")
	if err := os.WriteFile(in, []byte(input), 0o600); err != nil {
		return "", fmt.Errorf("%w: %w", ErrNotRun, err)
	}
	// Whoever takes the input away first decides whether the command runs.
	sh := fmt.Sprintf("mv '%[2]s/in' '%[2]s/taken' 2>/dev/null && { %[1]s\n} < '%[2]s/taken' > '%[2]s/out' 2>&1; true", command, dir)
	if _, err := t.run(ctx, "run-shell", sh); err != nil {
		if os.Remove(in) == nil {
			err = fmt.Errorf("%w: %w", ErrNotRun, err)
		}
		return "", err
	}
	b, err := os.ReadFile(filepath.Join(dir, "out"))
	if err != nil {
		return "", fmt.Errorf("the command in tmux wrote nothing: %w", err)
	}
	return string(b), nil
}

// Screen is what a pane shows.
func (t *Tmux) Screen(ctx context.Context, pane string) (string, error) {
	out, err := t.run(ctx, "capture-pane", "-p", "-e", "-t", pane)
	return plain(out), err
}

var style = regexp.MustCompile("\x1b\\[([0-9;:]*)m|\x1b\\][^\x07\x1b]*(?:\x07|\x1b\\\\)")

// plain is a screen without its colours. Claude's hints in the input box, such
// as "Press up to edit queued messages", go too: they are dim, the first
// letter under the cursor inverted, and nobody typed them.
func plain(screen string) string {
	var b strings.Builder
	var dim, inverted bool
	for l := range strings.Lines(screen) {
		// Claude puts a non-breaking space after its prompt sign.
		l = strings.ReplaceAll(l, "\u00a0", " ")
		box := strings.HasPrefix(strings.TrimLeft(style.ReplaceAllString(l, ""), " "), "❯")
		cursor := "" // held back until it is known what follows
		write := func(s string) {
			switch {
			case s == "":
			case box && dim:
				cursor = ""
				if strings.HasSuffix(s, "\n") {
					b.WriteString("\n")
				}
			case box && inverted:
				b.WriteString(cursor)
				cursor = s
			default:
				b.WriteString(cursor + s)
				cursor = ""
			}
		}
		at := 0
		for _, m := range style.FindAllStringSubmatchIndex(l, -1) {
			write(l[at:m[0]])
			at = m[1]
			if m[2] < 0 {
				continue // a link
			}
			codes := strings.Split(l[m[2]:m[3]], ";")
			for i := 0; i < len(codes); i++ {
				switch codes[i] {
				case "", "0":
					dim, inverted = false, false
				case "2":
					dim = true
				case "22":
					dim = false
				case "7":
					inverted = true
				case "27":
					inverted = false
				case "38", "48", "58": // a colour: 5;n or 2;r;g;b
					if i+1 < len(codes) && codes[i+1] == "5" {
						i += 2
					} else if i+1 < len(codes) && codes[i+1] == "2" {
						i += 4
					}
				}
			}
		}
		write(l[at:])
		b.WriteString(cursor)
	}
	return b.String()
}

// Key presses a key, by tmux's name for it.
func (t *Tmux) Key(ctx context.Context, pane, key string) error {
	_, err := t.run(ctx, "send-keys", "-t", pane, key)
	return err
}

// Write types text as it is.
func (t *Tmux) Write(ctx context.Context, pane, text string) error {
	// tmux takes a ";" at the end of an argument for the end of its command.
	if s, ok := strings.CutSuffix(text, ";"); ok {
		text = s + `\;`
	}
	_, err := t.run(ctx, "send-keys", "-t", pane, "-l", "--", text)
	return err
}

// Close closes the window a pane is in, with everything that runs there.
// When it is the last one, a shell takes its place: without a window tmux ends,
// and from here it can't be started again where the agents run.
func (t *Tmux) Close(ctx context.Context, pane string) error {
	out, err := t.run(ctx, "list-windows", "-t", "=main:", "-F", "#{window_id}")
	if err != nil {
		return err
	}
	if strings.Count(out, "\n") == 1 {
		if _, err := t.New(ctx, "shell", "exec "+afterClaude); err != nil {
			return err
		}
	}
	_, err = t.run(ctx, "kill-window", "-t", pane)
	return err
}

// New opens a window that runs a shell command, in the background, and gives its
// pane.
func (t *Tmux) New(ctx context.Context, window, command string) (string, error) {
	out, err := t.run(ctx, "new-window", "-d", "-P", "-F", "#{pane_id}", "-t", "=main:", "-n", window, command)
	return strings.TrimSpace(out), err
}

// Rename names the window a pane is in.
func (t *Tmux) Rename(ctx context.Context, pane, window string) error {
	_, err := t.run(ctx, "rename-window", "-t", pane, window)
	return err
}

// LastUsed is when someone attached to tmux last did something while looking
// at the pane's window; zero when nobody is there.
func (t *Tmux) LastUsed(ctx context.Context, pane string) (time.Time, error) {
	window, err := t.run(ctx, "display-message", "-p", "-t", pane, "#{window_id}")
	if err != nil {
		return time.Time{}, err
	}
	out, err := t.run(ctx, "list-clients", "-F", "#{client_activity} #{window_id}")
	if err != nil {
		return time.Time{}, err
	}
	var last int64
	for l := range strings.Lines(out) {
		at, w, _ := strings.Cut(strings.TrimSpace(l), " ")
		if n, err := strconv.ParseInt(at, 10, 64); err == nil && w == strings.TrimSpace(window) {
			last = max(last, n)
		}
	}
	if last == 0 {
		return time.Time{}, nil
	}
	return time.Unix(last, 0), nil
}

// parseProcs reads /proc/<pid>/stat lines and the "end" after them.
func parseProcs(s string) (map[int]Proc, error) {
	s, ok := strings.CutSuffix(s, "end\n")
	if !ok {
		return nil, errors.New("process list is cut off")
	}
	procs := map[int]Proc{}
	for l := range strings.Lines(s) {
		// 123 (name) S <parent> ...: the name can hold spaces and brackets.
		open, end := strings.Index(l, " ("), strings.LastIndex(l, ") ")
		if open < 0 || end < open {
			return nil, fmt.Errorf("unexpected process line %q", l)
		}
		pid, err := strconv.Atoi(l[:open])
		f := strings.Fields(l[end+2:])
		if err != nil || len(f) < 20 {
			return nil, fmt.Errorf("unexpected process line %q", l)
		}
		parent, _ := strconv.Atoi(f[1])
		procs[pid] = Proc{PID: pid, Parent: parent, Name: l[open+2 : end], Start: f[19]}
	}
	return procs, nil
}
