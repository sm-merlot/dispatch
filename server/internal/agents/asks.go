package agents

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"sync"
)

// Asking is a form that an agent wants filled in: the questions of Claude's
// AskUserQuestion. A hook in dotfiles hands it over while Scott writes from
// Dispatch, and waits for the answers.
type Asking struct {
	ID        string     `json:"id"`
	Pane      string     `json:"pane,omitempty"`  // of who asks
	Again     bool       `json:"again,omitempty"` // Scott was told of it already
	Questions []Question `json:"questions"`
}

type Question struct {
	Text    string   `json:"question"`
	Header  string   `json:"header,omitempty"`
	Options []Option `json:"options"`
	Many    bool     `json:"multiSelect,omitempty"` // more than one can be chosen
}

type Option struct {
	Label       string `json:"label"`
	Description string `json:"description,omitempty"`
}

// Outcome is what came of it: the answers by the text of their question, or
// none, when Scott wrote a message instead.
type Outcome struct {
	Answers map[string]string `json:"answers,omitempty"`
	err     error
}

var (
	ErrNoQuestion = errors.New("that question is not open any more")
	ErrUnanswered = errors.New("not every question has an answer")
)

// asks are the forms that are open, by agent: Claude asks one at a time.
type asks struct {
	mu   sync.Mutex
	of   map[string]*form
	over bool // the server stops
}

type form struct {
	Asking
	done chan Outcome // takes one
}

func (a *asks) open(name string, q Asking) (*form, error) {
	a.mu.Lock()
	defer a.mu.Unlock()
	if a.over {
		return nil, ErrNotRun
	}
	if a.of == nil {
		a.of = map[string]*form{}
	}
	if old := a.of[name]; old != nil {
		old.done <- Outcome{} // nobody waits for it any more
	}
	one := &form{Asking: q, done: make(chan Outcome, 1)}
	a.of[name] = one
	return one, nil
}

// close takes a form away, unless there is another one by now.
func (a *asks) close(name string, one *form) {
	a.mu.Lock()
	defer a.mu.Unlock()
	if a.of[name] == one {
		delete(a.of, name)
	}
}

// PutQuestions shows a form to Scott and waits until he has filled it in, or
// the agent does not wait any more.
func (t *Timers) PutQuestions(ctx context.Context, q Asking) (Outcome, error) {
	if q.ID == "" || len(q.Questions) == 0 {
		return Outcome{}, ErrNoQuestion
	}
	name, err := t.at(ctx, q.Pane)
	if err != nil {
		return Outcome{}, err
	}
	told := q.Again
	q.Pane, q.Again = "", false
	one, err := t.asks.open(name, q)
	if err != nil {
		return Outcome{}, err
	}
	defer t.asks.close(name, one)
	if !told {
		// The form is in the app all the same.
		if err := t.Say(ctx, name, inWords(q)); err != nil {
			t.Log.Error("questions not announced", "agent", name, "err", err)
		}
	}
	select {
	case o := <-one.done:
		return o, o.err
	case <-ctx.Done():
		return Outcome{}, ctx.Err()
	}
}

// at gives the agent that runs in a pane.
func (t *Timers) at(ctx context.Context, pane string) (string, error) {
	reg, err := t.Reader.registry()
	if err != nil {
		return "", fmt.Errorf("%w: %w", ErrNotRun, err)
	}
	running, err := t.Reader.running(ctx, reg)
	if err != nil {
		return "", fmt.Errorf("%w: %w", ErrNotRun, err)
	}
	for n, c := range running {
		if pane != "" && c.pane == pane {
			return n, nil
		}
	}
	return "", ErrUnknown
}

// inWords is a form as a message, for the notification and for apps that don't
// know forms.
func inWords(q Asking) string {
	var b strings.Builder
	for i, one := range q.Questions {
		if i > 0 {
			b.WriteString("\n\n")
		}
		b.WriteString(one.Text)
		for _, o := range one.Options {
			b.WriteString("\n- " + o.Label)
		}
	}
	return b.String()
}

// Asked is the form that an agent has open, or nil.
func (t *Timers) Asked(name string) *Asking {
	t.asks.mu.Lock()
	defer t.asks.mu.Unlock()
	if one := t.asks.of[name]; one != nil {
		return &one.Asking
	}
	return nil
}

// Reply gives an agent Scott's answers to its form.
func (t *Timers) Reply(name, id string, answers map[string]string) error {
	t.asks.mu.Lock()
	defer t.asks.mu.Unlock()
	one := t.asks.of[name]
	if one == nil || one.ID != id {
		return ErrNoQuestion
	}
	given := map[string]string{}
	for _, q := range one.Questions {
		given[q.Text] = strings.TrimSpace(answers[q.Text])
		if given[q.Text] == "" {
			return ErrUnanswered
		}
	}
	delete(t.asks.of, name)
	one.done <- Outcome{Answers: given}
	return nil
}

// callOff ends a form without answers: Scott wrote a message instead, which
// Claude would not take in before the form is over.
func (t *Timers) callOff(name string) {
	t.asks.mu.Lock()
	defer t.asks.mu.Unlock()
	if one := t.asks.of[name]; one != nil {
		delete(t.asks.of, name)
		one.done <- Outcome{}
	}
}

// DropQuestions lets go of whoever waits for answers, as the server stops. They
// ask the next one again.
func (t *Timers) DropQuestions() {
	t.asks.mu.Lock()
	defer t.asks.mu.Unlock()
	t.asks.over = true
	for name, one := range t.asks.of {
		delete(t.asks.of, name)
		one.done <- Outcome{err: ErrNotRun}
	}
}
