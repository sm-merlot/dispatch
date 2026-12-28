// Package agents reads the state of Scott's Claude agents: which exist, which
// run, and what they are doing.
package agents

import (
	"cmp"
	"context"
	"fmt"
	"math"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"
)

// Owner is what the agents call whoever they work for. The comments here say
// Scott.
var Owner = "Scott"

// The states of an agent.
const (
	Working    = "working"
	Idle       = "idle"
	Background = "background" // the turn is over, background work still runs
	Closed     = "closed"
)

// Agent is one line of the board.
type Agent struct {
	Name   string `json:"name"`
	Title  string `json:"title"`
	State  string `json:"state"`
	Idle   string `json:"idle"`   // "5m": how long idle or closed
	Status string `json:"status"` // what it said last
	// Doing is what it does now, while it works; Helpers how many subagents run.
	Doing   string `json:"doing,omitempty"`
	Helpers int    `json:"helpers,omitempty"`
	// Asking is the form it waits for Scott to fill in.
	Asking *Asking `json:"asking,omitempty"`
	// Epoch seconds, or null.
	Since      *int64 `json:"since"`       // when it went into its state
	WrapupAt   *int64 `json:"wrapup_at"`   // when it will be asked to wrap up
	WrapupSent *int64 `json:"wrapup_sent"` // when it was asked
	// Wrapped is what it said at the end of its last wrap-up.
	Wrapped *Wrapped `json:"wrapped,omitempty"`
}

// Wrapped is how a wrap-up ended. Outcome is waiting, done or busy.
type Wrapped struct {
	At      int64  `json:"at"`
	Outcome string `json:"outcome"`
	Note    string `json:"note"`
}

// Board is every agent and the Claude plan's usage.
type Board struct {
	Agents []Agent `json:"sessions"`
	Usage  string  `json:"usage"`
	// Version is the server's, for the app's settings.
	Version string `json:"version,omitempty"`
}

// Terminal is where the agents run.
type Terminal interface {
	Panes(ctx context.Context) ([]Pane, error)
	Procs(ctx context.Context) (map[int]Proc, error)
}

// Reader reads the board.
type Reader struct {
	Dir      string // /data/workspace/.agents
	Config   string // config dir of agents that name none
	Terminal Terminal
	Now      func() time.Time

	prompted sync.Map // session ids known to hold a prompt
}

// Read reads everything afresh. It fails when tmux cannot be reached: that
// must not look like every agent having closed.
func (r *Reader) Read(ctx context.Context) (Board, error) {
	reg, err := r.registry()
	if err != nil {
		return Board{}, err
	}
	lines := map[string]line{}
	if _, err := readJSON(filepath.Join(r.Dir, "topic-map.json"), &lines); err != nil {
		return Board{}, err
	}
	running, err := r.running(ctx, reg)
	if err != nil {
		return Board{}, err
	}

	names := map[string]bool{}
	for n := range reg {
		names[n] = true
	}
	for n := range lines {
		names[n] = true
	}
	now := r.Now().Unix()
	b := Board{Agents: []Agent{}}
	for n := range names {
		e, l := reg[n], lines[n]
		status, _, _ := strings.Cut(l.Status, "\n")
		a := Agent{Name: n, Title: cmp.Or(e.Title, l.Title, titleCase(n)), State: Closed, Status: cut(status, 120), Wrapped: l.Wrapped}
		c, ok := running[n]
		if !ok {
			if at := l.ClosedAt.seconds(); at > 0 {
				a.Since, a.Idle = &at, ago(now-at)
			}
			b.Agents = append(b.Agents, a)
			continue
		}
		since := c.since()
		if since > 0 {
			a.Since = &since
		}
		switch c.Status {
		case "idle":
			a.State = Idle
		case "shell":
			a.State = Background
		default: // also a state that is not known (yet)
			a.State = Working
			a.Doing, a.Helpers = r.doing(e, c)
		}
		if a.State != Working {
			a.Idle = ago(now - cmp.Or(since, now))
		}
		if at := e.WrapupSent.seconds(); at > 0 {
			a.WrapupSent = &at
		}
		if a.State == Idle && since > 0 && a.WrapupSent == nil && !e.closing() && r.hasWork(n, e, c) {
			if lim := r.limit(account(r.config(e))); !lim.on() {
				at := since + idleMinutes*60 + lim.overlap(since, now)
				a.WrapupAt = &at
			}
		}
		b.Agents = append(b.Agents, a)
	}
	slices.SortFunc(b.Agents, func(a, b Agent) int {
		return cmp.Or(closed(a)-closed(b), strings.Compare(a.Name, b.Name))
	})
	b.Usage, err = r.usage(now)
	return b, err
}

func closed(a Agent) int {
	if a.State == Closed {
		return 1
	}
	return 0
}

// idleMinutes is how long an agent is idle before it is asked to wrap up.
const idleMinutes = 45

func (r *Reader) config(e entry) string { return cmp.Or(e.Config, r.Config) }

// limit is the account's latest usage limit, or nil, also when the file can't be
// read. Good enough to show, not to act on.
func (r *Reader) limit(account string) *limit {
	l, _ := r.readLimit(account)
	return l
}

func (r *Reader) readLimit(account string) (*limit, error) {
	var l limit
	if ok, err := readJSON(filepath.Join(r.Dir, "claude-limit", account+".json"), &l); err != nil || !ok {
		return nil, err
	}
	return &l, nil
}

// running finds the live Claude of each agent: the registered one, in the
// registered pane, or else the one in the window with the agent's name.
//
// A Claude counts when it is the pane's program or a direct child of it, so
// one that an agent starts for itself is never taken for the agent. It counts
// without a state file too: it writes none before its folder is trusted, and
// taken for closed, it would be started a second time.
func (r *Reader) running(ctx context.Context, reg map[string]entry) (map[string]claude, error) {
	panes, err := r.Terminal.Panes(ctx)
	if err != nil {
		return nil, err
	}
	procs, err := r.Terminal.Procs(ctx)
	if err != nil {
		return nil, err
	}
	live := map[int]claude{}    // by process id
	children := map[int][]int{} // parent -> live Claudes
	for pid, p := range procs {
		if p.Name == "claude" {
			live[pid] = claude{PID: pid}
			children[p.Parent] = append(children[p.Parent], pid)
		}
	}
	configs := map[string]bool{r.Config: true}
	for _, e := range reg {
		configs[r.config(e)] = true
	}
	for c := range configs {
		for pid := range live {
			var s claude
			// The files of dead ones stay behind, and ids are used again: only
			// the start time tells. Half a file, as Claude writes it all the
			// time, leaves the state unknown until the next read.
			f := filepath.Join(c, "sessions", strconv.Itoa(pid)+".json")
			if ok, err := readJSON(f, &s); err == nil && ok && s.PID == pid && string(s.ProcStart) == procs[pid].Start {
				live[pid] = s
			}
		}
	}
	in := func(p Pane) (claude, bool) {
		if c, ok := live[p.PID]; ok {
			return c, true
		}
		if kids := children[p.PID]; len(kids) > 0 {
			return live[slices.Min(kids)], true
		}
		return claude{}, false
	}
	found := map[string]claude{}
	for n, e := range reg {
		for _, p := range panes {
			if p.ID != e.Pane {
				continue
			}
			if c, ok := in(p); ok && (e.PID == "" || string(e.PID) == strconv.Itoa(c.PID)) {
				c.pane = p.ID
				found[n] = c
			}
		}
		if _, ok := found[n]; ok {
			continue
		}
		for _, p := range panes {
			if p.Window == n {
				if c, ok := in(p); ok {
					c.pane = p.ID
					found[n] = c
				}
				break
			}
		}
	}
	return found, nil
}

// Used is how much of a usage window of the Claude plan is used.
type Used struct {
	Account, Window string
	Ratio           float64 // 0 to 1
}

// oldUsage is the age in seconds from which usage is not current any more.
const oldUsage = 900

// Used leaves out accounts whose usage is not current.
func (r *Reader) Used() []Used {
	files, _ := filepath.Glob(filepath.Join(r.Dir, "claude-usage", "*.json"))
	now := r.Now().Unix()
	var out []Used
	for _, f := range files {
		var u usage
		if ok, err := readJSON(f, &u); err != nil || !ok || now-int64(u.At) > oldUsage {
			continue
		}
		for _, w := range []struct {
			window
			name string
		}{{u.FiveHour, "five_hour"}, {u.SevenDay, "seven_day"}} {
			if w.Used == nil {
				continue
			}
			ratio := *w.Used / 100
			if reset := int64(w.ResetsAt); reset > 0 && reset <= now {
				ratio = 0 // a new window, not used yet
			}
			out = append(out, Used{strings.TrimSuffix(filepath.Base(f), ".json"), w.name, ratio})
		}
	}
	return out
}

// usage is the Claude plan's usage, a line per account.
func (r *Reader) usage(now int64) (string, error) {
	files, err := filepath.Glob(filepath.Join(r.Dir, "claude-usage", "*.json"))
	if err != nil {
		return "", err
	}
	var out []string
	for _, f := range files {
		var u usage
		if ok, err := readJSON(f, &u); err != nil || !ok {
			continue // being written: the next read has it
		}
		acct := strings.TrimSuffix(filepath.Base(f), ".json")
		l := "🤖 Claude"
		if len(files) > 1 {
			l += " (" + acct + ")"
		}
		l += ":"
		var parts []string
		for _, w := range []struct {
			window
			label string
		}{{u.FiveHour, "5h"}, {u.SevenDay, "7d"}} {
			if w.Used == nil {
				continue
			}
			p, reset := fmt.Sprintf(" %s %d%%", w.label, int(math.Floor(*w.Used))), int64(w.ResetsAt)
			switch {
			case reset > now:
				p += " (resets " + until(reset-now) + ")"
			case reset > 0:
				p = " " + w.label + " 0%"
			}
			parts = append(parts, p)
		}
		l += strings.Join(parts, " ·")
		if old := now - int64(u.At); old > oldUsage {
			l += " as of " + ago(old) + " ago"
		}
		if lim := r.limit(acct); lim.on() {
			l += " · ⏸ limit until " + clock(lim.Reset.seconds(), r.Now())
		}
		out = append(out, l)
	}
	return strings.Join(out, "\n"), nil
}

// clock is "20:00" today, "Wed 15:00" on another day.
func clock(at int64, now time.Time) string {
	t := time.Unix(at, 0).In(now.Location())
	if t.YearDay() == now.YearDay() && t.Year() == now.Year() {
		return t.Format("15:04")
	}
	return t.Format("Mon 15:04")
}

// ago is "5m", "3h" or "2d".
func ago(s int64) string {
	switch {
	case s < 3600:
		return fmt.Sprintf("%dm", s/60)
	case s < 2*86400:
		return fmt.Sprintf("%dh", s/3600)
	}
	return fmt.Sprintf("%dd", s/86400)
}

// until is "5m", "2h10m" or "3d4h".
func until(s int64) string {
	switch {
	case s >= 86400:
		return fmt.Sprintf("%dd%dh", s/86400, s%86400/3600)
	case s >= 3600:
		return fmt.Sprintf("%dh%dm", s/3600, s%3600/60)
	}
	return fmt.Sprintf("%dm", s/60)
}

// titleCase is "Get Chops" for get-chops.
func titleCase(name string) string {
	words := strings.FieldsFunc(name, func(c rune) bool { return c == '-' || c == '_' || c == ' ' })
	for i, w := range words {
		words[i] = strings.ToUpper(w[:1]) + w[1:]
	}
	return strings.Join(words, " ")
}

// cut is the first n characters of s.
func cut(s string, n int) string {
	if r := []rune(s); len(r) > n {
		return string(r[:n])
	}
	return s
}
