package agents

import (
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"strconv"
	"strings"
)

// text is a value the scripts write as a string or as a number.
type text string

func (t *text) UnmarshalJSON(b []byte) error {
	var v any
	if err := json.Unmarshal(b, &v); err != nil {
		return err
	}
	switch v := v.(type) {
	case nil:
		*t = ""
	case string:
		*t = text(v)
	case float64:
		*t = text(strconv.FormatFloat(v, 'f', -1, 64))
	default:
		return fmt.Errorf("want text or a number, got %s", b)
	}
	return nil
}

// seconds is the value as whole seconds; 0 when it is empty or not a number.
func (t text) seconds() int64 {
	f, _ := strconv.ParseFloat(string(t), 64)
	return int64(f)
}

// entry is an agent in the registry: sessions/<name>/session.json.
type entry struct {
	Pane       string `json:"pane"`
	PID        text   `json:"claude_pid"`
	Config     string `json:"config_dir"`
	Title      string `json:"title"`
	WrapupSent text   `json:"wrapup_sent"`
	Notified   text   `json:"wrapup_notified"` // Scott knows that it did not answer
	Wanted     text   `json:"wrapup_wanted"`   // equal to wrapup_sent: Scott asked for it, and it is still to be typed
	Cleared    text   `json:"pending_state"`   // "1": wrapped up and cleared, its notes go in front of the next message
	ScottAt    text   `json:"scott_at"`        // when Scott last wrote to it
	Role       string `json:"role"`
	Dir        string `json:"cwd"`
	Session    string `json:"session"`
	Closing    string `json:"closing"`     // how its wrap-up ended: it is closed once its turn is over
	ClosingPID text   `json:"closing_pid"` // which Claude said so
}

// line is what topic-map.json keeps per agent, also for ones that left the
// registry: its title, what it said last, and when it closed.
type line struct {
	Title    string   `json:"title"`
	Status   string   `json:"status"`
	StatusAt text     `json:"status_at"`
	Before   string   `json:"status_before"` // what a permission question replaced
	ClosedAt text     `json:"closed_at"`
	Wrapped  *Wrapped `json:"wrapped"`
}

// claude is what a running Claude writes about itself:
// <config>/sessions/<pid>.json. The files of dead ones stay behind.
type claude struct {
	PID             int    `json:"pid"`
	Session         string `json:"sessionId"` // changes on /clear
	ProcStart       text   `json:"procStart"`
	Status          string `json:"status"`
	StatusUpdatedAt int64  `json:"statusUpdatedAt"` // milliseconds
	UpdatedAt       int64  `json:"updatedAt"`
	pane            string // where it runs
}

func (c claude) since() int64 {
	if c.StatusUpdatedAt != 0 {
		return c.StatusUpdatedAt / 1000
	}
	return c.UpdatedAt / 1000
}

// limit is claude-limit/<account>.json: the account's latest usage limit. End
// is there but empty while it is on.
type limit struct {
	Start text   `json:"start"`
	Reset text   `json:"reset"`
	Label string `json:"label"`
	End   *text  `json:"end"`
}

func (l *limit) on() bool { return l != nil && l.End != nil && *l.End == "" }

// overlap is how many seconds of [from, now] the limit covered: they do not
// count as idle.
func (l *limit) overlap(from, now int64) int64 {
	if l == nil || l.End == nil {
		return 0
	}
	end := now
	if *l.End != "" {
		end = min(l.End.seconds(), now)
	}
	return max(0, end-max(l.Start.seconds(), from))
}

// window is one of the plan's usage windows.
type window struct {
	Used     *float64 `json:"used_percentage"`
	ResetsAt float64  `json:"resets_at"`
}

// usage is claude-usage/<account>.json, written by the status line.
type usage struct {
	FiveHour window  `json:"five_hour"`
	SevenDay window  `json:"seven_day"`
	At       float64 `json:"at"`
}

// readJSON reads a file into v. ok is false when there is no such file.
func readJSON(path string, v any) (ok bool, err error) {
	b, err := os.ReadFile(path)
	if errors.Is(err, fs.ErrNotExist) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	if err := json.Unmarshal(b, v); err != nil {
		return false, fmt.Errorf("%s: %w", path, err)
	}
	return true, nil
}

// registry reads every registered agent. It fails when there is no sessions
// folder: the data is somewhere else then, which must not look like there being
// no agents. Nothing here makes that folder, a new installation needs it made.
func (r *Reader) registry() (map[string]entry, error) {
	dir := filepath.Join(r.Dir, "sessions")
	if _, err := os.Stat(dir); err != nil {
		return nil, fmt.Errorf("the agents' data is missing: %w", err)
	}
	files, err := filepath.Glob(filepath.Join(dir, "*", "session.json"))
	if err != nil {
		return nil, err
	}
	reg := map[string]entry{}
	for _, f := range files {
		var e entry
		ok, err := readJSON(f, &e)
		if err != nil {
			return nil, err
		}
		if ok {
			reg[filepath.Base(filepath.Dir(f))] = e
		}
	}
	return reg, nil
}

// account names a config dir the way the status line does: .claude-home is
// "home", .claude is "claude".
func account(config string) string {
	a := strings.TrimPrefix(filepath.Base(config), ".claude-")
	return strings.TrimPrefix(a, ".")
}
