package agents

import (
	"context"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestListLineTitle(t *testing.T) {
	ctx := context.Background()
	r := idleAgents(t, map[string]string{
		"tg/sessions/shut/session.json": `{"name":"shut","cwd":"/x/shut"}`,
		"tg/sessions/shut/state.md":     "notes",
		"tg/topic-map.json":             `{"demo":{"status":"Before","thread":7},"left":{"title":"Left"},"shut":{"closed_at":"1799990000"}}`,
	})
	tm, _ := timers(r, &fakePod{screens: screens()})
	out, err := tm.List(ctx)
	if err != nil || !strings.Contains(out, "\nshut ") || !strings.HasSuffix(out, "state.md  /x/shut") || strings.Contains(out, "left") ||
		!strings.HasPrefix(out, "busy                   running  working") {
		t.Errorf("%v\n%s", err, out)
	}
	status := func(want, before string) {
		t.Helper()
		b, _ := os.ReadFile(filepath.Join(r.Dir, "topic-map.json"))
		if s := string(b); !strings.Contains(s, `"status":"`+want+`"`) || !strings.Contains(s, `"status_before":"`+before+`"`) || !strings.Contains(s, `"thread":7`) {
			t.Errorf("want %q after %q: %s", want, before, s)
		}
	}
	for _, text := range []string{promptLine, promptLine} { // two in a row keep the first line
		if _, err := tm.SetLine(ctx, Note{Name: "Demo", Text: text}); err != nil {
			t.Fatal(err)
		}
		status(promptLine, "Before")
	}
	reg, _ := r.registry()
	if _, err := tm.SetLine(ctx, Note{Pane: reg["demo"].Pane, Text: "Mine"}); err != nil {
		t.Fatal(err)
	}
	status("Mine", "Before")
	if s, err := tm.SetTitle(ctx, Note{Name: "shut", Text: "Shut it"}); err != nil || s != "shut: Shut it" || field(t, r, "shut", "title") != "Shut it" {
		t.Errorf("%q, %v", s, err)
	}
	var no Refusal
	for n, want := range map[Note]error{{Name: "left", Text: "x"}: ErrUnknown, {Pane: "%99", Text: "x"}: nil, {Text: "x"}: nil, {Name: "demo", Text: " "}: nil} {
		if _, err := tm.SetLine(ctx, n); want != nil && err != want || want == nil && !errors.As(err, &no) {
			t.Errorf("%+v: %v", n, err)
		}
	}
}
