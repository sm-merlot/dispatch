package board

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"net/url"
	"sync"
	"time"
)

// AppChanges tells what is new in the app's newest version, also to an app that
// does not have it yet. The changelog is a label of the image that says that
// the version is out (.github/workflows/release.yml, app-out).
type AppChanges struct {
	Auth, Registry string // "https://auth.docker.io", "https://registry-1.docker.io"
	Image          string
	Client         *http.Client
	Latest         func() string // the app's newest version, "" when not known
	Log            *slog.Logger

	mu      sync.Mutex
	version string // what text is of
	text    string
}

const changesLabel = "app.changelog"

func (a *AppChanges) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	version := a.Latest()
	if version == "" {
		http.Error(w, "the newest version is not known", http.StatusNotFound)
		return
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	if a.version != version {
		ctx, cancel := context.WithTimeout(r.Context(), 15*time.Second)
		defer cancel()
		text, err := a.read(ctx, "app-"+version)
		if err != nil {
			a.Log.Error("changes of the app", "version", version, "err", err)
			http.Error(w, "what changed can't be read", http.StatusBadGateway)
			return
		}
		a.version, a.text = version, text
	}
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]string{"changelog": a.text})
}

func (a *AppChanges) read(ctx context.Context, tag string) (string, error) {
	var pass struct{ Token string }
	q := url.Values{"service": {"registry.docker.io"}, "scope": {"repository:" + a.Image + ":pull"}}
	if err := a.get(ctx, a.Auth+"/token?"+q.Encode(), "", &pass); err != nil {
		return "", err
	}
	base := a.Registry + "/v2/" + a.Image
	var manifest struct {
		Config struct{ Digest string }
	}
	if err := a.get(ctx, base+"/manifests/"+tag, pass.Token, &manifest); err != nil {
		return "", err
	}
	if manifest.Config.Digest == "" {
		return "", errors.New("the image has no config")
	}
	var image struct {
		Config struct{ Labels map[string]string }
	}
	if err := a.get(ctx, base+"/blobs/"+manifest.Config.Digest, pass.Token, &image); err != nil {
		return "", err
	}
	// Those from before there was one have none.
	text, err := base64.StdEncoding.DecodeString(image.Config.Labels[changesLabel])
	return string(text), err
}

func (a *AppChanges) get(ctx context.Context, from, token string, into any) error {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, from, nil)
	if err != nil {
		return err
	}
	req.Header.Set("Accept", "application/vnd.docker.distribution.manifest.v2+json, application/vnd.oci.image.manifest.v1+json, */*;q=0.1")
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	resp, err := a.Client.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return fmt.Errorf("%s: %s", req.URL.Path, resp.Status)
	}
	return json.NewDecoder(io.LimitReader(resp.Body, 4<<20)).Decode(into)
}
