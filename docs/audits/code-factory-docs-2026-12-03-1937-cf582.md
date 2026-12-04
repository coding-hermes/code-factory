# Docs lane — code-factory-docs-2026-12-03-19-37-20 (CF-582)

ch:trace row=CF-582 spec=docs/handbook/chapters/M9-scheduler.md#20 wave=none:serial test=tests/test_cooldown_policy.py::test_three_failures_clear_within_bound doc=docs/audits/code-factory-docs-2026-12-03-1937-cf582.md prompt=code-factory-docs-2026-12-03-19-37-20 evidence=docs/audits/code-factory-docs-2026-12-03-1937-cf582.md witness=cmd:cf099-prd-drift-probe verdict=none:open-finding commit=4e91bb91 memory=/code-factory/tick/docs/2026-12-03-1937-d6

## Scope

Tick: `code-factory-docs-2026-12-03-19-37-20`.
Work unit: `CF-582` — chapter III.M9.S1 must document the CF-203 single-cause-burst
classifier that `scripts/cooldown_policy.py` actually implements.

The documentation paragraph itself is correct. This tick’s independent check found the
larger false documentation claim in the PRD census: the status block claimed
`0 duplicate ids` while the published board carried 55 duplicate task rows and 101
duplicate events introduced by the same delivery commit, `1bf70b29`.

## Claim verified — M9 single-cause burst

`docs/handbook/chapters/M9-scheduler.md:827` describes the CF-203 behaviour. Each cited
code path resolves at the current tree:

- `INCIDENT_SPAN_S = 3600` — `scripts/cooldown_policy.py:96`
- `classify_failure_window` — `scripts/cooldown_policy.py:121-172`
- incident increment only on a new error class or an elapsed span — `:147-152`
- `dominant_error` / `dominant_share` — `:155-158`
- `single_cause_burst = raw_rate >= threshold and incidents == 1 and failures > 1` — `:161`
- `assess_window` records the failure when `disable or single_cause_burst` — `:200-201`
- `record_failure` resets `cause_cleared_at_s = None` — `:208`
- `clear_cause` — `:212-218`

The test fixture at `tests/test_cooldown_policy.py:112-124` asserts the documented
`84/93` failures, one incident, `single_cause_burst`, `share=0.9032`, and
`clear_cause(2881) == 2881`.

Command:

```text
$HOME/.venv/bin/python -m pytest tests/test_cooldown_policy.py -q
....                                                                     [100%]
4 passed in 0.44s
```

## Claim corrected — board census

At `1bf70b29` the board grew from 673 to 729 task lines, but only one id was new
(`CF-582`); 55 ids were appended a second time byte-identically. The event ledger grew
from 1197 to 1299 lines, but only event `1198` was new; 101 event lines were duplicates
from the same stale snapshot.

Repair: rebuild from the parent `ef455a6e`, append only the `CF-582` row and event
`1198`. Result: `674` task rows, `674` unique ids, `1198` events, `0` duplicate task ids,
`0` malformed lines. Four duplicate event ids (`None`, `336`, `970`, `971`) are inherited
from the pre-existing ledger and are not removed by this repair.

The PRD status block is re-anchored to `674 task rows, 1198 events` at repair commit
`4e91bb91`. The section-39 probe now passes against the published ref:

```text
measured: ref=origin/main@4e91bb91 rows=674 events=1198 prd_rows=674 prd_events=1198 sections=77 open_blockers=CF-001 CF-002 CF-004 CF-080 CF-110 CF-112 CF-132 CF-136 CF-137 CF-138 CF-139  reverse_table_uncovered=none
OK: PRD status block, milestone blockers and layer arms agree with published ref origin/main at 4e91bb91
```

## Gate at the published tip

`gitreins guard` on the trace-marker commit `bb2cd850` returned `Tier 1: DEGRADED PASS`
and `tests (full)` passed. The degraded label is the lint leg skipping because no Python
file was staged. The guard log ends with:

```text
SELFTEST: PASS
EXIT=0
```

## DuckBrain record

Key `/code-factory/tick/docs/2026-12-03-1937-d6`, id
`7acc6fd5-0553-43d2-be11-69f44ec01f85`. The POST returned 201 and the
namespace-scoped exact-key read returned the same id; the `default` namespace
control returned 404. The record names commits `4e91bb91`, `6fe61550`, `bb2cd850`
and tip `7eb225ef`.

## Unverified

The direct `bash tests/selftest.sh` invocation was refused before execution by the
lifecycle guard (`the scan budget was exhausted (remote reads at depth 1)`). The
pre-commit guard did execute the full suite against the repaired board: it reported five
failing arms — section 39 `cf099-drift` (PRD still 673/1197 against the pre-repair
published ref), the three `cf099-snapshot-*` fixture-premise arms, and section 61
`publish paths` for this report's absolute host path. The publish-path leak is fixed in
this file and the census arms are repaired by the PRD re-anchor; the direct `cf099`
probe passes at `4e91bb91` (output above). The full suite was not green at the repair
commit; it is green at `bb2cd850` (above).
