// Package projects tells how the repositories are doing: their builds, their
// open pull requests and their newest versions.
package projects

import (
	"cmp"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"net/url"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"
)

// State of a build, as the apps show it.
type State string

const (
	Running State = "running"
	Failed  State = "failed"
	Passed  State = "passed"
)

// Build is one run of a workflow. Times are epoch seconds.
type Build struct {
	Name   string `json:"name"`
	Title  string `json:"title,omitempty"`
	Branch string `json:"branch,omitempty"`
	State  State  `json:"state"`
	At     int64  `json:"at"`
	// End is when it was over, 0 while it runs.
	End int64  `json:"end,omitempty"`
	URL string `json:"url"`
}

// Version is one that was released.
type Version struct {
	// Name is the part of the repository it is of. Empty when it is of all.
	Name    string `json:"name,omitempty"`
	Version string `json:"version"`
	At      int64  `json:"at,omitempty"`
	URL     string `json:"url,omitempty"`
}

// Pull is an open pull request.
type Pull struct {
	Number int    `json:"number"`
	Title  string `json:"title"`
	Author string `json:"author"`
	Draft  bool   `json:"draft,omitempty"`
	// Release: merging it releases a version.
	Release bool `json:"release,omitempty"`
	// State of its builds. Empty when it has none.
	State State `json:"state,omitempty"`
	// SHA is the commit that all this is about.
	SHA string `json:"sha"`
	// Workflows: it changes those, which a GitHub App may not merge.
	Workflows bool `json:"workflows,omitempty"`
	// Releasing: its release was asked for and waits for the tests.
	Releasing bool `json:"releasing,omitempty"`
	// Versions are those that it releases.
	Versions []Version `json:"versions,omitempty"`
	Updated  int64     `json:"updated"`
	URL      string    `json:"url"`
}

// Project is a repository in short.
type Project struct {
	Repo string `json:"repo"`
	URL  string `json:"url"`
	// Agent is who works on it, by name. Empty when nobody does.
	Agent string `json:"agent,omitempty"`
	// Sites are its websites.
	Sites []string `json:"sites,omitempty"`
	// Build is the one on the main branch that tells how it is doing.
	Build *Build `json:"build,omitempty"`
	Pulls int    `json:"pulls,omitempty"`
	// Versions has the newest of each part.
	Versions []Version `json:"versions,omitempty"`
}

// Detail is a project's page.
type Detail struct {
	Project
	Builds   []Build   `json:"builds"`
	Open     []Pull    `json:"open"`
	Released []Version `json:"released"`
	// CanMerge: a pull request can be merged (POST .../pulls/<number>/merge),
	// and one that releases be released (.../release).
	CanMerge bool `json:"can_merge,omitempty"`
}

// Reader reads the projects from GitHub.
type Reader struct {
	GitHub *GitHub
	Log    *slog.Logger
	// Images are those whose tags are the versions of a repository that has no
	// releases, by the repository: "ghcr.io/owner/name".
	Images map[string][]string
	// Merges has how pull requests are merged, by the repository: "merge" or
	// "rebase". Without one they are squashed.
	Merges map[string]string
	Client *http.Client

	mu    sync.Mutex
	known map[string]repo
	last  map[string]Project
}

type repo struct {
	Name     string `json:"name"`
	FullName string `json:"full_name"`
	Branch   string `json:"default_branch"`
	URL      string `json:"html_url"`
	Archived bool   `json:"archived"`
	Homepage string `json:"homepage"`
}

// project is what is known of it without asking any further.
func (x repo) project() Project {
	p := Project{Repo: x.Name, URL: x.URL}
	if x.Homepage != "" {
		p.Sites = []string{x.Homepage}
	}
	return p
}

// ErrUnknown: there is no such project.
var ErrUnknown = errors.New("no such project")

// All reads every project, by name. One that can't be read stays as it was.
func (r *Reader) All(ctx context.Context) ([]Project, error) {
	var repos []repo
	for page := 1; ; page++ {
		var got struct {
			Repositories []repo `json:"repositories"`
		}
		if err := r.GitHub.get(ctx, fmt.Sprintf("/installation/repositories?per_page=100&page=%d", page), &got); err != nil {
			return nil, err
		}
		repos = append(repos, got.Repositories...)
		if len(got.Repositories) < 100 {
			break
		}
	}
	repos = slices.DeleteFunc(repos, func(x repo) bool { return x.Archived })
	known := make(map[string]repo, len(repos))
	for _, x := range repos {
		known[x.Name] = x
	}
	r.mu.Lock()
	r.known = known
	last := r.last
	r.mu.Unlock()

	all := make([]Project, len(repos))
	var wg sync.WaitGroup
	slots := make(chan struct{}, 6)
	for i, x := range repos {
		wg.Go(func() {
			slots <- struct{}{}
			defer func() { <-slots }()
			p, err := r.short(ctx, x)
			if err != nil {
				r.Log.Warn("project not read", "repo", x.Name, "err", err)
				var had bool
				if p, had = last[x.Name]; !had {
					p = x.project()
				}
			}
			all[i] = p
		})
	}
	wg.Wait()
	slices.SortFunc(all, func(a, b Project) int { return strings.Compare(strings.ToLower(a.Repo), strings.ToLower(b.Repo)) })
	last = make(map[string]Project, len(all))
	for _, p := range all {
		last[p.Repo] = p
	}
	r.mu.Lock()
	r.last = last
	r.mu.Unlock()
	return all, nil
}

func (r *Reader) short(ctx context.Context, x repo) (Project, error) {
	p := x.project()
	runs, err := r.runs(ctx, x, "branch="+url.QueryEscape(x.Branch)+"&per_page=30")
	if err != nil {
		return p, err
	}
	p.Build = telling(runs)
	pulls, err := r.pulls(ctx, x)
	if err != nil {
		return p, err
	}
	p.Pulls = len(pulls)
	released, err := r.released(ctx, x)
	if err != nil {
		return p, err
	}
	p.Versions = newest(released)
	return p, nil
}

// One reads the page of a project.
func (r *Reader) One(ctx context.Context, name string) (Detail, error) {
	r.mu.Lock()
	x, ok := r.known[name]
	r.mu.Unlock()
	if !ok {
		return Detail{}, ErrUnknown
	}
	d := Detail{Project: x.project(), Builds: []Build{}, Open: []Pull{}, Released: []Version{}, CanMerge: r.GitHub.Writes()}
	// All at once: each takes GitHub a while.
	err := together(func() error {
		runs, err := r.runs(ctx, x, "per_page=50")
		for _, y := range runs {
			if s := y.state(); s != "" && len(d.Builds) < 15 {
				d.Builds = append(d.Builds, y.build(s))
			}
		}
		return err
	}, func() error {
		main, err := r.runs(ctx, x, "branch="+url.QueryEscape(x.Branch)+"&per_page=30")
		d.Build = telling(main)
		return err
	}, func() error {
		pulls, err := r.pulls(ctx, x)
		d.Pulls = len(pulls)
		d.Open = make([]Pull, min(len(pulls), 20))
		var wg sync.WaitGroup
		for i := range d.Open {
			wg.Go(func() { d.Open[i] = r.open(ctx, x, pulls[i]) })
		}
		wg.Wait()
		return err
	}, func() error {
		released, err := r.released(ctx, x)
		d.Versions = newest(released)
		of := map[string]int{}
		for _, v := range released {
			if of[v.Name]++; of[v.Name] <= 10 { // of each part
				d.Released = append(d.Released, v)
			}
		}
		return err
	})
	return d, err
}

// together does all of it at the same time.
func together(all ...func() error) error {
	errs := make([]error, len(all))
	var wg sync.WaitGroup
	for i, do := range all {
		wg.Go(func() { errs[i] = do() })
	}
	wg.Wait()
	return errors.Join(errs...)
}

// open reads what there is to know about a pull request. What can't be read is
// left out: the rest is still worth showing.
func (r *Reader) open(ctx context.Context, x repo, y pull) Pull {
	p := Pull{
		Number: y.Number, Title: y.Title, Author: strings.TrimSuffix(y.User.Login, "[bot]"), Draft: y.Draft,
		Release: strings.HasPrefix(y.Head.Ref, releases), Updated: y.Updated.Unix(), URL: y.URL, SHA: y.Head.SHA, Releasing: y.releasing(), Versions: y.versions(x.Name),
	}
	var wg sync.WaitGroup
	wg.Go(func() {
		var err error
		if p.Workflows, err = r.workflows(ctx, x, y.Number); err != nil {
			r.Log.Warn("files of a pull request not read", "repo", x.Name, "number", y.Number, "err", err)
		}
	})
	wg.Go(func() {
		runs, err := r.runs(ctx, x, "head_sha="+url.QueryEscape(y.Head.SHA)+"&per_page=30")
		if err != nil {
			r.Log.Warn("builds of a pull request not read", "repo", x.Name, "number", y.Number, "err", err)
		} else if b := telling(runs); b != nil {
			p.State = b.State
		}
	})
	wg.Wait()
	return p
}

// workflows: the pull request changes some.
func (r *Reader) workflows(ctx context.Context, x repo, number int) (bool, error) {
	var files []struct {
		Name string `json:"filename"`
		Was  string `json:"previous_filename"`
	}
	err := r.GitHub.get(ctx, fmt.Sprintf("/repos/%s/pulls/%d/files?per_page=100", x.FullName, number), &files)
	const place = ".github/workflows/"
	for _, f := range files {
		if strings.HasPrefix(f.Name, place) || strings.HasPrefix(f.Was, place) {
			return true, err
		}
	}
	return false, err
}

// No says why something is not done, in words for the user.
type No string

func (n No) Error() string { return string(n) }

// Merge merges a pull request, as it was at the commit sha: one that has
// changed since is not what the user saw.
func (r *Reader) Merge(ctx context.Context, name string, number int, sha string) error {
	x, p, err := r.asSeen(ctx, name, number, sha)
	if err != nil {
		return err
	}
	switch {
	case p.Draft:
		return No("it is a draft")
	case strings.HasPrefix(p.Head.Ref, releases):
		return No("it is a release")
	}
	runs, err := r.runs(ctx, x, "head_sha="+url.QueryEscape(sha)+"&per_page=30")
	if err != nil {
		return err
	}
	if b := telling(runs); b != nil && b.State != Passed {
		return No("its builds have not passed")
	}
	how := cmp.Or(r.Merges[name], "squash")
	err = r.send(ctx, http.MethodPut, fmt.Sprintf("/repos/%s/pulls/%d/merge", x.FullName, number), map[string]string{"sha": sha, "merge_method": how})
	if err == nil {
		r.Log.Info("merged", "repo", name, "number", number, "sha", sha)
	}
	return err
}

// Release asks for the release that a pull request stands for, by the comment
// that the repository's own workflow listens to.
func (r *Reader) Release(ctx context.Context, name string, number int, sha string) error {
	x, p, err := r.asSeen(ctx, name, number, sha)
	if err != nil {
		return err
	}
	switch {
	case !strings.HasPrefix(p.Head.Ref, releases):
		return No("it is not a release")
	case p.releasing():
		return No("it is being released already")
	}
	var file struct{}
	if err := r.GitHub.get(ctx, "/repos/"+x.FullName+"/contents/.github/workflows/release-command.yml", &file); err != nil {
		if errors.Is(err, errNotFound) {
			return No("the project has no /release command")
		}
		return err
	}
	err = r.send(ctx, http.MethodPost, fmt.Sprintf("/repos/%s/issues/%d/comments", x.FullName, number), map[string]string{"body": "/release"})
	if err == nil {
		r.Log.Info("release asked for", "repo", name, "number", number, "sha", sha)
	}
	return err
}

// asSeen is an open pull request that is still at the commit sha.
func (r *Reader) asSeen(ctx context.Context, name string, number int, sha string) (x repo, p pull, err error) {
	r.mu.Lock()
	x, ok := r.known[name]
	r.mu.Unlock()
	if !ok {
		return x, p, ErrUnknown
	}
	err = r.GitHub.get(ctx, fmt.Sprintf("/repos/%s/pulls/%d", x.FullName, number), &p)
	switch {
	case err != nil:
	case p.State != "open":
		err = No("it is not open any more")
	case p.Head.SHA != sha:
		err = No("it has changed since")
	}
	return x, p, err
}

// send changes something on GitHub, whose refusal is for the user to read.
func (r *Reader) send(ctx context.Context, method, path string, v any) error {
	err := r.GitHub.send(ctx, method, path, v)
	if refused, ok := errors.AsType[*Refused](err); ok && refused.Status < 500 {
		r.Log.Warn("refused", "path", path, "err", err)
		return No("GitHub says: " + strings.TrimSuffix(refused.Message, "."))
	}
	return err
}

// releases is what the branches of the pull requests that release begin with.
const releases = "changeset-release/"

type run struct {
	Workflow   int64     `json:"workflow_id"`
	Name       string    `json:"name"`
	Title      string    `json:"display_title"`
	Branch     string    `json:"head_branch"`
	Status     string    `json:"status"`
	Conclusion string    `json:"conclusion"`
	Started    time.Time `json:"run_started_at"`
	Updated    time.Time `json:"updated_at"`
	URL        string    `json:"html_url"`
}

// state is empty for one that says nothing: it was skipped or cancelled.
func (x run) state() State {
	if x.Status != "completed" {
		return Running
	}
	switch x.Conclusion {
	case "success":
		return Passed
	case "failure", "timed_out", "startup_failure":
		return Failed
	}
	return ""
}

func (x run) build(s State) Build {
	b := Build{Name: x.Name, Title: x.Title, Branch: x.Branch, State: s, At: x.Started.Unix(), URL: x.URL}
	if s != Running {
		b.End = x.Updated.Unix()
	}
	return b
}

// telling picks the build that says how things are, from the last of each
// workflow: one that runs, else one that failed, else the newest. runs has the
// newest first.
func telling(runs []run) *Build {
	seen := map[int64]bool{}
	var best *Build
	rank := map[State]int{Passed: 1, Failed: 2, Running: 3}
	for _, x := range runs {
		s := x.state()
		if s == "" || seen[x.Workflow] {
			continue
		}
		seen[x.Workflow] = true
		if best == nil || rank[s] > rank[best.State] {
			b := x.build(s)
			best = &b
		}
	}
	return best
}

func (r *Reader) runs(ctx context.Context, x repo, query string) ([]run, error) {
	var got struct {
		Runs []run `json:"workflow_runs"`
	}
	err := r.GitHub.get(ctx, "/repos/"+x.FullName+"/actions/runs?"+query, &got)
	return got.Runs, err
}

type pull struct {
	Number  int       `json:"number"`
	Title   string    `json:"title"`
	Draft   bool      `json:"draft"`
	State   string    `json:"state"`
	Body    string    `json:"body"`
	Updated time.Time `json:"updated_at"`
	URL     string    `json:"html_url"`
	User    struct {
		Login string `json:"login"`
	} `json:"user"`
	Head struct {
		Ref string `json:"ref"`
		SHA string `json:"sha"`
	} `json:"head"`
	Labels []struct {
		Name string `json:"name"`
	} `json:"labels"`
}

// packages are the headings that changesets gives what a pull request releases.
var packages = regexp.MustCompile(`(?m)^## (?:@[^/\s]+/)?([^@\s]+)@(\d+\.\d+\.\d+\S*)\s*$`)

// versions are those that it releases, if it does. A package that is the whole
// repository has no name.
func (p pull) versions(repo string) []Version {
	if !strings.HasPrefix(p.Head.Ref, releases) {
		return nil
	}
	found := packages.FindAllStringSubmatch(p.Body, -1)
	var out []Version
	for _, f := range found {
		name, part := strings.CutPrefix(strings.ToLower(f[1]), strings.ToLower(repo)+"-")
		if !part && (len(found) == 1 || name == strings.ToLower(repo)) {
			name = ""
		}
		out = append(out, Version{Name: name, Version: f[2]})
	}
	return out
}

// releasing: the release command waits for its tests.
func (p pull) releasing() bool {
	for _, l := range p.Labels {
		if l.Name == "release-pending" {
			return true
		}
	}
	return false
}

func (r *Reader) pulls(ctx context.Context, x repo) ([]pull, error) {
	var got []pull
	err := r.GitHub.get(ctx, "/repos/"+x.FullName+"/pulls?state=open&sort=updated&direction=desc&per_page=100", &got)
	return got, err
}

// released is every version known, the newest first: from the releases, else
// from the tags, else from the tags of its images.
func (r *Reader) released(ctx context.Context, x repo) ([]Version, error) {
	var releases []struct {
		Tag   string    `json:"tag_name"`
		Draft bool      `json:"draft"`
		At    time.Time `json:"published_at"`
		URL   string    `json:"html_url"`
	}
	if err := r.GitHub.get(ctx, "/repos/"+x.FullName+"/releases?per_page=100", &releases); err != nil {
		return nil, err
	}
	var all []Version
	for _, y := range releases {
		if v, ok := parse(y.Tag); ok && !y.Draft {
			v.At, v.URL = y.At.Unix(), y.URL
			all = append(all, v)
		}
	}
	if len(all) > 0 {
		return all, nil
	}
	var tags []struct {
		Name string `json:"name"`
	}
	if err := r.GitHub.get(ctx, "/repos/"+x.FullName+"/tags?per_page=100", &tags); err != nil {
		return nil, err
	}
	for _, y := range tags {
		if v, ok := parse(y.Name); ok {
			v.URL = x.URL + "/tree/" + url.PathEscape(y.Name)
			all = append(all, v)
		}
	}
	if len(all) == 0 {
		for _, image := range r.Images[x.Name] {
			v, err := r.image(ctx, image)
			if err != nil {
				return nil, err
			}
			all = append(all, v...)
		}
	}
	slices.SortStableFunc(all, func(a, b Version) int { return cmp.Or(strings.Compare(a.Name, b.Name), -compare(a.Version, b.Version)) })
	return all, nil
}

// newest is the first of each part, of a list with the newest first.
func newest(all []Version) []Version {
	seen := map[string]bool{}
	var out []Version
	for _, v := range all {
		if !seen[v.Name] {
			seen[v.Name] = true
			out = append(out, v)
		}
	}
	// That of the whole, or of the app, says more than that of its server.
	rank := func(v Version) int { return slices.Index([]string{"app", ""}, v.Name) }
	slices.SortStableFunc(out, func(a, b Version) int { return rank(b) - rank(a) })
	return out
}

// Such as v1.2.0, server-v0.30.0 and 3.47.2.
var version = regexp.MustCompile(`^(?:(.+?)[-@/])?v?(\d+\.\d+\.\d+)$`)

func parse(tag string) (Version, bool) {
	m := version.FindStringSubmatch(tag)
	if m == nil {
		return Version{}, false
	}
	return Version{Name: m[1], Version: m[2]}, true
}

func compare(a, b string) int {
	x, y := strings.Split(a, "."), strings.Split(b, ".")
	for i := range min(len(x), len(y)) {
		m, errM := strconv.Atoi(x[i])
		n, errN := strconv.Atoi(y[i])
		if errM == nil && errN == nil && m != n {
			return cmp.Compare(m, n)
		}
	}
	return 0
}

var commit = regexp.MustCompile(`^[0-9a-f]{40}$`)

// image reads the versions of a public image from its tags. One that has only
// commits for them has its last as the version.
func (r *Reader) image(ctx context.Context, image string) ([]Version, error) {
	host, path, ok := strings.Cut(image, "/")
	if !ok {
		return nil, fmt.Errorf("%q is no image", image)
	}
	name := path[strings.LastIndex(path, "/")+1:]
	base := "https://" + host
	if strings.HasPrefix(host, "127.0.0.1:") { // in tests
		base = "http://" + host
	}
	var token struct {
		Token string `json:"token"`
	}
	if err := r.read(ctx, base+"/token?scope="+url.QueryEscape("repository:"+path+":pull"), "", &token); err != nil {
		return nil, err
	}
	var list struct {
		Tags []string `json:"tags"`
	}
	if err := r.read(ctx, base+"/v2/"+path+"/tags/list?n=1000", token.Token, &list); err != nil {
		return nil, err
	}
	var all []Version
	last := ""
	for _, t := range list.Tags {
		if v, ok := parse(t); ok && v.Name == "" {
			all = append(all, Version{Name: name, Version: v.Version, URL: base + "/" + path})
		} else if commit.MatchString(t) {
			last = t // the registry has them in the order they came
		}
	}
	if len(all) == 0 && last != "" {
		all = append(all, Version{Name: name, Version: last[:7], URL: base + "/" + path})
	}
	return all, nil
}

func (r *Reader) read(ctx context.Context, address, token string, v any) error {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, address, nil)
	if err != nil {
		return err
	}
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	resp, err := r.Client.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return fmt.Errorf("%s: %s", req.URL.Path, resp.Status)
	}
	return json.NewDecoder(io.LimitReader(resp.Body, 4<<20)).Decode(v)
}

// ServeMerge merges the pull request {number} of {repo}, as {"sha": "..."}.
func (r *Reader) ServeMerge(w http.ResponseWriter, req *http.Request) { r.serve(w, req, r.Merge) }

// ServeRelease asks for the release of one, likewise.
func (r *Reader) ServeRelease(w http.ResponseWriter, req *http.Request) { r.serve(w, req, r.Release) }

func (r *Reader) serve(w http.ResponseWriter, req *http.Request, do func(ctx context.Context, repo string, number int, sha string) error) {
	number, err := strconv.Atoi(req.PathValue("number"))
	var said struct {
		SHA string `json:"sha"`
	}
	if err != nil || json.NewDecoder(io.LimitReader(req.Body, 1<<10)).Decode(&said) != nil || !commit.MatchString(said.SHA) {
		http.Error(w, "which one?", http.StatusBadRequest)
		return
	}
	ctx, cancel := context.WithTimeout(req.Context(), 15*time.Second)
	defer cancel()
	err = do(ctx, req.PathValue("repo"), number, said.SHA)
	no, refused := errors.AsType[No](err)
	switch {
	case err == nil:
		w.WriteHeader(http.StatusOK)
	case errors.Is(err, ErrUnknown):
		http.Error(w, err.Error(), http.StatusNotFound)
	case refused:
		http.Error(w, no.Error(), http.StatusConflict)
	default:
		r.Log.Error("not done", "path", req.URL.Path, "repo", req.PathValue("repo"), "number", number, "err", err)
		http.Error(w, "GitHub can't be reached", http.StatusServiceUnavailable)
	}
}

// ServeHTTP gives the page of the project {repo}.
func (r *Reader) ServeHTTP(w http.ResponseWriter, req *http.Request) {
	ctx, cancel := context.WithTimeout(req.Context(), 15*time.Second)
	defer cancel()
	d, err := r.One(ctx, req.PathValue("repo"))
	switch {
	case errors.Is(err, ErrUnknown):
		http.Error(w, err.Error(), http.StatusNotFound)
		return
	case err != nil:
		r.Log.Error("project not read", "repo", req.PathValue("repo"), "err", err)
		http.Error(w, "GitHub can't be read", http.StatusServiceUnavailable)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "no-store")
	json.NewEncoder(w).Encode(d)
}
