# Pipeline Telemetry: September to October 2026

Measured results from two months of daily `coder` skill use on one maintainer's
machine: what the pipeline shipped, what it cost, and how its gates decided. Every
number comes from a committed aggregate that a script regenerates from local logs
(see [Data sources and privacy](#data-sources-and-privacy)).

## At a glance

*Table 1: Headline results.*

| Measure | Result |
|---|---|
| Formal coder runs | 185 sessions, with 768 delegate sessions |
| PRs merged | 236 of 249 queried (94.8%) |
| PR open to merge | median 16 min |
| Model cost per PR opened | $0.14 |
| Input tokens served from cache | 95.8% |
| Tier proposals confirmed by the judge | 88% |

## PR outcomes

PRs are the URLs printed by `gh pr create` in formal coder runs plus the `pr_url`
in each `04-validation.json`, queried read-only from GitHub for the maintainer's
personal organizations.

*Table 2: Outcomes of PRs opened by formal coder runs.*

| Metric | Value |
|---|---|
| PRs opened | 252 (249 queried; 3 in other organizations not queried) |
| Merged | 236 of 249 (94.8%); 13 closed without merge; 0 open |
| PR open to merge | median 0.27 h, p90 1.5 h |
| Merged PR size | median 3 files, +79/-9.5 lines; p90 11 files, +513/-75 lines |

## Cost

A formal coder run is a pi session that invoked the skill (read `SKILL.md`, or a
prompt naming the coder skill), spawned coder delegates or wrote coder handoffs,
and ran the skill's mandatory first step, tier classification. Its cost is the
orchestrator from the invocation onward plus every delegate it spawned, as
recorded by pi per message. Sessions that invoked the skill but skipped
classification (mostly research with a scout delegate, PR reviews and rebases,
merge follow-ups, and single-phase experiments) are excluded, with their PRs.

*Table 3: Cost of 185 formal coder runs and their 768 delegate sessions.*

| Metric | Value |
|---|---|
| Total cost | $35.28 (bounds: $12.98 delegates only, $35.72 whole sessions) |
| Per coder run | median $0.15, p90 $0.39 |
| Per PR opened | $0.14 (252 PRs) |
| Tokens processed | 0.94 billion; 95.8% of input tokens served from cache |
| Model | `zai/glm-5.3-flash` on 99.8% of assistant messages |
| Excluded | 62 informal sessions without tier classification (103 delegate sessions, $7.53, 73 PRs); 86 ad hoc delegate sessions spawned outside the skill ($1.36) |

![Strip plot of cost per formal coder run on a log scale: simple median $0.09 (n = 18), medium $0.15 (n = 81), complex $0.17 (n = 84)](../../figures/fig-session-cost.png)

*Figure 1: Cost per formal coder run by the highest tier it recorded, log
scale, with median bars; 2 runs whose judge result was not saved are omitted;
source
[`figures/fig-session-cost.py`](../../figures/fig-session-cost.py).*

Tier comes from the run's handoff files, else from the tier the orchestrator
wrote in its transcript.

## Gate outcomes

*Table 4: Decisions per gate. Premise and plan-completeness counts are log
lines; CHECK counts are `04-validation.json` files, by recorded `verdict`.*

| Gate | Outcomes | Total |
|---|---|---|
| Tier classification (judge) | 174 confirmed, 14 promoted, 10 demoted | 198 |
| Premise gate | 73 proceed, 3 soften, 2 stop | 78 |
| Plan completeness | 20 proceed | 20 |
| CHECK | 90 pass, 25 pass with notes, 11 fail, 9 request changes, 1 retry complete, 3 missing | 139 |

## Tier judge agreement

The orchestrator proposes a tier from repository facts with no LLM call, and one
`judge` call confirms, promotes, or demotes it. The judge confirmed 88% of the
proposals, and the changes ran in both directions. No change spans two tiers;
this follows from the design, since each judge answer moves the proposal at most
one step.

![Heatmap of proposed versus final tier: 30, 98, and 46 confirmed on the diagonal; 7 simple to medium, 5 medium to simple, 7 medium to complex, 5 complex to medium; no simple-complex changes](../../figures/fig-tier-agreement.png)

*Figure 2: Proposed tier (rows) against final tier after the judge (columns),
198 tier decisions; source
[`figures/fig-tier-agreement.py`](../../figures/fig-tier-agreement.py).*

## Judge confidence

When the judge changed a proposal, it reported lower confidence than when it
confirmed one: mean 0.474 against 0.699, with non-overlapping bootstrap 95%
CIs. The judge overrides the deterministic proposal mostly when it is less
certain.

![Strip plot of judge confidence: 171 confirmed decisions with mean 0.699, CI 0.666 to 0.731; 24 changed decisions with mean 0.474, CI 0.388 to 0.562](../../figures/fig-judge-confidence.png)

*Figure 3: The `confidence` value returned with each tier decision, confirmed
(n = 171) against changed (n = 24), with mean and bootstrap 95% CI (10,000
resamples, seed 42); source
[`figures/fig-judge-confidence.py`](../../figures/fig-judge-confidence.py).*

## Data sources and privacy

- **Gate telemetry:** the JSONL line the skill appends per gate decision to
  `${CODER_LOG_DIR:-$HOME/.local/state/var/coder-log}/<host>.jsonl` (SKILL.md
  Constraint #10), plus the CHECK verdicts in the session handoff directories
  still on disk. Aggregate: [`coder-log-aggregate.json`](coder-log-aggregate.json),
  built by [`scripts/coder-stats.sh`](../../scripts/coder-stats.sh).
- **pi session logs:** per-message cost and token usage for formal coder runs and
  their delegates, and the PRs those sessions opened. Aggregate:
  [`pi-coder-aggregate.json`](pi-coder-aggregate.json), built by
  [`scripts/pi-coder-stats.py`](../../scripts/pi-coder-stats.py).

Both aggregates hold counts, costs, percentiles, judge confidences, and model
names only: no session ids, paths, repository or owner names, hostnames, issue
text, or dates finer than the month.

## Scope and caveats

- One machine; the window spans several skill versions, and test or
  experimental sessions are not filtered out.
- Cost is pi's per-message cost from its configured per-token prices, not an
  invoice.
- The unit is a pi session: a relay successor starts a new session, and one
  session can run several issues in parallel streams, so cost per PR opened is
  the steadier unit.
- Formal runs are identified heuristically: skill invocation plus a recorded
  tier or a tier judge call.
- Merging is the maintainer's decision, not an independent quality measure;
  the 16 closed PRs were not reviewed individually (some may be superseded).
- 6 of 591 log lines are malformed and skipped; 2 tier decisions with a final
  tier off the simple/medium/complex ladder are excluded from Figure 2, and 3
  without a numeric confidence from Figure 3.
- Judge confidence is the model's own reported value, not a calibrated
  probability.
- CHECK counts cover only handoff directories not yet removed by manual GC.

## Regenerate

*Code Snippet 1: Rebuild both aggregates and all figures with the stats scripts
of commit `f051761`, which read the tiers these aggregates record; `--owners`
takes the GitHub owners whose PRs may be queried.*

```bash
git show f051761:scripts/coder-stats.sh | bash > docs/evidence/coder-log-aggregate.json
git show f051761:scripts/pi-coder-stats.py | uv run python - --owners <owner>[,<owner>] > docs/evidence/pi-coder-aggregate.json
uv run --with matplotlib python figures/fig-session-cost.py
uv run --with matplotlib python figures/fig-tier-agreement.py
uv run --with matplotlib python figures/fig-judge-confidence.py
```

For one annotated run end to end, see the
[case study: five issues in parallel](../examples/2026-09-five-parallel-issues.md).
