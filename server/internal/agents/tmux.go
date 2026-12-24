package agents

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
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
	if strings.ContainsAny(t.dir(), "'#") { // ends the quotes, or is a tmux format
		return nil, fmt.Errorf("unusable directory %q", t.dir())
	}
	dir, err := os.MkdirTemp(t.dir(), tempPrefix)
	if err != nil {
		return nil, err
	}
	defer os.RemoveAll(dir)
	file := filepath.Join(dir, "procs")
	sh := fmt.Sprintf("{ cat /proc/[0-9]*/stat; echo end; } > '%s' 2>/dev/null; true", file)
	if _, err := t.run(ctx, "run-shell", sh); err != nil {
		return nil, err
	}
	b, err := os.ReadFile(file)
	if err != nil {
		return nil, fmt.Errorf("tmux wrote no process list: %w", err)
	}
	return parseProcs(string(b))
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
