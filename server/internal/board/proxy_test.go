package board

import (
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestAgentProxy(t *testing.T) {
	status, asked, got := 0, "", ""
	agents := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Authorization") != "Bearer inner" {
			t.Errorf("token %q", r.Header.Get("Authorization"))
		}
		asked = r.Method + " " + r.URL.RequestURI()
		b, _ := io.ReadAll(r.Body)
		got = string(b)
		w.WriteHeader(status)
		io.WriteString(w, "it was already asked")
	}))
	defer agents.Close()
	news := 0
	mux := http.NewServeMux()
	u := &AgentProxy{URL: agents.URL + "/", Token: "inner", Client: agents.Client(), Log: slog.New(slog.DiscardHandler), Done: func() { news++ }}
	mux.Handle("POST /v1/agents/{name}/wrapup", RequireToken("outer", u))
	mux.Handle("GET /v1/agents/{name}/steps/{id}", RequireToken("outer", u))
	post := func(path, token string) *httptest.ResponseRecorder {
		r := httptest.NewRequest(http.MethodPost, path, nil)
		r.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		return w
	}
	if w := post("/v1/agents/demo/wrapup", "inner"); w.Code != 401 || asked != "" {
		t.Errorf("wrong token: %d, asked %q", w.Code, asked)
	}
	for in, want := range map[int]int{202: 202, 404: 404, 409: 409, 422: 422, 503: 503, 401: 502, 500: 502} {
		status, news = in, 0
		w := post("/v1/agents/demo/wrapup", "outer")
		if w.Code != want || (news == 1) != (in == 202) || (want == 409) != strings.Contains(w.Body.String(), "already asked") && want != 404 && want != 422 && want != 503 {
			t.Errorf("%d: %d %q, news %d", in, w.Code, w.Body, news)
		}
	}
	// A name stays one part of the path.
	if post("/v1/agents/a%2Fb/wrapup", "outer"); asked != "POST /v1/agents/a%2Fb/wrapup" {
		t.Errorf("asked %q", asked)
	}
	// What it answers comes through; only what is known goes there.
	status = 200
	r := httptest.NewRequest(http.MethodGet, "/v1/agents/demo/steps/t1?sub=a%26b&x=y", nil)
	r.Header.Set("Authorization", "Bearer outer")
	w := httptest.NewRecorder()
	mux.ServeHTTP(w, r)
	if w.Code != 200 || w.Body.String() != "it was already asked" || asked != "GET /v1/agents/demo/steps/t1?sub=a%26b" {
		t.Errorf("steps: %d %q, asked %q", w.Code, w.Body, asked)
	}
	// What the app says goes along.
	status = 202
	r = httptest.NewRequest(http.MethodPost, "/v1/agents/demo/wrapup", strings.NewReader(`{"id":"1"}`))
	r.Header.Set("Authorization", "Bearer outer")
	if mux.ServeHTTP(httptest.NewRecorder(), r); got != `{"id":"1"}` {
		t.Errorf("passed on %q", got)
	}
	agents.Close()
	if w := post("/v1/agents/demo/wrapup", "outer"); w.Code != 502 {
		t.Errorf("no agent server: %d", w.Code)
	}
}

func TestAgentSessions(t *testing.T) {
	status := http.StatusOK
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/v1/board" || r.Header.Get("Authorization") != "Bearer secret" {
			t.Errorf("%s with %q", r.URL, r.Header.Get("Authorization"))
		}
		w.WriteHeader(status)
		io.WriteString(w, `{"sessions":[{"name":"home","title":"Home","state":"idle","since":5}],"usage":"5h","version":"0.9.0 (abc)"}`)
	}))
	defer srv.Close()
	read := AgentSessions(srv.URL+"/", "secret", srv.Client())
	a, err := read(t.Context())
	if s := a.Sessions; err != nil || len(s) != 1 || s[0].State != Idle || s[0].Since != 5 || a.Usage != "5h" || a.Version != "0.9.0 (abc)" {
		t.Errorf("%+v, %v", a, err)
	}
	status = http.StatusBadGateway
	if _, err := read(t.Context()); err == nil {
		t.Error("no error")
	}
}
