package agents

import (
	"cmp"
	"context"
	"errors"
	"fmt"
	"maps"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"time"
)

// Message is one from an agent to another, as the log keeps it.
type Message struct {
	ID    int    `json:"id"`
	From  string `json:"from"`
	To    string `json:"to"`
	Text  string `json:"text"`
	Reply int    `json:"reply,omitempty"` // the message this one answers
	At    int64  `json:"at"`
	State string `json:"state"`
	Told  bool   `json:"told,omitempty"` // Scott knows that it is held
}

// The states of a Message.
const (
	sending = "sending" // when it stays so, it is not known whether it arrived
	waits   = "queued"  // for Claude's usage limit, or behind the resume dialog
	held    = "held"    // by the brake
	typedIn = "typed"
	takenIn = "read" // Claude has it
	notSent = "failed"
)

// mailbox is agent-messages.json.
type mailbox struct {
	Last     int       `json:"last"`
	Messages []Message `json:"messages"`
}

const (
	keepMessages = 30 * 24 * 3600
	brakeWindow  = 3600
)

// Refusal is why a message between agents is not taken, for the one who sends
// it.
type Refusal string

func (e Refusal) Error() string { return string(e) }

// errSame: there is nothing to write.
var errSame = errors.New("unchanged")

// mail reads the log, has f change it, and writes it.
func (t *Timers) mail(f func(*mailbox) error) error {
	t.mailing.Lock()
	defer t.mailing.Unlock()
	file := filepath.Join(t.Reader.Dir, "agent-messages.json")
	var m mailbox
	if _, err := readJSON(file, &m); err != nil {
		return err
	}
	if err := f(&m); err == errSame {
		return nil
	} else if err != nil {
		return err
	}
	return writeJSON(file, m)
}

// mark notes what became of a message. It was typed or not, whether that can
// be written down or not. What Claude has taken in stays so.
func (t *Timers) mark(id int, state string) {
	err := t.mail(func(m *mailbox) error {
		for i := range m.Messages {
			if m.Messages[i].ID == id && m.Messages[i].State != takenIn {
				m.Messages[i].State = state
			}
		}
		return nil
	})
	if err != nil {
		t.Log.Error("message log", "message", id, "state", state, "err", err)
	}
}

// Letter is what an agent asks to have sent.
type Letter struct {
	// Pane is where it runs, and says who it is. As is the name of a caller
	// without one, such as a job.
	Pane  string `json:"pane"`
	As    string `json:"as"`
	To    string `json:"to"`
	Text  string `json:"text"`
	Reply int    `json:"reply"`
}

// sender names who asks: never by a name of its own choice that is an agent's.
func (t *Timers) sender(ctx context.Context, reg map[string]entry, l Letter) (name string, agent bool, err error) {
	const other, scott = "another session", "scott" // nobody comes in his name
	if l.Pane == "" {
		if _, ok := find(reg, l.As); ok {
			return "", false, Refusal(fmt.Sprintf("%s is an agent: only it can send in that name, from its own window", l.As))
		}
		if strings.EqualFold(l.As, scott) {
			return "", false, Refusal("that name is taken")
		}
		if !safeName.MatchString(l.As) {
			return other, false, nil
		}
		return l.As, false, nil
	}
	running, err := t.Reader.running(ctx, reg)
	if err != nil {
		return "", false, err
	}
	for n, c := range running {
		if c.pane == l.Pane {
			return n, true, nil
		}
	}
	panes, err := t.Reader.Terminal.Panes(ctx)
	if err != nil {
		return "", false, err
	}
	for _, p := range panes {
		if _, taken := find(reg, p.Window); p.ID == l.Pane && !taken && !strings.EqualFold(p.Window, scott) && safeName.MatchString(p.Window) {
			return p.Window, false, nil
		}
	}
	return other, false, nil
}

// label goes in front: whoever reads it must never take it for Scott's.
func (m Message) label() string {
	if m.Reply != 0 {
		return fmt.Sprintf("[From %s] [message %d, in reply to your message %d] ", m.From, m.ID, m.Reply)
	}
	return fmt.Sprintf("[From %s] [message %d] ", m.From, m.ID)
}

var labels = regexp.MustCompile(`\[From [^\]]+\] \[message [^\]]+\]`)

// Send gives an agent a message from another one. The answer is a line for the
// sender. A Refusal says why it was not sent.
func (t *Timers) Send(ctx context.Context, l Letter) (string, error) {
	// To its end, also when the caller is gone.
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), 12*time.Minute)
	defer cancel()
	r := t.Reader
	if strings.TrimSpace(l.Text) == "" {
		return "", Refusal("no text")
	}
	reg, err := r.registry()
	if err != nil {
		return "", fmt.Errorf("%w: %w", ErrNotRun, err)
	}
	to, known := find(reg, l.To)
	if !known {
		to = l.To
	}
	from, agent, err := t.sender(ctx, reg, l)
	var no Refusal
	if errors.As(err, &no) {
		return "", err
	} else if err != nil {
		return "", fmt.Errorf("%w: %w", ErrNotRun, err)
	}
	if from == to {
		return "", Refusal("that is you")
	}
	if !known && to != "general" { // a new one, for a project that has a folder
		if _, _, err := t.open(ctx, Opening{Name: to}); err != nil && err != errOpen {
			return "", err
		}
	}
	m := Message{From: from, To: to, Text: l.Text, Reply: l.Reply, At: r.Now().Unix(), State: sending}
	err = t.mail(func(b *mailbox) error {
		if l.Reply != 0 && !slices.ContainsFunc(b.Messages, func(o Message) bool { return o.ID == l.Reply && o.From == to && o.To == from }) {
			return Refusal(fmt.Sprintf("there is no message %d from %s to you", l.Reply, to))
		}
		if agent && t.brake(b.Messages, m, max(reg[from].ScottAt.seconds(), reg[to].ScottAt.seconds())) {
			m.State = held
		}
		b.Last++
		m.ID = b.Last
		old := func(o Message) bool { return o.At < m.At-keepMessages && o.State != held && o.State != waits }
		b.Messages = append(slices.DeleteFunc(b.Messages, old), m)
		return nil
	})
	if errors.As(err, &no) {
		return "", err
	} else if err != nil {
		return "", fmt.Errorf("%w: %w", ErrNotRun, err)
	}
	t.Log.Info("message between agents", "message", m.ID, "from", from, "to", to, "state", m.State)
	if m.State == held {
		t.count(m) // now, and not when it goes out
		t.tellHeld(ctx)
		return fmt.Sprintf("held: message %d to %s waits for %[4]s, because you two have sent each other %[3]d messages within an hour without one from %[4]s. %[4]s was told. It goes out once %[4]s writes to one of you in Dispatch; don't send it again", m.ID, to, t.most(), Owner), nil
	}
	line, err := t.post(ctx, m, "")
	if errors.Is(err, ErrNotRun) {
		t.mark(m.ID, notSent)
	}
	if err == nil && agent {
		t.count(m)
	}
	return line, err
}

// Exchange is how many messages an agent has sent to other agents and received
// from them.
type Exchange struct{ Sent, Received int }

// Exchanged counts since the start, by agent. Those without any are missing.
func (t *Timers) Exchanged() map[string]Exchange {
	t.counting.Lock()
	defer t.counting.Unlock()
	return maps.Clone(t.exchanged)
}

func (t *Timers) count(m Message) {
	t.counting.Lock()
	defer t.counting.Unlock()
	if t.exchanged == nil {
		t.exchanged = map[string]Exchange{}
	}
	from, to := t.exchanged[m.From], t.exchanged[m.To]
	from.Sent++
	to.Received++
	t.exchanged[m.From], t.exchanged[m.To] = from, to
}

func (t *Timers) most() int { return cmp.Or(t.Brake, 10) }

// brake: these two have gone on for long without a word from Scott, or an
// earlier message of theirs is held already.
func (t *Timers) brake(log []Message, m Message, scott int64) bool {
	n := 0
	for _, o := range log {
		if !(o.From == m.From && o.To == m.To || o.From == m.To && o.To == m.From) {
			continue
		}
		if o.State == held {
			return true
		}
		if o.At > max(scott, m.At-brakeWindow) && o.State != notSent {
			n++
		}
	}
	return n >= t.most()
}

// post delivers a message, or has it wait in the queue. After ErrNotRun its
// state is up to the caller; after another error but a Refusal it stays on
// sending: not known.
func (t *Timers) post(ctx context.Context, m Message, note string) (string, error) {
	q := queued{Name: m.To, Text: m.label() + m.Text + note, From: m.From, ID: m.ID}
	line, queued, err := t.pass(ctx, q)
	if errors.Is(err, errHeld) {
		t.askHeld(ctx, m.To, false)
	}
	if errors.Is(err, errHeld) || errors.Is(err, errHalf) {
		queued, err = true, t.enqueue(ctx, q)
	}
	switch {
	case err != nil:
		return "", err
	case queued:
		return fmt.Sprintf("queued for %s (message %d): it can't take it in yet, because of Claude's usage limit, a question it has open or something half-typed in its input box. It goes out by itself", m.To, m.ID), nil
	case arrived(line):
		t.mark(m.ID, typedIn)
		return fmt.Sprintf("sent to %s (message %d)", m.To, m.ID), nil
	}
	t.mark(m.ID, notSent)
	return "", Refusal(line)
}

// arrived reads a line of hand's.
func arrived(line string) bool {
	return strings.HasPrefix(line, "→ ") || strings.HasPrefix(line, "⏸ ")
}

// freed: Scott has written to one of the two since.
func freed(reg map[string]entry, m Message) bool {
	return max(reg[m.From].ScottAt.seconds(), reg[m.To].ScottAt.seconds()) > m.At
}

// tellHeld tells Scott about held messages, once for each two agents.
func (t *Timers) tellHeld(ctx context.Context) {
	reg, err := t.Reader.registry()
	if err != nil {
		t.Log.Error("held messages", "err", err)
		return
	}
	var tell []Message
	err = t.mail(func(b *mailbox) error {
		tell = nil
		seen := map[string]bool{}
		for _, m := range b.Messages {
			two := min(m.From, m.To) + " " + max(m.From, m.To)
			if m.State != held || seen[two] || freed(reg, m) {
				continue
			}
			seen[two] = true
			if !m.Told {
				tell = append(tell, m)
			}
		}
		return errSame
	})
	for _, m := range tell {
		if t.tell(ctx, fmt.Sprintf("%s and %s have sent each other %d messages within an hour, with none from you in between. I'm holding the next one, from %s to %s:\n\n%s\n\nIt goes out once you write to either of them in Dispatch, whatever you write.", m.From, m.To, t.most(), m.From, m.To, cut(m.Text, 600))) != nil {
			continue // the next Tick tries again
		}
		err = errors.Join(err, t.mail(func(b *mailbox) error {
			for i := range b.Messages {
				if b.Messages[i].ID == m.ID {
					b.Messages[i].Told = true
				}
			}
			return nil
		}))
	}
	if err != nil {
		t.Log.Error("held messages", "err", err)
	}
}

// letters lets go what Scott has let go, and notes what Claude has taken in.
func (t *Timers) letters(ctx context.Context) error {
	r := t.Reader
	reg, err := r.registry()
	if err != nil {
		return err
	}
	var free, typed []Message // held ones to let go, and those not known to be taken in
	now := r.Now().Unix()
	err = t.mail(func(b *mailbox) error {
		for _, m := range b.Messages {
			switch {
			case m.State == held && freed(reg, m):
				free = append(free, m)
			case (m.State == typedIn || m.State == sending) && m.At > now-24*3600:
				typed = append(typed, m)
			}
		}
		return errSame
	})
	if err != nil {
		return err
	}
	t.tellHeld(ctx)
	var errs []error
	for _, m := range free {
		if ctx.Err() != nil {
			break // they stay held
		}
		t.mark(m.ID, sending)
		_, err := t.post(ctx, m, fmt.Sprintf(" [Sent at %s, held until %s wrote to one of you.]", clock(m.At, r.Now()), Owner))
		if err == nil {
			continue
		}
		errs = append(errs, err)
		if errors.Is(err, ErrNotRun) {
			t.mark(m.ID, held)
			break
		}
		t.tell(ctx, fmt.Sprintf("The held message from %s to %s did not go out for certain (%v):\n\n%s", m.From, m.To, err, cut(m.Text, 600)))
	}
	return errors.Join(append(errs, t.taken(ctx, reg, typed))...)
}

// taken looks for typed messages in the transcripts: Claude writes one there
// when it takes it in.
func (t *Timers) taken(ctx context.Context, reg map[string]entry, typed []Message) error {
	if len(typed) == 0 {
		return nil
	}
	running, err := t.Reader.running(ctx, reg)
	if err != nil {
		return err
	}
	if t.readTo == nil {
		t.readTo, t.took = map[string]int64{}, map[string]bool{}
	}
	var errs []error
	seen := map[string]bool{} // agents whose transcript was read just now
	for _, m := range typed {
		if !seen[m.To] {
			seen[m.To] = true
			c := running[m.To]
			files, _ := filepath.Glob(filepath.Join(t.Reader.config(reg[m.To]), "projects", "*", c.Session+".jsonl"))
			if c.Session == "" || len(files) == 0 {
				continue
			}
			to, err := eachLine(files[0], t.readTo[files[0]], func(l []byte) {
				// All of them: one that was sent since this began is not in typed.
				for _, label := range labels.FindAllString(prompt(l), -1) {
					t.took[m.To+" "+label] = true
				}
			})
			if err != nil {
				errs = append(errs, err)
			}
			t.readTo[files[0]] = to
		}
		if t.took[m.To+" "+strings.TrimSpace(m.label())] {
			t.mark(m.ID, takenIn)
		}
	}
	return errors.Join(errs...)
}
