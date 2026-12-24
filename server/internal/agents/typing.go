package agents

import (
	"context"
	"errors"
	"fmt"
	"regexp"
	"strings"
	"time"
)

// Screen is what typing into an agent needs of tmux.
type Screen interface {
	Screen(ctx context.Context, pane string) (string, error)
	Key(ctx context.Context, pane, key string) error
	Write(ctx context.Context, pane, text string) error
}

// ErrNotReady: the pane shows a dialog, or a subagent that could not be left.
// Nothing was typed.
var ErrNotReady = errors.New("not at its input box")

// tallBox is the border of an input box with more text than fits: the line
// with its prompt sign is out of sight.
var tallBox = regexp.MustCompile(`(?m)^─+ ↑ \d+ more ─`)

// ErrUnsent: a question came up while the text was typed. It is in the input
// box, or Claude has it queued, but it was not sent from here.
var ErrUnsent = errors.New("a question came up before it was sent")

var option = regexp.MustCompile(`^❯ +[0-9]+\.`)

// inputBox finds Claude's input box: a "❯" line right under a ─ border. A
// dialog has its own "❯ 1. ..." or " ❯ No, exit" lines, and anything typed
// then would answer it. empty: nothing half-typed is in it.
func inputBox(screen string) (ready, empty bool) {
	prev := ""
	for l := range strings.Lines(screen) {
		l = strings.TrimRight(l, "\n")
		if strings.HasPrefix(prev, "─") && (l == "❯" || strings.HasPrefix(l, "❯ ")) && !option.MatchString(l) {
			ready = true
			empty = empty || strings.TrimRight(l, " ") == "❯"
		}
		prev = l
	}
	return ready, empty
}

var (
	listCursor = regexp.MustCompile(`(?m)^❯ +([└├│] +)?[●◯] .*$`)
	mainHidden = regexp.MustCompile(`(?m)^ *◯ main *$`)
	onMain     = regexp.MustCompile(`^❯ +[●◯] main *$`)
)

// focusKey is the key that brings the main agent, instead of a subagent, back
// into view and the keys back to its input box; "" when both are so.
//
// With subagents, a list sits under the status line: "● main", "◯ explore"
// (● is the one in view), with "❯ " before a row while the list has the keys.
// Down goes from the input into the list; Up moves up in it, and from main
// back to the input; Enter shows the row. In the input itself, Up and Down
// walk through old prompts, so neither is pressed there without need.
func focusKey(screen string) string {
	row := listCursor.FindString(screen)
	switch {
	case row == "" && mainHidden.MatchString(screen):
		return "Down"
	case row == "":
		return ""
	case onMain.MatchString(row) && strings.Contains(row, "◯"):
		return "Enter"
	}
	return "Up"
}

// errHalf: something half-typed is in the input box. Typed behind it, a message
// would go out as one with it, under the wrong name.
var errHalf = errors.New("something half-typed is in its input box")

// typist types into agents.
type typist struct {
	Screen
	sleep func(time.Duration)
}

// send types text into the pane's Claude, as one line, and sends it. After
// ErrNotReady and errHalf nothing was typed; after another error part of it may be in the
// box, or all of it sent.
func (t typist) send(ctx context.Context, pane, text string) error {
	if err := t.prepare(ctx, pane); err != nil && !errors.Is(err, ErrNotReady) && err != errHalf {
		return fmt.Errorf("%w: %w", ErrNotReady, err)
	} else if err != nil {
		return err
	}
	// tmux refuses a command of over 16 KB: 4000 characters always fit.
	for r := []rune(strings.ReplaceAll(text, "\n", " ")); len(r) > 0; {
		n := min(len(r), 4000)
		if err := t.Write(ctx, pane, string(r[:n])); err != nil {
			return err
		}
		r = r[n:]
	}
	// Claude swallows an Enter that comes while it still takes in a long text.
	// But a question can come up at any time, and once the box is gone it has
	// the keys: another Enter would approve it. So never one without looking.
	pressed := 0
	for range 10 {
		t.sleep(time.Second)
		s, err := t.Screen.Screen(ctx, pane)
		if err != nil {
			return err
		}
		ready, empty := inputBox(s)
		switch ready = ready || tallBox.MatchString(s); {
		case pressed > 0 && (!ready || empty), pressed == 5:
			return nil
		case !ready:
			return ErrUnsent
		case empty:
			continue // not drawn yet
		}
		if err := t.Key(ctx, pane, "Enter"); err != nil {
			return err
		}
		pressed++
	}
	return errors.New("the text never showed in the input box")
}

// prepare waits for the input box and brings the main agent into view. The box
// must be empty.
func (t typist) prepare(ctx context.Context, pane string) error {
	ready := func() (up, empty bool, err error) {
		s, err := t.Screen.Screen(ctx, pane)
		up, empty = inputBox(s)
		return up || tallBox.MatchString(s), empty, err
	}
	for i := 0; ; i++ {
		if ok, _, err := ready(); err != nil {
			return err
		} else if ok {
			break
		} else if i == 60 {
			return ErrNotReady
		}
		t.sleep(500 * time.Millisecond)
	}
	for i := 0; ; i++ {
		s, err := t.Screen.Screen(ctx, pane)
		if err != nil {
			return err
		}
		key := focusKey(s)
		if key == "" {
			break
		}
		if i == 12 {
			return ErrNotReady
		}
		if err := t.Key(ctx, pane, key); err != nil {
			return err
		}
		t.sleep(500 * time.Millisecond)
	}
	if ok, empty, err := ready(); err != nil {
		return err
	} else if !ok {
		return ErrNotReady
	} else if !empty {
		return errHalf
	}
	return nil
}
