// Command agent-server knows Scott's Claude agents, which run in tmux in the
// code-server pod. So far it only reads: GET /v1/board is what
// `session.sh board-json` prints, without the alerts. With -print it prints
// that once and exits. Settings come from the environment:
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
	"log/slog"
	"net/http"
	"os"
	"os/signal"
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
	srv := &http.Server{
		Addr:              cmp.Or(os.Getenv("LISTEN"), ":8080"),
		Handler:           handler(reader, token, log),
		ReadHeaderTimeout: 10 * time.Second,
	}
	context.AfterFunc(ctx, func() { srv.Close() })
	log.Info("listening", "addr", srv.Addr, "version", version)
	if err := srv.ListenAndServe(); !errors.Is(err, http.ErrServerClosed) {
		return err
	}
	return nil
}

func handler(reader *agents.Reader, token string, log *slog.Logger) http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, _ *http.Request) { w.Write([]byte("ok\n")) })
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
