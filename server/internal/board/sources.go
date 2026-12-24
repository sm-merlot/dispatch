package board

import (
	"bytes"
	"cmp"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os/exec"
	"slices"
	"strings"
	"time"
)

// Agents is what the agent server knows.
type Agents struct {
	Sessions []Session
	Usage    string // Claude's usage, a line per account
	Version  string // the agent server's, when it says so
}

// SessionReader reads them.
type SessionReader func(ctx context.Context) (Agents, error)

// AlertReader reads the alerts firing now.
type AlertReader func(ctx context.Context) ([]Alert, error)

// CommandSessions runs a command that prints `session.sh board-json`.
func CommandSessions(argv []string) SessionReader {
	return func(ctx context.Context) (Agents, error) {
		cmd := exec.CommandContext(ctx, argv[0], argv[1:]...)
		cmd.WaitDelay = time.Second
		var stderr bytes.Buffer
		cmd.Stderr = &stderr
		out, err := cmd.Output()
		if err != nil {
			return Agents{}, fmt.Errorf("board command: %w: %s", err, lastLine(stderr.String()))
		}
		return parseBoard(out)
	}
}

// AgentSessions asks the agent server.
func AgentSessions(base, token string, client *http.Client) SessionReader {
	return func(ctx context.Context) (Agents, error) {
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, strings.TrimRight(base, "/")+"/v1/board", nil)
		if err != nil {
			return Agents{}, err
		}
		req.Header.Set("Authorization", "Bearer "+token)
		resp, err := client.Do(req)
		if err != nil {
			return Agents{}, err
		}
		defer resp.Body.Close()
		if resp.StatusCode != http.StatusOK {
			return Agents{}, fmt.Errorf("agent server: %s", resp.Status)
		}
		out, err := io.ReadAll(io.LimitReader(resp.Body, 4<<20))
		if err != nil {
			return Agents{}, fmt.Errorf("agent server: %w", err)
		}
		return parseBoard(out)
	}
}

func lastLine(s string) string {
	lines := strings.Split(strings.TrimSpace(s), "\n")
	return lines[len(lines)-1]
}

func parseBoard(out []byte) (Agents, error) {
	var b struct {
		Sessions []struct {
			Name       string `json:"name"`
			Title      string `json:"title"`
			State      string `json:"state"`
			Status     string `json:"status"`
			Since      int64  `json:"since"`
			WrapupAt   int64  `json:"wrapup_at"`
			WrapupSent int64  `json:"wrapup_sent"`
		} `json:"sessions"`
		Usage   string `json:"usage"`
		Version string `json:"version"`
	}
	if err := json.Unmarshal(out, &b); err != nil {
		return Agents{}, fmt.Errorf("board JSON: %w", err)
	}
	if b.Sessions == nil {
		return Agents{}, errors.New("board JSON has no sessions")
	}
	sessions := make([]Session, 0, len(b.Sessions))
	for _, s := range b.Sessions {
		x := Session{Name: s.Name, Title: s.Title, Status: s.Status, Since: s.Since,
			WrapupAt: s.WrapupAt, WrapupSent: s.WrapupSent}
		switch s.State {
		case "closed":
			x.State = Offline
		case "idle":
			x.State = Idle
		case "background":
			x.State, x.Background = Busy, true
		default:
			x.State = Busy
		}
		sessions = append(sessions, x)
	}
	// General first, then running before offline, then by name: cards must not
	// jump around each time a session goes busy or idle.
	slices.SortStableFunc(sessions, func(a, b Session) int {
		return cmp.Or(rank(a)-rank(b), strings.Compare(strings.ToLower(a.Title), strings.ToLower(b.Title)))
	})
	return Agents{sessions, b.Usage, b.Version}, nil
}

func rank(s Session) int {
	switch {
	case s.Name == "general":
		return 0
	case s.State != Offline:
		return 1
	}
	return 2
}

// Alertmanager reads what is firing: not silenced, not inhibited, and
// without the two alerts that fire by design.
func Alertmanager(base string, client *http.Client) AlertReader {
	url := strings.TrimRight(base, "/") + "/api/v2/alerts?active=true&silenced=false&inhibited=false"
	return func(ctx context.Context) ([]Alert, error) {
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
		if err != nil {
			return nil, err
		}
		resp, err := client.Do(req)
		if err != nil {
			return nil, err
		}
		defer resp.Body.Close()
		if resp.StatusCode != http.StatusOK {
			return nil, fmt.Errorf("alertmanager: %s", resp.Status)
		}
		var raw []struct {
			Fingerprint string            `json:"fingerprint"`
			StartsAt    time.Time         `json:"startsAt"`
			Labels      map[string]string `json:"labels"`
			Annotations map[string]string `json:"annotations"`
		}
		if err := json.NewDecoder(resp.Body).Decode(&raw); err != nil {
			return nil, fmt.Errorf("alertmanager JSON: %w", err)
		}
		alerts := []Alert{}
		for _, a := range raw {
			name := a.Labels["alertname"]
			if name == "Watchdog" || name == "InfoInhibitor" {
				continue
			}
			alerts = append(alerts, Alert{
				ID: a.Fingerprint, Name: name, Severity: cmp.Or(a.Labels["severity"], "none"),
				Summary:     cmp.Or(a.Annotations["summary"], a.Annotations["message"]),
				Description: a.Annotations["description"], Namespace: a.Labels["namespace"],
				Since: a.StartsAt.Unix(),
			})
		}
		slices.SortFunc(alerts, func(a, b Alert) int {
			return cmp.Or(severity(a)-severity(b), cmp.Compare(b.Since, a.Since), strings.Compare(a.ID, b.ID))
		})
		return alerts, nil
	}
}

func severity(a Alert) int {
	switch a.Severity {
	case "critical":
		return 0
	case "warning":
		return 1
	}
	return 2
}
