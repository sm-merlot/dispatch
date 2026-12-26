package push

import (
	"cmp"
	"context"
	"encoding/json"
	"fmt"
	"maps"
	"net/http"
	"slices"
	"strings"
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
		d.ID, d.Account = r.PathValue("id"), ""
		if err := d.check(); err != nil {
			http.Error(w, err.Error(), http.StatusBadRequest)
			return
		}
		s.saved(w, s.Register(d))
	})))
	mux.Handle("DELETE /v1/devices/{id}", guard(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		s.saved(w, s.Forget("", r.PathValue("id")))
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
//
// and for people who chat on the same server but have no part in the board,
// each by their account, for which the chat server vouches:
//
//	PUT    /v1/accounts/{account}/devices/{id}
//	DELETE /v1/accounts/{account}/devices/{id}
//	POST   /v1/accounts/{account}/push
//
// Notes for them have a path of their own, so that no version of this server
// can take one for the owner's.
func (s *Service) Internal() http.Handler {
	mux := http.NewServeMux()
	push := func(w http.ResponseWriter, r *http.Request) {
		var n Note
		if !read(w, r, &n) {
			return
		}
		n.Account = r.PathValue("account")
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
	}
	mux.HandleFunc("POST /v1/push", push)
	mux.HandleFunc("POST /v1/accounts/{account}/push", func(w http.ResponseWriter, r *http.Request) {
		// Another chat server then stops telling us (home's push-gate.lua).
		if account := r.PathValue("account"); strings.HasPrefix(account, elsewhere) && !s.has(account) {
			http.Error(w, "no such device", http.StatusNotFound)
			return
		}
		push(w, r)
	})
	mux.HandleFunc("PUT /v1/accounts/{account}/devices/{id}", func(w http.ResponseWriter, r *http.Request) {
		var d Device
		if !read(w, r, &d) {
			return
		}
		d.ID, d.Account, d.Address = r.PathValue("id"), r.PathValue("account"), ""
		d.Sessions, d.Alerts = false, false
		if err := d.check(); err != nil {
			http.Error(w, err.Error(), http.StatusBadRequest)
			return
		}
		if strings.HasPrefix(d.Account, elsewhere) && !s.has(d.Account) && s.full() {
			http.Error(w, "too many devices", http.StatusInsufficientStorage)
			return
		}
		s.saved(w, s.Register(d))
	})
	mux.HandleFunc("DELETE /v1/accounts/{account}/devices/{id}", func(w http.ResponseWriter, r *http.Request) {
		s.saved(w, s.Forget(r.PathValue("account"), r.PathValue("id")))
	})
	mux.HandleFunc("GET /metrics", func(w http.ResponseWriter, _ *http.Request) {
		sent, failed, devices := s.Counts()
		w.Header().Set("Content-Type", "text/plain; version=0.0.4")
		fmt.Fprintf(w, "# TYPE dispatch_push_sent_total counter\ndispatch_push_sent_total %d\n"+
			"# TYPE dispatch_push_failed_total counter\ndispatch_push_failed_total %d\n"+
			"# TYPE dispatch_push_devices gauge\ndispatch_push_devices %d\n", sent, failed, devices)
		fmt.Fprintf(w, "# HELP dispatch_board_build_info The board server's version.\n"+
			"# TYPE dispatch_board_build_info gauge\ndispatch_board_build_info{version=%q} 1\n", s.Version)
		if s.Extra != nil {
			s.Extra(w)
		}
		apps := s.Apps()
		if len(apps) == 0 {
			return
		}
		fmt.Fprint(w, "# HELP dispatch_app_devices Installed apps with notifications on, by version. An app tells it when it starts.\n"+
			"# TYPE dispatch_app_devices gauge\n")
		for _, a := range slices.SortedFunc(maps.Keys(apps), func(a, b App) int {
			return cmp.Or(strings.Compare(a.Account, b.Account), strings.Compare(a.System, b.System), strings.Compare(a.Version, b.Version))
		}) {
			fmt.Fprintf(w, "dispatch_app_devices{account=%q,system=%q,version=%q} %d\n", a.Account, a.System, a.Version, apps[a])
		}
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
