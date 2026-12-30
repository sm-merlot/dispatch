package board

import (
	"io"
	"log/slog"
	"net/http"
	"net/url"
	"strings"
)

// AgentProxy passes on to the agent server what the app asks of it. The
// apps have a token for this server only. What may be asked is up to the
// routes it is set up for.
type AgentProxy struct {
	URL, Token string
	Client     *http.Client
	Log        *slog.Logger
	Done       func() // the board has news
}

func (p *AgentProxy) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	to := strings.TrimRight(p.URL, "/") + r.URL.EscapedPath()
	if sub := r.URL.Query().Get("sub"); sub != "" {
		to += "?sub=" + url.QueryEscape(sub)
	}
	req, err := http.NewRequestWithContext(r.Context(), r.Method, to, http.MaxBytesReader(w, r.Body, 1<<16))
	if err != nil {
		http.Error(w, "not an agent's name", http.StatusBadRequest)
		return
	}
	req.Header.Set("Authorization", "Bearer "+p.Token)
	resp, err := p.Client.Do(req)
	if err != nil {
		p.Log.Error("agent server", "err", err)
		http.Error(w, "the agent server can't be reached", http.StatusBadGateway)
		return
	}
	defer resp.Body.Close()
	switch resp.StatusCode {
	case http.StatusOK:
		w.Header().Set("Content-Type", "application/json")
		w.Header().Set("Cache-Control", "no-store")
		io.Copy(w, io.LimitReader(resp.Body, 1<<20))
	case http.StatusAccepted:
		p.Done()
		w.WriteHeader(http.StatusAccepted)
	case http.StatusNotFound, http.StatusConflict, http.StatusUnprocessableEntity, http.StatusServiceUnavailable:
		// Why not, in words for the user.
		w.WriteHeader(resp.StatusCode)
		io.Copy(w, io.LimitReader(resp.Body, 300))
	default:
		// Not a 401 of its own: the app would take its token for wrong.
		p.Log.Error("agent server", "status", resp.Status)
		http.Error(w, "the agent server answered "+resp.Status, http.StatusBadGateway)
	}
}
