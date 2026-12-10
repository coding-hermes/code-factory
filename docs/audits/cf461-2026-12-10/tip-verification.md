# CF-461 — closure-evidence verification at published tip 0215801 (2026-12-10)

Addendum to `docs/audits/cf461-evidence-partition-2026-12-07.md`. The 2026-12-07
partition's board rebinds are NOW on `origin/main`; that artifact's "after" counts were
measured before the rebind commit was published. This pass re-runs all three instruments
at the published tip and verifies every acceptance conjunct of CF-461 (chapter III.M4.S1).

Run context: see `RUN-CONTEXT.txt` beside this file (transcript paths are elided to the
repo `~` convention for the selftest §61 publish-path gate; instruments ran at the
recorded absolute paths). Executed by the code-factory-foreman
lane (tick code-factory-foreman-2026-12-10-22-07-35) as a foreman-direct verification:
worker dispatch was unavailable this tick (gateway session store contention, CF-561 —
one-shot spawn answered `storage_unavailable` for both the mandated seat and a
cross-provider probe).

## Tip and denominators (both stores, named)

- Measured tip: `021580149e8417b6d749e3a9f441a4a7ea0c8e77` (`origin/main`, parity 0/0).
- Board population: 681 rows, 342 complete, 0 ignored lines (partition instrument header).
- Board events: `events.jsonl` (committed store; the 2026-12-07 rebind audit events are in it).
- GitReins history, worktree store: `.gitreins/history` in this worktree — 5 run dirs.
- GitReins history, canonical store: `~/code-factory/.gitreins/history` — 555 run-directory
  entries by the checker's count, 551 of which contain a `verdict.json` (the partition's
  scanner counts only verdict-bearing dirs). Both values named so the 4-directory gap is
  not read as a regression. A fresh clone sees only the committed board and events, so its
  derived finding count is larger by construction (CF-475 population rule).

## Instrument outputs (counts; full transcripts beside this file)

| instrument | transcript | result |
|---|---|---|
| `scripts/board_evidence_check.py` | `board-evidence-check-tip.txt` | checked 342 complete rows, 67 unresolved; allowlist dated 2026-11-25 accepted 63 of 67 findings; new = CF-422, CF-460, CF-547, CF-584; cleared = 5; expected_unresolved=63 |
| `docs/audits/cf461-evidence-partition.py` (canonical history root) | `cf461-partition-tip.txt` | resolvable=275 artifact_lost=5 never_judged=60 zero_evidence=2; findings=65 |
| `docs/audits/cf181-verdict-binding-sweep.py . .coding-hermes/board/tasks.jsonl origin/main` | `cf181-sweep-tip.txt` | complete_rows=342, unresolvable_pointers=103, non_verdict_records=1, malformed_evidence_entries=7, orphan_count=0, status=UNRESOLVED |

Drift vs the 2026-12-07 after-state, explained:

- complete rows 337 → 342: five new rows closed since 12-07; all five resolve, so
  unresolved stayed 67 and the checker's new-findings list is unchanged.
- partition resolvable 270 → 275 (+5): the five rebind rows (CF-007, CF-049, CF-401,
  CF-402, CF-404) plus P5G-10's corrected pointer now resolve from the published board;
  the +5 delta is exactly the CF-401/CF-402/CF-404/CF-007/P5G-10 rebind set. artifact-lost,
  never-judged, zero-evidence, and findings=65 are unchanged.
- sweep unresolvable_pointers 102 → 103 (+1): CF-585 (closed 2026-12-10, verdict dir
  `2026-12-10/3bd9297f`) cites an artifact that lives only in the untracked store — the
  known structural class, not a regression. orphan_count=0 is unchanged, which is the
  sweep's binding question.

## Rebind verification (acceptance conjunct 3)

Every rebind row is absent from the checker's findings (i.e. resolves) at this tip, and its
bound verdict was re-read from the canonical store:

| row | run | verdict passed | graded commit |
|---|---|---|---|
| CF-007 | 74cbc641 | true | 87b74b72… |
| CF-049 | b4804403 (already carried on the row; 12-07 added the audit event only) | verdict dir present | 318aeb8c… (per 12-07 table) |
| CF-401 | c78d1397 | true | 2bdcef9a… |
| CF-402 | 7266c435 | true | 9bd994be… |
| CF-404 | 3bf4b96a | true | cd431e52… |
| P5G-10 | ec7000d0 | true (task_id P5G-10-MERITS-20261128T2, verdict title names P5G-10) | 50fecb16… (exact) |

## Classification of every unresolved id (acceptance conjuncts 2 and 4)

The partition classifies all 342 complete rows with printed per-class counts; the
checker's 67 findings = 65 partition findings + 2 zero-evidence. No id is unclassified.

- never-judged (60): re-judge at own commit — CF-008, CF-011, CF-012, CF-013, CF-034,
  CF-037, CF-038, CF-041, CF-051, CF-064, CF-082, CF-089, CF-090, CF-092, CF-096, CF-097,
  CF-114, CF-115, CF-127, CF-128, CF-141, CF-150, CF-153, CF-157, CF-167, CF-170, CF-182,
  CF-192, CF-197, CF-198, CF-219, CF-230, CF-244, CF-257, CF-259, CF-270, CF-275, CF-277,
  CF-280, CF-291, CF-303, CF-307, CF-320, CF-323, CF-354, CF-370, CF-378, CF-379, CF-382,
  CF-433, CF-460, CF-470, CF-504, CF-517, CF-547, P5G-16, PERF-012, PERF-014,
  QA-CODE-FACTORY-2 (59 ids) — plus CF-245, which carries no `commit_hash` and is
  dispositioned reopen. The id set is identical to the 2026-12-07 disposition list.
- artifact-lost (5): CF-050, CF-226, CF-411, CF-422 — candidate verdicts exist but are
  `passed=false` (CF-422's is doctrine-excluded from the class), so the owning action is
  re-judge at own commit; PERF-018 — its newest evidence entry already resolves and the
  stale pointer stays unresolved by the row's own doctrine; no rebind.
- zero-evidence (2): CF-163 — accepted as an externally-pushed closure by the
  2026-11-25 allowlist (resolves only from the allowlist); CF-584 — new finding, class
  owned by CF-513. Both named so no complete row is unaccounted for.
- allowlist: the 63 accepted findings resolve from the dated 2026-11-25 allowlist per its
  recorded reasons; 68 accepted ids on file.

Terminal `unresolved == 0` is NOT reached — that arm requires re-judging 60+ rows, which
is out of this row's scope. The alternative acceptance arm holds: every remaining id is
named with its owning disposition artifact (`docs/audits/cf461-evidence-partition-2026-12-07.md`
disposition tables + this addendum's reproduction of the same classification at the new tip).

## Acceptance verdict lines (board row CF-461, chapter III.M4.S1)

1. Both instruments print their denominators explicitly, tracked-vs-local history named — **HOLD** (transcript footers name both store paths and counts; partition header names board rows/complete/ignored).
2. Every unresolved id classified, printed per-class counts, none unclassified — **HOLD** (275/5/60/2; 342 = 275+5+60+2).
3. Every rebind row's bound verdict passes and names the row's own commit — **HOLD** (table above; graded commits match the 2026-12-07 table).
4. Terminal unresolved == 0 OR every remaining id named with its owning disposition artifact — **HOLD via the second arm** (dispositions above; re-judge campaign is follow-up work, not this row's scope).
5. Both terminal transcripts and the classified id list preserved in the repo — **HOLD** (the three `.txt` transcripts and this file are committed in `docs/audits/cf461-2026-12-10/`).
6. Chapter III.M4.S1 named — **HOLD** (this section).

## What this pass does NOT do

- No board write of any kind; no row status changed; no re-judge run.
- The re-judge campaign for the 60 never-judged and 4 re-judge-artifact rows remains
  follow-up work; this row's acceptance is the partition + disposition + rebind verification,
  which is complete.
