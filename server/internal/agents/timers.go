package agents

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"log/slog"
	"maps"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

// Pod is what the timers need of the container where the agents run.
type Pod interface {
	Screen
	LastUsed(ctx context.Context, pane string) (time.Time, error)
	Shell(ctx context.Context, command, input string) (string, error)
	Close(ctx context.Context, pane string) error
	New(ctx context.Context, window, command string) (pane string, err error)
	Rename(ctx context.Context, pane, window string) error
}

// Timers does what has to happen by itself: it asks agents that are idle for
// long to wrap up, and keeps track of Claude's usage limits, with the messages
// that wait for one to end. session.sh's idle-check does the same: only one of
// the two may run.
type Timers struct {
	Reader *Reader
	Pod    Pod
	Notify func(ctx context.Context, text string) error // tells Scott
	// Question puts one that an agent shows to Scott, in the agent's chat.
	Question func(ctx context.Context, name, text string) error
	Log      *slog.Logger
	// Dry only logs what it would do.
	Dry   bool
	Sleep func(time.Duration)
	// Brake is how many messages two agents may send each other within an hour
	// without one from Scott; 0 is 10.
	Brake int
	// Scratch holds a folder of temporary files per agent, which goes when it
	// closes; "" is none.
	Scratch string
	// Claude is the program to start; "" is the usual one.
	Claude string

	claiming sync.Mutex

	ending   sync.Map       // agents that are being closed
	endings  sync.WaitGroup // of those
	stopping atomic.Bool

	asked    sync.Map            // agents whose resume dialog Scott was sent
	typing   byName              // held while something is typed into an agent
	mailing  sync.Mutex          // guards agent-messages.json
	readTo   map[string]int64    // how far transcripts were read for messages between agents
	took     map[string]bool     // which were found there: "<to> <label>"
	scanning sync.Mutex          // guards scanners
	scanners map[string]*scanner // by config dir
	said     map[string]string   // what Dry logged last, by subject
	blocked  map[string]int64    // since when a request that Scott wants cannot be typed, by agent
}

// answerTime is how long an agent has to finish its wrap-up before Scott is
// told.
const answerTime = 15 * 60

var safeName = regexp.MustCompile(`^[A-Za-z0-9_-]+$`)

func (t *Timers) script() string {
	return filepath.Join(t.Reader.Config, "skills/session/scripts/session.sh")
}

// Tick does everything that is due. One thing going wrong does not stop the
// others.
func (t *Timers) Tick(ctx context.Context) error {
	reg, err := t.Reader.registry()
	if err != nil {
		return err
	}
	limited, err := t.limits(ctx, reg)
	if limited == nil {
		return fmt.Errorf("usage limits: %w", err)
	}
	return errors.Join(err, t.finishes(ctx), t.sync(ctx), t.tellAgain(ctx), t.flush(ctx, limited), t.letters(ctx), t.wrapUps(ctx, limited))
}

// tell goes on when ctx ends: what it says is not said again.
func (t *Timers) tell(ctx context.Context, text string) error {
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), time.Minute)
	defer cancel()
	err := t.Notify(ctx, text)
	if err != nil {
		t.Log.Error("message to Scott not sent", "err", err)
	}
	return err
}

// would logs what a dry run leaves out, once until it changes.
func (t *Timers) would(subject, what string) {
	if t.said == nil {
		t.said = map[string]string{}
	}
	if t.said[subject] != what {
		t.said[subject] = what
		if what != "" {
			t.Log.Info("dry run: would "+what, "subject", subject)
		}
	}
}

// ---- wrap-ups

func (t *Timers) wrapUps(ctx context.Context, limited map[string]bool) error {
	r := t.Reader
	reg, err := r.registry() // delivering may have taken minutes
	if err != nil {
		return err
	}
	running, err := r.running(ctx, reg)
	if err != nil {
		return err
	}
	now, minutes := r.Now().Unix(), r.minutes()
	errs := []error{t.wantedWrapUps(ctx, reg, running, limited)}
	for _, n := range slices.Sorted(maps.Keys(running)) {
		if err := ctx.Err(); err != nil {
			return errors.Join(append(errs, err)...)
		}
		e, c := reg[n], running[n]
		// Not idle, or not known: also while its file is being written.
		if c.Status != "idle" || c.since() == 0 || limited[r.config(e)] {
			t.would(n, "")
			continue
		}
		lim, err := r.readLimit(account(r.config(e)))
		if err != nil {
			errs = append(errs, err) // unknown how long it was idle
			continue
		}
		if e.wanted() || e.closing() {
			continue // done elsewhere
		}
		if sent := e.WrapupSent.seconds(); sent > 0 {
			if e.Notified != "1" && now-sent-lim.overlap(sent, now) >= answerTime {
				errs = append(errs, t.unanswered(ctx, n, c, (now-sent)/60))
			}
			continue
		}
		idle := now - c.since() - lim.overlap(c.since(), now)
		if idle < minutes*60 || !r.hasWork(n, e, c) {
			t.would(n, "")
			continue
		}
		if err := t.wrapUp(ctx, n, c, idle/60, minutes); err != nil {
			errs = append(errs, fmt.Errorf("wrap-up of %s: %w", n, err))
		}
	}
	return errors.Join(errs...)
}

// unanswered: never closed by force, Scott is told once.
func (t *Timers) unanswered(ctx context.Context, name string, c claude, minutes int64) error {
	if t.Dry {
		t.would(name, "say that the wrap-up is unanswered")
		return nil
	}
	if e, same, err := t.again(ctx, name, c); err != nil || !same || e.WrapupSent == "" {
		return err
	}
	if err := t.Reader.set(ctx, name, map[string]string{"wrapup_notified": "1"}); err != nil {
		return err
	}
	t.Log.Info("wrap-up unanswered", "agent", name)
	t.tell(ctx, fmt.Sprintf("Agent %s was asked to wrap up %d min ago and has not finished (no `session.sh wrapped`). Left open: tmux window %[1]s.", name, minutes))
	return nil
}

// again looks at an agent once more, right before something is done about it:
// the others before it took a while, and it may have got a message, wrapped
// up or closed meanwhile. same: it still runs and is as it was.
func (t *Timers) again(ctx context.Context, name string, was claude) (e entry, same bool, err error) {
	reg, err := t.Reader.registry()
	if err != nil {
		return entry{}, false, err
	}
	running, err := t.Reader.running(ctx, reg)
	is, ok := running[name]
	return reg[name], ok && is == was, err
}

func (t *Timers) wrapUp(ctx context.Context, name string, c claude, idle, minutes int64) error {
	s, err := t.Pod.Screen(ctx, c.pane)
	if err != nil {
		return err
	}
	// On a dialog, or something half-typed in the box.
	if _, empty := inputBox(s); !empty {
		t.would(name, "")
		t.Log.Debug("idle but not at an empty input box; left alone", "agent", name)
		return nil
	}
	if used, err := t.Pod.LastUsed(ctx, c.pane); err != nil {
		return err
	} else if t.Reader.Now().Sub(used) < time.Duration(minutes)*time.Minute {
		t.would(name, "")
		return nil // somebody works in that window
	}
	if t.Dry {
		t.would(name, "ask it to wrap up")
		return nil
	}
	defer t.typing.lock(name)()
	if e, same, err := t.again(ctx, name, c); err != nil || !same || e.WrapupSent != "" {
		return err
	}
	if err := t.typeWrapUp(ctx, name, c, ""); err != nil {
		return err
	}
	t.Log.Info("wrap-up requested", "agent", name, "idle_minutes", idle)
	return nil
}

// typeWrapUp types the request. wanted is when Scott asked for it, if he did.
func (t *Timers) typeWrapUp(ctx context.Context, name string, c claude, wanted text) error {
	// Not to be cut off half-typed.
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), 2*time.Minute)
	defer cancel()
	// Recorded first: whoever writes to it from now on keeps it open, and it is
	// never asked twice, whatever goes wrong.
	if err := t.Reader.set(ctx, name, map[string]string{
		"wrapup_sent": strconv.FormatInt(t.Reader.Now().Unix(), 10), "wrapup_notified": "", "wrapup_wanted": "",
	}); err != nil {
		return err
	}
	err := (typist{t.Pod, t.Sleep}).send(ctx, c.pane, t.wrapupPrompt(name, wanted != ""))
	if errors.Is(err, ErrNotReady) || err == errHalf {
		return errors.Join(err, t.Reader.set(ctx, name, map[string]string{"wrapup_sent": string(wanted), "wrapup_wanted": string(wanted)}))
	}
	return err
}

// ---- wrap-ups that Scott asks for

// Why an agent is not asked to wrap up. The texts are for Scott.
var (
	ErrUnknown = errors.New("there is no such agent")
	ErrClosed  = errors.New("it is already closed")
	ErrAsked   = errors.New("it was already asked")
	ErrLimited = errors.New("Claude's usage limit is reached, so it can't answer now")
	ErrNoWork  = errors.New("nothing was said since it was last wrapped up")
	ErrOff     = errors.New("the agent server's timers are off")
)

// wanted: Scott asked for it, and it was not typed yet. session.sh changes
// wrapup_sent only, which ends it: for a new Claude, an answer, or a request of
// its own.
func (e entry) wanted() bool { return e.Wanted != "" && e.Wanted == e.WrapupSent }

// Ask has an agent wrap up as soon as its turn is over. It only takes that
// down: the next Tick types it. Until then the agent counts as asked.
func (t *Timers) Ask(ctx context.Context, name string) error {
	r := t.Reader
	if t.Dry {
		return ErrOff
	}
	reg, err := r.registry()
	if err != nil {
		return err
	}
	name, ok := find(reg, name)
	if !ok {
		return ErrUnknown
	}
	e := reg[name]
	running, err := r.running(ctx, reg)
	if err != nil {
		return err
	}
	c, ok := running[name]
	if !ok {
		return ErrClosed
	}
	if lim, err := r.readLimit(account(r.config(e))); err != nil {
		return err
	} else if lim.on() {
		return ErrLimited
	}
	if c.Status == "idle" && !r.hasWork(name, e, c) {
		return ErrNoWork
	}
	now := strconv.FormatInt(r.Now().Unix(), 10)
	err = r.setIf(ctx, name, map[string]string{
		"wrapup_sent": now, "wrapup_notified": "", "wrapup_wanted": now,
	}, func(e entry) error {
		if e.WrapupSent != "" {
			return ErrAsked
		}
		return nil
	})
	if err == nil {
		t.Log.Info("wrap-up asked for by Scott", "agent", name)
	}
	return err
}

// wantedWrapUps types what Ask took down, to those whose turn is over. One
// with something still running in the background is asked too: it answers that
// it stays.
func (t *Timers) wantedWrapUps(ctx context.Context, reg map[string]entry, running map[string]claude, limited map[string]bool) error {
	r := t.Reader
	if t.blocked == nil {
		t.blocked = map[string]int64{}
	}
	var errs []error
	for _, n := range slices.Sorted(maps.Keys(reg)) {
		e, c := reg[n], running[n]
		if t.Dry || !e.wanted() || c.pane == "" {
			delete(t.blocked, n)
			continue
		}
		if c.since() == 0 || limited[r.config(e)] {
			continue
		}
		s, err := t.Pod.Screen(ctx, c.pane)
		if err != nil {
			errs = append(errs, err)
			continue
		}
		ready, empty := inputBox(s)
		over := c.Status == "idle" || c.Status == "shell"
		if ready && !over && c.Status != "waiting" { // the box stays while Claude works
			delete(t.blocked, n)
			continue
		}
		if empty && over {
			if err = t.typeWanted(ctx, n, c); err != nil {
				errs = append(errs, fmt.Errorf("wrap-up of %s: %w", n, err))
			}
			if !errors.Is(err, ErrNotReady) {
				delete(t.blocked, n)
				continue
			}
		}
		// A dialog, also in the middle of a turn, or something half-typed:
		// whoever left it there may go on.
		now := r.Now().Unix()
		if t.blocked[n] == 0 {
			t.blocked[n] = now
		}
		if now-t.blocked[n] < answerTime {
			continue
		}
		if err := r.set(ctx, n, map[string]string{"wrapup_sent": "", "wrapup_wanted": ""}); err != nil {
			errs = append(errs, err)
			continue
		}
		delete(t.blocked, n)
		t.Log.Info("wrap-up given up: not at an empty input box", "agent", n)
		t.tell(ctx, fmt.Sprintf("Agent %s could not be asked to wrap up: its window shows a question, or has something half-typed in the box. Left open: tmux window %[1]s.", n))
	}
	return errors.Join(errs...)
}

// typeWanted types a request of Scott's, if the agent is still as it was.
func (t *Timers) typeWanted(ctx context.Context, name string, c claude) error {
	defer t.typing.lock(name)()
	e, same, err := t.again(ctx, name, c)
	if err != nil || !same || !e.wanted() {
		return err
	}
	// general was cleared since: it would write notes about nothing over the
	// real ones.
	if !t.Reader.hasWork(name, e, c) {
		return t.Reader.set(ctx, name, map[string]string{"wrapup_sent": "", "wrapup_wanted": ""})
	}
	if err := t.typeWrapUp(ctx, name, c, e.Wanted); err != nil {
		return err
	}
	t.Log.Info("wrap-up requested", "agent", name, "by", "Scott")
	return nil
}

func (t *Timers) wrapupPrompt(name string, wanted bool) string {
	why := "this session is idle, so it is being wrapped up to free its context."
	outcome := fmt.Sprintf("the window closes; the next message for %s starts a fresh Claude from state.md", name)
	tell := "Scott only learns how it ended from step 4's message, so send it even though the task did not come from his phone."
	report := fmt.Sprintf("4. Unless you are about to answer `busy`: tell Scott, plain text, a few short lines: `%s \"<message>\"`. "+
		"First line \"%s wrapping up (waiting)\" or \"(done)\"; then what it got to (result of the last task, PRs merged or open); "+
		"then what it waits for and on whom, or \"nothing left\".\n5", filepath.Join(t.Reader.Config, "skills/notify/scripts/notify-send.sh"), name)
	if wanted {
		why = "Scott asked for it in the app, so do it now."
		tell = "Scott waits for step 4's message."
		report = fmt.Sprintf("4. Tell Scott, plain text, a few short lines: `%s \"<message>\"`. "+
			"First line \"%s wrapping up (waiting)\", \"(done)\", or \"%[2]s stays open\" when you are about to answer `busy`; then what it got to (result of the last task, PRs merged or open); "+
			"then what it waits for and on whom, or what still runs, or \"nothing left\".\n5", filepath.Join(t.Reader.Config, "skills/notify/scripts/notify-send.sh"), name)
	}
	if name == "general" {
		// It is cleared after every dispatch: a message each time is noise.
		outcome = "the window stays, your context is cleared (/clear), and the notes come back with the next message"
		if !wanted {
			tell, report = "Do not message Scott about it.", "4"
		}
	}
	return fmt.Sprintf(wrapupMark+": %[7]s %[1]s]\n"+
		"1. Write %[2]s/state.md (replace it): what you were doing, what you are waiting for and on whom, branch, worktree and open PRs, and the next step. "+
		"A fresh Claude starts from only this file, so make it enough to pick up from.\n"+
		"2. Work in progress: commit and push it to its branch; if that is not right, say in state.md that the worktree is dirty, and where.\n"+
		"3. Save to memory anything that should outlast this session.\n"+
		"%[3]s. Last, run exactly one: `%[4]s wrapped %[5]s waiting` (something is still pending: %[6]s), "+
		"`%[4]s wrapped %[5]s done` (nothing left: state.md is deleted too), or `%[4]s wrapped %[5]s busy` "+
		"(background work you started is still running: you stay as you are and get asked again later). "+
		"Check first: any sub-agent, workflow, Monitor or background shell of yours still running means `busy`, since closing the window kills them. "+
		"If Scott sends you a message at any point during this wrap-up, answer it and run `%[4]s wrapped %[5]s busy`: he is here, so you stay.",
		tell, filepath.Join(t.Reader.Dir, "sessions", name), report, t.script(), name, outcome, why)
}

// ---- usage limits

// limits records which usage limits started and ended, tells Scott about new
// ones, and gives the config dirs that have one on. Where that cannot be told,
// it counts as on: nobody is asked anything.
//
// While a limit is on, Claude answers everything with "You've hit your 5-hour
// limit"; when it ends it goes on by itself.
func (t *Timers) limits(ctx context.Context, reg map[string]entry) (map[string]bool, error) {
	configs := map[string]bool{t.Reader.Config: true}
	for _, e := range reg {
		configs[t.Reader.config(e)] = true
	}
	on := map[string]bool{}
	each := func() error {
		var errs []error
		for c := range configs {
			f, err := t.limitNow(c)
			on[c] = err != nil || f != nil
			if err == nil {
				err = t.record(ctx, c, f)
			}
			if err != nil {
				errs = append(errs, fmt.Errorf("usage limit of %s: %w", account(c), err))
			}
		}
		return errors.Join(errs...)
	}
	if t.Dry {
		return on, each()
	}
	dir := filepath.Join(t.Reader.Dir, "claude-limit")
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return nil, err
	}
	// session.sh does the same when a message meets a limit.
	err := locked(ctx, filepath.Join(dir, ".tick.lock"), time.Minute, each)
	if len(on) == 0 {
		return nil, err // the lock was not free
	}
	return on, err
}

func (t *Timers) limitNow(config string) (*found, error) {
	t.scanning.Lock()
	defer t.scanning.Unlock()
	if t.scanners == nil {
		t.scanners = map[string]*scanner{}
	}
	s := t.scanners[config]
	if s == nil {
		s = &scanner{}
		t.scanners[config] = s
	}
	now := t.Reader.Now()
	if err := s.scan(config, now); err != nil {
		return nil, err
	}
	if !s.hit.IsZero() && resetTime(s.text, s.hit.In(now.Location())).After(now) {
		return s.limit(now), nil
	}
	// The status line's numbers know of a limit that no transcript shows yet.
	var u usage
	if ok, err := readJSON(filepath.Join(t.Reader.Dir, "claude-usage", account(config)+".json"), &u); err != nil || !ok {
		return nil, nil // it is written in place: the next tick has it
	}
	var f *found
	for _, w := range []struct {
		window
		label string
	}{{u.FiveHour, "5-hour limit"}, {u.SevenDay, "weekly limit"}} {
		if w.Used != nil && *w.Used >= 100 && int64(w.ResetsAt) > now.Unix() && (f == nil || int64(w.ResetsAt) > f.reset) {
			f = &found{int64(u.At), int64(w.ResetsAt), w.label}
		}
	}
	return f, nil
}

func (t *Timers) record(ctx context.Context, config string, f *found) error {
	acct := account(config)
	file := filepath.Join(t.Reader.Dir, "claude-limit", acct+".json")
	var old *limit
	var l limit
	if ok, err := readJSON(file, &l); err != nil {
		return err
	} else if ok {
		old = &l
	}
	if t.Dry {
		what := ""
		if f != nil {
			what = fmt.Sprintf("record the %s until %s", f.label, clock(f.reset, t.Reader.Now()))
		}
		t.would("limit "+acct, what)
		return nil
	}
	write := func(start, reset int64, label, end string) error {
		return writeJSON(file, map[string]any{"start": start, "reset": reset, "label": label, "end": end})
	}
	switch {
	case f == nil && !old.on():
		return nil
	case f == nil:
		t.Log.Info("limit over", "account", acct)
		b := map[string]any{"start": old.Start.seconds(), "reset": old.Reset.seconds(), "label": old.Label,
			"end": min(t.Reader.Now().Unix(), old.Reset.seconds())}
		return writeJSON(file, b)
	case old.on() && max(f.reset-old.Reset.seconds(), old.Reset.seconds()-f.reset) < 3600:
		if f.reset == old.Reset.seconds() {
			return nil
		}
		return write(old.Start.seconds(), f.reset, f.label, "") // the same one, better known
	}
	if err := write(f.start, f.reset, f.label, ""); err != nil {
		return err
	}
	at := clock(f.reset, t.Reader.Now())
	t.Log.Info("limit", "account", acct, "label", f.label, "until", at)
	t.tell(ctx, fmt.Sprintf("Claude usage limit: the %s is reached (%s), it resets at %s. Messages you send until then get queued and delivered after the reset; agents mid-task carry on by themselves then.", f.label, acct, at))
	return nil
}

// ---- messages that waited for a limit to end

type queued struct {
	Name string `json:"name"`
	Text string `json:"text"`
	At   text   `json:"at"`
	// Of a message between agents.
	From string `json:"from,omitempty"`
	ID   int    `json:"id,omitempty"`
}

// what names it for Scott.
func (q queued) what() string {
	if q.ID != 0 {
		return fmt.Sprintf("from %s to %s", q.From, q.Name)
	}
	return "you sent to " + q.Name
}

// flush delivers the queue, oldest first, while no limit is on. An entry
// leaves the queue before it is delivered: nothing is ever typed twice. It
// comes back only when it certainly was not typed.
func (t *Timers) flush(ctx context.Context, limited map[string]bool) error {
	dir := filepath.Join(t.Reader.Dir, "claude-limit")
	file := filepath.Join(dir, "queue.jsonl")
	if i, err := os.Stat(file); errors.Is(err, fs.ErrNotExist) || err == nil && i.Size() == 0 {
		return nil
	} else if err != nil {
		return err
	}
	if t.Dry {
		t.would("queue", "deliver the queue")
		return nil
	}
	// Those that can't get anything now. The others go on.
	skip := map[string]bool{}
	err := locked(ctx, filepath.Join(dir, ".lock"), 0, func() error {
		for {
			if err := ctx.Err(); err != nil {
				return err
			}
			b, err := os.ReadFile(file)
			if err != nil {
				return err
			}
			var line, rest []byte
			var q queued
			var bad error
			for l := range bytes.Lines(b) {
				if line == nil && len(bytes.TrimSpace(l)) > 0 {
					q = queued{}
					if bad = json.Unmarshal(l, &q); bad == nil && q.Name == "" {
						bad = errors.New("no name")
					}
					if bad != nil || !skip[q.Name] {
						line = bytes.TrimSuffix(l, []byte("\n"))
						continue
					}
				}
				rest = append(rest, l...)
			}
			if line == nil {
				return nil
			}
			var reg map[string]entry
			if bad == nil {
				if reg, err = t.Reader.registry(); err != nil {
					return err
				}
				c := t.Reader.config(reg[q.Name])
				if limited[c] {
					return nil
				}
				if f, err := t.limitNow(c); err != nil || f != nil { // the last one may have used it up
					return err
				}
				// While code-server restarts, everything stays where it is.
				if _, err := t.Reader.Terminal.Panes(ctx); err != nil {
					return err
				}
			}
			if bad == nil && q.ID != 0 {
				t.mark(q.ID, sending)
			}
			if err := writeFile(file, rest); err != nil {
				return err
			}
			if bad != nil {
				t.Log.Error("unreadable message in the queue", "err", bad)
				if err := t.lost(ctx, line, "A message that waited for Claude's usage limit could not be read, so it was not delivered:\n\n"+string(line)); err != nil {
					return err
				}
				continue
			}
			out, failed := t.deliver(ctx, q)
			t.Log.Info("queued message", "agent", q.Name, "result", out, "err", failed)
			switch {
			case errors.Is(failed, errHeld), errors.Is(failed, errHalf):
				if q.ID != 0 {
					t.mark(q.ID, waits)
				}
				if err := writeFile(file, b); err != nil {
					return errors.Join(err, t.lost(ctx, line, fmt.Sprintf("A message %s was not delivered:\n\n%s", q.what(), q.Text)))
				}
				skip[q.Name] = true
				if errors.Is(failed, errHeld) {
					t.askHeld(ctx, q.Name, false)
				}
				continue
			case errors.Is(failed, ErrNotRun):
				if q.ID != 0 {
					t.mark(q.ID, waits)
				}
				return errors.Join(failed, writeFile(file, b))
			case failed != nil: // a message between agents stays on sending
				failed = errors.Join(failed, t.lost(ctx, line, fmt.Sprintf("It is not known whether a message %s while Claude's usage limit was on arrived after the reset. Look there before it is sent again:\n\n%s", q.what(), q.Text)))
				return failed // whatever it is, the next one can wait for it to pass
			case arrived(out):
				if q.ID != 0 {
					t.mark(q.ID, typedIn)
				}
				continue
			}
			if q.ID != 0 {
				t.mark(q.ID, notSent)
			}
			if err := t.lost(ctx, line, fmt.Sprintf("A message %s while Claude's usage limit was on was not delivered after the reset: %s\n\nThe message:\n%s", q.what(), out, q.Text)); err != nil {
				return err
			}
		}
	})
	if errors.Is(err, errBusy) {
		return nil // being delivered
	}
	return err
}

func (t *Timers) undelivered() string {
	return filepath.Join(t.Reader.Dir, "claude-limit", "undelivered.jsonl")
}

// tellAgain tells Scott about the messages that lost could not tell him about.
func (t *Timers) tellAgain(ctx context.Context) error {
	b, err := os.ReadFile(t.undelivered())
	if errors.Is(err, fs.ErrNotExist) || t.Dry {
		return nil
	}
	if err != nil {
		return err
	}
	text := "These messages waited for Claude's usage limit, and it is not sure that they arrived. Look there before you send them again:"
	for l := range bytes.Lines(b) {
		var q queued
		if json.Unmarshal(l, &q) != nil {
			q.Text = string(l)
		}
		text += fmt.Sprintf("\n\nTo %s: %s", q.Name, q.Text)
	}
	if err := t.tell(ctx, text); err != nil {
		return fmt.Errorf("undelivered messages: %w", err)
	}
	return os.Remove(t.undelivered())
}

// lost tells Scott about a message that left the queue without arriving. When
// that fails too, the message is kept in a file.
func (t *Timers) lost(ctx context.Context, line []byte, text string) error {
	if t.tell(ctx, text) == nil {
		return nil
	}
	name := t.undelivered()
	f, err := os.OpenFile(name, os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0o600)
	if err != nil {
		return err
	}
	_, err = f.Write(append(slices.Clone(line), '\n'))
	return errors.Join(err, f.Close(), fmt.Errorf("a message was not delivered and is kept in %s", name))
}

// deliver gives a message that waited to its agent.
func (t *Timers) deliver(ctx context.Context, q queued) (string, error) {
	if !safeName.MatchString(q.Name) {
		return fmt.Sprintf("unusable name %q", q.Name), nil
	}
	why := "held until Claude's usage limit reset"
	if q.ID != 0 {
		why = "waited until you could take it in"
	}
	return t.hand(ctx, q.Name, fmt.Sprintf("%s [Sent at %s, %s.]", q.Text, clock(q.At.seconds(), t.Reader.Now()), why))
}

// ---- Claude's login

// Logins gives when the login of each config dir in use runs out, in epoch
// seconds. The logins themselves stay in the agents' container: only the date
// comes out.
func (r *Reader) Logins(ctx context.Context, pod Pod) (map[string]int64, error) {
	reg, err := r.registry()
	if err != nil {
		return nil, err
	}
	configs := map[string]bool{r.Config: true}
	for _, e := range reg {
		configs[r.config(e)] = true
	}
	return logins(ctx, pod, slices.Sorted(maps.Keys(configs)))
}

func logins(ctx context.Context, pod Pod, configs []string) (map[string]int64, error) {
	var sh strings.Builder
	for _, c := range configs {
		if strings.ContainsAny(c, "'#\n") {
			return nil, fmt.Errorf("unusable config dir %q", c)
		}
		fmt.Fprintf(&sh, "echo \"$(jq -r '.claudeAiOauth.refreshTokenExpiresAt // empty' '%s/.credentials.json' 2>/dev/null) %[1]s\"\n", c)
	}
	out, err := pod.Shell(ctx, sh.String(), "")
	if err != nil {
		return nil, err
	}
	at := map[string]int64{}
	for s := bufio.NewScanner(strings.NewReader(out)); s.Scan(); {
		ms, c, _ := strings.Cut(s.Text(), " ")
		if n, err := strconv.ParseInt(ms, 10, 64); err == nil {
			at[c] = n / 1000
		}
	}
	return at, nil
}
