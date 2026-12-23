package push

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"time"
)

// Routes adds:
//
//	PUT    /v1/devices/{id}  an app registers, or changes what it wants
//	DELETE /v1/devices/{id}  it wants nothing any more
//	POST   /v1/push          the chat bot has a note to send
//	GET    /metrics          for Prometheus, no token: counts only
//
// app and bot each guard their routes with a token of their own: the apps
// must not be able to send.
func (s *Service) Routes(mux *http.ServeMux, app, bot func(http.Handler) http.Handler) {
	mux.Handle("PUT /v1/devices/{id}", app(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var d Device
		if !read(w, r, &d) {
			return
		}
		d.ID = r.PathValue("id")
		if err := s.Register(d); err != nil {
			http.Error(w, err.Error(), http.StatusBadRequest)
			return
		}
		w.WriteHeader(http.StatusNoContent)
	})))
	mux.Handle("DELETE /v1/devices/{id}", app(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if err := s.Forget(r.PathValue("id")); err != nil {
			s.log.Error("push state", "err", err)
			http.Error(w, "can't save", http.StatusInternalServerError)
			return
		}
		w.WriteHeader(http.StatusNoContent)
	})))
	mux.Handle("POST /v1/push", bot(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var n Note
		if !read(w, r, &n) {
			return
		}
		if n.Session == "" || (n.Kind != Message && n.Kind != Prompt && n.Kind != Clear) {
			http.Error(w, "a note needs a session and a kind", http.StatusBadRequest)
			return
		}
		// The bot does not wait for Apple and Google.
		ctx := context.WithoutCancel(r.Context())
		go func() {
			ctx, cancel := context.WithTimeout(ctx, time.Minute)
			defer cancel()
			s.Send(ctx, n)
		}()
		w.WriteHeader(http.StatusAccepted)
	})))
	mux.HandleFunc("GET /metrics", func(w http.ResponseWriter, _ *http.Request) {
		sent, failed, devices := s.Counts()
		w.Header().Set("Content-Type", "text/plain; version=0.0.4")
		fmt.Fprintf(w, "# TYPE dispatch_push_sent_total counter\ndispatch_push_sent_total %d\n"+
			"# TYPE dispatch_push_failed_total counter\ndispatch_push_failed_total %d\n"+
			"# TYPE dispatch_push_devices gauge\ndispatch_push_devices %d\n", sent, failed, devices)
	})
}

func read(w http.ResponseWriter, r *http.Request, into any) bool {
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 64<<10)).Decode(into); err != nil {
		http.Error(w, "not the JSON expected", http.StatusBadRequest)
		return false
	}
	return true
}
