# AGENTS.md

## Project overview

The `coder` skill: a Scout/Guard orchestration skill for AI coding agents, plus its 4
subagents, and the governance githooks that enforce its
commit/DCO conventions. Markdown (skill + agent sources) and YAML (per-harness agent
frontmatter) —
there is no build/test/lint in the traditional sense; the artifacts are prompts and
shell hooks, not compiled code.

## Stack & Commands

```
# build:  n/a (no compiled artifacts)
# test:   n/a (validated by running the pipeline end-to-end against a real issue)
# lint:   bunx markdownlint-cli2 "**/*.md" (Markdown); shellcheck githooks/* (hooks)
# format: n/a
```

## Development standards

- GPG sign and DCO sign-off: `git commit -S --signoff` (every commit)
- Treat all repositories as public; no secrets, API keys, credentials, or PII
- Actions pinned to SHA (not tags); actionlint recommended for local workflow validation
- Training data is stale: verify APIs and versions against installed packages or docs
- PR labels use the repo's Conventional-Commit-aligned label set: `feature`,
  `enhancement`, `bug`, `documentation`, `refactor`, `chore`, `ci`, `security`
  (note `feature`, never the Conventional-Commit type `feat`)
- Agent files under `agents/` are generated from `tools/agents/` and `agents-shared/`;
  CI fails on drift (`scripts/generate-coder-agents.sh --check`)
- Runtime files (skill, references, agents, `tools/agents/`, generator, hooks, relay
  extension, `githooks/`) are synced from the maintainer's dotfiles by its
  `scripts/sync-mirror.sh`; never edit them here, since the next sync overwrites them
- The [`hwo`](https://github.com/clouatre-labs/hwo) CLI is an external dependency of
  the skill: sessions, handoff validation, binary tier classification
  (`simple`/`full`, since skill 3.36.0) and the gates run
  through it; the skill carries no version floor, and an outdated `hwo` fails at
  setup with its own fix hint;
  its gates transit Cloudflare Workers AI (Clef) with `CLOUDFLARE_API_TOKEN` and
  `CLOUDFLARE_ACCOUNT_ID` from the shell env, never committed or written to handoffs

## Testing

- One happy path and one edge case per behavior; no redundant variations
- AAA pattern (Arrange, Act, Assert); keep each test focused and short
- There is no automated test suite for the skill/agents themselves; validate changes by
  running the pipeline against a real GitHub issue in a scratch repo

## Visual Aids
- Tables and code snippets: caption above (`*Table N: Description*` / `*Code Snippet N: Description*`)
- Figures (images and Mermaid diagrams): caption below (`*Figure N: Description*`)
- Captions: clear, well written, concise; numbered continuously across the document

## Design references

- [README.md](README.md) — pipeline overview and phase diagram
- `skills/coder/SKILL.md` — the orchestrator's own phase-by-phase spec (versioned)

## Do not

- Add dependencies without justification in the PR description
- Implement features not specified in the assigned issue
- Modify files outside the scope of the assigned issue
- Hand-edit generated agent files under `agents/pi/`, `agents/claude/`, or `agents/goose/`

## Issues and pull requests

Before writing an issue or PR body, run `gh repo view --json issueTemplates,pullRequestTemplates` and fill in every heading of the matching template. Templates are inherited from [clouatre-labs/.github](https://github.com/clouatre-labs/.github), so this repo has no copies.
