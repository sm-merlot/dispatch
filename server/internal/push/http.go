package push

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"time"
)

// Answerer gives the bot what was answered on a notification. The status is the
// bot's: 409 when that prompt is no longer open.
type Answerer func(ctx context.Context, a Answer) (status int, err error)

// Answer is what was tapped on a prompt's notification, or typed on a
// message's.
type Answer struct {
	Session string `json:"session"`
	// ID is the prompt's message: another one may be open by now.
	ID     string `json:"id,omitempty"`
	Answer string `json:"answer,omitempty"`
	// Text is a reply, in place of an answer.
	Text string `json:"text,omitempty"`
}

// BotAnswers posts them to the bot.
func BotAnswers(url string, client *http.Client) Answerer {
	return func(ctx context.Context, a Answer) (int, error) {
		body, err := json.Marshal(a)
		if err != nil {
			return 0, err
		}
		req, err := http.NewRequestWithContext(ctx, http.MethodPost, url, bytes.NewReader(body))
		if err != nil {
			return 0, err
		}
		req.Header.Set("Content-Type", "application/json")
		resp, err := client.Do(req)
		if err != nil {
			return 0, err
		}
		defer resp.Body.Close()
		return resp.StatusCode, nil
	}
}

// AppRoutes adds what the apps use, behind their token:
//
//	PUT    /v1/devices/{id}  an app registers, or changes what it wants
//	DELETE /v1/devices/{id}  it wants nothing any more
//	POST   /v1/answer        a prompt or a message was answered from its notification
func (s *Service) AppRoutes(mux *http.ServeMux, guard func(http.Handler) http.Handler, answer Answerer) {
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
	mux.Handle("POST /v1/answer", guard(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var a Answer
		if !read(w, r, &a) {
			return
		}
		reply := a.Text != "" && a.Answer == ""
		press := a.Text == "" && a.ID != "" && (a.Answer == "yes" || a.Answer == "always" || a.Answer == "no")
		if a.Session == "" || (!reply && !press) {
			http.Error(w, "an answer needs a session, and a text or an id and yes, always or no", http.StatusBadRequest)
			return
		}
		ctx, cancel := context.WithTimeout(r.Context(), 40*time.Second)
		defer cancel()
		status, err := answer(ctx, a)
		if err != nil {
			s.log.Error("answer not passed on", "session", a.Session, "err", err)
			http.Error(w, "can't reach the chat bot", http.StatusBadGateway)
			return
		}
		w.WriteHeader(status)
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
