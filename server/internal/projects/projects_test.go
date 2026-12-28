package projects

import (
	"context"
	"crypto/rand"
	"crypto/rsa"
	"crypto/x509"
	"encoding/json"
	"encoding/pem"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"reflect"
	"strings"
	"sync/atomic"
	"testing"
)

// What was merged by the tests, which run one after the other.
var merged []string

func answers(t *testing.T, all map[string]string) (*Reader, *atomic.Int32, *httptest.Server) {
	t.Helper()
	var full atomic.Int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case r.URL.Path == "/app/installations/7/access_tokens":
			if strings.Count(r.Header.Get("Authorization"), ".") != 2 {
				t.Error("no signed token")
			}
			w.WriteHeader(http.StatusCreated)
			fmt.Fprint(w, `{"token":"secret","expires_at":"2099-01-01T00:00:00Z","permissions":{"contents":"write","pull_requests":"write"}}`)
			return
		case r.URL.Path == "/token":
			fmt.Fprint(w, `{"token":"secret"}`)
			return
		case r.Header.Get("Authorization") != "Bearer secret":
			t.Errorf("%s without the token", r.URL.Path)
		}
		if r.Method != http.MethodGet && !strings.HasSuffix(r.URL.Path, "/access_tokens") {
			body, _ := io.ReadAll(r.Body)
			if r.URL.Path == "/repos/o/web/pulls/8/merge" {
				w.WriteHeader(http.StatusMethodNotAllowed)
				fmt.Fprint(w, `{"message":"Pull Request is not mergeable."}`)
				return
			}
			merged = append(merged, r.URL.Path+" "+string(body))
			if r.Method == http.MethodPost {
				w.WriteHeader(http.StatusCreated)
			}
			return
		}
		key := r.URL.Path
		for _, q := range []string{"branch", "head_sha"} {
			if v := r.URL.Query().Get(q); v != "" {
				key += "?" + q + "=" + v
			}
		}
		body, ok := all[key]
		if !ok {
			http.NotFound(w, r)
			return
		}
		w.Header().Set("ETag", `"1"`)
		if r.Header.Get("If-None-Match") == `"1"` {
			w.WriteHeader(http.StatusNotModified)
			return
		}
		full.Add(1)
		fmt.Fprint(w, body)
	}))
	t.Cleanup(srv.Close)
	k, _ := rsa.GenerateKey(rand.Reader, 2048)
	gh, err := NewGitHub("1", "7", pem.EncodeToMemory(&pem.Block{Type: "RSA PRIVATE KEY", Bytes: x509.MarshalPKCS1PrivateKey(k)}))
	if err != nil {
		t.Fatal(err)
	}
	gh.API = srv.URL
	return &Reader{GitHub: gh, Log: slog.New(slog.DiscardHandler), Client: srv.Client()}, &full, srv
}

func runJSON(workflow int, name, status, conclusion string) string {
	return fmt.Sprintf(`{"workflow_id":%d,"name":%q,"display_title":"A change","head_branch":"main","status":%q,"conclusion":%q,"run_started_at":"2026-12-28T10:00:00Z","updated_at":"2026-12-28T10:05:00Z","html_url":"https://x/1"}`, workflow, name, status, conclusion)
}

func runsJSON(all ...string) string { return `{"workflow_runs":[` + strings.Join(all, ",") + `]}` }

var two = map[string]string{
	"/installation/repositories": `{"repositories":[
		{"name":"web","full_name":"o/web","default_branch":"main","html_url":"https://x/web"},
		{"name":"images","full_name":"o/images","default_branch":"main","html_url":"https://x/images"},
		{"name":"gone","full_name":"o/gone","default_branch":"main","archived":true}]}`,
	// The failure of Tests was put right since, and a skipped one says nothing.
	"/repos/o/web/actions/runs?branch=main":    runsJSON(runJSON(3, "Bot", "completed", "skipped"), runJSON(1, "Tests", "completed", "success"), runJSON(2, "Deploy", "completed", "failure"), runJSON(1, "Tests", "completed", "failure")),
	"/repos/o/web/actions/runs":                runsJSON(runJSON(1, "Tests", "in_progress", ""), runJSON(3, "Bot", "completed", "skipped"), runJSON(1, "Tests", "completed", "success")),
	"/repos/o/web/pulls":                       `[{"number":5,"title":"Release","updated_at":"2026-12-28T10:00:00Z","html_url":"https://x/5","user":{"login":"renovate[bot]"},"head":{"ref":"changeset-release/main","sha":"abc"}}]`,
	"/repos/o/web/actions/runs?head_sha=abc":   runsJSON(runJSON(1, "Tests", "completed", "success")),
	"/repos/o/web/pulls/5/files":               `[{"filename":".github/workflows/ci.yml"}]`,
	"/repos/o/web/releases":                    `[{"tag_name":"app-v1.3.0","published_at":"2026-12-28T10:00:00Z","html_url":"https://x/r"},{"tag_name":"server-v0.9.0"},{"tag_name":"app-v1.2.0"},{"tag_name":"nightly"}]`,
	"/repos/o/images/actions/runs?branch=main": runsJSON(),
	"/repos/o/images/pulls":                    `[]`,
	"/repos/o/images/releases":                 `[]`,
	"/repos/o/images/tags":                     `[]`,
	"/v2/o/flutter/tags/list":                  `{"tags":["3.9.0-arm64","3.9.0","latest","3.10.1"]}`,
	"/v2/o/review/tags/list":                   `{"tags":["latest","1111111111111111111111111111111111111111","2222222222222222222222222222222222222222"]}`,
}

func TestAll(t *testing.T) {
	r, full, srv := answers(t, two)
	host := strings.TrimPrefix(srv.URL, "http://")
	r.Images = map[string][]string{"images": {host + "/o/flutter", host + "/o/review"}}
	all, err := r.All(context.Background())
	if err != nil {
		t.Fatal(err)
	}
	if len(all) != 2 || all[0].Repo != "images" || all[1].Repo != "web" {
		t.Fatalf("got %+v", all)
	}
	web := all[1]
	if web.Build == nil || web.Build.Name != "Deploy" || web.Build.State != Failed || web.Pulls != 1 {
		t.Errorf("web: %+v %+v", web, web.Build)
	}
	short := func(all []Version) (out []string) {
		for _, v := range all {
			out = append(out, v.Name+" "+v.Version)
		}
		return
	}
	if got, want := short(web.Versions), []string{"app 1.3.0", "server 0.9.0"}; !reflect.DeepEqual(got, want) {
		t.Errorf("versions %v, want %v", got, want)
	}
	if got, want := short(all[0].Versions), []string{"flutter 3.10.1", "review 2222222"}; !reflect.DeepEqual(got, want) {
		t.Errorf("image versions %v, want %v", got, want)
	}
	if all[0].Build != nil {
		t.Errorf("a build from nowhere: %+v", all[0].Build)
	}

	// Again: GitHub sends nothing that has not changed. The images are elsewhere.
	before := full.Load()
	again, err := r.All(context.Background())
	if err != nil || !reflect.DeepEqual(again, all) {
		t.Errorf("again: %+v %v", again, err)
	}
	if n := full.Load() - before; n != 2 {
		t.Errorf("%d read in full again, want the 2 images", n)
	}
}

func TestOneThatCantBeRead(t *testing.T) {
	some := map[string]string{"/installation/repositories": two["/installation/repositories"]}
	r, _, _ := answers(t, some)
	r.last = map[string]Project{"web": {Repo: "web", Pulls: 3}}
	all, err := r.All(context.Background())
	if err != nil || len(all) != 2 || all[1].Pulls != 3 {
		t.Errorf("got %+v %v", all, err)
	}
}

func TestPage(t *testing.T) {
	r, _, _ := answers(t, two)
	ask := func(name string) *httptest.ResponseRecorder {
		req := httptest.NewRequest("GET", "/", nil)
		req.SetPathValue("repo", name)
		w := httptest.NewRecorder()
		r.ServeHTTP(w, req)
		return w
	}
	r.Images = nil
	if _, err := r.All(context.Background()); err != nil {
		t.Fatal(err)
	}
	for _, name := range []string{"gone", "..", "other/web"} {
		if w := ask(name); w.Code != http.StatusNotFound {
			t.Errorf("%s: %d", name, w.Code)
		}
	}
	w := ask("web")
	var d Detail
	if err := json.Unmarshal(w.Body.Bytes(), &d); err != nil || w.Code != 200 {
		t.Fatal(w.Code, err)
	}
	if len(d.Builds) != 2 || d.Builds[0].State != Running || d.Builds[0].End != 0 || d.Builds[1].End == 0 {
		t.Errorf("builds %+v", d.Builds)
	}
	if len(d.Open) != 1 || !d.Open[0].Release || d.Open[0].State != Passed || d.Open[0].Author != "renovate" || !d.Open[0].Workflows || !d.CanMerge {
		t.Errorf("open %+v", d.Open)
	}
	if len(d.Released) != 3 || d.Released[2].Version != "1.2.0" {
		t.Errorf("released %+v", d.Released)
	}
	if w := ask("images"); w.Code != http.StatusServiceUnavailable {
		t.Errorf("without its builds: %d", w.Code)
	}
}

func TestTelling(t *testing.T) {
	was := func(s ...string) []run {
		var out []run
		for i, x := range s {
			status := "completed"
			if x == "" {
				status = "queued"
			}
			out = append(out, run{Workflow: int64(i), Name: x, Status: status, Conclusion: x})
		}
		return out
	}
	for want, runs := range map[State][]run{Running: was("failure", ""), Failed: was("success", "timed_out"), Passed: was("cancelled", "success")} {
		if b := telling(runs); b == nil || b.State != want {
			t.Errorf("%v: %+v", want, b)
		}
	}
	if b := telling(was("skipped", "cancelled")); b != nil {
		t.Errorf("says something: %+v", b)
	}
}

func TestRelease(t *testing.T) {
	sha := strings.Repeat("a", 40)
	version := `{"state":"open","draft":true,"head":{"ref":"changeset-release/main","sha":"` + sha + `"}`
	all := map[string]string{
		"/installation/repositories": two["/installation/repositories"],
		"/repos/o/web/pulls/6":       version + `}`,
		"/repos/o/web/pulls/7":       version + `,"labels":[{"name":"release-pending"}]}`,
		"/repos/o/web/pulls/8":       `{"state":"open","head":{"ref":"fix","sha":"` + sha + `"}}`,
	}
	const command = "/repos/o/web/contents/.github/workflows/release-command.yml"
	r, _, _ := answers(t, all)
	if _, err := r.All(context.Background()); err != nil {
		t.Fatal(err)
	}
	merged = nil
	for _, c := range []struct {
		number, says string
		code         int
	}{
		{"8", "not a release", 409},
		{"7", "already", 409},
		{"6", "no /release", 409},
		{"6", "", 200},
	} {
		if c.code == 200 {
			all[command] = `{"name":"release-command.yml"}`
		}
		req := httptest.NewRequest("POST", "/", strings.NewReader(`{"sha":"`+sha+`"}`))
		req.SetPathValue("repo", "web")
		req.SetPathValue("number", c.number)
		w := httptest.NewRecorder()
		r.ServeRelease(w, req)
		if w.Code != c.code || !strings.Contains(w.Body.String(), c.says) {
			t.Errorf("#%s: %d %s", c.number, w.Code, w.Body)
		}
	}
	if len(merged) != 1 || merged[0] != `/repos/o/web/issues/6/comments {"body":"/release"}` {
		t.Errorf("sent %q", merged)
	}
}

func TestMerge(t *testing.T) {
	sha, other := strings.Repeat("a", 40), strings.Repeat("b", 40)
	open := func(more string) string {
		return `{"state":"open","head":{"ref":"fix","sha":"` + sha + `"}` + more + `}`
	}
	all := map[string]string{
		"/installation/repositories":                  two["/installation/repositories"],
		"/repos/o/web/pulls/6":                        open(""),
		"/repos/o/web/pulls/7":                        open(`,"draft":true`),
		"/repos/o/web/pulls/8":                        open(""),
		"/repos/o/web/pulls/9":                        `{"state":"closed","head":{"ref":"fix","sha":"` + sha + `"}}`,
		"/repos/o/web/pulls/10":                       `{"state":"open","head":{"ref":"changeset-release/main","sha":"` + sha + `"}}`,
		"/repos/o/web/pulls/11":                       `{"state":"open","head":{"ref":"fix","sha":"` + other + `"}}`,
		"/repos/o/web/actions/runs?head_sha=" + sha:   runsJSON(runJSON(1, "Tests", "completed", "success")),
		"/repos/o/web/actions/runs?head_sha=" + other: runsJSON(runJSON(1, "Tests", "completed", "failure")),
	}
	r, _, _ := answers(t, all)
	if _, err := r.All(context.Background()); err != nil {
		t.Fatal(err)
	}
	merged = nil
	for _, c := range []struct {
		repo, number, sha string
		code              int
		says              string
	}{
		{"web", "6", other, 409, "changed"},
		{"web", "6", "short", 400, ""},
		{"web", "x", sha, 400, ""},
		{"gone", "6", sha, 404, ""},
		{"web", "7", sha, 409, "draft"},
		{"web", "8", sha, 409, "not mergeable"},
		{"web", "9", sha, 409, "not open"},
		{"web", "10", sha, 409, "a release"},
		{"web", "11", other, 409, "have not passed"},
		{"web", "12", sha, 503, ""},
		{"web", "6", sha, 200, ""},
	} {
		req := httptest.NewRequest("POST", "/", strings.NewReader(`{"sha":"`+c.sha+`"}`))
		req.SetPathValue("repo", c.repo)
		req.SetPathValue("number", c.number)
		w := httptest.NewRecorder()
		r.ServeMerge(w, req)
		if w.Code != c.code || !strings.Contains(w.Body.String(), c.says) {
			t.Errorf("%s#%s: %d %s", c.repo, c.number, w.Code, w.Body)
		}
	}
	want := `/repos/o/web/pulls/6/merge {"merge_method":"squash","sha":"` + sha + `"}`
	if len(merged) != 1 || merged[0] != want {
		t.Errorf("merged %q", merged)
	}
	if got := newest([]Version{{Name: "server"}, {Name: "app"}, {Name: "server"}}); len(got) != 2 || got[0].Name != "app" {
		t.Errorf("newest %v", got)
	}
}

func TestVersionsToCome(t *testing.T) {
	for _, c := range []struct{ repo, ref, body, want string }{
		{"dispatch", "changeset-release/main", "# Releases\r\n## dispatch-app@0.125.0\r\n### Minor\r\n## board-server@0.33.0\r\n## To ship\r\n", "app 0.125.0, board-server 0.33.0"},
		{"Stitches", "changeset-release/main", "# Releases\n## stitches@1.5.2\n\n## To ship\n", " 1.5.2"},
		{"camkeeper", "changeset-release/main", "## webcamkeeper@1.2.0", " 1.2.0"},
		{"cloud-drive-sync", "changeset-release/main", "## obsidian-cloud-sync@1.1.3\n## @cloud-drive-sync/tauri-app@1.0.4-beta.1\n", "obsidian-cloud-sync 1.1.3, tauri-app 1.0.4-beta.1"},
		{"dispatch", "changeset-release/main", "", ""},
		{"dispatch", "fix", "## dispatch-app@0.125.0", ""},
	} {
		var p pull
		p.Head.Ref, p.Body = c.ref, c.body
		var got []string
		for _, v := range p.versions(c.repo) {
			got = append(got, v.Name+" "+v.Version)
		}
		if strings.Join(got, ", ") != c.want {
			t.Errorf("%s: %q", c.repo, got)
		}
	}
}
