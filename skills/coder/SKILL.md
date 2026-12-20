---
name: coder
description: >-
  Runs a GitHub issue, or an explicitly described coding task, through the coder pipeline:
  scout and guard research, plan, delegated build and check, draft pull request, review gate,
  ready for review. Use when asked to implement, fix, refactor or review a GitHub issue
  (#N or URL), to take a multi-step code change through to a pull request, or to resume a
  coder session. Not for one-line edits, questions about the codebase, or repositories
  without a GitHub remote.
compatibility: Claude Code, Codex, goose, pi or vibe; requires git, gh, jq; decisions-judge MCP optional
metadata:
  version: "3.34.5"
  type: orchestration
---

# Coder - Scout/Guard Architecture

## Overview

Orchestrates the full contribution flow using sub-agents.

```
SETUP -> RESEARCH [scout then guard, sequential] -> [GATE] -> PLAN -> BUILD [delegate] -> CHECK [delegate, draft PR on pass] -> PR REVIEW & READY [furet review gate + gh pr ready]
                                                                              |                    |
                                                                         fail -> Retry Policy  fail -> Stop & Ask
```

**You handle PLAN directly. Delegate SCOUT, GUARD, BUILD, and CHECK via the Agent tool (Claude Code, pi) or Task tool (goose, vibe; see `references/clients.md`).**

## Reference Files

This file is the routing spine. Read a reference when its trigger fires, once per session, and follow it as if inline.

- `references/gates.md`, medium and complex tiers only: before writing `02-plan.json` and before the first judge call of the premise, plan-completeness, or visual gate.
- `references/mechanics.md`: on provider fallback, asynchronous waiting, detached relay (vibe, Claude Code, goose, headless pi), session listing, or manual worktree cleanup.
- `references/clients.md`: when the harness is goose, vibe, or Claude Code (delegate spawn parameters and client relay notes).

Constants are normative in `premise-gate.schema.json` (`x-gate-rules`), the file `agents-shared/premise-gate.schema.json` at the repository root. Resolve it from the skill's real directory: `$(git -C "$(realpath "$(dirname "$SKILL_PATH")")" rev-parse --show-toplevel)/agents-shared/premise-gate.schema.json`. Where prose and schema differ, the schema wins.

## Critical Constraints

1. **Only BUILD modifies code** - the orchestrator never does
2. **Classify the change (decisions-judge-assisted)** - Three tiers:
   - **Simple** (config, docs, CI, single-file <50 lines, no cross-repo research): implement inline, skip all delegates. Run test/lint/format before commit (see Tooling Reference). Use brave (and `curl` of official docs / `llms.txt`) when the change touches library APIs or needs external verification.
   - **Medium** (multi-file docs, cross-repo reference, well-understood patterns, no new abstractions, code >50 lines single- or multi-file): SCOUT only, then PLAN, then BUILD; skip GUARD and CHECK.
   - **Complex** (architectural decisions, new abstractions, security-sensitive): full SCOUT + GUARD + BUILD + CHECK.
   - If uncertain between tiers, choose the higher one -- this tie-break applies only in the fallback path of the tier stage (see Constraint #9), never to override a judge answer.
3. **Only CHECK validates** code, tests, and diffs; delegate verdicts are authoritative
4. **The orchestrator spawns agents, reads handoffs, presents results, and manages gates**
5. **Handoff missing = fatal** - STOP and report
6. **Correctness verdicts belong to delegates** - never assess whether code, tests, or diffs are correct
7. **Provider errors** - follow the Retry Policy's provider fallback; the model stays fixed and the work stays delegated
8. **Third-party transit** - Coder pipeline judgments (tier classification via the `judge` tool; the furet review gate's Layer 1 decision call) transit Cloudflare Workers AI (the Clef provider), a third-party service. The credentials are inherited via the shell env; never write them to files or handoffs.
9. **Tier classification via propose/validate** - Constants and rules normative in `x-gate-rules.tier_escalation`. Requires the `judge` tool from the `decisions-judge` MCP server (bin `decisions-judge-mcp`; source at https://github.com/clouatre-labs/decisions-judge-mcp). The orchestrator **proposes** a tier per issue from observable repo facts (file count, diff size via `git diff --stat`, docs-vs-code) -- a deterministic lookup against Constraint #2, no LLM call. One judge call per session then **validates** all proposals (one `tier_<issue>` question per issue, criteria mirroring those definitions verbatim, incl. the 50-line rule):

    ```json
    {"state": {"issue_text": "...", "proposed_tier": "simple|medium|complex", "evidence": {"files_changed": 0, "lines_changed": 0}}, "questions": {"tier": {"type": "choice", "instructions": "<Constraint #2 tier definitions, verbatim>", "criteria": {"confirm": "<proposed tier matches the definitions>", "promote": "<change warrants one tier higher>", "demote": "<one tier lower suffices>"}}}}
    ```

    The judge-tool call is `{state, questions}` exactly as shown (no extra keys); `questions` is a map of question-name to spec objects, never an array; an envelope validation failure is a mechanical retry with the shape fixed. `"stage": "tier"` appears only in the classify log lines below -- with an `issue` field.

    - **Default -- direct mapping.** `confirm` keeps the proposed tier; `promote`/`demote` move one tier, clamped to the ladder.
    - **At `confidence < 0.3`** uncertainty moves up only: `demote` **holds** the proposed tier (`gate_decision: hold`), `confirm` **escalates** one tier (`gate_decision: escalate`), `promote` maps directly.
    - **Fallback (never fatal)** -- judge-tool unavailability, API failure, or a `{fallback: true}` envelope: take the proposal as-is, log with `fallback: true`, and apply Constraint #2's "choose the higher one" tie-break. Missing fields degrade deterministically: no `probabilities` -> scalar rule, no `confidence` -> direct mapping.
    - **Judge skip** -- per the normative `x-gate-rules.tier_escalation.judge_skip_streak` fix (issue #1459): the last-20-confirm streak counts only rows from real judge calls (`judge_skipped != true`, `fallback != true`; `tail -n 500 <log> | jq -r 'select(.stage=="tier" and (.judge_skipped != true) and (.fallback != true)) | "\(.gate_decision)|\(.fallback // false)"' 2>/dev/null | tail -n 20`; require `sort -u` = `confirm|false` and `wc -l` = 20, so truncation fails safe toward running the judge); when the streak holds and the proposed tier is `simple`/`medium`, skip the judge, log `gate_decision: "confirm"` + `judge_skipped: true`; never skip `complex`; never condition a skip on the margin of a not-yet-made judge call (margin is a judge output).
    - **Research-genre issues** -- propose at PLAN time (post-research) from researched facts instead of issue text.
    - **Log (mandatory)** -- after classification, append `{stage: "tier", timestamp, issue, tier, proposed_tier, confidence, margin, probabilities, gate_decision, fallback}` to `${CODER_LOG_DIR:-$HOME/.local/state/var/coder-log}/$(hostname -s).jsonl` (`mkdir -p` first). `margin` = top option probability minus runner-up; `probabilities` = per-option map; both feed calibration only. Append before spawning any delegate; never block on logging failures. **Outcome telemetry (best-effort):** after each delegate run, append `{timestamp,harness,role,attempts,turns,edits,gate_pass,rework_needed,issue}` to `$HOME/.local/share/coder-metrics.jsonl` (`mkdir -p` first) via one `sh`+`jq` call. Vocabulary normative in `x-gate-rules.telemetry`: role enum, integer counts, booleans, null only unknown, ISO-8601 `timestamp`.

## Rules (All Phases)

1. Skip emojis in code, commits, PRs, docs, and responses; lead with summary, use bullets, facts only
2. Use `gh` CLI for GitHub operations -- `gh issue view` / `gh pr list` / `gh api`. Never brave for github.com. For external content, prefer direct URL fetch, REST API, or WebMCP when the site exposes one; use brave for live web data not reachable via a structured interface. Pass this rule to every delegate.
3. Minimal gates - stop for decisions, auto-proceed for execution. After classifying issues, start the tier's path immediately, without a summary-and-ask round trip.
4. Never write files with shell heredocs; use file write/edit tools. Applies to every delegate.
5. **PR creation is ship work** - the orchestrator runs `gh pr create` only in the Ship step; complex tiers route commit+PR through CHECK.
6. The orchestrator rewrites `00-progress.json` at every phase transition, before spawning any delegate, and at the simple-tier inline checkpoints (BUILD start, after inline implementation, before ship), then validates with `jq -e 'type=="object"'`. Phase keys come verbatim from the schema below; delegates never read or write the file.
7. **PR body sections** - the body carries a "Deviation from issue" section (restated outcome, chosen approach, why it beats the ask) when the premise gate recorded `diverges` (verify with `jq -r '.premise.need.verdict'` on the scout handoff), and an "External facts" section when the plan-completeness telemetry recorded `undeclared_facts_warning: true`. The orchestrator verifies both at the medium-tier Ship step; CHECK enforces both on complex tier.

## Retry Policy

Failure-classified retries in this skill; STOP is reserved for genuine dead ends. Phases and delegate templates reference this section instead of restating retry semantics.

| Class | Examples | Action |
|-------|----------|--------|
| Mechanical | malformed JSON or schema rejection, delegate spawn error, transient tool or API failure | Up to 3 retries, each with a distinct remediation (schema rejection -> fix the named field; spawn error -> re-spawn). Three failed remediations = STOP and report. |
| Semantic | CHECK `fail`, guard reject, `request_changes` review | Re-spawn BUILD once with `retry_instructions`, no user ask. Second consecutive failure = STOP and ASK. |
| Identical twice in a row | Same operation, same error, any class | STOP immediately; surface only the single offending field or component. |

- **Check budget** -- at most three CHECK spawns per session. Record each spawn in `decisions` of `00-progress.json` as `check <n>/3: <reason>` (`initial`, `build-retry`, `review`, `ci`, `inline-comments`). A third `fail`, or a fourth spawn under any rule below, = STOP and ASK.
- Agent-authored files are fixed by full re-invocation of the authoring role with a note naming the offending field (never inline patches); orchestrator-authored `02-plan.json` is rewritten in place.
- **Provider fallback** rules in `references/mechanics.md`. **Asynchronous waiting** always: CI checks and review gates are awaited via a background waiter or harness notification, never sequential sleeps (details in `references/mechanics.md`).

## Handoff Protocol

All phases communicate via `$(git rev-parse --path-format=absolute --git-common-dir)/coder-handoffs/$SESSION_ID/`. This lives under the shared `.git` dir, not the worktree, so handoff data survives `git worktree remove`; `--path-format=absolute` is required because a plain `--git-common-dir` inside a linked worktree returns a relative path.

| File | Written By | Read By |
|------|-----------|---------|
| `00-progress.json` | orchestrator | successor orchestrator, user |
| `01a-research-scout.json` | SCOUT agent | GUARD agent, orchestrator |
| `01b-research-guard.json` | GUARD agent | orchestrator (PLAN phase) |
| `02-plan.json` | orchestrator | BUILD agent |
| `03-build.json` | BUILD agent | CHECK agent, orchestrator |
| `04-validation.json` | CHECK agent | BUILD agent (on retry), orchestrator |

Write JSON compact (`jq -c .`) to save tokens. Read with `jq -c .` for agent context, `jq .` for human presentation.

**No concurrent worktree edits:** while a delegate is running, the orchestrator does not edit the worktree; it waits for the delegate's completion (and its handoff file) before any further worktree operation.

**Handoff Validation:** two checks on every handoff file, in order, with distinct errors:
1. **Existence:** `test -f <file>` -- failure `ERROR: <file> missing (writer: <role>)`; re-run the writer once per Retry Policy (mechanical class); missing twice = STOP.
2. **Parse and shape:** `jq -e 'type=="object"' <file>` -- parse error: `ERROR: <file> present but not valid JSON`; non-object root: `ERROR: <file> not a JSON object`. Present-but-unparsable: orchestrator rewrites mechanically; never a delegate re-spawn.

## Relay

The orchestrator is stateless: all pipeline state lives in `00-progress.json`, never in context.

**Triggers:** at every phase boundary (on marking a phase `done`, set `next_step` for the subsequent phase and relay; medium and complex tiers) and at any tier on a context-limit warning or 10% of the context window used (~100k of 1M, the empirically observed degradation onset on glm-5.3-flash and Claude models); relay mid-phase when the threshold lands between boundaries. Retry exhaustion stays with the Retry Policy. Terminal completion: mark `phases.PR_REVIEW: "done"`, set `next_step: "COMPLETE"`; a complete pipeline spawns its final generation only when a context trigger demands it.

**Procedure:** 1) ensure `00-progress.json` is current (`jq -e 'type=="object"'` passes; `next_step` names the exact next action), increment `relay_count`, and set `"relay_ready": true`; 2) end the turn (pi) or hand off per the client mode; 3) announce `Relay complete: successor generation N has taken control`.

**Seamless (pi, default):** the `coder-relay` extension (`~/.pi/agent/extensions/coder-relay/`; check: `test -d "$HOME/.pi/agent/extensions/coder-relay"`) consumes `relay_ready: true` at turn end and replaces the session in place, bootstrap auto-sent; the orchestrator sets the flag and ends the turn. Every turn-end scan appends a decision line to `<handoff-root>/.relay-log.jsonl`. If takeover does not fire: re-validate `00-progress.json` (`jq -e 'type=="object"'`), then invoke `/coder-relay <handoff-dir>`; the flag is never edited to force a relay. At session start the extension surfaces any interrupted pipeline still carrying the flag and names the resume command.

**Detached (vibe, Claude Code, goose, headless pi):** read `references/mechanics.md` (Detached relay), spawn the successor detached, then exit immediately.

The successor is always brand-new with fresh context: never resume the predecessor's session (`--session`/`--fork`). Circuit breakers use discrete state only, never `next_step` text (LLM prose is not byte-stable): (a) a successor pointed at a phase already `done` in `phases` halts and reports; (b) `relay_count` > 30 trips and asks the user. Per-generation `relay-*.log` files make a stuck loop diagnosable. Compaction is a safety net only.

Canonical schema (handoff conventions: JSON, never shell heredocs, `jq -e 'type=="object"'` validation after write per Handoff Validation, compact `jq -c .`, single author = orchestrator; phase status vocabulary `pending|in_progress|done|skipped`; a phase the tier skips is written `skipped`):

```json
{"session_id": "<id>", "tier": "simple|medium|complex", "phases": {"SETUP": "pending", "RESEARCH": "pending", "PLAN": "pending", "BUILD": "pending", "CHECK": "pending", "PR_REVIEW": "pending"}, "decisions": [], "open_questions": [], "next_step": "<exact next action>", "relay_count": 0, "relay_ready": false, "worktree": "<WORKTREE>"}
```

---

## Phase 0: SETUP

**Issue gate:** when the request cites an issue, resolve it in the CWD repo first (`gh issue view <N>`, no `--repo`) and confirm the URL's owner/repo matches this repo's `origin`; mismatch or missing issue: STOP and ask. Never work in a different repo unless the user explicitly names it.

Generate session ID, create isolated worktree, and store SESSION_ID and WORKTREE for all subsequent phases. Setup never deletes or resets another session's worktree, branch, or handoffs. Resume reuses worktree and branch as-is; session listing and manual GC live in `references/mechanics.md`.

```bash
SESSION_ID=$(date +%s)
WORKTREE=.worktrees/$SESSION_ID
GIT_COMMON_DIR=$(git rev-parse --path-format=absolute --git-common-dir); case "$GIT_COMMON_DIR" in /*) : ;; *) echo "ERROR: non-absolute git-common-dir: $GIT_COMMON_DIR" >&2; exit 1 ;; esac
HANDOFF=$GIT_COMMON_DIR/coder-handoffs/$SESSION_ID

# Metadata-only maintenance: reclaims admin entries for deleted directories, never working files
git worktree prune 2>/dev/null || true
git fetch origin main --prune

# Resume: reuse worktree/branch as-is; create from origin/main only if neither exists
if [ -f "$WORKTREE/.git" ]; then :
elif git show-ref --quiet "refs/heads/feat/session-$SESSION_ID"; then
  git worktree add "$WORKTREE" "feat/session-$SESSION_ID"   # reattach surviving branch, no reset
else
  git worktree add -b "feat/session-$SESSION_ID" "$WORKTREE" origin/main
fi
mkdir -p $HANDOFF
echo "Session: $SESSION_ID | Worktree: $WORKTREE"
```

**Branch derivation (single source of truth):** from `commit_message`, strip the `type(scope): ` prefix and slugify the subject to kebab-case (lowercase, non-alphanumeric runs to `-`); with issue `#N`, prefix `N-`; cap total length at 50 chars (trim trailing `-`). Fallback (no derivable subject): `N-<slugified-issue-title>`. Recorded once in `02-plan.json`'s `branch` field; downstream phases read it from there. The placeholder worktree branch `feat/session-$SESSION_ID` is pre-plan scaffolding only -- never a PR branch.

Classify per Constraint #2. Simple: write a minimal `02-plan.json` (`session_id`, `worktree`, `branch`, `overview` -- `branch` derived from the commit message you will use), run `git checkout -B <branch>`, then implement inline (run test/lint/format before commit, see Tooling Reference). Medium: proceed to SCOUT only (skip GUARD). Complex: proceed to RESEARCH.

## Phase 1: RESEARCH [SCOUT then GUARD, SEQUENTIAL] [GATE]

Spawn SCOUT first, then GUARD (reads scout's output). Skip GUARD for medium-tier changes (see Constraint #2).

### SCOUT

Set the task prompt using this template -- fill in the bracketed values:

```
Worktree: <WORKTREE>
Handoff dir: <HANDOFF>
Issue: <ISSUE_URL>
Entry points: <SOURCE_DIR>, <FILE_OR_SYMBOL_FROM_ISSUE>
Output: write <HANDOFF>/01a-research-scout.json (compact: jq -c .), then run `jq -e 'type=="object"' <HANDOFF>/01a-research-scout.json`.
Validation: check `recommendation` (jq -r), `conventions` (jq -c), `file_structure_summary` (jq -c), `premise` (jq -c).
Schema fields: session_id, file_structure_summary, lens, premise, relevant_files, conventions, patterns, approaches, recommendation.
```

Invoke the `coder-scout` agent with the filled-in prompt.

After SCOUT completes, verify the handoff per Handoff Validation (existence: `test -f $HANDOFF/01a-research-scout.json`; parse: `jq -e 'type=="object"' $HANDOFF/01a-research-scout.json`); missing twice, re-spawn SCOUT per Retry Policy; present-but-unparsable, rewrite it mechanically per Handoff Validation.

### GUARD

Set the task prompt using this template -- fill in the bracketed values:

```
Worktree: <WORKTREE>
Handoff dir: <HANDOFF>
Scout handoff: <HANDOFF>/01a-research-scout.json
Verification targets: <2-3 specific checks from scout's findings: blast radius claims to verify, API surfaces to confirm>
Output: write <HANDOFF>/01b-research-guard.json (compact: jq -c .), then run `jq -e 'type=="object"' <HANDOFF>/01b-research-guard.json`.
Validation: check `recommendation` (jq -r), `risk_analysis` (jq -c), `warnings` (jq -c), `issue_risk` (jq -c).
Schema fields: session_id, lens, scout_verification, risk_analysis, issue_risk, safety_ranking, implementation_constraints, guard_test_gaps, warnings, recommendation.
```

Invoke the `coder-guard` agent with the filled-in prompt.

After GUARD completes, verify the handoff per Handoff Validation (existence: `test -f $HANDOFF/01b-research-guard.json`; parse: `jq -e 'type=="object"' $HANDOFF/01b-research-guard.json`); missing twice, re-spawn GUARD per Retry Policy; present-but-unparsable, rewrite it mechanically per Handoff Validation.

After both agents complete:
1. Verify handoff files exist: `ls $HANDOFF/01*.json`; read both and synthesize agreements, tensions, recommendations
2. **Premise gate (GATE)** -- applies at every tier that runs SCOUT (medium runs it without GUARD: treat `issue_risk` as none found). Read `references/gates.md` (Premise gate) for the judge payload, mapping, fallback, and mandatory log line, then apply its stop rules: scout `falsified`/`blocked` with noul <= 0.3 → STOP and ASK before PLAN, with evidence and a proposed restatement; noul > 0.3 → `diverges`; scout `sound` → proceed (the judge never creates a stop). `diverges` proceeds autonomously, with Rule 7's "Deviation from issue" section.
3. Present: problem, files, conventions, approaches with risk

**Say:** "Proceeding with: [approach and rationale]." Then proceed to PLAN.

## Phase 2: PLAN

Produce the structured plan (`02-plan.json`; schema and field rules in `references/gates.md`, Plan file). No gate after the plan -- auto-proceed to BUILD.

**Quality standards:** plan ONLY what solves the problem; reuse existing patterns; minimal scope; incorporate guard's `implementation_constraints` and `warnings`; `line_budget.total_max` is the summed line estimate (the budget bounds the diff, not the design): above 500, raise `total_max` to the estimate and record `budget_note`; STOP and ASK only above 625. Every externally-observable fact (provider, model, env var, API surface) must trace to issue text or be flagged as an open grounded decision; unspecified fields are a plan defect (SCOUT grounds open decisions; otherwise the orchestrator resolves them before BUILD).

**Actions:** read `references/gates.md` (Plan file) and apply its schema and field rules: file paths and line ranges from the research handoffs, 5-10 implementation steps, risks/edge cases, stripped `implementation_constraints`, consolidated `test_behaviors`, `commit_message` set first, then `branch` per the Branch derivation rule and `git checkout -B <branch>` in the worktree, curated `external_facts`. Top-level keys: `session_id`, `worktree`, `branch`, `overview`, `files`, `visual`, `steps`, `implementation_constraints`, `test_strategy`, `risks`, `external_facts`, `tooling`, `complexity`, `line_budget`, `commit_message`, `recommended_approach`.

Write `$HANDOFF/02-plan.json` (literal path), compact (`| jq -c .`), then run `jq -e 'type=="object"' $HANDOFF/02-plan.json`; non-zero exit means fix and rewrite before proceeding. Per Handoff Validation, check `overview` (jq -r), `test_strategy` (jq -c), `recommended_approach` (jq -r), `external_facts` (jq -c).

**Plan-completeness gate** (after the parse check, before BUILD; medium and complex tiers; the simple tier plans inline and skips it): read `references/gates.md` (Plan-completeness gate) and run the jq proposal plus the single judge call it specifies, applying its stop rules. BUILD never spawns while `gate_decision` is `rework`; the undeclared-facts advisory can require Rule 7's "External facts" section.

**Present (no gate):** overview (2-3 sentences), files to modify (with line ranges), implementation steps (numbered), implementation constraints (from guard), test strategy (including guard's test gaps), risks, complexity estimate.

## Phase 3: BUILD & VERIFY [AGENT]

Set the task prompt:

```
Worktree: <WORKTREE>
Branch: <branch from 02-plan.json> -- run `git checkout -B <branch from 02-plan.json>` before any work.
Handoff dir: <HANDOFF>
Plan file: <HANDOFF>/02-plan.json
Output: write <HANDOFF>/03-build.json (compact: jq -c .), then run `jq -e 'type=="object"' <HANDOFF>/03-build.json`.
Validation: check `summary` (jq -r).
Schema fields: session_id, files_changed, summary, test_results, lint_status.
Visual capture (when 02-plan.json `visual[]` is non-empty): after implementing, screenshot each listed page (start the repo dev server; command in Tooling Reference, Visual) into <HANDOFF>/ as `shot-<name>.png`; verify each PNG with `file` (non-empty, expected dimensions); record any capture failure in 03-build.json notes. Do not interpret the screenshots -- visual judgment is the judge's.
```

Invoke the `coder-build` agent with the filled-in prompt.

After BUILD completes:
1. Verify handoff exists per Handoff Validation (`test -f $HANDOFF/03-build.json`, then `jq -e 'type=="object"' $HANDOFF/03-build.json`). Missing twice: re-spawn BUILD per Retry Policy; present-but-unparsable: rewrite it mechanically per Handoff Validation.
2. Visual gate (when `visual[]` is non-empty; requires decisions-judge-mcp >= 1.8.0): read `references/gates.md` (Visual gate) and run it as written -- a layout defect re-spawns BUILD once per Retry Policy, then re-runs the gate; a fallback records `visual_gate: skipped-fallback` and proceeds.
3. Read `$HANDOFF/03-build.json` and present summary and test results.
4. Proceed immediately to CHECK (no gate).

**Ship step (medium tier):** skip CHECK; after BUILD the orchestrator runs `bunx markdownlint-cli2` on diffed `.md` files; when `visual[]` is non-empty, runs the visual gate before the draft PR; writes the PR body from `.github/PULL_REQUEST_TEMPLATE.md` when present (fill every section) and verifies Rule 7; opens a draft PR (`gh pr create --draft`) on the branch from `02-plan.json`; writes `$HANDOFF/04-validation.json` (`session_id`, `timestamp`, `branch`, `verdict` `pass` or `pass_with_notes`, `pr_url`, `issues: []`, `notes`); runs the furet review gate below. Then continue to PR REVIEW & READY.

## Phase 4: CHECK [AGENT]

Skip for medium tier -- use the Ship step above.

Set the task prompt:

```
Worktree: <WORKTREE>
Branch: <branch from 02-plan.json>.
Handoff dir: <HANDOFF>
Build handoff: <HANDOFF>/03-build.json; guard handoff: <HANDOFF>/01b-research-guard.json
Plan file: <HANDOFF>/02-plan.json
Output: write <HANDOFF>/04-validation.json (compact: jq -c .), then run `jq -e 'type=="object"' <HANDOFF>/04-validation.json`.
Validation: check `notes` (jq -r), `issues` (jq -c).
Schema fields: session_id, timestamp, branch, verdict, pr_url, retry_instructions, plan_requirements, checks, constraints_verified, security_summary, security_findings, line_count, issues, notes.
```

Invoke the `coder-check` agent with the filled-in prompt.

After CHECK completes:
1. Verify handoff exists per Handoff Validation (`test -f $HANDOFF/04-validation.json`, then `jq -e 'type=="object"' $HANDOFF/04-validation.json`; present-but-unparsable is fixed mechanically, never a CHECK re-spawn), then read it and present the verdict. CHECK's citation gate (`references/gates.md` (Citation gate)) appends `{stage: "citation", timestamp, issue, verdict, fallback, disagreements}` to the classify jsonl of Constraint #9 (vocabulary normative in `x-gate-rules.telemetry`) and fails any provider/model/env-var claim that does not trace to the issue text or a grounded lookup.
2. **If `pass`:** Proceed immediately to PR REVIEW & READY (no gate).
3. **If `pass_with_notes`:** Present notes, then proceed immediately to PR REVIEW & READY (no ask; notes ride into `04-validation.json` and the PR body).
4. **If `fail`:** Present issues, then re-spawn BUILD once with `retry_instructions` automatically (no ask; Retry Policy, semantic class). Second BUILD+CHECK failure = STOP and ASK.

## Phase 5: PR REVIEW & READY

Read `pr_url` from `$HANDOFF/04-validation.json`. No `pr_url`: CHECK failed, **ASK** user.

`pr_url` present: CHECK created draft PR (or the medium-tier Ship step did). Run the furet review gate: `furet review --base <base>` (base from `02-plan.json`; `--base` alone diffs base...HEAD three-dot against the merge base), waiting asynchronously per Retry Policy.
- Exit 0: `gh pr ready <PR_URL>`. Present branch, PR URL, files changed, review summary.
- Exit 1: write the findings into `04-validation.json` as `retry_instructions`, re-spawn BUILD once per Retry Policy, then re-run the gate; a second exit 1: STOP and ASK user.
- Exit 2 (environment error): record `review_gate: skipped-fallback` in `00-progress.json` decisions and proceed.

**CI gate:** after `gh pr ready`, wait on `gh pr checks <PR_URL> --watch` asynchronously per Retry Policy. Green: report done. Red: write failing check names into `04-validation.json` as `retry_instructions` and re-run BUILD+CHECK per Retry Policy.

**Inline review comments:** after the review gate, fetch inline comments via `gh api repos/{owner}/{repo}/pulls/{n}/comments`. Delegate fixes (BUILD re-spawn per Retry Policy), then resolve each thread once fixed. Wait on gate completion asynchronously per Retry Policy.

**Merge (explicit user request only):** follow the global merge rule. For multiple PRs, order by dependencies inferred from issue cross-references, PR bases, and handoff plans; after each merge, rebase dependents and re-run the CI gate.
After the PR merges, clean up this session's own worktree and branch (own-session cleanup only -- never other sessions'): `BRANCH=$(git -C "$WORKTREE" branch --show-current) && git worktree remove "$WORKTREE" && git branch -D "$BRANCH"`.

## Tooling Reference

**Visual (web UI):** headless Chrome screenshot, zero dependencies (validated: renders JS-heavy pages, localhost, static): `CHROME="$(command -v google-chrome || echo "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")"; "$CHROME" --headless=new --disable-gpu --hide-scrollbars --virtual-time-budget=5000 --screenshot=<out>.png --window-size=1280,1600 <url>`; verify with `file <out>.png`. `--virtual-time-budget` is required so JS-rendered pages settle; blank PNG = retry with 10000. Pages needing interaction (clicks) are out of scope for this command.
**Python:** uv, ruff, pyright
**JavaScript/TypeScript:** bun/pnpm, biome, vitest
**Rust:** cargo build/test/clippy/fmt/deny
