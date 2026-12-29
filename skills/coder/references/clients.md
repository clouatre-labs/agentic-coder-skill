# Client notes (loaded from `SKILL.md` when the harness is goose, vibe, or Claude Code, and for multi-issue runs)

Under pi, only Nested delegation applies: the `coder-relay` extension handles relay (see `SKILL.md`, Relay) and delegates are spawned through the Agent tool.

## Nested delegation (multi-issue runs on Claude Code and pi)

The per-issue `general-purpose` orchestrator runs at depth 1 and its `coder-*` delegates at depth 2, so the client must allow two levels.

- **Claude Code:** allowed by default (three levels); `CLAUDE_CODE_MAX_SUBAGENT_SPAWN_DEPTH=1` turns it off.
- **pi (`pi-subagents` 0.27.0):** allowed by default for the built-in `general-purpose` agent. A custom `general-purpose.md` replaces it and needs `allowed_subagents: coder-scout, coder-guard, coder-build, coder-check` in its frontmatter. `maxSubagentDepth` must stay at 2 (default) or higher.

## goose

Spawn each agent via the goose `delegate` tool instead of the Task tool; spawn parameters (model, extensions, effort) are owned by the generated frontmatter `agents/goose/coder-*.toml` (source: `tools/agents/goose-*.yaml`) -- do not restate them here.

All use provider `zai-coding`.

## vibe

Delegates are declared subagent TOMLs in `~/.vibe/agents/coder-*.toml` (generated from `tools/agents/vibe-coder-*.yaml`), spawned via the Task tool; the generator pins each agent's `active_model` (default `zai-glm-5-3-flash`; scout A/Bs `mistral-5-0-flash` per mistralai/mistral-vibe#1499), so delegates do not inherit the session model (session default Mistral-hosted `zai-glm-5-3-flash` @ thinking low, pinned in `~/.vibe/config.toml` -- Mistral Pro subscription only, no Z.ai key; flash hosting landed after mistralai/mistral-vibe#1249, thinking low/high/max accepted since vibe 3.0.4 per #1115). Subagent hooks and per-agent tool permissions/skills are honored on the unified harness since vibe 3.0.2 (mistralai/mistral-vibe#1159 fixed); gates run through `hwo` from the shell.

**Relay:** vibe has no seamless mode (its hook API cannot replace or end the interactive session, so in-place takeover is architecturally unavailable). The `coder-relay` post_agent hook (`~/.vibe/hooks.toml` -> `config/vibe/hooks/coder-relay.sh`, availability check: `test -L "$HOME/.vibe/hooks.toml"`) automates detached takeover: after each assistant turn it consumes `relay_ready: true` and spawns the detached successor itself. With the hook installed the orchestrator sets the flag and just ends the turn (same procedure as pi). Without the hook, run the detached command in `references/mechanics.md` manually.

## Claude Code

Delegate via the Agent tool. There is no in-place relay: set `relay_ready`, then run the detached command in `references/mechanics.md` (headless `claude -p`), or hand the bootstrap prompt to the user for the next interactive session.
