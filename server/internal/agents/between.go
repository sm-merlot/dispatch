package agents

import (
	"cmp"
	"context"
	"errors"
	"fmt"
	"path/filepath"
	"slices"
	"strings"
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
	sending = "sending" // for good when the server was killed: not known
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

// mail reads the log, has f change it, and writes it.
func (t *Timers) mail(f func(*mailbox) error) error {
	t.mailing.Lock()
	defer t.mailing.Unlock()
	file := filepath.Join(t.Reader.Dir, "agent-messages.json")
	var m mailbox
	if _, err := readJSON(file, &m); err != nil {
		return err
	}
	if err := f(&m); err != nil {
		return err
	}
	return writeJSON(file, m)
}

// mark notes what became of a message. It was typed or not, whether that can
// be written down or not.
func (t *Timers) mark(id int, state string) {
	err := t.mail(func(m *mailbox) error {
		for i := range m.Messages {
			if m.Messages[i].ID == id {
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
	const other = "another session"
	if l.Pane == "" {
		if _, ok := find(reg, l.As); ok {
			return "", false, Refusal(fmt.Sprintf("%s is an agent: only it can send in that name, from its own window", l.As))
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
		if _, taken := find(reg, p.Window); p.ID == l.Pane && !taken && safeName.MatchString(p.Window) {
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

// Send gives an agent a message from another one. The answer is a line for the
// sender. A Refusal says why it was not sent.
func (t *Timers) Send(ctx context.Context, l Letter) (string, error) {
	r := t.Reader
	if t.Dry {
		return "", fmt.Errorf("%w: %w", ErrNotRun, ErrOff)
	}
	if strings.TrimSpace(l.Text) == "" {
		return "", Refusal("no text")
	}
	reg, err := r.registry()
	if err != nil {
		return "", fmt.Errorf("%w: %w", ErrNotRun, err)
	}
	to, ok := find(reg, l.To)
	if !ok && l.To != "general" {
		return "", ErrUnknown
	} else if !ok {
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
		t.tellHeld(ctx)
		return fmt.Sprintf("held: message %d to %s waits for Scott, because you two have sent each other %d messages within an hour without one from Scott. Scott was told. It goes out once Scott writes to one of you; don't send it again", m.ID, to, t.most()), nil
	}
	return t.post(ctx, m, "")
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

// post delivers a message, or has it wait for the usage limit.
func (t *Timers) post(ctx context.Context, m Message, note string) (string, error) {
	q := queued{Name: m.To, Text: m.label() + m.Text + note, From: m.From, ID: m.ID}
	line, queued, err := t.pass(ctx, q)
	if errors.Is(err, errHeld) {
		t.askHeld(ctx, m.To, false)
		queued, err = true, t.enqueue(ctx, q)
	}
	switch {
	case errors.Is(err, ErrNotRun):
		t.mark(m.ID, notSent)
		return "", err
	case err != nil:
		return "", err // stays on sending: not known
	case queued:
		t.mark(m.ID, waits)
		return fmt.Sprintf("queued for %s (message %d): it can't take it in yet, because of Claude's usage limit or a question it has open. It goes out by itself", m.To, m.ID), nil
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

// tellHeld tells Scott about held messages, once for each two agents.
func (t *Timers) tellHeld(ctx context.Context) {
	var tell []Message
	err := t.mail(func(b *mailbox) error {
		tell = nil
		seen := map[string]bool{}
		for _, m := range b.Messages {
			two := min(m.From, m.To) + " " + max(m.From, m.To)
			if m.State != held || seen[two] {
				continue
			}
			seen[two] = true
			if !m.Told {
				tell = append(tell, m)
			}
		}
		return nil
	})
	for _, m := range tell {
		if t.tell(ctx, fmt.Sprintf("%s and %s have sent each other %d messages within an hour, with none from you in between. I'm holding the next one, from %s to %s:\n\n%s\n\nWrite anything to either of them, and it goes out.", m.From, m.To, t.most(), m.From, m.To, cut(m.Text, 600))) != nil {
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
	if t.Dry {
		return nil
	}
	r := t.Reader
	reg, err := r.registry()
	if err != nil {
		return err
	}
	var free, typed []Message
	now := r.Now().Unix()
	err = t.mail(func(b *mailbox) error {
		for i, m := range b.Messages {
			switch {
			case m.State == held && max(reg[m.From].ScottAt.seconds(), reg[m.To].ScottAt.seconds()) > m.At:
				b.Messages[i].State = sending
				free = append(free, m)
			case m.State == typedIn && m.At > now-24*3600:
				typed = append(typed, m)
			}
		}
		return nil
	})
	if err != nil {
		return err
	}
	t.tellHeld(ctx)
	var errs []error
	for _, m := range free {
		_, err := t.post(ctx, m, fmt.Sprintf(" [Sent at %s, held until Scott wrote to one of you.]", clock(m.At, r.Now())))
		if err == nil {
			continue
		}
		errs = append(errs, err)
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
		t.readTo = map[string]int64{}
	}
	var errs []error
	seen := map[string][]string{} // prompts, by agent
	for _, m := range typed {
		if _, ok := seen[m.To]; !ok {
			seen[m.To] = nil
			c := running[m.To]
			files, _ := filepath.Glob(filepath.Join(t.Reader.config(reg[m.To]), "projects", "*", c.Session+".jsonl"))
			if c.Session == "" || len(files) == 0 {
				continue
			}
			to, err := eachLine(files[0], t.readTo[files[0]], func(l []byte) {
				if p := prompt(l); strings.Contains(p, "[message ") {
					seen[m.To] = append(seen[m.To], p)
				}
			})
			if err != nil {
				errs = append(errs, err)
			}
			t.readTo[files[0]] = to
		}
		mark := strings.TrimSpace(m.label())
		if slices.ContainsFunc(seen[m.To], func(p string) bool { return strings.Contains(p, mark) }) {
			t.mark(m.ID, takenIn)
		}
	}
	return errors.Join(errs...)
}
