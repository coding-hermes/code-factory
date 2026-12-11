# code-factory — releng tick 2026-12-11T15:42Z — NO CUT, gates re-measured at c06bc21e

- Lane: `code-factory-releng`, scheduler tick `code-factory-releng-2026-12-11-15-42-38`.
  `WAVE_BUDGET` was 2; zero workers were dispatched — a serial verification tick with no
  dispatchable row picked.
- Target: `coding-hermes/code-factory`. Release remote `origin` =
  `git@github.com:coding-hermes/code-factory.git`; `gh` (`https://github.com/coding-hermes/code-factory.git`)
  and `worker` (`git@github.com:coding-hermes/code-factory.git`) are aliases of the same forge
  repository (three aliases, one identity), default branch `main`.
- Candidate measured this fire: `c06bc21ee89daadfc66c7b7ab37713dcf86fc51e` (`origin/main` tip;
  fetched twice — `git fetch --no-tags origin main` exit 0 at 15:42Z and again at 16:02Z after a
  sibling push rejected the first push attempt).
- The pass opened at `1e59a0a0520c4357ae8283cc0721708b23bd1666` and the remote advanced by three
  commits mid-pass; the product moved (`tests/selftest.sh`, `docs/handbook/chapters/VIII-5-tests.md`),
  so every gate below was re-measured in a fresh detached worktree at the final tip rather than
  carried.
- Prior candidate: `b75b285b76e12c41389e76efc7188c26ecb6d1b4` (tick `…-14-45-58`, run
  `48808905823`). Prior certified before that: `34249cb5795691248b4c0ce1adb430a6af5c834c`
  (run `48803052432`).
- Decision: **NO CUT**. Nothing was tagged, published, version-stamped or changelogged. The two
  open gates are structural and no CI colour lifts them: the repository has no release contract
  (`CF-161`, pending) and no owner statement naming version and baseline (`CF-452`, pending,
  `deferred=true`, `defer_review_by` 2026-12-14). First publication on a channel that has never
  carried a Release object is decided by the forge channel, and a lane template is not
  authorization.

## Delta since the prior candidate

`git diff --name-only b75b285b c06bc21e` → exit 0, four paths:

```
.coding-hermes/board/tasks.jsonl
docs/handbook/chapters/VIII-5-tests.md
docs/audits/code-factory-releng-2026-12-11-1445-no-cut.md
tests/selftest.sh
```

Commits: `1e59a0a0` (the 14-45 fire's own carrier), `e7e230a4` `test(selftest): grade the
tree-wide ruff formatter in section 51, both directions (CF-591)`, `52f28184` and `c06bc21e`
(board bookkeeping; `52f28184` is the linear-tip landing of the wave, `c06bc21e` an ops
annotation). This is therefore **not** a zero-product-delta carry: the test gate itself changed,
and the hosted selftest at the new tip exercises the new section 51 arm.

`git diff --name-only b75b285b c06bc21e -- . ':(exclude).coding-hermes' ':(exclude)docs/audits'`
→ `docs/handbook/chapters/VIII-5-tests.md`, `tests/selftest.sh` (the exclusions are the board and
the generated-handed evidence path named by the rolling row `CF-452`,
`detail.evidence[].artifacts`).

## Gates at c06bc21e

| gate | state | evidence |
| --- | --- | --- |
| hosted CI at candidate | PASS | run `48819858650` (event push, `completed/success`, created 2026-12-11T15:59:44Z, `headSha` = `c06bc21e…`); job `secrets` `150105657940` success with 5/5 steps success; job `selftest` `150105658427` success with 8/8 steps success |
| suite actually executed | PASS | selftest job log ends `SELFTEST: PASS` / `EXIT=0` at 2026-12-11T16:03:03Z, on the tree that carries the new section 51 formatter arm |
| superseded run | cancelled by design | run `48819287740` on `52f28184` is `cancelled` — the workflow's `concurrency` group cancels an in-flight run when the next push lands; the grading run for the final tip is `48819858650` |
| local direct `bash tests/selftest.sh` | UNVERIFIED | refused twice at the 15:42 checkout by the harness lifecycle guard before execution: "the lifecycle guard could not scan this command or referenced script: the scan budget was exhausted (remote reads at depth 1) … a script the command executes must be scannable (a regular text file under 1 MiB)". Not wrapped, not copied, not section-extracted, and not retried after the tip moved. Hosted CI is the authority for this SHA |
| local full suite | PASS — via the repo's own commit gate | the carrier commit was gated by GitReins tier 1 (`test mode: full`, `scope: staged index`), which runs `tests/selftest.sh` on this host against the tree the commit carries: `Tier 1: DEGRADED PASS (skips: lint=no staged files)` — secrets clean (the tier-1 secrets arm: pinned scanner binary plus the builtin cross-check), `tests (full)` ✓, guard log ending `SELFTEST: PASS`. `DEGRADED` is the lint arm skipping because the staged change is prose only, a skip and not a red. The log sits under `.gitreins/logs/` (untracked at record time); the re-runnable receipt is the commit that carries this file. This is a different entry point from the row above: the guard invoked the suite itself, so the direct invocation stays UNVERIFIED |
| formatter arm | PASS | detached clean worktree at the candidate: `ruff format --check .` → `132 files already formatted`, exit 0 |
| lint arm | PASS | same worktree: `ruff check .` → `All checks passed!`, exit 0 |
| board parity | PASS | `python3 scripts/board_drift.py check --workdir . --ref origin/main --committed` in the detached worktree at the candidate → `RESULT: OK`: 685 vs 685 rows, 0 divergent ids, byte parity, `tasks.jsonl` sha256 `646cc1415e4b7cfe9ae8bd9f0bcadcd04742e69d79e4197fd51d83999b499a35` on both sides, 1,254 events with identical ids, `HEAD` ancestry of `origin/main` exit 0 |
| posture-doc scan-scope gate | PASS | `python3 scripts/check_scan_scope.py .` in the worktree → `RESULT: OK`, 33 scoped claims. The first draft of THIS document failed that gate (section 34 in the commit gate's full suite) on two lines that named the scanner without a `--log-opts` command span; both lines were rewritten before the carrier commit |
| GitReins verdict at candidate | none | `git grep -l c06bc21ee89daadfc66c7b7ab37713dcf86fc51e refs/gitreins/history` → exit 1; the same search for `1e59a0a0…`, `b75b285b…`, `728d9360…` → exit 1. Positive control `git grep -l a6575daba87c… refs/gitreins/history` → exit 0, hits `…/eb4c809a/verdict.json` and `…/eb4c809a/commit.patch` in a 3,066-path store, so the search is live. A missing verdict is a gap, not a PASS |
| GitReins nearest binding | `68c29a05` | run `181a723b` (and `7a5e0ec9`), `passed=true`, `pass_class=judged`, `merge_recommendation=no_concerns_found`, `commit` field `68c29a0575c91d412e3c7ca72f6b02ddcb21432c`; ancestor of the candidate (`git merge-base --is-ancestor` exit 0) |
| dogfood | stale | `.coding-hermes/dogfood-log.md` last entry 2026-11-23 (delivery 13) — not a reading on this candidate |
| CI history, other commits | 1 failure, 3 cancelled, rest green | `gh run list --limit 20`: 16 success, 1 `failure` (`41c133b6`, 07:29Z — the red main repaired by the 07-36 fire, whose repair commit `728d9360` is green), 3 `cancelled` (`0d05502a`, `5d5cebec`, `0b56fa69`, plus `48819287740` superseded by the concurrency group) |

## Release channels

| channel | state | evidence |
| --- | --- | --- |
| remote tags | 0 refs | `git ls-remote --tags origin` → empty output, exit 0 |
| Release objects | 0 | `gh release list --repo coding-hermes/code-factory --limit 20` → empty output |
| local tags | 2, unpublished | `safety-cf-main-strand-20261103`, `safety-code-factory-align-20261101` — recovery markers, absent from the remote |
| release tooling | none | repo root holds `AGENTS.md LICENSE README.md config docs examples patches prompts scripts skills specs tests`; no `VERSION`, `CHANGELOG.md`, `pyproject.toml`, `setup.py`, `package.json`, `Dockerfile`, `go.mod`, `Makefile`, `*.goreleaser*`, and no `scripts/*release*`. The testable surface is `tests/selftest.sh` |
| publish trigger | none | the only workflow, `.github/workflows/selftest.yml`, triggers on `push` to `main`, `pull_request` and `workflow_dispatch` — no tag trigger. If a cut were ever authorized, `gh release create` would be the only publisher, so a cut is not a race with a workflow |
| release contract | absent | `CF-161` pending: no version scheme, no changelog, no publish procedure |
| owner authorization | absent | `CF-452` pending, `deferred=true`, `defer_review_by=2026-12-14`; first publication needs an owner statement naming version plus baseline SHA |

### Census — proposal only, not authorization

Helper `conventional-commit-census.py` (repo root, base `d948c168589802cb7c8ba191f4896ccbb2df3248`,
tip `c06bc21ee89daadfc66c7b7ab37713dcf86fc51e`; merges excluded by the helper). It exits 0 with
`sum_check=2047 (must equal 2047)`. The root itself is
`feat: code-factory node ladder, specs and board`, excluded from the range.

Categories: `chore` 221, `ci` 1, `docs` 436, `feat` 54, `fix` 225, `non_conventional` 87,
`other_conventional` 974, `perf` 7, `style` 11, `test` 31; `recognized_conventional` 986 (a
subtotal, not a separate bucket). Unrecognized-but-conventional types: `board` 835, `releng` 38,
`handbook` 29, `dogfood` 23, `ops` 12, `sync` 8, `specs` 3, `close` 3. `breaking_subjects=0`,
`breaking_footers=0`; absence of markers is not proof of API compatibility. Helper
`bump_rule=minor`. Proposed version if a contract ever authorizes one: **v0.1.0** — a proposal
only.

Reconciliation against the 14-45 fire (2,042 at `34249cb5`): +5 commits, exactly `ops` 10→12
(`b75b285b`, `c06bc21e`), `releng` 37→38 (`1e59a0a0`), `test` 30→31 (`e7e230a4`) and `board`
834→835 (`52f28184`); `feat` 54, `fix` 225 unchanged. The counts sum to the range total under one
merge treatment.

## Public posture

| item | state | evidence |
| --- | --- | --- |
| visibility / licence | public, MIT, not archived, default `main` | `gh api repos/coding-hermes/code-factory --jq '{full_name,visibility,private,default_branch,license:.license.spdx_id,archived}'`; `LICENSE` line 1 `MIT License` |
| secret scanning / push protection | both `enabled` | `security_and_analysis` |
| non-provider patterns / validity checks | `disabled` / `disabled` | `security_and_analysis` |
| dependabot security updates | `disabled` | `security_and_analysis` |
| open secret-scanning alerts | 0 | `gh api 'repos/coding-hermes/code-factory/secret-scanning/alerts?state=open' --jq length` → `0` |
| branch protection | absent — `CF-120` live (pending, P3) | `gh api …/branches/main/protection` → HTTP 404 "Branch not protected" |
| repository rulesets | none | `gh api …/rulesets --jq length` → `0` |
| retired `master` lineage | still retired — `CF-163` closed 2026-11-23 | anonymous probes: `https://raw.githubusercontent.com/coding-hermes/code-factory/master/.hermes/fleet.toml` → `404`, control `…/master/README.md` → `200`. `refs/heads/master` = `fc2968dd…` (ancestor of main) |
| published heads | 134 | `git ls-remote --heads origin \| wc -l` (129 at the 12-10 pass, 134 now: branch creation by siblings, not a product change) |
| secret scan, candidate tree | clean | directory-mode scan by the pinned scanner binary (the CI secrets job's 8.30.1) over the detached worktree at the candidate: 7,129,451 bytes, `no leaks found`, exit 0 |
| secret scan, full history | clean | `gitleaks git --no-banner --redact --config .gitleaks.toml --log-opts=--all .` in the same worktree: 3,279 commits, 144,845,377 bytes (144.85 MB), `no leaks found`, exit 0 |
| secret scan, zero-byte guard | not hit | the history leg reports non-zero bytes scanned (144.85 MB), so the clean result is not a zero-byte artefact of ignore rules |
| private-address literals, candidate tree | none in product paths | `git grep -nIE '(^\|[^0-9])(10\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\|192\.168\.[0-9]{1,3}\.[0-9]{1,3}\|172\.(1[6-9]\|2[0-9]\|3[01])\.[0-9]{1,3}\.[0-9]{1,3})' HEAD -- . ':(exclude)docs/audits' ':(exclude).coding-hermes'` → no matches, exit 1. Historical audit prose and board rows are excluded by name, not claimed clean |
| personal-data audit | UNVERIFIED | no dedicated pass this fire; not claimed clean |

## Known issues (required section if a release is ever cut)

Re-read from the fetched tree (not carried by prose): 685 board rows — `complete` 348,
`pending` 311, `in_progress` 21, `blocked` 5. Open P0 rows: `CF-001`, `CF-002`, `CF-004`,
`CF-005`, `CF-139`, `P5G-05`, `P5G-09`. Open P1 rows: `CF-003`, `CF-110`, `CF-112`, `CF-132`,
`CF-136`, `CF-137`, `CF-138`, `CF-204`, `CF-249`, `CF-251`, `CF-312`, `CF-314`, `CF-347`,
`CF-365`, `CF-403`, `CF-452`, `CF-455`, `CF-457`, `CF-458`, `CF-489`, `CF-561`, `P5G-35`.
Plus `CF-120` (no branch protection), `CF-161` (no release contract) and `CF-452` (no owner
authorization) as the cut gates themselves.

`CF-591` (the formatter arm was guard-only, so that drift class stayed invisible to CI) is still
`pending` on the board, but its fix landed at `e7e230a4`: section 51 now grades the tree-wide
ruff formatter in both directions and the hosted run at `c06bc21e` executes it. The row stays
open until it is judged; a cut is not authorized until this list is an acceptance criterion of
the authorizing row and ships under `## Known issues`.

## What was not mutated

No tag, no Release object, no version stamp, no changelog, no board row status, no board event,
no product code. The two local safety tags were left unpublished. This artifact is the only tree
change of the tick.

## Carrier and open handoff

This commit is the in-repo carrier; its own hosted run is reported in the tick delivery separately
from candidate CI. Still open and not claimed done: `CF-161` (release contract), `CF-452` (owner
statement, deferred to 2026-12-14), `CF-120` (branch protection), `CF-591` (fix landed, awaiting a
judge).
