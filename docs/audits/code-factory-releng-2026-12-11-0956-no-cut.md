# code-factory — releng tick 2026-12-11T09:56Z — NO CUT (carried), gates re-measured at 976b1895

- Lane: `code-factory-releng`, scheduler tick `code-factory-releng-2026-12-11-09-48-17`.
- Target: `coding-hermes/code-factory`; the release remote `origin` is
  `git@github.com:coding-hermes/code-factory.git` (`worker` and `gh` name the same repository).
- Candidate measured this fire: `976b189555e7a6334b7d795de4bb8aecacf46af8` (`origin/main` tip at 09:56Z,
  local worktree at 0 ahead / 0 behind).
- Prior certified candidate: `728d9360dd8169dd940f6cd38aba2b4ed6b22a05` (tick 07-36-09, run `48739371760`).
- Decision: **NO CUT — carried**. Nothing was tagged, published, version-stamped or changelogged.

## Delta since the prior candidate

`git diff --name-only 728d9360 976b1895` → exit 0, exactly two paths:

```
.coding-hermes/board/tasks.jsonl
docs/audits/code-factory-releng-2026-12-11-0741-no-cut.md
```

Bookkeeping only — no source, no test, no build input, no release tooling. The product tree is
byte-identical to the candidate the standing NO-GO binds, so the decision carries; the gates below
were nevertheless re-measured at the new tip rather than borrowed.

## Gates at 976b1895

| gate | state | evidence |
| --- | --- | --- |
| hosted CI at candidate | PASS | run `48743941256` (push, completed 08:24:07Z), SHA `976b1895…`: job `selftest` success with 8/8 steps success, secret-scan job `149842764128` success with 5/5 steps |
| suite actually executed | PASS | job log `gh api …/actions/jobs/149842763834/logs` ends `SELFTEST: PASS` / `EXIT=0`; section 81's `VERIFY: FAIL` / `NODE INCOMPLETE (1)` lines are that section's documented negative control (`PASS CF-162 unreachable bus: named FAIL with 000, exit 1`) |
| suite named SKIPs | 3 disclosed | `bytecode-allowlist` and `secrets-scope` SKIP (the scanner is absent from PATH inside the suite; the dedicated secret-scan job `149842764128` covers the same scope and ran green at this SHA); `consumer-pin` SKIP (no scheduler checkout in the runner) |
| local direct `bash tests/selftest.sh` | UNVERIFIED | harness lifecycle guard refused the invocation twice at the clean worktree (`scan budget was exhausted (remote reads at depth 1)`), once bare and once piped. Not wrapped, copied or section-extracted; hosted CI is the authority for this SHA |
| board parity | PASS | `python3 scripts/board_drift.py check --workdir . --ref origin/main` → `RESULT: OK`, 684 rows vs 684, 0 divergent ids, HEAD ancestry exit 0 |
| CF-099 PRD drift probe | PASS | `OK: PRD status block, milestone blockers and layer arms agree with published ref origin/main at 976b1895` (`rows=684 events=1253 prd_rows=684 prd_events=1253 sections=79`) |
| GitReins verdict at candidate | none | `git grep -l 976b1895… refs/gitreins/history` → exit 1 across 3066 history paths |
| GitReins nearest binding | `68c29a05` | `.gitreins/history/2026-12-11/181a723b/verdict.json`: `commit 68c29a0575c91d412e3c7ca72f6b02ddcb21432c`, `passed=true`, `pass_class=judged` |
| GitReins nearest red | `5d5cebec` (CF-348) | `.gitreins/history/2026-12-11/161c97fb/verdict.json`: `passed=false` — tier 1 green, tier 2 item band `pass` but `status=NOT_VERIFIABLE`, coverage FAILED, verdict capped `needs_review`; `context_stats.diff_source=working-tree`, `diff_bytes=0` |
| dogfood | stale | `.coding-hermes/dogfood-log.md` ends 2026-11-23 (delivery 13) — not a reading on this candidate |

## Release channels

| channel | state | evidence |
| --- | --- | --- |
| remote tags | 0 refs | `git ls-remote --tags origin` → empty, exit 0 |
| Release objects | 0 | `gh release list --repo coding-hermes/code-factory --limit 10 --json tagName,isLatest,isDraft,isPrerelease,publishedAt` → `[]` |
| local tags | 2, unpublished | `safety-cf-main-strand-20261103`, `safety-code-factory-align-20261101` — safety markers, not releases |
| release tooling | none | no `Makefile`, `VERSION`, `CHANGELOG`, `pyproject.toml`, `setup.py`, `package.json`, `Dockerfile`, `go.mod`, `*.goreleaser*`; no release/publish helper under `scripts/` |
| release contract | absent | `CF-161` pending — no version scheme, no changelog, no publish procedure |
| owner authorization | absent | `CF-452` pending, `deferred=true`, `defer_review_by=2026-12-14`, reason: first publication needs an owner statement naming version + baseline SHA plus a committed contract; silence keeps it uncut |

This is a **first publication**, so the forge channel decides and a lane template is not authorization.
Both gates are open and neither moved this fire; decision stays NO CUT.

### Census — proposal only, not authorization

Helper: `conventional-commit-census.py` with root `d948c168…` and tip `976b1895…`, `--no-merges`
(90 merges in range, excluded). Totals: 2036 non-merge commits excluding the root (2037 with the root,
which is itself `feat: code-factory node ladder, specs and board`). Categories: `feat` 54 (+1 root = 55),
`fix` 225, `docs` 436, `other_conventional` 965, `test` 30, `style` 10, `perf` 7, `non_conventional` 87;
`recognized_conventional` 984 (+root); unrecognized-but-conventional types `board` 834, `releng` 35,
`handbook` 29, `dogfood` 23, `sync` 8, `ops` 7, `specs` 3, `close` 3. `breaking_subjects=0`,
`breaking_footers=0` — absence of markers is not proof of API compatibility. Helper `bump_rule=minor`,
so a `feat`-carrying first release would be proposed as `v0.1.0`.

Reconciliation note for the next pass: the 07-36 fire stated 2035 non-merge / `feat` 55 / `fix` 224 at
`728d9360`. Totals reconcile exactly (2034 at that endpoint + root, + 2 bookkeeping commits = 2037);
the `fix` count differs by one against its `feat` count. That is a one-commit classification
discrepancy between fires, not a product change, and it changes no bump: minor either way.

## Public posture

| item | state | evidence |
| --- | --- | --- |
| visibility / licence | public, MIT, not archived, default `main` | `gh api repos/coding-hermes/code-factory` |
| secret scanning / push protection | both `enabled`; non-provider patterns + validity checks `disabled` | `security_and_analysis` |
| branch protection | absent — `CF-120` live | `branches/main/protection` → HTTP 404 "Branch not protected" |
| repository rulesets | none | `gh api …/rulesets` → `[]` |
| secret scan, candidate tree | clean | repo-config secret-scanner dir scan over the candidate tree: 7,116,950 bytes, no leaks, exit 0 |
| secret scan, full history | clean | `gitleaks git --log-opts="--all"`: 3264 commits / 144,700,769 bytes, no leaks, exit 0 |
| internal-endpoint / personal-data audit | UNVERIFIED | not re-run this fire; the 07-36 and 01:32Z passes also left it incomplete |

## What was not mutated

No tag, no Release object, no version stamp, no changelog, no board row and no board event. The board
and its census are byte-identical to `origin/main`. This commit changes this file only.

## Carrier and open handoff

This artifact is the in-repo carrier; it rides one commit after `976b1895` and its own hosted run is
reported in the tick delivery. The rolling row `CF-452` was **not** rewritten: its owner gate and
`defer_review_by` are unchanged, its note is bound to the 2026-11-16 artifact, and a note-only edit
would couple this lane to the CF-563 census/PRD re-anchor for zero decision change. That leaves one
open handoff, stated here so it is not read as done: binding the rolling row to a per-fire artifact is
still unowned. The blockers themselves are filed: `CF-161` (contract) and `CF-452` (owner statement).
