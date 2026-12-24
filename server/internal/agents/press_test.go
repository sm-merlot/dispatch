package agents

import (
	"context"
	"errors"
	"strings"
	"testing"
)

const (
	bash = "● Two ways:\n  1. No, that one\n  2. Yes\n" + rule + " Bash command\n   git push\n Do you want to proceed?\n ❯ 1. Yes\n   2. Yes, and don't ask again for git push commands in /data\n   3. No, and tell Claude what to do differently (esc)\n"
	plan = rule + " Do you want to go on?\n ❯ 1. Yes, and use auto mode, always\n   2. Yes, manually approve edits\n   3. Keep planning\n"
	cold = "● Done.\n\n╭────────────────╮\n│ This conversation has been inactive for 9 hours. │\n│ Resuming it will use about 12% of your 5-hour usage limit. │\n│                │\n│ ❯ 1. Resume with the full conversation │\n│   2. Start a new conversation │\n│   3. Don't ask again │\n╰────────────────╯\n"
	talk = "● It asks: Resume this conversation?\n  Do you want to proceed?\n ❯ 1. Yes\n" + rule + "❯ \n" + rule
)

func TestPick(t *testing.T) {
	for _, w := range []struct{ name, screen, answer, key string }{
		{"yes", bash, "Yes", "1"},
		{"always", bash, "always", "2"},
		{"no", bash, "n", "3"},
		{"no plain yes", plan, "ok", "1"},
		{"auto mode is not always", plan, "always", "?"},
		{"nothing says no", plan, "no", "Escape"},
		{"a number", bash, "2", "?"},
		{"something else", bash, "maybe", "?"},
		{"resume", cold, "yes", "1"},
		{"start anew", cold, "no", "2"},
		{"by number", cold, "3", "3"},
		{"no such number", cold, "7", "?"},
		{"at its box", box, "yes", "-"},
		{"only talks about it", talk, "yes", "-"},
		{"trust", trust, "yes", "-"},
		{"nothing", "", "yes", "-"},
	} {
		c, err := pick(w.screen, w.answer)
		var none NoOption
		switch {
		case w.key == "-" && errors.Is(err, ErrNoPrompt), w.key == "?" && errors.As(err, &none), err == nil && c.key == w.key:
		default:
			t.Errorf("%s: %+v, %v; want %s", w.name, c, err, w.key)
		}
	}
	want := "This conversation has been inactive for 9 hours.\nResuming it will use about 12% of your 5-hour usage limit.\n1. Resume with the full conversation\n2. Start a new conversation\n3. Don't ask again"
	if got := dialogText(cold); got != want {
		t.Errorf("dialog: %q", got)
	}
	if _, err := pick(cold, "7"); !strings.Contains(err.Error(), "2. Start a new conversation") {
		t.Error(err)
	}
}

func TestPress(t *testing.T) {
	r, pod := idleAgents(t, nil), &fakePod{screens: screens()}
	tm, _ := timers(r, pod)
	pod.screens["%4"] = bash
	said, err := tm.Press(context.Background(), "dialog", "yes")
	if err != nil || said != "Yes" || strings.Join(pod.keys, ",") != "%4 1" {
		t.Errorf("%q, %v, keys %q", said, err, pod.keys)
	}
	for name, want := range map[string]error{"demo": ErrNoPrompt, "nobody": ErrUnknown} {
		if _, err := tm.Press(context.Background(), name, "yes"); !errors.Is(err, want) {
			t.Errorf("%s: %v", name, err)
		}
	}
	if len(pod.keys) != 1 {
		t.Errorf("keys %q", pod.keys)
	}
}
