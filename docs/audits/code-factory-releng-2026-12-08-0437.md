# code-factory releng readiness — 2026-12-08, tick 04-37-45

Lane tick `code-factory-releng-2026-12-08-04-37-45`. Target:
`coding-hermes/code-factory` (forge HOST read from `git remote -v`: all three remotes —
`origin` ssh, `gh` https, `worker` ssh — name the same public repository).

## Decision

**NO CUT — first publication stays owner-gated. No tag, no Release object.**

`CF-452` is still `pending` with `defer_review_by: 2026-12-14`, and its acceptance criteria are
unchanged: a repository-owned release contract, then an owner statement naming the version AND
the baseline SHA. Neither exists. `CF-161` (no release contract: zero tags, no VERSION/CHANGELOG,
no version scheme) is still `pending`.

The decision class is unchanged from the 2026-12-07 sweep, but the CANDIDATE is not: the product
tree moved after that sweep (two `feat` commits, `CF-213` and `CF-221`), so this pass re-censuses
at the new tip instead of carrying the old counts.

## Certified candidate

- Candidate: `6930ecde5741974caa56754d8e62e8ea5da5ceec` (`origin/main` tip; `git rev-list
  --left-right --count HEAD...origin/main` = `0 0`, so the checkout is neither ahead nor behind).
- Previous measured candidate (2026-12-07 sweep): `8230aa04c7081299b38a7a83826d1451c4eb4851`.
  Delta: 12 commits. Product paths only (excluding `.coding-hermes` and `docs`):
  `scripts/install-omp.sh` +184, `scripts/land-branch.sh` +246,
  `tests/harness/cf213-caller-fixture.sh` +124, `tests/harness/cf213-redproof.txt` +22,
  `tests/selftest.sh` +77 — five files, +653 lines, no deletions
  (`git diff --stat 8230aa04..6930ecde -- . ':!.coding-hermes' ':!docs'`).
- Full-history census at the candidate (`git rev-list --count` / `--merges` / `--no-merges`,
  root commits included; merges stated separately): **2049 commits, 88 merges, 1961 non-merge**.
  Non-merge buckets by conventional-commit syntax: `feat` 55, `fix` 218, `perf` 7,
  other conventional types (`chore` 218, `docs` 429, `test` 29, `style` 10) 687,
  non-conventional subjects (`board`, `handbook`, `dogfood`, `releng`, …) 994.
  55 + 218 + 7 + 687 + 994 = 1961, reconciling exactly with the non-merge total.
- Breaking markers: zero subjects carry a `!` breaking marker. Two commit BODIES contain the
  literal `BREAKING CHANGE` (`e0adf406`, `1466e445`); both are quoted prose inside bookkeeping
  commit messages, not markers on the commit being described. No major bump is derivable, and no
  bump is actionable while the contract is absent (a first publication's version cannot be
  derived from feat/fix counts).

## Gates

| id | state | value |
| --- | --- | --- |
| hosted CI @ candidate | GREEN | run `47977177230`, `6930ecde…`, completed success |
| selftest job | GREEN | 7 steps non-empty; `Repo self-test gate` success |
| secrets-scan job | GREEN | 4 steps non-empty; scan step success |
| local selftest | UNVERIFIED | refused before running — gateway lifecycle guard, "scan budget exhausted (remote reads at depth 1)"; hosted selftest at the exact SHA substitutes |
| cf099 drift probe | GREEN | `ref=origin/main@6930ecde rows=678 events=1221 sections=78` |
| scan-scope posture gate | GREEN | `RESULT: OK`, 12 claim(s) carry `--log-opts` |
| live doc ledger (master-doc) | RED | 4 errors — see findings |
| GitReins at candidate | ABSENT | no verdict binds `6930ecde` |
| dogfood at candidate | UNVERIFIED | newest committed bundle is 2026-11-23; nothing binds this tree |
| remote tags | 0 | `git ls-remote --tags origin`, exit 0, empty |
| Releases | 0 | forge Release list empty |
| branch protection | ABSENT | `branches/main/protection` → 404 "Branch not protected" (CF-120) |
| secret scanning | ON | secret scanning + push protection enabled |
| license | MIT | present, `spdx_id: MIT` |

CI job detail was read per step, not from the top-level conclusion: both jobs executed their
work steps (a zero-step job would not be evidence).

## Findings

1. **The live doc ledger is red at the candidate while CI is green.** `python3
   scripts/master_doc_check.py` at `6930ecde` prints `MASTER-DOC: FAIL` with 4 errors over 63
   modules: unit 08 (`check-scan-scope` doc) "locator names no file: x.md:1"; unit 37
   (`specs/ENVELOPE.md` doc) "locator names no file: internal/scheduler/dispatch_leg.go:742";
   unit 57 (PRD) `FACT-11` "does not match the ledger claim"; and `00-INDEX.md` claiming
   `25-scripts-node-bus-worker-py.md` is VERIFIED while the gate computed RED. The reason CI does
   not see it: `tests/selftest.sh` invokes that checker 10 times and every invocation targets a
   fixture repo (`--repo "$tmpd/…"`), never the live tree. A green selftest therefore does not
   grade the document ledger it ships.
2. **`CF-541` (complete) does not reproduce at the tip.** Its AC1 was "`master_doc_check.py`
   prints MASTER-DOC: PASS with 0 errors at the fix commit", and it named the unit-37
   `internal/scheduler/dispatch_leg.go:742` locator as its subject. That exact locator still
   fails at `6930ecde`. Either the close was graded on a tree that never carried the fix or the
   change was superseded later; the row's stated acceptance is false at the current tip.
   Filed as `CF-585`.
3. **GitReins has no verdict at the candidate.** The nearest bindings are four runs from
   2026-12-08, all graded at `d80911beb6e2554f78e9e4e72475c492934bda1e` (one `passed=true`,
   three failures; every one `pass_class=degraded`). `git merge-base --is-ancestor d80911be
   6930ecde` exits 1, so those verdicts sit on a non-ancestor worktree commit and cannot be
   carried to this candidate.
4. **Branch protection remains absent** (`CF-120`, pending): force-push and branch deletion are
   open on `main`. Public remote carries 125 heads; this pass did not re-census per-ref
   containment beyond the default branch.
5. **Host-path occurrences are confined to the evidence corpus.** 19 tracked files contain
   `/home/kara`; every one is a board or `.coding-hermes/evidence` artifact (historical
   transcripts). The product tree outside `.coding-hermes`, `docs` and `examples` has no
   private-IPv4 hits. Nothing in this pass re-classified those transcripts as product leaks.

## Bump rule applied

No tag counter exists and no release contract exists, so the rule chain terminates before a
version is chosen: a first publication is a NEW forge channel, owner-gated. The census above is
recorded so the owner's ruling can be acted on without re-deriving it (`feat` present ⇒ at least
a minor-shaped change set; the proposal is `v0.1.0` only as a placeholder).

## Unblock path

1. Owner statement naming version + baseline SHA on `CF-452` or in the delivery thread.
2. `CF-161`: commit the release contract (version file, tag meaning, notes source, publication
   trigger, artifact procedure).
3. Then one authorized action — tag + Release through the repository's own publisher — followed
   by `## Known issues` in the notes and exact-SHA CI on the tagged commit.

## NOT mutated

No tag, no Release object, no ref deletion, no branch-protection or secret-scanning change, no
version stamp, no changelog. Board writes in this carrier are the two append-only events and the
one finding row named below; the release decision row `CF-452` keeps `status: pending`.
