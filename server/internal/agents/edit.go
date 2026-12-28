package agents

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"time"
)

// Correction is a message from Scott that he has changed.
type Correction struct {
	// Mark is what the message starts with, up to its number: how it is found.
	Mark string `json:"mark"`
	// Text is all of the new one, with the mark.
	Text string `json:"text"`
	// Unread: as far as is known, Claude has not taken the message in.
	Unread bool `json:"unread"`
}

// ErrDone: Claude has finished with the message, so that a new text would do
// nothing.
var ErrDone = errors.New("it has already dealt with that message")

const (
	stoppedFor = "[%s edited this message while you worked on it, so you were stopped. This text replaces the earlier one. What you did for that one is not undone.]"
	follows    = "[%s edited this message. This text replaces the earlier one: don't act on that any more.]"
)

// Edit gives an agent the new text of a message. One that still waits in the
// queue is swapped, and the line starts with "✎". An agent that works on
// nothing but this message is stopped, and gets the new text. In all other
// cases the new text goes after the old one, unless that is ErrDone. The line
// is as Deliver's then.
func (t *Timers) Edit(ctx context.Context, name string, c Correction) (string, error) {
	r := t.Reader
	rest, ok := strings.CutPrefix(c.Text, c.Mark)
	if !ok || c.Mark == "" || strings.TrimSpace(rest) == "" {
		return "", Refusal("the text must start with the mark")
	}
	reg, err := r.registry()
	if err != nil {
		return "", fmt.Errorf("%w: %w", ErrNotRun, err)
	}
	if name, ok = find(reg, name); !ok {
		return "", ErrUnknown
	}
	t.inbound()
	t.noteScott(ctx, name)
	if swapped, err := t.swap(ctx, name, c); err != nil {
		return "", fmt.Errorf("%w: %w", ErrNotRun, err)
	} else if swapped {
		t.Log.Info("message changed in the queue", "agent", name)
		return "✎ changed before " + name + " got it", nil
	}
	running, err := r.running(ctx, reg)
	if err != nil {
		return "", fmt.Errorf("%w: %w", ErrNotRun, err)
	}
	cl, ok := running[name]
	if !ok {
		return "", ErrDone
	}
	turn, err := r.turn(r.config(reg[name]), cl.Session)
	if err != nil {
		return "", fmt.Errorf("%w: %w", ErrNotRun, err)
	}
	has := func(s string) bool { return strings.Contains(s, c.Mark) }
	if !c.Unread && !slices.ContainsFunc(turn, has) {
		return "", ErrDone
	}
	note := fmt.Sprintf(follows, Owner)
	// A message that came while it worked on something else must not end that.
	if len(turn) == 1 && has(turn[0]) && cl.busy() && t.interrupt(ctx, name, cl.pane) {
		note = fmt.Sprintf(stoppedFor, Owner)
	}
	return t.give(ctx, name, c.Mark+" "+note+rest)
}

// swap changes a message that waits in the queue, and says whether it was
// there.
func (t *Timers) swap(ctx context.Context, name string, c Correction) (bool, error) {
	if i, err := os.Stat(t.queue()); errors.Is(err, os.ErrNotExist) || err == nil && i.Size() == 0 {
		return false, nil
	}
	found := false
	// Whoever delivers the queue holds the lock for as long as that takes.
	err := locked(ctx, filepath.Join(filepath.Dir(t.queue()), ".lock"), 5*time.Minute, func() error {
		b, err := os.ReadFile(t.queue())
		if err != nil {
			return err
		}
		var all []byte
		for l := range bytes.Lines(b) {
			var q queued
			if json.Unmarshal(l, &q) == nil && q.Name == name && q.ID == 0 && strings.HasPrefix(q.Text, c.Mark) {
				found, q.Text = true, c.Text
				if l, err = json.Marshal(q); err != nil {
					return err
				}
				l = append(l, '\n')
			}
			all = append(all, l...)
		}
		if !found {
			return nil
		}
		return writeFile(t.queue(), all)
	})
	return found, err
}

// turn gives what people and other agents wrote since Claude last came to the
// end of its work.
func (r *Reader) turn(config, session string) ([]string, error) {
	files, _ := filepath.Glob(filepath.Join(config, "projects", "*", session+".jsonl"))
	if session == "" || len(files) == 0 {
		return nil, nil
	}
	var all []string
	_, err := eachLine(files[0], 0, func(l []byte) {
		if s := entered(l); s != "" {
			all = append(all, s)
		} else if turnEnded(l) {
			all = nil
		}
	})
	return all, err
}

func turnEnded(line []byte) bool {
	if !bytes.Contains(line, []byte("end_turn")) && !bytes.Contains(line, []byte("turn_duration")) {
		return false
	}
	var l struct {
		Type    string `json:"type"`
		Subtype string `json:"subtype"`
		Message struct {
			Stop string `json:"stop_reason"`
		} `json:"message"`
	}
	return json.Unmarshal(line, &l) == nil &&
		(l.Type == "assistant" && l.Message.Stop == "end_turn" || l.Type == "system" && l.Subtype == "turn_duration")
}

// interrupt stops an agent and leaves its input box empty. When its box can't
// be typed into, nothing is done.
func (t *Timers) interrupt(ctx context.Context, name, pane string) bool {
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), time.Minute)
	defer cancel()
	defer t.typing.lock(name)()
	if (typist{t.Pod, t.Sleep}).prepare(ctx, pane) != nil {
		return false
	}
	if err := t.Pod.Key(ctx, pane, "Escape"); err != nil {
		return false
	}
	t.Log.Info("stopped for a changed message", "agent", name)
	// Stopped before its first word, Claude puts the message back into the box,
	// a moment later. The box was empty before, so nothing else is in it. A key
	// takes one line of it away.
	for still := 0; still < 4; {
		t.Sleep(500 * time.Millisecond)
		s, err := t.Pod.Screen(ctx, pane)
		if err != nil {
			break
		}
		if ready, empty := inputBox(s); ready && empty || !ready && !tallBox.MatchString(s) {
			still++
			continue
		}
		still = 0
		for range 10 {
			if t.Pod.Key(ctx, pane, "C-u") != nil {
				return true
			}
		}
	}
	return true
}

// noteScott writes down that Scott wrote to an agent: this lets go of the brake
// between agents.
func (t *Timers) noteScott(ctx context.Context, name string) {
	if err := t.Reader.set(ctx, name, map[string]string{"scott_at": strconv.FormatInt(t.Reader.Now().Unix(), 10)}); err != nil {
		t.Log.Warn("scott_at", "agent", name, "err", err)
	}
}
