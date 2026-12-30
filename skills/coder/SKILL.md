---
name: coder
description: >-
  Runs a GitHub issue, or an explicitly described coding task, through the coder pipeline:
  scout and guard research, plan, delegated build and check, draft pull request, review gate,
  ready for review. Use when asked to implement, fix, refactor or review a GitHub issue
  (#N or URL), to take a multi-step code change through to a pull request, or to resume a
  coder session. Not for one-line edits, questions about the codebase, or repositories
  without a GitHub remote.
compatibility: Claude Code, goose, pi or vibe; requires git, gh, jq, bunx, hwo, furet; headless Chrome for visual capture
metadata:
  version: "3.40.2"
  type: orchestration
---

# Coder - Scout/Guard Architecture

## Overview

Orchestrates the full contribution flow using sub-agents.

```
SETUP [hwo gate tier] -> (simple: inline -> Ship -> PR REVIEW & READY)
                     \-> (full: SCOUT -> GUARD -> hwo gate premise -> PLAN -> hwo gate plan -> BUILD -> [hwo gate visual] -> CHECK -> PR REVIEW & READY [furet + CI])
```

**You handle PLAN directly. Delegate SCOUT, GUARD, BUILD, and CHECK via the Agent tool (Claude Code, pi) or Task tool (goose, vibe; see `references/clients.md`).**

## Reference Files

This file is the routing spine. Read a reference when its trigger fires, once per session, and follow it as if inline.

- `references/gates.md`, `full` tier only: before writing `02-plan.json` and before the first premise, plan or visual gate.
- `references/mechanics.md`: on provider fallback, asynchronous waiting, detached relay (vibe, Claude Code, goose, headless pi), session listing, or manual worktree cleanup.
- `references/clients.md`: when the harness is goose, vibe, or Claude Code (delegate spawn parameters and client relay notes), and for multi-issue runs (nested delegation).

## hwo

Sessions, handoff validation and gates run through `hwo` (`hwo <noun> --help` ends with a runnable example). Pass `--session <SESSION_ID>` to `gate` and `handoff validate`. Each call prints one JSON object on stdout; errors print `{error, hint}` on stderr. Exit codes, for every command:

| Exit | Meaning | Action |
|------|---------|--------|
| 0 | ok, including every tier decision | continue with the printed fields |
| 1 | gate decision (stop, close, recheck, rework, defect) or refused `session delete` | act per the gate's rule (`references/gates.md` (Gates)) |
| 2 | invalid input: bad flag, unknown session, handoff `missing` or `invalid` | fix what `hint` names (missing handoff: per Handoff Validation), rerun |
| 3 | git or gh unavailable; for `hwo judge`, also no model | STOP and report; `hwo judge`: continue without the answer |

hwo logs every gate row. For an ad-hoc decision outside the gates, send a `{state, questions}` body to `hwo judge`: `questions` maps name to `{type, instructions, criteria}` (`noul`/`choice`/`score`; criteria required for `choice`/`score`, recommended for `noul`: `{"true": "...", "false": "..."}`, one concrete case per side). Copy the example from `hwo judge --help`; keep `state` lean -- oversized bodies fail on the provider token cap.

## Critical Constraints

1. **Only BUILD modifies code** - the orchestrator never does, except inline on the simple tier
2. **Classify the change (`simple` vs `full`)** - propose `simple` (trivial single-file `<50` lines, config/docs/CI only, no cross-repo research or architectural risk) or `full` (everything else: `SCOUT` -> `GUARD` -> `PLAN` -> `BUILD` -> `CHECK`) from observable facts (research-genre issues: propose at `PLAN` from researched facts), then run `hwo gate tier --session <SESSION_ID> --proposed <simple|full> --files <N> --lines <N>` before spawning any delegate and follow its printed `tier`. `hwo` owns the `noul` call, mechanical ceiling, fallback, and log row. Simple changes implement inline and run test/lint/format before commit (see Tooling Reference), using brave / `curl` of official docs (`llms.txt`) when touching library APIs.
3. **Only CHECK validates** code, tests, and diffs on the `full` tier; `simple` verifies inline; delegate verdicts are authoritative
4. **The orchestrator spawns agents, reads handoffs, presents results, and manages gates**
5. **Handoff missing = fatal** - STOP and report
6. **Correctness verdicts belong to delegates** - never assess whether code, tests, or diffs are correct
7. **Provider errors** - follow the Retry Policy's provider fallback; the model stays fixed and the work stays delegated
8. **Third-party transit** - `hwo gate` and `hwo judge` send issue text and handoff excerpts to Cloudflare Workers AI (Clef), a third-party service. Credentials (`CLOUDFLARE_*`) come from the shell env; never write them to files or handoffs.

## Rules (All Phases)

1. Skip emojis in code, commits, PRs, docs, and responses; lead with summary, use bullets, facts only
2. Use `gh` CLI for GitHub operations -- `gh issue view` / `gh pr list` / `gh api`. Never brave for github.com. For external content, prefer direct URL fetch, REST API, or WebMCP when the site exposes one; use brave for live web data not reachable via a structured interface. Pass this rule to every delegate.
3. Minimal gates - stop for decisions, auto-proceed for execution. After classifying issues, start the tier's path immediately, without a summary-and-ask round trip.
4. Never write files with shell heredocs; use file write/edit tools. Applies to every delegate.
5. **PR creation is ship work** - the orchestrator runs `gh pr create` only in the Ship step (`simple` tier); the `full` tier routes commit+PR through CHECK.
6. The orchestrator rewrites `00-progress.json` at every phase transition, before spawning any delegate, and at the simple-tier inline checkpoints (BUILD start, after inline implementation, before ship), then runs Handoff Validation for `progress`. Phase keys come verbatim from the schema below; delegates never read or write the file.
7. **PR body sections** - the body carries a "Deviation from issue" section (restated outcome, chosen approach, why it beats the ask) when `hwo gate premise` printed `verdict: diverges`. Record it as a `decisions` entry in `00-progress.json`; the orchestrator lists it in the CHECK prompt.

## Retry Policy

Failure-classified retries in this skill; STOP is reserved for genuine dead ends. Phases and delegate templates reference this section instead of restating retry semantics.

| Class | Examples | Action |
|-------|----------|--------|
| Mechanical | malformed JSON or schema rejection, delegate spawn error, transient tool or API failure | Up to 3 retries, each with a distinct remediation (schema rejection -> fix the named field; spawn error -> re-spawn). Three failed remediations = STOP and report. |
| Semantic | CHECK `fail`, guard reject, `request_changes` review, premise or visual `recheck` | Re-spawn BUILD once with `retry_instructions` (premise `recheck`: SCOUT once; visual `recheck`: rerun the gate once, per `references/gates.md` (Gates)), no user ask. Second consecutive failure or `recheck` = STOP and ASK. |
| Identical twice in a row | Same operation, same error, any class | STOP immediately; surface only the single offending field or component. |

- **Check budget** -- at most three CHECK spawns per session. Record each spawn in `decisions` of `00-progress.json` as `check <n>/3: <reason>` (`initial`, `build-retry`, `review`, `ci`, `inline-comments`). A third `fail`, or a fourth spawn under any rule below, = STOP and ASK.
- Agent-authored files are fixed by full re-invocation of the authoring role with a note naming the offending field (never inline patches); orchestrator-authored `02-plan.json` is rewritten in place.
- **Provider fallback** rules in `references/mechanics.md`. **Asynchronous waiting** always: CI checks and review gates are awaited via a background waiter or harness notification, never sequential sleeps (details in `references/mechanics.md`).

## Handoff Protocol

All phases communicate via the session dir HANDOFF (`dir` from `hwo session create|resume`, `<git-common-dir>/hwo/<SESSION_ID>/`). It lives under the shared `.git` dir, so handoff data survives `git worktree remove`.

| File | Written By | Read By |
|------|-----------|---------|
| `00-progress.json` | orchestrator | successor orchestrator, user |
| `01a-research-scout.json` | SCOUT agent | GUARD agent, orchestrator |
| `01b-research-guard.json` | GUARD agent | orchestrator (PLAN phase) |
| `02-plan.json` | orchestrator | BUILD agent |
| `03-build.json` | BUILD agent | CHECK agent, orchestrator |
| `04-validation.json` | CHECK agent | BUILD agent (on retry), orchestrator |

Write JSON compact to save tokens. Read with `jq -c .` for agent context, `jq .` for human presentation.

**No concurrent worktree edits:** while a delegate is running, the orchestrator does not edit the worktree; it waits for the delegate's completion (and its handoff file) before any further worktree operation.

**Handoff Validation:** after every handoff write, and after each delegate completes, run `hwo handoff validate <stage> --session <SESSION_ID>` (stages `progress`, `scout`, `guard`, `plan`, `build`, `check`). Exit 2 `error: missing`: re-spawn the author once (mechanical class); missing twice = STOP. Exit 2 `error: invalid`: per Retry Policy, fix the field the `hint` names and rerun until it exits 0 (the hint names one field at a time).

**Spawn prompts never list handoff fields** (all four delegates, re-spawns included): delegates follow the prompt over their agent file's schema, and a field list in the prompt makes the first `hwo handoff validate` reject the write. Spawn prompts carry the template fields only, plus the one `recheck` instruction when SCOUT is re-spawned for it.

## Relay

The orchestrator is stateless: all pipeline state lives in `00-progress.json`, never in context.

**Triggers:** at every phase boundary (on marking a phase `done`, set `next_step` for the subsequent phase and relay; `full` tier) and at any tier on a context-limit warning or 10% of the context window used (~100k of 1M, the empirically observed degradation onset on glm-5.3-flash and Claude models); relay mid-phase when the threshold lands between boundaries. Retry exhaustion stays with the Retry Policy. Terminal completion: mark `phases.PR_REVIEW: "done"`, set `next_step: "COMPLETE"`; a complete pipeline spawns its final generation only when a context trigger demands it.

**Procedure:** 1) ensure `00-progress.json` is current (Handoff Validation for `progress` passes; `next_step` names the exact next action), increment `relay_count`, and set `"relay_ready": true`; 2) end the turn (pi) or hand off per the client mode; 3) announce `Relay complete: successor generation N has taken control`.

**Seamless (pi, default):** the `coder-relay` extension (`~/.pi/agent/extensions/coder-relay/`; check: `test -d "$HOME/.pi/agent/extensions/coder-relay"`) consumes `relay_ready: true` at turn end and replaces the session in place, bootstrap auto-sent; the orchestrator sets the flag and ends the turn. Every turn-end scan appends a decision line to `<handoff-root>/.relay-log.jsonl`. If takeover does not fire: re-run Handoff Validation for `progress`, then invoke `/coder-relay <handoff-dir>`; the flag is never edited to force a relay. At session start the extension surfaces any interrupted pipeline still carrying the flag and names the resume command.

**Detached (vibe, Claude Code, goose, headless pi):** read `references/mechanics.md` (Detached relay), spawn the successor detached, then exit immediately.

The successor is always brand-new with fresh context: never resume the predecessor's session (`--session`/`--fork`). Circuit breakers use discrete state only, never `next_step` text (LLM prose is not byte-stable): (a) a successor pointed at a phase already `done` in `phases` halts and reports; (b) `relay_count` > 30 trips and asks the user. Per-generation `relay-*.log` files make a stuck loop diagnosable. Compaction is a safety net only.

Canonical schema (handoff conventions: JSON, never shell heredocs, Handoff Validation after write, single author = orchestrator; phase status vocabulary `pending|in_progress|done|skipped`; a phase the tier skips is written `skipped`):

```json
{"session_id": "<id>", "tier": "simple|full", "phases": {"SETUP": "pending", "RESEARCH": "pending", "PLAN": "pending", "BUILD": "pending", "CHECK": "pending", "PR_REVIEW": "pending"}, "decisions": [], "open_questions": [], "next_step": "<exact next action>", "relay_count": 0, "relay_ready": false, "worktree": "<WORKTREE>"}
```

---

## Multi-issue runs

Independent issues: the main session dispatches, it does not orchestrate.

- One hwo session and one background `general-purpose` orchestrator per issue; spawn prompt = skill bootstrap (read SKILL.md, follow as orchestrator, delegate phases to `coder-*`). Nested delegation: Claude Code, pi (references/clients.md)
- Orchestrator out of context: dispatcher spawns a successor reading `00-progress.json` (references/mechanics.md)
- STOP-and-ASK surfaces through the dispatcher
- goose/vibe: detached fallback (references/mechanics.md). Single-issue runs: unchanged

## Phase 0: SETUP

**Issue gate:** when the request cites an issue, confirm the issue URL's owner/repo matches this repo's `origin` (a bare `#N` resolves to it); mismatch: STOP and ask. Never work in a different repo unless the user explicitly names it.

Create or resume the session. Requires `hwo` 0.8.0 or newer. Setup never deletes or resets another session's worktree, branch, or handoffs; session listing and manual GC live in `references/mechanics.md`.

```bash
hwo session create --issue <N>         # one --issue per issue; issue-less task: --task "<task text>"
hwo session resume <SESSION_ID>        # resume: reattaches worktree and branch as-is, never resets
```

On setup failure, STOP. Store the printed `session` as SESSION_ID, `worktree` as WORKTREE and `dir` as HANDOFF (absolute paths). The worktree starts on the placeholder branch `feat/session-<SESSION_ID>`.

**Branch derivation (single source of truth):** from `commit_message`, strip the `type(scope): ` prefix and slugify the subject to kebab-case (lowercase, non-alphanumeric runs to `-`); with issue `#N`, prefix `N-`; cap total length at 50 chars (trim trailing `-`). Fallback (no derivable subject): `N-<slugified-issue-title>`. Recorded once in `02-plan.json`'s `branch` field; downstream phases read it from there. The placeholder branch is pre-plan scaffolding only -- never a PR branch.

Classify per Constraint #2. Simple: write a minimal `02-plan.json` (`session_id`, `worktree`, `branch`, `overview` -- `branch` derived from the commit message you will use), run `git checkout -B <branch>`, then implement inline (run test/lint/format before commit, see Tooling Reference) and run the Ship step (Phase 3). Full: proceed to RESEARCH.

## Phase 1: RESEARCH [SCOUT then GUARD, SEQUENTIAL] [GATE]

Spawn SCOUT first, then GUARD (reads scout's output).

### SCOUT

Set the task prompt using this template -- fill in the bracketed values:

```
Worktree: <WORKTREE>
Handoff dir: <HANDOFF>
Issue: <ISSUE_URL>
Entry points: <SOURCE_DIR>, <FILE_OR_SYMBOL_FROM_ISSUE>
Output: <HANDOFF>/01a-research-scout.json
```

Invoke the `coder-scout` agent with the filled-in prompt.

After SCOUT completes, run Handoff Validation for `scout`.

### GUARD

Set the task prompt using this template -- fill in the bracketed values:

```
Worktree: <WORKTREE>
Handoff dir: <HANDOFF>
Scout handoff: <HANDOFF>/01a-research-scout.json
Verification targets: <2-3 specific checks from scout's findings: blast radius claims to verify, API surfaces to confirm>
Output: <HANDOFF>/01b-research-guard.json
```

Invoke the `coder-guard` agent with the filled-in prompt.

After GUARD completes, run Handoff Validation for `guard`.

After both agents complete:
1. Read both handoffs and synthesize agreements, tensions, recommendations
2. **Premise gate (GATE)** -- `full` tier: `hwo gate premise --session <SESSION_ID>`; act per `references/gates.md` (Gates).
3. Present: problem, files, conventions, approaches with risk

**Say:** "Proceeding with: [approach and rationale]." Then proceed to PLAN.

## Phase 2: PLAN

Produce the structured plan (`02-plan.json`; schema and field rules in `references/gates.md`, Plan file). No user approval after the plan: run the plan-completeness gate, then proceed to BUILD.

**Quality standards:** plan ONLY what solves the problem; reuse existing patterns; minimal scope; incorporate guard's `implementation_constraints` and `warnings`; `line_budget.total_max` is the summed line estimate (the budget bounds the diff, not the design): above 500, raise `total_max` to the estimate and record `budget_note`; STOP and ASK only above 625. Every externally-observable fact (provider, model, env var, API surface) must trace to issue text or be flagged as an open grounded decision; unspecified fields are a plan defect (SCOUT grounds open decisions; otherwise the orchestrator resolves them before BUILD).

**Actions:** read `references/gates.md` (Plan file) and apply its schema and field rules: file paths and line ranges from the research handoffs, 5-10 implementation steps, risks/edge cases, stripped `implementation_constraints`, consolidated `test_behaviors`, `commit_message` set first, then `branch` per the Branch derivation rule and `git checkout -B <branch>` in the worktree, curated `external_facts`.

Write `$HANDOFF/02-plan.json` (literal path), then run Handoff Validation for `plan`.

**Plan-completeness gate** (`full` tier, before BUILD): `hwo gate plan --session <SESSION_ID>`; act per `references/gates.md` (Gates). BUILD never spawns on `rework`.

**Present (no gate):** overview (2-3 sentences), files to modify (with line ranges), implementation steps (numbered), implementation constraints (from guard), test strategy (including guard's test gaps), risks, complexity estimate.

## Phase 3: BUILD & VERIFY [AGENT]

Set the task prompt:

```
Worktree: <WORKTREE>
Branch: <branch from 02-plan.json> -- run `git checkout -B <branch from 02-plan.json>` before any work.
Handoff dir: <HANDOFF>
Plan file: <HANDOFF>/02-plan.json
Output: <HANDOFF>/03-build.json
Visual capture (when 02-plan.json `visual[]` is non-empty): after implementing, screenshot each listed page (start the repo dev server; command in Tooling Reference, Visual) into <HANDOFF>/ as `shot-<slug>.png` (slug: the page with `/` trimmed at both ends and inner `/` turned into `-`; `/` is `index`); verify each PNG with `file` (non-empty, expected dimensions); record any capture failure in 03-build.json notes. Do not interpret the screenshots -- visual judgment belongs to `hwo gate visual`.
```

Invoke the `coder-build` agent with the filled-in prompt.

After BUILD completes:
1. Run Handoff Validation for `build`.
2. Visual gate (when `visual[]` is non-empty): `hwo gate visual --session <SESSION_ID>`; act per `references/gates.md` (Gates).
3. Read `$HANDOFF/03-build.json` and present summary and test results.
4. Proceed immediately to CHECK (no gate).

**Ship step (`simple` tier):** after inline implementation, the orchestrator runs `bunx markdownlint-cli2` on diffed `.md` files; writes the PR body from the template returned by `gh repo view --json pullRequestTemplates`, which includes org defaults (fill every section); commits (`git commit -S --signoff -m "<commit message>"`), pushes, and opens a draft PR (`gh pr create --draft`) on the branch from `02-plan.json`; writes `$HANDOFF/04-validation.json` (`session_id`, `timestamp`, `branch`, `verdict` `pass` or `pass_with_notes`, `pr_url`, `issues: []`, `notes`) and runs Handoff Validation for `check`. Then continue to PR REVIEW & READY.

## Phase 4: CHECK [AGENT]

Set the task prompt:

```
Worktree: <WORKTREE>
Branch: <branch from 02-plan.json>.
Handoff dir: <HANDOFF>
Build handoff: <HANDOFF>/03-build.json; guard handoff: <HANDOFF>/01b-research-guard.json
Plan file: <HANDOFF>/02-plan.json
PR body sections: <"Deviation from issue" when premise printed `verdict: diverges`, per Rule 7, else none>
Output: <HANDOFF>/04-validation.json
```

Invoke the `coder-check` agent with the filled-in prompt.

After CHECK completes:
1. Run Handoff Validation for `check`, then read it and present the verdict.
2. **If `pass`:** Proceed immediately to PR REVIEW & READY (no gate).
3. **If `pass_with_notes`:** Present notes, then proceed immediately to PR REVIEW & READY (no ask; notes ride into `04-validation.json` and the PR body).
4. **If `fail`:** Present issues, then re-spawn BUILD once with `retry_instructions` automatically (no ask; Retry Policy, semantic class). Second BUILD+CHECK failure = STOP and ASK.

## Phase 5: PR REVIEW & READY

Read `pr_url` from `$HANDOFF/04-validation.json`. No `pr_url`: CHECK (`simple`: the Ship step) failed, **ASK** user. On `simple`, the orchestrator replaces each BUILD or CHECK re-spawn below with an inline fix: test/lint/format, commit, push, then re-run the gate.

`pr_url` present: CHECK created draft PR (or the `simple`-tier Ship step did). Run the furet review gate: `git fetch -p`; `BASE="origin/$(gh pr view <PR_URL> --json baseRefName -q .baseRefName)"`; verify `BASE` starts with `origin/` (most common invocation failure), then `furet review --no-model --output json --base "$BASE"` (`--base` diffs base...HEAD against the merge base), waiting asynchronously per Retry Policy. At most two gate invocations per gate cycle; `--no-model` keeps the run local: the advisory model layer never changes findings or the verdict.
- Exit 0: `gh pr ready <PR_URL>`. Present branch, PR URL, files changed, review summary.
- Exit 1 with findings: write each finding's `remediation` into `04-validation.json` as `retry_instructions`, re-spawn BUILD once per Retry Policy, re-run the gate; second exit 1: STOP and ASK user. Exit 1 with `verdict: needs_human` (may carry zero findings): STOP and ASK with the verdict.
- Exit 2: usage error (bad flag, malformed `--base`): fix the command, rerun within the same cycle; environment error: `git fetch -p`, rerun once; second exit 2: STOP and ASK user, never `gh pr ready`.

**CI gate:** after `gh pr ready`, wait on `gh pr checks <PR_URL> --watch` asynchronously per Retry Policy. Green: report done. Red: write failing check names into `04-validation.json` as `retry_instructions` and re-run BUILD+CHECK per Retry Policy.

**Inline review comments:** after the review gate, fetch inline comments via `gh api repos/{owner}/{repo}/pulls/{n}/comments`. Delegate fixes (BUILD re-spawn per Retry Policy), then resolve each thread once fixed. Wait on gate completion asynchronously per Retry Policy.

**Merge (explicit user request only):** follow the global merge rule. For multiple PRs, order by dependencies inferred from issue cross-references, PR bases, and handoff plans; after each merge, rebase dependents and re-run the CI gate.
After the PR merges, clean up this session's own worktree and branch (never other sessions'): `hwo session delete <SESSION_ID>`; exit 1 (dirty or unmerged): report and stop, never `--force` without the user.

## Tooling Reference

**Visual (web UI):** headless Chrome screenshot, zero dependencies (validated: renders JS-heavy pages, localhost, static): `CHROME="$(command -v google-chrome || echo "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")"; "$CHROME" --headless=new --disable-gpu --hide-scrollbars --virtual-time-budget=5000 --screenshot=<out>.png --window-size=1280,1600 <url>`; verify with `file <out>.png`. `--virtual-time-budget` is required so JS-rendered pages settle; blank PNG = retry with 10000. Pages needing interaction (clicks) are out of scope for this command.
**Python:** uv, ruff, pyright
**JavaScript/TypeScript:** bun/pnpm, biome, vitest
**Rust:** cargo build/test/clippy/fmt/deny
