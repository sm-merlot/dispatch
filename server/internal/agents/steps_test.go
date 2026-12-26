package agents

import (
	"context"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func at(s int) string { return time.Unix(now-1000+int64(s), 0).UTC().Format(time.RFC3339) }

func says(s int, id, what string) string {
	return fmt.Sprintf(`{"type":"user","uuid":%q,"timestamp":%q,"message":{"content":%q}}`+"\n", id, at(s), what)
}

func talks(s int, id, what string) string {
	return fmt.Sprintf(`{"type":"assistant","uuid":%q,"timestamp":%q,"message":{"content":[{"type":"thinking","thinking":""},{"type":"text","text":%q}]}}`+"\n", id, at(s), what)
}

func uses(s int, id, tool, input string) string {
	return fmt.Sprintf(`{"type":"assistant","uuid":"u-%s","timestamp":%q,"message":{"content":[{"type":"tool_use","id":%q,"name":%q,"input":%s}]}}`+"\n", id, at(s), id, tool, input)
}

func gives(s int, id, out string, failed bool) string {
	return fmt.Sprintf(`{"type":"user","uuid":"r-%s","timestamp":%q,"message":{"content":[{"type":"tool_result","tool_use_id":%q,"content":%q,"is_error":%t}]}}`+"\n", id, at(s), id, out, failed)
}

func watched(t *testing.T) *Reader {
	const dir = ".claude-home/projects/-x/s-busy"
	return idleAgents(t, map[string]string{
		dir + ".jsonl": says(1, "p1", "[From home] hi") +
			uses(2, "lost", "Read", `{"file_path":"/a/b.go"}`) + // cut off
			says(3, "p2", "do it") +
			talks(4, "t1", "Fine.\nI start.") +
			uses(5, "bg", "Bash", `{"command":"sleep 9","description":"Release the app","run_in_background":true}`) +
			gives(6, "bg", "running with ID x", false) +
			uses(7, "bg2", "Bash", `{"command":"true","run_in_background":true}`) +
			gives(8, "bg2", "running", false) +
			`{"type":"queue-operation","timestamp":"` + at(9) + `","content":"<task-notification>\n<tool-use-id>bg2</tool-use-id>"}` + "\n" +
			uses(10, "quote", "Bash", `{"command":"cat log","description":"Read a log"}`) +
			gives(11, "quote", "<tool-use-id>bg</tool-use-id> API_TOKEN=abcdef123456 then sk-ant-aaaabbbbccccdddd", true) +
			`{"type":"api-request-blob","message":{"content":[{"type":"tool_use","id":"copy","name":"Bash","input":{}}]}}` + "\n" +
			uses(11, "bg3", "Bash", `{"command":"sleep 99","run_in_background":true}`) +
			gives(11, "bg3", "Command running in background with ID: b3x. Output", false) +
			uses(12, "stop0", "TaskStop", `{"task_id":"b4x"}`) +
			gives(12, "stop0", "no such task", true) +
			uses(12, "stop", "TaskStop", `{"task_id":"b3x"}`) +
			gives(13, "stop", "Successfully stopped task: b3x", false) +
			uses(13, "look", "Read", `{"file_path":"/a/shot.png"}`) +
			`{"type":"user","uuid":"r-look","timestamp":"` + at(13) + `","message":{"content":[{"type":"tool_result","tool_use_id":"look","content":[{"type":"image","source":{"type":"base64","media_type":"image/png","data":"aGk="}}]}]}}` + "\n" +
			`{"type":"last-prompt","lastPrompt":"<tool-use-id>bg2</tool-use-id>"}` + "\n" +
			uses(12, "now", "mcp__mail__get_all", `{"query":"x"}`) +
			`{"type":"attachment","uuid":"p3","timestamp":"` + at(13) + `","attachment":{"type":"queued_command","origin":{"kind":"human"},"prompt":"and this"}}` + "\n" +
			`{"type":"assistant","half`,
		dir + "/subagents/agent-a1.meta.json":  `{"agentType":"Explore","description":"Look around"}`,
		dir + "/subagents/agent-a1.jsonl":      uses(20, "s1", "Grep", `{"pattern":"foo"}`),
		dir + "/subagents/agent-a2.meta.json":  `{"agentType":"Plan","description":"Think","finished":true}`,
		dir + "/subagents/agent-a2.jsonl":      uses(20, "s2", "Grep", `{"pattern":"foo"}`),
		dir + "/subagents/agent-old.meta.json": `{"agentType":"Plan","description":"Long ago","finished":true}`,
		dir + "/subagents/agent-old.jsonl":     uses(20, "s3", "Grep", `{"pattern":"foo"}`),
	})
}

func TestSteps(t *testing.T) {
	r, ctx := watched(t), context.Background()
	// This one ended too long ago to be listed.
	old := filepath.Join(r.Config, "projects", "-x", "s-busy", "subagents", "agent-old.jsonl")
	if err := os.Chtimes(old, time.Time{}, time.Unix(now-subsStay-1, 0)); err != nil {
		t.Fatal(err)
	}
	got, err := r.Steps(ctx, "busy", "")
	if err != nil {
		t.Fatal(err)
	}
	var lines []string
	for _, s := range got.Steps {
		l := s.ID + " " + s.Kind + " " + s.Title
		if s.Running {
			l += " running"
		}
		if s.Failed {
			l += " failed"
		}
		if s.End != 0 {
			l += fmt.Sprintf(" %d", s.End-s.At)
		}
		lines = append(lines, l)
	}
	want := []string{"p1 asked [From home] hi 0", "lost did Read b.go", "p2 asked do it 0", "t1 said Fine. I start. 0", "bg did Release the app running",
		"bg2 did true 2", "quote did Read a log failed 1", "bg3 did sleep 99 2", "stop0 did TaskStop failed 0", "stop did TaskStop 1", "look did Read shot.png 0", "now did get all: x running", "p3 asked and this 0"}
	if strings.Join(lines, "\n") != strings.Join(want, "\n") {
		t.Errorf("steps:\n%s", strings.Join(lines, "\n"))
	}
	if len(got.Subs) != 2 || got.Subs[0].Running == got.Subs[1].Running {
		t.Errorf("subagents: %+v", got.Subs)
	}
	if a := read(t, r)["busy"]; a.Doing != "get all: x" || a.Helpers != 1 {
		t.Errorf("on the board: %q, %d", a.Doing, a.Helpers)
	}
	if a := read(t, r)["cleared"]; a.Doing != "" || a.Helpers != 0 {
		t.Errorf("idle, on the board: %+v", a)
	}
	for id, running := range map[string]bool{"a1": true, "a2": false} {
		sub, err := r.Steps(ctx, "busy", id)
		if err != nil || len(sub.Steps) != 1 || sub.Steps[0].Title != "Grep: foo" || sub.Steps[0].Running != running {
			t.Errorf("%s: %+v, %v", id, sub, err)
		}
	}
	for _, id := range []string{"a3", "../../s-busy", "a1.meta"} {
		if _, err := r.Steps(ctx, "busy", id); !errors.Is(err, ErrNoStep) {
			t.Errorf("%s: %v", id, err)
		}
	}
	if s, err := r.Steps(ctx, "demo", ""); err != nil || s.Steps == nil || s.Subs == nil {
		t.Errorf("nothing written yet: %+v, %v", s, err)
	}
}

func TestStep(t *testing.T) {
	r, ctx := watched(t), context.Background()
	d, err := r.Step(ctx, "busy", "", "quote")
	if err != nil || d.Title != "Read a log" || d.Input != "cat log" || d.Output != "<tool-use-id>bg</tool-use-id> API_TOKEN=••• then •••" {
		t.Errorf("%+v, %v", d, err)
	}
	if d, err := r.Step(ctx, "busy", "", "t1"); err != nil || d.Output != "Fine.\nI start." {
		t.Errorf("a text: %+v, %v", d, err)
	}
	if d, err := r.Step(ctx, "busy", "", "look"); err != nil || d.Output != "[image]" || len(d.Images) != 1 || d.Images[0] != (Image{"image/png", "aGk="}) {
		t.Errorf("a picture: %+v, %v", d, err)
	}
	if d, err := r.Step(ctx, "busy", "a1", "s1"); err != nil || !strings.Contains(d.Input, `"pattern": "foo"`) {
		t.Errorf("a subagent's: %+v, %v", d, err)
	}
	if _, err := r.Step(ctx, "busy", "", "nope"); !errors.Is(err, ErrNoStep) {
		t.Error(err)
	}
	if s := end(strings.Repeat("é", longOutput+5)); len([]rune(s)) != longOutput+1 {
		t.Errorf("%d characters", len([]rune(s)))
	}
}

func TestBlank(t *testing.T) {
	for in, want := range map[string]string{
		`Authorization: Bearer abc.def-123456`: `Authorization: Bearer •••`,
		`{"password": "hunter22"}`:             `{"password": "•••"}`,
		"ghp_" + strings.Repeat("a", 36):       "•••",
		"-----BEGIN PRIVATE KEY-----\nabc":     "•••",
		"token: x":                             "token: x",
		"12 tests passed, tokens used":         "12 tests passed, tokens used",
	} {
		if got := blank(in); got != want {
			t.Errorf("%q: %q", in, got)
		}
	}
}

func TestHalt(t *testing.T) {
	r, pod := watched(t), &fakePod{screens: screens()}
	tm, _ := timers(r, pod)
	for name, want := range map[string]error{"demo": ErrNotWorking, "nobody": ErrUnknown, "busy": nil} {
		if err := tm.Halt(context.Background(), name); !errors.Is(err, want) {
			t.Errorf("%s: %v", name, err)
		}
	}
	if strings.Join(pod.keys, ",") != "%1 Escape" {
		t.Errorf("keys %q", pod.keys)
	}
}
