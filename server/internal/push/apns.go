package push

import (
	"bytes"
	"cmp"
	"context"
	"crypto/ecdsa"
	"crypto/rand"
	"crypto/sha256"
	"crypto/x509"
	"encoding/base64"
	"encoding/json"
	"encoding/pem"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"sync"
	"time"
)

// APNs sends through Apple, for iOS and macOS.
type APNs struct {
	// Topic is the app's bundle id.
	Topic, KeyID, TeamID string
	Client               *http.Client

	key           *ecdsa.PrivateKey
	host, sandbox string

	mu    sync.Mutex
	token string
	made  time.Time
}

// NewAPNs takes the .p8 key as Apple gives it.
func NewAPNs(p8 []byte, keyID, teamID, topic string) (*APNs, error) {
	block, _ := pem.Decode(p8)
	if block == nil {
		return nil, errors.New("the Apple key is not a .p8 file")
	}
	k, err := x509.ParsePKCS8PrivateKey(block.Bytes)
	if err != nil {
		return nil, fmt.Errorf("the Apple key: %w", err)
	}
	key, ok := k.(*ecdsa.PrivateKey)
	if !ok || key.Curve.Params().BitSize != 256 {
		return nil, errors.New("the Apple key is not a P-256 key")
	}
	if keyID == "" || teamID == "" || topic == "" {
		return nil, errors.New("the Apple key needs its key id, the team id and the app's id")
	}
	return &APNs{Topic: topic, KeyID: keyID, TeamID: teamID, Client: &http.Client{}, key: key,
		host: "https://api.push.apple.com", sandbox: "https://api.sandbox.push.apple.com"}, nil
}

func part(v any) string {
	raw, _ := json.Marshal(v) // maps of strings and numbers
	return base64.RawURLEncoding.EncodeToString(raw)
}

// bearer signs a new token when the last is getting old: Apple wants one at
// most an hour old, and no more than one every 20 minutes.
func (a *APNs) bearer() (string, error) {
	a.mu.Lock()
	defer a.mu.Unlock()
	if time.Since(a.made) < 45*time.Minute {
		return a.token, nil
	}
	now := time.Now()
	text := part(map[string]any{"alg": "ES256", "kid": a.KeyID}) + "." + part(map[string]any{"iss": a.TeamID, "iat": now.Unix()})
	sum := sha256.Sum256([]byte(text))
	r, s, err := ecdsa.Sign(rand.Reader, a.key, sum[:])
	if err != nil {
		return "", err
	}
	sig := make([]byte, 64)
	r.FillBytes(sig[:32])
	s.FillBytes(sig[32:])
	a.token, a.made = text+"."+base64.RawURLEncoding.EncodeToString(sig), now
	return a.token, nil
}

// Whether the app has these words of the chat server in the device's language:
// app/apple/fr.lproj. iOS shows nothing sensible for words that it lacks.
func translates(d Device, body string) bool {
	var major, minor int
	if n, _ := fmt.Sscanf(d.Version, "%d.%d", &major, &minor); n < 2 || major == 0 && minor < 72 {
		return false
	}
	return body == "New message" || body == "Sent a file"
}

func applePayload(d Device, n Note) ([]byte, string) {
	aps := map[string]any{}
	kind := "alert"
	if n.Kind == Clear {
		kind = "background"
		aps["content-available"] = 1
	} else {
		alert := map[string]string{"title": n.Title}
		if translates(d, n.Body) {
			alert["loc-key"] = n.Body
		} else {
			alert["body"] = n.Body
		}
		if d.shared && d.address() != "" {
			alert["subtitle"] = d.address()
		}
		aps["alert"] = alert
		aps["sound"] = "default"
		aps["thread-id"] = cmp.Or(n.Session, "alerts")
		aps["category"] = string(n.Kind)
	}
	raw, _ := json.Marshal(map[string]any{"aps": aps, "kind": n.Kind, "session": n.Session, "id": n.ID,
		"account": d.address(), "shared": d.shared})
	return raw, kind
}

// Send rings for a call where the app can. An app that gets such a push has to
// show a call at once, so nothing else may go that way.
func (a *APNs) Send(ctx context.Context, d Device, n Note) error {
	body, kind := applePayload(d, n)
	if d.VoIP != "" && n.rings() {
		err := a.post(ctx, d.Sandbox, d.VoIP, "voip", body)
		if err == nil {
			return nil
		}
		// An ordinary notification is better than none.
		slog.Warn("push: can't ring", "device", d.ID, "err", err)
	}
	return a.post(ctx, d.Sandbox, d.Token, kind, body)
}

func (a *APNs) post(ctx context.Context, sandbox bool, device, kind string, body []byte) error {
	token, err := a.bearer()
	if err != nil {
		return err
	}
	host := a.host
	if sandbox {
		host = a.sandbox
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, host+"/3/device/"+device, bytes.NewReader(body))
	if err != nil {
		return err
	}
	req.Header.Set("Authorization", "bearer "+token)
	topic, until := a.Topic, fmt.Sprint(time.Now().Add(24*time.Hour).Unix())
	if kind == "voip" {
		topic, until = a.Topic+".voip", "0" // now or never
	}
	req.Header.Set("apns-topic", topic)
	req.Header.Set("apns-push-type", kind)
	req.Header.Set("apns-expiration", until)
	if kind == "background" {
		req.Header.Set("apns-priority", "5") // the only one allowed
	} else {
		req.Header.Set("apns-priority", "10")
	}
	resp, err := a.Client.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode == http.StatusOK {
		return nil
	}
	var why struct {
		Reason string `json:"reason"`
	}
	json.NewDecoder(io.LimitReader(resp.Body, 4096)).Decode(&why)
	if resp.StatusCode == http.StatusGone || why.Reason == "BadDeviceToken" || why.Reason == "DeviceTokenNotForTopic" {
		return ErrGone
	}
	return fmt.Errorf("apple: %s %s", resp.Status, why.Reason)
}
