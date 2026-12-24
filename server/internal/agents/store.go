package agents

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"maps"
	"os"
	"path/filepath"
	"syscall"
	"time"
)

// errBusy: somebody else holds the lock.
var errBusy = errors.New("locked")

// locked runs f under the lock file. The scripts that start agents again
// after a restart of code-server (home) take it with flock too.
// It waits for the lock at most that long.
func locked(ctx context.Context, path string, wait time.Duration, f func() error) error {
	file, err := os.OpenFile(path, os.O_CREATE|os.O_RDWR, 0o644)
	if err != nil {
		return err
	}
	defer file.Close() // lets go of the lock
	for end := time.Now().Add(wait); ; {
		err := syscall.Flock(int(file.Fd()), syscall.LOCK_EX|syscall.LOCK_NB)
		if err == nil {
			return f()
		}
		if !errors.Is(err, syscall.EWOULDBLOCK) && !errors.Is(err, syscall.EINTR) {
			return err
		}
		if time.Now().After(end) {
			return fmt.Errorf("%s: %w", path, errBusy)
		}
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-time.After(50 * time.Millisecond):
		}
	}
}

// writeFile replaces a file in one step: nobody reads half of it.
func writeFile(path string, b []byte) error {
	if err := os.WriteFile(path+".tmp", b, 0o644); err != nil {
		return err
	}
	return os.Rename(path+".tmp", path)
}

func writeJSON(path string, v any) error {
	b, err := json.Marshal(v)
	if err != nil {
		return err
	}
	return writeFile(path, append(b, '\n'))
}

// setLine changes fields of what topic-map.json keeps of an agent.
func (r *Reader) setLine(ctx context.Context, name string, fields map[string]any) error {
	return r.changeLine(ctx, name, func(l map[string]any) (map[string]any, bool) {
		if l == nil {
			l = map[string]any{}
		}
		maps.Copy(l, fields)
		return l, true
	})
}

// changeLine has f change them, unless it says no. An agent without a line, as
// one that was removed, gives nil.
func (r *Reader) changeLine(ctx context.Context, name string, f func(map[string]any) (map[string]any, bool)) error {
	return locked(ctx, filepath.Join(r.Dir, ".topic-map.lock"), 10*time.Second, func() error {
		file := filepath.Join(r.Dir, "topic-map.json")
		lines := map[string]map[string]any{}
		if _, err := readJSON(file, &lines); err != nil {
			return err
		}
		l, ok := f(lines[name])
		if !ok {
			return nil
		}
		lines[name] = l
		return writeJSON(file, lines)
	})
}

// dropLine takes an agent out of topic-map.json.
func (r *Reader) dropLine(ctx context.Context, name string) error {
	return locked(ctx, filepath.Join(r.Dir, ".topic-map.lock"), 10*time.Second, func() error {
		f := filepath.Join(r.Dir, "topic-map.json")
		lines := map[string]any{}
		if _, err := readJSON(f, &lines); err != nil {
			return err
		}
		delete(lines, name)
		return writeJSON(f, lines)
	})
}

// set changes fields of an agent's registry entry and keeps the others.
func (r *Reader) set(ctx context.Context, name string, fields map[string]string) error {
	return r.setIf(ctx, name, fields, func(entry) error { return nil })
}

// setIf does so unless ok refuses the entry as it is now.
func (r *Reader) setIf(ctx context.Context, name string, fields map[string]string, ok func(entry) error) error {
	return locked(ctx, filepath.Join(r.Dir, "sessions", ".lock"), 10*time.Second, func() error {
		f := filepath.Join(r.Dir, "sessions", name, "session.json")
		e := map[string]any{}
		if there, err := readJSON(f, &e); err != nil {
			return err
		} else if !there {
			return fmt.Errorf("%s is no longer registered", name)
		}
		var now entry
		if _, err := readJSON(f, &now); err != nil {
			return err
		}
		if err := ok(now); err != nil {
			return err
		}
		for k, v := range fields {
			e[k] = v
		}
		e["updated"] = r.Now().UTC().Format(time.RFC3339)
		return writeJSON(f, e)
	})
}
