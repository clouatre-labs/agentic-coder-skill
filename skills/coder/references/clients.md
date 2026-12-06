# Client notes (loaded from `SKILL.md` when the harness is goose, vibe, or Claude Code)

Under pi, this file is not needed: the `coder-relay` extension handles relay (see `SKILL.md`, Relay) and delegates are spawned through the Agent tool.

## goose

Spawn each agent via the goose `delegate` tool instead of the Task tool:

| Role | source | extensions | temperature | model |
|------|--------|------------|-------------|-------|
| SCOUT | `coder-scout` | `["brave", "aptu-coder"]` | 0.5 | glm-5.3-flash |
| GUARD | `coder-guard` | `["brave", "aptu-coder"]` | 0.1 | glm-5.3-flash |
| BUILD | `coder-build` | `["aptu-coder"]` | 0.2, max_turns 120 | glm-5.4 |
| CHECK | `coder-check` | `["aptu-coder"]` | 0.1 | glm-5.3-flash |

All use provider `zai-coding`. Code analysis tools (SKILL.md Constraint #8): under goose, any delegate doing research or code analysis must list `aptu-coder` in extensions, not `developer`; the two are mutually exclusive and `aptu-coder` is always preferred. Claude Code, pi, and vibe select tools via their own mechanism and ignore this rule; under codex the tool set is configured per delegate and this rule does not apply.

## vibe

Delegates are declared subagent TOMLs in `~/.vibe/agents/coder-*.toml` (generated from `tools/agents/vibe-coder-*.yaml`), spawned via the Task tool; they inherit the session model (session default Mistral-hosted `zai-glm-5-3-flash` @ thinking low, pinned in `~/.vibe/config.toml` -- Mistral Pro subscription only, no Z.ai key; flash hosting landed after mistralai/mistral-vibe#1249, thinking low/high/max accepted since vibe 3.0.4 per #1115). Aptu-coder tool references in the shared bodies resolve to the built-ins (`bash`, `read_file`, `grep`, `edit`); subagent hooks and per-agent tool permissions/skills are honored on the unified harness since vibe 3.0.2 (mistralai/mistral-vibe#1159 fixed), and the `judge` tool (decisions-judge MCP) is orchestrator-level, not delegate-level.

**Relay:** vibe has no seamless mode (its hook API cannot replace or end the interactive session, so in-place takeover is architecturally unavailable). The `coder-relay` post_agent hook (`~/.vibe/hooks.toml` -> `config/vibe/hooks/coder-relay.sh`, availability check: `test -L "$HOME/.vibe/hooks.toml"`) automates detached takeover: after each assistant turn it consumes `relay_ready: true` and spawns the detached successor itself. With the hook installed the orchestrator sets the flag and just ends the turn (same procedure as pi). Without the hook, run the detached command in `references/mechanics.md` manually.

## Claude Code

Delegate via the Agent tool. There is no in-place relay: set `relay_ready`, then run the detached command in `references/mechanics.md` (headless `claude -p`), or hand the bootstrap prompt to the user for the next interactive session.
