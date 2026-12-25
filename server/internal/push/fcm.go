package push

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
	"net/url"
	"strconv"
	"strings"
	"sync"
	"time"
)

// FCM sends through Google, for Android.
type FCM struct {
	Client *http.Client

	project, email, keyID, tokenURL, host string
	key                                   *rsa.PrivateKey

	mu     sync.Mutex
	token  string
	expiry time.Time
}

// NewFCM takes a service account's key file as Google gives it.
func NewFCM(raw []byte) (*FCM, error) {
	var f struct {
		Project  string `json:"project_id"`
		Email    string `json:"client_email"`
		KeyID    string `json:"private_key_id"`
		Key      string `json:"private_key"`
		TokenURL string `json:"token_uri"`
	}
	if err := json.Unmarshal(raw, &f); err != nil {
		return nil, errors.New("the Google key is not a service account's JSON file")
	}
	block, _ := pem.Decode([]byte(f.Key))
	if block == nil || f.Project == "" || f.Email == "" || f.TokenURL == "" {
		return nil, errors.New("the Google key is not a service account's JSON file")
	}
	k, err := x509.ParsePKCS8PrivateKey(block.Bytes)
	if err != nil {
		return nil, fmt.Errorf("the Google key: %w", err)
	}
	key, ok := k.(*rsa.PrivateKey)
	if !ok {
		return nil, errors.New("the Google key is not an RSA key")
	}
	return &FCM{Client: &http.Client{}, project: f.Project, email: f.Email, keyID: f.KeyID, key: key,
		tokenURL: f.TokenURL, host: "https://fcm.googleapis.com"}, nil
}

func (f *FCM) bearer(ctx context.Context) (string, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if time.Now().Before(f.expiry) {
		return f.token, nil
	}
	now := time.Now()
	text := part(map[string]any{"alg": "RS256", "typ": "JWT", "kid": f.keyID}) + "." + part(map[string]any{
		"iss": f.email, "scope": "https://www.googleapis.com/auth/firebase.messaging",
		"aud": f.tokenURL, "iat": now.Unix(), "exp": now.Add(time.Hour).Unix(),
	})
	sum := sha256.Sum256([]byte(text))
	sig, err := rsa.SignPKCS1v15(rand.Reader, f.key, crypto.SHA256, sum[:])
	if err != nil {
		return "", err
	}
	form := url.Values{"grant_type": {"urn:ietf:params:oauth:grant-type:jwt-bearer"},
		"assertion": {text + "." + base64.RawURLEncoding.EncodeToString(sig)}}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, f.tokenURL, strings.NewReader(form.Encode()))
	if err != nil {
		return "", err
	}
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	resp, err := f.Client.Do(req)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()
	var got struct {
		Token   string `json:"access_token"`
		Seconds int    `json:"expires_in"`
		Error   string `json:"error"`
	}
	err = json.NewDecoder(io.LimitReader(resp.Body, 1<<16)).Decode(&got)
	if resp.StatusCode != http.StatusOK || err != nil || got.Token == "" {
		return "", fmt.Errorf("google login: %s %s", resp.Status, got.Error)
	}
	f.token, f.expiry = got.Token, now.Add(time.Duration(got.Seconds)*time.Second-5*time.Minute)
	return f.token, nil
}

func (f *FCM) Send(ctx context.Context, d Device, n Note) error {
	token, err := f.bearer(ctx)
	if err != nil {
		return err
	}
	// Data only: the app draws the notification, or its buttons would be missing.
	body, err := json.Marshal(map[string]any{"message": map[string]any{
		"token": d.Token,
		"data": map[string]string{"kind": string(n.Kind), "session": n.Session, "id": n.ID,
			"title": n.Title, "body": n.Body, "account": d.address(), "shared": strconv.FormatBool(d.shared)},
		"android": map[string]any{"priority": "HIGH", "ttl": "86400s"},
	}})
	if err != nil {
		return err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, f.host+"/v1/projects/"+f.project+"/messages:send", bytes.NewReader(body))
	if err != nil {
		return err
	}
	req.Header.Set("Authorization", "Bearer "+token)
	req.Header.Set("Content-Type", "application/json")
	resp, err := f.Client.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode == http.StatusOK {
		return nil
	}
	var why struct {
		Error struct {
			Status  string `json:"status"`
			Details []struct {
				Code string `json:"errorCode"`
			} `json:"details"`
		} `json:"error"`
	}
	json.NewDecoder(io.LimitReader(resp.Body, 1<<16)).Decode(&why)
	for _, x := range why.Error.Details {
		if x.Code == "UNREGISTERED" || x.Code == "SENDER_ID_MISMATCH" {
			return ErrGone
		}
	}
	if resp.StatusCode == http.StatusUnauthorized {
		f.mu.Lock()
		f.expiry = time.Time{}
		f.mu.Unlock()
	}
	return fmt.Errorf("google: %s %s", resp.Status, why.Error.Status)
}
