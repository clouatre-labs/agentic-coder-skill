<p align="center">
  <a href="LICENSE"><img alt="License" src="https://img.shields.io/badge/License-Apache--2.0-blue.svg?style=for-the-badge" height="28"></a>
  <a href="https://conventionalcommits.org"><img alt="Conventional Commits" src="https://img.shields.io/badge/Conventional%20Commits-1.0.0-yellow.svg?style=for-the-badge" height="28"></a>
  <a href="https://github.com/DavidAnson/markdownlint"><img alt="Markdown Lint" src="https://img.shields.io/badge/Markdown-Lint-lightgrey.svg?style=for-the-badge&logo=markdown" height="28"></a>
</p>

<h1 align="center">agentic-coder-skill</h1>

<p align="center">A Scout/Guard orchestration skill for AI coding agents.</p>

The `coder` skill runs a GitHub issue through a research-then-build pipeline with an
adversarial review gate, delegating each phase to a purpose-built subagent. This repo
is the public mirror of the skill in daily use; its runtime files are synced from the
maintainer's dotfiles, where each change is tested first.

<p align="center">
  <img alt="Architecture diagram: a GitHub issue feeds the orchestrator, which loops through Scout research and Guard review, then delegates to the Build and Check agents before opening a draft PR behind the CI gate" src="docs/diagrams/architecture.svg" width="320">
</p>

*Figure 1: The Scout/Guard pipeline: research feeds the adversarial review gate, then
delegated build and check phases ship a PR.*

Design background: [Orchestrating AI Agents: A Subagent
Architecture](https://clouatre.ca/posts/orchestrating-ai-agents-subagent-architecture)
and [The AI SDLC Governance Stack](https://clouatre.ca/posts/ai-sdlc-governance-stack).

## Requirements

The skill's `compatibility` field in [`skills/coder/SKILL.md`](skills/coder/SKILL.md)
is the authoritative list of harnesses and tools; Phase 0 there names the required `hwo` release. The pipeline runs
on the [`hwo`](https://github.com/clouatre-labs/hwo) CLI, which manages session
worktrees, validates JSON handoffs and calls the decision gates:

```bash
brew install clouatre-labs/tap/hwo   # or: cargo install hwo
hwo --help
```

The gates and `hwo judge` call Cloudflare Workers AI (Clef), a third-party service;
the hwo README lists the credentials, and SKILL.md's third-party transit constraint
states what is sent. The review gate uses [furet](https://github.com/clouatre-labs/furet.sh).

## Quick start

Name the skill and the issue; ask for a merge explicitly if you want one, since the
skill never merges on its own initiative:

```text
Fix issue 123 with coder skill.
```

For several independent issues, name them all. On Claude Code and pi, the main session
dispatches one background orchestrator per issue, each with its own worktree, session
and PR, and relays their questions to you. On goose and vibe, each issue runs through the
detached fallback in [`mechanics.md`](skills/coder/references/mechanics.md). Client
requirements are in [`clients.md`](skills/coder/references/clients.md).

## How it works

[`skills/coder/SKILL.md`](skills/coder/SKILL.md) is the specification: tiers, phases,
gates, handoffs, relay and constraints. Setup classifies each change as `simple`
(inline implementation, no delegates) or `full` (the Scout/Guard/Build/Check
pipeline), and `hwo gate tier` validates the classification before any delegate
spawns. [`skills/coder/references/`](skills/coder/references/)
holds the gate details, mechanics and per-harness notes. The
[hwo spec](https://github.com/clouatre-labs/hwo/blob/main/docs/SPEC.md) covers the
session storage, handoff schemas, gate outputs and decision log.

## What's here

| Path | Contents |
|---|---|
| `skills/coder/` | The skill and its references |
| `agents-shared/` | Harness-agnostic agent bodies (edit source) |
| `tools/agents/` | Per-harness frontmatter (edit source) |
| `agents/` | Generated agents per harness; never hand-edit |
| `scripts/generate-coder-agents.sh` | Regenerates (`--write`) or checks (`--check`, run in CI) the generated agents |
| `extensions/coder-relay/`, `config/vibe/` | Optional relay automation for pi and vibe |
| `githooks/` | Local opt-in hooks (`git config core.hooksPath githooks`) |
| `scripts/coder-stats.sh`, `scripts/pi-coder-stats.py`, `figures/` | Telemetry aggregation and figures |
| `docs/evidence/`, `docs/examples/` | Dated measurements and a case study |

## Contributing

Runtime files (every path above except figures and docs), `README.md`, `AGENTS.md` and `docs/evidence/2026-10-pipeline-stats.md` are
overwritten by each sync; propose changes to them as issues here. See
[CONTRIBUTING.md](CONTRIBUTING.md).
