// Command agent-server knows Scott's Claude agents, which run in tmux in the
// code-server pod. So far it only reads: GET /v1/board is what
// `session.sh board-json` prints, without the alerts. With -print it prints
// that once and exits. GET /metrics is for Prometheus, without a token. Settings come from the environment:
//
//	AGENT_TOKEN    the token callers send (at least 32 characters)
//	TMUX_SOCKET    tmux's socket (default /tmp/tmux-1000/default); its directory also takes short-lived files
//	AGENT_DATA     the agents' files (default /data/workspace/.telegram)
//	AGENT_CONFIG   Claude's config dir for agents that name none (default /data/home/.claude-home)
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
	"net/http"
	"os"
	"os/signal"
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
	watch := &versions{log: log}
	go func() {
		for {
			watch.check(ctx, tmux)
			select {
			case <-ctx.Done():
				return
			case <-time.After(10 * time.Minute):
			}
		}
	}()
	srv := &http.Server{
		Addr:              cmp.Or(os.Getenv("LISTEN"), ":8080"),
		Handler:           handler(reader, watch, token, log),
		ReadHeaderTimeout: 10 * time.Second,
	}
	context.AfterFunc(ctx, func() { srv.Close() })
	log.Info("listening", "addr", srv.Addr, "version", version)
	if err := srv.ListenAndServe(); !errors.Is(err, http.ErrServerClosed) {
		return err
	}
	return nil
}

// versions keeps whether the tmux in this image is the one that runs in
// code-server.
type versions struct {
	log   *slog.Logger
	state atomic.Int32 // 0 not known, 1 the same, 2 different
}

func (v *versions) check(ctx context.Context, tmux interface {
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
func (v *versions) metrics(w http.ResponseWriter, _ *http.Request) {
	w.Header().Set("Content-Type", "text/plain; version=0.0.4")
	if s := v.state.Load(); s != 0 {
		fmt.Fprintf(w, "# HELP agent_server_tmux_version_mismatch 1 when the tmux in this image is not the version that runs in code-server.\n"+
			"# TYPE agent_server_tmux_version_mismatch gauge\nagent_server_tmux_version_mismatch %d\n", s-1)
	}
}

func handler(reader *agents.Reader, watch *versions, token string, log *slog.Logger) http.Handler {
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
	return mux
}
