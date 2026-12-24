package board

import (
	"io"
	"log/slog"
	"net/http"
	"net/url"
	"strings"
)

// WrapUp passes the app's request that an agent wraps up on to the agent
// server. The apps have a token for this server only.
type WrapUp struct {
	URL, Token string
	Client     *http.Client
	Log        *slog.Logger
	Done       func() // the board has news
}

func (u *WrapUp) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	name := r.PathValue("name")
	req, err := http.NewRequestWithContext(r.Context(), http.MethodPost, strings.TrimRight(u.URL, "/")+"/v1/agents/"+url.PathEscape(name)+"/wrapup", nil)
	if err != nil {
		http.Error(w, "not an agent's name", http.StatusBadRequest)
		return
	}
	req.Header.Set("Authorization", "Bearer "+u.Token)
	resp, err := u.Client.Do(req)
	if err != nil {
		u.Log.Error("agent server", "err", err)
		http.Error(w, "the agent server can't be reached", http.StatusBadGateway)
		return
	}
	defer resp.Body.Close()
	switch resp.StatusCode {
	case http.StatusAccepted:
		u.Done()
		w.WriteHeader(http.StatusAccepted)
	case http.StatusNotFound, http.StatusConflict, http.StatusServiceUnavailable:
		// Why not, in words for the user.
		w.WriteHeader(resp.StatusCode)
		io.Copy(w, io.LimitReader(resp.Body, 300))
	default:
		// Not a 401 of its own: the app would take its token for wrong.
		u.Log.Error("agent server", "status", resp.Status)
		http.Error(w, "the agent server answered "+resp.Status, http.StatusBadGateway)
	}
}
