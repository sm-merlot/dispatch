package main

import (
	"context"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/sm-merlot/dispatch/server/internal/agents"
)

type empty struct{}

func (empty) Panes(context.Context) ([]agents.Pane, error)              { return nil, nil }
func (empty) Procs(context.Context, []int) (map[int]agents.Proc, error) { return nil, nil }

func TestHandler(t *testing.T) {
	token := strings.Repeat("x", 32)
	h := handler(&agents.Reader{Dir: t.TempDir(), Config: t.TempDir(), Terminal: empty{}, Now: time.Now}, token, slog.New(slog.DiscardHandler))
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
	if w := get("/healthz", ""); w.Code != http.StatusOK {
		t.Errorf("healthz: %d", w.Code)
	}
}
