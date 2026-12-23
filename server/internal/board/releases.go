package board

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"regexp"
	"strconv"
)

// Releases are the newest versions there are. Empty when not known.
type Releases struct{ Server, App string }

// ReleaseReader looks them up.
type ReleaseReader func(context.Context) (Releases, error)

var releaseTag = regexp.MustCompile(`^(app-)?(\d{1,6})\.(\d{1,6})\.(\d{1,6})$`)

// ImageTags reads them from the tags of the server's image on Docker Hub:
// "0.5.0" is a server, "app-0.8.0" an app that was uploaded
// (.github/workflows/server-image.yml and release.yml). url lists the tags,
// the newest first.
func ImageTags(url string, client *http.Client) ReleaseReader {
	return func(ctx context.Context) (Releases, error) {
		var r Releases
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
		if err != nil {
			return r, err
		}
		resp, err := client.Do(req)
		if err != nil {
			return r, err
		}
		defer resp.Body.Close()
		if resp.StatusCode != http.StatusOK {
			return r, fmt.Errorf("image tags: %s", resp.Status)
		}
		var list struct {
			Results []struct {
				Name string `json:"name"`
			} `json:"results"`
		}
		if err := json.NewDecoder(io.LimitReader(resp.Body, 4<<20)).Decode(&list); err != nil {
			return r, fmt.Errorf("image tags: %w", err)
		}
		var server, app [3]int
		for _, t := range list.Results {
			m := releaseTag.FindStringSubmatch(t.Name)
			if m == nil {
				continue
			}
			var v [3]int
			for i := range v {
				v[i], _ = strconv.Atoi(m[i+2]) // digits only
			}
			best, name := &server, &r.Server
			if m[1] != "" {
				best, name = &app, &r.App
			}
			if *name == "" || newer(v, *best) {
				*best, *name = v, fmt.Sprintf("%d.%d.%d", v[0], v[1], v[2])
			}
		}
		return r, nil
	}
}

func newer(a, b [3]int) bool {
	for i := range a {
		if a[i] != b[i] {
			return a[i] > b[i]
		}
	}
	return false
}
