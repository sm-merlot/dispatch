// Command board-server streams the Claude sessions and the alerts firing to
// the app. Settings come from the environment:
//
//	BOARD_TOKEN       the token the apps send (at least 32 characters)
//	BOARD_CMD         JSON array: the command that prints `session.sh board-json`
//	ALERTMANAGER_URL  Alertmanager's base URL
//	CHAT_DOMAIN       XMPP domain of the sessions' contacts (optional: no chats without it)
//	LISTEN            address to listen on (default :8080)
package main

import (
	"cmp"
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/sm-merlot/dispatch/server/internal/board"
)

func main() {
	log := slog.New(slog.NewJSONHandler(os.Stderr, nil))
	if err := run(log); err != nil {
		log.Error("stopped", "err", err)
		os.Exit(1)
	}
}

func run(log *slog.Logger) error {
	token := os.Getenv("BOARD_TOKEN")
	if len(token) < 32 {
		return errors.New("BOARD_TOKEN must be at least 32 characters")
	}
	var argv []string
	if err := json.Unmarshal([]byte(os.Getenv("BOARD_CMD")), &argv); err != nil || len(argv) == 0 {
		return errors.New("BOARD_CMD must be a JSON array of strings")
	}
	am := os.Getenv("ALERTMANAGER_URL")
	if am == "" {
		return errors.New("ALERTMANAGER_URL is not set")
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	hub := &board.Hub{
		Sessions:   board.CommandSessions(argv),
		Alerts:     board.Alertmanager(am, http.DefaultClient),
		Log:        log,
		Fast:       5 * time.Second,
		Slow:       time.Minute,
		Timeout:    20 * time.Second,
		ChatDomain: os.Getenv("CHAT_DOMAIN"),
	}
	go hub.Run(ctx)

	srv := &http.Server{
		Addr:              cmp.Or(os.Getenv("LISTEN"), ":8080"),
		Handler:           board.Handler(hub, token, 20*time.Second),
		ReadHeaderTimeout: 10 * time.Second,
	}
	// Open streams never go idle, so Shutdown would wait for them: close.
	context.AfterFunc(ctx, func() { srv.Close() })
	log.Info("listening", "addr", srv.Addr)
	if err := srv.ListenAndServe(); !errors.Is(err, http.ErrServerClosed) {
		return err
	}
	return nil
}
