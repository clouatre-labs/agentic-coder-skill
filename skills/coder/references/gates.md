# Gates and plan schema (full tier)

Loaded from `SKILL.md`. hwo owns each gate's question, thresholds, fallback and log row; this file holds the plan schema and what the orchestrator does with each gate decision.

## Plan file (`02-plan.json`)

```json
{
  "session_id": "<SESSION_ID>",
  "worktree": "<WORKTREE>",
  "branch": "<from Phase 0 branch derivation>",
  "overview": "2-3 sentence summary",
  "files": [{"path": "relative/to/worktree/path/to/file", "line_range": "45-67"}],
  "visual": ["<page/route to screenshot, empty for non-UI changes>"],
  "steps": ["Step 1", "Step 2"],
  "implementation_constraints": ["must do X", "must not do Y"],
  "test_strategy": {"test_behaviors": [{"function": "<function_or_component>", "predicate": "<what it does or returns>", "tag": "happy_path|edge_case"}], "existing_coverage": ["test_name: behavior"]},
  "risks": ["Risk 1 (from guard analysis)", "Risk 2"],
  "external_facts": [{"kind": "provider", "value": "zai-coding", "source": "grounded"}],
  "tooling": {"language": "Rust|Python|TypeScript|etc", "test_command": "cargo test|pytest|bun test", "linter": "cargo clippy|ruff check|biome check", "formatter": "cargo fmt|ruff format|biome format"},
  "complexity": "full",
  "line_budget": {"total_max": 500, "test_ratio_max": 1.5},
  "commit_message": "type(scope): subject (max 100 chars, derived from issue and scout/guard handoffs)",
  "recommended_approach": "Which approach, with reasoning from both scout and guard"
}
```

The simple tier writes a minimal plan with `session_id`, `worktree`, `branch`, `overview` only.

**Field rules:**
- Read both research handoffs; identify specific files and line ranges (use handoff ranges; if absent, write `"line_range": "see-scout"`). Write `files[].path` relative to `<WORKTREE>` (never absolute or worktree-prefixed) -- BUILD resolves it against the literal `Worktree:` path (`<WORKTREE>/<path>`) when editing or writing files. Map out implementation steps (5-10) and risks/edge cases.
- Strip rationale from `implementation_constraints` -- imperative verb + target only; move risk items phrased as requirements (must/must not) into it and remove them from `risks`.
- Consolidate test behaviors: merge PLAN behaviors and `guard_test_gaps` into `test_behaviors[]` ({function, predicate, tag}); dedup by triple; drop triples already in `existing_coverage` and library primitive gaps; `existing_coverage` lists actual test names from scout's findings, or `["none found"]` -- never empty.
- Set `commit_message` first, then set `branch` per the Branch derivation rule (it needs `commit_message`), and run `git checkout -B <branch>` in the worktree.
- Curate `external_facts`: one entry `{kind: provider|model|env_var|api_surface, value, source: issue|grounded}` per externally-observable claim in scope. Internal code symbols (e.g. `CachedModel.context_window`) are not external facts.

## Gates

Exit codes per `SKILL.md` (hwo). `fallback: true` means at least one model request gave no usable answer; `error` says why.

| Command | Exit 0 | Exit 1 |
|---------|--------|--------|
| `hwo gate tier` (Constraint 2) | `confirm`/`demote`/`escalate` (all exit 0): follow the printed tier and continue; on `escalate`, record a `decisions` entry. Never re-spawn the gate | |
| `hwo gate premise` | `proceed`: continue; a printed `verdict: diverges` requires Rule 7's "Deviation from issue" section | `stop` (precondition unmet): end the run without a question and keep the session with `relay_ready` left `false`: write the unmet precondition as `next_step` in `00-progress.json` and report it; `hwo session resume <SESSION_ID>` picks it up later. `close` (nothing left to deliver): end the run and report the evidence, with the remaining phases `skipped` and `next_step` `COMPLETE` in `00-progress.json`; do not close the issue. `recheck` (undecided, or no model): re-spawn SCOUT once with one added instruction, settle whether work is left, then rerun the gate; a second `recheck` = STOP and ASK |
| `hwo gate plan` | `proceed` | `rework`: ground each `offending_facts` entry (issue text, scout handoff, or a grounded lookup), rewrite `02-plan.json` in place, rerun |
| `hwo gate visual` | `pass` | `defect`: write the `flagged` pages into `retry_instructions`, re-spawn BUILD once per Retry Policy, rerun. `recheck` (a page got no answer from the model): rerun the gate once; a second `recheck` = STOP and ASK |

The premise gate calls Clef only for a `falsified` scout that is not `blocked`.
