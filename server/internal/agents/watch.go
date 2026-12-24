package agents

import (
	"context"
	"errors"
	"fmt"
	"path/filepath"
	"strconv"
)

// promptLine is the line that the notify skill gives an agent while it shows a
// permission question. Nothing reports the answer, which can come in tmux.
const promptLine = "waiting: permission prompt"

// Settle gives agents back the line they had before a question, once it is
// answered or they are closed. For each read of the board: it does next to
// nothing while no agent has such a line.
func (t *Timers) Settle(ctx context.Context) error {
	r := t.Reader
	if t.Dry {
		return nil
	}
	lines := map[string]line{}
	if _, err := readJSON(filepath.Join(r.Dir, "topic-map.json"), &lines); err != nil {
		return err
	}
	var running map[string]claude
	var errs []error
	for n, l := range lines {
		// The line can be a moment ahead of the question.
		if l.Status != promptLine || r.Now().Unix()-l.StatusAt.seconds() < 10 {
			continue
		}
		if running == nil {
			reg, err := r.registry()
			if err != nil {
				return err
			}
			if running, err = r.running(ctx, reg); err != nil {
				return err
			}
		}
		if c, ok := running[n]; ok {
			s, err := t.Pod.Screen(ctx, c.pane)
			if err != nil {
				errs = append(errs, err)
				continue
			}
			if ready, _ := inputBox(s); !ready {
				continue
			}
		}
		// Unless there is a new one meanwhile.
		errs = append(errs, r.changeLine(ctx, n, func(now map[string]any) (map[string]any, bool) {
			if at := fmt.Sprint(now["status_at"]); now["status"] != promptLine || at != string(l.StatusAt) {
				return nil, false
			}
			now["status"], now["status_before"] = l.Before, ""
			return now, true
		}))
	}
	return errors.Join(errs...)
}

// sync writes down where agents are found to run: after /clear Claude has a new
// session, and after a restart of code-server they are in other panes. What
// session.sh and the skills look up is the registry.
func (t *Timers) sync(ctx context.Context) error {
	r := t.Reader
	if t.Dry {
		return nil
	}
	reg, err := r.registry()
	if err != nil {
		return err
	}
	running, err := r.running(ctx, reg)
	if err != nil {
		return err
	}
	var errs []error
	for n, c := range running {
		e := reg[n]
		pid := strconv.Itoa(c.PID)
		if e.Pane == c.pane && string(e.PID) == pid && (c.Session == "" || c.Session == e.Session) {
			continue
		}
		fields := map[string]string{"pane": c.pane, "claude_pid": pid}
		if c.Session != "" {
			fields["session"] = c.Session
		}
		err := r.setIf(ctx, n, fields, func(now entry) error {
			if now.Pane != e.Pane || now.PID != e.PID || now.Session != e.Session {
				return errSame // it was opened or closed since
			}
			return nil
		})
		if err != nil && err != errSame {
			errs = append(errs, err)
		}
	}
	return errors.Join(errs...)
}

// Seen gives what was typed into an agent since that second and Claude has taken
// in, each cut to 2000 characters. A message that still waits behind a turn is
// not in it. Nothing when the agent does not run.
func (t *Timers) Seen(ctx context.Context, name string, since int64) ([]string, error) {
	r := t.Reader
	texts := []string{}
	reg, err := r.registry()
	if err != nil {
		return nil, err
	}
	name, ok := find(reg, name)
	if !ok {
		return texts, nil
	}
	running, err := r.running(ctx, reg)
	if err != nil {
		return nil, err
	}
	c := running[name]
	files, _ := filepath.Glob(filepath.Join(r.config(reg[name]), "projects", "*", c.Session+".jsonl"))
	if c.Session == "" || len(files) == 0 {
		return texts, nil
	}
	_, err = eachLine(files[0], 0, func(l []byte) {
		if s := entered(l); s != "" && writtenAt(l) >= since {
			texts = append(texts, string([]rune(s)[:min(len([]rune(s)), 2000)]))
		}
	})
	return texts, err
}

// Begin starts an agent with a message from Scott, also one that is not
// registered. When it is open already, it gets the message as any other.
func (t *Timers) Begin(ctx context.Context, name, text string) (string, error) {
	t.inbound()
	if t.Dry {
		return "", fmt.Errorf("%w: %w", ErrNotRun, ErrOff)
	}
	reg, err := t.Reader.registry()
	if err != nil {
		return "", fmt.Errorf("%w: %w", ErrNotRun, err)
	}
	if n, ok := find(reg, name); ok {
		name = n
	}
	config := t.Reader.config(reg[name])
	if out, err := t.noLogin(ctx, config, name); err != nil || out != "" {
		return out, err
	}
	// It can't wait in the queue: that is for agents that exist.
	if f, err := t.limitNow(config); err == nil && f != nil {
		return fmt.Sprintf("Claude usage limit (%s), resets at %s: %s was not started. Send it again then", f.label, clock(f.reset, t.Reader.Now()), name), nil
	}
	name, how, err := t.open(ctx, Opening{Name: name, Text: text})
	if err == errOpen {
		return t.Deliver(ctx, name, text)
	}
	if err != nil {
		return "", err
	}
	if err := t.Reader.set(ctx, name, map[string]string{"scott_at": strconv.FormatInt(t.Reader.Now().Unix(), 10)}); err != nil {
		t.Log.Warn("scott_at", "agent", name, "err", err)
	}
	return "→ " + how, nil
}

// inbound notes that Scott is writing: the nightly update waits for that.
func (t *Timers) inbound() {
	r := t.Reader
	if err := writeFile(filepath.Join(r.Dir, "last-inbound"), []byte(strconv.FormatInt(r.Now().Unix(), 10)+"\n")); err != nil {
		t.Log.Warn("last-inbound", "err", err)
	}
}
