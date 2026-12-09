# CF-461 — closure-evidence partition at d116e8e9 (2026-12-07)

Instrument: `docs/audits/cf461-evidence-partition.py`. Gate resolver:
`scripts/board_evidence_check.py`. The partition intentionally reuses the resolver's own
evidence-shape and history-store rules, so the two instruments cannot drift. This artifact
grades the working board in this worktree (`~/worktrees/cf-lane/code-factory-sync`) plus
the canonical history store (`~/code-factory/.gitreins/history`); the board changes from
the 2026-12-07 rebind are **not on `origin/main` at measurement time**, so the CF-181
binding sweep is unchanged for that reason.

Transcripts saved beside this file under `docs/audits/cf461-2026-12-07/`:
`board-evidence-check-{before,after}.txt`, `cf461-partition-{before,after}.txt`,
`verdict-verification-{before,after}.txt`, and `cf181-verdict-binding-{before,after}.txt`.

## Denominators (both stores, named)

| surface | before | after |
|---|---|---|
| board rows (`tasks.jsonl`) | 678, 337 complete, 0 ignored lines | 678, 337 complete, 0 ignored lines |
| board events (`events.jsonl`) | 1217 lines | 1222 lines (+ one audit event per correction below) |
| GitReins history, worktree store | `~/worktrees/cf-lane/code-factory-sync/.gitreins/history`, 0 run dirs | same |
| GitReins history, canonical store | `~/code-factory/.gitreins/history`, 548 run dirs (544 with `verdict.json`) | same |

The checker counts 548 run-directory entries; the partition's own scanner counts only the
544 directories that contain a `verdict.json`. Both values are named so a later run does not
treat the 4-directory difference as a regression. The worktree store is empty; a fresh
clone therefore also reports the larger count, by construction.

## Rebind work (board writes)

`boardctl update` appends one evidence reference to a row's `detail.evidence[]`; it does
not erase history, so each rebind was accompanied by one `audit` event that names the
obsolete pointer(s) being superseded and the verdict run that resolves them. Status was
not changed on any row.

| row | superseded pointer(s) | resolving verdict run | verdict `task_id` | passed | commit relation against the row's `commit_hash` | board action |
|---|---|---|---|---|---|---|
| CF-007 | `222a8b0` | `74cbc641` | CF-007 | true | row `4173df21` is an ancestor of graded `87b74b72668e678e750e583ee81ed3127264a64b` | rebind + audit event |
| CF-049 | `code-factory-releng-2026-11-03-11-39-44`, `…-reverify` | `b4804403` (already carried on the row) | CF-049 | true | exact graded `318aeb8c860c8e78bfcb8a334d6cefbd26b253ad` | audit event only; no duplicate row entry |
| CF-401 | `0f9484e7` | `c78d1397` | CF-401 | true | exact graded `2bdcef9abc38bab3bf0a400e779358eeb0e4ec76` | rebind + audit event |
| CF-402 | `2cecc44e` | `7266c435` | CF-402 | true | exact graded `9bd994be7947f452a56de45b02395f6172f06a29` | rebind + audit event |
| CF-404 | `907d6d89` | `3bf4b96a` | CF-404 | true | exact graded `cd431e520867c6e00cf29a94c44a9a22eed048f5` | rebind + audit event |
| P5G-10 | `2026-11-28/ec7000d0` (dated path was recorded where a bare run id is expected), superseded old `2de7f84b` | `ec7000d0` | `P5G-10-MERITS-20261128T2` (variant task id; verdict title names P5G-10) | true | exact graded `50fecb1670838525c5e71e7f07cce542ffc6abc1` | rebind + audit event |

The CF-007 correction also resolves CF-052's pointer to `222a8b0`; the event discloses
that stale citation while the row itself was not touched. Readback confirmed all four
rebind rows and the event ids (1218–1223).

## Instrument counts (before → after)

| instrument | before | after |
|---|---|---|
| `board_evidence_check.py` | checked 337 complete rows, 74 unresolved; allowlist 2026-11-25 accepted 68 of 74; new findings CF-049, CF-422, CF-460, CF-547, CF-584, P5G-10 | checked 337 complete rows, 67 unresolved; allowlist accepted 63; new CF-422, CF-460, CF-547, CF-584; cleared 5 |
| partition instrument | 263 resolvable, 11 artifact-lost, 61 never-judged, 2 zero-evidence; findings=72 | 270 resolvable, 5 artifact-lost, 60 never-judged, 2 zero-evidence; findings=65 |

The before/after delta is 7 rows: CF-007, CF-049, CF-401, CF-402, CF-404, CF-052 (via the
CF-007 stale-pointer disclosure event), and P5G-10. No row status was changed.

## Class counts (after partition, all 337 complete rows accounted for)

| class | count | meaning |
|---|---|---|
| resolvable | 270 | evidence resolves in the committed event log or a named history store |
| artifact-lost | 5 | a verdict exists for the row id/route but the row pointer still needs a PASS verdict |
| never-judged | 60 | no verdict artifact for the row id exists in either store |
| zero-evidence | 2 | no pointer at all; CF-513 owns the class, listed here for completeness |
| total | 337 | matches `complete` rows |

## Artifact-lost rows not rebound, with action

| row | cited pointer | candidate evidence | reason not rebound | action |
|---|---|---|---|---|
| CF-050 | `72863b1f` | `2026-11-11/82869669`, `passed=false`, exact `1d65602b…` | no `passed=true` verdict | re-judge at own commit |
| CF-226 | `d87850d4` | `2026-11-09/f92f631f` exact `b8fb9920…`, `passed=false` (two other candidates also false) | no `passed=true` verdict | re-judge at own commit |
| CF-411 | `602295a9` | `2026-11-10/5673492b`, `passed=false`, exact `f81e1201…` | no `passed=true` verdict | re-judge at own commit |
| CF-422 | dict bundle: commit `2c98a6c578…`, artifact `.gitreins/history/2026-11-12/19049a4f/commit.patch` | candidate `2026-11-12/9ea17d13`, `passed=false`, graded `251a4cf6…`, row commit is ancestor | dict evidence accepted by the checker, but neither pointer resolves from this worktree: the commit names no run dir or event, the artifact exists only in the canonical history store, and the separate CF-422-named verdict is `passed=false`. Not an instrument defect; do not treat as artifact-lost by doctrine | re-judge at own commit |
| PERF-018 | `code-factory-perf-2026-11-17-02-40-53` | `2026-11-17/24b65cde`, `passed=true`, exact `e24d2e97…` | excluded by the row's doctrine: the newest evidence entry already resolves; the remaining stale pointer stays unresolved by instrument contract | no rebind; already-owned evidence stands |

## Never-judged rows, dispositions

No re-judges were run in this row. The owning action is listed per row:

- re-judge at own commit: CF-008, CF-011, CF-012, CF-013, CF-034, CF-037, CF-038, CF-041,
  CF-051, CF-064, CF-082, CF-089, CF-090, CF-092, CF-096, CF-097, CF-114, CF-115, CF-127,
  CF-128, CF-141, CF-150, CF-153, CF-157, CF-167, CF-170, CF-182, CF-192, CF-197, CF-198,
  CF-219, CF-230, CF-244, CF-257, CF-259, CF-270, CF-275, CF-277, CF-280, CF-291, CF-303,
  CF-307, CF-320, CF-323, CF-354, CF-370, CF-378, CF-379, CF-382, CF-433, CF-460, CF-470,
  CF-504, CF-517, CF-547, P5G-16, PERF-012, PERF-014, QA-CODE-FACTORY-2.
- reopen (the row carries no `commit_hash` to re-judge): CF-245.

## Zero-evidence rows (CF-513's class)

- CF-163 — no pointer at all; accepted as an externally-pushed closure by the 2026-11-25
  allowlist, so it resolves only from the allowlist and cannot ever resolve from a run store.
- CF-584 — no pointer at all; a new finding, not inherited from the allowlist. Not repaired
  here because CF-513 owns the class.

Both are named so no complete row is unaccounted for; they are not counted in the
partition's `resolvable/artifact-lost/never-judged` buckets.

## Supplementary CF-181 binding sweep

At `origin/main`, `docs/audits/cf181-verdict-binding-sweep.py` printed
`complete_rows=337`, `unresolvable_pointers=102`, `non_verdict_records=1`,
`malformed_evidence_entries=7`, `orphan_count=0`, `status=UNRESOLVED`. It did not raise a
Python exception on the seven dict-shaped rows at this tip; those rows are reported in its
`MALFORMED EVIDENCE ENTRIES` block instead. The instrument was not modified in this row
and is unchanged after the rebinds, because it reads `origin/main` rather than this
worktree.

## What this artifact does NOT do

- No row status was changed; every board write was a rebind/correction only.
- No never-judged row was re-judged.
- No board row outside the five above was touched.
- The test partition file remains green: `python3 -m unittest -v tests.test_cf461_evidence_partition` → 3 tests, OK.
