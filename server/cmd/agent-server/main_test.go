package main

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/sm-merlot/dispatch/server/internal/agents"
)

type empty struct{}

func (empty) Panes(context.Context) ([]agents.Pane, error)       { return nil, nil }
func (empty) Procs(context.Context) (map[int]agents.Proc, error) { return nil, nil }

type fixed struct {
	client, server string
	err            error
}

func (f fixed) Versions(context.Context) (string, string, error) { return f.client, f.server, f.err }

func TestHandler(t *testing.T) {
	token := strings.Repeat("x", 32)
	watch := &watch{log: slog.New(slog.DiscardHandler)}
	h := handler(&agents.Reader{Dir: t.TempDir(), Config: t.TempDir(), Terminal: empty{}, Now: time.Now}, watch, token, slog.New(slog.DiscardHandler))
	get := func(path, token string) *httptest.ResponseRecorder {
		r := httptest.NewRequest(http.MethodGet, path, nil)
		r.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		return w
	}
	if w := get("/v1/board", "wrong"); w.Code != http.StatusUnauthorized {
		t.Errorf("wrong token: %d", w.Code)
	}
	if w := get("/v1/board", token); w.Code != http.StatusOK || strings.TrimSpace(w.Body.String()) != `{"sessions":[],"usage":""}` {
		t.Errorf("board: %d %s", w.Code, w.Body)
	}
	for _, c := range []struct {
		v    fixed
		want string
	}{
		{fixed{"3.3a", "3.3a", nil}, "mismatch 0\n"},
		{fixed{"3.5a", "3.3a", nil}, "mismatch 1\n"},
		{fixed{"3.3a", "", errors.New("no server")}, ""},
	} {
		watch.check(context.Background(), c.v)
		if got := get("/metrics", "").Body.String(); !strings.HasSuffix(got, c.want) || c.want == "" && got != "" {
			t.Errorf("%+v: metrics %q", c.v, got)
		}
	}
	watch.checkLogins(context.Background(), func(context.Context) (map[string]int64, error) {
		return map[string]int64{"/home/.claude": 1800000000}, nil
	})
	watch.checkLogins(context.Background(), func(context.Context) (map[string]int64, error) { return nil, errors.New("tmux is away") })
	watch.ticked.Store(1700000000)
	for _, want := range []string{
		"\nclaude_login_expiry_timestamp_seconds{config=\"/home/.claude\"} 1800000000\n",
		"\nagent_server_timers_last_success_timestamp_seconds 1700000000\n",
	} {
		if got := get("/metrics", "").Body.String(); !strings.Contains(got, want) {
			t.Errorf("metrics lack %q: %s", want, got)
		}
	}
	if w := get("/healthz", ""); w.Code != http.StatusOK {
		t.Errorf("healthz: %d", w.Code)
	}
}
