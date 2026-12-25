package agents

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"path/filepath"
	"strings"
	"time"
)

// Notify sends Scott a message in general's chat, through the bot on the chat
// server (home, apps/xmpp).
func (r *Reader) Notify(ctx context.Context, text string) error {
	return r.say(ctx, "", "session", text)
}

// Question sends Scott a question that an agent shows, in its chat. His answer
// there comes back as a Press.
func (r *Reader) Question(ctx context.Context, name, text string) error {
	return r.say(ctx, name, "permission", text)
}

// Say sends Scott a message in an agent's chat.
func (r *Reader) Say(ctx context.Context, name, text string) error {
	return r.say(ctx, name, "session", text)
}

func (r *Reader) say(ctx context.Context, name, kind, text string) error {
	var cfg struct {
		URL string `json:"url"`
	}
	if ok, err := readJSON(filepath.Join(r.Dir, "xmpp.json"), &cfg); err != nil {
		return err
	} else if !ok || cfg.URL == "" {
		return fmt.Errorf("no address of the chat server")
	}
	body, err := json.Marshal(map[string]any{"name": name, "text": text, "kind": kind, "html": false})
	if err != nil {
		return err
	}
	ctx, cancel := context.WithTimeout(ctx, 40*time.Second)
	defer cancel()
	var res *http.Response
	for {
		req, err := http.NewRequestWithContext(ctx, http.MethodPost, cfg.URL+"/send", bytes.NewReader(body))
		if err != nil {
			return err
		}
		req.Header.Set("Content-Type", "application/json")
		if res, err = http.DefaultClient.Do(req); err == nil {
			break
		}
		// Again only when it was not reached: it may be restarting. Otherwise
		// the message may have arrived.
		var dial *net.OpError
		if !errors.As(err, &dial) || dial.Op != "dial" {
			return err
		}
		select {
		case <-ctx.Done():
			return err
		case <-time.After(3 * time.Second):
		}
	}
	defer res.Body.Close()
	if res.StatusCode/100 != 2 {
		b, _ := io.ReadAll(io.LimitReader(res.Body, 300))
		return fmt.Errorf("chat server: %s: %s", res.Status, strings.TrimSpace(string(b)))
	}
	return nil
}
