// Package server holds what both servers say about themselves.
package server

import (
	_ "embed"
	"encoding/json"
	"net/http"
)

// The changelogs, as changesets writes them.
var (
	//go:embed CHANGELOG.md
	BoardChanges string
	//go:embed cmd/agent-server/CHANGELOG.md
	AgentChanges string
)

// Changes serves a changelog, for the app's settings. Each server has its own,
// so that it fits the version that runs.
func Changes(changelog string) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(map[string]string{"changelog": changelog})
	})
}
