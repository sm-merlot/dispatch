// Command board-server streams the Claude sessions and the alerts firing to
// the app. Settings come from the environment:
//
//	BOARD_TOKEN       the token the apps send (at least 32 characters)
//	BOARD_CMD         JSON array: the command that prints `session.sh board-json`
//	ALERTMANAGER_URL  Alertmanager's base URL
//	CHAT_DOMAIN       XMPP domain of the sessions' contacts (optional: no chats without it)
//	PUSH_TOKEN        the token the chat bot sends (at least 32 characters; optional: no notifications without it)
//	PUSH_STATE        file that keeps the devices
//	APNS_KEY, APNS_KEY_ID, APNS_TEAM_ID, APNS_TOPIC   Apple's push key (.p8 text) and what it belongs to
//	FCM_KEY           Google's service account key (JSON text)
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
	"github.com/sm-merlot/dispatch/server/internal/push"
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
	mux := board.Handler(hub, token, 20*time.Second)
	if err := addPush(ctx, hub, mux, token, log); err != nil {
		return err
	}
	go hub.Run(ctx)

	srv := &http.Server{
		Addr:              cmp.Or(os.Getenv("LISTEN"), ":8080"),
		Handler:           mux,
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

// addPush turns notifications on when they are set up. Either service may be
// missing.
func addPush(ctx context.Context, hub *board.Hub, mux *http.ServeMux, token string, log *slog.Logger) error {
	bot := os.Getenv("PUSH_TOKEN")
	if bot == "" {
		log.Info("no notifications: PUSH_TOKEN is not set")
		return nil
	}
	if len(bot) < 32 || bot == token {
		return errors.New("PUSH_TOKEN must be at least 32 characters, and not BOARD_TOKEN")
	}
	file := os.Getenv("PUSH_STATE")
	if file == "" {
		return errors.New("PUSH_STATE is not set")
	}
	senders := map[push.Platform]push.Sender{}
	if key := os.Getenv("APNS_KEY"); key != "" {
		s, err := push.NewAPNs([]byte(key), os.Getenv("APNS_KEY_ID"), os.Getenv("APNS_TEAM_ID"), os.Getenv("APNS_TOPIC"))
		if err != nil {
			return err
		}
		senders[push.Apple] = s
	}
	if key := os.Getenv("FCM_KEY"); key != "" {
		s, err := push.NewFCM([]byte(key))
		if err != nil {
			return err
		}
		senders[push.Android] = s
	}
	svc, err := push.New(file, senders, log)
	if err != nil {
		return err
	}
	hub.OnAlerts = func(_ context.Context, alerts []board.Alert) {
		firing := make([]push.Firing, len(alerts))
		for i, a := range alerts {
			firing[i] = push.Firing{ID: a.ID, Name: a.Name, Severity: a.Severity, Summary: a.Summary}
		}
		// Apart from the read, which has a deadline of its own.
		svc.Alerts(ctx, firing)
	}
	guard := func(token string) func(http.Handler) http.Handler {
		return func(next http.Handler) http.Handler { return board.RequireToken(token, next) }
	}
	svc.Routes(mux, guard(token), guard(bot))
	log.Info("notifications on", "apple", senders[push.Apple] != nil, "android", senders[push.Android] != nil)
	return nil
}
