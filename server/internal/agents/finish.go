package agents

import (
	"context"
	"errors"
	"fmt"
	"io/fs"
	"maps"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"time"
)

// Leaving is what an agent says at the end of its wrap-up.
type Leaving struct {
	// Pane is where it runs, and says who it is.
	Pane    string `json:"pane"`
	Name    string `json:"name"`
	Outcome string `json:"outcome"`
	// Note is how it ended, in a line or two for Scott.
	Note string `json:"note"`
}

const (
	stillWaits = "waiting" // something is pending: its notes stay
	allDone    = "done"
	stillBusy  = "busy" // it stays open
)

// endOfTurn is how many seconds an agent has to end its turn after it said that
// it is wrapped up.
const endOfTurn = 240

// closing: it said that it is wrapped up, and is still to be closed.
func (e entry) closing() bool { return e.Closing != "" }

var unasked = map[string]string{
	"wrapup_sent": "", "wrapup_notified": "", "wrapup_wanted": "", "closing": "", "closing_at": "", "closing_pid": "",
}

// with adds fields to a copy.
func with(fields, more map[string]string) map[string]string {
	fields = maps.Clone(fields)
	maps.Copy(fields, more)
	return fields
}

// Wrapped takes down how an agent's wrap-up ended, and has it closed (general:
// cleared) once its turn is over. The answer is a line for the agent, which
// waits for it: nothing here may wait for the agent.
func (t *Timers) Wrapped(ctx context.Context, l Leaving) (string, error) {
	r := t.Reader
	if !slices.Contains([]string{stillWaits, allDone, stillBusy}, l.Outcome) {
		return "", Refusal(fmt.Sprintf("the outcome is %s, %s or %s", stillWaits, allDone, stillBusy))
	}
	reg, err := r.registry()
	if err != nil {
		return "", fmt.Errorf("%w: %w", ErrNotRun, err)
	}
	name, ok := find(reg, l.Name)
	if !ok {
		return "", ErrUnknown
	}
	running, err := r.running(ctx, reg)
	if err != nil {
		return "", fmt.Errorf("%w: %w", ErrNotRun, err)
	}
	e, c := reg[name], running[name]
	if l.Pane == "" || c.pane != l.Pane {
		return "", Refusal(fmt.Sprintf("only %s can say that, from its own window", name))
	}
	if l.Outcome == stillBusy {
		if err := r.set(ctx, name, unasked); err != nil {
			return "", fmt.Errorf("%w: %w", ErrNotRun, err)
		}
		t.note(ctx, name, l)
		t.Log.Info("wrap-up: stays open", "agent", name)
		return "ok: staying open, asked again when idle", nil
	}
	now := r.Now().Unix()
	since := e.WrapupSent.seconds()
	if since > 0 {
		if wrote, err := r.wroteSince(e, c, since); err != nil {
			return "", fmt.Errorf("%w: %w", ErrNotRun, err)
		} else if wrote {
			if err := r.set(ctx, name, unasked); err != nil {
				return "", fmt.Errorf("%w: %w", ErrNotRun, err)
			}
			return "not wrapped: someone wrote to you during the wrap-up, so you stay open (state.md is kept as written). Answer them.", nil
		}
	} else {
		since = now // nobody asked: it does so by itself
	}
	// Written down first: a restart of this server does not leave it open.
	if err := r.set(ctx, name, map[string]string{
		"wrapup_sent": strconv.FormatInt(since, 10), "wrapup_wanted": "",
		"closing": l.Outcome, "closing_at": strconv.FormatInt(now, 10), "closing_pid": strconv.Itoa(c.PID),
	}); err != nil {
		return "", fmt.Errorf("%w: %w", ErrNotRun, err)
	}
	t.note(ctx, name, l)
	t.Log.Info("wrapped up", "agent", name, "outcome", l.Outcome)
	t.finishLater(ctx, name)
	if isGeneral(name, e) {
		return "ok: your context is cleared once this turn ends", nil
	}
	return "ok: the window closes once this turn ends", nil
}

// note keeps what an agent says about its wrap-up, for the app. Without it the
// wrap-up goes on all the same.
func (t *Timers) note(ctx context.Context, name string, l Leaving) {
	said := cut(strings.Join(strings.Fields(l.Note), " "), 500)
	if said == "" {
		return
	}
	if err := t.Reader.setLine(ctx, name, map[string]any{"wrapped": Wrapped{t.Reader.Now().Unix(), l.Outcome, said}}); err != nil {
		t.Log.Warn("wrap-up: note not kept", "agent", name, "err", err)
	}
}

func isGeneral(name string, e entry) bool { return name == "general" || e.Role == "general" }

// wroteSince tells whether anybody wrote to an agent from that second on, apart
// from the request to wrap up. What it does by itself, such as going on after a
// usage limit, does not count.
func (r *Reader) wroteSince(e entry, c claude, since int64) (bool, error) {
	files, _ := filepath.Glob(filepath.Join(r.config(e), "projects", "*", c.Session+".jsonl"))
	if c.Session == "" || len(files) == 0 {
		return false, nil // nothing was ever written to it
	}
	found := false
	_, err := eachLine(files[0], 0, func(l []byte) {
		if found {
			return
		}
		p := entered(l) // a command such as /model too: someone is there
		found = p != "" && !strings.Contains(p, wrapupMark) && writtenAt(l) >= since
	})
	return found, err
}

// finishes goes on with those that a restart of this server left.
func (t *Timers) finishes(ctx context.Context) error {
	reg, err := t.Reader.registry()
	if err != nil {
		return err
	}
	for _, n := range slices.Sorted(maps.Keys(reg)) {
		if reg[n].closing() {
			t.finishLater(ctx, n)
		}
	}
	return nil
}

// finishLater closes an agent in the background, once per agent at a time.
func (t *Timers) finishLater(ctx context.Context, name string) {
	if _, going := t.ending.LoadOrStore(name, true); going {
		return
	}
	ctx = context.WithoutCancel(ctx)
	t.endings.Go(func() {
		defer t.ending.Delete(name)
		t.finish(ctx, name)
	})
}

// Stop ends the waiting for agents that are to be closed. One that is being
// closed right now gets to its end. Nothing else may run any more.
func (t *Timers) Stop() {
	t.stopping.Store(true)
	t.endings.Wait()
}

func (t *Timers) finish(ctx context.Context, name string) {
	var err error
	for range endOfTurn {
		if t.stopping.Load() {
			return // it is written down: the next server goes on
		}
		var over bool
		if over, err = t.tryFinish(ctx, name, false); over {
			return
		}
		t.Sleep(time.Second)
	}
	if err == nil && !t.stopping.Load() {
		_, err = t.tryFinish(ctx, name, true)
	}
	if err != nil { // it stays written down: the next Tick tries again
		t.Log.Error("closing", "agent", name, "err", err)
	}
}

// tryFinish closes an agent if its turn is over. over: there is nothing left to
// do. last: it stays open if it can't be closed now.
func (t *Timers) tryFinish(ctx context.Context, name string, last bool) (over bool, err error) {
	ctx, cancel := context.WithTimeout(ctx, time.Minute)
	defer cancel()
	// Nobody types into it between the look and the end.
	defer t.typing.lock(name)()
	r := t.Reader
	reg, err := r.registry()
	if err != nil {
		return false, err
	}
	e, ok := reg[name]
	if !ok || !e.closing() {
		return true, nil // called off, or someone else did it
	}
	running, err := r.running(ctx, reg)
	if err != nil {
		return false, err
	}
	c, ok := running[name]
	switch {
	case !ok: // gone by itself: that is closed too
		return true, t.closed(ctx, name, e)
	case strconv.Itoa(c.PID) != string(e.ClosingPID):
		return true, r.set(ctx, name, unasked) // a new one, which said nothing
	}
	stays := func(why string) (bool, error) {
		if err := r.set(ctx, name, unasked); err != nil {
			return false, err
		}
		t.Log.Info("stays open after its wrap-up", "agent", name, "why", why)
		if !isGeneral(name, e) {
			t.tell(ctx, fmt.Sprintf("Agent %s stays open after all: %s. tmux window %[1]s.", name, why))
		}
		return true, nil
	}
	s, err := t.Pod.Screen(ctx, c.pane)
	if err != nil {
		return false, err
	}
	if _, empty := inputBox(s); !empty || c.Status != "idle" {
		if last {
			return stays("its turn did not end, or its window shows a question or something half-typed")
		}
		return false, nil
	}
	if wrote, err := r.wroteSince(e, c, e.WrapupSent.seconds()); err != nil {
		return false, err
	} else if wrote {
		return stays("someone wrote to it during the wrap-up")
	}
	if isGeneral(name, e) {
		return t.clear(ctx, name, e, c, last)
	}
	if err := t.Pod.Close(ctx, c.pane); err != nil {
		return false, err
	}
	return true, t.closed(ctx, name, e)
}

// closed notes that an agent's window is gone. Its entry stays, so that the next
// message starts it again in the same folder.
func (t *Timers) closed(ctx context.Context, name string, e entry) error {
	r := t.Reader
	t.dropScratch(ctx, name)
	var errs []error
	if e.Closing == allDone {
		errs = append(errs, dropNotes(r, name))
	}
	// The time first: with the entry changed, nobody would come back for it.
	errs = append(errs, r.setLine(ctx, name, map[string]any{"closed": "1", "closed_at": strconv.FormatInt(r.Now().Unix(), 10)}))
	if err := errors.Join(errs...); err != nil {
		return err
	}
	t.Log.Info("closed", "agent", name, "outcome", e.Closing)
	return r.set(ctx, name, with(unasked, map[string]string{"pane": "", "claude_pid": "", "pending_state": ""}))
}

// clear empties general's conversation. Its notes come back with the next
// message.
func (t *Timers) clear(ctx context.Context, name string, e entry, c claude, last bool) (bool, error) {
	r := t.Reader
	pending := ""
	if e.Closing == stillWaits {
		pending = "1"
	}
	// First: whatever goes wrong from here on, a cleared general gets its notes.
	if err := r.set(ctx, name, map[string]string{"pending_state": pending}); err != nil {
		return false, err
	}
	err := typist{t.Pod, t.Sleep}.send(ctx, c.pane, "/clear")
	if errors.Is(err, ErrNotReady) || err == errHalf { // nothing was typed
		back := map[string]string{"pending_state": string(e.Cleared)}
		if last {
			back = with(unasked, back)
		}
		return last, errors.Join(err, r.set(ctx, name, back))
	}
	if err != nil {
		// It may have been sent or not: never twice.
		return true, errors.Join(err, r.set(ctx, name, unasked))
	}
	t.Sleep(3 * time.Second) // before anyone types behind it
	t.dropScratch(ctx, name)
	if e.Closing == allDone {
		err = dropNotes(r, name)
	}
	t.Log.Info("cleared", "agent", name, "outcome", e.Closing)
	fields := unasked
	// Others look agents up by it, and /clear starts a new one.
	if running, err := r.running(ctx, map[string]entry{name: e}); err == nil && running[name].Session != "" {
		fields = with(unasked, map[string]string{"session": running[name].Session})
	}
	return true, errors.Join(err, r.set(ctx, name, fields))
}

func dropNotes(r *Reader, name string) error {
	err := os.Remove(filepath.Join(r.Dir, "sessions", name, "state.md"))
	if errors.Is(err, fs.ErrNotExist) {
		return nil
	}
	return err
}

// dropScratch deletes the agent's folder for temporary files. What a build left
// there as root stays: a job in home deletes it later.
func (t *Timers) dropScratch(ctx context.Context, name string) {
	if !safeName.MatchString(name) || t.Scratch == "" {
		return
	}
	dir := filepath.Join(t.Scratch, name)
	if _, err := t.Pod.Shell(ctx, fmt.Sprintf("[ -d '%[1]s' ] && [ ! -L '%[1]s' ] && rm -rf --one-file-system -- '%[1]s' 2>/dev/null", dir), ""); err != nil {
		t.Log.Warn("scratch folder", "agent", name, "err", err)
	}
}
