// Package push sends notifications to the apps through Apple and Google.
package push

import (
	"cmp"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"time"
	"unicode/utf8"
)

// Kind says what a note is about, and how an app shows it.
type Kind string

const (
	Message Kind = "message"
	// Prompt is a permission prompt: it can be answered from the notification.
	Prompt Kind = "prompt"
	Alert  Kind = "alert"
	// Person is a message from a person.
	Person Kind = "person"
	// Clear takes away a chat's notifications: it was read elsewhere.
	Clear Kind = "clear"
)

// Note is one notification.
type Note struct {
	Kind Kind `json:"kind"`
	// Session is the chat it belongs to: an agent's name, or a person's
	// address. Empty for an alert.
	Session string `json:"session,omitempty"`
	// ID is the message's, or the alert's.
	ID    string `json:"id,omitempty"`
	Title string `json:"title,omitempty"`
	Body  string `json:"body,omitempty"`
	// Account is who it is for, if not the owner of the board. Never read
	// from a note's own text, only from where it was sent to.
	Account string `json:"-"`
}

// Platform decides who delivers.
type Platform string

const (
	Apple   Platform = "apple"
	Android Platform = "android"
)

// Device is one installed app that wants notifications.
type Device struct {
	ID string `json:"id"`
	// Account is the chat account it belongs to. Empty for the devices of the
	// board's owner, which registered with the token.
	Account string `json:"account,omitempty"`
	// Address is the owner's chat account, as their app gives it: a note says
	// with it whose it is, when the app has several accounts.
	Address  string   `json:"address,omitempty"`
	Platform Platform `json:"platform"`
	Token    string   `json:"token"`
	// VoIP is a second token of an iPhone or iPad that rings for calls.
	VoIP string `json:"voip,omitempty"`
	// Sandbox is set by a build run from Xcode: Apple keeps those apart.
	Sandbox  bool `json:"sandbox,omitempty"`
	Sessions bool `json:"sessions"`
	Alerts   bool `json:"alerts"`
	// People is missing from an app that has no chats with people.
	People bool `json:"people,omitempty"`
	// Hidden are the people whose chat this device leaves out.
	Hidden []string `json:"hidden,omitempty"`
	// Version and System ("ios", "macos", "android") are missing from an app
	// before 0.43.
	Version string `json:"version,omitempty"`
	System  string `json:"system,omitempty"`
	Seen    int64  `json:"seen"`

	// shared says that the app has registered for other accounts, too.
	shared bool
}

// address is the chat account it is registered for. Empty when an owner's app
// before 0.61 didn't say.
// Nor for somebody on another server: the app knows no such account.
func (d Device) address() string {
	if strings.HasPrefix(d.Account, elsewhere) {
		return ""
	}
	return cmp.Or(d.Account, d.Address)
}

func (d Device) wants(n Note) bool {
	switch {
	case d.Account != n.Account:
		return false
	case n.Kind == Alert:
		return d.Alerts
	case strings.Contains(n.Session, "@"): // no agent's name has one
		return d.People && !slices.Contains(d.Hidden, n.Session)
	}
	return d.Sessions
}

// rings says whether the note is about somebody who is calling now: the chat
// server gives it the id of the message, and the app starts that so.
func (n Note) rings() bool { return n.Kind == Person && strings.HasPrefix(n.ID, "call-") }

// ErrGone means the app was removed from the device, or its token replaced.
var ErrGone = errors.New("the device's token is no longer valid")

// Sender hands one note to a delivery service.
type Sender interface {
	Send(ctx context.Context, d Device, n Note) error
}

// maxBody keeps a note under the 4 KB both services allow, whatever the
// characters.
const maxBody = 1200

func shorten(s string) string {
	if len(s) <= maxBody {
		return s
	}
	s = s[:maxBody]
	for !utf8.ValidString(s) {
		s = s[:len(s)-1]
	}
	return s + "…"
}

// state is what is kept across restarts.
type state struct {
	Devices []Device `json:"devices"`
	// Alerts are the ones already told. Nil before the first read, whose
	// alerts are old news.
	Alerts []string `json:"alerts"`
}

// Service knows the devices and sends them notes.
type Service struct {
	// Extra adds what others measure to the metrics.
	Extra func(io.Writer)

	senders map[Platform]Sender
	log     *slog.Logger
	file    string

	// Version is the server's own, for the metrics.
	Version string

	mu    sync.Mutex
	state state

	sent, failed atomic.Int64
}

// New reads the state kept in file. A platform without a sender gets nothing.
func New(file string, senders map[Platform]Sender, log *slog.Logger) (*Service, error) {
	s := &Service{senders: senders, log: log, file: file}
	raw, err := os.ReadFile(file)
	if errors.Is(err, os.ErrNotExist) {
		return s, nil
	}
	if err != nil {
		return nil, err
	}
	if err := json.Unmarshal(raw, &s.state); err != nil {
		return nil, fmt.Errorf("%s: %w", file, err)
	}
	return s, nil
}

// save writes the state; the caller holds mu.
func (s *Service) save() error {
	raw, err := json.Marshal(s.state)
	if err != nil {
		return err
	}
	tmp, err := os.CreateTemp(filepath.Dir(s.file), ".push-*")
	if err != nil {
		return err
	}
	defer os.Remove(tmp.Name())
	_, err = tmp.Write(raw)
	if err := errors.Join(err, tmp.Close()); err != nil {
		return err
	}
	return os.Rename(tmp.Name(), s.file)
}

// Register adds a device or updates it.
func (s *Service) Register(d Device) error {
	if err := d.check(); err != nil {
		return err
	}
	d.Seen = time.Now().Unix()
	s.mu.Lock()
	defer s.mu.Unlock()
	// An app may have several accounts, and registers for each with the same id
	// and token. A reinstalled app has a new id, and may have kept its token.
	s.state.Devices = slices.DeleteFunc(s.state.Devices, func(o Device) bool {
		if o.ID != d.ID {
			return o.Token == d.Token
		}
		// The owner's may have been here as anyone's, before it had the board.
		// One before 0.61 has one account.
		return o.Account == d.Account || d.Account == "" && (d.Address == "" || o.Account == d.Address)
	})
	s.state.Devices = append(s.state.Devices, d)
	if d.Account != "" {
		s.trim(d.Account)
	}
	return s.save()
}

// elsewhere begins the accounts of people on other chat servers. The rest is a
// code that home's push-gate.lua makes: we don't get their address.
const elsewhere = "p-"

// Those of other servers can't push out the ones here, nor fill the disk. One
// that wasn't started for half a year makes room.
var maxElsewhere, elsewhereFor = 5000, 180 * 24 * time.Hour

func (s *Service) has(account string) bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	return slices.ContainsFunc(s.state.Devices, func(d Device) bool { return d.Account == account })
}

// full says whether there is no room for another device of other servers.
func (s *Service) full() bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	n := 0
	s.state.Devices = slices.DeleteFunc(s.state.Devices, func(d Device) bool {
		if !strings.HasPrefix(d.Account, elsewhere) {
			return false
		}
		old := time.Since(time.Unix(d.Seen, 0)) > elsewhereFor
		if !old {
			n++
		}
		return old
	})
	return n >= maxElsewhere
}

// maxPerAccount keeps an account from filling the state.
const maxPerAccount = 10

// trim drops an account's oldest devices beyond the limit; the caller holds mu.
func (s *Service) trim(account string) {
	extra := -maxPerAccount
	for _, d := range s.state.Devices {
		if d.Account == account {
			extra++
		}
	}
	s.state.Devices = slices.DeleteFunc(s.state.Devices, func(d Device) bool {
		if d.Account != account || extra <= 0 {
			return false
		}
		extra--
		return true
	})
}

func (d Device) check() error {
	if d.ID == "" || len(d.ID) > 100 || d.Token == "" || len(d.Token) > 4096 {
		return errors.New("a device needs an id and a token")
	}
	if d.Platform != Apple && d.Platform != Android {
		return errors.New("unknown platform")
	}
	if len(d.Address) > 1024 || len(d.Hidden) > 100 || slices.ContainsFunc(d.Hidden, func(a string) bool { return len(a) > 1024 }) {
		return errors.New("that is no address")
	}
	if len(d.Version) > 40 || len(d.System) > 20 {
		return errors.New("that is no version")
	}
	// They become part of a URL.
	if d.Platform == Apple && strings.Trim(d.Token+d.VoIP, "0123456789abcdefABCDEF") != "" || len(d.VoIP) > 4096 {
		return errors.New("an Apple token is hexadecimal")
	}
	return nil
}

// App is one kind of installed app. Account is "owner" or "other": anyone in
// the house can read the metrics, so they name nobody.
type App struct{ Account, System, Version string }

// Apps counts the installed apps that registered within the last 60 days:
// each does when it starts.
func (s *Service) Apps() map[App]int {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := map[App]int{}
	for _, d := range s.state.Devices {
		if time.Since(time.Unix(d.Seen, 0)) > 60*24*time.Hour {
			continue
		}
		who := "owner"
		if d.Account != "" {
			who = "other"
		}
		out[App{who, cmp.Or(d.System, string(d.Platform)), cmp.Or(d.Version, "unknown")}]++
	}
	return out
}

// Forget removes a device of an account, or with an empty one of the owner.
func (s *Service) Forget(account, id string) error {
	return s.drop(func(d Device) bool { return d.ID == id && d.Account == account })
}

func (s *Service) drop(match func(Device) bool) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	n := len(s.state.Devices)
	s.state.Devices = slices.DeleteFunc(s.state.Devices, match)
	if len(s.state.Devices) == n {
		return nil
	}
	return s.save()
}

// Send gives the note to every device that wants it, and waits for all.
func (s *Service) Send(ctx context.Context, n Note) {
	n.Body = shorten(n.Body)
	n.Title = shorten(n.Title)
	s.mu.Lock()
	devices := slices.Clone(s.state.Devices)
	s.mu.Unlock()
	var wg sync.WaitGroup
	for _, d := range devices {
		sender := s.senders[d.Platform]
		if sender == nil || !d.wants(n) {
			continue
		}
		d.shared = slices.ContainsFunc(devices, func(o Device) bool { return o.ID == d.ID && o.Account != d.Account })
		wg.Go(func() { s.sendOne(ctx, sender, d, n) })
	}
	wg.Wait()
}

func (s *Service) sendOne(ctx context.Context, sender Sender, d Device, n Note) {
	var err error
	for try := range 3 {
		if try > 0 {
			select {
			case <-ctx.Done():
			case <-time.After(time.Duration(try) * retryAfter):
			}
		}
		c, cancel := context.WithTimeout(ctx, 15*time.Second)
		err = sender.Send(c, d, n)
		cancel()
		if err == nil {
			s.sent.Add(1)
			return
		}
		if errors.Is(err, ErrGone) {
			s.log.Info("device gone", "device", d.ID, "platform", d.Platform)
			// Only this token: the app may have sent a new one meanwhile.
			if err := s.drop(func(o Device) bool { return o.ID == d.ID && o.Token == d.Token }); err != nil {
				s.log.Error("push state", "err", err)
			}
			return
		}
		if ctx.Err() != nil {
			break
		}
	}
	s.failed.Add(1)
	s.log.Error("push failed", "device", d.ID, "platform", d.Platform, "err", err)
}

var retryAfter = 2 * time.Second

// Firing is an alert as the board has it.
type Firing struct{ ID, Name, Severity, Summary string }

// Alerts tells the devices about the alerts that were not firing at the last
// call. What fires when it is first called is old news.
func (s *Service) Alerts(ctx context.Context, firing []Firing) {
	ids := make([]string, 0, len(firing))
	for _, a := range firing {
		ids = append(ids, a.ID)
	}
	slices.Sort(ids)
	s.mu.Lock()
	known, first := s.state.Alerts, s.state.Alerts == nil
	if !first && slices.Equal(known, ids) {
		s.mu.Unlock()
		return
	}
	s.state.Alerts = ids
	err := s.save()
	s.mu.Unlock()
	if err != nil {
		s.log.Error("push state", "err", err)
	}
	if first {
		return
	}
	for _, a := range firing {
		if slices.Contains(known, a.ID) || (a.Severity != "critical" && a.Severity != "warning") {
			continue
		}
		s.Send(ctx, Note{Kind: Alert, ID: a.ID, Title: a.Name, Body: a.Summary})
	}
}

// Counts are the notes delivered and given up on since the start, and the
// number of devices.
func (s *Service) Counts() (sent, failed int64, devices int) {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.sent.Load(), s.failed.Load(), len(s.state.Devices)
}
