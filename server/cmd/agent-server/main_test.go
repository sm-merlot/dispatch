package main

import (
	"context"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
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
	var asked string
	var refusal error
	does := fakeDoer{&asked, &refusal}
	dir := t.TempDir()
	h := handler(&agents.Reader{Dir: dir, Config: t.TempDir(), Terminal: empty{}, Now: time.Now}, watch, does, token, slog.New(slog.DiscardHandler))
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
	if w := get("/v1/board", token); w.Code != http.StatusBadGateway {
		t.Errorf("without the agents' data: %d %s", w.Code, w.Body)
	}
	if err := os.Mkdir(filepath.Join(dir, "sessions"), 0o755); err != nil {
		t.Fatal(err)
	}
	if w := get("/v1/board", token); w.Code != http.StatusOK || strings.TrimSpace(w.Body.String()) != `{"sessions":[],"usage":"","version":"dev"}` {
		t.Errorf("board: %d %s", w.Code, w.Body)
	}
	if w := get("/v1/agent-server/changelog", token); w.Code != http.StatusOK || !strings.Contains(w.Body.String(), "# agent-server") {
		t.Errorf("changelog: %d", w.Code)
	}
	if w := get("/v1/agent-server/changelog", "wrong"); w.Code != http.StatusUnauthorized {
		t.Errorf("changelog without a token: %d", w.Code)
	}
	for _, c := range []struct {
		v    fixed
		want string
	}{
		{fixed{"3.3a", "3.3a", nil}, "mismatch 0\n"},
		{fixed{"3.5a", "3.3a", nil}, "mismatch 1\n"},
		{fixed{"3.3a", "", errors.New("no server")}, ""}, // left out
	} {
		watch.check(context.Background(), c.v)
		if got := get("/metrics", "").Body.String(); !strings.Contains(got, c.want) || c.want == "" && strings.Contains(got, "mismatch") {
			t.Errorf("%+v: metrics %q", c.v, got)
		}
	}
	watch.checkLogins(context.Background(), func(context.Context) (map[string]int64, error) {
		return map[string]int64{"/home/.claude": 1800000000}, nil
	})
	watch.checkLogins(context.Background(), func(context.Context) (map[string]int64, error) { return nil, errors.New("tmux is away") })
	watch.ticked.Store(1700000000)
	for path, text := range map[string]string{
		"sessions/demo/session.json": `{}`, "sessions/quiet/session.json": `{}`,
		"claude-usage/home.json": fmt.Sprintf(`{"five_hour":{"used_percentage":32,"resets_at":%d},"at":%d}`, time.Now().Unix()+99, time.Now().Unix()),
	} {
		if err := os.MkdirAll(filepath.Dir(filepath.Join(dir, path)), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(filepath.Join(dir, path), []byte(text), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	for _, want := range []string{
		"\nclaude_login_expiry_timestamp_seconds{config=\"/home/.claude\"} 1800000000\n",
		"\nagent_server_agents{state=\"working\"} 0\nagent_server_agents{state=\"idle\"} 0\nagent_server_agents{state=\"background\"} 0\nagent_server_agents{state=\"closed\"} 2\n",
		"\nagent_server_agent_working{agent=\"demo\"} 0\nagent_server_agent_working{agent=\"quiet\"} 0\n",
		"\nagent_server_agent_messages_total{agent=\"demo\",direction=\"sent\"} 2\nagent_server_agent_messages_total{agent=\"demo\",direction=\"received\"} 1\n",
		"{agent=\"gone\",direction=\"received\"} 1\nagent_server_agent_messages_total{agent=\"quiet\",direction=\"sent\"} 0\n",
		"\nclaude_usage_ratio{account=\"home\",window=\"five_hour\"} 0.32\n",
		"\nagent_server_build_info{version=\"dev\"} 1\n",
		"\nagent_server_timers_last_success_timestamp_seconds 1700000000\n",
	} {
		if got := get("/metrics", "").Body.String(); !strings.Contains(got, want) {
			t.Errorf("metrics lack %q: %s", want, got)
		}
	}
	for err, want := range map[error]int{nil: 202, agents.ErrUnknown: 404, agents.ErrClosed: 409, errors.New("a detail"): 502} {
		refusal = err
		for tok, want := range map[string]int{token: want, "wrong": 401} {
			asked = ""
			r := httptest.NewRequest(http.MethodPost, "/v1/agents/demo/wrapup", nil)
			r.Header.Set("Authorization", "Bearer "+tok)
			w := httptest.NewRecorder()
			h.ServeHTTP(w, r)
			if w.Code != want || (asked == "demo") != (tok == token) || strings.Contains(w.Body.String(), "detail") {
				t.Errorf("%v, token %q: %d %s, asked %q", err, tok, w.Code, w.Body, asked)
			}
		}
	}
	for _, c := range []struct {
		path, body string
		err        error
		want       int
		says       string
	}{
		{"messages", `{"text":"hi"}`, nil, 200, `{"result":"→ demo: hi"}`},
		{"edit", `{"mark":"[#1]","text":"[#1] hi","unread":true}`, nil, 200, `{"result":"→ demo: [#1] hi true"}`},
		{"edit", `{"mark":"[#1]","text":"[#1] hi"}`, agents.ErrDone, 409, "already dealt with"},
		{"messages", `{"text":" "}`, nil, 400, ""},
		{"messages", `hi`, nil, 400, ""},
		{"messages", `{"text":"hi"}`, agents.ErrUnknown, 404, ""},
		{"messages", `{"text":"hi"}`, fmt.Errorf("%w: a detail", agents.ErrNotRun), 503, "nothing was done"},
		{"messages", `{"text":"hi"}`, errors.New("a detail"), 502, "not known"},
		{"answer", `{"answer":"yes"}`, nil, 200, `{"result":"yes"}`},
		{"answer", `{"answer":"yes"}`, agents.ErrNoPrompt, 409, "not on a permission prompt"},
		{"answer", `{"answer":"yes"}`, agents.NoOption("answer 1 or 2"), 422, "answer 1 or 2"},
	} {
		refusal = c.err
		for tok, want := range map[string]int{token: c.want, "wrong": 401} {
			r := httptest.NewRequest(http.MethodPost, "/v1/agents/demo/"+c.path, strings.NewReader(c.body))
			r.Header.Set("Authorization", "Bearer "+tok)
			w := httptest.NewRecorder()
			h.ServeHTTP(w, r)
			if w.Code != want || strings.Contains(w.Body.String(), "detail") || tok == token && !strings.Contains(w.Body.String(), c.says) {
				t.Errorf("%s %s, %v: %d %s", c.path, c.body, c.err, w.Code, w.Body)
			}
		}
	}
	for err, want := range map[error]int{nil: 202, agents.ErrNotWorking: 409, agents.ErrUnknown: 404} {
		refusal = err
		for tok, want := range map[string]int{token: want, "wrong": 401} {
			r := httptest.NewRequest(http.MethodPost, "/v1/agents/demo/stop", nil)
			r.Header.Set("Authorization", "Bearer "+tok)
			w := httptest.NewRecorder()
			h.ServeHTTP(w, r)
			if w.Code != want {
				t.Errorf("stop, %v: %d %s", err, w.Code, w.Body)
			}
		}
	}
	// demo is closed, nobody unknown.
	for path, want := range map[string]int{"demo/steps": 409, "demo/steps/x?sub=y": 409, "nobody/steps": 404} {
		if w := get("/v1/agents/"+path, token); w.Code != want {
			t.Errorf("%s: %d %s", path, w.Code, w.Body)
		}
		if w := get("/v1/agents/"+path, "wrong"); w.Code != 401 {
			t.Errorf("%s without the token: %d", path, w.Code)
		}
	}
	if w := get("/healthz", ""); w.Code != http.StatusOK {
		t.Errorf("healthz: %d", w.Code)
	}
}

type fakeDoer struct {
	asked   *string
	refusal *error
}

func (d fakeDoer) Ask(_ context.Context, name string) error { *d.asked = name; return *d.refusal }
func (d fakeDoer) Deliver(_ context.Context, name, text string) (string, error) {
	return "→ " + name + ": " + text, *d.refusal
}
func (d fakeDoer) Press(_ context.Context, _, answer string) (string, error) {
	return answer, *d.refusal
}
func (d fakeDoer) Send(_ context.Context, l agents.Letter) (string, error) {
	return "sent to " + l.To, *d.refusal
}
func (d fakeDoer) Wrapped(_ context.Context, l agents.Leaving) (string, error) {
	return l.Outcome, *d.refusal
}

func (d fakeDoer) Open(_ context.Context, o agents.Opening) (string, error) {
	return o.Name, *d.refusal
}
func (d fakeDoer) Shut(_ context.Context, name string) (string, error) { return name, *d.refusal }
func (d fakeDoer) Claim(_ context.Context, c agents.Claim) (string, error) {
	return c.Name, *d.refusal
}
func (d fakeDoer) Remove(_ context.Context, l agents.Removal) (string, error) {
	return l.Name, *d.refusal
}

func (d fakeDoer) Begin(_ context.Context, name, text string) (string, error) {
	return "→ " + name + " (new): " + text, *d.refusal
}
func (d fakeDoer) Seen(_ context.Context, name string, since int64) ([]string, error) {
	return []string{fmt.Sprint(name, " ", since)}, *d.refusal
}
func (d fakeDoer) Edit(_ context.Context, name string, c agents.Correction) (string, error) {
	return fmt.Sprint("→ ", name, ": ", c.Text, " ", c.Unread), *d.refusal
}
func (d fakeDoer) Halt(_ context.Context, name string) error { *d.asked = name; return *d.refusal }
func (d fakeDoer) PutQuestions(_ context.Context, q agents.Asking) (agents.Outcome, error) {
	return agents.Outcome{Answers: map[string]string{q.Questions[0].Text: "Red"}}, *d.refusal
}
func (fakeDoer) Asked(string) *agents.Asking { return nil }
func (d fakeDoer) Reply(name, id string, _ map[string]string) error {
	*d.asked = name + " " + id
	return *d.refusal
}
func (fakeDoer) Exchanged() map[string]agents.Exchange {
	return map[string]agents.Exchange{"demo": {Sent: 2, Received: 1}, "gone": {Received: 1}}
}
func (d fakeDoer) Reminders() ([]agents.Reminder, error) {
	return []agents.Reminder{{ID: 1, Text: *d.asked, At: 5, Notify: true}}, nil
}
func (d fakeDoer) PutReminder(id int, r agents.Reminder) error {
	*d.asked = fmt.Sprint(id, " ", r.Text)
	return *d.refusal
}
func (d fakeDoer) DropReminder(id int) error { *d.asked = fmt.Sprint(id, " gone"); return *d.refusal }
func (d fakeDoer) Remind(_ context.Context, w agents.Reminding) (string, error) {
	return w.Text, *d.refusal
}
func (fakeDoer) Settle(context.Context) error           { return nil }
func (d fakeDoer) List(context.Context) (string, error) { return "demo", *d.refusal }
func (d fakeDoer) SetLine(_ context.Context, n agents.Note) (string, error) {
	return n.Text, *d.refusal
}
func (d fakeDoer) SetTitle(_ context.Context, n agents.Note) (string, error) {
	return n.Text, *d.refusal
}

func TestReminders(t *testing.T) {
	token := strings.Repeat("x", 32)
	log := slog.New(slog.DiscardHandler)
	var asked string
	var refusal error
	h := handler(&agents.Reader{}, &watch{log: log}, fakeDoer{&asked, &refusal}, token, log)
	do := func(method, path, token string) *httptest.ResponseRecorder {
		r := httptest.NewRequest(method, path, strings.NewReader(`{"text":"Bins"}`))
		r.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		return w
	}
	for route, want := range map[string]string{
		"GET /v1/reminders": "", "POST /v1/reminders": "0 Bins", "PUT /v1/reminders/3": "3 Bins", "DELETE /v1/reminders/3": "3 gone",
	} {
		asked = ""
		method, path, _ := strings.Cut(route, " ")
		if w := do(method, path, "wrong"); w.Code != 401 || asked != "" {
			t.Errorf("%s with a wrong token: %d, asked %q", route, w.Code, asked)
		}
		list := fmt.Sprintf(`{"reminders":[{"id":1,"text":%q,"set":0,"at":5,"start":false,"notify":true}]}`, want)
		if w := do(method, path, token); w.Code != 200 || strings.TrimSpace(w.Body.String()) != list {
			t.Errorf("%s: %d %s", route, w.Code, w.Body)
		}
	}
	if w := do("PUT", "/v1/reminders/0", token); w.Code != 400 {
		t.Errorf("number 0: %d", w.Code)
	}
	refusal = agents.Refusal("that time is over")
	if w := do("POST", "/v1/reminders", token); w.Code != 422 || strings.TrimSpace(w.Body.String()) != "that time is over" {
		t.Errorf("refused: %d %s", w.Code, w.Body)
	}
}

// Agents reach the server without a token: only for what they do
// among themselves.
func TestSocket(t *testing.T) {
	path := filepath.Join(t.TempDir(), "agents.sock")
	if l, err := net.Listen("unix", path); err != nil {
		t.Fatal(err)
	} else {
		l.(*net.UnixListener).SetUnlinkOnClose(false)
		l.Close() // left behind
	}
	l, err := socket(path)
	if err != nil {
		t.Fatal(err)
	}
	if i, err := os.Stat(path); err != nil || i.Mode().Perm() != 0o600 {
		t.Errorf("%v, %v", i, err)
	}
	var asked string
	var refusal error
	s := &http.Server{Handler: between(fakeDoer{&asked, &refusal}, slog.New(slog.DiscardHandler))}
	go s.Serve(l)
	defer s.Close()
	c := &http.Client{Transport: &http.Transport{DialContext: func(context.Context, string, string) (net.Conn, error) { return net.Dial("unix", path) }}}
	post := func(path string) int {
		r, err := c.Post("http://agents"+path, "application/json", strings.NewReader(`{"to":"demo","text":"hi"}`))
		if err != nil {
			t.Fatal(err)
		}
		defer r.Body.Close()
		return r.StatusCode
	}
	for path, want := range map[string]int{"/v1/send": 200, "/v1/wrapped": 200, "/v1/open": 200, "/v1/close": 200, "/v1/claim": 200, "/v1/remove": 200, "/v1/list": 200, "/v1/line": 200, "/v1/title": 200, "/v1/remind": 200, "/v1/reminders": 404, "/v1/agents/demo/answer": 404, "/v1/agents/demo/messages": 404, "/v1/agents/demo/open": 404, "/v1/agents/demo/seen": 404, "/v1/agents/demo/wrapup": 404, "/v1/agents/demo/reply": 404} {
		if got := post(path); got != want {
			t.Errorf("%s: %d", path, got)
		}
	}
	r, err := c.Post("http://agents/v1/ask", "application/json", strings.NewReader(`{"id":"q1","pane":"%1","questions":[{"question":"Which?","options":[{"label":"Red"}]}]}`))
	if err != nil {
		t.Fatal(err)
	}
	defer r.Body.Close()
	if b, _ := io.ReadAll(r.Body); r.StatusCode != 200 || strings.TrimSpace(string(b)) != `{"answers":{"Which?":"Red"}}` {
		t.Errorf("ask: %d %s", r.StatusCode, b)
	}
	refusal = agents.Refusal("that is you")
	if got := post("/v1/send"); got != 422 {
		t.Errorf("refused: %d", got)
	}
}
