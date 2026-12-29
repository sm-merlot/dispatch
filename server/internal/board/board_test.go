package board

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/sm-merlot/dispatch/server/internal/projects"
)

const boardJSON = `{"sessions":[
 {"name":"zeta","title":"Zeta","state":"working","idle":"","status":"Building","since":100,"wrapup_at":null,"wrapup_sent":null},
 {"name":"old","title":"Old","state":"closed","idle":"2h","status":"","since":50,"wrapup_at":null,"wrapup_sent":null,"wrapped":{"at":49,"outcome":"done","note":"Nothing left"}},
 {"name":"alpha","title":"alpha","state":"idle","idle":"3m","status":"Done","since":200,"wrapup_at":2900,"wrapup_sent":null},
 {"name":"bg","title":"Bg","state":"background","idle":"1m","status":""},
 {"name":"general","title":"General","state":"closed","idle":"","status":""}],
 "alerts":"text","usage":"Claude: 5h 5%"}`

func TestParseBoard(t *testing.T) {
	a, err := parseBoard([]byte(boardJSON))
	if err != nil {
		t.Fatal(err)
	}
	got, usage := a.Sessions, a.Usage
	var names []string
	for _, s := range got {
		names = append(names, s.Name)
	}
	if want := "general alpha bg zeta old"; strings.Join(names, " ") != want {
		t.Errorf("order %v, want %s", names, want)
	}
	if a := got[1]; a.State != Idle || a.Since != 200 || a.WrapupAt != 2900 {
		t.Errorf("alpha: %+v", a)
	}
	if b := got[2]; b.State != Busy || !b.Background || b.Since != 0 {
		t.Errorf("bg (board without times): %+v", b)
	}
	if w := string(got[4].Wrapped); w != `{"at":49,"outcome":"done","note":"Nothing left"}` || got[1].Wrapped != nil {
		t.Errorf("wrapped: %s", w)
	}
	if got[4].State != Offline || usage != "Claude: 5h 5%" {
		t.Errorf("old %+v, usage %q", got[4], usage)
	}
	for _, bad := range []string{"", "{}", "oops"} {
		if _, err := parseBoard([]byte(bad)); err == nil {
			t.Errorf("%q: no error", bad)
		}
	}
}

func TestAlertmanager(t *testing.T) {
	status := http.StatusOK
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if q := r.URL.Query(); q.Get("silenced") != "false" || q.Get("inhibited") != "false" {
			t.Errorf("query %s", r.URL.RawQuery)
		}
		w.WriteHeader(status)
		io.WriteString(w, `[
		 {"fingerprint":"a","startsAt":"2026-12-23T08:00:00Z","labels":{"alertname":"Disk","severity":"warning","namespace":"nas"},"annotations":{"summary":"Disk filling"}},
		 {"fingerprint":"w","startsAt":"2026-12-23T08:00:00Z","labels":{"alertname":"Watchdog","severity":"none"},"annotations":{}},
		 {"fingerprint":"b","startsAt":"2026-12-23T09:00:00Z","labels":{"alertname":"Newer","severity":"warning"},"annotations":{}},
		 {"fingerprint":"c","startsAt":"2026-12-22T09:00:00Z","labels":{"alertname":"Down","severity":"critical"},"annotations":{}}]`)
	}))
	defer srv.Close()
	read := Alertmanager(srv.URL+"/", srv.Client())
	got, err := read(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	if len(got) != 3 || got[0].Name != "Down" || got[1].Name != "Newer" || got[2].Summary != "Disk filling" {
		t.Errorf("got %+v", got)
	}
	status = http.StatusBadGateway
	if _, err := read(t.Context()); err == nil {
		t.Error("502 gave no error")
	}
}

func newHub(sessions SessionReader, alerts AlertReader) *Hub {
	return &Hub{Sessions: sessions, Alerts: alerts, Log: slog.New(slog.DiscardHandler),
		Fast: 5 * time.Millisecond, Slow: time.Hour, Timeout: time.Second}
}

const token = "0123456789abcdef0123456789abcdef"

func TestTokenRequired(t *testing.T) {
	srv := httptest.NewServer(Handler(newHub(nil, nil), token, time.Hour))
	defer srv.Close()
	for path, want := range map[string]int{"/healthz": 200, "/v1/board": 401, "/v1/stream": 401} {
		for _, auth := range []string{"", "Bearer ", "Bearer wrong", token} {
			req, _ := http.NewRequest("GET", srv.URL+path, nil)
			req.Header.Set("Authorization", auth)
			resp, err := http.DefaultClient.Do(req)
			if err != nil {
				t.Fatal(err)
			}
			resp.Body.Close()
			if resp.StatusCode != want {
				t.Errorf("%s with %q: %d, want %d", path, auth, resp.StatusCode, want)
			}
		}
	}
}

// Without an Alertmanager the agents are read all the same, and the apps know
// that there are no alerts to wait for.
func TestWithoutAlerts(t *testing.T) {
	hub := newHub(func(context.Context) (Agents, error) {
		return Agents{Sessions: []Session{{Name: "general"}}}, nil
	}, nil)
	ctx, cancel := context.WithTimeout(t.Context(), 5*time.Second)
	defer cancel()
	go hub.Run(ctx)
	for len(hub.Snapshot().Sessions) == 0 {
		if ctx.Err() != nil {
			t.Fatal("the agents were not read")
		}
		time.Sleep(time.Millisecond)
	}
	if s := hub.Snapshot(); !s.NoAlerts || s.Alerts == nil || s.AlertsSource.Error != "" {
		t.Errorf("without alerts: %+v", s)
	}
	if newHub(nil, func(context.Context) ([]Alert, error) { return nil, nil }).Snapshot().NoAlerts {
		t.Error("with an Alertmanager there can be alerts")
	}
}

// The stream sends the board on connecting and after a change; a source that
// fails keeps its last data, marked, without touching the other source.
func TestStream(t *testing.T) {
	var step atomic.Int32
	hub := newHub(func(context.Context) (Agents, error) {
		switch step.Load() {
		case 0:
			return Agents{[]Session{{Name: "general", State: Busy}}, "", ""}, nil
		case 1:
			return Agents{[]Session{{Name: "general", State: Idle, WrapupAt: 99}}, "", ""}, nil
		}
		return Agents{}, errors.New("secret detail")
	}, func(context.Context) ([]Alert, error) { return []Alert{{ID: "a", Name: "Disk"}}, nil })
	ctx, cancel := context.WithTimeout(t.Context(), 5*time.Second)
	defer cancel()
	go hub.Run(ctx)
	srv := httptest.NewServer(Handler(hub, token, time.Hour))
	defer srv.Close()
	req, _ := http.NewRequestWithContext(ctx, "GET", srv.URL+"/v1/stream", nil)
	req.Header.Set("Authorization", "Bearer "+token)
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer resp.Body.Close()
	lines := bufio.NewScanner(resp.Body)
	until := func(what string, ok func(Snapshot) bool) Snapshot {
		for lines.Scan() {
			data, found := strings.CutPrefix(lines.Text(), "data: ")
			if !found {
				continue
			}
			var s Snapshot
			if err := json.Unmarshal([]byte(data), &s); err != nil {
				t.Fatal(err)
			}
			if ok(s) {
				return s
			}
		}
		t.Fatalf("stream ended before: %s", what)
		return Snapshot{}
	}
	until("busy", func(s Snapshot) bool {
		return len(s.Sessions) == 1 && s.Sessions[0].State == Busy && len(s.Alerts) == 1
	})
	step.Store(1)
	until("idle", func(s Snapshot) bool { return s.Sessions[0].State == Idle && s.Sessions[0].WrapupAt == 99 })
	step.Store(2)
	s := until("error", func(s Snapshot) bool { return s.SessionsSource.Error != "" })
	if s.Sessions[0].State != Idle || s.SessionsSource.At == 0 || s.AlertsSource.Error != "" || s.Now == 0 {
		t.Errorf("after a failure: %+v", s)
	}
	if strings.Contains(s.SessionsSource.Error, "secret") {
		t.Error("error detail sent to the app")
	}
}

// Nothing changed: nothing sent, though the board is read again and again.
func TestNoEventWithoutChange(t *testing.T) {
	var reads atomic.Int32
	hub := newHub(func(context.Context) (Agents, error) {
		reads.Add(1)
		return Agents{[]Session{{Name: "general"}}, "", ""}, nil
	}, func(context.Context) ([]Alert, error) { return []Alert{}, nil })
	go hub.Run(t.Context())
	ch, stop := hub.Subscribe()
	defer stop()
	for reads.Load() < 3 {
		time.Sleep(time.Millisecond)
	}
	select { // the first reads
	case <-ch:
	default:
	}
	for n := reads.Load(); reads.Load() < n+5; {
		time.Sleep(time.Millisecond)
	}
	select {
	case <-ch:
		t.Error("woken without a change")
	default:
	}
}

func TestReleases(t *testing.T) {
	names := `{"results":[{"name":"latest"},{"name":"app-0.9.0"},{"name":"300a38e"},{"name":"0.9.2"},{"name":"0.10.0"},{"name":"app-0.8.0"},{"name":"0.10.0-rc1"},{"name":"1234567"}]}`
	status := http.StatusOK
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(status)
		io.WriteString(w, names)
	}))
	defer srv.Close()
	h := newHub(nil, nil)
	h.Releases = ImageTags(srv.URL, srv.Client())
	h.readReleases(t.Context())
	check := func() {
		t.Helper()
		if s := h.Snapshot(); s.ServerLatest != "0.10.0" || s.AppLatest != "0.9.0" {
			t.Errorf("server %q, app %q", s.ServerLatest, s.AppLatest)
		}
	}
	check()
	status = http.StatusTooManyRequests
	h.readReleases(t.Context())
	check() // what it knew
	// The agent server's come from an image of its own.
	other := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		io.WriteString(w, `{"results":[{"name":"0.8.0"},{"name":"0.9.0"}]}`)
	}))
	defer other.Close()
	h.AgentReleases = ImageTags(other.URL, other.Client())
	h.readReleases(t.Context())
	check()
	if s := h.Snapshot(); s.AgentLatest != "0.9.0" {
		t.Errorf("agent server %q", s.AgentLatest)
	}
}

func TestProjectsHaveTheirAgents(t *testing.T) {
	h := &Hub{
		Helps: map[string]string{"charts": "home"},
		snap: Snapshot{
			Sessions: []Session{{Name: "charts"}, {Name: "home"}, {Name: "stitches"}, {Name: "general"}},
			Projects: []projects.Project{{Repo: "home"}, {Repo: "Stitches"}, {Repo: "ci"}},
		},
	}
	s := h.Snapshot()
	if s.Projects[0].Agent != "home" || s.Projects[1].Agent != "stitches" || s.Projects[2].Agent != "" {
		t.Errorf("projects %+v", s.Projects)
	}
	if s.Sessions[0].Repo != "home" || s.Sessions[1].Repo != "" {
		t.Errorf("sessions %+v", s.Sessions)
	}
	if h.snap.Projects[0].Agent != "" || h.snap.Sessions[0].Repo != "" {
		t.Error("changed what it keeps")
	}
}

func TestSites(t *testing.T) {
	h := &Hub{
		Sites: map[string][]string{"shop": {"https://shop.example.org", "https://example.com"}, "charts": {"https://charts.example.org"}},
		Helps: map[string]string{"charts": "home"},
		snap: Snapshot{
			Sessions: []Session{{Name: "charts"}, {Name: "shop"}, {Name: "blog"}, {Name: "home"}},
			Projects: []projects.Project{{Repo: "home"}, {Repo: "Shop", Sites: []string{"https://old.example.org"}}, {Repo: "blog", Sites: []string{"https://blog.example.org"}}},
		},
	}
	s := h.Snapshot()
	got := fmt.Sprint(s.Sessions[0].Sites, s.Sessions[1].Sites, s.Sessions[2].Sites, s.Sessions[3].Sites, s.Projects[0].Sites, s.Projects[1].Sites, s.Projects[2].Sites)
	want := "[https://charts.example.org] [https://shop.example.org https://example.com] [https://blog.example.org] [] [] [https://shop.example.org https://example.com] [https://blog.example.org]"
	if got != want {
		t.Errorf("got %s", got)
	}
	if h.snap.Projects[1].Sites[0] != "https://old.example.org" {
		t.Error("changed what it keeps")
	}
	h.snap.Projects = nil
	if s := h.Snapshot(); len(s.Sessions[0].Sites) != 1 {
		t.Error("an agent has them without any project, too")
	}
}

func TestAccounts(t *testing.T) {
	ask := func(accounts []string, account string) (int, string) {
		mux := http.NewServeMux()
		mux.Handle("GET /v1/chat/accounts/{account}", Accounts(accounts))
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, httptest.NewRequest(http.MethodGet, "/v1/chat/accounts/"+account, nil))
		return w.Code, strings.TrimSpace(w.Body.String())
	}
	known := []string{"sam@example.org"}
	for _, c := range []struct {
		accounts []string
		account  string
		code     int
		body     string
	}{
		{known, "sam@example.org", 200, `{"agents":true}`},
		{known, "Sam%40example.org", 200, `{"agents":true}`},
		{known, "test@example.org", 200, `{"agents":false}`},
		{nil, "sam@example.org", 404, "404 page not found"},
	} {
		if code, body := ask(c.accounts, c.account); code != c.code || body != c.body {
			t.Errorf("%s of %v: %d %s", c.account, c.accounts, code, body)
		}
	}
}
