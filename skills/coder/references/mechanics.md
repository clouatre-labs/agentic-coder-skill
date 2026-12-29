# Mechanics (loaded from `SKILL.md` on demand)

## Session listing and resume (SETUP, user-invoked)

`hwo session list` prints each session's id, worktree presence, branch, first unfinished `phase` and `pr_url`; resume one with `hwo session resume <id>`.

## Provider fallback (Retry Policy)

After 2 consecutive rate-limit errors, retry once on the environment's designated fallback provider, if one is configured; log the switch to the handoff dir. Never swap the model. Never hardcode provider names.

## Asynchronous waiting (Retry Policy)

Wait on CI checks and review gates via a background waiter subagent or harness background-agent notification -- never sequential sleeps. This applies to the furet review gate, `gh pr checks --watch`, and inline review threads.

## Detached relay (vibe, Claude Code, goose, headless pi)

Spawn the successor DETACHED, never synchronously: a shell tool call has a ~300s timeout a full-phase successor would exceed. Then exit immediately:

```bash
nohup <client-cmd> "<bootstrap>" >"$HANDOFF/relay-$RELAY_COUNT.log" 2>&1 &
```

Interpolate LITERAL values (actual session id, absolute handoff dir, actual relay count) -- nohup subshells inherit nothing. Per-client commands:

| Client | `<client-cmd>` |
|--------|----------------|
| pi | `pi -p "<bootstrap>"` |
| Claude Code | `claude -p --dangerously-skip-permissions "<bootstrap>"` |
| goose | `goose run -t "<bootstrap>"` |
| vibe | `vibe -p "<bootstrap>"` |

Bootstrap prompt, identical in every mode:

```
You are the coder orchestrator for session $SESSION_ID. Handoff dir: $HANDOFF. Read 00-progress.json and continue at next_step.
```

Without a detached successor the old window stays open; close it once the successor's `relay-N.log` shows progress.

## Manual worktree GC (user-invoked only, never run as part of any phase)

Run `hwo session list`, then `hwo session delete <id>` per merged session; it refuses (exit 1) a dirty or unmerged session unless `--force`, and `--purge` also deletes the session dir.

Own-session cleanup after a merged PR (branch and worktree of this session only) stays in `SKILL.md` Phase 5.
