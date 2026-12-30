package agents

import (
	"cmp"
	"context"
	"errors"
	"fmt"
	"path/filepath"
	"slices"
	"strings"
	"time"
)

// Reminder is something for a later time: it starts an agent, tells Scott, or
// both.
type Reminder struct {
	ID     int    `json:"id"`
	Text   string `json:"text"`
	Agent  string `json:"agent,omitempty"` // who starts with it, and whose chat it is told in; "" is general's
	By     string `json:"by,omitempty"`    // the agent whose words these are; "" is Scott
	Set    int64  `json:"set"`
	At     int64  `json:"at"`
	Every  string `json:"every,omitempty"` // "" once, else "day", "week" or "month"
	Day    int    `json:"day,omitempty"`   // of the month, for "month": not every one has a 31st
	Start  bool   `json:"start"`
	Notify bool   `json:"notify"`

	// What was done about it since At, and why it could not be given yet.
	Told    bool   `json:"told,omitempty"`
	Given   bool   `json:"given,omitempty"`
	Tried   int64  `json:"tried,omitempty"`
	Trouble string `json:"trouble,omitempty"`

	Last int64 `json:"last,omitempty"` // when it was done the last time
	Done bool  `json:"done,omitempty"` // and will not be again
}

// reminders is reminders.json.
type reminders struct {
	Last      int        `json:"last"`
	Reminders []Reminder `json:"reminders"`
}

const (
	keepReminders = 30 * 24 * 3600 // those that are done
	retryReminder = 10 * 60
	longReminder  = 4000 // characters
)

// whenLayout is how agents write a time, in Scott's time zone.
const whenLayout = "2006-01-02 15:04"

// remember reads the reminders, has f change them, and writes them.
func (t *Timers) remember(f func(*reminders) error) error {
	t.remembering.Lock()
	defer t.remembering.Unlock()
	file := filepath.Join(t.Reader.Dir, "reminders.json")
	var m reminders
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

// Reminders are all of them: what comes next first, then those that are done,
// the latest first.
func (t *Timers) Reminders() ([]Reminder, error) {
	all := []Reminder{}
	err := t.remember(func(m *reminders) error { all = append(all, m.Reminders...); return errSame })
	slices.SortStableFunc(all, func(a, b Reminder) int {
		switch {
		case a.Done != b.Done && b.Done:
			return -1
		case a.Done != b.Done:
			return 1
		case a.Done:
			return cmp.Compare(b.Last, a.Last)
		}
		return cmp.Compare(a.At, b.At)
	})
	return all, err
}

// put checks a reminder and keeps it: a new one when its ID is 0, else what
// change makes of the one there is.
func (t *Timers) put(id int, change func(*Reminder) error) (Reminder, error) {
	reg, err := t.Reader.registry()
	if err != nil {
		return Reminder{}, err
	}
	now := t.Reader.Now()
	var out Reminder
	err = t.remember(func(m *reminders) error {
		i := slices.IndexFunc(m.Reminders, func(r Reminder) bool { return r.ID == id })
		var was Reminder
		if id == 0 {
			was = Reminder{Set: now.Unix()}
		} else if i < 0 {
			return Refusal(fmt.Sprintf("there is no reminder %d", id))
		} else {
			was = m.Reminders[i]
		}
		r := was
		if err := change(&r); err != nil {
			return err
		}
		r.Text = strings.TrimSpace(r.Text)
		if r.Agent != "" {
			name, ok := find(reg, r.Agent)
			if !ok && (r.Agent != was.Agent || r.Start) {
				return Refusal("there is no agent " + r.Agent)
			} else if ok {
				r.Agent = name
			}
		}
		moved := r.At != was.At || r.Every != was.Every
		switch {
		case r.Text == "":
			return Refusal("no text")
		case len([]rune(r.Text)) > longReminder:
			return Refusal(fmt.Sprintf("too long: at most %d characters", longReminder))
		case !slices.Contains([]string{"", "day", "week", "month"}, r.Every):
			return Refusal("it can come every day, week or month, or once")
		case !r.Start && !r.Notify:
			return Refusal("it has to start the agent or notify " + Owner + ", or both")
		case r.Start && r.Agent == "":
			return Refusal("which agent does it start?")
		case r.At != was.At && r.At <= now.Unix():
			return Refusal("that time is over")
		}
		if moved {
			r.Day = 0
			if r.Every == "month" {
				r.Day = time.Unix(r.At, 0).In(now.Location()).Day()
			}
			r.Told, r.Given, r.Tried, r.Trouble, r.Done = false, false, 0, "", false
			if r.At <= now.Unix() { // it is done, and shall come again now
				r.At = r.next(now)
			}
		}
		if id == 0 {
			m.Last++
			r.ID = m.Last
			m.Reminders = append(m.Reminders, r)
		} else {
			m.Reminders[i] = r
		}
		out = r
		return nil
	})
	return out, err
}

// next is the first time after now that it comes round.
func (r Reminder) next(now time.Time) int64 {
	at := time.Unix(r.At, 0).In(now.Location())
	first := at
	for n := 1; !at.After(now); n++ {
		switch r.Every {
		case "day":
			at = first.AddDate(0, 0, n)
		case "week":
			at = first.AddDate(0, 0, 7*n)
		case "month":
			y, m, _ := first.Date()
			last := time.Date(y, m+time.Month(n)+1, 0, 0, 0, 0, 0, now.Location()).Day()
			at = time.Date(y, m+time.Month(n), min(r.Day, last), first.Hour(), first.Minute(), 0, 0, now.Location())
		default:
			return r.At
		}
	}
	return at.Unix()
}

// PutReminder keeps what Scott wrote in the app: a new one when id is 0. What
// an agent wrote becomes his when he changes the words.
func (t *Timers) PutReminder(id int, w Reminder) error {
	r, err := t.put(id, func(r *Reminder) error {
		if strings.TrimSpace(w.Text) != r.Text {
			r.By = ""
		}
		r.Text, r.Agent, r.At, r.Every, r.Start, r.Notify = w.Text, w.Agent, w.At, w.Every, w.Start, w.Notify
		return nil
	})
	if err == nil {
		t.Log.Info("reminder set by Scott", "reminder", r.ID, "agent", r.Agent, "at", r.At)
	}
	return err
}

// DropReminder deletes one. One that is gone already is fine.
func (t *Timers) DropReminder(id int) error {
	return t.remember(func(m *reminders) error {
		m.Reminders = slices.DeleteFunc(m.Reminders, func(r Reminder) bool { return r.ID == id })
		return nil
	})
}

// Reminding is what an agent asks for: a reminder of its own, a change to one,
// or without anything the whole list. What it leaves out stays as it is.
type Reminding struct {
	Pane   string `json:"pane"` // where it runs, and says who it is
	List   bool   `json:"list"`
	ID     int    `json:"id"`
	Delete bool   `json:"delete"`
	At     string `json:"at"`
	Every  string `json:"every"` // or "once"
	Text   string `json:"text"`
	Start  *bool  `json:"start"`
	Notify *bool  `json:"notify"`
}

// Remind is for agents. The answer is a line for them, or the list.
func (t *Timers) Remind(ctx context.Context, w Reminding) (string, error) {
	if w.List {
		return t.listReminders()
	}
	reg, err := t.Reader.registry()
	if err != nil {
		return "", err
	}
	me, err := t.runsIn(ctx, reg, w.Pane)
	if err != nil {
		return "", err
	}
	mine := func(r Reminder) error {
		if r.By != me {
			return Refusal(fmt.Sprintf("reminder %d is %s's: you can only change your own", r.ID, cmp.Or(r.By, Owner)))
		}
		return nil
	}
	if w.Delete {
		err := t.remember(func(m *reminders) error {
			i := slices.IndexFunc(m.Reminders, func(r Reminder) bool { return r.ID == w.ID })
			if i < 0 {
				return Refusal(fmt.Sprintf("there is no reminder %d", w.ID))
			}
			if err := mine(m.Reminders[i]); err != nil {
				return err
			}
			m.Reminders = slices.Delete(m.Reminders, i, i+1)
			return nil
		})
		return fmt.Sprintf("reminder %d deleted", w.ID), err
	}
	r, err := t.put(w.ID, func(r *Reminder) error {
		if w.ID == 0 {
			if w.At == "" {
				return Refusal("when?")
			}
			r.Agent, r.By, r.Start, r.Notify = me, me, true, true
		} else if err := mine(*r); err != nil {
			return err
		}
		if w.At != "" {
			at, err := time.ParseInLocation(whenLayout, w.At, t.Reader.Now().Location())
			if err != nil {
				return Refusal(`the time has to be like "2027-01-31 09:00"`)
			}
			r.At = at.Unix()
		}
		if w.Every != "" {
			r.Every = strings.TrimSuffix(w.Every, "once")
		}
		r.Text = cmp.Or(strings.TrimSpace(w.Text), r.Text)
		if w.Start != nil {
			r.Start = *w.Start
		}
		if w.Notify != nil {
			r.Notify = *w.Notify
		}
		return nil
	})
	if err != nil {
		return "", err
	}
	t.Log.Info("reminder set", "reminder", r.ID, "agent", me, "at", r.At)
	return t.reminderLine(r), nil
}

func (t *Timers) listReminders() (string, error) {
	all, err := t.Reminders()
	if err != nil {
		return "", err
	}
	if len(all) == 0 {
		return "no reminders", nil
	}
	lines := make([]string, len(all))
	for i, r := range all {
		lines[i] = t.reminderLine(r)
	}
	return strings.Join(lines, "\n"), nil
}

// reminderLine is one for agents to read.
func (t *Timers) reminderLine(r Reminder) string {
	does := []string{}
	if r.Every != "" {
		does = append(does, "every "+r.Every)
	}
	if r.Start {
		does = append(does, "starts "+r.Agent)
	}
	if r.Notify {
		does = append(does, "notifies "+Owner)
	}
	if r.Done {
		does = append(does, "done")
	}
	if r.Trouble != "" {
		does = append(does, "not delivered yet: "+r.Trouble)
	}
	return fmt.Sprintf("%d  %s  (%s; set by %s)  %s", r.ID, time.Unix(r.At, 0).In(t.Reader.Now().Location()).Format("Mon "+whenLayout),
		strings.Join(does, ", "), cmp.Or(r.By, Owner), strings.Join(strings.Fields(r.Text), " "))
}

// remind does what is due.
func (t *Timers) remind(ctx context.Context) error {
	now := t.Reader.Now().Unix()
	var due []Reminder
	err := t.remember(func(m *reminders) error {
		n := len(m.Reminders)
		m.Reminders = slices.DeleteFunc(m.Reminders, func(r Reminder) bool { return r.Done && r.Last < now-keepReminders })
		for _, r := range m.Reminders {
			if !r.Done && r.At <= now && r.Tried <= now-retryReminder {
				due = append(due, r)
			}
		}
		if len(m.Reminders) == n {
			return errSame
		}
		return nil
	})
	if err != nil || len(due) == 0 {
		return err
	}
	reg, err := t.Reader.registry()
	if err != nil {
		return err
	}
	var errs []error
	for _, r := range due {
		if ctx.Err() != nil {
			break // the next Tick does them
		}
		was := r
		errs = append(errs, t.ring(ctx, reg, &r))
		errs = append(errs, t.remember(func(m *reminders) error {
			i := slices.IndexFunc(m.Reminders, func(o Reminder) bool { return o.ID == r.ID })
			if i < 0 || m.Reminders[i].At != was.At || m.Reminders[i].Every != was.Every {
				return errSame // changed meanwhile
			}
			o := &m.Reminders[i]
			o.Told, o.Given, o.Tried, o.Trouble = r.Told, r.Given, r.Tried, r.Trouble
			if (o.Told || !o.Notify) && (o.Given || !o.Start) {
				o.Last, o.Told, o.Given, o.Tried, o.Trouble = now, false, false, 0, ""
				if o.Every == "" {
					o.Done = true
				} else {
					o.At = o.next(t.Reader.Now())
				}
			}
			return nil
		}))
	}
	return errors.Join(errs...)
}

// ring does what is still to do of a reminder, and notes on it what was done.
func (t *Timers) ring(ctx context.Context, reg map[string]entry, r *Reminder) error {
	if _, ok := reg[r.Agent]; !ok && r.Agent != "" && r.Agent != "general" {
		if err := t.tell(ctx, fmt.Sprintf("⏰ Reminder for %s, which is no longer an agent: %s", r.Agent, r.Text)); err != nil {
			r.Tried = t.Reader.Now().Unix()
			return err
		}
		r.Told, r.Given = true, true
		return nil
	}
	var failed error
	if r.Notify && !r.Told {
		text := "⏰ Reminder: " + r.Text
		if r.Agent == "" {
			failed = t.tell(ctx, text)
		} else {
			// Told to its end: what it says is not said again.
			ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), time.Minute)
			failed = t.Say(ctx, r.Agent, text)
			cancel()
		}
		r.Told = failed == nil
	}
	if !r.Start || r.Given {
		if failed != nil {
			r.Tried = t.Reader.Now().Unix()
		}
		return failed
	}
	line, _, err := t.pass(ctx, queued{Name: r.Agent, Text: t.reminderLabel(*r) + r.Text})
	why := ""
	switch {
	case errors.Is(err, ErrNotRun):
		return errors.Join(failed, err) // code-server restarts: again in a minute
	case errors.Is(err, errHeld):
		t.askHeld(ctx, r.Agent, false)
		why = "it asks whether to resume its conversation first"
	case errors.Is(err, errHalf):
		why = "something half-typed is in its input box in tmux"
	case err != nil:
		r.Given = true // perhaps: twice would be worse
		t.tell(ctx, fmt.Sprintf("It is not known whether %s got its reminder (%v). Look there:\n\n%s", r.Agent, err, r.Text))
		return errors.Join(failed, err)
	case arrived(line):
		r.Given = true
		t.Log.Info("reminder delivered", "reminder", r.ID, "agent", r.Agent)
	default:
		why = line
	}
	if why != "" && r.Trouble == "" {
		t.tell(ctx, fmt.Sprintf("%s can't get its reminder yet: %s. I try again every %d minutes.\n\n%s", r.Agent, why, retryReminder/60, r.Text))
	}
	r.Trouble = why
	if why != "" || failed != nil {
		r.Tried = t.Reader.Now().Unix()
	}
	return failed
}

// reminderLabel goes in front of what the agent gets. By the words, it knows
// whether Scott waits to hear of it.
func (t *Timers) reminderLabel(r Reminder) string {
	by := cmp.Or(r.By, Owner)
	if r.By == r.Agent {
		by = "you"
	}
	tell := Owner + " was not told: message them with the notify skill only if they have to know"
	if r.Notify {
		tell = Owner + " was told that it is due: say what came of it with the notify skill"
	}
	return fmt.Sprintf("[Reminder %d, set by %s on %s. %s.] ", r.ID, by, time.Unix(r.Set, 0).In(t.Reader.Now().Location()).Format("2 January 2006"), tell)
}
