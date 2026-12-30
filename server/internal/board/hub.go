package board

import (
	"context"
	"log/slog"
	"reflect"
	"slices"
	"strings"
	"sync"
	"time"

	"github.com/sm-merlot/dispatch/server/internal/projects"
)

// Hub polls the sources and hands each change to the connected apps. With no
// app connected it polls slowly: reading the board costs code-server about
// three quarters of a CPU second.
type Hub struct {
	Sessions SessionReader
	Alerts   AlertReader // optional
	Log      *slog.Logger
	// Fast and Slow are the polling intervals with and without apps connected.
	Fast, Slow time.Duration
	Timeout    time.Duration
	// OnAlerts gets the alerts after each good read. Optional.
	OnAlerts func(context.Context, []Alert)
	// Releases tells the newest versions. Optional, read once an hour.
	Releases ReleaseReader
	// AgentReleases does so for the agent server, as Releases.Server. Optional.
	AgentReleases ReleaseReader
	// Projects reads the repositories. Optional.
	Projects func(context.Context) ([]projects.Project, error)
	// Helps has the project of an agent whose name is not that of one.
	Helps map[string]string
	// Sites has the websites of an agent or a project, by its name in small
	// letters. A project without any here has the one that GitHub knows.
	Sites map[string][]string
	// ChatDomain and Version are passed on to the apps.
	ChatDomain string
	Version    string
	CanWrapUp  bool
	CanWatch   bool
	CanRemind  bool

	mu    sync.Mutex
	snap  Snapshot
	subs  map[chan struct{}]struct{}
	wakes []chan struct{}
}

// Run polls until ctx ends. The two sources run apart, so a slow or broken
// one does not hold up the other.
func (h *Hub) Run(ctx context.Context) {
	var wg sync.WaitGroup
	reads := []func(context.Context){h.readSessions}
	if h.Alerts != nil {
		reads = append(reads, h.readAlerts)
	}
	for _, read := range reads {
		wake := make(chan struct{}, 1)
		h.mu.Lock()
		h.wakes = append(h.wakes, wake)
		h.mu.Unlock()
		wg.Go(func() { h.loop(ctx, wake, read) })
	}
	if h.Releases != nil {
		wg.Go(func() {
			for {
				h.readReleases(ctx)
				select {
				case <-ctx.Done():
					return
				case <-time.After(10 * time.Minute):
				}
			}
		})
	}
	if h.Projects != nil {
		wake := make(chan struct{}, 1)
		h.mu.Lock()
		h.wakes = append(h.wakes, wake)
		h.mu.Unlock()
		wg.Go(func() { h.projects(ctx, wake) })
	}
	wg.Wait()
}

// projects reads them once a minute while an app is connected: GitHub has a
// limit. Not at once for each app that connects.
func (h *Hub) projects(ctx context.Context, wake chan struct{}) {
	for {
		c, cancel := context.WithTimeout(ctx, time.Minute)
		all, err := h.Projects(c)
		cancel()
		h.apply("projects", err, func(s *Snapshot) *Source {
			if err == nil {
				s.Projects = all
			}
			was := Source{}
			if s.ProjectsSource != nil {
				was = *s.ProjectsSource
			}
			s.ProjectsSource = &was
			return s.ProjectsSource
		}, "Can't read GitHub")
		read := time.Now()
		for next := false; !next; {
			every := 15 * time.Minute
			if h.interval() == h.Fast {
				every = time.Minute
			}
			t := time.NewTimer(time.Until(read.Add(every)))
			select {
			case <-ctx.Done():
				t.Stop()
				return
			case <-wake: // an app connected: the wait may be shorter now
			case <-t.C:
				next = true
			}
			t.Stop()
		}
	}
}

// readReleases keeps what it knew when the read fails: the apps can do without.
func (h *Hub) readReleases(ctx context.Context) {
	ctx, cancel := context.WithTimeout(ctx, h.Timeout)
	defer cancel()
	r, err := h.Releases(ctx)
	var agent Releases
	var agentErr error
	if h.AgentReleases != nil {
		agent, agentErr = h.AgentReleases(ctx)
	}
	h.mu.Lock()
	defer h.mu.Unlock()
	was := h.snap
	if err != nil {
		h.Log.Warn("newest versions not known", "err", err)
	} else {
		h.snap.ServerLatest, h.snap.AppLatest = r.Server, r.App
	}
	if agentErr != nil {
		h.Log.Warn("newest agent server not known", "err", agentErr)
	} else if h.AgentReleases != nil {
		h.snap.AgentLatest = agent.Server
	}
	if h.snap.ServerLatest != was.ServerLatest || h.snap.AppLatest != was.AppLatest || h.snap.AgentLatest != was.AgentLatest {
		h.tell()
	}
}

func (h *Hub) loop(ctx context.Context, wake chan struct{}, read func(context.Context)) {
	for {
		c, cancel := context.WithTimeout(ctx, h.Timeout)
		read(c)
		cancel()
		t := time.NewTimer(h.interval())
		select {
		case <-ctx.Done():
			t.Stop()
			return
		case <-wake: // an app connected
			t.Stop()
		case <-t.C:
		}
	}
}

func (h *Hub) interval() time.Duration {
	h.mu.Lock()
	defer h.mu.Unlock()
	if len(h.subs) > 0 {
		return h.Fast
	}
	return h.Slow
}

func (h *Hub) readSessions(ctx context.Context) {
	a, err := h.Sessions(ctx)
	h.apply("sessions", err, func(s *Snapshot) *Source {
		if err == nil {
			s.Sessions, s.Usage, s.AgentVersion = a.Sessions, a.Usage, a.Version
		}
		return &s.SessionsSource
	}, "Can't read the agents")
}

func (h *Hub) readAlerts(ctx context.Context) {
	alerts, err := h.Alerts(ctx)
	h.apply("alerts", err, func(s *Snapshot) *Source {
		if err == nil {
			s.Alerts = alerts
		}
		return &s.AlertsSource
	}, "Can't reach Alertmanager")
	if err == nil && h.OnAlerts != nil {
		h.OnAlerts(ctx, alerts)
	}
}

// apply updates the snapshot and wakes the apps if anything they show changed.
// The details of an error go to the log, not to the apps.
func (h *Hub) apply(what string, err error, set func(*Snapshot) *Source, failed string) {
	h.mu.Lock()
	defer h.mu.Unlock()
	next := h.snap
	src := set(&next)
	if err != nil {
		h.Log.Error("read failed", "source", what, "err", err)
		src.Error = failed
	} else {
		*src = Source{At: time.Now().Unix()}
	}
	changed := !reflect.DeepEqual(withoutTimes(h.snap), withoutTimes(next))
	h.snap = next
	if changed {
		h.tell()
	}
}

// tell wakes the apps; the caller holds mu.
func (h *Hub) tell() {
	for ch := range h.subs {
		select {
		case ch <- struct{}{}:
		default: // it already has a wake-up waiting, and will read the newest
		}
	}
}

func withoutTimes(s Snapshot) Snapshot {
	s.SessionsSource.At, s.AlertsSource.At = 0, 0
	if s.ProjectsSource != nil {
		s.ProjectsSource = &Source{Error: s.ProjectsSource.Error}
	}
	return s
}

// Snapshot returns the current picture.
func (h *Hub) Snapshot() Snapshot {
	h.mu.Lock()
	defer h.mu.Unlock()
	s := h.snap
	s.Now = time.Now().Unix()
	s.ChatDomain = h.ChatDomain
	s.ServerVersion = h.Version
	s.CanWrapUp = h.CanWrapUp
	s.CanWatch = h.CanWatch
	s.CanRemind = h.CanRemind
	s.NoAlerts = h.Alerts == nil
	h.match(&s)
	if s.Sessions == nil {
		s.Sessions = []Session{}
	}
	if s.Alerts == nil {
		s.Alerts = []Alert{}
	}
	return s
}

// match brings the agents and the projects together: they have the same name,
// or Helps says so. An agent has the websites of its project, unless it has its
// own.
func (h *Hub) match(s *Snapshot) {
	s.Projects, s.Sessions = slices.Clone(s.Projects), slices.Clone(s.Sessions)
	for j, p := range s.Projects {
		if sites := h.Sites[strings.ToLower(p.Repo)]; len(sites) > 0 {
			s.Projects[j].Sites = sites
		}
	}
	for i, a := range s.Sessions {
		s.Sessions[i].Sites = h.Sites[strings.ToLower(a.Name)]
		repo, helps := h.Helps[a.Name]
		for j, p := range s.Projects {
			switch {
			case helps && p.Repo == repo:
				s.Sessions[i].Repo = p.Repo
			case !helps && strings.EqualFold(p.Repo, a.Name):
				s.Projects[j].Agent = a.Name
				s.Sessions[i].Sites = p.Sites
			}
		}
	}
}

// Refresh reads everything again at once.
func (h *Hub) Refresh() {
	h.mu.Lock()
	defer h.mu.Unlock()
	h.wake()
}

// wake starts the next reads; the caller holds mu.
func (h *Hub) wake() {
	for _, w := range h.wakes {
		select {
		case w <- struct{}{}:
		default:
		}
	}
}

// Subscribe returns a channel that gets a value after each change, and starts
// a fresh read at once.
func (h *Hub) Subscribe() (<-chan struct{}, func()) {
	ch := make(chan struct{}, 1)
	h.mu.Lock()
	defer h.mu.Unlock()
	if h.subs == nil {
		h.subs = map[chan struct{}]struct{}{}
	}
	h.subs[ch] = struct{}{}
	h.wake()
	return ch, func() {
		h.mu.Lock()
		defer h.mu.Unlock()
		delete(h.subs, ch)
	}
}
