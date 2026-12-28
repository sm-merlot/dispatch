package projects

import (
	"bytes"
	"context"
	"crypto"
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
	"net/http"
	"strings"
	"sync"
	"time"
)

// GitHub reads as an installed GitHub App.
type GitHub struct {
	API    string // https://api.github.com
	Client *http.Client

	app, installation string
	key               *rsa.PrivateKey

	mu    sync.Mutex
	token string
	until time.Time
	// writes: the app may merge.
	writes bool
	// What was read before, by path. An answer that has not changed does not
	// count for GitHub's limit.
	kept map[string]answer
}

type answer struct {
	etag string
	body []byte
	used time.Time
}

// NewGitHub takes the app's numbers and its private key, as GitHub gives it.
func NewGitHub(app, installation string, key []byte) (*GitHub, error) {
	block, _ := pem.Decode(key)
	if block == nil {
		return nil, errors.New("the GitHub App's key is not PEM")
	}
	k, err := x509.ParsePKCS1PrivateKey(block.Bytes)
	if err != nil {
		any, err8 := x509.ParsePKCS8PrivateKey(block.Bytes)
		if err8 != nil {
			return nil, fmt.Errorf("the GitHub App's key: %w", err)
		}
		var ok bool
		if k, ok = any.(*rsa.PrivateKey); !ok {
			return nil, errors.New("the GitHub App's key is not RSA")
		}
	}
	return &GitHub{API: "https://api.github.com", Client: http.DefaultClient, app: app, installation: installation, key: k, kept: map[string]answer{}}, nil
}

func (g *GitHub) bearer(ctx context.Context) (string, error) {
	g.mu.Lock()
	defer g.mu.Unlock()
	now := time.Now()
	if now.Before(g.until) {
		return g.token, nil
	}
	part := func(v any) string {
		b, _ := json.Marshal(v)
		return base64.RawURLEncoding.EncodeToString(b)
	}
	text := part(map[string]string{"alg": "RS256", "typ": "JWT"}) + "." +
		part(map[string]any{"iss": g.app, "iat": now.Unix() - 60, "exp": now.Unix() + 500})
	sum := sha256.Sum256([]byte(text))
	sig, err := rsa.SignPKCS1v15(rand.Reader, g.key, crypto.SHA256, sum[:])
	if err != nil {
		return "", err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, g.API+"/app/installations/"+g.installation+"/access_tokens", nil)
	if err != nil {
		return "", err
	}
	req.Header.Set("Authorization", "Bearer "+text+"."+base64.RawURLEncoding.EncodeToString(sig))
	req.Header.Set("Accept", "application/vnd.github+json")
	resp, err := g.Client.Do(req)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()
	var got struct {
		Token   string    `json:"token"`
		Expires time.Time `json:"expires_at"`
		May     struct {
			Contents string `json:"contents"`
			Pulls    string `json:"pull_requests"`
		} `json:"permissions"`
	}
	if resp.StatusCode != http.StatusCreated {
		return "", fmt.Errorf("GitHub token: %s", resp.Status)
	}
	if err := json.NewDecoder(io.LimitReader(resp.Body, 1<<20)).Decode(&got); err != nil {
		return "", fmt.Errorf("GitHub token: %w", err)
	}
	g.token, g.until = got.Token, got.Expires.Add(-5*time.Minute)
	g.writes = got.May.Contents == "write" && got.May.Pulls == "write"
	return g.token, nil
}

// get reads path, which begins with a slash, into v.
func (g *GitHub) get(ctx context.Context, path string, v any) error {
	token, err := g.bearer(ctx)
	if err != nil {
		return err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, g.API+path, nil)
	if err != nil {
		return err
	}
	g.mu.Lock()
	old, had := g.kept[path]
	g.mu.Unlock()
	req.Header.Set("Authorization", "Bearer "+token)
	req.Header.Set("Accept", "application/vnd.github+json")
	if had {
		req.Header.Set("If-None-Match", old.etag)
	}
	resp, err := g.Client.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	name, _, _ := strings.Cut(path, "?")
	switch {
	case had && resp.StatusCode == http.StatusNotModified:
	case resp.StatusCode == http.StatusOK:
		body, err := io.ReadAll(io.LimitReader(resp.Body, 8<<20))
		if err != nil {
			return fmt.Errorf("GitHub %s: %w", name, err)
		}
		old = answer{etag: resp.Header.Get("ETag"), body: body}
	case resp.StatusCode == http.StatusNotFound:
		return fmt.Errorf("GitHub %s: %w", name, errNotFound)
	default:
		return fmt.Errorf("GitHub %s: %s", name, resp.Status)
	}
	g.keep(path, old)
	if err := json.Unmarshal(old.body, v); err != nil {
		return fmt.Errorf("GitHub %s: %w", name, err)
	}
	return nil
}

var errNotFound = errors.New("not found")

// Writes says whether the app may merge, once it has read something.
func (g *GitHub) Writes() bool {
	g.mu.Lock()
	defer g.mu.Unlock()
	return g.writes
}

// Refused is GitHub's reason for not doing something.
type Refused struct {
	Status  int
	Message string
}

func (r *Refused) Error() string { return fmt.Sprintf("GitHub: %d %s", r.Status, r.Message) }

// send changes something, by PUT or POST.
func (g *GitHub) send(ctx context.Context, method, path string, v any) error {
	token, err := g.bearer(ctx)
	if err != nil {
		return err
	}
	body, err := json.Marshal(v)
	if err != nil {
		return err
	}
	req, err := http.NewRequestWithContext(ctx, method, g.API+path, bytes.NewReader(body))
	if err != nil {
		return err
	}
	req.Header.Set("Authorization", "Bearer "+token)
	req.Header.Set("Accept", "application/vnd.github+json")
	resp, err := g.Client.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode == http.StatusOK || resp.StatusCode == http.StatusCreated {
		return nil
	}
	var said struct {
		Message string `json:"message"`
	}
	json.NewDecoder(io.LimitReader(resp.Body, 1<<20)).Decode(&said) // without it the status will do
	return &Refused{resp.StatusCode, said.Message}
}

func (g *GitHub) keep(path string, a answer) {
	if a.etag == "" {
		return
	}
	a.used = time.Now()
	g.mu.Lock()
	defer g.mu.Unlock()
	g.kept[path] = a
	// Such as the builds of pull requests that are long closed.
	for p, k := range g.kept {
		if a.used.Sub(k.used) > time.Hour {
			delete(g.kept, p)
		}
	}
}
