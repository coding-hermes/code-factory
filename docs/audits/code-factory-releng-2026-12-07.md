# code-factory releng sweep — 2026-12-07 (tick code-factory-releng-2026-12-07-15-42-30)

Lane: code-factory-releng. Repository: coding-hermes/code-factory (public, MIT).
Release remote alias: `origin` = git@github.com:coding-hermes/code-factory.git (gh/worker point
at the same repo). Forge: GitHub; forge client: `gh`.

Prior decision carried and re-measured: the 2026-12-02 sweep
(`docs/audits/code-factory-releng-2026-12-02.md`, candidate `de0b9b4c`) ruled NO-GO — no cut. The
product tree has MOVED since that candidate (40 product-side files changed, +3293/−845:
`git diff --stat de0b9b4c origin/main -- scripts/ tests/ src/ specs/ docs/handbook/`), so this is
not a byte-identical no-op re-fire: every gate below is freshly measured at the new candidate.

## Decision: NO-GO — no cut

The 2026-12-02 ruling holds, on the same two grounds, re-proven at the current tip:

1. **No repository-owned release contract exists at the tip.** Re-inventoried at 8230aa04:
   no `VERSION`, no `CHANGELOG.md`, no `docs/RELEASE.md` / `specs/RELEASE.md`, no Makefile at all
   (no release target), no `.goreleaser*`, no `Dockerfile`, no `scripts/release*`, no package
   manifest (`go.mod` / `package.json` / `pyproject.toml` / `Cargo.toml` all absent). The only
   workflow is `.github/workflows/selftest.yml`, triggered on push(main)/PR/dispatch — no tag
   trigger, no publish job. This is CF-452 acceptance criterion 1 and the subject of CF-161
   (both still `pending`).
2. **No owner authorization.** `git ls-remote --tags origin` -> 0 refs (exit 0);
   `gh release list --repo coding-hermes/code-factory` -> 0 rows (exit RC=0). Any cut is a FIRST
   PUBLICATION and stays owner-gated. CF-452 is `deferred: true`; its `defer_review_by` reads
   2026-12-01 (past); the latest triage entry on the row (2026-12-01) still asks the owner to
   authorize a first publication once a release contract + candidate battery exist. No owner
   statement naming a version and a baseline SHA exists in the delivery thread, board events, or
   the row. A lane template that recites the cut steps is not authorization.

## Evidence table (all values measured this pass at 8230aa04, unless labeled)

```
id                    | state           | value
candidate             | measured        | origin/main 8230aa04c7081299b38a7a83826d1451c4eb4851
prior candidate       | carried         | de0b9b4c08bdb10f02ab3f2459c9f4eb4aff3e07 (2026-12-02 sweep)
product delta         | measured        | 40 files, +3293/-845 scripts/tests/specs/handbook
remote tags           | measured        | `git ls-remote --tags origin` -> 0 refs, rc 0
forge Releases        | measured        | 0 rows, rc 0 (gh release list)
hosted CI @ candidate | green           | run 47813637288 = success on 8230aa04
hosted CI history     | mixed           | 20 latest: 16 success, 3 failure, 1 cancelled;
                      |                 | failures 47556937982 (1bc524eb), 47551369767 (ab95e7b0),
                      |                 | 47561812585-class e51a12f6 47461812585 — all bookkeeping
                      |                 | commits superseded by later green tips (a5366899+)
hosted CI @ prior tip | green           | run 47558262444 = success on a5366899 (the exact-SHA
                      |                 | receipt for the failure-superseding commits chain)
local selftest        | UNVERIFIED (same) | `bash tests/selftest.sh` refused again by the gateway
                      |                 | lifecycle guard (scan-budget class) before it ran, in this
                      |                 | isolated worktree at the ff'd tip. Sanctioned substitute,
                      |                 | same as 2026-12-02: hosted selftest step green in run
                      |                 | 47813637288 at the exact candidate SHA.
GitReins              | carried + fresh | newest verdicts bind bookkeeping/judge lineage at
                      |                 | CF-550 run 0b637d63, CF-582 run 71da76a3 (tier-1 PASS,
                      |                 | pass_class=degraded from empty second-pass reviewer — the
                      |                 | z.ai glm-5.3-flash 429 disclosed in the census block);
                      |                 | no verdict claims 8230aa04 by name; the candidate is a
                      |                 | bookkeeping-only tip (board + PRD census) whose product
                      |                 | content is graded through its ancestors.
dogfood               | absent          | no dogfood run binds this candidate (unchanged since 12-02)
remote heads          | not re-censused | 2026-12-02 measured 123 heads / 174 unreachable; drift
                      |                 | census deliberately not re-run this pass (decision-
                      |                 | independent; prior finding names it)
license / privacy     | measured        | public, archived=false, MIT
branch protection     | ABSENT          | 404 "Branch not protected" (carried finding, re-probed)
secret scanning       | enabled         | push_protection enabled; non_provider_patterns and
                      |                 | validity_checks disabled; dependabot updates disabled
                      |                 | (posture findings, not cut blockers)
```

### Commit census (baseline: repository root — still no tag or changelog anchor)

Range: whole reachable history at 8230aa04. 2037 commits total, 88 merges, 1949 non-merge.
Category counts over the 1949 non-merge subjects (`git log --no-merges --format='%s'`):

```
category                              | count | bump class
feat                                  |    53 | minor
fix                                   |   217 | patch
perf                                  |     7 | material where behavior changes
docs/test/tests/chore/board/ci/build/  |  1507 | non-material
  style/refactor                      |       |
non-conventional (no type: prefix)    |   165 | inspected as a class
other conventional prefixes           |     0 | —
`type!:` subjects                     |     0 | no breaking subject
```

Sum check: 53 + 217 + 7 + 1507 + 165 = 1949. Material total = 53 + 217 + 7 = 277.

The `git log --format='%B' | grep -c 'BREAKING CHANGE'` probe returns 1, but the hit is the body
of bookkeeping commit 1466e44555..., whose text quotes the 2026-11-15 releng report ("NO CUT
holds"); it is not a breaking marker on a code change. Inspected and not counted as breaking.

Proposed version (PROPOSAL, not actioned): v0.1.0 remains the shape (feat > 0, no genuine
breaking marker). It is not actionable while the two blockers above stand. The proposal figure
moved from the 12-02 record's counts because the range endpoint moved; both records state their
own endpoint and merge treatment.

## Posture notes (carried findings, re-probed this pass)

- Branch protection on main: ABSENT (404). Every push to main is unguarded at the forge level.
- Secret scanning and push protection: enabled; non-provider patterns and validity checks off;
  dependabot security updates off.
- No release contract and no owner statement: the two blockers named in the decision.
- The 12-02 record's remote-head census (123 heads / 174 unreachable) is carried as the latest
  such reading; this pass did not re-run the drift census and does not claim a new number.

## What was mutated this pass

1. This artifact (docs/audits/code-factory-releng-2026-12-07.md).
2. CF-452 structured refresh owed since 2026-12-02: `foreman_note` appends this pass's
   re-measurement paragraph; `defer_review_by` 2026-12-01 -> 2026-12-14; `updated_at` stamped.
   Status stays `pending`, decision stays NO-GO.
2b. Sibling-collision disclosure: the code-factory-ops tick `code-factory-ops-2026-12-07-15-42-30`
   landed (commit `9e3857c0`) mid-pass with its own event id `1216` (CF-565 audit) and census
   re-anchor. This carrier's event was renumbered `1216` -> `1217` during the rebase to keep
   ledger ids unique; no other content was merged from the sibling.
3. One append-only audit event (id 1217) on CF-452 in `.coding-hermes/board/events.jsonl`.
4. A new `**Status` census block in `docs/PRD-code-factory.md` re-anchored to this commit's tree
   (678 task rows, 1217 events), as the CF-563 pre-push census gate requires of any board append.

No tag, no Release object, no ref deletion, no branch-protection change, no product file,
no version-stamp bump, no changelog section: each would advertise a version nobody authorized.

## Unblock path (unchanged in shape from 2026-12-02)

1. Owner statement naming the version and the baseline SHA, recorded on CF-452 or in the
   delivery thread.
2. A committed release contract satisfying CF-452 criterion 1 (version scheme, tag meaning,
   notes source, publication trigger, artifact procedure) and a tag-triggered publisher or an
   explicit statement that distribution is git-ref-only.
3. THEN: bind a green exact-SHA candidate, `git tag -a vX.Y.Z <certified-sha>` + push,
   `gh release create vX.Y.Z --notes-file <notes>` with a `## Known issues` section, verify
   `gh release view` and exact-SHA CI on the tag commit.
