package play

import (
	"context"
	"encoding/binary"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/coder/websocket"
)

const name = "0123456789abcdef"

type app struct {
	t  *testing.T
	ws *websocket.Conn
	// What it was told of the game.
	seats int
	ticks [][]uint16
}

func serve(t *testing.T) (*Server, string) {
	s := &Server{Allowed: func(r *http.Request) bool { return r.Header.Get("No") == "" }, Away: 300 * time.Millisecond, Silent: 2 * time.Second}
	mux := http.NewServeMux()
	mux.Handle("GET /v1/play/{room}", s)
	h := httptest.NewServer(mux)
	t.Cleanup(h.Close)
	return s, "ws" + strings.TrimPrefix(h.URL, "http") + "/v1/play/"
}

func join(t *testing.T, url, who string, from int) *app {
	t.Helper()
	ws, _, err := websocket.Dial(t.Context(), url, nil)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { ws.CloseNow() })
	a := &app{t: t, ws: ws}
	a.say(map[string]any{"key": "secret-of-the-app-" + who, "about": who, "from": from})
	return a
}

func (a *app) say(what any) {
	raw, _ := json.Marshal(what)
	if err := a.ws.Write(a.t.Context(), websocket.MessageText, raw); err != nil {
		a.t.Fatal(err)
	}
}

func (a *app) press(tick int, p uint16) {
	if err := a.ws.Write(a.t.Context(), websocket.MessageBinary, binary.BigEndian.AppendUint16(binary.BigEndian.AppendUint32(nil, uint32(tick)), p)); err != nil {
		a.t.Fatal(err)
	}
}

func (a *app) read() (websocket.MessageType, []byte, error) {
	ctx, cancel := context.WithTimeout(a.t.Context(), 3*time.Second)
	defer cancel()
	return a.ws.Read(ctx)
}

// hear waits for something said, and keeps the ticks on the way.
func (a *app) hear(with string) map[string]any {
	a.t.Helper()
	for {
		kind, raw, err := a.read()
		if err != nil {
			a.t.Fatalf("waiting for %q: %v", with, err)
		}
		if kind == websocket.MessageBinary {
			a.take(raw)
			continue
		}
		var m map[string]any
		json.Unmarshal(raw, &m)
		if s, ok := m["seats"]; ok {
			a.seats = int(s.(float64))
		}
		if strings.Contains(string(raw), with) {
			return m
		}
	}
}

func (a *app) take(raw []byte) {
	a.t.Helper()
	if a.seats == 0 {
		a.t.Fatal("ticks before the start")
	}
	if from := int(binary.BigEndian.Uint32(raw)); from != len(a.ticks) {
		a.t.Fatalf("ticks from %d after %d", from, len(a.ticks))
	}
	for raw = raw[4:]; len(raw) > 0; {
		var now []uint16
		for range a.seats {
			now = append(now, binary.BigEndian.Uint16(raw))
			raw = raw[2:]
		}
		a.ticks = append(a.ticks, now)
	}
}

func (a *app) until(done func(last []uint16) bool) {
	a.t.Helper()
	for len(a.ticks) == 0 || !done(a.ticks[len(a.ticks)-1]) {
		kind, raw, err := a.read()
		if err != nil {
			a.t.Fatal(err)
		}
		if kind == websocket.MessageBinary {
			a.take(raw)
		}
	}
}

func TestAllSeeTheSame(t *testing.T) {
	s, url := serve(t)
	ana := join(t, url+name, "ana", 0)
	ana.hear(`["ana"]`)
	ben := join(t, url+name, "ben", 0)
	if m := ben.hear(`["ana","ben"]`); m["you"] != 1.0 {
		t.Error(m)
	}
	ana.hear(`["ana","ben"]`)
	ben.say(map[string]any{"about": "ben as Brick"})
	ana.hear("Brick")
	// Only the first can begin.
	ben.say(map[string]any{"start": "no"})
	ana.say(map[string]any{"start": "go"})
	a, b := ana.hear("seed"), ben.hear("seed")
	if a["start"] != "go" || b["start"] != "go" || a["seed"] != b["seed"] || a["seats"] != 2.0 {
		t.Error(a, b)
	}
	if rooms, players := s.count(); rooms != 1 || players != 2 {
		t.Error(rooms, players)
	}
	began := time.Now()
	ana.press(0, 5)
	ben.press(0, Gone) // can't be said
	ben.press(0, 9)
	both := func(last []uint16) bool { return slices.Equal(last, []uint16{5, 9}) }
	ana.until(both)
	ben.until(both)
	ana.until(func([]uint16) bool { return len(ana.ticks) >= 60 })
	ben.until(func([]uint16) bool { return len(ben.ticks) >= 60 })
	if took := time.Since(began); took < 900*time.Millisecond || took > 1600*time.Millisecond {
		t.Errorf("60 ticks took %v", took)
	}
	for i := range 60 {
		if !slices.Equal(ana.ticks[i], ben.ticks[i]) {
			t.Fatalf("tick %d: %v and %v", i, ana.ticks[i], ben.ticks[i])
		}
	}
	// Then back to where they were, and once more.
	ben.say(map[string]any{"stop": true})
	ana.hear("players")
	ben.hear("players")
	if len(ana.ticks) != len(ben.ticks) {
		t.Errorf("%d and %d ticks in the end", len(ana.ticks), len(ben.ticks))
	}
	ana.ticks = nil
	ana.say(map[string]any{"start": "again"})
	ana.hear("again")
	ana.until(func([]uint16) bool { return len(ana.ticks) > 4 })
}

func TestAloneWithBots(t *testing.T) {
	_, url := serve(t)
	ana := join(t, url+name, "ana", 0)
	if m := ana.hear(`["ana"]`); m["alone"] != true {
		t.Error(m)
	}
	ana.say(map[string]any{"start": "bots"})
	if m := ana.hear("seed"); m["seats"] != 1.0 {
		t.Error(m)
	}
	ana.press(0, 5)
	ana.until(func(last []uint16) bool { return slices.Equal(last, []uint16{5}) })
	// Nobody comes in the middle of it, and then they can.
	ana.say(map[string]any{"stop": true})
	ana.hear("players")
	join(t, url+name, "ben", 0).hear(`["ana","ben"]`)
}

func TestComesBackOrIsGone(t *testing.T) {
	_, url := serve(t)
	ana := join(t, url+name, "ana", 0)
	ana.hear("ana")
	ben := join(t, url+name, "ben", 0)
	ana.hear("ben")
	ana.say(map[string]any{"start": "go"})
	ana.hear("seed")
	ben.hear("seed")
	ben.until(func([]uint16) bool { return len(ben.ticks) >= 10 })
	had := ben.ticks
	ben.ws.CloseNow()
	time.Sleep(100 * time.Millisecond)
	// It is told what it missed, from where it was.
	again := join(t, url+name, "ben", len(had))
	again.ticks = had
	again.hear("seed")
	again.press(0, 3)
	again.until(func(last []uint16) bool { return last[1] == 3 })
	again.ws.CloseNow()
	ana.until(func(last []uint16) bool { return last[1] == Gone })
	// It is never too late, and also a new app is told all of it.
	late := join(t, url+name, "ben", 0)
	if m := late.hear("players"); m["you"] != 1.0 || len(m["players"].([]any)) != 2 {
		t.Error(m)
	}
	late.hear("seed")
	late.press(0, 7)
	late.until(func(last []uint16) bool { return last[1] == 7 })
	if !slices.ContainsFunc(late.ticks, func(now []uint16) bool { return now[1] == 3 }) {
		t.Error("the beginning is missing")
	}
	// Who leaves on purpose is gone at once, and can come back too.
	late.say(map[string]any{"leave": true})
	left := len(late.ticks)
	ana.until(func(last []uint16) bool { return len(ana.ticks) > left && last[1] == Gone })
	if n := len(ana.ticks) - left; n > 15 {
		t.Error("it took", n)
	}
	join(t, url+name, "ben", 0).hear("seed")
	ana.until(func(last []uint16) bool { return last[1] == 0 })
	// Somebody else can't.
	if _, _, err := join(t, url+name, "cat", 0).read(); websocket.CloseStatus(err) != websocket.StatusPolicyViolation {
		t.Error(err)
	}
}

func TestPressesCountWhenTheyAreMeantTo(t *testing.T) {
	_, url := serve(t)
	ana := join(t, url+name, "ana", 0)
	ana.hear("ana")
	ben := join(t, url+name, "ben", 0)
	ana.hear("ben")
	ben.say(map[string]any{"ping": 7})
	ben.hear(`{"pong":7}`)
	ana.say(map[string]any{"start": "go"})
	ana.hear("seed")
	ana.press(40, 1)
	ana.press(43, 2)
	ana.until(func([]uint16) bool { return len(ana.ticks) > 50 })
	for i, now := range ana.ticks[:51] {
		want := uint16(0)
		if i >= 43 {
			want = 2
		} else if i >= 40 {
			want = 1
		}
		if now[0] != want {
			t.Errorf("tick %d: %d, not %d", i, now[0], want)
		}
	}
	// Both late: a tap is a tap.
	ana.press(10, 16)
	ana.press(12, 0)
	from := len(ana.ticks)
	ana.until(func([]uint16) bool { return len(ana.ticks) > from+20 })
	if !slices.ContainsFunc(ana.ticks[from:], func(now []uint16) bool { return now[0] == 16 }) || ana.ticks[len(ana.ticks)-1][0] != 0 {
		t.Error("the tap is lost")
	}
}

func TestWhoIsLetIn(t *testing.T) {
	s, url := serve(t)
	if _, r, err := websocket.Dial(t.Context(), url+name, &websocket.DialOptions{HTTPHeader: http.Header{"No": {"1"}}}); err == nil || r.StatusCode != http.StatusUnauthorized {
		t.Error(err)
	}
	if _, r, err := websocket.Dial(t.Context(), url+"short", nil); err == nil || r.StatusCode != http.StatusNotFound {
		t.Error(err)
	}
	var all []*app
	for i := range mostSeats {
		a := join(t, url+name, string(rune('a'+i)), 0)
		a.hear("players")
		all = append(all, a)
	}
	ninth := join(t, url+name, "i", 0)
	if _, _, err := ninth.read(); websocket.CloseStatus(err) != websocket.StatusPolicyViolation {
		t.Error(err)
	}
	for _, a := range all {
		a.ws.CloseNow()
	}
	for range 40 {
		if rooms, _ := s.count(); rooms == 0 {
			return
		}
		time.Sleep(100 * time.Millisecond)
	}
	t.Error("the empty room is still there")
}

func TestTell(t *testing.T) {
	_, url := serve(t)
	a := join(t, url+name, "a", 0)
	if a.hear("players")["tells"] != true {
		t.Fatal("doesn't say that it passes on")
	}
	b := join(t, url+name, "b", 0)
	b.hear("players")
	a.hear("players")
	// More than anything else may be.
	long := strings.Repeat("x", 12<<10)
	a.say(map[string]any{"tell": long})
	if got := b.hear("told")["told"]; got != long {
		t.Fatalf("got %v", got)
	}
	// During a game too, and not back to who said it.
	a.say(map[string]any{"start": 1})
	b.hear("start")
	b.say(map[string]any{"tell": "hi"})
	if got := a.hear("told")["told"]; got != "hi" {
		t.Fatalf("got %v", got)
	}
	// Not without end, but nobody is thrown out for it.
	for range mostTells + 20 {
		b.say(map[string]any{"tell": "again"})
	}
	b.say(map[string]any{"ping": 7})
	b.hear("pong")
	n := 0
	a.say(map[string]any{"stop": true})
	for {
		kind, raw, err := a.read()
		if err != nil {
			t.Fatal(err)
		}
		if kind == websocket.MessageText && strings.Contains(string(raw), "again") {
			n++
		}
		if kind == websocket.MessageText && strings.Contains(string(raw), "players") {
			break
		}
	}
	if n > mostTells {
		t.Fatalf("%d came through", n)
	}
}

func TestWhoIsSilentIsGone(t *testing.T) {
	s, url := serve(t)
	s.Silent = 300 * time.Millisecond
	ana := join(t, url+name, "ana", 0)
	ben := join(t, url+name, "ben", 0)
	if m := ben.hear("ben"); len(m["players"].([]any)) != 2 {
		t.Fatal(m)
	}
	// Ana's computer sleeps. Ben's goes on.
	_ = ana
	for range 6 {
		time.Sleep(100 * time.Millisecond)
		ben.say(map[string]any{"ping": 1})
	}
	for {
		if m := ben.hear("players"); len(m["players"].([]any)) == 1 && m["you"] == 0.0 {
			break
		}
	}
}

func TestClosedForAll(t *testing.T) {
	_, url := serve(t)
	ana, ben := join(t, url+name, "ana", 0), join(t, url+name, "ben", 0)
	ana.hear("ben")
	// Not in the middle of a game.
	ana.say(map[string]any{"start": "go"})
	ben.hear("seed")
	ana.say(map[string]any{"close": true})
	ben.until(func([]uint16) bool { return len(ben.ticks) >= 10 })
	ana.say(map[string]any{"stop": true})
	ben.hear("players")
	ana.say(map[string]any{"close": true})
	for _, a := range []*app{ana, ben} {
		for {
			if _, _, err := a.read(); err != nil {
				if c := (websocket.CloseError{}); !errors.As(err, &c) || c.Code != websocket.StatusPolicyViolation || c.Reason != "closed" {
					t.Error(err)
				}
				break
			}
		}
	}
}

func TestHowManyAreThere(t *testing.T) {
	s, url := serve(t)
	ask := func() (p peek) {
		t.Helper()
		got, err := http.Get("http" + strings.TrimPrefix(url, "ws") + name)
		if err != nil {
			t.Fatal(err)
		}
		defer got.Body.Close()
		if err := json.NewDecoder(got.Body).Decode(&p); err != nil {
			t.Fatal(err)
		}
		return p
	}
	if p := ask(); p != (peek{Watch: true}) || len(s.rooms) != 0 {
		t.Error("asking made a room", p)
	}
	ana := join(t, url+name, "ana", 0)
	ana.hear("ana")
	join(t, url+name, "ben", 0)
	ana.hear("ben")
	if p := ask(); p != (peek{People: 2, Watch: true}) {
		t.Error(p)
	}
	ana.say(map[string]any{"start": "go"})
	ana.hear("seed")
	if p := ask(); p != (peek{People: 2, Playing: true, Watch: true}) {
		t.Error(p)
	}
}

func TestNothingHappensForTooLong(t *testing.T) {
	s, url := serve(t)
	s.Lobby = 500 * time.Millisecond
	ana := join(t, url+name, "ana", 0)
	ana.hear("ana")
	for {
		if _, _, err := ana.read(); err != nil {
			if c := (websocket.CloseError{}); !errors.As(err, &c) || c.Reason != "closed" {
				t.Error(err)
			}
			break
		}
	}
}

func TestWhoComesLateWatches(t *testing.T) {
	s, url := serve(t)
	ana := join(t, url+name, "ana", 0)
	ana.hear("ana")
	ana.say(map[string]any{"start": "go"})
	ana.hear("seed")
	ana.press(0, 5)
	ana.until(func(last []uint16) bool { return last[0] == 5 })
	// An older app can't show it.
	if _, _, err := join(t, url+name, "old", 0).read(); websocket.CloseStatus(err) != websocket.StatusPolicyViolation {
		t.Error(err)
	}
	ben := &app{t: t}
	ben.ws, _, _ = websocket.Dial(t.Context(), url+name, nil)
	defer ben.ws.CloseNow()
	ben.say(map[string]any{"key": "secret-of-the-app-ben", "about": "ben", "watch": true})
	if m := ben.hear("players"); m["you"] != 1.0 || len(m["players"].([]any)) != 2 {
		t.Error(m)
	}
	if m := ben.hear("seed"); m["seats"] != 1.0 {
		t.Error(m)
	}
	if m := ana.hear("watchers"); len(m["watchers"].([]any)) != 1 {
		t.Error(m)
	}
	// All of it, from the beginning. What Ben does changes nothing.
	ben.press(0, 9)
	ben.say(map[string]any{"stop": true})
	ben.until(func(last []uint16) bool { return last[0] == 5 && len(ben.ticks) > 20 })
	if slices.ContainsFunc(ben.ticks, func(now []uint16) bool { return len(now) != 1 || now[0] == 9 }) {
		t.Error("Ben plays")
	}
	ben.say(map[string]any{"about": "ben as Brick"})
	ana.hear("Brick")
	ben.ws.CloseNow()
	if m := ana.hear(`"watchers":[]`); m == nil {
		t.Error("Ben is still there")
	}
	// Back again, and in the next game with the others.
	ben = &app{t: t}
	ben.ws, _, _ = websocket.Dial(t.Context(), url+name, nil)
	defer ben.ws.CloseNow()
	ben.say(map[string]any{"key": "secret-of-the-app-ben", "about": "ben", "watch": true})
	ben.hear("seed")
	ana.say(map[string]any{"stop": true})
	ana.hear("players")
	ana.say(map[string]any{"start": "again"})
	if m := ben.hear("again"); m["seats"] != 2.0 {
		t.Error(m)
	}
	if rooms, players := s.count(); rooms != 1 || players != 2 {
		t.Error(rooms, players)
	}
}
