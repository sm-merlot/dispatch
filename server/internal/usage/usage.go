// Package usage adds up which features of the app are used, without anything
// about who uses them. An app keeps count itself, and sends its numbers once a
// day.
package usage

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"maps"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"
)

// Features are all that is counted. Anything else in a report is left out, so
// that nothing can come along by mistake. The app has the same list, in
// lib/usage/usage.dart.
var Features = func() []string {
	all := []string{
		"sticker", "gif", "reaction", "poll", "voice_message", "file", "location", "live_location",
		"call", "video_call", "screen_share", "group", "invite", "theme", "search", "star",
	}
	for _, g := range Games {
		all = append(all, "game_"+g+"_started", "game_"+g+"_finished")
	}
	return all
}()

// Games by the ids they have in the app.
var Games = []string{"ttt", "four", "chess", "ships", "hangman", "draw", "know", "words", "gin", "last", "dots", "duel", "signs", "rent"}

var (
	systems   = []string{"android", "ios", "macos"}
	languages = []string{"en", "fr", "de"}

	// A chat server, as four digits of a hash of its name: enough to tell servers
	// apart, too few to be sure of a name.
	aServer = regexp.MustCompile(`^[0-9a-f]{4}$`)

	aVersion = regexp.MustCompile(`^\d{1,3}\.\d{1,3}\.\d{1,3}$`)
)

const (
	// Nobody does something more often in a day.
	most = 1000
	// Reports from all apps together in an hour. The address is open to all.
	perHour = 500
	// How many versions are kept apart. The oldest goes first.
	versionsKept = 30
	// How many chat servers are kept apart. Further ones are not counted: the
	// address is open to all, who could make them up.
	serversKept = 500
	// An app has only so many accounts.
	serversEach = 5
)

// Report is what an app sends. It has no id, and nothing here is kept but the
// sums.
type Report struct {
	System   string         `json:"system"`
	Language string         `json:"language"`
	Version  string         `json:"version"`
	Counts   map[string]int `json:"counts"`
	Servers  []string       `json:"servers"`
}

type sums struct {
	Used    map[string]int `json:"used"`
	Reports map[string]int `json:"reports"` // by "system language"
	// What was used, by the version of the app.
	Versions map[string]map[string]int `json:"versions"`
	Servers  map[string]int            `json:"servers"` // reports, by the chat server's code
}

// Server keeps the sums in File.
type Server struct {
	File string
	Log  *slog.Logger

	mu    sync.Mutex
	sums  sums
	hour  time.Time
	taken int
}

// Start reads what was counted before.
func (s *Server) Start() error {
	s.sums = sums{map[string]int{}, map[string]int{}, map[string]map[string]int{}, map[string]int{}}
	raw, err := os.ReadFile(s.File)
	if errors.Is(err, os.ErrNotExist) {
		return nil
	}
	if err != nil {
		return err
	}
	if err := json.Unmarshal(raw, &s.sums); err != nil {
		return fmt.Errorf("%s: %w", s.File, err)
	}
	return nil
}

// ServeHTTP takes a report.
func (s *Server) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	var in Report
	if json.NewDecoder(http.MaxBytesReader(w, r.Body, 8<<10)).Decode(&in) != nil ||
		!slices.Contains(systems, in.System) || !slices.Contains(languages, in.Language) || !aVersion.MatchString(in.Version) {
		http.Error(w, "not a report", http.StatusBadRequest)
		return
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	if now := time.Now().Truncate(time.Hour); now != s.hour {
		s.hour, s.taken = now, 0
	}
	if s.taken++; s.taken > perHour {
		http.Error(w, "too many reports, try again later", http.StatusTooManyRequests)
		return
	}
	next := sums{maps.Clone(s.sums.Used), maps.Clone(s.sums.Reports), maps.Clone(s.sums.Versions), maps.Clone(s.sums.Servers)}
	if next.Servers == nil {
		next.Servers = map[string]int{} // a file from before
	}
	version := maps.Clone(next.Versions[in.Version])
	if version == nil {
		version = map[string]int{}
	}
	next.Versions[in.Version] = version
	if len(next.Versions) > versionsKept {
		delete(next.Versions, slices.MinFunc(slices.Collect(maps.Keys(next.Versions)), older))
	}
	for name, n := range in.Counts {
		if n > 0 && slices.Contains(Features, name) {
			next.Used[name] += min(n, most)
			version[name] += min(n, most)
		}
	}
	next.Reports[in.System+" "+in.Language]++
	slices.Sort(in.Servers)
	codes := slices.Compact(in.Servers)
	for _, code := range codes[:min(serversEach, len(codes))] {
		if _, known := next.Servers[code]; aServer.MatchString(code) && (known || len(next.Servers) < serversKept) {
			next.Servers[code]++
		}
	}
	if err := s.save(next); err != nil {
		s.Log.Error("usage", "err", err)
		http.Error(w, "can't save", http.StatusInternalServerError)
		return
	}
	s.sums = next
	w.WriteHeader(http.StatusNoContent)
}

func older(a, b string) int {
	numbers := func(v string) (all []int) {
		for part := range strings.SplitSeq(v, ".") {
			n, _ := strconv.Atoi(part)
			all = append(all, n)
		}
		return all
	}
	return slices.Compare(numbers(a), numbers(b))
}

func (s *Server) save(next sums) error {
	raw, err := json.Marshal(next)
	if err != nil {
		return err
	}
	tmp, err := os.CreateTemp(filepath.Dir(s.File), ".usage-*")
	if err != nil {
		return err
	}
	defer os.Remove(tmp.Name())
	_, err = tmp.Write(raw)
	if err := errors.Join(err, tmp.Close()); err != nil {
		return err
	}
	return os.Rename(tmp.Name(), s.File)
}

// Metrics are for Prometheus. All are there from the start, or the first one
// of each would not count as an increase.
func (s *Server) Metrics(w io.Writer) {
	s.mu.Lock()
	defer s.mu.Unlock()
	fmt.Fprint(w, "# HELP dispatch_used_total How often a feature of the app was used, on all devices that count.\n# TYPE dispatch_used_total counter\n")
	for _, f := range Features {
		fmt.Fprintf(w, "dispatch_used_total{feature=%q} %d\n", f, s.sums.Used[f])
	}
	// Not a counter: a new version comes with numbers, which would not count as
	// an increase.
	if len(s.sums.Versions) > 0 {
		fmt.Fprint(w, "# HELP dispatch_used_in_version How often a feature was used in a version of the app, in all.\n# TYPE dispatch_used_in_version gauge\n")
	}
	for _, v := range slices.SortedFunc(maps.Keys(s.sums.Versions), older) {
		for _, f := range Features {
			if n := s.sums.Versions[v][f]; n > 0 {
				fmt.Fprintf(w, "dispatch_used_in_version{version=%q,feature=%q} %d\n", v, f, n)
			}
		}
	}
	if len(s.sums.Servers) > 0 {
		fmt.Fprint(w, "# HELP dispatch_usage_server_reports Reports from apps on a chat server, by a code for it.\n# TYPE dispatch_usage_server_reports gauge\n")
	}
	for _, code := range slices.Sorted(maps.Keys(s.sums.Servers)) {
		fmt.Fprintf(w, "dispatch_usage_server_reports{server=%q} %d\n", code, s.sums.Servers[code])
	}
	fmt.Fprint(w, "# HELP dispatch_usage_reports_total Reports from apps, at most one a day from each.\n# TYPE dispatch_usage_reports_total counter\n")
	for _, sys := range systems {
		for _, l := range languages {
			fmt.Fprintf(w, "dispatch_usage_reports_total{system=%q,language=%q} %d\n", sys, l, s.sums.Reports[sys+" "+l])
		}
	}
}
