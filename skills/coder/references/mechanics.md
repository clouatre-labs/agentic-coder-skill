# Mechanics (loaded from `SKILL.md` on demand)

## Session listing and resume (SETUP, user-invoked)

To list or resume sessions, run `find $(git rev-parse --path-format=absolute --git-common-dir)/coder-handoffs -mindepth 1 -maxdepth 1 -type d` and for each dir show its `02-plan.json` overview field and, when present, the `00-progress.json` `next_step` next to the overview via `jq -r '.overview // empty' 02-plan.json 2>/dev/null` plus `jq -r '.next_step // empty' 00-progress.json`, regardless of whether a matching `.worktrees/<sid>` still exists.

## Provider fallback (Retry Policy)

After 2 consecutive rate-limit errors, retry once on the environment's designated fallback provider, if one is configured; log the switch to the handoff dir. Never swap the model. Never hardcode provider names.

## Asynchronous waiting (Retry Policy)

Wait on CI checks and review gates via a background waiter subagent or harness background-agent notification -- never sequential sleeps. This applies to `aptu pr review --dry-run`, `gh pr checks --watch`, and inline review threads.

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

```bash
git worktree list --porcelain   # review before removing anything
git worktree remove .worktrees/<sid> && git branch -D <branch>   # per merged session
find $(git rev-parse --path-format=absolute --git-common-dir)/coder-handoffs -mindepth 1 -maxdepth 1 -type d -mtime +3   # stale handoffs, delete by name
```

Own-session cleanup after a merged PR (branch and worktree of this session only) stays in `SKILL.md` Phase 5.
