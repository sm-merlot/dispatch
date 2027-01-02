// Command board-server streams the Claude sessions and the alerts firing to
// the app. Settings come from the environment:
//
//	BOARD_TOKEN       the token the apps send (at least 32 characters)
//	AGENT_URL, AGENT_TOKEN   the agent server: the agents, and having one wrap up
//	ALERTMANAGER_URL  Alertmanager's base URL (optional: no alerts without it)
//	CHAT_DOMAIN       XMPP domain of the sessions' contacts (optional: no chats without it)
//	CHAT_HOST         instead of CHAT_DOMAIN: the chat server's name, whose agents are at claude.<name>
//	CHAT_ACCOUNTS     the accounts that the sessions chat with: "a@example.org,..." (optional: the app then goes by the domain)
//	CHAT_USER         instead of CHAT_ACCOUNTS, with CHAT_HOST: the part before the @ of the only one
//	PUSH_STATE        file that keeps the devices (optional: no notifications without it)
//	PUSH_LISTEN       address for the cluster's own use, without a token (default :8081)
//	APNS_KEY, APNS_KEY_ID, APNS_TEAM_ID, APNS_TOPIC   Apple's push key (.p8 text) and what it belongs to
//	FCM_KEY           Google's service account key (JSON text)
//	IMAGE_TAGS_URL    lists the image's tags, for the newest versions (default: Docker Hub)
//	AGENT_TAGS_URL    the same for the agent server's image
//	GITHUB_APP_DIR    a GitHub App that may read the projects: github_app_id,
//	                  github_app_installation_id and its key as a .pem file (optional)
//	PROJECT_AGENTS    projects of agents with another name: "agent=repo,agent=repo"
//	PROJECT_MERGES    how pull requests are merged where not squashed: "repo=merge,..."
//	PROJECT_IMAGES    images whose tags are the versions of a repo: "repo=ghcr.io/owner/name,..."
//	SITES             websites of agents and projects, by name: "shop=https://shop.example.org,..."
//	LISTEN            address to listen on (default :8080)
package main

import (
	"cmp"
	"context"
	"errors"
	"io"
	"log/slog"
	"net"
	"net/http"
	"os"
	"os/signal"
	"path/filepath"
	"strings"
	"syscall"
	"time"

	"github.com/sm-merlot/dispatch/server"
	"github.com/sm-merlot/dispatch/server/internal/board"
	"github.com/sm-merlot/dispatch/server/internal/play"
	"github.com/sm-merlot/dispatch/server/internal/projects"
	"github.com/sm-merlot/dispatch/server/internal/push"
	"github.com/sm-merlot/dispatch/server/internal/tiles"
	"github.com/sm-merlot/dispatch/server/internal/usage"
)

// version is set by the build (.github/workflows/server-image.yml).
var version = "dev"

const (
	imageTags      = "https://hub.docker.com/v2/repositories/scottyjoe9/board-server/tags?page_size=100&ordering=last_updated"
	agentImageTags = "https://hub.docker.com/v2/repositories/scottyjoe9/agent-server/tags?page_size=100&ordering=last_updated"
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
	agentURL, agentToken := os.Getenv("AGENT_URL"), os.Getenv("AGENT_TOKEN")
	if agentURL == "" || agentToken == "" {
		return errors.New("AGENT_URL and AGENT_TOKEN are not set")
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	chatDomain := os.Getenv("CHAT_DOMAIN")
	if host := os.Getenv("CHAT_HOST"); chatDomain == "" && host != "" {
		chatDomain = "claude." + host
	}
	chatAccounts := strings.FieldsFunc(strings.ToLower(os.Getenv("CHAT_ACCOUNTS")), func(r rune) bool { return r == ',' || r == ' ' })
	if user, host := os.Getenv("CHAT_USER"), os.Getenv("CHAT_HOST"); len(chatAccounts) == 0 && user != "" && host != "" {
		chatAccounts = []string{strings.ToLower(user + "@" + host)}
	}
	hub := &board.Hub{
		Sessions:      board.AgentSessions(agentURL, agentToken, http.DefaultClient),
		Log:           log,
		Fast:          5 * time.Second,
		Slow:          time.Minute,
		Timeout:       20 * time.Second,
		ChatDomain:    chatDomain,
		Version:       version,
		Releases:      board.ImageTags(cmp.Or(os.Getenv("IMAGE_TAGS_URL"), imageTags), http.DefaultClient),
		AgentReleases: board.ImageTags(cmp.Or(os.Getenv("AGENT_TAGS_URL"), agentImageTags), http.DefaultClient),
	}
	for _, p := range pairs(os.Getenv("SITES")) {
		name := strings.ToLower(p[0])
		if hub.Sites == nil {
			hub.Sites = map[string][]string{}
		}
		hub.Sites[name] = append(hub.Sites[name], p[1])
	}
	if am := os.Getenv("ALERTMANAGER_URL"); am != "" {
		hub.Alerts = board.Alertmanager(am, http.DefaultClient)
	}
	mux := board.Handler(hub, token, 20*time.Second)
	mux.Handle("GET /v1/chat/accounts/{account}", board.RequireToken(token, board.Accounts(chatAccounts)))
	mux.Handle("GET /v1/changelog", board.RequireToken(token, server.Changes(server.BoardChanges)))
	mux.Handle("GET /v1/app/changelog", board.RequireToken(token, &board.AppChanges{
		Auth:     "https://auth.docker.io",
		Registry: "https://registry-1.docker.io",
		Image:    "scottyjoe9/board-server",
		Client:   http.DefaultClient,
		Latest:   func() string { return hub.Snapshot().AppLatest },
		Log:      log,
	}))
	if agentURL != "" {
		pass := board.RequireToken(token, &board.AgentProxy{URL: agentURL, Token: agentToken, Client: &http.Client{Timeout: 15 * time.Second}, Log: log, Done: hub.Refresh})
		for _, what := range []string{"POST /v1/agents/{name}/wrapup", "POST /v1/agents/{name}/stop", "POST /v1/agents/{name}/reply", "GET /v1/agents/{name}/steps", "GET /v1/agents/{name}/steps/{id}", "GET /v1/agent-server/changelog",
			"GET /v1/reminders", "POST /v1/reminders", "PUT /v1/reminders/{id}", "DELETE /v1/reminders/{id}"} {
			mux.Handle(what, pass)
		}
		hub.CanWrapUp, hub.CanWatch, hub.CanRemind = true, true, true
	}
	if err := addProjects(hub, mux, token, log); err != nil {
		return err
	}
	internal := http.NewServeMux()
	games, err := addMap(mux, internal, log)
	if err != nil {
		return err
	}
	if err := addPush(ctx, hub, mux, internal, token, games, log); err != nil {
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
	log.Info("listening", "addr", srv.Addr, "version", version)
	if err := srv.ListenAndServe(); !errors.Is(err, http.ErrServerClosed) {
		return err
	}
	return nil
}

// pairs reads "a=b,c=d".
func pairs(s string) [][2]string {
	var out [][2]string
	for p := range strings.SplitSeq(s, ",") {
		if a, b, ok := strings.Cut(strings.TrimSpace(p), "="); ok {
			out = append(out, [2]string{a, b})
		}
	}
	return out
}

// addProjects shows the repositories, when there is a GitHub App to read them.
func addProjects(hub *board.Hub, mux *http.ServeMux, token string, log *slog.Logger) error {
	dir := os.Getenv("GITHUB_APP_DIR")
	if dir == "" {
		log.Info("no projects: GITHUB_APP_DIR is not set")
		return nil
	}
	app, err := os.ReadFile(filepath.Join(dir, "github_app_id"))
	if err != nil {
		return err
	}
	installation, err := os.ReadFile(filepath.Join(dir, "github_app_installation_id"))
	if err != nil {
		return err
	}
	// As a field of its own, or as the file that GitHub gives.
	key, err := os.ReadFile(filepath.Join(dir, "github_app_private_key"))
	if err != nil {
		files, _ := filepath.Glob(filepath.Join(dir, "*.pem"))
		if len(files) == 0 {
			return errors.New("no github_app_private_key or .pem in GITHUB_APP_DIR")
		}
		if key, err = os.ReadFile(files[0]); err != nil {
			return err
		}
	}
	gh, err := projects.NewGitHub(strings.TrimSpace(string(app)), strings.TrimSpace(string(installation)), key)
	if err != nil {
		return err
	}
	r := &projects.Reader{GitHub: gh, Log: log, Client: http.DefaultClient, Images: map[string][]string{}, Merges: map[string]string{}}
	for _, p := range pairs(os.Getenv("PROJECT_MERGES")) {
		r.Merges[p[0]] = p[1]
	}
	for _, p := range pairs(os.Getenv("PROJECT_IMAGES")) {
		r.Images[p[0]] = append(r.Images[p[0]], p[1])
	}
	hub.Projects, hub.Helps = r.All, map[string]string{}
	for _, p := range pairs(os.Getenv("PROJECT_AGENTS")) {
		hub.Helps[p[0]] = p[1]
	}
	mux.Handle("GET /v1/projects/{repo}", board.RequireToken(token, r))
	mux.Handle("POST /v1/projects/{repo}/pulls/{number}/merge", board.RequireToken(token, http.HandlerFunc(r.ServeMerge)))
	mux.Handle("POST /v1/projects/{repo}/pulls/{number}/release", board.RequireToken(token, http.HandlerFunc(r.ServeRelease)))
	return nil
}

// addMap passes on the map, when there is a place to keep it, and lets people
// play together. Not behind the board's token: also people who have no part in
// the board do that. The chat server gives them a password, for both.
func addMap(mux, inside *http.ServeMux, log *slog.Logger) (*play.Server, error) {
	dir, contact := os.Getenv("TILES_DIR"), os.Getenv("TILES_CONTACT")
	if dir == "" || contact == "" {
		log.Info("no map: TILES_DIR or TILES_CONTACT is not set")
		return nil, nil
	}
	m := &tiles.Server{
		Dir:     filepath.Join(dir, "tiles"),
		KeyFile: filepath.Join(dir, "key"),
		Most:    800 << 20,
		Agent:   "Dispatch-board-server/" + version + " (" + contact + ")",
		Client:  &http.Client{Timeout: 15 * time.Second},
		Log:     log,
	}
	if err := m.Start(); err != nil {
		return nil, err
	}
	mux.Handle("GET /v1/tiles/{z}/{x}/{y}", m)
	inside.HandleFunc("GET /v1/tiles/password", m.Password)
	games := &play.Server{Allowed: m.Allowed, Away: 15 * time.Second, Silent: 10 * time.Second}
	mux.Handle("GET /v1/play/{room}", games)
	return games, nil
}

// addPush turns notifications on when they are set up. Either service may be
// missing.
func addPush(ctx context.Context, hub *board.Hub, mux, inside *http.ServeMux, token string, games *play.Server, log *slog.Logger) error {
	file := os.Getenv("PUSH_STATE")
	if file == "" {
		log.Info("no notifications: PUSH_STATE is not set")
		return nil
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
	svc.Version = version
	// What is used in the apps, kept beside it. Without a token: it is for
	// everybody's app, also on other chat servers.
	used := &usage.Server{File: filepath.Join(filepath.Dir(file), "usage.json"), Log: log}
	if err := used.Start(); err != nil {
		return err
	}
	mux.Handle("POST /v1/usage", used)
	svc.Extra = func(w io.Writer) {
		used.Metrics(w)
		if games != nil {
			games.Metrics(w)
		}
	}
	hub.OnAlerts = func(_ context.Context, alerts []board.Alert) {
		firing := make([]push.Firing, len(alerts))
		for i, a := range alerts {
			firing[i] = push.Firing{ID: a.ID, Name: a.Name, Severity: a.Severity, Summary: a.Summary}
		}
		// Apart from the read, which has a deadline of its own.
		svc.Alerts(ctx, firing)
	}
	svc.AppRoutes(mux, func(next http.Handler) http.Handler { return board.RequireToken(token, next) })
	// Listening before the start goes on: a taken port must not go unnoticed.
	l, err := net.Listen("tcp", cmp.Or(os.Getenv("PUSH_LISTEN"), ":8081"))
	if err != nil {
		return err
	}
	inside.Handle("/", svc.Internal())
	internal := &http.Server{Handler: inside, ReadHeaderTimeout: 10 * time.Second}
	context.AfterFunc(ctx, func() { internal.Close() })
	go internal.Serve(l)
	log.Info("notifications on", "apple", senders[push.Apple] != nil, "android", senders[push.Android] != nil)
	return nil
}
