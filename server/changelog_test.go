package server

import (
	"encoding/json"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestChanges(t *testing.T) {
	for name, text := range map[string]string{"# board-server\n": BoardChanges, "# agent-server\n": AgentChanges} {
		w := httptest.NewRecorder()
		Changes(text).ServeHTTP(w, nil)
		var got struct{ Changelog string }
		if err := json.Unmarshal(w.Body.Bytes(), &got); err != nil || !strings.HasPrefix(got.Changelog, name) || !strings.Contains(got.Changelog, "\n## 0.") {
			t.Errorf("%q: %v, %.60q", name, err, got.Changelog)
		}
	}
}
