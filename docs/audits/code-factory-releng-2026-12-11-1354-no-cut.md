# code-factory — releng tick 2026-12-11T13:54Z — NO CUT, gates re-measured at 258ceb89

- Lane: `code-factory-releng`, scheduler tick `code-factory-releng-2026-12-11-13-39-54`.
- Target: `coding-hermes/code-factory`. Release remote `origin` =
  `git@github.com:coding-hermes/code-factory.git`; `gh` and `worker` name the same repository
  (three aliases, one forge identity).
- Candidate measured this fire: `258ceb89f8067fb1787feef372eb56adb65758f0` (`origin/main` tip at
  13:41Z; fetch exit 0; left-right `0 0`).
- Prior certified candidate: `976b189555e7a6334b7d795de4bb8aecacf46af8` (tick 09-48-17, run
  `48743941256`).
- Decision: **NO CUT**. Nothing was tagged, published, version-stamped or changelogged. The two
  open gates are the repository release contract (`CF-161`, pending) and an owner statement naming
  version and baseline (`CF-452`, pending, `deferred=true`, `defer_review_by` 2026-12-14). Green CI
  does not lift either.

## Delta since the prior candidate

`git diff --name-only 976b1895 258ceb89` → exit 0, exactly three paths, four commits
(`783bd3b0`, `be5837c2`, `b7c367d5`, `258ceb89`):

```
.coding-hermes/board/tasks.jsonl
docs/audits/code-factory-releng-2026-12-11-0956-no-cut.md
tests/test_p5g37_claim_vectors.py
```

The only product path is the test file, and the change is **formatter-only, proven
mechanically**: formatting the `976b1895` blob with the repo's own formatter produces bytes
identical to the `258ceb89` blob (`diff -u` → 0 lines; both sha256
`e56e43dcd3d53167ce5079545ca300d61f7f813b607b2ae756678ec344b695f8`). So the product tree is not
byte-identical to the prior candidate but is semantically identical — a claim the next pass can
re-run with that sha256 pair.

## Gates at 258ceb89

| gate | state | evidence |
| --- | --- | --- |
| hosted CI at candidate | PASS | run `48792204143` (push, `completed/success`), SHA `258ceb89…`: job `selftest` `150007942087` success with 8/8 steps success; job `secrets-scan` `150007941597` success with 5/5 steps success |
| suite actually executed | PASS | job log `gh api …/actions/jobs/150007942087/logs` ends `SELFTEST: PASS` / `EXIT=0`; the two `VERIFY: FAIL (1)` / `NODE INCOMPLETE (1)` blocks are section 81's documented negative control (`PASS CF-162 unreachable bus: named FAIL with 000, exit 1`) |
| suite SKIPs | 3 disclosed | `bytecode-allowlist` and `secrets-scope` SKIP (scanner absent from the runner PATH; the dedicated `secrets-scan` job `150007941597` covers that scope at this SHA and ran green 5/5); `consumer-pin` SKIP (no scheduler checkout in the runner) |
| formatter arm (the CF-591 finding) | PASS | clean detached worktree at `258ceb89`: `ruff format --check .` → `132 files already formatted`, exit 0; `ruff check --select E4,E7,E9,F` → `All checks passed!`, exit 0 |
| local direct `bash tests/selftest.sh` | UNVERIFIED | harness lifecycle guard refused the invocation at the clean detached worktree (`scan budget was exhausted (remote reads at depth 1)`); not wrapped, copied or section-extracted. Hosted CI is the authority for this SHA |
| board parity | PASS | `python3 scripts/board_drift.py check --workdir . --ref origin/main --committed` → `RESULT: OK`: 684 vs 684 rows at HEAD, 0 divergent ids, byte parity, HEAD == published tip. The two `NOTE` lines name the worktree's uncommitted `CF-591` / event `1254` (see below) |
| CF-563 census gate on this carrier | PASS | `bash scripts/pre-push-census-check.sh --ref <carrier>` printed the 685-row/1254-event agreement; the pre-push hook ran the same check on the push |
| CF-099 PRD drift probe | PASS after push | `bash docs/audits/cf099-prd-drift-probe.sh` → `OK: … agree with published ref origin/main` at the carrier tip (this arm can only pass once the tip is published, because it grades the PRD against the published board) |
| GitReins verdict at candidate | none | `git grep -l 258ceb89… refs/gitreins/history` → exit 1 across 921 history commits; positive control `git grep -l 68c29a05…` hits `…/181a723b/verdict.json` and `…/7a5e0ec9/verdict.json` (exit 0), so the search is live |
| GitReins nearest binding | `68c29a05` | runs `181a723b` and `7a5e0ec9`: `passed=true`, `pass_class=judged`; `git merge-base --is-ancestor 68c29a05 258ceb89` exit 0 |
| GitReins nearest red | `5d5cebec` (CF-348) | run `161c97fb`: `passed=false` — tier 2 capped `needs_review` on a fail-closed `fix_verification` line-resolution artifact (`line=None`), the known instrument cap, disclosed in the row |
| dogfood | stale | `.coding-hermes/dogfood-log.md` ends 2026-11-23 (delivery 13) — not a reading on this candidate |

No verdict was written for this candidate or for `b7c367d5`/`258ceb89`; the GitReins store was
searched, not assumed. A missing verdict is a gap, not a PASS.

## Release channels

| channel | state | evidence |
| --- | --- | --- |
| remote tags | 0 refs | `git ls-remote --tags origin` → empty output, exit 0 |
| Release objects | 0 | `gh release list --repo coding-hermes/code-factory --limit 10 --json tagName,isLatest,isDraft,isPrerelease,publishedAt` → `[]` |
| local tags | 2, unpublished | `safety-cf-main-strand-20261103`, `safety-code-factory-align-20261101` — recovery markers, not releases |
| release tooling | none | no `Makefile`, `VERSION`, `CHANGELOG`, `pyproject.toml`, `setup.py`, `package.json`, `Dockerfile`, `go.mod`, `*.goreleaser*`, no `scripts/*release*`; the project has no build artifact — its testable surface is `tests/selftest.sh` |
| release contract | absent | `CF-161` pending: no version scheme, no changelog, no publish procedure |
| owner authorization | absent | `CF-452` pending, `deferred=true`, `defer_review_by=2026-12-14`; first publication needs an owner statement naming version + baseline SHA plus a committed contract |

This is a **first publication** on a channel that has never carried a Release object, so the forge
channel decides and a lane template is not authorization. The default on a gated cut is no cut.

### Census — proposal only, not authorization

Helper: `conventional-commit-census.py` root `d948c168…` tip `258ceb89…`, `--no-merges`
(merge treatment stated; merges excluded). Totals: `non_merge_total=2040` excluding the root
(the root itself is `feat: code-factory node ladder, specs and board`, so 2041 with it).
Categories: `chore` 221, `ci` 1, `docs` 436, `feat` 54, `fix` 225, `other_conventional` 968,
`perf` 7, `style` 11, `test` 30, `non_conventional` 87; `recognized_conventional` 985;
unrecognized-but-conventional types `board` 834, `releng` 36, `handbook` 29, `dogfood` 23,
`ops` 9, `sync` 8, `specs` 3, `close` 3. `breaking_subjects=0`, `breaking_footers=0`; absence of
markers is not proof of API compatibility. Helper `bump_rule=minor`.

Reconciliation against the 09-56 fire (`2036` non-merge at `976b1895`): +4 commits = 2040;
`style` 10→11 (`258ceb89`), `releng` 35→36 (`783bd3b0`), `ops` 7→9 (`be5837c2`, `b7c367d5`),
`feat` 54 and `fix` 225 unchanged. The 07-36 fire's `feat` 55 / `fix` 224 was the outlier
classification, not a product change; this fire agrees with 09-56 by direct recount.

## Public posture

| item | state | evidence |
| --- | --- | --- |
| visibility / licence | public, MIT, not archived, default `main` | `gh api repos/coding-hermes/code-factory` |
| secret scanning / push protection | both `enabled`; non-provider patterns and validity checks `disabled` | `security_and_analysis` |
| dependabot security updates | `disabled` | `security_and_analysis` |
| branch protection | absent — `CF-120` live (pending, P3) | `gh api …/branches/main/protection` → HTTP 404 "Branch not protected" |
| repository rulesets | none | `gh api …/rulesets` → `[]` |
| secret scan, candidate tree | clean | directory-mode scan over the clean worktree at `258ceb89`: 0 findings, exit 0 |
| secret scan, full history | clean | `gitleaks git --log-opts="--all"` in the clean worktree: 144.73 MB scanned, 0 leaks, exit 0 |
| private-address literals, candidate tree | measured, none in code | `rg` over the RFC1918 ranges across tracked files, board JSONL and `docs/audits/` prose excluded: 4 hits, all historical audit prose describing the 2026-11 finding, 0 in `scripts/`, `tests/` or `specs/` |
| personal-data audit | UNVERIFIED | no dedicated pass this fire; not claimed clean |

## Known issues (required section if a release is ever cut)

Eleven open defects read unchanged at `258ceb89`, re-read from the tree, not carried by prose:
`CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`, P0/P1);
`CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`). Plus `CF-120` (no branch
protection) and `CF-161`/`CF-452` as the cut gates themselves. Any future notes file must carry
this list under `## Known issues`; a cut is not authorized until that section is an acceptance
criterion of the authorizing row.

## Inherited write reconciled

Tick `code-factory-releng-2026-12-11-13-13-25` repaired the formatter drift (`258ceb89`, already
published, CI run `48786286549` green) and then wrote `CF-591` + event `1254` + the PRD census
re-anchor, but its session ended at 13:32Z before committing them (`state.db` session
`d148b7b2-1853-45e7-bed6-56450064cb71`: last message 13:32:32Z, `end_reason` null; no live
process). Those three writes sat staged/unstaged in this lane worktree when this tick opened.

They are landed by this commit, bytes unchanged except one sentence: the block claimed the
re-anchor rode "the same push that carries … `258ceb89`", which is false — `258ceb89` was already
published without it. The sentence now states the actual landing. Nothing else in the row, the
event, or the census block was edited. `CF-591` stays `pending`: the formatter arm's fix is
`CF-096`/`CF-451`'s class and needs a judge, not a self-close.

## What was not mutated

No tag, no Release object, no version stamp, no changelog. No board row status was changed: the
one row appended (`CF-591`) arrives `pending`, as its author wrote it. The product tree is
untouched by this tick.

## Carrier and open handoff

This artifact is the in-repo carrier. Its own hosted run is reported in the tick delivery, separate
from candidate CI. Still open and not claimed done: `CF-161` (release contract), `CF-452` (owner
statement, deferred to 2026-12-14), `CF-120` (branch protection), and the `CF-591` judgement.
