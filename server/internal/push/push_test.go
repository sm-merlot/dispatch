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
	"maps"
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
	// As they were sent to.
	devices []Device
}

func (f *fake) Send(_ context.Context, d Device, n Note) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.devices = append(f.devices, d)
	f.got = append(f.got, d.ID+" "+string(n.Kind)+" "+n.ID)
	return f.errs[d.ID]
}

func (f *fake) take() []string {
	f.mu.Lock()
	defer f.mu.Unlock()
	got := f.got
	f.got, f.devices = nil, nil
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
	if err := s.Forget("", "phone2"); err != nil {
		t.Fatal(err)
	}
	s.Send(t.Context(), Note{Kind: Message, Session: "home", ID: "4"})
	same(t, f.take())
}

// An app with two accounts registers for each, and is told whose a note is.
func TestTwoAccounts(t *testing.T) {
	f := &fake{}
	s := service(t, filepath.Join(t.TempDir(), "push.json"), f)
	register := func(d Device) {
		t.Helper()
		d.Platform, d.People = Apple, true
		if err := s.Register(d); err != nil {
			t.Fatal(err)
		}
	}
	register(Device{ID: "phone", Token: "aa", Address: "scott@x"})
	register(Device{ID: "phone", Token: "aa", Account: "work@x"})
	register(Device{ID: "mac", Token: "bb", Address: "scott@x"})
	subtitle := func(account string) map[string]string {
		t.Helper()
		f.take()
		s.Send(t.Context(), Note{Kind: Person, Session: "ana@x", ID: "1", Account: account})
		out := map[string]string{}
		for _, d := range f.devices {
			var got struct {
				Aps struct {
					Alert struct{ Subtitle string }
				}
				Account string
				Shared  bool
			}
			raw, _ := applePayload(d, Note{Kind: Person, Session: "ana@x"})
			if err := json.Unmarshal(raw, &got); err != nil {
				t.Fatal(err)
			}
			out[d.ID] = fmt.Sprint(got.Account, got.Shared, got.Aps.Alert.Subtitle)
		}
		return out
	}
	if got := subtitle(""); !maps.Equal(got, map[string]string{"phone": "scott@xtruescott@x", "mac": "scott@xfalse"}) {
		t.Error(got)
	}
	if got := subtitle("work@x"); !maps.Equal(got, map[string]string{"phone": "work@xtruework@x"}) {
		t.Error(got)
	}
	// One signs out: the other one stays, and is alone again.
	if err := s.Forget("work@x", "phone"); err != nil {
		t.Fatal(err)
	}
	if got := subtitle(""); got["phone"] != "scott@xfalse" {
		t.Error(got)
	}
	if got := subtitle("work@x"); len(got) != 0 {
		t.Error(got)
	}
	// The owner's app had no board at first.
	register(Device{ID: "tablet", Token: "cc", Account: "scott@x"})
	register(Device{ID: "tablet", Token: "cc", Address: "scott@x"})
	if got := subtitle(""); got["tablet"] != "scott@xfalse" {
		t.Error(got)
	}
	if err := s.Forget("", "tablet"); err != nil {
		t.Fatal(err)
	}
	// Installed again, for another account: the old one gets nothing there.
	register(Device{ID: "phone2", Token: "aa", Account: "work@x"})
	if got := subtitle(""); len(got) != 1 || got["mac"] == "" {
		t.Error(got)
	}
}

func TestPeople(t *testing.T) {
	f := &fake{}
	s := service(t, filepath.Join(t.TempDir(), "push.json"), f)
	for _, d := range []Device{
		{ID: "all", Platform: Apple, Token: "aa", Sessions: true, People: true},
		{ID: "old", Platform: Apple, Token: "bb", Sessions: true, Alerts: true},
		{ID: "people", Platform: Apple, Token: "cc", People: true, Hidden: []string{"bot@example.net"}},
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
		{Note{Kind: Person, Session: "bot@example.net"}, 1},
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
	// It rings, by a token of its own.
	d.VoIP = "def456"
	call := Note{Kind: Person, Session: "ana@x", ID: "call-7", Title: "Ana", Body: "Is calling you"}
	if err := a.Send(t.Context(), d, call); err != nil {
		t.Fatal(err)
	}
	if got.URL.Path != "/3/device/def456" || got.Header.Get("apns-topic") != "com.example.app.voip" ||
		got.Header.Get("apns-push-type") != "voip" || got.Header.Get("apns-expiration") != "0" ||
		got.Header.Get("apns-priority") != "10" || body["id"] != "call-7" || body["title"] != nil {
		t.Error(got.URL, got.Header, body)
	}
	// Only a call does.
	call.ID = "callend-7-x"
	if err := a.Send(t.Context(), d, call); err != nil || got.URL.Path != "/3/device/abc123" {
		t.Error(err, got.URL)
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
	apps, internal := http.NewServeMux(), s.Internal()
	s.AppRoutes(apps, guard)
	call := func(h http.Handler, token, method, path, body string) int {
		r := httptest.NewRequest(method, path, strings.NewReader(body))
		r.Header.Set("Authorization", token)
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		return w.Code
	}
	device := `{"platform":"apple","token":"aa","sessions":true}`
	note := `{"kind":"message","session":"home","id":"1","title":"Home","body":"Hi"}`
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
		{apps, "app", "POST", "/v1/answer", `{"session":"home","text":"Hi"}`, 404}, // the chat does that
		{internal, "", "POST", "/v1/push", `{"kind":"alert","session":"home"}`, 400},
		{internal, "", "POST", "/v1/push", note, 202},
		{internal, "", "GET", "/metrics", "", 200},
	} {
		if got := call(c.h, c.token, c.method, c.path, c.body); got != c.want {
			t.Errorf("%s %s as %q: %d, want %d", c.method, c.path, c.token, got, c.want)
		}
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

func TestAccountsApart(t *testing.T) {
	f := &fake{}
	s := service(t, filepath.Join(t.TempDir(), "push.json"), f)
	app := http.NewServeMux()
	s.AppRoutes(app, func(h http.Handler) http.Handler { return h })
	in := s.Internal()
	do := func(h http.Handler, method, path, body string, want int) {
		t.Helper()
		w := httptest.NewRecorder()
		h.ServeHTTP(w, httptest.NewRequest(method, path, strings.NewReader(body)))
		if w.Code != want {
			t.Fatalf("%s %s: %d %s", method, path, w.Code, w.Body)
		}
	}
	all := func(token string) string {
		return `{"platform":"apple","token":"` + token + `","sessions":true,"alerts":true,"people":true,"account":"mel@x"}`
	}
	do(app, "PUT", "/v1/devices/owner", all("aa"), 204)
	do(in, "PUT", "/v1/accounts/mel@x/devices/mel", all("bb"), 204)
	do(in, "PUT", "/v1/accounts/ana%40x/devices/ana", all("cc"), 204)
	do(in, "PUT", "/v1/accounts/ana@x/devices/bad", `{"platform":"apple","token":"../x"}`, 400)

	do(in, "PUT", "/v1/accounts/ana@x/devices/new", `{"platform":"android","token":"dd","system":"android","version":"0.43.0"}`, 204)
	s.Version = "1.2.3"
	w := httptest.NewRecorder()
	in.ServeHTTP(w, httptest.NewRequest("GET", "/metrics", nil))
	for _, want := range []string{
		"\ndispatch_board_build_info{version=\"1.2.3\"} 1\n",
		"\ndispatch_app_devices{account=\"other\",system=\"android\",version=\"0.43.0\"} 1\n" +
			"dispatch_app_devices{account=\"other\",system=\"apple\",version=\"unknown\"} 2\n" +
			"dispatch_app_devices{account=\"owner\",system=\"apple\",version=\"unknown\"} 1\n",
	} {
		if !strings.Contains(w.Body.String(), want) || strings.Contains(w.Body.String(), "mel") {
			t.Errorf("metrics lack %q: %s", want, w.Body)
		}
	}
	do(in, "DELETE", "/v1/accounts/ana@x/devices/new", "", 204)

	ctx := context.Background()
	expect := func(what string, want ...string) {
		t.Helper()
		if got := f.take(); !slices.Equal(got, want) {
			t.Fatalf("%s: got %q, want %q", what, got, want)
		}
	}
	s.Send(ctx, Note{Kind: Person, Session: "ana@x", ID: "1"})
	expect("a person writes to the owner", "owner person 1")
	s.Send(ctx, Note{Kind: Person, Session: "scott@x", ID: "2", Account: "mel@x"})
	expect("a person writes to Mel", "mel person 2")
	s.Send(ctx, Note{Kind: Message, Session: "home", ID: "3"})
	s.Send(ctx, Note{Kind: Alert, ID: "4"})
	expect("agents and alerts", "owner alert 4", "owner message 3")
	// Not even when the chat server got it wrong.
	s.Send(ctx, Note{Kind: Message, Session: "home", ID: "5", Account: "mel@x"})
	expect("an agent's message to Mel")

	// The account in a note's text counts for nothing.
	do(in, "POST", "/v1/accounts/mel@x/push", `{"kind":"clear","session":"ana@x","id":"6","account":""}`, 202)
	for range 100 {
		if f.mu.Lock(); len(f.got) > 0 {
			f.mu.Unlock()
			break
		}
		f.mu.Unlock()
		time.Sleep(10 * time.Millisecond)
	}
	expect("by its path", "mel clear 6")

	// Nobody can remove or replace another's device by its id.
	do(in, "DELETE", "/v1/accounts/ana@x/devices/mel", "", 204)
	do(in, "DELETE", "/v1/accounts/ana@x/devices/owner", "", 204)
	do(in, "PUT", "/v1/accounts/ana@x/devices/owner", all("dd"), 204)
	if _, _, n := s.Counts(); n != 4 {
		t.Fatalf("%d devices", n)
	}
	for i := range 15 {
		do(in, "PUT", fmt.Sprintf("/v1/accounts/ana@x/devices/n%d", i), all(fmt.Sprintf("e%d", i)), 204)
	}
	if _, _, n := s.Counts(); n != 2+maxPerAccount {
		t.Fatalf("%d devices", n)
	}
	s.Send(ctx, Note{Kind: Person, Session: "ana@x", ID: "7"})
	expect("the owner's is still there", "owner person 7")
}

func TestOtherServers(t *testing.T) {
	f := &fake{}
	s := service(t, filepath.Join(t.TempDir(), "push.json"), f)
	in := s.Internal()
	do := func(method, path, body string, want int) {
		t.Helper()
		w := httptest.NewRecorder()
		in.ServeHTTP(w, httptest.NewRequest(method, path, strings.NewReader(body)))
		if w.Code != want {
			t.Fatalf("%s %s: %d %s", method, path, w.Code, w.Body)
		}
	}
	device := func(token string) string { return `{"platform":"apple","token":"` + token + `","people":true}` }
	note := `{"kind":"person","session":"new@push","id":"new","body":"New message"}`

	do("PUT", "/v1/accounts/mel@x/devices/mel", device("aa"), 204)
	do("PUT", "/v1/accounts/p-one/devices/one", device("bb"), 204)
	do("POST", "/v1/accounts/p-one/push", note, 202)
	do("POST", "/v1/accounts/p-two/push", note, 404)
	// Ours are told nothing new: their server has no use for it.
	do("POST", "/v1/accounts/ana@x/push", note, 202)

	// The code is of no use to the app.
	raw, _ := applePayload(Device{Account: "p-one", Address: ""}, Note{Kind: Person})
	if strings.Contains(string(raw), "p-one") {
		t.Errorf("tells the code: %s", raw)
	}

	defer func(most int, age time.Duration) { maxElsewhere, elsewhereFor = most, age }(maxElsewhere, elsewhereFor)
	maxElsewhere = 2
	do("PUT", "/v1/accounts/p-two/devices/two", device("cc"), 204)
	do("PUT", "/v1/accounts/p-three/devices/three", device("dd"), 507)
	do("PUT", "/v1/accounts/p-two/devices/two", device("ee"), 204)
	do("PUT", "/v1/accounts/ana@x/devices/ana", device("ff"), 204)
	elsewhereFor = -time.Second
	do("PUT", "/v1/accounts/p-three/devices/three", device("dd"), 204)
	if _, _, n := s.Counts(); n != 3 {
		t.Fatalf("%d devices: mel, ana and three should be left", n)
	}
}

func TestWordsInTheLanguageOfTheDevice(t *testing.T) {
	for _, c := range []struct{ version, body, want string }{
		{"0.72.0", "New message", "loc-key"},
		{"1.0.0", "Sent a file", "loc-key"},
		{"0.71.0", "New message", "body"},
		{"", "New message", "body"},
		{"0.72.0", "Hello", "body"},
	} {
		raw, _ := applePayload(Device{Version: c.version}, Note{Kind: Person, Title: "Ana", Body: c.body})
		var got struct {
			Aps struct{ Alert map[string]string }
		}
		if err := json.Unmarshal(raw, &got); err != nil {
			t.Fatal(err)
		}
		if a := got.Aps.Alert; a[c.want] != c.body || len(a) != 2 || a["title"] != "Ana" {
			t.Errorf("%q to %q: %v", c.body, c.version, a)
		}
	}
}
