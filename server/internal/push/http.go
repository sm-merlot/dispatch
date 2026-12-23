package push

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"time"
)

// AppRoutes adds what the apps use, behind their token:
//
//	PUT    /v1/devices/{id}  an app registers, or changes what it wants
//	DELETE /v1/devices/{id}  it wants nothing any more
func (s *Service) AppRoutes(mux *http.ServeMux, guard func(http.Handler) http.Handler) {
	mux.Handle("PUT /v1/devices/{id}", guard(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var d Device
		if !read(w, r, &d) {
			return
		}
		d.ID = r.PathValue("id")
		if err := d.check(); err != nil {
			http.Error(w, err.Error(), http.StatusBadRequest)
			return
		}
		s.saved(w, s.Register(d))
	})))
	mux.Handle("DELETE /v1/devices/{id}", guard(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		s.saved(w, s.Forget(r.PathValue("id")))
	})))
}

func (s *Service) saved(w http.ResponseWriter, err error) {
	if err != nil {
		s.log.Error("push state", "err", err)
		http.Error(w, "can't save", http.StatusInternalServerError)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// Internal is for the cluster only, on a port of its own without a token:
//
//	POST /v1/push   the chat bot or the chat server has a note to send
//	GET  /metrics   for Prometheus
func (s *Service) Internal() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("POST /v1/push", func(w http.ResponseWriter, r *http.Request) {
		var n Note
		if !read(w, r, &n) {
			return
		}
		if n.Session == "" || (n.Kind != Message && n.Kind != Prompt && n.Kind != Person && n.Kind != Clear) {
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
	})
	mux.HandleFunc("GET /metrics", func(w http.ResponseWriter, _ *http.Request) {
		sent, failed, devices := s.Counts()
		w.Header().Set("Content-Type", "text/plain; version=0.0.4")
		fmt.Fprintf(w, "# TYPE dispatch_push_sent_total counter\ndispatch_push_sent_total %d\n"+
			"# TYPE dispatch_push_failed_total counter\ndispatch_push_failed_total %d\n"+
			"# TYPE dispatch_push_devices gauge\ndispatch_push_devices %d\n", sent, failed, devices)
	})
	return mux
}

func read(w http.ResponseWriter, r *http.Request, into any) bool {
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 64<<10)).Decode(into); err != nil {
		http.Error(w, "not the JSON expected", http.StatusBadRequest)
		return false
	}
	return true
}
