// Command agent-server runs Scott's Claude agents, which live in tmux in the
// code-server pod: it starts and closes them, types messages into them, asks
// idle ones to wrap up, and keeps track of Claude's usage limits.
//
// Over HTTP, with the token, for the chat bot and the board server:
//
//	GET  /v1/board                   every agent, and Claude's usage
//	POST /v1/agents/<name>/messages  a message from Scott
//	POST /v1/agents/<name>/open      the same, for one that need not be registered yet
//	POST /v1/agents/<name>/answer    his answer to a question that it shows
//	POST /v1/agents/<name>/reply     his answers to the form it has open
//	POST /v1/agents/<name>/wrapup    it is to wrap up now
//	GET  /v1/agent-server/changelog  what changed in each version of it
//	GET  /v1/agents/<name>/seen      what it has taken in ?since= that second
//
// GET /metrics is for Prometheus, without a token. The agents themselves reach
// it over a socket (between), through session.sh in dotfiles.
//
// Settings come from the environment:
//
//	AGENT_TOKEN    the token callers send (at least 32 characters)
//	TMUX_SOCKET    tmux's socket (default /tmp/tmux-1000/default); its directory also takes short-lived files
//	AGENT_DATA     the agents' files (default /data/workspace/.agents); its sessions folder must exist
//	AGENT_CONFIG   Claude's config dir for agents that name none (default /data/home/.claude-home)
//	AGENT_SOCKET   where the agents reach it (default agents.sock beside tmux's)
//	AGENT_SCRATCH  the agents' folders for temporary files, by name (default /data/workspace/.scratch): one goes when its agent closes
//	AGENT_OWNER    what the agents call whoever they work for (default Scott)
//	AGENT_BRAKE    how many messages two agents may send each other within an hour without one from Scott (default 10)
//	LISTEN         address to listen on (default :8080)
package main

import (
	"cmp"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"log/slog"
	"maps"
	"net"
	"net/http"
	"os"
	"os/signal"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"syscall"
	"time"
	_ "time/tzdata" // times in messages are Scott's: set TZ

	"github.com/sm-merlot/dispatch/server"
	"github.com/sm-merlot/dispatch/server/internal/agents"
	"github.com/sm-merlot/dispatch/server/internal/board"
)

var version = "dev"

func main() {
	log := slog.New(slog.NewJSONHandler(os.Stderr, nil))
	if err := run(log); err != nil {
		log.Error("stopped", "err", err)
		os.Exit(1)
	}
}

func run(log *slog.Logger) error {
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	data := cmp.Or(os.Getenv("AGENT_DATA"), "/data/workspace/.agents")
	tmux := &agents.Tmux{Socket: cmp.Or(os.Getenv("TMUX_SOCKET"), "/tmp/tmux-1000/default")}
	tmux.CleanUp()
	reader := &agents.Reader{
		Dir:      data,
		Config:   cmp.Or(os.Getenv("AGENT_CONFIG"), "/data/home/.claude-home"),
		Terminal: tmux,
		Now:      time.Now,
	}
	token := os.Getenv("AGENT_TOKEN")
	if len(token) < 32 {
		return errors.New("AGENT_TOKEN must be at least 32 characters")
	}
	watch := &watch{log: log}
	go every(ctx, 10*time.Minute, nil, func(ctx context.Context) {
		watch.check(ctx, tmux)
		watch.checkLogins(ctx, func(ctx context.Context) (map[string]int64, error) { return reader.Logins(ctx, tmux) })
	})
	agents.Owner = cmp.Or(os.Getenv("AGENT_OWNER"), agents.Owner)
	brake, err := strconv.Atoi(cmp.Or(os.Getenv("AGENT_BRAKE"), "10"))
	if err != nil || brake < 1 {
		return errors.New("AGENT_BRAKE must be a number from 1")
	}
	t := &agents.Timers{Reader: reader, Pod: tmux, Notify: reader.Notify, Question: reader.Question, Say: reader.Say, Log: log, Sleep: time.Sleep, Brake: brake,
		Scratch: cmp.Or(os.Getenv("AGENT_SCRATCH"), "/data/workspace/.scratch")}
	wake := make(chan struct{}, 1)
	does := waker{t, wake}
	path := cmp.Or(os.Getenv("AGENT_SOCKET"), filepath.Join(filepath.Dir(tmux.Socket), "agents.sock"))
	l, err := socket(path)
	if err != nil {
		return err
	}
	inside := &http.Server{Handler: between(does, log), ReadHeaderTimeout: 10 * time.Second}
	go inside.Serve(l)
	log.Info("listening for agents", "socket", path)
	var ticking sync.WaitGroup
	ticking.Go(func() {
		every(ctx, time.Minute, wake, func(ctx context.Context) {
			// Long: starting an agent for a message that waited takes a while.
			ctx, cancel := context.WithTimeout(ctx, 20*time.Minute)
			defer cancel()
			if err := t.Tick(ctx); err != nil {
				log.Error("timers", "err", err)
				return
			}
			watch.ticked.Store(time.Now().Unix())
		})
	})
	srv := &http.Server{
		Addr:              cmp.Or(os.Getenv("LISTEN"), ":8080"),
		Handler:           handler(reader, watch, does, token, log),
		ReadHeaderTimeout: 10 * time.Second,
	}
	closed := make(chan struct{})
	context.AfterFunc(ctx, func() {
		defer close(closed)
		t.DropQuestions()
		// A message that is being typed gets to its end too.
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Minute)
		defer cancel()
		var all sync.WaitGroup
		for _, s := range []*http.Server{inside, srv} {
			all.Go(func() { s.Shutdown(ctx) })
		}
		all.Wait()
	})
	log.Info("listening", "addr", srv.Addr, "version", version)
	err = srv.ListenAndServe()
	stop()
	// What is being typed or delivered gets to its end.
	<-closed
	ticking.Wait()
	t.Stop()
	if !errors.Is(err, http.ErrServerClosed) {
		return err
	}
	return nil
}

// every runs f now and then again and again, that long after it ended or when
// woken.
func every(ctx context.Context, d time.Duration, wake <-chan struct{}, f func(context.Context)) {
	for {
		f(ctx)
		select {
		case <-ctx.Done():
			return
		case <-wake:
		case <-time.After(d):
		}
	}
}

// watch keeps what Prometheus asks for.
type watch struct {
	log *slog.Logger
	// Whether the tmux in this image is the one that runs in code-server:
	// 0 not known, 1 the same, 2 different.
	state  atomic.Int32
	ticked atomic.Int64                     // when the timers last ran without an error
	logins atomic.Pointer[map[string]int64] // when Claude's login runs out, by config dir
}

// checkLogins keeps the old dates when they cannot be read: they stay true.
func (v *watch) checkLogins(ctx context.Context, read func(context.Context) (map[string]int64, error)) {
	ctx, cancel := context.WithTimeout(ctx, 10*time.Second)
	defer cancel()
	at, err := read(ctx)
	if err != nil {
		v.log.Error("login dates", "err", err)
		return
	}
	v.logins.Store(&at)
}

func (v *watch) check(ctx context.Context, tmux interface {
	Versions(context.Context) (client, server string, err error)
}) {
	ctx, cancel := context.WithTimeout(ctx, 10*time.Second)
	defer cancel()
	client, server, err := tmux.Versions(ctx)
	switch {
	case err != nil:
		v.state.Store(0)
		v.log.Error("tmux versions", "err", err)
	case client != server:
		v.state.Store(2)
		v.log.Error("tmux versions differ", "here", client, "code-server", server)
	default:
		v.state.Store(1)
	}
}

// metrics leaves the number out while it is not known.
func (v *watch) metrics(w http.ResponseWriter, _ *http.Request) {
	w.Header().Set("Content-Type", "text/plain; version=0.0.4")
	fmt.Fprintf(w, "# HELP agent_server_build_info The agent server's version.\n"+
		"# TYPE agent_server_build_info gauge\nagent_server_build_info{version=%q} 1\n", version)
	if s := v.state.Load(); s != 0 {
		fmt.Fprintf(w, "# HELP agent_server_tmux_version_mismatch 1 when the tmux in this image is not the version that runs in code-server.\n"+
			"# TYPE agent_server_tmux_version_mismatch gauge\nagent_server_tmux_version_mismatch %d\n", s-1)
	}
	if at := v.ticked.Load(); at != 0 {
		fmt.Fprintf(w, "# HELP agent_server_timers_last_success_timestamp_seconds When the timers last ran without an error.\n"+
			"# TYPE agent_server_timers_last_success_timestamp_seconds gauge\nagent_server_timers_last_success_timestamp_seconds %d\n", at)
	}
	if at := v.logins.Load(); at != nil && len(*at) > 0 {
		fmt.Fprint(w, "# HELP claude_login_expiry_timestamp_seconds When the Claude login of a config dir in code-server runs out (refreshTokenExpiresAt).\n"+
			"# TYPE claude_login_expiry_timestamp_seconds gauge\n")
		for _, c := range slices.Sorted(maps.Keys(*at)) {
			fmt.Fprintf(w, "claude_login_expiry_timestamp_seconds{config=%q} %d\n", c, (*at)[c])
		}
	}
}

// agentMetrics has every agent from the start, at 0: Prometheus does not see
// the first count of a series that begins with it.
func agentMetrics(w io.Writer, all []agents.Agent, exchanged map[string]agents.Exchange) {
	in := map[string]int{}
	working := map[string]int{}
	for _, a := range all {
		in[a.State]++
		working[a.Name] = 0
		if a.State == agents.Working {
			working[a.Name] = 1
		}
	}
	fmt.Fprint(w, "# HELP agent_server_agents How many agents are in each state.\n# TYPE agent_server_agents gauge\n")
	for _, s := range []string{agents.Working, agents.Idle, agents.Background, agents.Closed} {
		fmt.Fprintf(w, "agent_server_agents{state=%q} %d\n", s, in[s])
	}
	if len(working) > 0 {
		fmt.Fprint(w, "# HELP agent_server_agent_working 1 while the agent works.\n# TYPE agent_server_agent_working gauge\n")
		for _, n := range slices.Sorted(maps.Keys(working)) {
			fmt.Fprintf(w, "agent_server_agent_working{agent=%q} %d\n", n, working[n])
		}
	}
	// Also those removed since, or the sum would go down.
	names := maps.Clone(working)
	for n := range exchanged {
		names[n] = 0
	}
	if len(names) > 0 {
		fmt.Fprint(w, "# HELP agent_server_agent_messages_total Messages between agents, by who sent and who received them.\n"+
			"# TYPE agent_server_agent_messages_total counter\n")
		for _, n := range slices.Sorted(maps.Keys(names)) {
			fmt.Fprintf(w, "agent_server_agent_messages_total{agent=%q,direction=\"sent\"} %d\n", n, exchanged[n].Sent)
			fmt.Fprintf(w, "agent_server_agent_messages_total{agent=%q,direction=\"received\"} %d\n", n, exchanged[n].Received)
		}
	}
}

func usageMetrics(w io.Writer, used []agents.Used) {
	if len(used) == 0 {
		return
	}
	fmt.Fprint(w, "# HELP claude_usage_ratio How much of the Claude plan's usage window is used, 0 to 1. Missing while not known.\n"+
		"# TYPE claude_usage_ratio gauge\n")
	for _, u := range used {
		fmt.Fprintf(w, "claude_usage_ratio{account=%q,window=%q} %g\n", u.Account, u.Window, u.Ratio)
	}
}

// doer is what callers can have done to an agent.
type doer interface {
	Ask(ctx context.Context, name string) error
	Deliver(ctx context.Context, name, text string) (string, error)
	Edit(ctx context.Context, name string, c agents.Correction) (string, error)
	Press(ctx context.Context, name, answer string) (string, error)
	Send(ctx context.Context, l agents.Letter) (string, error)
	Wrapped(ctx context.Context, l agents.Leaving) (string, error)
	Open(ctx context.Context, o agents.Opening) (string, error)
	Shut(ctx context.Context, name string) (string, error)
	Claim(ctx context.Context, c agents.Claim) (string, error)
	Remove(ctx context.Context, l agents.Removal) (string, error)
	Begin(ctx context.Context, name, text string) (string, error)
	Seen(ctx context.Context, name string, since int64) ([]string, error)
	Halt(ctx context.Context, name string) error
	PutQuestions(ctx context.Context, q agents.Asking) (agents.Outcome, error)
	Asked(name string) *agents.Asking
	Reply(name, id string, answers map[string]string) error
	Settle(ctx context.Context) error
	List(ctx context.Context) (string, error)
	SetLine(ctx context.Context, n agents.Note) (string, error)
	SetTitle(ctx context.Context, n agents.Note) (string, error)
	Exchanged() map[string]agents.Exchange
	Reminders() ([]agents.Reminder, error)
	PutReminder(id int, r agents.Reminder) error
	DropReminder(id int) error
	Remind(ctx context.Context, w agents.Reminding) (string, error)
}

// waker has the timers look at once at what they were left.
type waker struct {
	*agents.Timers
	wake chan<- struct{}
}

func (w waker) now() {
	select {
	case w.wake <- struct{}{}:
	default:
	}
}

func (w waker) Ask(ctx context.Context, name string) error {
	err := w.Timers.Ask(ctx, name)
	if err == nil {
		w.now()
	}
	return err
}

func (w waker) Deliver(ctx context.Context, name, text string) (string, error) {
	line, err := w.Timers.Deliver(ctx, name, text)
	if strings.HasPrefix(line, "⏸") {
		w.now() // a limit may be new, or just over
	}
	return line, err
}

func handler(reader *agents.Reader, watch *watch, does doer, token string, log *slog.Logger) http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, _ *http.Request) { w.Write([]byte("ok\n")) })
	mux.HandleFunc("GET /metrics", func(w http.ResponseWriter, r *http.Request) {
		watch.metrics(w, r)
		ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
		defer cancel()
		b, err := reader.Read(ctx)
		if err != nil {
			log.Error("agents for the metrics", "err", err)
		} else {
			agentMetrics(w, b.Agents, does.Exchanged())
		}
		usageMetrics(w, reader.Used())
	})
	mux.Handle("GET /v1/agent-server/changelog", board.RequireToken(token, server.Changes(server.AgentChanges)))
	mux.Handle("GET /v1/board", board.RequireToken(token, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		ctx, cancel := context.WithTimeout(r.Context(), 10*time.Second)
		defer cancel()
		// The board does not wait for long for it.
		few, done := context.WithTimeout(ctx, 3*time.Second)
		err := does.Settle(few)
		done()
		if err != nil {
			log.Warn("lines of questions", "err", err)
		}
		b, err := reader.Read(ctx)
		if err != nil {
			log.Error("board", "err", err)
			http.Error(w, "the agents cannot be read", http.StatusBadGateway)
			return
		}
		for i := range b.Agents {
			b.Agents[i].Asking = does.Asked(b.Agents[i].Name)
		}
		b.Version = version
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(b)
	})))
	mux.Handle("POST /v1/agents/{name}/wrapup", board.RequireToken(token, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		// To its end, also when the caller is gone: it would not know.
		ctx, cancel := context.WithTimeout(context.WithoutCancel(r.Context()), 10*time.Second)
		defer cancel()
		name := r.PathValue("name")
		if err := does.Ask(ctx, name); err != nil {
			refuse(w, log, "wrap-up", name, err)
			return
		}
		w.WriteHeader(http.StatusAccepted)
	})))
	mux.Handle("POST /v1/agents/{name}/stop", board.RequireToken(token, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		ctx, cancel := context.WithTimeout(context.WithoutCancel(r.Context()), 10*time.Second)
		defer cancel()
		name := r.PathValue("name")
		if err := does.Halt(ctx, name); err != nil {
			refuse(w, log, "stop", name, err)
			return
		}
		w.WriteHeader(http.StatusAccepted)
	})))
	mux.Handle("POST /v1/agents/{name}/reply", board.RequireToken(token, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var in struct {
			ID      string            `json:"id"`
			Answers map[string]string `json:"answers"`
		}
		if !body(w, r, &in) {
			return
		}
		name := r.PathValue("name")
		if err := does.Reply(name, in.ID, in.Answers); err != nil {
			refuse(w, log, "reply", name, err)
			return
		}
		w.WriteHeader(http.StatusAccepted)
	})))
	// What an agent did, for Scott's apps. With ?sub= one of its subagents.
	steps := func(w http.ResponseWriter, r *http.Request) {
		ctx, cancel := context.WithTimeout(r.Context(), 10*time.Second)
		defer cancel()
		name, sub := r.PathValue("name"), r.URL.Query().Get("sub")
		var out any
		var err error
		if id := r.PathValue("id"); id != "" {
			out, err = reader.Step(ctx, name, sub, id)
		} else {
			out, err = reader.Steps(ctx, name, sub)
		}
		if err != nil {
			refuse(w, log, "steps", name, err)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(out)
	}
	mux.Handle("GET /v1/agents/{name}/steps", board.RequireToken(token, http.HandlerFunc(steps)))
	mux.Handle("GET /v1/agents/{name}/steps/{id}", board.RequireToken(token, http.HandlerFunc(steps)))
	// These are for what Scott says, and never for one agent to another.
	for what, do := range map[string]func(context.Context, string, string) (string, error){"messages": does.Deliver, "open": does.Begin} {
		mux.Handle("POST /v1/agents/{name}/"+what, board.RequireToken(token, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			var in struct {
				Text string `json:"text"`
			}
			if !body(w, r, &in) {
				return
			}
			if strings.TrimSpace(in.Text) == "" {
				http.Error(w, "no text", http.StatusBadRequest)
				return
			}
			name := r.PathValue("name")
			line, err := do(r.Context(), name, in.Text)
			answer(w, log, what, name, line, err)
		})))
	}
	mux.Handle("POST /v1/agents/{name}/edit", board.RequireToken(token, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var c agents.Correction
		if !body(w, r, &c) {
			return
		}
		name := r.PathValue("name")
		line, err := does.Edit(r.Context(), name, c)
		answer(w, log, "edit", name, line, err)
	})))
	mux.Handle("GET /v1/agents/{name}/seen", board.RequireToken(token, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		since, err := strconv.ParseInt(r.URL.Query().Get("since"), 10, 64)
		if err != nil {
			http.Error(w, "since must be a number", http.StatusBadRequest)
			return
		}
		ctx, cancel := context.WithTimeout(r.Context(), 10*time.Second)
		defer cancel()
		texts, err := does.Seen(ctx, r.PathValue("name"), since)
		if err != nil {
			refuse(w, log, "seen", r.PathValue("name"), err)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(map[string][]string{"prompts": texts})
	})))
	mux.Handle("POST /v1/agents/{name}/answer", board.RequireToken(token, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var in struct {
			Answer string `json:"answer"`
		}
		if !body(w, r, &in) {
			return
		}
		ctx, cancel := context.WithTimeout(context.WithoutCancel(r.Context()), 20*time.Second)
		defer cancel()
		name := r.PathValue("name")
		line, err := does.Press(ctx, name, in.Answer)
		answer(w, log, "answer", name, line, err)
	})))
	// Each answers with the list as it is then. The number is 0 for a new one.
	reminders := func(w http.ResponseWriter, r *http.Request) {
		id := 0
		if s := r.PathValue("id"); s != "" {
			n, err := strconv.Atoi(s)
			if err != nil || n < 1 {
				http.Error(w, "not a reminder's number", http.StatusBadRequest)
				return
			}
			id = n
		}
		var err error
		switch r.Method {
		case http.MethodPost, http.MethodPut:
			var in agents.Reminder
			if !body(w, r, &in) {
				return
			}
			err = does.PutReminder(id, in)
		case http.MethodDelete:
			err = does.DropReminder(id)
		}
		all := []agents.Reminder{}
		if err == nil {
			all, err = does.Reminders()
		}
		if err != nil {
			refuse(w, log, "reminders", "", err)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(map[string][]agents.Reminder{"reminders": all})
	}
	for _, route := range []string{"GET /v1/reminders", "POST /v1/reminders", "PUT /v1/reminders/{id}", "DELETE /v1/reminders/{id}"} {
		mux.Handle(route, board.RequireToken(token, http.HandlerFunc(reminders)))
	}
	return mux
}

// socket is where agents reach the server. They get no token: it would let them
// answer permission questions, which only Scott may.
func socket(path string) (net.Listener, error) {
	// One that was killed leaves its socket behind.
	if err := os.Remove(path); err != nil && !errors.Is(err, fs.ErrNotExist) {
		return nil, err
	}
	l, err := net.Listen("unix", path)
	if err != nil {
		return nil, err
	}
	return l, os.Chmod(path, 0o600)
}

// between is all that agents can ask for.
func between(does doer, log *slog.Logger) http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("POST /v1/send", func(w http.ResponseWriter, r *http.Request) {
		var l agents.Letter
		if !body(w, r, &l) {
			return
		}
		line, err := does.Send(r.Context(), l)
		answer(w, log, "message between agents", l.To, line, err)
	})
	// Answered once Scott has filled the form in, which can take hours.
	mux.HandleFunc("POST /v1/ask", func(w http.ResponseWriter, r *http.Request) {
		var q agents.Asking
		if !body(w, r, &q) {
			return
		}
		io.Copy(io.Discard, r.Body) // only then the server sees the caller go
		out, err := does.PutQuestions(r.Context(), q)
		if r.Context().Err() != nil {
			return // nobody waits any more
		}
		if err != nil {
			refuse(w, log, "ask", "", err)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(out)
	})
	on(mux, log, "wrapped", func(ctx context.Context, l agents.Leaving) (string, error) { return does.Wrapped(ctx, l) })
	on(mux, log, "open", func(ctx context.Context, o agents.Opening) (string, error) { return does.Open(ctx, o) })
	on(mux, log, "close", func(ctx context.Context, l agents.Removal) (string, error) { return does.Shut(ctx, l.Name) })
	on(mux, log, "claim", func(ctx context.Context, c agents.Claim) (string, error) { return does.Claim(ctx, c) })
	on(mux, log, "remove", func(ctx context.Context, l agents.Removal) (string, error) { return does.Remove(ctx, l) })
	on(mux, log, "list", func(ctx context.Context, _ struct{}) (string, error) { return does.List(ctx) })
	on(mux, log, "line", func(ctx context.Context, n agents.Note) (string, error) { return does.SetLine(ctx, n) })
	on(mux, log, "remind", func(ctx context.Context, w agents.Reminding) (string, error) { return does.Remind(ctx, w) })
	on(mux, log, "title", func(ctx context.Context, n agents.Note) (string, error) { return does.SetTitle(ctx, n) })
	return mux
}

// on does what a request asks for, to its end, also when the caller is gone.
func on[T any](mux *http.ServeMux, log *slog.Logger, what string, do func(context.Context, T) (string, error)) {
	mux.HandleFunc("POST /v1/"+what, func(w http.ResponseWriter, r *http.Request) {
		var in T
		if !body(w, r, &in) {
			return
		}
		ctx, cancel := context.WithTimeout(context.WithoutCancel(r.Context()), 5*time.Minute)
		defer cancel()
		line, err := do(ctx, in)
		answer(w, log, what, "", line, err)
	})
}

func body(w http.ResponseWriter, r *http.Request, v any) bool {
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 1<<20)).Decode(v); err != nil {
		http.Error(w, "unreadable request", http.StatusBadRequest)
		return false
	}
	return true
}

// answer gives the line for Scott that came of it.
func answer(w http.ResponseWriter, log *slog.Logger, what, name, line string, err error) {
	if err != nil {
		refuse(w, log, what, name, err)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]string{"result": line})
}

// refuse says why not. After a 502 it may have been done all the same: the
// caller must not try again by itself.
func refuse(w http.ResponseWriter, log *slog.Logger, what, name string, err error) {
	var none agents.NoOption
	var refusal agents.Refusal
	status, text := http.StatusBadGateway, "it is not known whether that worked"
	switch {
	case errors.Is(err, agents.ErrUnknown), errors.Is(err, agents.ErrNoStep):
		status, text = http.StatusNotFound, err.Error()
	case errors.Is(err, agents.ErrClosed), errors.Is(err, agents.ErrDone), errors.Is(err, agents.ErrAsked), errors.Is(err, agents.ErrLimited), errors.Is(err, agents.ErrNoWork), errors.Is(err, agents.ErrNoPrompt), errors.Is(err, agents.ErrHalfTyped), errors.Is(err, agents.ErrNotWorking), errors.Is(err, agents.ErrNoQuestion), errors.Is(err, agents.ErrUnanswered):
		status, text = http.StatusConflict, err.Error()
	case errors.As(err, &none), errors.As(err, &refusal):
		status, text = http.StatusUnprocessableEntity, err.Error()
	case errors.Is(err, agents.ErrNotRun):
		status, text = http.StatusServiceUnavailable, "the agents can't be reached; nothing was done"
	}
	if status == http.StatusBadGateway || errors.Is(err, agents.ErrNotRun) {
		log.Error(what, "agent", name, "err", err)
	}
	http.Error(w, text, status)
}
