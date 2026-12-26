// Package tiles passes on the pieces of OpenStreetMap's map to the apps, and
// keeps them. So OpenStreetMap sees this server and none of the phones, and is
// asked only once for what everybody looks at.
//
// Its rules: https://operations.osmfoundation.org/policies/tiles/. Only what
// somebody looks at is fetched, never anything ahead.
package tiles

import (
	"bytes"
	"cmp"
	"context"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"log/slog"
	"net/http"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"
)

const (
	upstream = "https://tile.openstreetmap.org"
	deepest  = 19
	// least is how long OpenStreetMap wants a piece to be kept where it
	// doesn't say.
	least   = 7 * 24 * time.Hour
	maxTile = 1 << 20
)

// Server hands out the pieces.
type Server struct {
	// Dir is where they are kept, and Most how many bytes of them.
	Dir  string
	Most int64
	// KeyFile holds what the passwords are made with. It is made when it is
	// missing, and nobody else needs it.
	KeyFile string
	// Agent tells OpenStreetMap who asks. It has to name a contact.
	Agent  string
	Client *http.Client
	Log    *slog.Logger

	url string // for tests
	key []byte

	mu    sync.Mutex
	under map[string]*fetching
	size  int64

	// slots limits how much is asked for at once.
	slots chan struct{}
}

type fetching struct {
	done chan struct{}
	tile *tile
	err  error
}

// tile is a piece as it is kept: this as a line of JSON, then the picture.
type tile struct {
	ETag     string    `json:"etag,omitempty"`
	Modified string    `json:"modified,omitempty"`
	Until    time.Time `json:"until"`
	png      []byte
}

var errNone = errors.New("there is no such piece")

// Start counts what is kept already.
func (s *Server) Start() error {
	if s.Agent == "" {
		return errors.New("the map needs a contact")
	}
	if err := s.readKey(); err != nil {
		return err
	}
	s.under, s.slots = map[string]*fetching{}, make(chan struct{}, 4)
	s.url = cmp.Or(s.url, upstream)
	if err := os.MkdirAll(s.Dir, 0o755); err != nil {
		return err
	}
	s.prune()
	return nil
}

func (s *Server) readKey() (err error) {
	s.key, err = os.ReadFile(s.KeyFile)
	if err == nil && len(s.key) >= 32 {
		return nil
	}
	if err != nil && !errors.Is(err, fs.ErrNotExist) {
		return err
	}
	s.key = []byte(rand.Text() + rand.Text())
	return os.WriteFile(s.KeyFile, s.key, 0o600)
}

// Password gives one for a day. Only for the chat server, which passes it on to
// everyone who is logged in there: that is how the server knows whom to let see
// the map.
func (s *Server) Password(w http.ResponseWriter, _ *http.Request) {
	end := time.Now().Add(24 * time.Hour).Unix()
	name := strconv.FormatInt(end, 10)
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "no-store")
	json.NewEncoder(w).Encode(map[string]any{"username": name, "password": s.password(name), "expires": end})
}

func (s *Server) password(name string) string {
	mac := hmac.New(sha256.New, s.key)
	mac.Write([]byte(name))
	return base64.RawURLEncoding.EncodeToString(mac.Sum(nil))
}

// ServeHTTP answers GET /v1/tiles/{z}/{x}/{y}.
func (s *Server) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	if !s.Allowed(r) {
		w.WriteHeader(http.StatusUnauthorized)
		return
	}
	z, errZ := strconv.Atoi(r.PathValue("z"))
	x, errX := strconv.Atoi(r.PathValue("x"))
	y, errY := strconv.Atoi(r.PathValue("y"))
	if errors.Join(errZ, errX, errY) != nil || z < 0 || z > deepest || x < 0 || y < 0 || x >= 1<<z || y >= 1<<z {
		http.NotFound(w, r)
		return
	}
	t, err := s.get(r.Context(), fmt.Sprintf("%d/%d/%d", z, x, y))
	switch {
	case errors.Is(err, errNone):
		http.NotFound(w, r)
		return
	case err != nil:
		// Not which piece: that is where somebody is.
		s.Log.Warn("map", "err", err)
		http.Error(w, "the map can't be reached", http.StatusBadGateway)
		return
	}
	w.Header().Set("Content-Type", "image/png")
	// An old one, when there is no newer: ask again soon.
	left := max(time.Until(t.Until), 5*time.Minute)
	w.Header().Set("Cache-Control", fmt.Sprintf("private, max-age=%d", int(left.Seconds())))
	if t.ETag != "" {
		w.Header().Set("ETag", t.ETag)
	}
	http.ServeContent(w, r, "", time.Time{}, bytes.NewReader(t.png))
}

// Allowed checks a password: its name is when it ends.
func (s *Server) Allowed(r *http.Request) bool {
	name, password, ok := r.BasicAuth()
	if !ok {
		return false
	}
	end, err := strconv.ParseInt(name, 10, 64)
	return err == nil && time.Now().Unix() <= end && hmac.Equal([]byte(s.password(name)), []byte(password))
}

func (s *Server) get(ctx context.Context, name string) (*tile, error) {
	kept := s.read(name)
	if kept != nil && time.Now().Before(kept.Until) {
		return kept, nil
	}
	s.mu.Lock()
	f := s.under[name]
	if f == nil {
		f = &fetching{done: make(chan struct{})}
		s.under[name] = f
		// Goes on when the one who asked is gone: it is kept.
		go func() {
			ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
			defer cancel()
			f.tile, f.err = s.fetch(ctx, name, kept)
			s.mu.Lock()
			delete(s.under, name)
			s.mu.Unlock()
			close(f.done)
		}()
	}
	s.mu.Unlock()
	select {
	case <-f.done:
	case <-ctx.Done():
		return nil, ctx.Err()
	}
	if f.err != nil && kept != nil && !errors.Is(f.err, errNone) {
		return kept, nil
	}
	return f.tile, f.err
}

// fetch asks OpenStreetMap, or whether [old] is still good.
func (s *Server) fetch(ctx context.Context, name string, old *tile) (*tile, error) {
	select {
	case s.slots <- struct{}{}:
		defer func() { <-s.slots }()
	case <-ctx.Done():
		return nil, ctx.Err()
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, s.url+"/"+name+".png", nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("User-Agent", s.Agent)
	if old != nil && old.ETag != "" {
		req.Header.Set("If-None-Match", old.ETag)
	} else if old != nil && old.Modified != "" {
		req.Header.Set("If-Modified-Since", old.Modified)
	}
	resp, err := s.Client.Do(req)
	if err != nil {
		// The error names the address, and that the place.
		return nil, errors.New("no answer")
	}
	defer resp.Body.Close()
	t := &tile{ETag: resp.Header.Get("ETag"), Modified: resp.Header.Get("Last-Modified"), Until: until(resp.Header)}
	switch {
	case resp.StatusCode == http.StatusNotModified && old != nil:
		t.png = old.png
		t.ETag, t.Modified = cmp.Or(t.ETag, old.ETag), cmp.Or(t.Modified, old.Modified)
	case resp.StatusCode == http.StatusOK:
		t.png, err = io.ReadAll(io.LimitReader(resp.Body, maxTile+1))
		if err != nil || len(t.png) > maxTile || !bytes.HasPrefix(t.png, []byte("\x89PNG")) {
			return nil, errors.New("the answer is no picture")
		}
	case resp.StatusCode == http.StatusNotFound:
		return nil, errNone
	default:
		return nil, errors.New(resp.Status)
	}
	if err := s.keep(name, t); err != nil {
		s.Log.Warn("map: can't keep it", "err", err)
	}
	return t, nil
}

func until(h http.Header) time.Time {
	for part := range strings.SplitSeq(h.Get("Cache-Control"), ",") {
		if n, ok := strings.CutPrefix(strings.TrimSpace(part), "max-age="); ok {
			if seconds, err := strconv.Atoi(n); err == nil && seconds > 0 {
				age, _ := strconv.Atoi(h.Get("Age"))
				return time.Now().Add(time.Duration(seconds-age) * time.Second)
			}
		}
	}
	return time.Now().Add(least)
}

func (s *Server) read(name string) *tile {
	file := filepath.Join(s.Dir, filepath.FromSlash(name))
	raw, err := os.ReadFile(file)
	if err != nil {
		return nil
	}
	head, png, ok := bytes.Cut(raw, []byte("\n"))
	t := &tile{png: png}
	if !ok || json.Unmarshal(head, t) != nil {
		return nil
	}
	// The ones not looked at for longest go first.
	now := time.Now()
	os.Chtimes(file, now, now)
	return t
}

func (s *Server) keep(name string, t *tile) error {
	head, err := json.Marshal(t)
	if err != nil {
		return err
	}
	file := filepath.Join(s.Dir, filepath.FromSlash(name))
	if err := os.MkdirAll(filepath.Dir(file), 0o755); err != nil {
		return err
	}
	raw := slices.Concat(head, []byte("\n"), t.png)
	tmp := file + ".new" // only one fetches it
	if err := errors.Join(os.WriteFile(tmp, raw, 0o644), os.Rename(tmp, file)); err != nil {
		return err
	}
	s.mu.Lock()
	s.size += int64(len(raw))
	full := s.size > s.Most
	s.mu.Unlock()
	if full {
		s.prune()
	}
	return nil
}

// prune counts what is kept, and makes room when it is too much.
func (s *Server) prune() {
	type file struct {
		path string
		size int64
		seen time.Time
	}
	var all []file
	var size int64
	filepath.WalkDir(s.Dir, func(path string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() {
			return nil
		}
		if info, err := d.Info(); err == nil {
			all = append(all, file{path, info.Size(), info.ModTime()})
			size += info.Size()
		}
		return nil
	})
	if size > s.Most {
		slices.SortFunc(all, func(a, b file) int { return a.seen.Compare(b.seen) })
		for _, f := range all {
			if size <= s.Most*9/10 {
				break
			}
			if os.Remove(f.path) == nil {
				size -= f.size
			}
		}
	}
	s.mu.Lock()
	s.size = size
	s.mu.Unlock()
}
