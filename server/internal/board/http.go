package board

import (
	"crypto/sha256"
	"crypto/subtle"
	"encoding/json"
	"fmt"
	"net/http"
	"slices"
	"strings"
	"time"
)

// Handler serves the board:
//
//	GET /healthz    no token
//	GET /v1/board   the snapshot, once
//	GET /v1/stream  Server-Sent Events: a "board" event with the whole
//	                snapshot at once, after each change, and every beat
//
// The beat also tells an app its connection still works, and carries how
// fresh the data is.
func Handler(h *Hub, token string, beat time.Duration) *http.ServeMux {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, _ *http.Request) { fmt.Fprintln(w, "ok") })
	mux.Handle("GET /v1/board", RequireToken(token, http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		w.Header().Set("Cache-Control", "no-store")
		json.NewEncoder(w).Encode(h.Snapshot())
	})))
	mux.Handle("GET /v1/stream", RequireToken(token, stream(h, beat)))
	return mux
}

func stream(h *Hub, beat time.Duration) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		changed, stop := h.Subscribe()
		defer stop()
		w.Header().Set("Content-Type", "text/event-stream")
		w.Header().Set("Cache-Control", "no-store")
		w.Header().Set("X-Accel-Buffering", "no")
		rc := http.NewResponseController(w)
		tick := time.NewTicker(beat)
		defer tick.Stop()
		for {
			body, err := json.Marshal(h.Snapshot())
			if err != nil {
				return
			}
			// A phone that vanished must not hold the write for ever.
			rc.SetWriteDeadline(time.Now().Add(15 * time.Second))
			if _, err := fmt.Fprintf(w, "event: board\ndata: %s\n\n", body); err != nil {
				return
			}
			if rc.Flush() != nil {
				return
			}
			select {
			case <-r.Context().Done():
				return
			case <-changed:
			case <-tick.C:
			}
		}
	})
}

// RequireToken lets a request through that carries the token.
func RequireToken(token string, next http.Handler) http.Handler {
	want := sha256.Sum256([]byte(token))
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		raw, ok := strings.CutPrefix(r.Header.Get("Authorization"), "Bearer ")
		got := sha256.Sum256([]byte(raw))
		if !ok || subtle.ConstantTimeCompare(got[:], want[:]) != 1 {
			w.Header().Set("WWW-Authenticate", "Bearer")
			http.Error(w, "missing or wrong token", http.StatusUnauthorized)
			return
		}
		next.ServeHTTP(w, r)
	})
}

// Accounts answers an app that asks whether the sessions chat with one of its
// accounts. Only yes or no: not who else they chat with.
func Accounts(accounts []string) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if len(accounts) == 0 { // nobody told this server
			http.NotFound(w, r)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		w.Header().Set("Cache-Control", "no-store")
		json.NewEncoder(w).Encode(map[string]bool{"agents": slices.Contains(accounts, strings.ToLower(r.PathValue("account")))})
	})
}
