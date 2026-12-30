// Package board keeps the live picture of the Claude sessions and the alerts
// firing, and streams it to the apps.
package board

import (
	"encoding/json"

	"github.com/sm-merlot/dispatch/server/internal/projects"
)

// State is a session's state as the apps show it.
type State string

const (
	Busy    State = "busy"
	Idle    State = "idle"
	Offline State = "offline"
)

// Session is one Claude session. Times are epoch seconds, 0 when unknown.
type Session struct {
	Name  string `json:"name"`
	Title string `json:"title"`
	State State  `json:"state"`
	// Background: its turn is over but something it started still runs.
	Background bool   `json:"background,omitempty"`
	Status     string `json:"status,omitempty"`
	// Doing is what it does now, Helpers how many subagents run for it.
	Doing   string `json:"doing,omitempty"`
	Helpers int    `json:"helpers,omitempty"`
	// Asking is a form it wants filled in, as the agent server gives it.
	Asking json.RawMessage `json:"asking,omitempty"`
	// Since is when it went into this state.
	Since int64 `json:"since,omitempty"`
	// WrapupAt is when it will be asked to pack up; WrapupSent when it was.
	WrapupAt   int64 `json:"wrapup_at,omitempty"`
	WrapupSent int64 `json:"wrapup_sent,omitempty"`
	// Wrapped is how its last wrap-up ended, as the agent server gives it.
	Wrapped json.RawMessage `json:"wrapped,omitempty"`
	// Repo is the project it works in, when that is another agent's.
	Repo string `json:"repo,omitempty"`
	// Sites are the websites it works on.
	Sites []string `json:"sites,omitempty"`
}

// Alert is one alert firing in Alertmanager.
type Alert struct {
	ID          string `json:"id"`
	Name        string `json:"name"`
	Severity    string `json:"severity"`
	Summary     string `json:"summary,omitempty"`
	Description string `json:"description,omitempty"`
	Namespace   string `json:"namespace,omitempty"`
	Since       int64  `json:"since,omitempty"`
}

// Source says how fresh one half of the snapshot is. When a read fails the
// last good data stays, with Error set, so the apps can say it is old.
type Source struct {
	At    int64  `json:"at,omitempty"`
	Error string `json:"error,omitempty"`
}

// Snapshot is everything the apps show. Each event on the stream is a whole
// one, so a client never has to patch or catch up.
type Snapshot struct {
	// Now is the server's clock when this was sent: the apps count down
	// against it, not against a phone's clock.
	Now            int64     `json:"now"`
	Sessions       []Session `json:"sessions"`
	SessionsSource Source    `json:"sessions_source"`
	Usage          string    `json:"usage,omitempty"`
	Alerts         []Alert   `json:"alerts"`
	AlertsSource   Source    `json:"alerts_source"`
	// NoAlerts: there is no Alertmanager to read them from.
	NoAlerts bool `json:"no_alerts,omitempty"`
	// Projects is absent when the server has no access to GitHub.
	Projects       []projects.Project `json:"projects,omitempty"`
	ProjectsSource *Source            `json:"projects_source,omitempty"`
	// ChatDomain is where the sessions' chats are: <name>@<ChatDomain>.
	ChatDomain string `json:"chat_domain,omitempty"`
	// ServerVersion is shown in the apps' settings.
	ServerVersion string `json:"server_version,omitempty"`
	// ServerLatest and AppLatest are the newest versions released.
	ServerLatest string `json:"server_latest,omitempty"`
	AppLatest    string `json:"app_latest,omitempty"`
	// The same for the agent server. Empty when it does not say.
	AgentVersion string `json:"agent_version,omitempty"`
	AgentLatest  string `json:"agent_latest,omitempty"`
	// CanWrapUp: an agent can be asked to wrap up (POST /v1/agents/<name>/wrapup).
	CanWrapUp bool `json:"can_wrap_up,omitempty"`
	// CanWatch: what an agent does can be read, and stopped
	// (/v1/agents/<name>/steps and /stop).
	CanWatch bool `json:"can_watch,omitempty"`
	// CanRemind: there are reminders (/v1/reminders).
	CanRemind bool `json:"can_remind,omitempty"`
}
