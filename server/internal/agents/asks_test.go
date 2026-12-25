package agents

import (
	"context"
	"errors"
	"maps"
	"strings"
	"testing"
	"time"
)

func TestQuestions(t *testing.T) {
	r, pod := watched(t), &fakePod{screens: screens()}
	tm, _ := timers(r, pod)
	told := make(chan string, 9)
	tm.Say = func(_ context.Context, name, text string) error {
		told <- name + ": " + text
		return errors.New("the chat server is away") // the form is there all the same
	}
	filled := func(id string) Asking {
		return Asking{ID: id, Pane: "%1", Questions: []Question{
			{Text: "Which colour?", Options: []Option{{Label: "Red"}, {Label: "Blue"}}},
			{Text: "Which fruit?", Options: []Option{{Label: "Pear"}}, Many: true},
		}}
	}
	type end struct {
		o   Outcome
		err error
	}
	put := func(ctx context.Context, q Asking) chan end {
		ch := make(chan end, 1)
		go func() {
			o, err := tm.PutQuestions(ctx, q)
			ch <- end{o, err}
		}()
		for range 200 {
			if a := tm.Asked("busy"); a != nil && a.ID == q.ID {
				return ch
			}
			time.Sleep(5 * time.Millisecond)
		}
		t.Fatalf("%s is not shown", q.ID)
		return nil
	}
	ctx := context.Background()

	got := put(ctx, filled("a"))
	if s := <-told; s != "busy: Which colour?\n- Red\n- Blue\n\nWhich fruit?\n- Pear" {
		t.Errorf("told %q", s)
	}
	full := map[string]string{"Which colour?": " Green ", "Which fruit?": "Pear", "Other?": "x"}
	if err := tm.Reply("busy", "b", full); err != ErrNoQuestion {
		t.Errorf("another form: %v", err)
	}
	if err := tm.Reply("demo", "a", full); err != ErrNoQuestion {
		t.Errorf("another agent: %v", err)
	}
	if err := tm.Reply("busy", "a", map[string]string{"Which colour?": "Red", "Which fruit?": " "}); err != ErrUnanswered {
		t.Errorf("half of it: %v", err)
	}
	if err := tm.Reply("busy", "a", full); err != nil {
		t.Error(err)
	}
	if e := <-got; e.err != nil || !maps.Equal(e.o.Answers, map[string]string{"Which colour?": "Green", "Which fruit?": "Pear"}) {
		t.Errorf("answers: %+v", e)
	}
	if err := tm.Reply("busy", "a", full); err != ErrNoQuestion || tm.Asked("busy") != nil {
		t.Errorf("twice: %v", err)
	}

	// A message instead, or stopped.
	got = put(ctx, filled("b"))
	<-told
	tm.callOff("busy")
	if e := <-got; e.err != nil || e.o.Answers != nil {
		t.Errorf("called off: %+v", e)
	}

	// The agent goes on without it. One that was told of already is quiet.
	short, cancel := context.WithCancel(ctx)
	again := filled("c")
	again.Again = true
	got = put(short, again)
	cancel()
	if e := <-got; !errors.Is(e.err, context.Canceled) || tm.Asked("busy") != nil || len(told) != 0 {
		t.Errorf("gone: %+v, told %d", e, len(told))
	}

	// A new form takes the place of one that nobody waits for.
	old := put(ctx, filled("d"))
	got = put(ctx, filled("e"))
	<-old
	if a := tm.Asked("busy"); a == nil || a.ID != "e" {
		t.Errorf("open: %+v", a)
	}
	tm.DropQuestions()
	if e := <-got; !errors.Is(e.err, ErrNotRun) {
		t.Errorf("as the server stops: %+v", e)
	}
	if _, err := tm.PutQuestions(ctx, filled("f")); !errors.Is(err, ErrNotRun) {
		t.Errorf("after that: %v", err)
	}
	stranger := filled("g")
	stranger.Pane = "%77"
	if _, err := tm.PutQuestions(ctx, stranger); err != ErrUnknown {
		t.Errorf("not an agent: %v", err)
	}
	if _, err := tm.PutQuestions(ctx, Asking{ID: "h", Pane: "%1"}); err != ErrNoQuestion || strings.Contains(inWords(filled("a")), "%1") {
		t.Errorf("no questions: %v", err)
	}
}
