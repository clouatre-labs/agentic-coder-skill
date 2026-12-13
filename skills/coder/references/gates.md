# Gates and plan schema (medium and complex tiers)

Loaded from `SKILL.md`. Constants are normative in `premise-gate.schema.json` (`x-gate-rules`), resolved from the skill's real directory as `$(git -C "$(realpath "$(dirname "$SKILL_PATH")")" rev-parse --show-toplevel)/agents-shared/premise-gate.schema.json`; every gate logs to the same jsonl as SKILL.md Constraint #10 (`${CODER_LOG_DIR:-$HOME/.local/state/var/coder-log}/$(hostname -s).jsonl`) and never blocks on logging failures. The log line is mandatory on fallback too. Every judge call is a `{state, questions}` envelope: `questions` is a map of question-name to spec objects, never an array; an envelope validation failure is a mechanical retry with the shape fixed. Questions are asked predicate-positive per `x-gate-rules.polarity`.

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
  "complexity": "simple|medium|complex",
  "line_budget": {"total_max": 500, "test_ratio_max": 1.5},
  "commit_message": "type(scope): subject (max 100 chars, derived from issue and scout/guard handoffs)",
  "recommended_approach": "Which approach, with reasoning from both scout and guard"
}
```

The simple tier writes a minimal plan with `session_id`, `worktree`, `branch`, `overview` only.

**Field rules:**
- Read both research handoffs; identify specific files and line ranges (use handoff ranges; if absent, write `"line_range": "see-scout"`). Write `files[].path` relative to `<WORKTREE>` (never absolute or worktree-prefixed) -- BUILD resolves it against the literal `Worktree:` path (`<WORKTREE>/<path>`) when calling native file edit/write tools. Map out implementation steps (5-10) and risks/edge cases.
- Strip rationale from `implementation_constraints` -- imperative verb + target only; move risk items phrased as requirements (must/must not) into it and remove them from `risks`.
- Consolidate test behaviors: merge PLAN behaviors and `guard_test_gaps` into `test_behaviors[]` ({function, predicate, tag}); dedup by triple; drop triples already in `existing_coverage` and library primitive gaps; `existing_coverage` lists actual test names from scout's findings, or `["none found"]` -- never empty.
- Set `commit_message` first, then set `branch` per the Branch derivation rule (it needs `commit_message`), and run `git checkout -B <branch>` in the worktree.
- Curate `external_facts`: one entry `{kind: provider|model|env_var|api_surface, value, source: issue|grounded}` per externally-observable claim in scope; `source: issue` only when `value` appears verbatim in the issue text, otherwise `source: grounded` (SCOUT-grounded). Internal code symbols (e.g. `CachedModel.context_window`) are not external facts.

## Premise gate (RESEARCH, after SCOUT and, when run, GUARD)

Applies at every tier that runs SCOUT; medium runs it without GUARD (treat `issue_risk` as none found). Propose the verdict inline from the recorded fields, then validate via one judge call:

```json
{"state": {"outcome": "...", "evidence": "...", "consumer": "...", "preconditions": "...", "issue_ask": "...", "issue_risk": "..."}, "questions": {"premise_consistent": {"type": "noul", "instructions": "Is the issue's premise consistent with this evidence?"}, "verdict": {"type": "choice", "instructions": "Which direction does the evidence support?", "criteria": {"proceed": "premise sound", "proceed_with_deviation": "a materially better mechanism or outcome exists"}}}}
```

Mapping: `proceed`→`sound`, `proceed_with_deviation`→`diverges`. **Stop rules** (decided by the noul arm only; the choice arm never decides stops):

- scout `falsified`/`blocked` + noul <= 0.3 → STOP before PLAN with evidence and proposed restatement; noul > 0.3 → soften to `diverges` (proceed, mandatory "Deviation from issue" section in the PR body).
- scout `sound` → proceed regardless of noul; the judge never creates a stop. noul <= 0.3 on scout-`sound` → surface scout-judge disagreement at the presentation step.

**Fallback:** never fatal -- judge unavailable, API failure, or `{fallback: true}` envelope → scout's verdict stands, log `fallback: true`. **Log:** append `{stage: "premise", verdict, proposed_verdict, consistent, fallback, gate_decision}` (`gate_decision`: stop|soften|proceed). **Verify:** `grep -c '"stage":"premise"'` must exceed the pre-run count, else the step was skipped -- go back and run it.

## Plan-completeness gate (PLAN, after `jq empty`, before BUILD)

1. **Propose (no LLM call, pure `jq`):** a fact passes iff `value` is non-empty AND (`source == "grounded"` OR (`source == "issue"` AND `value` appears verbatim in the issue text)); any failing or malformed fact → proposal `incomplete` with the offending fact list; absent/empty array or all facts passing → `complete`.
2. **One judge call validates:**

    ```json
    {"state": {"issue_text": "...", "external_facts": [{"kind": "provider", "value": "...", "source": "issue"}], "mechanical_proposal": "complete|incomplete"}, "questions": {"facts_traceable": {"type": "noul", "instructions": "<x-gate-rules.plan_completeness.question>"}, "completeness": {"type": "choice", "instructions": "Which way does the evidence go?", "criteria": {"complete": "every fact passes the fact_rule", "incomplete": "at least one fact fails"}}}}
    ```

3. **Stop rules:** mechanical `complete` → proceed regardless of the judge answer (the judge never creates a stop; noul <= 0.3 there is surfaced as judge-mechanical disagreement at presentation). Mechanical `incomplete` + judge `complete` → soften to proceed, disagreement surfaced. Mechanical `incomplete` + judge `incomplete` → `gate_decision: rework`.
4. **On rework:** rewrite `02-plan.json` in place (ground the offending facts first: issue text, scout handoff, or a grounded lookup), then re-run this gate. BUILD never spawns while `gate_decision` is `rework`.
5. **Fallback (never fatal):** judge unavailable, API failure, or `{fallback: true}` envelope → the mechanical proposal stands, log `fallback: true`. **Log:** append `{stage: "plan_completeness", proposal, field_list, judge_answer, noul, fallback, gate_decision}`; verify with `grep -c '"stage":"plan_completeness"'` exceeding the pre-run count, else go back and run it.
6. **Undeclared-facts advisory (deterministic, warning-level, proceed-always; constants normative in `x-gate-rules.plan_completeness`):** when `external_facts` is absent/empty, scan `overview`, `steps[]`, `recommended_approach` (case-insensitive, word-boundary) for the compound `trigger_patterns`; bare polysemous words are deliberately excluded. A hit never changes the proposal or `gate_decision`: add `undeclared_facts_warning: true` + `trigger_hits` to the telemetry record, and the PR body MUST carry an "External facts" section stating the plan's external claims or their absence (verified at the existing PR-body checkpoints, same mechanism as "Deviation from issue"). The advisory forces declaration only, not verification -- truth of declared facts stays with CHECK's citation gate.

## Visual gate (BUILD completion, when `visual[]` is non-empty; requires decisions-judge-mcp >= 1.8.0)

One batched judge call with the `images` map (`{"<name>": "<HANDOFF>/shot-<name>.png"}` per listed page) and one `noul` question per image (`"Does the rendering in `<name>` show a layout defect: misalignment, overlap, missing styles, or broken rendering?"`).

- `noul` >= 0.5 on any image = defect: write the flagged page into `retry_instructions`, re-spawn BUILD once per the Retry Policy, re-run the gate.
- All < 0.5: proceed.
- Fallback envelope or judge unavailable: record `visual_gate: skipped-fallback` in `00-progress.json` decisions, note the skip in the PR body, and proceed (never block).
- Log `{stage: "visual", verdict, noul_max, fallback, gate_decision}` to the classify jsonl.

## Citation gate (CHECK)

Run by CHECK; the orchestrator only reads its log line. CHECK appends `{stage: "citation", verdict, fallback, disagreements}` to the classify jsonl (constants: `x-gate-rules.citation_gate`; fallback: mechanical verdict stands, log line mandatory on fallback too) and fails any provider/model/env-var claim that does not trace to the issue text or a grounded lookup.
