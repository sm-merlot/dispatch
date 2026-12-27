package usage

import (
	"fmt"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"testing"
)

func start(t *testing.T, file string) *Server {
	s := &Server{File: file, Log: slog.New(slog.DiscardHandler)}
	if err := s.Start(); err != nil {
		t.Fatal(err)
	}
	return s
}

func send(s *Server, body string) int {
	w := httptest.NewRecorder()
	s.ServeHTTP(w, httptest.NewRequest("POST", "/v1/usage", strings.NewReader(body)))
	return w.Code
}

func metrics(s *Server) string {
	var w strings.Builder
	s.Metrics(&w)
	return w.String()
}

func TestUsage(t *testing.T) {
	file := filepath.Join(t.TempDir(), "usage.json")
	s := start(t, file)
	if m := metrics(s); !strings.Contains(m, `dispatch_used_total{feature="sticker"} 0`) || !strings.Contains(m, `{system="ios",language="fr"} 0`) {
		t.Errorf("not there from the start:\n%s", m)
	}
	const report = `{"system":"ios","language":"fr","version":"0.78.0","id":"x","counts":{"sticker":3,"game_chess_started":1,"ana@example.net":5,"poll":-4,"gif":99999}}`
	for range 2 {
		if c := send(s, report); c != http.StatusNoContent {
			t.Fatal(c)
		}
	}
	for _, bad := range []string{``, `x`, `{}`, `{"system":"ios"}`, `{"system":"ana","language":"en","version":"0.78.0"}`, `{"system":"ios","language":"xx","version":"0.78.0"}`, `{"system":"ios","language":"fr","version":"ana"}`, `{"system":"ios","language":"fr","version":"0.78.0","counts":{"sticker":"many"}}`} {
		if c := send(s, bad); c != http.StatusBadRequest {
			t.Errorf("%s: %d", bad, c)
		}
	}
	// It is still known after a restart.
	m := metrics(start(t, file))
	for _, want := range []string{`{feature="sticker"} 6`, `{feature="game_chess_started"} 2`, `{feature="poll"} 0`, `{feature="gif"} 2000`, `{system="ios",language="fr"} 2`, `{version="0.78.0",feature="sticker"} 6`} {
		if !strings.Contains(m, want) {
			t.Errorf("no %s in\n%s", want, m)
		}
	}
	if raw, _ := os.ReadFile(file); strings.Contains(string(raw)+m, "ana@") {
		t.Error("kept a name that isn't on the list")
	}
}

func TestServers(t *testing.T) {
	file := filepath.Join(t.TempDir(), "usage.json")
	// From before there were servers in it.
	if err := os.WriteFile(file, []byte(`{"used":{},"reports":{},"versions":{}}`), 0o600); err != nil {
		t.Fatal(err)
	}
	s := start(t, file)
	for _, servers := range []string{`["1a2b"]`, `["1a2b","1a2b","ffff"]`, `["example.org","1A2B","1a2b3c"]`, `null`} {
		if c := send(s, `{"system":"ios","language":"en","version":"0.96.0","servers":`+servers+`}`); c != http.StatusNoContent {
			t.Fatal(servers, c)
		}
	}
	m := metrics(start(t, file))
	if !strings.Contains(m, `{server="1a2b"} 2`) || !strings.Contains(m, `{server="ffff"} 1`) || strings.Count(m, "{server=") != 2 {
		t.Error(m)
	}
	for i := range serversKept {
		s.taken = 0
		send(s, fmt.Sprintf(`{"system":"ios","language":"en","version":"0.96.0","servers":["%04x"]}`, i))
	}
	if n := strings.Count(metrics(s), "{server="); n != serversKept {
		t.Error(n)
	}
}

func TestTooMany(t *testing.T) {
	s := start(t, filepath.Join(t.TempDir(), "usage.json"))
	last := 0
	for range perHour + 1 {
		last = send(s, `{"system":"android","language":"en","version":"0.78.0"}`)
	}
	if last != http.StatusTooManyRequests {
		t.Error(last)
	}
}

func TestOldVersionsGo(t *testing.T) {
	s := start(t, filepath.Join(t.TempDir(), "usage.json"))
	for i := range versionsKept + 2 {
		if c := send(s, fmt.Sprintf(`{"system":"ios","language":"en","version":"0.%d.0","counts":{"gif":1}}`, i+1)); c != http.StatusNoContent {
			t.Fatal(c)
		}
	}
	m := metrics(s)
	if strings.Contains(m, `"0.2.0"`) || !strings.Contains(m, `"0.3.0"`) || !strings.Contains(m, `"0.32.0"`) || !strings.Contains(m, `{feature="gif"} 32`) {
		t.Error(m)
	}
}

// The app counts under these names, and no others.
func TestSameAsApp(t *testing.T) {
	read := func(path, pattern string) (all []string) {
		raw, err := os.ReadFile(filepath.Join("../../../app/lib", path))
		if err != nil {
			t.Fatal(err)
		}
		for _, m := range regexp.MustCompile(pattern).FindAllStringSubmatch(string(raw), -1) {
			all = append(all, m[1])
		}
		return all
	}
	if got := read("games/game.dart", `(?m)^  \w+\('([a-z]+)', ['"]`); !slices.Equal(got, Games) {
		t.Errorf("games: %v", got)
	}
	if got := read("usage/usage.dart", `(?m)^  \w+\('([a-z_]+)'\)`); !slices.Equal(got, Features[:len(Features)-2*len(Games)]) {
		t.Errorf("features: %v", got)
	}
}
