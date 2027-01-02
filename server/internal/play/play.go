// Package play lets people play fast games together. It knows nothing of the
// games: sixty times a second it notes what each presses and tells all of them
// the same. The apps work out the game from that, each for itself.
package play

import (
	"context"
	"encoding/binary"
	"encoding/json"
	"fmt"
	"io"
	"math/rand/v2"
	"net/http"
	"regexp"
	"slices"
	"sync"
	"time"

	"github.com/coder/websocket"
)

const (
	perSecond = 60
	// How many ticks go in one message, and how many at the most when somebody
	// has to catch up.
	together = 2
	catchUp  = 600
	// How far ahead somebody can press.
	ahead = 120

	mostSeats = 8
	mostRooms = 40
	longest   = 20 * time.Minute * perSecond / time.Second // ticks
	longLobby = 30 * time.Minute

	// What one can tell the others in a minute, and how long everything else may
	// be.
	mostTells = 120
	mostAbout = 2 << 10

	// Gone is what somebody presses who isn't there any more. An app never sends
	// it.
	Gone = 0xffff
)

var aRoom = regexp.MustCompile(`^[0-9a-f]{16,64}$`)

// Server has the rooms.
type Server struct {
	// Allowed says who may come in.
	Allowed func(*http.Request) bool
	// Away is how long a seat is kept for who lost their connection.
	Away time.Duration
	// Silent is how long nothing may come from an app, which pings every second,
	// until its connection is taken for lost.
	Silent time.Duration
	// Lobby is how long a room stays without a game: half an hour if it is 0.
	Lobby time.Duration

	mu    sync.Mutex
	rooms map[string]*room
}

type player struct {
	// Key is a secret of the app, to have the seat back with.
	key   string
	about json.RawMessage
	conn  *conn
	press uint16
	// What it will press, by the tick it is meant for.
	next  []meant
	gone  bool
	since time.Time // without a connection
	// How often it told something in the minute that began then.
	tells  int
	minute time.Time
}

type meant struct {
	tick  int
	press uint16
}

type conn struct {
	wake chan struct{} // there is something to send
	from int           // the next tick to send
	says [][]byte      // to send before any more ticks
	stop context.CancelFunc
	bye  func(why string)
}

type room struct {
	s    *Server
	name string

	mu      sync.Mutex
	players []*player
	// While a game is on: what was pressed in each tick, by all.
	on bool
	// So many of the players are in the game. Who came later looks on.
	seats  int
	start  []byte
	ticks  [][]uint16
	end    chan struct{}
	closed bool
}

// What an app says. The first is who it is: Key and About. Then who sits first
// can begin a game with Start, and anybody can end it with Stop when it is over.
// With Leave one goes in the middle of it, and can come back with the same Key.
// Close is for who invited the others: the room is over for all, unless they
// play just now.
// A Ping comes back as it is, to see how long the way is.
// What one of them Tells, the others hear.
type said struct {
	Key  string `json:"key"`
	From int    `json:"from"`
	// Watch is from an app that can show a game in which it has no seat.
	Watch bool            `json:"watch"`
	About json.RawMessage `json:"about"`
	Start json.RawMessage `json:"start"`
	Stop  bool            `json:"stop"`
	Leave bool            `json:"leave"`
	Close bool            `json:"close"`
	Ping  int             `json:"ping"`
	// Tell is for all the others in the room, also during a game. It is
	// encrypted: how the apps find each other to talk.
	Tell string `json:"tell"`
}

type lobbySays struct {
	You     int               `json:"you"`
	Players []json.RawMessage `json:"players"`
	// Tells is there for apps to know that this server passes on what they tell.
	// One before 0.27 closes the connection of who sends that much.
	Tells bool `json:"tells"`
	// Alone: somebody can begin without any others, against bots of the app.
	Alone bool `json:"alone"`
}

// watchersSays is for all, during a game: who looks on. They sit behind those who
// play, and play along in the next one.
type watchersSays struct {
	Watchers []json.RawMessage `json:"watchers"`
}

type startSays struct {
	Start json.RawMessage `json:"start"`
	Seed  int             `json:"seed"`
	Seats int             `json:"seats"`
}

// Metrics of who plays now.
func (s *Server) Metrics(w io.Writer) {
	rooms, players := s.count()
	fmt.Fprintf(w, "# HELP dispatch_play_rooms Rooms for fast games there are now.\n# TYPE dispatch_play_rooms gauge\ndispatch_play_rooms %d\n", rooms)
	fmt.Fprintf(w, "# HELP dispatch_play_players Who is in them.\n# TYPE dispatch_play_players gauge\ndispatch_play_players %d\n", players)
}

func (s *Server) count() (rooms, players int) {
	s.mu.Lock()
	defer s.mu.Unlock()
	for _, r := range s.rooms {
		r.mu.Lock()
		for _, p := range r.players {
			if p.conn != nil {
				players++
			}
		}
		r.mu.Unlock()
	}
	return len(s.rooms), players
}

func (s *Server) room(name string) *room {
	s.mu.Lock()
	defer s.mu.Unlock()
	if r := s.rooms[name]; r != nil {
		return r
	}
	if len(s.rooms) >= mostRooms {
		return nil
	}
	if s.rooms == nil {
		s.rooms = map[string]*room{}
	}
	r := &room{s: s, name: name, end: make(chan struct{})}
	s.rooms[name] = r
	go r.watch()
	return r
}

func (s *Server) lobby() time.Duration {
	if s.Lobby > 0 {
		return s.Lobby
	}
	return longLobby
}

// peek is how many are in a room, and whether they play.
type peek struct {
	People  int  `json:"people"`
	Playing bool `json:"playing"`
	// Watch: who comes during a game can look on.
	Watch bool `json:"watch"`
}

func (s *Server) peek(name string) (p peek) {
	p.Watch = true
	s.mu.Lock()
	r := s.rooms[name]
	s.mu.Unlock()
	if r == nil {
		return p
	}
	r.mu.Lock()
	defer r.mu.Unlock()
	for _, one := range r.players {
		if one.conn != nil {
			p.People++
		}
	}
	p.Playing = r.on
	return p
}

// ServeHTTP is GET /v1/play/{room}, a WebSocket. Who knows the room's name, a
// long random one, is invited. Asked in the ordinary way, it tells how many are
// there.
func (s *Server) ServeHTTP(w http.ResponseWriter, req *http.Request) {
	name := req.PathValue("room")
	if !s.Allowed(req) {
		w.WriteHeader(http.StatusUnauthorized)
		return
	}
	if !aRoom.MatchString(name) {
		http.NotFound(w, req)
		return
	}
	if req.Header.Get("Upgrade") == "" {
		w.Header().Set("Content-Type", "application/json")
		w.Header().Set("Cache-Control", "no-store")
		json.NewEncoder(w).Encode(s.peek(name))
		return
	}
	ws, err := websocket.Accept(w, req, nil)
	if err != nil {
		return
	}
	defer ws.CloseNow()
	ws.SetReadLimit(24 << 10)
	ctx, cancel := context.WithCancel(req.Context())
	defer cancel()

	first, done := context.WithTimeout(ctx, 10*time.Second)
	_, raw, err := ws.Read(first)
	done()
	var hello said
	if err != nil || json.Unmarshal(raw, &hello) != nil || len(hello.Key) < 16 || len(hello.About) == 0 || len(raw) > mostAbout {
		ws.Close(websocket.StatusPolicyViolation, "say who you are")
		return
	}
	r := s.room(name)
	if r == nil {
		ws.Close(websocket.StatusTryAgainLater, "too many rooms")
		return
	}
	c := &conn{wake: make(chan struct{}, 1), stop: cancel, from: hello.From}
	c.bye = func(why string) { ws.Close(websocket.StatusPolicyViolation, why) }
	p, why := r.join(hello, c)
	if p == nil {
		ws.Close(websocket.StatusPolicyViolation, why)
		return
	}
	defer r.lost(p, c)
	go func() {
		defer cancel()
		r.tell(ctx, ws, c)
	}()
	for {
		// Who sleeps or lost the network doesn't say so.
		heard, done := context.WithTimeout(ctx, r.s.Silent)
		kind, raw, err := ws.Read(heard)
		done()
		if err != nil {
			return
		}
		if kind == websocket.MessageBinary {
			if len(raw) == 6 {
				r.pressed(p, int(binary.BigEndian.Uint32(raw)), binary.BigEndian.Uint16(raw[4:]))
			}
			continue
		}
		var what said
		if json.Unmarshal(raw, &what) != nil {
			return
		}
		switch {
		case what.Tell != "":
			r.pass(p, what.Tell)
		case len(raw) > mostAbout:
			return
		case what.Ping > 0:
			r.pong(c, what.Ping)
		case what.Stop:
			r.stop(p)
		case what.Close:
			r.close()
		case what.Leave:
			r.leave(p)
			return
		case len(what.Start) > 0:
			r.begin(p, what.Start)
		case len(what.About) > 0:
			r.change(p, what.About)
		}
	}
}

func (r *room) join(hello said, c *conn) (*player, string) {
	r.mu.Lock()
	defer r.mu.Unlock()
	if r.closed {
		return nil, "closed"
	}
	for _, p := range r.players {
		if p.key != hello.Key {
			continue
		}
		// Back again. The connection before may not know yet that it is dead.
		if p.conn != nil {
			p.conn.stop()
		}
		p.conn, p.gone = c, false
		if r.on {
			// Who begins anew has to know who the others are too.
			if hello.From <= 0 {
				r.introduce(p)
			}
			c.from = min(max(hello.From, 0), len(r.ticks))
			c.say(r.start)
		} else {
			c.from = len(r.ticks)
			r.lobby()
		}
		return p, ""
	}
	if r.on && !hello.Watch {
		return nil, "started"
	}
	if len(r.players) >= mostSeats {
		return nil, "full"
	}
	p := &player{key: hello.Key, about: hello.About, conn: c}
	r.players = append(r.players, p)
	if r.on {
		// From the beginning: the app has to work out how it stands.
		r.introduce(p)
		c.say(r.start)
		r.watchers()
		return p, ""
	}
	c.from = len(r.ticks)
	r.lobby()
	return p, ""
}

// lost keeps the seat for a while during a game. Before it, nobody waits.
func (r *room) lost(p *player, c *conn) {
	r.mu.Lock()
	defer r.mu.Unlock()
	if p.conn != c {
		return
	}
	p.conn, p.press, p.next, p.since = nil, 0, nil, time.Now()
	if !r.on {
		r.tidy()
	} else if r.watches(p) {
		r.players = slices.DeleteFunc(r.players, func(o *player) bool { return o == p })
		r.watchers()
	}
}

// pressed is for a tick to come, so that who presses knows when it counts. When
// it is late, it counts in the next one.
func (r *room) pressed(p *player, tick int, press uint16) {
	r.mu.Lock()
	defer r.mu.Unlock()
	if r.on && !r.watches(p) && press != Gone && tick <= len(r.ticks)+ahead && len(p.next) < ahead {
		p.next = append(p.next, meant{tick, press})
	}
}

func (r *room) pong(c *conn, n int) {
	r.mu.Lock()
	defer r.mu.Unlock()
	c.say(fmt.Appendf(nil, `{"pong":%d}`, n))
}

// pass tells the others. Too much of it is not worth a connection, it's just
// not passed on.
func (r *room) pass(by *player, what string) {
	raw, _ := json.Marshal(map[string]string{"told": what})
	r.mu.Lock()
	defer r.mu.Unlock()
	if time.Since(by.minute) > time.Minute {
		by.tells, by.minute = 0, time.Now()
	}
	if by.tells++; by.tells > mostTells {
		return
	}
	for _, p := range r.players {
		// Who is slow must not be let go for it.
		if p != by && p.conn != nil && len(p.conn.says) < 32 {
			p.conn.say(raw)
		}
	}
}

func (r *room) change(p *player, about json.RawMessage) {
	r.mu.Lock()
	defer r.mu.Unlock()
	if !r.on {
		p.about = about
		r.lobby()
	} else if r.watches(p) {
		p.about = about
		r.watchers()
	}
}

// tidy takes away who isn't there, between games.
func (r *room) tidy() {
	var here []*player
	for _, p := range r.players {
		if p.conn != nil {
			here = append(here, p)
		}
	}
	r.players = here
	r.lobby()
}

// lobby tells everybody who is there.
func (r *room) lobby() {
	for _, p := range r.players {
		if p.conn != nil {
			r.introduce(p)
		}
	}
}

// watches tells whether one of them has no seat in the game that goes on.
func (r *room) watches(p *player) bool {
	return r.on && slices.Index(r.players, p) >= r.seats
}

func (r *room) watchers() {
	says := watchersSays{Watchers: []json.RawMessage{}}
	for _, p := range r.players[r.seats:] {
		says.Watchers = append(says.Watchers, p.about)
	}
	raw, _ := json.Marshal(says)
	for _, p := range r.players {
		if p.conn != nil {
			p.conn.say(raw)
		}
	}
}

// introduce tells one of them.
func (r *room) introduce(to *player) {
	says := lobbySays{Players: make([]json.RawMessage, len(r.players)), Tells: true, Alone: true}
	for i, p := range r.players {
		says.Players[i] = p.about
		if p == to {
			says.You = i
		}
	}
	raw, _ := json.Marshal(says)
	to.conn.say(raw)
}

// leave is for who goes on purpose: nobody has to wait whether they come back.
func (r *room) leave(p *player) {
	r.mu.Lock()
	defer r.mu.Unlock()
	if r.on {
		p.gone = true
	}
}

func (r *room) begin(by *player, how json.RawMessage) {
	r.mu.Lock()
	defer r.mu.Unlock()
	if r.on || r.closed || len(r.players) == 0 || r.players[0] != by {
		return
	}
	r.on, r.ticks, r.seats = true, nil, len(r.players)
	r.start, _ = json.Marshal(startSays{Start: how, Seed: 1 + rand.IntN(0x7ffffffd), Seats: len(r.players)})
	for _, p := range r.players {
		p.press, p.next, p.gone = 0, nil, false
		if p.conn != nil {
			p.conn.from = 0
			p.conn.say(r.start)
		}
	}
	r.end = make(chan struct{})
	go r.run(r.end)
}

// close tells all that the room is over. It is taken away by watch.
func (r *room) close() {
	r.mu.Lock()
	defer r.mu.Unlock()
	if !r.on && !r.closed {
		r.shut()
	}
}

func (r *room) shut() {
	r.closed = true
	for _, p := range r.players {
		if p.conn != nil {
			// It waits for an answer.
			go p.conn.bye("closed")
		}
	}
}

func (r *room) stop(by *player) {
	r.mu.Lock()
	defer r.mu.Unlock()
	if !r.watches(by) {
		r.over()
	}
}

func (r *room) over() {
	if !r.on {
		return
	}
	r.on = false
	close(r.end)
	r.tidy()
}

// run notes what is pressed, at an even pace, also after a hiccup.
func (r *room) run(end chan struct{}) {
	tick := time.NewTicker(time.Second / perSecond)
	defer tick.Stop()
	began := time.Now()
	for {
		select {
		case <-end:
			return
		case <-tick.C:
		}
		if !r.note(end, int(time.Since(began)*perSecond/time.Second)) {
			return
		}
	}
}

func (r *room) note(end chan struct{}, due int) bool {
	r.mu.Lock()
	defer r.mu.Unlock()
	if !r.on || r.end != end {
		return false
	}
	here := 0
	for _, p := range r.players[:r.seats] {
		if p.conn == nil && time.Since(p.since) > r.s.Away {
			p.gone = true
		}
		if !p.gone {
			here++
		}
	}
	if here == 0 || len(r.ticks) >= int(longest) {
		r.over()
		return false
	}
	for len(r.ticks) < due {
		now := make([]uint16, r.seats)
		for i, p := range r.players[:r.seats] {
			// One in a tick: a quick tap must not be lost when both are late.
			if len(p.next) > 0 && p.next[0].tick <= len(r.ticks) {
				p.press, p.next = p.next[0].press, p.next[1:]
			}
			now[i] = p.press
			if p.gone {
				now[i] = Gone
			}
		}
		r.ticks = append(r.ticks, now)
	}
	for _, p := range r.players {
		if p.conn != nil && len(r.ticks)-p.conn.from >= together {
			p.conn.poke()
		}
	}
	return true
}

// say is for the lobby and the start. Who doesn't listen is let go, so that it
// can't pile up.
func (c *conn) say(raw []byte) {
	if len(c.says) >= 64 {
		c.stop()
		return
	}
	c.says = append(c.says, raw)
	c.poke()
}

func (c *conn) poke() {
	select {
	case c.wake <- struct{}{}:
	default:
	}
}

// tell sends one of them what there is. Who is slow gets more at once later,
// and the others don't notice.
func (r *room) tell(ctx context.Context, ws *websocket.Conn, c *conn) {
	for {
		select {
		case <-ctx.Done():
			return
		case <-c.wake:
		}
		for {
			r.mu.Lock()
			says := c.says
			c.says = nil
			var raw []byte
			if n := min(len(r.ticks)-c.from, catchUp); n > 0 {
				raw = make([]byte, 4, 4+n*r.seats*2)
				binary.BigEndian.PutUint32(raw, uint32(c.from))
				for _, t := range r.ticks[c.from : c.from+n] {
					for _, p := range t {
						raw = binary.BigEndian.AppendUint16(raw, p)
					}
				}
				c.from += n
			}
			on := r.on
			r.mu.Unlock()
			if len(says) == 0 && raw == nil {
				break
			}
			// The start comes before the ticks, and the last ticks before the news
			// that it is over.
			if !on && raw != nil && write(ctx, ws, websocket.MessageBinary, raw) != nil {
				return
			}
			for _, s := range says {
				if write(ctx, ws, websocket.MessageText, s) != nil {
					return
				}
			}
			if on && raw != nil && write(ctx, ws, websocket.MessageBinary, raw) != nil {
				return
			}
		}
	}
}

func write(ctx context.Context, ws *websocket.Conn, kind websocket.MessageType, raw []byte) error {
	ctx, cancel := context.WithTimeout(ctx, 5*time.Second)
	defer cancel()
	return ws.Write(ctx, kind, raw)
}

// watch closes the room when it is empty, or nothing happens in it.
func (r *room) watch() {
	idle := time.Now()
	for range time.Tick(time.Second) {
		r.mu.Lock()
		if r.on {
			idle = time.Now()
		}
		if !r.closed && !r.on && (len(r.players) == 0 || time.Since(idle) > r.s.lobby()) {
			// Told why, or an app that is still there would come right back.
			r.shut()
		}
		if r.closed {
			r.mu.Unlock()
			r.s.mu.Lock()
			delete(r.s.rooms, r.name)
			r.s.mu.Unlock()
			return
		}
		r.mu.Unlock()
	}
}
