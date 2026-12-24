// Command agent-server knows Scott's Claude agents, which run in tmux in the
// code-server pod. GET /v1/board is what `session.sh board-json` prints,
// without the alerts. With -print it prints that once and exits. GET /metrics
// is for Prometheus, without a token. With TIMERS=on it also asks idle agents
// to wrap up and keeps track of Claude's usage limits, in the place of
// `session.sh idle-check`, and POST /v1/agents/<name>/wrapup has one do so now.
// Settings come from the environment:
//
//	AGENT_TOKEN    the token callers send (at least 32 characters)
//	TMUX_SOCKET    tmux's socket (default /tmp/tmux-1000/default); its directory also takes short-lived files
//	AGENT_DATA     the agents' files (default /data/workspace/.telegram)
//	AGENT_CONFIG   Claude's config dir for agents that name none (default /data/home/.claude-home)
//	TIMERS         on, dry (only log what they would do) or off (default); never on while session.sh idle-check runs
//	LISTEN         address to listen on (default :8080)
package main

import (
	"cmp"
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"log/slog"
	"maps"
	"net/http"
	"os"
	"os/signal"
	"slices"
	"sync"
	"sync/atomic"
	"syscall"
	"time"
	_ "time/tzdata" // times in messages are Scott's: set TZ

	"github.com/sm-merlot/dispatch/server/internal/agents"
	"github.com/sm-merlot/dispatch/server/internal/board"
)

var version = "dev"

func main() {
	once := flag.Bool("print", false, "print the board once and exit")
	flag.Parse()
	log := slog.New(slog.NewJSONHandler(os.Stderr, nil))
	if err := run(log, *once); err != nil {
		log.Error("stopped", "err", err)
		os.Exit(1)
	}
}

func run(log *slog.Logger, once bool) error {
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	data := cmp.Or(os.Getenv("AGENT_DATA"), "/data/workspace/.telegram")
	tmux := &agents.Tmux{Socket: cmp.Or(os.Getenv("TMUX_SOCKET"), "/tmp/tmux-1000/default")}
	tmux.CleanUp()
	reader := &agents.Reader{
		Dir:      data,
		Config:   cmp.Or(os.Getenv("AGENT_CONFIG"), "/data/home/.claude-home"),
		Terminal: tmux,
		Now:      time.Now,
	}
	if once {
		ctx, cancel := context.WithTimeout(ctx, 10*time.Second)
		defer cancel()
		b, err := reader.Read(ctx)
		if err != nil {
			return err
		}
		return json.NewEncoder(os.Stdout).Encode(b)
	}
	token := os.Getenv("AGENT_TOKEN")
	if len(token) < 32 {
		return errors.New("AGENT_TOKEN must be at least 32 characters")
	}
	timers := cmp.Or(os.Getenv("TIMERS"), "off")
	if timers != "on" && timers != "dry" && timers != "off" {
		return fmt.Errorf("TIMERS is %q: want on, dry or off", timers)
	}
	watch := &watch{log: log}
	go every(ctx, 10*time.Minute, nil, func(ctx context.Context) {
		watch.check(ctx, tmux)
		watch.checkLogins(ctx, func(ctx context.Context) (map[string]int64, error) { return reader.Logins(ctx, tmux) })
	})
	var ticking sync.WaitGroup
	ask := func(context.Context, string) error { return agents.ErrOff }
	if timers != "off" {
		t := &agents.Timers{Reader: reader, Pod: tmux, Notify: reader.Notify, Log: log, Dry: timers == "dry", Sleep: time.Sleep}
		wake := make(chan struct{}, 1)
		ask = func(ctx context.Context, name string) error {
			err := t.Ask(ctx, name)
			if err == nil {
				select {
				case wake <- struct{}{}:
				default:
				}
			}
			return err
		}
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
	}
	log.Info("timers", "mode", timers)
	srv := &http.Server{
		Addr:              cmp.Or(os.Getenv("LISTEN"), ":8080"),
		Handler:           handler(reader, watch, ask, token, log),
		ReadHeaderTimeout: 10 * time.Second,
	}
	context.AfterFunc(ctx, func() { srv.Close() })
	log.Info("listening", "addr", srv.Addr, "version", version)
	err := srv.ListenAndServe()
	stop()
	// What is being typed or delivered gets to its end.
	ticking.Wait()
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

func handler(reader *agents.Reader, watch *watch, ask func(ctx context.Context, name string) error, token string, log *slog.Logger) http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, _ *http.Request) { w.Write([]byte("ok\n")) })
	mux.HandleFunc("GET /metrics", watch.metrics)
	mux.Handle("GET /v1/board", board.RequireToken(token, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		ctx, cancel := context.WithTimeout(r.Context(), 10*time.Second)
		defer cancel()
		b, err := reader.Read(ctx)
		if err != nil {
			log.Error("board", "err", err)
			http.Error(w, "the agents cannot be read", http.StatusBadGateway)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(b)
	})))
	mux.Handle("POST /v1/agents/{name}/wrapup", board.RequireToken(token, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		// To its end, also when the caller is gone: it would not know.
		ctx, cancel := context.WithTimeout(context.WithoutCancel(r.Context()), 10*time.Second)
		defer cancel()
		name := r.PathValue("name")
		switch err := ask(ctx, name); {
		case err == nil:
			w.WriteHeader(http.StatusAccepted)
		case errors.Is(err, agents.ErrUnknown):
			http.Error(w, err.Error(), http.StatusNotFound)
		case errors.Is(err, agents.ErrClosed), errors.Is(err, agents.ErrAsked), errors.Is(err, agents.ErrLimited), errors.Is(err, agents.ErrNoWork):
			http.Error(w, err.Error(), http.StatusConflict)
		case errors.Is(err, agents.ErrOff):
			http.Error(w, err.Error(), http.StatusServiceUnavailable)
		default:
			log.Error("wrap-up", "agent", name, "err", err)
			http.Error(w, "the agent cannot be asked", http.StatusBadGateway)
		}
	})))
	return mux
}
