package agents

import (
	"bufio"
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"time"
)

// eachLine reads the whole lines of a file from an offset on, and gives where
// the last one ended: Claude may be writing the next.
func eachLine(path string, from int64, f func([]byte)) (int64, error) {
	file, err := os.Open(path)
	if err != nil {
		return from, err
	}
	defer file.Close()
	if _, err := file.Seek(from, io.SeekStart); err != nil {
		return from, err
	}
	r := bufio.NewReaderSize(file, 1<<16)
	for {
		l, err := r.ReadBytes('\n')
		if errors.Is(err, io.EOF) {
			return from, nil
		}
		if err != nil {
			return from, err
		}
		from += int64(len(l))
		f(l)
	}
}

const wrapupMark = "[Wrap-up from session.sh"

// prompt is the text a person or another agent wrote, in a transcript's line;
// "" for everything else, Claude's own turns and commands like /clear too.
func prompt(line []byte) string {
	s := entered(line)
	if strings.HasPrefix(s, "<command-name>") || strings.HasPrefix(s, "<local-command-") {
		return ""
	}
	return s
}

// entered is prompt with the commands.
func entered(line []byte) string {
	if !bytes.Contains(line, []byte(`"user"`)) && !bytes.Contains(line, []byte(`"queued_command"`)) {
		return ""
	}
	type origin struct {
		Kind string `json:"kind"`
	}
	var l struct {
		Type    string  `json:"type"`
		Meta    bool    `json:"isMeta"`
		Origin  *origin `json:"origin"`
		Message struct {
			Content any `json:"content"`
		} `json:"message"`
		Attachment struct {
			Type   string `json:"type"`
			Origin origin `json:"origin"`
			Prompt any    `json:"prompt"`
		} `json:"attachment"`
	}
	if json.Unmarshal(line, &l) != nil {
		return ""
	}
	var s string
	switch {
	case l.Type == "attachment" && l.Attachment.Type == "queued_command" && l.Attachment.Origin.Kind == "human":
		s, _ = l.Attachment.Prompt.(string)
	case l.Type == "user" && !l.Meta && (l.Origin == nil || l.Origin.Kind == "human"):
		s, _ = l.Message.Content.(string)
	}
	return s
}

// writtenAt is the second a transcript's line is from, 0 when it has none.
func writtenAt(line []byte) int64 {
	var l struct {
		At time.Time `json:"timestamp"`
	}
	if json.Unmarshal(line, &l) != nil || l.At.IsZero() {
		return 0
	}
	return l.At.Unix()
}

// hasWork tells whether there is anything to wrap up. general's window stays
// after a wrap-up, with an empty conversation: it must not be asked again
// until someone has written to it. The others close, so they always have.
func (r *Reader) hasWork(name string, e entry, c claude) bool {
	if name != "general" && e.Role != "general" {
		return true
	}
	if _, ok := r.prompted.Load(c.Session); ok {
		return true
	}
	projects := filepath.Join(r.config(e), "projects")
	if _, err := os.Stat(projects); err != nil {
		return true // cannot tell
	}
	files, _ := filepath.Glob(filepath.Join(projects, "*", c.Session+".jsonl"))
	if c.Session == "" || len(files) == 0 {
		return false // nothing written to it yet
	}
	found := false
	if _, err := eachLine(files[0], 0, func(l []byte) {
		if !found {
			p := prompt(l)
			found = p != "" && !strings.Contains(p, wrapupMark)
		}
	}); err != nil {
		return true
	}
	if found {
		r.prompted.Store(c.Session, true)
	}
	return found
}

// scanner follows the transcripts of one config dir for usage limits.
type scanner struct {
	read map[string]int64 // how far each file was read

	hit      time.Time // the newest limit message
	text     string
	answered time.Time // the newest answer, or word of a reset
}

var limitText = regexp.MustCompile(`hit your .*limit|^Usage limit reached`)

// scan reads what was added since the last time.
func (s *scanner) scan(config string, now time.Time) error {
	if s.read == nil {
		s.read = map[string]int64{}
	}
	root := filepath.Join(config, "projects")
	return filepath.WalkDir(root, func(path string, d fs.DirEntry, err error) error {
		if errors.Is(err, fs.ErrNotExist) && path != root {
			return nil // removed meanwhile
		}
		if err != nil || d.IsDir() || !strings.HasSuffix(path, ".jsonl") {
			return err
		}
		i, err := d.Info()
		if err != nil {
			return nil
		}
		from := s.read[path]
		if now.Sub(i.ModTime()) > 8*24*time.Hour || i.Size() == from {
			return nil
		}
		if i.Size() < from {
			from = 0
		}
		s.read[path], err = eachLine(path, from, s.line)
		if errors.Is(err, fs.ErrNotExist) {
			return nil
		}
		return err
	})
}

func (s *scanner) line(b []byte) {
	if !bytes.Contains(b, []byte(`"assistant"`)) && !bytes.Contains(b, []byte("Usage limit re")) {
		return
	}
	var l struct {
		Type    string    `json:"type"`
		At      time.Time `json:"timestamp"`
		Failed  bool      `json:"isApiErrorMessage"`
		Content any       `json:"content"`
		Message struct {
			Content json.RawMessage `json:"content"`
		} `json:"message"`
	}
	if json.Unmarshal(b, &l) != nil || l.At.IsZero() {
		return
	}
	text := ""
	switch {
	case l.Type == "assistant" && l.Failed:
		var parts []struct {
			Text string `json:"text"`
		}
		if json.Unmarshal(l.Message.Content, &parts) == nil && len(parts) > 0 {
			text = parts[0].Text
		}
	case l.Type == "system":
		text, _ = l.Content.(string)
	}
	switch {
	case l.Type == "assistant" && !l.Failed, strings.HasPrefix(text, "Usage limit reset"):
		if l.At.After(s.answered) {
			s.answered = l.At
		}
	case limitText.MatchString(text) && l.At.After(s.hit):
		s.hit, s.text = l.At, text
	}
}

// limit is the usage limit that is on by the transcripts, or nil.
func (s *scanner) limit(now time.Time) *found {
	if s.hit.IsZero() {
		return nil
	}
	f := &found{start: s.hit.Unix(), reset: resetTime(s.text, s.hit.In(now.Location())).Unix(), label: "usage limit"}
	if m := limitName.FindStringSubmatch(s.text); m != nil {
		f.label = m[1]
	}
	if f.reset <= now.Unix() || s.answered.After(s.hit) {
		return nil
	}
	return f
}

// found is a usage limit that is on.
type found struct {
	start, reset int64
	label        string // "5-hour limit"
}

var (
	limitName = regexp.MustCompile(`hit your (.*limit)`)
	resetsIn  = regexp.MustCompile(`resets (.*) \(([^)]*)\) *$`)
	resetsAt  = regexp.MustCompile(`automatically at (.*)$`)
)

// resetTime reads "resets 8pm (Europe/Paris)", "resets Dec 9, 3pm
// (Europe/Paris)" and "continue automatically at 8pm" in a message written at
// that time. Five hours when it cannot be read.
func resetTime(text string, at time.Time) time.Time {
	when := ""
	if m := resetsIn.FindStringSubmatch(text); m != nil {
		when = m[1]
		if z, err := time.LoadLocation(m[2]); err == nil {
			at = at.In(z)
		}
	} else if m := resetsAt.FindStringSubmatch(text); m != nil {
		when = m[1]
	}
	when = strings.NewReplacer(",", "", " am", "am", " pm", "pm").Replace(strings.ToLower(strings.TrimSpace(when)))
	for _, clock := range []string{"3pm", "3:04pm", "15:04"} {
		if t, err := time.Parse(clock, when); err == nil {
			r := time.Date(at.Year(), at.Month(), at.Day(), t.Hour(), t.Minute(), 0, 0, at.Location())
			if !r.After(at) {
				r = time.Date(at.Year(), at.Month(), at.Day()+1, t.Hour(), t.Minute(), 0, 0, at.Location())
			}
			return r
		}
		if t, err := time.Parse("Jan 2 "+clock, when); err == nil {
			r := time.Date(at.Year(), t.Month(), t.Day(), t.Hour(), t.Minute(), 0, 0, at.Location())
			if !r.After(at) { // over the new year
				r = r.AddDate(1, 0, 0)
			}
			if r.Sub(at) < 30*24*time.Hour {
				return r
			}
		}
	}
	return at.Add(5 * time.Hour)
}
