package agents

import (
	"cmp"
	"context"
	"fmt"
	"strings"
)

// List is every registered agent, a line each, for the agents themselves.
func (t *Timers) List(ctx context.Context) (string, error) {
	r := t.Reader
	reg, err := r.registry()
	if err != nil {
		return "", err
	}
	b, err := r.Read(ctx)
	if err != nil {
		return "", err
	}
	var out []string
	for _, a := range b.Agents {
		e, ok := reg[a.Name]
		if !ok {
			continue
		}
		state, notes := "running", ""
		if a.State == Closed {
			state = Closed
		}
		what := strings.TrimSpace(a.State + " " + a.Idle)
		if a.State == Closed {
			what = a.Idle
		}
		if r.hasNotes(a.Name) {
			notes = "state.md"
		}
		out = append(out, strings.TrimRight(fmt.Sprintf("%-22s %-8s %-15s %-9s %s", a.Name, state, what, notes, e.Dir), " "))
	}
	return strings.Join(out, "\n"), nil
}

// Note is something that is shown of an agent: its line on the board, or its
// title.
type Note struct {
	// Name is whose; "" is who runs in Pane.
	Name string `json:"name"`
	Pane string `json:"pane"`
	Text string `json:"text"`
}

func (t *Timers) whose(ctx context.Context, n Note) (string, error) {
	if strings.TrimSpace(n.Text) == "" {
		return "", Refusal("no text")
	}
	reg, err := t.Reader.registry()
	if err != nil {
		return "", err
	}
	if n.Name != "" {
		if name, ok := find(reg, n.Name); ok {
			return name, nil
		}
		return "", ErrUnknown
	}
	return t.runsIn(ctx, reg, n.Pane)
}

// runsIn names the agent in a pane.
func (t *Timers) runsIn(ctx context.Context, reg map[string]entry, pane string) (string, error) {
	running, err := t.Reader.running(ctx, reg)
	if err != nil {
		return "", err
	}
	for name, c := range running {
		if pane != "" && c.pane == pane {
			return name, nil
		}
	}
	return "", Refusal("you are not registered: claim a name first, or give one")
}

// SetLine changes what the board says about an agent.
func (t *Timers) SetLine(ctx context.Context, n Note) (string, error) {
	name, err := t.whose(ctx, n)
	if err != nil {
		return "", err
	}
	at := fmt.Sprint(t.Reader.Now().Unix())
	return "ok", t.Reader.changeLine(ctx, name, func(l map[string]any) (map[string]any, bool) {
		if l == nil {
			l = map[string]any{}
		}
		// A question's line goes once it is answered: Settle.
		if old := l["status"]; n.Text == promptLine && old != promptLine {
			l["status_before"] = cmp.Or(old, any(""))
		}
		l["status"], l["status_at"] = n.Text, at
		return l, true
	})
}

// SetTitle changes the name that is shown for an agent.
func (t *Timers) SetTitle(ctx context.Context, n Note) (string, error) {
	name, err := t.whose(ctx, n)
	if err != nil {
		return "", err
	}
	if err := t.Reader.setLine(ctx, name, map[string]any{"title": n.Text}); err != nil {
		return "", err
	}
	return name + ": " + n.Text, t.Reader.set(ctx, name, map[string]string{"title": n.Text})
}
