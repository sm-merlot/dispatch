package agents

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"path/filepath"
	"strings"
	"time"
)

// Notify sends Scott a message in general's chat, through the bot on the chat
// server (home, apps/xmpp).
func (r *Reader) Notify(ctx context.Context, text string) error {
	var cfg struct {
		URL string `json:"url"`
	}
	if ok, err := readJSON(filepath.Join(r.Dir, "xmpp.json"), &cfg); err != nil {
		return err
	} else if !ok || cfg.URL == "" {
		return fmt.Errorf("no address of the chat server")
	}
	body, err := json.Marshal(map[string]any{"name": "", "text": text, "kind": "session", "html": false})
	if err != nil {
		return err
	}
	ctx, cancel := context.WithTimeout(ctx, 20*time.Second)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, cfg.URL+"/send", bytes.NewReader(body))
	if err != nil {
		return err
	}
	req.Header.Set("Content-Type", "application/json")
	res, err := http.DefaultClient.Do(req)
	if err != nil {
		return err
	}
	defer res.Body.Close()
	if res.StatusCode/100 != 2 {
		b, _ := io.ReadAll(io.LimitReader(res.Body, 300))
		return fmt.Errorf("chat server: %s: %s", res.Status, strings.TrimSpace(string(b)))
	}
	return nil
}
