package agents

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"
)

// byName is a lock per agent: what two want to type must not mix.
type byName struct {
	mu sync.Mutex
	of map[string]*sync.Mutex
}

// lock waits for the agent, and gives what lets go of it.
func (l *byName) lock(name string) (unlock func()) {
	l.mu.Lock()
	if l.of == nil {
		l.of = map[string]*sync.Mutex{}
	}
	m := l.of[name]
	if m == nil {
		m = &sync.Mutex{}
		l.of[name] = m
	}
	l.mu.Unlock()
	m.Lock()
	return m.Unlock
}

// find gives the name as it is registered: "Stitches" is stitches.
func find(reg map[string]entry, name string) (string, bool) {
	if _, ok := reg[name]; ok {
		return name, true
	}
	for n := range reg {
		if strings.EqualFold(n, name) {
			return n, true
		}
	}
	return "", false
}

const loginFix = "run /login in any Claude session in code-server, then resend"

// Deliver gives an agent a message from Scott, and starts it when it is
// closed. The answer is one line for him, as session.sh gives it: "→ …" when
// the agent has the message, "⏸ …" when it is held or waits for an answer of
// his, and otherwise why it was not delivered. After an error other than
// ErrNotRun and ErrUnknown, it is not known whether it arrived.
func (t *Timers) Deliver(ctx context.Context, name, text string) (string, error) {
	r := t.Reader
	if t.Dry {
		return "", fmt.Errorf("%w: %w", ErrNotRun, ErrOff)
	}
	reg, err := r.registry()
	if err != nil {
		return "", fmt.Errorf("%w: %w", ErrNotRun, err)
	}
	if n, ok := find(reg, name); ok {
		name = n
	} else if name != "general" { // which is made when it is needed
		return "", ErrUnknown
	}
	t.inbound()
	// This lets go of the brake between agents.
	if _, ok := reg[name]; ok {
		if err := r.set(ctx, name, map[string]string{"scott_at": strconv.FormatInt(r.Now().Unix(), 10)}); err != nil {
			t.Log.Warn("scott_at", "agent", name, "err", err)
		}
	}
	line, _, err := t.pass(ctx, queued{Name: name, Text: text})
	switch {
	case errors.Is(err, errHalf):
		return fmt.Sprintf("something half-typed is in %s's input box in tmux, so nothing was typed. Send or clear that there, then resend", name), nil
	case errors.Is(err, ErrUnsent):
		return fmt.Sprintf("%s came up with a question while your message was typed, so it was not sent; it may still be in the input box. Answer the question first, then look there", name), nil
	case errors.Is(err, errHeld):
		t.askHeld(ctx, name, true)
		return fmt.Sprintf("⏸ %s is on the \"Resume this conversation?\" dialog with an earlier message waiting; nothing typed. I sent you the dialog: answer it first, then resend.", name), nil
	}
	return line, err
}

// pass types a message into its agent, or puts it into the queue when it has
// to wait. The line is for Scott.
func (t *Timers) pass(ctx context.Context, q queued) (line string, waits bool, err error) {
	r, name := t.Reader, q.Name
	reg, err := r.registry()
	if err != nil {
		return "", false, fmt.Errorf("%w: %w", ErrNotRun, err)
	}
	config := r.config(reg[name])
	if out, err := t.noLogin(ctx, config, name); err != nil || out != "" {
		return out, false, err
	}
	f, err := t.limitNow(config)
	if err != nil {
		t.Log.Warn("usage limit not known", "agent", name, "err", err) // it shows on the screen
	}
	switch {
	case f != nil:
		if err := t.enqueue(ctx, q); err != nil {
			return "", false, err
		}
		return fmt.Sprintf("⏸ Claude usage limit (%s), resets at %s: your message is queued for %s and will be delivered then.", f.label, clock(f.reset, r.Now()), name), true, nil
	case t.waiting(q):
		// The dialog waits for him, not for the limit.
		if q.ID == 0 && t.resumes(ctx, name) != "" {
			return "", false, errHeld
		}
		// The limit is just over: not ahead of what was written before.
		if err := t.enqueue(ctx, q); err != nil {
			return "", false, err
		}
		return fmt.Sprintf("⏸ %s gets your message in a moment, after the ones that waited for Claude's usage limit.", name), true, nil
	}
	line, err = t.hand(ctx, name, q.Text)
	return line, false, err
}

// noLogin gives a line for Scott when the login has run out: without one, Claude
// drops whatever it is told.
func (t *Timers) noLogin(ctx context.Context, config, name string) (string, error) {
	at, err := logins(ctx, t.Pod, []string{config})
	if err != nil {
		return "", fmt.Errorf("%w: login: %w", ErrNotRun, err)
	}
	if end, ok := at[config]; ok && end <= t.Reader.Now().Unix() {
		return fmt.Sprintf("Claude login expired, nothing typed into %s: %s", name, loginFix), nil
	}
	return "", nil
}

func (t *Timers) queue() string {
	return filepath.Join(t.Reader.Dir, "claude-limit", "queue.jsonl")
}

// waiting: messages that go before this one are still in the queue. Scott's
// don't wait for those of agents.
func (t *Timers) waiting(next queued) bool {
	b, _ := os.ReadFile(t.queue())
	for l := range strings.Lines(string(b)) {
		var q queued
		if json.Unmarshal([]byte(l), &q) == nil && q.Name == next.Name && (next.ID != 0 || q.ID == 0) {
			return true
		}
	}
	return false
}

func (t *Timers) enqueue(ctx context.Context, q queued) error {
	if q.ID != 0 {
		t.mark(q.ID, waits) // first: from then on it can be typed at any time
	}
	dir := filepath.Dir(t.queue())
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return fmt.Errorf("%w: %w", ErrNotRun, err)
	}
	q.At = text(strconv.FormatInt(t.Reader.Now().Unix(), 10))
	b, err := json.Marshal(q)
	if err != nil {
		return fmt.Errorf("%w: %w", ErrNotRun, err)
	}
	// Whoever delivers the queue holds the lock for as long as that takes.
	err = locked(ctx, filepath.Join(dir, ".lock"), 5*time.Minute, func() error {
		f, err := os.OpenFile(t.queue(), os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0o600)
		if err != nil {
			return err
		}
		_, err = f.Write(append(b, '\n'))
		return errors.Join(err, f.Close())
	})
	if err != nil {
		return fmt.Errorf("%w: queue: %w", ErrNotRun, err)
	}
	return nil
}

var (
	loggedOut = regexp.MustCompile(`Please run /login|Login reached its time limit`)
	limitHit  = regexp.MustCompile(`hit your .*limit|Usage limit reached`)
)

// errHeld: an earlier message waits behind the resume dialog. Nothing was
// typed, and nothing can be until Scott answers it.
var errHeld = errors.New("held by the resume dialog")

// hand types a message into an agent now, whatever the usage limit. After
// errHeld and errHalf nothing was typed.
func (t *Timers) hand(ctx context.Context, name, text string) (string, error) {
	// To its end, also when the caller is gone.
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), 6*time.Minute)
	defer cancel()
	defer t.typing.lock(name)()
	r := t.Reader
	reg, err := r.registry()
	if err != nil {
		return "", fmt.Errorf("%w: %w", ErrNotRun, err)
	}
	if _, ok := reg[name]; !ok && name != "general" { // removed since it was sent
		return "unknown agent " + name, nil
	}
	running, err := r.running(ctx, reg)
	if err != nil {
		return "", fmt.Errorf("%w: %w", ErrNotRun, err)
	}
	c, ok := running[name]
	if !ok {
		line, err := t.start(ctx, name, "", text)
		var no Refusal
		switch {
		case errors.As(err, &no):
			return fmt.Sprintf("could not start %s: %s", name, no), nil
		case err != errOpen:
			if err == nil {
				line = "→ " + line
			}
			return line, err
		}
		// session.sh opened it meanwhile.
		if running, err = r.running(ctx, reg); err != nil {
			return "", fmt.Errorf("%w: %w", ErrNotRun, err)
		}
		if c, ok = running[name]; !ok {
			return "", fmt.Errorf("%w: %s closed again", ErrNotRun, name)
		}
	}
	before, err := t.Pod.Screen(ctx, c.pane)
	if err != nil {
		return "", fmt.Errorf("%w: %w", ErrNotRun, err)
	}
	if onResume(before) {
		// An earlier message waits behind it: typing would answer it.
		return "", errHeld
	}
	t.asked.Delete(name)
	typed := text
	if reg[name].Cleared == "1" {
		typed = r.withNotes(name, text)
	}
	err = typist{t.Pod, t.Sleep}.send(ctx, c.pane, typed)
	if err != ErrNotReady && errors.Is(err, ErrNotReady) { // tmux did not answer
		return "", fmt.Errorf("%w: %w", ErrNotRun, err)
	}
	if err != nil && errors.Is(err, ErrNotReady) {
		return fmt.Sprintf("%s is on a dialog in tmux (permission, trust or other) or stuck in a subagent view; nothing typed", name), nil
	}
	if err == errHalf {
		return "", errHalf
	}
	if err != nil {
		return "", fmt.Errorf("typing into %s: %w", name, err) // part of it may be in the box
	}
	t.Log.Info("message delivered", "agent", name, "characters", len([]rune(text)))
	if err := r.set(ctx, name, map[string]string{"pending_state": ""}); err != nil {
		t.Log.Error("message delivered, but not noted", "agent", name, "err", err)
	}
	// What a message meets only shows on the screen, a second or two later.
	// One that has those words itself would match by its echo.
	if loggedOut.MatchString(typed) || limitHit.MatchString(typed) || resumeTitle.MatchString(typed) {
		return fmt.Sprintf("→ %s (open)", name), nil
	}
	count := func(re *regexp.Regexp, s string) int { return len(re.FindAllString(s, -1)) }
	for range 6 {
		t.Sleep(time.Second)
		s, err := t.Pod.Screen(ctx, c.pane)
		switch {
		case err != nil:
			// It was sent.
		case onResume(s):
			t.askResume(ctx, name, s)
			return fmt.Sprintf("⏸ %s has your message but its context has gone cold, so Claude asks before resuming it. I sent you the dialog: reply yes or no.", name), nil
		case count(loggedOut, s) > count(loggedOut, before):
			return fmt.Sprintf("Claude is logged out (expired or revoked): %s answered \"Please run /login\" and dropped the message; %s", name, loginFix), nil
		case count(limitHit, s) > count(limitHit, before):
			return fmt.Sprintf("⏸ Claude usage limit: %s has your message but cannot answer until the limit resets; it picks it up by itself then.", name), nil
		}
	}
	return fmt.Sprintf("→ %s (open)", name), nil
}

// withNotes puts an agent's notes in front of the first message after it was
// cleared.
func (r *Reader) withNotes(name, text string) string {
	file := filepath.Join(r.Dir, "sessions", name, "state.md")
	b, err := os.ReadFile(file)
	if err != nil {
		return text
	}
	return fmt.Sprintf("[Session %s, started fresh. Your notes from the previous session (%s):]\n%s\n[End of notes.]\n\n%s", name, file, strings.TrimRight(string(b), "\n"), text)
}

// askHeld puts the dialog that holds an agent up to Scott, a second time only
// if again.
func (t *Timers) askHeld(ctx context.Context, name string, again bool) {
	if _, asked := t.asked.Load(name); asked && !again {
		return
	}
	if s := t.resumes(ctx, name); s != "" {
		t.askResume(ctx, name, s)
	}
}

// resumes gives the agent's screen when the resume dialog is on it, else "".
func (t *Timers) resumes(ctx context.Context, name string) string {
	reg, err := t.Reader.registry()
	if err != nil {
		return ""
	}
	running, err := t.Reader.running(ctx, reg)
	if err != nil || running[name].pane == "" {
		return ""
	}
	if s, err := t.Pod.Screen(ctx, running[name].pane); err == nil && onResume(s) {
		return s
	}
	return ""
}

// askResume puts the dialog to Scott. His answer comes back through Press.
func (t *Timers) askResume(ctx context.Context, name, screen string) {
	t.asked.Store(name, true)
	err := t.Question(ctx, name, fmt.Sprintf("%s has a message waiting but asks first:\n\n%s\n\nReply yes to resume it, no to start a new conversation with that message, or the option's number.", name, dialogText(screen)))
	if err != nil {
		t.Log.Error("question for Scott not sent", "agent", name, "err", err)
	}
}
