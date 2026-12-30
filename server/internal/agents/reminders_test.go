package agents

import (
	"context"
	"errors"
	"strings"
	"testing"
	"time"
)

func remind(t *testing.T, tm *Timers, w Reminding) string {
	t.Helper()
	line, err := tm.Remind(context.Background(), w)
	if err != nil {
		t.Errorf("%+v: %v", w, err)
	}
	return line
}

// remindAt has the clock of an agent server at a time, and what was said in
// the agents' chats.
func remindAt(t *testing.T, tm *Timers) (at *time.Time, said *[]string) {
	t.Helper()
	clock, heard := tm.Reader.Now(), []string{}
	tm.Reader.Now = func() time.Time { return clock }
	tm.Say = func(_ context.Context, name, s string) error { heard = append(heard, name+": "+s); return nil }
	return &clock, &heard
}

func ring(t *testing.T, tm *Timers) {
	t.Helper()
	if err := tm.remind(context.Background()); err != nil {
		t.Error(err)
	}
}

func in(at time.Time, d time.Duration) string { return at.Add(d).Format(whenLayout) }

func TestReminder(t *testing.T) {
	r := idleAgents(t, map[string]string{"tg/sessions/shut/session.json": `{"name":"shut"}`})
	pod, opened := loginPod(now + 99*24*3600)
	tm, told := timers(r, pod)
	at, said := remindAt(t, tm)
	line := remind(t, tm, Reminding{Pane: "%3", At: in(*at, time.Hour), Text: "Look at\nthe mail rules"})
	if !strings.HasPrefix(line, "1  ") || !strings.HasSuffix(line, "(starts demo, notifies Scott; set by demo)  Look at the mail rules") {
		t.Errorf("%q", line)
	}
	if err := tm.PutReminder(0, Reminder{Text: "Water the plants", Agent: "Shut", At: at.Unix() + 7200, Start: true}); err != nil {
		t.Error(err)
	}
	if err := tm.PutReminder(0, Reminder{Text: "Bins", At: at.Unix() + 7200, Notify: true}); err != nil {
		t.Error(err)
	}
	ring(t, tm)
	if len(*said)+len(*told)+len(*opened)+len(pod.written) != 0 {
		t.Errorf("too early: %q %q %q", *said, *told, pod.written)
	}
	*at = at.Add(time.Hour)
	ring(t, tm)
	ring(t, tm)
	if len(*said) != 1 || (*said)[0] != "demo: ⏰ Reminder: Look at\nthe mail rules" || strings.Count(pod.written["%3"], "[Reminder 1, set by you on ") != 1 ||
		!strings.HasSuffix(pod.written["%3"], "Scott was told that it is due: say what came of it with the notify skill.] Look at the mail rules") {
		t.Errorf("said %q, typed %q", *said, pod.written["%3"])
	}
	*at = at.Add(time.Hour)
	ring(t, tm)
	if len(*said) != 1 || len(*told) != 1 || (*told)[0] != "⏰ Reminder: Bins" {
		t.Errorf("said %q, told %q", *said, *told)
	}
	if len(*opened) != 1 || !strings.Contains((*opened)[0], "shut < [Reminder 2, set by Scott on ") || !strings.Contains((*opened)[0], "Scott was not told: message them") {
		t.Errorf("opened %q", *opened)
	}
	list := strings.Split(remind(t, tm, Reminding{List: true}), "\n")
	if len(list) != 3 || strings.Count(strings.Join(list, ""), "done") != 3 || !strings.HasPrefix(list[2], "1 ") {
		t.Errorf("%q", list)
	}
	*at = at.Add(31 * 24 * time.Hour)
	ring(t, tm)
	if l := remind(t, tm, Reminding{List: true}); l != "no reminders" {
		t.Errorf("old ones are left: %q", l)
	}
}

func TestReminderRefused(t *testing.T) {
	r := idleAgents(t, nil)
	pod, _ := loginPod(now + 9999)
	tm, _ := timers(r, pod)
	at, _ := remindAt(t, tm)
	soon, off := in(*at, time.Hour), false
	remind(t, tm, Reminding{Pane: "%3", At: soon, Text: "Mine"})
	if err := tm.PutReminder(0, Reminder{Text: "Scott's", Agent: "demo", At: at.Unix() + 60, Start: true}); err != nil {
		t.Error(err)
	}
	for _, c := range []struct {
		w    Reminding
		want string
	}{
		{Reminding{Pane: "%99", At: soon, Text: "x"}, "you are not registered"},
		{Reminding{Pane: "%3", Text: "x"}, "when?"},
		{Reminding{Pane: "%3", At: soon}, "no text"},
		{Reminding{Pane: "%3", At: "tomorrow", Text: "x"}, "the time has to be like"},
		{Reminding{Pane: "%3", At: in(*at, -time.Hour), Text: "x"}, "that time is over"},
		{Reminding{Pane: "%3", At: soon, Every: "year", Text: "x"}, "it can come every day"},
		{Reminding{Pane: "%3", At: soon, Text: "x", Start: &off, Notify: &off}, "it has to start the agent or notify Scott"},
		{Reminding{Pane: "%5", ID: 1, Text: "x"}, "reminder 1 is demo's"},
		{Reminding{Pane: "%3", ID: 2, Text: "x"}, "reminder 2 is Scott's"},
		{Reminding{Pane: "%5", ID: 1, Delete: true}, "reminder 1 is demo's"},
		{Reminding{Pane: "%3", ID: 7, Delete: true}, "there is no reminder 7"},
	} {
		var no Refusal
		if _, err := tm.Remind(context.Background(), c.w); !errors.As(err, &no) || !strings.HasPrefix(err.Error(), c.want) {
			t.Errorf("%+v: %v", c.w, err)
		}
	}
	for want, w := range map[string]Reminder{
		"which agent does it start?": {Text: "x", At: at.Unix() + 60, Start: true},
		"there is no agent nobody":   {Text: "x", At: at.Unix() + 60, Start: true, Agent: "nobody"},
	} {
		if err := tm.PutReminder(0, w); err == nil || err.Error() != want {
			t.Errorf("%+v: %v", w, err)
		}
	}
	// Its own it can change, and Scott all of them.
	if l := remind(t, tm, Reminding{Pane: "%3", ID: 1, Every: "week", Start: &off}); !strings.Contains(l, "(every week, notifies Scott; set by demo)  Mine") {
		t.Errorf("%q", l)
	}
	if err := tm.PutReminder(1, Reminder{Text: "His now", Agent: "demo", At: at.Unix() + 3600, Notify: true}); err != nil {
		t.Error(err)
	}
	if _, err := tm.Remind(context.Background(), Reminding{Pane: "%3", ID: 1, Delete: true}); err == nil {
		t.Error("deleted Scott's words")
	}
	if err := tm.DropReminder(1); err != nil {
		t.Error(err)
	}
	if l := remind(t, tm, Reminding{List: true}); strings.Contains(l, "\n") || !strings.HasPrefix(l, "2 ") {
		t.Errorf("%q", l)
	}
}

// What can't be typed is tried again, and Scott is told of it once.
func TestReminderHasToWait(t *testing.T) {
	r := idleAgents(t, nil)
	pod, _ := loginPod(now + 9999)
	tm, told := timers(r, pod)
	at, said := remindAt(t, tm)
	if err := tm.PutReminder(0, Reminder{Text: "Tidy up", Agent: "demo", At: at.Unix() + 60, Every: "day", Start: true, Notify: true}); err != nil {
		t.Fatal(err)
	}
	fine := pod.screens["%3"]
	pod.screens["%3"] = typed
	for range 12 {
		*at = at.Add(2 * time.Minute)
		ring(t, tm)
	}
	if len(*said) != 1 || len(*told) != 1 || !strings.HasPrefix((*told)[0], "demo can't get its reminder yet: something half-typed") || pod.written["%3"] != "" {
		t.Errorf("said %q, told %q, typed %q", *said, *told, pod.written["%3"])
	}
	pod.screens["%3"] = fine
	*at = at.Add(10 * time.Minute)
	ring(t, tm)
	if len(*said) != 1 || !strings.Contains(pod.written["%3"], "Tidy up") {
		t.Errorf("said %q, typed %q", *said, pod.written["%3"])
	}
	if all, err := tm.Reminders(); err != nil || all[0].Done || all[0].Trouble != "" || all[0].At != now+60+24*3600 {
		t.Errorf("%+v, %v", all, err)
	}
}

func TestReminderOfAnAgentThatIsGone(t *testing.T) {
	r := idleAgents(t, nil)
	pod, _ := loginPod(now + 9999)
	tm, told := timers(r, pod)
	at, _ := remindAt(t, tm)
	if err := tm.remember(func(m *reminders) error {
		m.Reminders = []Reminder{{ID: 1, Text: "Tidy up", Agent: "gone", At: at.Unix(), Start: true}}
		return nil
	}); err != nil {
		t.Fatal(err)
	}
	ring(t, tm)
	ring(t, tm)
	if len(*told) != 1 || (*told)[0] != "⏰ Reminder for gone, which is no longer an agent: Tidy up" {
		t.Errorf("told %q", *told)
	}
}

func TestComesRound(t *testing.T) {
	zone, err := time.LoadLocation("Europe/Berlin")
	if err != nil {
		t.Fatal(err)
	}
	for _, c := range []struct{ first, every, now, want string }{
		{"2027-01-11 10:00", "day", "2027-01-11 10:00", "2027-01-12 10:00"},
		{"2027-03-27 10:00", "day", "2027-03-27 10:01", "2027-03-28 10:00"}, // the clocks change
		{"2027-01-11 10:00", "week", "2027-02-01 09:00", "2027-02-01 10:00"},
		{"2027-01-31 10:00", "month", "2027-01-31 10:00", "2027-02-28 10:00"},
		{"2027-02-28 10:00", "month", "2027-02-28 10:00", "2027-03-31 10:00"}, // of the 31st
		{"2027-12-31 10:00", "month", "2027-12-31 10:00", "2028-01-31 10:00"},
	} {
		parse := func(s string) time.Time {
			at, err := time.ParseInLocation(whenLayout, s, zone)
			if err != nil {
				t.Fatal(err)
			}
			return at
		}
		r := Reminder{At: parse(c.first).Unix(), Every: c.every, Day: 31}
		if got := time.Unix(r.next(parse(c.now)), 0).In(zone).Format(whenLayout); got != c.want {
			t.Errorf("every %s from %s, now %s: %s, want %s", c.every, c.first, c.now, got, c.want)
		}
	}
}
