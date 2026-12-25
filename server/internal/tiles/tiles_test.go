package tiles

import (
	"encoding/json"
	"fmt"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

func TestTiles(t *testing.T) {
	var asked atomic.Int32
	var last atomic.Pointer[http.Request]
	status := 200
	osm := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		asked.Add(1)
		last.Store(r)
		time.Sleep(20 * time.Millisecond)
		w.Header().Set("Cache-Control", "max-age=1000")
		w.Header().Set("ETag", `"a"`)
		if r.Header.Get("If-None-Match") == `"a"` && status == 200 {
			w.WriteHeader(304)
			return
		}
		w.WriteHeader(status)
		fmt.Fprint(w, "\x89PNG "+r.URL.Path+strings.Repeat("x", 1000))
	}))
	defer osm.Close()
	s := &Server{Dir: t.TempDir(), Most: 5000, KeyFile: filepath.Join(t.TempDir(), "key"), Agent: "Test/1", Client: osm.Client(), Log: slog.New(slog.DiscardHandler), url: osm.URL}
	if err := s.Start(); err != nil {
		t.Fatal(err)
	}
	mux := http.NewServeMux()
	mux.Handle("GET /v1/tiles/{z}/{x}/{y}", s)
	get := func(path string, end time.Time, wrong string) *httptest.ResponseRecorder {
		r := httptest.NewRequest("GET", "/v1/tiles/"+path, nil)
		name := fmt.Sprint(end.Unix())
		r.SetBasicAuth(name, s.password(name)+wrong)
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		return w
	}
	soon := time.Now().Add(time.Hour)
	if a, b := get("3/1/2", soon, "wrong").Code, get("3/1/2", time.Now().Add(-time.Minute), "").Code; a != 401 || b != 401 || asked.Load() != 0 {
		t.Error("let in", a, b)
	}
	for _, no := range []string{"3/8/0", "20/1/1", "-1/0/0", "3/a/1", "3/1/..%2f..%2fx"} {
		if c := get(no, soon, "").Code; c != 404 {
			t.Error(no, c)
		}
	}

	// The password that is given out, also after a restart.
	var given struct {
		Username, Password string
		Expires            int64
	}
	w := httptest.NewRecorder()
	s.Password(w, httptest.NewRequest("GET", "/", nil))
	if err := json.Unmarshal(w.Body.Bytes(), &given); err != nil || time.Until(time.Unix(given.Expires, 0)) < 23*time.Hour {
		t.Error(err, given)
	}
	s.key = nil
	if err := s.readKey(); err != nil {
		t.Fatal(err)
	}
	r := httptest.NewRequest("GET", "/", nil)
	r.SetBasicAuth(given.Username, given.Password)
	if !s.allowed(r) {
		t.Error("its own password is refused")
	}

	// Many at once, and again: asked once.
	var wg sync.WaitGroup
	for range 8 {
		wg.Go(func() {
			if w := get("3/1/2", soon, ""); w.Code != 200 || !strings.HasPrefix(w.Body.String(), "\x89PNG /3/1/2.png") {
				t.Error(w.Code)
			}
		})
	}
	wg.Wait()
	if w := get("3/1/2", soon, ""); asked.Load() != 1 || last.Load().Header.Get("User-Agent") != "Test/1" || !strings.HasPrefix(w.Header().Get("Cache-Control"), "private, max-age=9") {
		t.Error(asked.Load(), w.Header())
	}

	// An old one: only whether it is still good. And better than none.
	age := func() {
		old := s.read("3/1/2")
		old.Until = time.Now().Add(-time.Hour)
		if err := s.keep("3/1/2", old); err != nil {
			t.Fatal(err)
		}
	}
	age()
	if w := get("3/1/2", soon, ""); w.Code != 200 || asked.Load() != 2 || last.Load().Header.Get("If-None-Match") != `"a"` || time.Until(s.read("3/1/2").Until) < 0 {
		t.Error(w.Code, asked.Load())
	}
	age()
	status = 503
	if w := get("3/1/2", soon, ""); w.Code != 200 || asked.Load() != 3 {
		t.Error(w.Code, asked.Load())
	}
	if w := get("3/0/0", soon, ""); w.Code != 502 {
		t.Error(w.Code)
	}

	// Never more than there is room for: the oldest go.
	status = 200
	os.Chtimes(filepath.Join(s.Dir, "3/1/2"), time.Unix(1, 0), time.Unix(1, 0))
	for y := range 6 {
		get(fmt.Sprintf("4/0/%d", y), soon, "")
	}
	if s.read("3/1/2") != nil || s.read("4/0/5") == nil || s.size > s.Most {
		t.Error("not made room", s.size)
	}
}
