package push

import (
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/rsa"
	"crypto/sha256"
	"crypto/x509"
	"encoding/base64"
	"encoding/json"
	"encoding/pem"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"math/big"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"
)

func init() { retryAfter = time.Millisecond }

type fake struct {
	mu   sync.Mutex
	got  []string
	errs map[string]error
}

func (f *fake) Send(_ context.Context, d Device, n Note) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.got = append(f.got, d.ID+" "+string(n.Kind)+" "+n.ID)
	return f.errs[d.ID]
}

func (f *fake) take() []string {
	f.mu.Lock()
	defer f.mu.Unlock()
	got := f.got
	f.got = nil
	slices.Sort(got)
	return got
}

func quiet() *slog.Logger { return slog.New(slog.NewTextHandler(io.Discard, nil)) }

func service(t *testing.T, file string, f *fake) *Service {
	t.Helper()
	s, err := New(file, map[Platform]Sender{Apple: f}, quiet())
	if err != nil {
		t.Fatal(err)
	}
	return s
}

func same(t *testing.T, got []string, want ...string) {
	t.Helper()
	if !slices.Equal(got, want) {
		t.Errorf("got %q, want %q", got, want)
	}
}

func TestDevices(t *testing.T) {
	file := filepath.Join(t.TempDir(), "push.json")
	f := &fake{errs: map[string]error{}}
	s := service(t, file, f)
	for _, d := range []Device{
		{ID: "phone", Platform: Apple, Token: "aa", Sessions: true, Alerts: true},
		{ID: "mac", Platform: Apple, Token: "bb", Sessions: true},
		{ID: "pixel", Platform: Android, Token: "x", Sessions: true}, // no sender for it
	} {
		if err := s.Register(d); err != nil {
			t.Fatal(err)
		}
	}
	for _, bad := range []Device{{ID: "a", Platform: Apple, Token: "../x"}, {ID: "a", Platform: "web", Token: "aa"}, {Platform: Apple, Token: "aa"}} {
		if s.Register(bad) == nil {
			t.Errorf("%v was taken", bad)
		}
	}
	s.Send(t.Context(), Note{Kind: Message, Session: "home", ID: "1"})
	same(t, f.take(), "mac message 1", "phone message 1")

	// Alerts: old ones are not told, new ones once, and also after a restart.
	s.Alerts(t.Context(), []Firing{{ID: "old", Severity: "critical"}})
	same(t, f.take())
	s = service(t, file, f)
	now := []Firing{{ID: "old", Severity: "critical"}, {ID: "new", Severity: "warning"}, {ID: "dull", Severity: "info"}}
	s.Alerts(t.Context(), now)
	s.Alerts(t.Context(), now)
	same(t, f.take(), "phone alert new")
	s.Alerts(t.Context(), nil)
	s.Alerts(t.Context(), now[:1])
	same(t, f.take(), "phone alert old")

	// One that is gone is dropped at once, a failure is tried three times.
	f.errs["mac"] = ErrGone
	f.errs["phone"] = errors.New("busy")
	s.Send(t.Context(), Note{Kind: Prompt, Session: "home", ID: "2"})
	same(t, f.take(), "mac prompt 2", "phone prompt 2", "phone prompt 2", "phone prompt 2")
	f.errs = nil
	s = service(t, file, f)
	s.Send(t.Context(), Note{Kind: Clear, Session: "home"})
	same(t, f.take(), "phone clear ")

	// Reinstalled: a new id with the same token replaces the old one.
	if err := s.Register(Device{ID: "phone2", Platform: Apple, Token: "aa", Sessions: true}); err != nil {
		t.Fatal(err)
	}
	s.Send(t.Context(), Note{Kind: Message, Session: "home", ID: "3"})
	same(t, f.take(), "phone2 message 3")
	if err := s.Forget("phone2"); err != nil {
		t.Fatal(err)
	}
	s.Send(t.Context(), Note{Kind: Message, Session: "home", ID: "4"})
	same(t, f.take())
}

func TestPeople(t *testing.T) {
	f := &fake{}
	s := service(t, filepath.Join(t.TempDir(), "push.json"), f)
	for _, d := range []Device{
		{ID: "all", Platform: Apple, Token: "aa", Sessions: true, People: true},
		{ID: "old", Platform: Apple, Token: "bb", Sessions: true, Alerts: true},
		{ID: "people", Platform: Apple, Token: "cc", People: true},
	} {
		if err := s.Register(d); err != nil {
			t.Fatal(err)
		}
	}
	for _, c := range []struct {
		n    Note
		want int
	}{
		{Note{Kind: Person, Session: "ana@example.net"}, 2},
		{Note{Kind: Clear, Session: "ana@example.net"}, 2},
		{Note{Kind: Clear, Session: "home"}, 2},
		{Note{Kind: Message, Session: "home"}, 2},
	} {
		s.Send(t.Context(), c.n)
		if got := f.take(); len(got) != c.want {
			t.Errorf("%v: sent %v, want %d", c.n, got, c.want)
		}
	}
}

func TestFirstReadWithNoAlerts(t *testing.T) {
	f := &fake{}
	s := service(t, filepath.Join(t.TempDir(), "push.json"), f)
	s.Register(Device{ID: "phone", Platform: Apple, Token: "aa", Alerts: true})
	s.Alerts(t.Context(), nil)
	s.Alerts(t.Context(), []Firing{{ID: "new", Severity: "critical"}})
	same(t, f.take(), "phone alert new")
}

func TestShorten(t *testing.T) {
	long := shorten(strings.Repeat("é", 5000))
	if len(long) > maxBody+3 || !strings.HasSuffix(long, "é…") {
		t.Errorf("%d bytes, ends in %q", len(long), long[len(long)-5:])
	}
}

func jwt(t *testing.T, token string) (head, claims map[string]any, text string, sig []byte) {
	t.Helper()
	p := strings.Split(token, ".")
	if len(p) != 3 {
		t.Fatalf("not a JWT: %q", token)
	}
	for i, into := range []*map[string]any{&head, &claims} {
		raw, err := base64.RawURLEncoding.DecodeString(p[i])
		if err != nil {
			t.Fatal(err)
		}
		json.Unmarshal(raw, into)
	}
	sig, _ = base64.RawURLEncoding.DecodeString(p[2])
	return head, claims, p[0] + "." + p[1], sig
}

func pemKey(t *testing.T, key any) string {
	t.Helper()
	der, err := x509.MarshalPKCS8PrivateKey(key)
	if err != nil {
		t.Fatal(err)
	}
	return string(pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: der}))
}

func TestAPNs(t *testing.T) {
	key, _ := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	var got *http.Request
	var body map[string]any
	status, reason := 200, ""
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		got, body = r, nil
		json.NewDecoder(r.Body).Decode(&body)
		w.WriteHeader(status)
		fmt.Fprintf(w, `{"reason":%q}`, reason)
	}))
	defer srv.Close()
	a, err := NewAPNs([]byte(pemKey(t, key)), "KEY", "TEAM", "com.example.app")
	if err != nil {
		t.Fatal(err)
	}
	a.host, a.sandbox = srv.URL, srv.URL+"/sandbox"
	d := Device{Token: "abc123"}
	if err := a.Send(t.Context(), d, Note{Kind: Prompt, Session: "home", ID: "7", Title: "Home", Body: "Bash: ls"}); err != nil {
		t.Fatal(err)
	}
	head, claims, text, sig := jwt(t, strings.TrimPrefix(got.Header.Get("Authorization"), "bearer "))
	sum := sha256.Sum256([]byte(text))
	if len(sig) != 64 || !ecdsa.Verify(&key.PublicKey, sum[:], new(big.Int).SetBytes(sig[:32]), new(big.Int).SetBytes(sig[32:])) {
		t.Error("the signature is wrong")
	}
	if head["kid"] != "KEY" || head["alg"] != "ES256" || claims["iss"] != "TEAM" {
		t.Error(head, claims)
	}
	aps := body["aps"].(map[string]any)
	if got.URL.Path != "/3/device/abc123" || got.Header.Get("apns-topic") != "com.example.app" ||
		got.Header.Get("apns-push-type") != "alert" || aps["category"] != "prompt" || aps["thread-id"] != "home" || body["id"] != "7" {
		t.Error(got.URL, got.Header, body)
	}
	d.Sandbox = true
	if err := a.Send(t.Context(), d, Note{Kind: Clear, Session: "home"}); err != nil {
		t.Fatal(err)
	}
	if got.URL.Path != "/sandbox/3/device/abc123" || got.Header.Get("apns-push-type") != "background" ||
		got.Header.Get("apns-priority") != "5" || body["aps"].(map[string]any)["alert"] != nil {
		t.Error(got.URL, got.Header, body)
	}
	status, reason = 410, "Unregistered"
	if err := a.Send(t.Context(), d, Note{}); !errors.Is(err, ErrGone) {
		t.Error(err)
	}
	status, reason = 403, "InvalidProviderToken"
	if err := a.Send(t.Context(), d, Note{}); err == nil || errors.Is(err, ErrGone) || !strings.Contains(err.Error(), reason) {
		t.Error(err)
	}
}

func TestFCM(t *testing.T) {
	key, _ := rsa.GenerateKey(rand.Reader, 2048)
	logins, status, answer := 0, 200, `{}`
	var body struct {
		Message struct {
			Token        string            `json:"token"`
			Data         map[string]string `json:"data"`
			Notification any               `json:"notification"`
		} `json:"message"`
	}
	mux := http.NewServeMux()
	mux.HandleFunc("POST /token", func(w http.ResponseWriter, r *http.Request) {
		logins++
		_, claims, _, _ := jwt(t, r.FormValue("assertion"))
		if claims["iss"] != "push@example" || claims["scope"] != "https://www.googleapis.com/auth/firebase.messaging" {
			t.Error(claims)
		}
		io.WriteString(w, `{"access_token":"T","expires_in":3600}`)
	})
	mux.HandleFunc("POST /v1/projects/proj/messages:send", func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Authorization") != "Bearer T" {
			t.Error(r.Header)
		}
		json.NewDecoder(r.Body).Decode(&body)
		w.WriteHeader(status)
		io.WriteString(w, answer)
	})
	srv := httptest.NewServer(mux)
	defer srv.Close()
	raw, _ := json.Marshal(map[string]string{"project_id": "proj", "client_email": "push@example", "private_key_id": "K",
		"private_key": pemKey(t, key), "token_uri": srv.URL + "/token"})
	f, err := NewFCM(raw)
	if err != nil {
		t.Fatal(err)
	}
	f.host = srv.URL
	for range 2 {
		if err := f.Send(t.Context(), Device{Token: "dev"}, Note{Kind: Message, Session: "home", Title: "Home", Body: "Hi"}); err != nil {
			t.Fatal(err)
		}
	}
	if logins != 1 || body.Message.Token != "dev" || body.Message.Data["body"] != "Hi" || body.Message.Notification != nil {
		t.Error(logins, body)
	}
	status, answer = 404, `{"error":{"status":"NOT_FOUND","details":[{"errorCode":"UNREGISTERED"}]}}`
	if err := f.Send(t.Context(), Device{}, Note{}); !errors.Is(err, ErrGone) {
		t.Error(err)
	}
	status, answer = 503, `{"error":{"status":"UNAVAILABLE"}}`
	if err := f.Send(t.Context(), Device{}, Note{}); err == nil || errors.Is(err, ErrGone) {
		t.Error(err)
	}
	if _, err := NewFCM([]byte("{}")); err == nil {
		t.Error("an empty key was taken")
	}
}

func TestRoutes(t *testing.T) {
	f := &fake{}
	s := service(t, filepath.Join(t.TempDir(), "push.json"), f)
	guard := func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if r.Header.Get("Authorization") != "app" {
				w.WriteHeader(401)
				return
			}
			next.ServeHTTP(w, r)
		})
	}
	var answered []Answer
	bot := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var a Answer
		json.NewDecoder(r.Body).Decode(&a)
		answered = append(answered, a)
		w.WriteHeader(http.StatusConflict)
	}))
	defer bot.Close()
	apps, internal := http.NewServeMux(), s.Internal()
	s.AppRoutes(apps, guard, BotAnswers(bot.URL, bot.Client()))
	call := func(h http.Handler, token, method, path, body string) int {
		r := httptest.NewRequest(method, path, strings.NewReader(body))
		r.Header.Set("Authorization", token)
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		return w.Code
	}
	device := `{"platform":"apple","token":"aa","sessions":true}`
	note := `{"kind":"message","session":"home","id":"1","title":"Home","body":"Hi"}`
	yes := `{"session":"home","id":"7","answer":"yes"}`
	for _, c := range []struct {
		h                         http.Handler
		token, method, path, body string
		want                      int
	}{
		{apps, "", "PUT", "/v1/devices/phone", device, 401},
		{apps, "app", "PUT", "/v1/devices/phone", `{"platform":"apple"}`, 400},
		{apps, "app", "PUT", "/v1/devices/phone", device, 204},
		{apps, "app", "POST", "/v1/push", note, 404}, // never from outside
		{apps, "app", "GET", "/metrics", "", 404},
		{apps, "", "POST", "/v1/answer", yes, 401},
		{apps, "app", "POST", "/v1/answer", `{"session":"home","id":"7","answer":"rm"}`, 400},
		{apps, "app", "POST", "/v1/answer", `{"session":"home","answer":"yes"}`, 400},
		{apps, "app", "POST", "/v1/answer", `{"session":"home","id":"7","answer":"yes","text":"Hi"}`, 400},
		{apps, "app", "POST", "/v1/answer", `{"text":"Hi"}`, 400},
		{apps, "app", "POST", "/v1/answer", yes, 409},
		{apps, "app", "POST", "/v1/answer", `{"session":"home","text":"Hi"}`, 409},
		{internal, "", "POST", "/v1/push", `{"kind":"alert","session":"home"}`, 400},
		{internal, "", "POST", "/v1/push", note, 202},
		{internal, "", "GET", "/metrics", "", 200},
	} {
		if got := call(c.h, c.token, c.method, c.path, c.body); got != c.want {
			t.Errorf("%s %s as %q: %d, want %d", c.method, c.path, c.token, got, c.want)
		}
	}
	if !slices.Equal(answered, []Answer{{Session: "home", ID: "7", Answer: "yes"}, {Session: "home", Text: "Hi"}}) {
		t.Error(answered)
	}
	for range 200 {
		if sent, _, _ := s.Counts(); sent == 1 {
			break
		}
		time.Sleep(5 * time.Millisecond)
	}
	same(t, f.take(), "phone message 1")
	if call(apps, "app", "DELETE", "/v1/devices/phone", "") != 204 {
		t.Error("not deleted")
	}
	if _, _, n := s.Counts(); n != 0 {
		t.Error(n, "devices left")
	}
}
