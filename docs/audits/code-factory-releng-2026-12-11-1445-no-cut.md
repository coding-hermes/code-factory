# code-factory — releng tick 2026-12-11T14:45Z — NO CUT, gates re-measured at b75b285b

- Lane: `code-factory-releng`, scheduler tick `code-factory-releng-2026-12-11-14-45-58`.
  `WAVE_BUDGET` was 2; zero workers were dispatched — this is a serial verification tick and no
  dispatchable row was picked.
- Target: `coding-hermes/code-factory`. Release remote `origin` =
  `git@github.com:coding-hermes/code-factory.git`; `gh` and `worker` are aliases of the same forge
  repository (asserted, three aliases, one identity), default branch `main`.
- Candidate measured this fire: `b75b285b76e12c41389e76efc7188c26ecb6d1b4` (`origin/main` tip;
  `git fetch origin main` exit 0; re-read at the end of the pass). The pass opened at
  `34249cb5795691248b4c0ce1adb430a6af5c834c` and the tip advanced once, board-only, during it;
  both tips were graded green and the product delta is empty on both (all gates below
  re-measured at the final tip).
- Prior candidate: `8576458c79449c07ff2a4aa5f7ceef5ac42453b3` (tick `…-14-13-14`, run
  `48798070478`). Prior certified before that: `258ceb89f8067fb1787feef372eb56adb65758f0`
  (tick `…-13-39-54`, run `48792204143`).
- Decision: **NO CUT**. Nothing was tagged, published, version-stamped or changelogged. The two
  open gates are structural and no CI colour lifts them: the repository has no release contract
  (`CF-161`, pending) and no owner statement naming version and baseline (`CF-452`, pending,
  `deferred=true`, `defer_review_by` 2026-12-14). First publication on a channel that has never
  carried a Release object is decided by the forge channel, and a lane template is not
  authorization.

## Delta since the prior candidate

`git diff --name-only 8576458c b75b285b` → exit 0, exactly one path:

```
.coding-hermes/board/tasks.jsonl
```

`git diff --name-only 8576458c b75b285b -- . ':!docs/audits' ':!.coding-hermes'` → exit 0, **empty
output**: the product tree is byte-identical to the prior candidate under the named exclusions
(`.coding-hermes` board and events, `docs/audits` evidence artifacts). Two commits moved the tip,
`34249cb5` and `b75b285b`, both "ops: annotate CF-565 scheduled probe evidence" — board
annotations only, one line each.

This is therefore a zero-product-delta fire with **fresh hosted CI at the moved tip**, not a
carried CI reading: no earlier releng pass graded `34249cb5` or `b75b285b` (siblings at 14:13 and
14:23 both measured `8576458c`).

The lane checkout opened one bookkeeping commit behind the fetched tip (`git rev-list --left-right
--count origin/main...HEAD` → `1 0`); the carrier was rebased onto the final tip before push, so the
tree this artifact lands on equals the measured candidate. That lag was checkout state, not
divergence: the lane branch carried no commit the remote lacked. Every measurement below was taken
in a detached worktree at the candidate, not in the lagging checkout.

## Gates at b75b285b

| gate | state | evidence |
| --- | --- | --- |
| hosted CI at candidate | PASS | run `48808905823` (event push, `completed/success`, created 2026-12-11T15:02:09Z, `headSha` = `b75b285b…`); job `selftest` `150066694605` success with 8/8 steps success; job `secrets` `150066693900` success with 5/5 steps success (the workflow's dedicated scanner job) |
| hosted CI, intermediate tip | PASS | the tip this pass opened at, `34249cb5`, was graded first and green: run `48803052432`, `selftest` job `150045964927` 8/8 steps, `secrets` job `150045965284` 5/5 steps |
| suite actually executed | PASS | job log `gh api repos/coding-hermes/code-factory/actions/jobs/150066694605/logs` (162,390 bytes, 1,562 lines) ends `SELFTEST: PASS` / `EXIT=0` at 2026-12-11T15:05:18Z; the same marker was read on the `34249cb5` log (`150045964927`, 14:34:16Z). SKIP lines present are section 64's `consumer-pin` (no scheduler checkout) and documented negative-control arms, not masked failures |
| local direct `bash tests/selftest.sh` | UNVERIFIED | refused twice by the harness lifecycle guard before execution: "the lifecycle guard could not scan this command or referenced script: the scan budget was exhausted (remote reads at depth 1) … a script the command executes must be scannable (a regular text file under 1 MiB)". Not wrapped, not copied, not section-extracted. Hosted CI is the authority for this SHA |
| full suite executed locally | PASS | the repo's own commit gate (GitReins tier 1, test mode full, scope staged index) ran the suite on this host against the tree this commit carries: `Tier 1: DEGRADED PASS (skips: lint=no staged files)`, secrets clean, `tests (full)` ✓, log ending `SELFTEST: PASS` / `EXIT=0` after 1,243 lines with section 81's negative controls (`CF-162 unreachable bus`, exit 1 by design) the only FAIL lines. `DEGRADED` is the lint arm skipping because the staged change is prose only — a skip, not a red. The run log sits under `.gitreins/logs/` (untracked at record time); the re-runnable receipt is `git commit` of this tree. This is a different entry point from the row above: the guard invoked the suite itself, so the direct invocation stays UNVERIFIED |
| formatter arm (the CF-591 finding class) | PASS | detached clean worktree checked out at the candidate: `ruff format --check .` → `132 files already formatted`, exit 0; `ruff check --select E4,E7,E9,F .` → `All checks passed!`, exit 0 |
| board parity | PASS | `python3 scripts/board_drift.py check --workdir . --ref origin/main --committed` in the detached worktree at the candidate → `RESULT: OK`: 685 vs 685 rows, 0 divergent ids, byte parity, `HEAD` ancestry of `origin/main` exit 0 |
| GitReins verdict at candidate | none | `git grep -l b75b285b76e12c41389e76efc7188c26ecb6d1b4 refs/gitreins/history` → exit 1, and the same search for `34249cb5795691248b4c0ce1adb430a6af5c834c` → exit 1, across 921 verdict files; positive control `git grep -l 68c29a05 refs/gitreins/history` → exit 0, hits `…/181a723b/verdict.json` and `…/7a5e0ec9/verdict.json`, so the search is live. A missing verdict is a gap, not a PASS |
| GitReins nearest binding | `68c29a05` | runs `181a723b` and `7a5e0ec9`, `passed=true`; ancestor of the candidate (verified in the prior fire and unchanged by a board-only delta) |
| dogfood | stale | `.coding-hermes/dogfood-log.md` last entry 2026-11-23 (delivery 13), 57,839 bytes — not a reading on this candidate |
| CI history, other commits | 2 failures, 3 cancelled, rest green | `gh run list --limit 20`: candidate `b75b285b` success, intermediate tip `34249cb5` success; `41c133b6` (07:29Z) and `37e8514d` (04:07Z) `selftest` job failures with the `secrets` job green; `0d05502a`, `5d5cebec`, `0b56fa69` cancelled. None of these is the candidate; `41c133b6` is the red main repaired by the 07-36 fire |

## Release channels

| channel | state | evidence |
| --- | --- | --- |
| remote tags | 0 refs | `git ls-remote --tags origin` → empty output, exit 0 |
| Release objects | 0 | `gh release list --repo coding-hermes/code-factory --limit 10 --json tagName,isLatest,isDraft,isPrerelease,publishedAt` → `[]`; `gh release view v0.1.0` → "release not found" |
| local tags | 2, unpublished | `safety-cf-main-strand-20261103`, `safety-code-factory-align-20261101` — recovery markers, absent from the remote |
| release tooling | none | no `VERSION`, `CHANGELOG.md`, `pyproject.toml`, `setup.py`, `package.json`, `Dockerfile`, `go.mod`, `Makefile`, `*.goreleaser*`, and no `scripts/*release*` (exit 1 on each probe). The testable surface is `tests/selftest.sh` |
| publish trigger | none | the only workflow, `.github/workflows/selftest.yml`, triggers on `push` to `main`, `pull_request` and `workflow_dispatch` — no tag trigger. If a cut were ever authorized, `gh release create` would be the only publisher, so a cut is not a race with a workflow |
| release contract | absent | `CF-161` pending: no version scheme, no changelog, no publish procedure |
| owner authorization | absent | `CF-452` pending, `deferred=true`, `defer_review_by=2026-12-14`; first publication needs an owner statement naming version plus baseline SHA |

### Census — proposal only, not authorization

Helper `conventional-commit-census.py` root `d948c168589802cb7c8ba191f4896ccbb2df3248` tip
`34249cb5795691248b4c0ce1adb430a6af5c834c`, `--no-merges` (merge treatment stated; merges
excluded; `git rev-list --count --no-merges root..tip` = 2,042; all-commits count 2,132).
It exits 0 with `sum_check=2042 (must equal 2042)`. The root itself is
`feat: code-factory node ladder, specs and board`, excluded from the range.

Categories: `docs` 436, `feat` 54, `fix` 225, `other_conventional` 970, `perf` 7, `style` 11,
`test` 30, `non_conventional` 87; `recognized_conventional` 985 (a subtotal, not a separate
bucket). Unrecognized-but-conventional types: `board` 834, `releng` 37, `handbook` 29, `dogfood`
23, `ops` 10, `sync` 8, `specs` 3, `close` 3. `breaking_subjects=0`, `breaking_footers=0`;
absence of markers is not proof of API compatibility. Helper `bump_rule=minor`.

Reconciliation against the 13-54 fire (2,040 at `258ceb89`): +2 commits, exactly `releng` 36→37
(`8576458c`) and `ops` 9→10 (`34249cb5`); `feat` 54, `fix` 225, `style` 11 unchanged. The counts
sum to the range total under one merge treatment.

## Public posture

| item | state | evidence |
| --- | --- | --- |
| visibility / licence | public, MIT, not archived, default `main` | `gh api repos/coding-hermes/code-factory --jq '{name,visibility,archived,default_branch,license:.license.spdx_id,pushed_at}'` |
| secret scanning / push protection | both `enabled` | `security_and_analysis` |
| non-provider patterns / validity checks | `disabled` / `disabled` | `security_and_analysis` |
| dependabot security updates | `disabled` | `security_and_analysis` |
| branch protection | absent — `CF-120` live (pending, P3) | `gh api …/branches/main/protection` → HTTP 404 "Branch not protected" |
| repository rulesets | none | `gh api …/rulesets` → `[]` |
| secret scan, candidate tree | clean | directory-mode scan by the pinned scanner binary (the CI secrets job's 8.30.1) over the detached worktree at the candidate: 7,123,527 bytes, 0 findings, exit 0 |
| secret scan, full history | clean | `gitleaks git --no-banner --redact --config .gitleaks.toml --log-opts="--all"` in the detached worktree at the candidate: 3,272 commits scanned, 144,781,341 bytes (144.78 MB), 0 leaks, exit 0 |
| secret scan, zero-byte guard | not hit | the history leg reports non-zero bytes scanned (144.78 MB), so the clean result is not a zero-byte artefact of ignore rules |
| private-address literals, candidate tree | none in product paths | `git grep -nIE '(^|[^0-9])(10\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}|192\.168\.[0-9]{1,3}\.[0-9]{1,3}|172\.(1[6-9]|2[0-9]|3[01])\.[0-9]{1,3}\.[0-9]{1,3})' -- . ':!docs/audits' ':!.coding-hermes'` → 0 hits, exit 0. Historical audit prose and board rows are excluded by name, not claimed clean |
| personal-data audit | UNVERIFIED | no dedicated pass this fire; not claimed clean |

## Known issues (required section if a release is ever cut)

The eleven open defects read unchanged at `b75b285b`, re-read from the fetched tree, not carried by
prose: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`,
P0/P1); `CF-080` (`pending`, P4); `CF-132` (`pending`, P1); `CF-110`, `CF-112` (`blocked`, P1).
Plus `CF-120` (no branch protection), `CF-161` (no release contract) and `CF-452` (no owner
authorization) as the cut gates themselves, and `CF-591` (the formatter arm is guard-only, so this
drift class stays invisible to CI until it is judged). Any future notes file must carry this list
under `## Known issues`, and a cut is not authorized until that section is an acceptance criterion
of the authorizing row.

## What was not mutated

No tag, no Release object, no version stamp, no changelog, no board row, no product code. The two
local safety tags were left unpublished. This artifact is the only tree change of the tick.

## Carrier and open handoff

This commit is the in-repo carrier; its own hosted run is reported in the tick delivery separately
from candidate CI. Still open and not claimed done: `CF-161` (release contract), `CF-452` (owner
statement, deferred to 2026-12-14), `CF-120` (branch protection), `CF-591` (needs a judge).
