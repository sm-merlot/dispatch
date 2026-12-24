package agents

import (
	"context"
	"errors"
	"fmt"
	"regexp"
	"strings"
)

// ErrNoPrompt: the agent shows no question that could be answered.
var ErrNoPrompt = errors.New("it is not on a permission prompt (any more)")

// ErrHalfTyped: with text in its input box, the box has the keys, not the
// question above it.
var ErrHalfTyped = errors.New("something half-typed is in its input box: send or clear that in tmux first")

// NoOption: the question has no such answer. The text is for Scott.
type NoOption string

func (e NoOption) Error() string { return string(e) }

// An agent whose conversation went cold, for hours or by a restart, asks
// before the next message sends all of it to Claude again. That message stays
// unsent in the box until then.
var resumeTitle = regexp.MustCompile(`Resume this conversation\?|This conversation has been inactive for`)

// onResume: only the dialog itself counts, not an agent that talks about it.
func onResume(screen string) bool {
	if ready, _ := inputBox(screen); ready {
		return false
	}
	l := strings.Split(strings.TrimSuffix(screen, "\n"), "\n")
	return resumeTitle.MatchString(strings.Join(l[max(0, len(l)-25):], "\n"))
}

var border = regexp.MustCompile(`^[─━═ ]*$`)

// dialogText is the dialog as text for Scott: from its title down, without
// borders and blank lines.
func dialogText(screen string) string {
	var text []string
	for l := range strings.Lines(screen) {
		if text == nil && !resumeTitle.MatchString(l) {
			continue
		}
		l = strings.Trim(l, " \t\n│╭╮╰╯")
		l = strings.TrimLeft(strings.TrimPrefix(l, "❯"), " ")
		if !border.MatchString(l) {
			text = append(text, l)
		}
	}
	return strings.Join(text[:min(len(text), 15)], "\n")
}

// choice is an option of a question: the key that picks it, and its text.
type choice struct{ key, text string }

var numbered = regexp.MustCompile(`(?m)^ *(?:❯ *)?([0-9])\. (.*?) *$`)

func choices(s string) []choice {
	var c []choice
	for _, m := range numbered.FindAllStringSubmatch(s, -1) {
		c = append(c, choice{m[1], m[2]})
	}
	return c
}

var (
	firstChosen = regexp.MustCompile(`(?m)^ *❯ *1\. `)
	resumes     = regexp.MustCompile(`(?i)^(resume|continue|keep)`)
	startsNew   = regexp.MustCompile(`(?i)new|fresh|clear`)
	always      = regexp.MustCompile(`(?i)^yes, and.*(always|don.t ask)`)
	autoMode    = regexp.MustCompile(`(?i)auto mode`)
	refuses     = regexp.MustCompile(`(?i)^no`)
)

// pick finds the option that Scott's answer means. The options differ per
// tool, so they are told apart by their text.
func pick(screen, answer string) (choice, error) {
	answer = strings.ToLower(strings.TrimSpace(answer))
	find := func(from []choice, ok func(choice) bool) (choice, bool) {
		for _, c := range from {
			if ok(c) {
				return c, true
			}
		}
		return choice{}, false
	}
	if onResume(screen) {
		from := choices(dialogText(screen))
		var c choice
		var ok bool
		switch answer {
		case "yes", "y", "ok", "always":
			c, ok = find(from, func(c choice) bool { return resumes.MatchString(c.text) })
		case "no", "n":
			c, ok = find(from, func(c choice) bool { return startsNew.MatchString(c.text) })
		default:
			c, ok = find(from, func(c choice) bool { return c.key == answer })
		}
		if !ok {
			var all []string
			for _, c := range from {
				all = append(all, c.key+". "+c.text)
			}
			return choice{}, NoOption("not sure which option that is; the dialog offers: " + strings.Join(all, " · ") + ". Answer with its number")
		}
		return c, nil
	}
	// Above it, the conversation can hold numbered lists of its own, or talk
	// about such a question.
	at := strings.LastIndex(screen, "Do you want to")
	if ready, _ := inputBox(screen); ready || at < 0 || !firstChosen.MatchString(screen[at:]) {
		return choice{}, ErrNoPrompt
	}
	from := choices(screen[at:])
	switch answer {
	case "yes", "y", "ok":
		if c, ok := find(from, func(c choice) bool { return c.text == "Yes" }); ok {
			return c, nil
		}
		return from[0], nil
	case "always":
		if c, ok := find(from, func(c choice) bool { return always.MatchString(c.text) && !autoMode.MatchString(c.text) }); ok {
			return c, nil
		}
		return choice{}, NoOption("this prompt has no 'always' option; answer yes or no")
	case "no", "n":
		if c, ok := find(from, func(c choice) bool { return refuses.MatchString(c.text) }); ok {
			return c, nil
		}
		return choice{"Escape", "Escape"}, nil
	}
	return choice{}, NoOption("answer yes, always or no")
}

// Press gives Scott's answer to the question an agent shows, and says which
// option that was. Only his: an agent must never answer for another.
func (t *Timers) Press(ctx context.Context, name, answer string) (string, error) {
	reg, err := t.Reader.registry()
	if err != nil {
		return "", err
	}
	name, ok := find(reg, name)
	if !ok {
		return "", ErrUnknown
	}
	running, err := t.Reader.running(ctx, reg)
	if err != nil {
		return "", err
	}
	c, ok := running[name]
	if !ok {
		return "", ErrClosed
	}
	s, err := t.Pod.Screen(ctx, c.pane)
	if err != nil {
		return "", err
	}
	o, err := pick(s, answer)
	if ready, empty := inputBox(s); errors.Is(err, ErrNoPrompt) && c.Status == "waiting" && ready && !empty {
		return "", ErrHalfTyped
	}
	if err != nil {
		return "", err
	}
	if t.Dry {
		return "", ErrOff
	}
	if err := t.Pod.Key(ctx, c.pane, o.key); err != nil {
		return "", fmt.Errorf("press %s: %w", o.key, err)
	}
	t.Log.Info("question answered by Scott", "agent", name, "key", o.key)
	return o.text, nil
}
