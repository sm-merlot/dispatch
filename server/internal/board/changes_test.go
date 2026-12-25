package board

import (
	"encoding/base64"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestAppChanges(t *testing.T) {
	latest, asked := "", 0
	label := base64.StdEncoding.EncodeToString([]byte("## 0.9.0\n\n- One, two.\n"))
	mux := http.NewServeMux()
	mux.HandleFunc("GET /token", func(w http.ResponseWriter, r *http.Request) {
		asked++
		if r.FormValue("scope") != "repository:me/it:pull" {
			t.Errorf("scope %q", r.FormValue("scope"))
		}
		io.WriteString(w, `{"token":"t"}`)
	})
	with := func(body string) http.HandlerFunc {
		return func(w http.ResponseWriter, r *http.Request) {
			if r.Header.Get("Authorization") != "Bearer t" {
				t.Errorf("%s without the token", r.URL)
			}
			io.WriteString(w, body)
		}
	}
	mux.HandleFunc("GET /v2/me/it/manifests/app-0.9.0", with(`{"config":{"digest":"sha256:a"}}`))
	mux.HandleFunc("GET /v2/me/it/manifests/app-0.8.0", with(`{"config":{"digest":"sha256:b"}}`))
	mux.HandleFunc("GET /v2/me/it/blobs/sha256:a", with(fmt.Sprintf(`{"config":{"Labels":{"app.changelog":%q}}}`, label)))
	mux.HandleFunc("GET /v2/me/it/blobs/sha256:b", with(`{"config":{}}`))
	hub := httptest.NewServer(mux)
	defer hub.Close()
	a := &AppChanges{Auth: hub.URL, Registry: hub.URL, Image: "me/it", Client: hub.Client(), Latest: func() string { return latest }, Log: slog.New(slog.DiscardHandler)}
	get := func(version string) string {
		latest = version
		w := httptest.NewRecorder()
		a.ServeHTTP(w, httptest.NewRequest(http.MethodGet, "/v1/app/changelog", nil))
		return fmt.Sprint(w.Code, " ", strings.TrimSpace(w.Body.String()))
	}
	for _, c := range [][2]string{
		{"", "404 the newest version is not known"},
		{"0.9.0", `200 {"changelog":"## 0.9.0\n\n- One, two.\n"}`},
		{"0.9.0", `200 {"changelog":"## 0.9.0\n\n- One, two.\n"}`}, // kept
		{"0.8.0", `200 {"changelog":""}`},
		{"0.7.0", "502 what changed can't be read"},
	} {
		if got := get(c[0]); got != c[1] {
			t.Errorf("%s: %s", c[0], got)
		}
	}
	if asked != 3 {
		t.Errorf("asked %d times", asked)
	}
}
