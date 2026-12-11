# code-factory — releng tick 2026-12-11T07:36Z — NO CUT, and a red main repaired

- Lane: `code-factory-releng`, scheduler tick `code-factory-releng-2026-12-11-07-36-09`.
- Target: `coding-hermes/code-factory` — the release remote `origin` is
  `git@github.com:coding-hermes/code-factory.git`; `worker` and `gh` name the same repository.
- Candidate graded by CI: `728d9360dd8169dd940f6cd38aba2b4ed6b22a05` (hosted run `48739371760`, both jobs green).
- Decision: **NO CUT** — first publication has no repository release contract and no owner statement naming
  a version and baseline SHA. Nothing was tagged, published, or version-stamped.

## State of the tree

Hosted CI on the tip this tick inherited, `41c133b6`, was **red** — run `48736747157` (push, completed
2026-12-11T07:33:34Z) failed the `selftest` job with three section-39 arms:

| arm | failure |
| --- | --- |
| `cf099-drift` | `DRIFT: PRD milestone block does not name the tip it was re-measured at` |
| `cf099-drift-blocker-red` | `fixture premise lost: the insertion landed below the first status block` |
| `cf099-snapshot-green` | a matching PRD copy did not pass (the whole probe exited 1) |

Cause: `41c133b6` re-anchored the PRD census with the prose phrase "board re-measured at the close commit
that carries this block" and "the eleven open defects read unchanged:", dropping the two literal
`… at \`<sha>\`` anchors `docs/audits/cf099-prd-drift-probe.sh` reads (line 56 requires
`re-measured at \`[0-9a-f]{7,40}\``; the blocker fixture's sed insertion only lands in an
`at \`<sha>\`:` sentence). The census numbers themselves were right — 684 rows / 1253 events on both sides.

Repair, landed as `728d9360dd8169dd940f6cd38aba2b4ed6b22a05` (docs-only, one line changed):

- `bash docs/audits/cf099-prd-drift-probe.sh` →
  `OK: PRD status block, milestone blockers and layer arms agree with published ref origin/main at 41c133b6`
  (`measured: rows=684 events=1253 prd_rows=684 prd_events=1253 sections=79 reverse_table_uncovered=none`).
- The CF-099 blocker fixture (a private PRD copy naming the completed row `CF-099`) is refused with
  `DRIFT: milestone lists CF-099 as an open blocker, board says complete`.
- `python3 scripts/board_drift.py check --workdir . --ref origin/main` → `RESULT: OK` (byte parity on both
  board files; 684 rows, 1253 events, 1251 ids).
- Commit-time GitReins tier-1 guard: secrets clean, tests (full) `SELFTEST: PASS` `EXIT=0`, lint skipped
  (no staged files); push-time CF-563 census gate printed
  `PASS  CF-563 census gate at 728d9360… — PRD census = board`.
- Hosted run `48739371760` on `728d9360`: `secrets` job success, `selftest` job success, 07:48:27Z → 07:52:18Z.
  Main was red for 19 minutes (`41c133b6` pushed 07:29Z, repaired and green 07:52Z).

The recurrence class is already owned: `CF-563` (pending) and `CF-556` (in_progress) both describe board
commits landing without a matching PRD re-anchor. This fire's variant is narrower — the census matched and
the *anchors* were dropped — and is caught by hosted CI within minutes rather than at a cut. No new board
row was filed for it.

## Gates

| gate | state | evidence |
| --- | --- | --- |
| hosted CI at candidate | PASS | run `48739371760`, jobs `secrets` + `selftest`, both success |
| board parity | PASS | `scripts/board_drift.py check --ref origin/main` → `RESULT: OK` |
| CF-099 PRD drift probe | PASS | `OK: … agree with published ref origin/main at 41c133b6` |
| CF-563 pre-push census gate | PASS | printed at push of `728d9360` |
| local full suite, direct invocation | UNVERIFIED | `bash tests/selftest.sh` was refused by the harness lifecycle guard (scan budget); not re-run indirectly |
| local full suite, commit-hook run | carried, not certification | GitReins guard `SELFTEST: PASS` `EXIT=0` at `728d9360`; hosted CI is the authority |
| GitReins verdicts | nearest binding `68c29a05` | `.gitreins/history/2026-12-11/181a723b/verdict.json`: `commit 68c29a05…`, `passed=true`, `pass_class=judged`; no verdict names `41c133b6` or `728d9360` (search of `refs/gitreins/history`, 3060 paths) |
| dogfood | UNVERIFIED / stale | `.coding-hermes/dogfood-log.md` ends 2026-11-23 (delivery 13) |

## Release channels

| channel | state | evidence |
| --- | --- | --- |
| remote tags | 0 refs | `git ls-remote --tags origin` → empty, exit 0 |
| Release objects | 0 | `gh release list --limit 10 --json tagName,isLatest,isDraft,isPrerelease,publishedAt` → `[]` |
| local tags | 2, unpublished | `safety-cf-main-strand-20261103`, `safety-code-factory-align-20261101` — safety markers, not releases |
| release tooling | none | no `Makefile`, `VERSION`, `CHANGELOG`, `pyproject.toml`, `setup.py`, `package.json`, `Dockerfile`, `go.mod`, `*.goreleaser*`, and no release/publish helper under `scripts/` |
| release contract | absent | `CF-161` pending (no version scheme, no changelog, no publish procedure) |
| owner authorization | absent | `CF-452` pending (`defer_review_by` 2026-12-14): NO-GO on first publication, no statement naming a version with a baseline SHA |

Because this would be a **first publication**, the forge channel — not the tag counter — decides, and a
lane template is not authorization. Decision stays NO CUT.

### Proposed version — a proposal, not authorization

Whole-history census: no released tag exists, so the range is the full history (2035 non-merge commits,
root excluded, `--no-merges`): `feat` 55, `fix` 224, `board`/`chore`/`docs`/`releng`/handbook the remainder,
85 non-conventional subjects, 0 breaking subject markers and 0 line-anchored `BREAKING CHANGE` footers.
Absence of breaking markers is not proof of API compatibility. A `feat`-carrying first release would be
proposed as `v0.1.0`; the single command that would complete the cut once a contract and an owner statement
exist is `make release VERSION=v0.1.0` — which does not exist in this repository today, so no stamp was
prepared and no changelog section was written.

## Public posture

| item | state | evidence |
| --- | --- | --- |
| visibility / licence | public, MIT | `gh api repos/coding-hermes/code-factory` → `visibility=public`, `license=MIT`, `archived=false`, `default_branch=main` |
| secret scanning / push protection | enabled | `security_and_analysis` → both `enabled`; non-provider patterns and validity checks `disabled` |
| branch protection | absent — `CF-120` live | `branches/main/protection` → HTTP 404 "Branch not protected" |
| repository rulesets | none | `gh api …/rulesets` → `[]` |
| secret scan, working tree | clean | CI-equivalent `dir` scan with the repo config: 7.12 MB scanned, no leaks, exit 0 |
| secret scan, full history | clean | `gitleaks detect --no-banner --redact --config .gitleaks.toml --log-opts="--all"` → 3261 commits / 144.55 MB scanned, no leaks, exit 0 |
| internal-endpoint / personal-data audit | UNVERIFIED | not re-run this fire; the earlier pass (2026-12-11T01:32Z) also left it incomplete |

## What was not mutated

No tag, no Release object, no version stamp, no changelog, no board row and no board event — the board and
its census are byte-identical to `origin/main`. The commit this record rides changes this file only.

## Carrier

This artifact is the in-repo carrier; it rides a commit after `728d9360`, whose own hosted run is reported
in the tick delivery. The rolling release row `CF-452` was **not** extended this fire: its evidence array is
bound by judge run ids and the standing NO-GO is unchanged, so no board write was made rather than mint a
carrier that would move the census and the PRD block in the same commit. That is an open handoff, stated
here so it is not read as done.
