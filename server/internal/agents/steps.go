package agents

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"time"
)

// ErrNoStep: it is not among the latest ones, or there never was one.
var ErrNoStep = errors.New("that step is no longer there")

// Step is something an agent did, said or was asked.
type Step struct {
	ID    string `json:"id"`
	Kind  string `json:"kind"` // did, said or asked
	Title string `json:"title"`
	Tool  string `json:"tool,omitempty"`
	At    int64  `json:"at"`
	End   int64  `json:"end,omitempty"`
	// Running: also what goes on behind the turn.
	Running    bool `json:"running,omitempty"`
	Background bool `json:"background,omitempty"`
	Failed     bool `json:"failed,omitempty"`
}

// Sub is a subagent.
type Sub struct {
	ID      string `json:"id"`
	Title   string `json:"title"`
	Kind    string `json:"kind"`
	Running bool   `json:"running,omitempty"`
	At      int64  `json:"at"` // when it last wrote something
}

// Steps is what an agent did lately, the oldest first, and its subagents, the
// newest first.
type Steps struct {
	Steps []Step `json:"steps"`
	Subs  []Sub  `json:"subagents"`
}

// Detail is all of one step.
type Detail struct {
	Title  string `json:"title"`
	Input  string `json:"input,omitempty"`
	Output string `json:"output,omitempty"`
	// Images that came out, or were in what was asked.
	Images []Image `json:"images,omitempty"`
}

// Image is a picture, in base64.
type Image struct {
	Type string `json:"media_type"`
	Data string `json:"data"`
}

const (
	manySteps  = 80
	manySubs   = 20
	tailOfLog  = 8 << 20
	tailForNow = 512 << 10
	longOutput = 20000
	// All images of a step together, in base64.
	manyBytes = 12 << 20
	// A subagent that ended isn't listed for longer than this, in seconds.
	subsStay = 3600
)

var (
	subID   = regexp.MustCompile(`^[A-Za-z0-9_-]+$`)
	started = regexp.MustCompile(`\bwith ID: ([A-Za-z0-9_-]+)`)
	ended   = regexp.MustCompile(`<tool-use-id>([A-Za-z0-9_-]+)</tool-use-id>`)
	secrets = []*regexp.Regexp{
		regexp.MustCompile(`(?s)-----BEGIN [A-Z ]*PRIVATE KEY-----.*?(-----END [A-Z ]*PRIVATE KEY-----|$)`),
		regexp.MustCompile(`\b(sk-[A-Za-z0-9_-]{16,}|gh[pousr]_[A-Za-z0-9]{20,}|github_pat_\w{20,}|xox[a-z]-[\w-]{10,}|AKIA[A-Z0-9]{16}|eyJ[\w-]{10,}\.[\w-]{10,}\.[\w-]*)`),
	}
	// With what comes before it, which stays.
	named = regexp.MustCompile(`(?i)(\bbearer\s+|\bbasic\s+|[\w-]*(?:token|password|passwd|secret|api[_-]?key|private[_-]?key|credential)[\w-]*["']?\s*[:=]\s*["']?)([^\s"',;]{6,})`)
)

// blank takes out what looks like a key or a password. It can miss one, so
// this only goes where Scott's own apps can read it.
func blank(s string) string {
	for _, r := range secrets {
		s = r.ReplaceAllString(s, "•••")
	}
	return named.ReplaceAllString(s, "$1•••")
}

type block struct {
	Type    string          `json:"type"`
	ID      string          `json:"id"`
	Name    string          `json:"name"`
	Text    string          `json:"text"`
	Input   json.RawMessage `json:"input"`
	ToolUse string          `json:"tool_use_id"`
	Content json.RawMessage `json:"content"`
	Failed  bool            `json:"is_error"`
	Source  struct {
		Kind string `json:"type"`
		Image
	} `json:"source"`
}

// images are those in a content, up to a size.
func images(raw json.RawMessage) []Image {
	var list []block
	json.Unmarshal(raw, &list)
	var all []Image
	size := 0
	for _, b := range list {
		if b.Type != "image" || b.Source.Kind != "base64" {
			continue
		}
		if size += len(b.Source.Data); size <= manyBytes {
			all = append(all, b.Source.Image)
		}
	}
	return all
}

// logLine is a line of a transcript, as far as steps need it.
type logLine struct {
	Type    string    `json:"type"`
	UUID    string    `json:"uuid"`
	Meta    bool      `json:"isMeta"`
	At      time.Time `json:"timestamp"`
	Message struct {
		Content json.RawMessage `json:"content"`
	} `json:"message"`
}

// words is the text of a content that is one text or a list of blocks.
func words(raw json.RawMessage) string {
	var s string
	if json.Unmarshal(raw, &s) == nil {
		return s
	}
	var list []block
	json.Unmarshal(raw, &list)
	var all []string
	for _, b := range list {
		if b.Type == "text" {
			all = append(all, b.Text)
		} else if b.Type != "" && b.Type != "thinking" {
			all = append(all, "["+b.Type+"]")
		}
	}
	return strings.Join(all, "\n")
}

// input is what is known of a tool's.
type input struct {
	Description string `json:"description"`
	Command     string `json:"command"`
	File        string `json:"file_path"`
	Pattern     string `json:"pattern"`
	Query       string `json:"query"`
	URL         string `json:"url"`
	Skill       string `json:"skill"`
	Background  bool   `json:"run_in_background"`
	Task        string `json:"task_id"`
}

// did names a step in a few words.
func did(tool string, in input) string {
	// An MCP tool: mcp__server__what_it_does.
	if i := strings.LastIndex(tool, "__"); i >= 0 {
		tool = strings.ReplaceAll(tool[i+2:], "_", " ")
	}
	switch {
	case in.Description != "":
		return in.Description
	case in.Command != "":
		return in.Command
	case in.File != "":
		return tool + " " + filepath.Base(in.File)
	}
	for _, s := range []string{in.Pattern, in.Query, in.URL, in.Skill} {
		if s != "" {
			return tool + ": " + s
		}
	}
	return tool
}

func short(s string, n int) string { return cut(strings.Join(strings.Fields(blank(s)), " "), n) }

// tail reads the last lines of a transcript, about size bytes of them.
func tail(path string, size int64, f func([]byte)) error {
	from := int64(0)
	if i, err := os.Stat(path); err != nil {
		return err
	} else if i.Size() > size {
		from = i.Size() - size
	}
	// Half a line is no JSON, and is left out as such.
	_, err := eachLine(path, from, f)
	return err
}

// stepsIn reads the steps from a transcript. busy: its turn is not over.
func stepsIn(path string, size int64, busy bool) ([]Step, error) {
	var steps []Step
	at := map[string]int{} // by the id of the tool's use
	over := map[string]int64{}
	tasks := map[string]string{} // what runs in the background, by the task's id
	stops := map[string]string{} // the task's id, by the use that stops it
	turn := 0                    // where the turn begins
	err := tail(path, size, func(b []byte) {
		if !bytes.Contains(b, []byte(`"assistant"`)) && !bytes.Contains(b, []byte(`"user"`)) && !bytes.Contains(b, []byte(`<tool-use-id>`)) && !bytes.Contains(b, []byte(`"queued_command"`)) {
			return
		}
		var l logLine
		if json.Unmarshal(b, &l) != nil || l.At.IsZero() {
			return
		}
		when := l.At.Unix()
		var list []block
		json.Unmarshal(l.Message.Content, &list)
		switch l.Type {
		case "assistant":
			for _, c := range list {
				switch {
				case c.Type == "text" && strings.TrimSpace(c.Text) != "":
					steps = append(steps, Step{ID: l.UUID, Kind: "said", Title: short(c.Text, 300), At: when, End: when})
				case c.Type == "tool_use":
					var in input
					json.Unmarshal(c.Input, &in)
					at[c.ID] = len(steps)
					if c.Name == "TaskStop" {
						stops[c.ID] = in.Task
					}
					steps = append(steps, Step{ID: c.ID, Kind: "did", Title: short(did(c.Name, in), 200), Tool: c.Name, At: when, Background: in.Background})
				}
			}
		case "user":
			for _, c := range list {
				if i, ok := at[c.ToolUse]; ok && c.Type == "tool_result" {
					steps[i].Failed = c.Failed
					if !steps[i].Background || c.Failed {
						steps[i].End = when
					}
					if steps[i].Background {
						if m := started.FindStringSubmatch(words(c.Content)); m != nil {
							tasks[m[1]] = c.ToolUse
						}
					}
					// No message tells of the end of what was stopped.
					if use, ok := tasks[stops[c.ToolUse]]; ok && !c.Failed {
						over[use] = when
					}
				}
			}
		}
		if s := prompt(b); s != "" {
			// Not one that came in the middle of a turn.
			if l.Type == "user" {
				turn = len(steps)
			}
			steps = append(steps, Step{ID: l.UUID, Kind: "asked", Title: short(s, 300), At: when, End: when})
		}
		// How something in the background ended comes as a message. The output
		// of a tool may only quote one.
		if l.Type != "assistant" && !bytes.Contains(b, []byte(`"tool_result"`)) {
			for _, m := range ended.FindAllSubmatch(b, -1) {
				over[string(m[1])] = when
			}
		}
	})
	for i := range steps {
		s := &steps[i]
		if t, ok := over[s.ID]; ok && s.End == 0 {
			s.End = t
		}
		// One without an end from an earlier turn was cut off.
		s.Running = s.End == 0 && (s.Background || busy && i >= turn)
	}
	return steps, err
}

// subs are the subagents of a conversation.
func (r *Reader) subs(session string) []Sub {
	files, _ := filepath.Glob(filepath.Join(session, "subagents", "agent-*.meta.json"))
	all := []Sub{}
	for _, f := range files {
		var m struct {
			Type        string `json:"agentType"`
			Description string `json:"description"`
			Finished    bool   `json:"finished"`
		}
		if ok, err := readJSON(f, &m); err != nil || !ok {
			continue
		}
		base := strings.TrimSuffix(f, ".meta.json")
		i, err := os.Stat(base + ".jsonl")
		if err != nil {
			continue
		}
		at := i.ModTime().Unix()
		all = append(all, Sub{
			ID: strings.TrimPrefix(filepath.Base(base), "agent-"), Title: short(m.Description, 200), Kind: m.Type, At: at,
			// One that was killed never says that it finished.
			Running: !m.Finished && r.Now().Unix()-at < 3600,
		})
	}
	slices.SortStableFunc(all, func(a, b Sub) int { return int(b.At - a.At) })
	return all[:min(len(all), manySubs)]
}

// transcript is where the conversation of a running agent is written, without
// its ending; "" before anything is.
func (r *Reader) transcript(e entry, c claude) string {
	if c.Session == "" {
		return ""
	}
	files, _ := filepath.Glob(filepath.Join(r.config(e), "projects", "*", c.Session+".jsonl"))
	if len(files) == 0 {
		return ""
	}
	return strings.TrimSuffix(files[0], ".jsonl")
}

// conversation finds the transcript of an agent, or of its subagent sub.
func (r *Reader) conversation(ctx context.Context, name, sub string) (path string, c claude, err error) {
	reg, err := r.registry()
	if err != nil {
		return "", c, err
	}
	name, ok := find(reg, name)
	if !ok {
		return "", c, ErrUnknown
	}
	running, err := r.running(ctx, reg)
	if err != nil {
		return "", c, err
	}
	if c, ok = running[name]; !ok {
		return "", c, ErrClosed
	}
	path = r.transcript(reg[name], c)
	if sub != "" {
		if !subID.MatchString(sub) || path == "" {
			return "", c, ErrNoStep
		}
		path = filepath.Join(path, "subagents", "agent-"+sub)
	}
	return path, c, nil
}

func (c claude) busy() bool { return c.Status != "idle" && c.Status != "shell" }

// Steps gives what an agent did lately; with sub, what that subagent did.
func (r *Reader) Steps(ctx context.Context, name, sub string) (Steps, error) {
	out := Steps{Steps: []Step{}, Subs: []Sub{}}
	path, c, err := r.conversation(ctx, name, sub)
	if err != nil || path == "" {
		return out, err
	}
	busy := c.busy()
	if sub == "" {
		out.Subs = slices.DeleteFunc(r.subs(path), func(s Sub) bool { return !s.Running && r.Now().Unix()-s.At > subsStay })
	} else {
		busy = slices.ContainsFunc(r.subs(filepath.Dir(filepath.Dir(path))), func(s Sub) bool { return s.ID == sub && s.Running })
	}
	steps, err := stepsIn(path+".jsonl", tailOfLog, busy)
	if errors.Is(err, os.ErrNotExist) {
		return out, ErrNoStep
	}
	// What still runs is never left out.
	early := steps[:max(0, len(steps)-manySteps)]
	for _, s := range early {
		if s.Running {
			out.Steps = append(out.Steps, s)
		}
	}
	out.Steps = append(out.Steps, steps[len(early):]...)
	return out, err
}

// Step gives all of one step, without what looks like a key.
func (r *Reader) Step(ctx context.Context, name, sub, id string) (Detail, error) {
	path, _, err := r.conversation(ctx, name, sub)
	if err != nil {
		return Detail{}, err
	}
	if path == "" || id == "" {
		return Detail{}, ErrNoStep
	}
	var d Detail
	err = tail(path+".jsonl", tailOfLog, func(b []byte) {
		if !bytes.Contains(b, []byte(id)) {
			return
		}
		var l logLine
		if json.Unmarshal(b, &l) != nil || l.Type != "assistant" && l.Type != "user" {
			return
		}
		if l.UUID == id {
			d.Title, d.Output, d.Images = " ", words(l.Message.Content), images(l.Message.Content)
			return
		}
		var list []block
		json.Unmarshal(l.Message.Content, &list)
		for _, c := range list {
			switch {
			case c.Type == "tool_use" && c.ID == id:
				var in input
				json.Unmarshal(c.Input, &in)
				d.Title, d.Input = short(did(c.Name, in), 200), in.Command
				if d.Input == "" {
					var nice bytes.Buffer
					json.Indent(&nice, c.Input, "", "  ")
					d.Input = nice.String()
				}
			case c.Type == "tool_result" && c.ToolUse == id:
				d.Output, d.Images = words(c.Content), images(c.Content)
			}
		}
	})
	if errors.Is(err, os.ErrNotExist) || err == nil && d.Title == "" {
		return Detail{}, ErrNoStep
	}
	d.Title = strings.TrimSpace(d.Title)
	d.Input, d.Output = end(blank(d.Input)), end(blank(d.Output))
	return d, err
}

// end keeps the last part of a long text: how it went is there.
func end(s string) string {
	r := []rune(s)
	if len(r) <= longOutput {
		return s
	}
	return "…" + string(r[len(r)-longOutput:])
}

// doing is what a working agent does now, and how many subagents run for it.
func (r *Reader) doing(e entry, c claude) (string, int) {
	path := r.transcript(e, c)
	if path == "" {
		return "", 0
	}
	helpers := 0
	for _, s := range r.subs(path) {
		if s.Running {
			helpers++
		}
	}
	// Not worth failing for: the board is there without it.
	steps, _ := stepsIn(path+".jsonl", tailForNow, true)
	for _, s := range slices.Backward(steps) {
		switch {
		case s.Running && !s.Background, s.Kind == "did" && !s.Background && s.End != 0:
			return cut(s.Title, 120), helpers
		}
	}
	return "", helpers
}

// ErrNotWorking: there is nothing to stop.
var ErrNotWorking = errors.New("it isn't working on anything")

// Halt stops what an agent does, as Escape does in its window. What it started
// in the background goes on. Only for Scott.
func (t *Timers) Halt(ctx context.Context, name string) error {
	_, c, err := t.Reader.conversation(ctx, name, "")
	if err != nil {
		return err
	}
	if !c.busy() || c.Status == "" {
		return ErrNotWorking
	}
	if err := t.Pod.Key(ctx, c.pane, "Escape"); err != nil {
		return err
	}
	t.callOff(name)
	t.Log.Info("stopped by Scott", "agent", name)
	return nil
}
