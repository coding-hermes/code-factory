# code-factory releng sweep — 2026-12-02 (tick code-factory-releng-2026-12-02-21-50-01)

Lane: code-factory-releng. Repository: coding-hermes/code-factory (public, MIT).
Release remote alias: `origin` = git@github.com:coding-hermes/code-factory.git (gh and worker
point at the same repository). Forge client: `gh`.

Certified candidate for this record: `de0b9b4c08bdb10f02ab3f2459c9f4eb4aff3e07`, hosted CI run
`46984852102` = success. Nothing was tagged and no Release object was created.

## Decision: NO-GO — no cut

The cut is refused on two grounds that are about authority and contract, not about code:

1. **No repository-owned release contract exists** in the tree at the certified candidate:
   no `VERSION`, no `CHANGELOG.md`, no `docs/RELEASE.md` / `specs/RELEASE.md`, no Makefile
   release target, no `.goreleaser*`, no `Dockerfile`, no `scripts/release*`, and no package
   manifest (`package.json` / `pyproject.toml` / `go.mod` / `Cargo.toml`). This is acceptance
   criterion 1 of CF-452 and the subject of CF-161 (both still open).
2. **No owner authorization.** This repository has zero published tags and zero Release
   objects, so any cut is a FIRST PUBLICATION, which is owner-gated. No owner statement names a
   version and a baseline SHA — not on CF-452, not in a board event, not in the delivery
   thread. CF-452 is `deferred: true` (`defer_review_by: 2026-12-01`, now past) and its own
   defer reason reads: "Silence keeps it uncut." A lane template that recites the cut steps is
   not authorization.

A tag created today would therefore be an orphan: no Release object, no notes source, no
artifact procedure, and no named version.

## Evidence measured at the candidate

| id | state | value |
|---|---|---|
| remote tags | measured | `git ls-remote --tags origin` -> 0 refs, exit 0 |
| forge Releases | measured | `gh release list --repo coding-hermes/code-factory` -> 0 rows, exit 0 |
| candidate | measured | `de0b9b4c08bdb10f02ab3f2459c9f4eb4aff3e07` (= origin/main at record time) |
| hosted CI | green | run `46984852102` success; jobs `selftest` and `secrets`, every step success |
| workflow publish step | absent | `.github/workflows/selftest.yml` triggers on push[main]/PR/dispatch; no publish job |
| board rows | measured | 656 rows: 313 complete, 19 in_progress, 5 blocked, 319 pending |
| local selftest | UNVERIFIED | refused twice by the gateway lifecycle guard (scan-budget class) |
| GitReins | carried | no verdict binds `de0b9b4c`; nearest PASS `273c6803` grades `c70c3cf9` (CF-476, tier1-only, ancestor) |
| dogfood | absent | no dogfood run for this candidate |
| branch protection | ABSENT | `gh api .../branches/main/protection` -> 404 "Branch not protected" |
| secret scanning | enabled | secret_scanning enabled, push_protection enabled; non_provider_patterns and validity_checks disabled; dependabot security updates disabled |
| license | present | MIT (`gh api repos/... --jq .license.spdx_id`) |
| remote heads | measured | 123 heads; `git rev-list --count <all heads> --not origin/main` = 174 commits unreachable from main |
| master lineage | contained | `git ls-remote --heads origin master` -> fc2968dd; `git rev-list --count origin/master ^origin/main` = 0 |

### Commit census (baseline: repository root — no tag or changelog anchor exists)

Range: whole reachable history at `de0b9b4c`. 1919 commits total, 87 merges, 1832 non-merge.
Category counts are over the 1832 non-merge subjects (`git log --no-merges --format='%s'`):

| category | count | bump class |
|---|---|---|
| feat | 51 | minor |
| fix | 202 | patch |
| perf | 7 | material where behavior changes |
| docs/test/tests/chore/board/ci/build/style/refactor | 1394 | non-material |
| non-conventional (no `type:` prefix) | 85 | inspected as a class; not counted as a conventional type |
| other conventional prefixes | 93 | non-material by inspection set |
| `type!:` subjects | 0 | no breaking subject |
| `BREAKING CHANGE` footers | 0 | no breaking footer |

Material total = 51 + 202 + 7 = 260. Sum check: 51 + 202 + 7 + 1394 + 85 + 93 = 1832.

A proposed initial version, recorded here as a PROPOSAL only and not as an action:
`v0.1.0` from feat count > 0 with no breaking marker. It is not actionable while the two
blockers above stand.

## Tree state during the pass — the tip moved four times

The shared checkout advanced while this sweep ran. Each tip below was measured with its own
exact-SHA hosted run:

| sha | what | hosted run | result |
|---|---|---|---|
| 41ac944d | start of pass | 46976569865 | failure — one arm, `cf099-drift-blocker-red` |
| 7bacc41b | board close (P5G-32) | 46978199515 | failure — same arm |
| 83a2dc1f | `fix(selftest)` premise guard for that arm | 46980433536 | success |
| c70c3cf9 | docs: state the park in the status block | 46983400359 | success |
| de0b9b4c | board(CF-476) bind to graded tip | 46984852102 | success — certified candidate |

The two reds share one cause: the arm's sed rewrote a sentence whose wording ("read unchanged:
`CF-001`", no ` at <sha>`) no longer matched the newest PRD status block, so the mutation landed
in a lower block while `docs/audits/cf099-prd-drift-probe.sh` reads only the first one, and the
arm passed for the wrong reason. `83a2dc1f` makes the fixture premise itself an assertion. The
probe script was exercised directly by this sweep against a mutated copy of the candidate's PRD:
exit 1 with `DRIFT: milestone lists CF-099 as an open blocker, board says complete`; the
unmutated control exits 0 with `OK`. So the probe detects the drift; only the fixture premise
was broken, and that is now fixed at the tip.

Because the tip advances under this lane, this record binds the candidate at write time and
names the superseded tips rather than claiming the earlier readings are current.

## Local gate

`bash tests/selftest.sh` was refused twice by the gateway lifecycle guard before it ran:

    Blocked: the lifecycle guard could not scan this command or referenced script: the scan
    budget was exhausted (remote reads at depth 1). ... a script the command executes must be
    scannable (a regular text file under 1 MiB) before it can run inside the gateway process.

The local leg is therefore UNVERIFIED, not red. The sanctioned substitute is the hosted
workflow at the exact candidate SHA running the same script: `.github/workflows/selftest.yml`
step "Repo self-test gate" runs `bash tests/selftest.sh` (read from the workflow's `run:` block),
and that step is `success` in run `46984852102`. A clean-clone local run from the previous
releng pass (2026-12-01, candidate 3f304bdf) is historical evidence at a different SHA and is
not carried forward.

## Public posture

- Repository is public, archived=false, MIT licensed.
- Secret scanning and push protection: enabled. Non-provider patterns and validity checks:
  disabled. Dependabot security updates: disabled. These are posture findings, not cut
  blockers on their own, and are named so the next pass does not re-derive them.
- Secret-scan receipt for this candidate, with its scope recorded as a parsed command:
  `gitleaks git --log-opts="d948c168..a33d95d8" --redact --config .gitleaks.toml` -> exit 0,
  1830 commits scanned, ~45.44 MB, "no leaks found" (run by this pass from the isolated
  worktree). The hosted `secrets` job scans the checked-out tree at the candidate and is green
  in run `46984852102`; that job's scope is the tree, not a revision range, so a revision-diff
  reading of it would be wrong.
- Branch protection on `main`: ABSENT (HTTP 404 "Branch not protected") — carried finding; every
  push to main is unguarded at the forge level, and the only gate is the selftest workflow.
- CF-470 (private IPv4 literal and gateway port in the published handbook appendix) is CLOSED
  and the literal is no longer present in the tree; the only remaining hits in the checkout are
  inside `.gitreins/history/**` verdict JSON that quotes the finding.
- Remote head surface: 123 heads, 174 commits unreachable from `origin/main` across them (down
  from 928 measured 2026-11-16); `master` is now fully contained in `main` (0 commits beyond it).
  These are merged task/worktree branches retained as evidence; no ref was deleted by this pass.

## Blocker set at the candidate (re-censused, not copied)

Open rows that gate a cut, enumerated from the board at `de0b9b4c`:

    CF-452  pending  P1  Release readiness: NO-GO on first publication
    CF-161  pending  P3  no release contract: zero published tags, no VERSION/CHANGELOG
    CF-457  pending  P1  owner acceptance for the CF2A-01 Pass-7 handbook
    CF-458  pending  P1  repair open-row dispatchability
    CF-460  pending  P1  repair COS sync
    CF-461  pending  P1  evidence run ids that resolve to no board event
    P5G-37  pending  P1  M4 §15 claim-CAS vs Part I marker schema
    CF-001/002/004/005/139  in_progress P0  node dispatch and credential legs
    P5G-05/09  blocked P0  management API and enrollment identity
    CF-110/112/347  blocked P1  node destroy/retarget/credential law

Only the first two are release-contract blockers. The rest are open product rows that the
readiness row's own reasoning treats as gating a cut; they are listed so the next pass does not
inherit this sweep's subset.

## Carrier history

Carrier 1 `a33d95d87dbfdfbd89f2f93464a6b505a0d7da48` (this artifact plus audit event 1153, on top
of `6119ce02`) went RED on hosted run `46989010007` with four arms. One was caused by the event
append itself: the PRD status block still stated 1157 events while the published ref carried
1158, so `cf099-drift` failed and took two fixture premises with it (`cf099-snapshot-green`,
`cf099-snapshot-events-red`). The fourth, `section=34 posture docs scan-scope checker not green`,
was this file naming the secret scanner without recording a scan scope. This carrier fixes both
in one commit: it re-anchors the PRD census at the new event count and records the scoped scan
command above. Durable lesson for this repo: appending a board event is a PRD census change, not
a standalone write.

## Row refresh owed (not done in this pass)

CF-452's structured bindings still name candidate `7da2c822` and the 2026-11-16 evidence
artifact. That binding is stale and the refresh is owed. It was deliberately not written in this
pass because the canonical checkout held another lane's staged `tasks.jsonl` change (the CF-476
close, staged at 22:06Z and committed as `de0b9b4c` while this sweep was measuring) plus new
untracked files from a second writer; committing the row from that tree would have swept a
sibling's row into this carrier. This artifact and the audit event below are committed from an
isolated detached worktree at the certified candidate instead, and the shared checkout was left
untouched.

The refresh is a structured update to CF-452: `candidate` -> `de0b9b4c`, `ci` -> run
`46984852102`, `artifact` -> this file and its digest, `evaluated_at` -> the audit event time,
title date -> 2026-12-02, and `defer_review_by` -> 2026-12-09. It is safe for the next releng
fire or the PM lane to perform once the shared checkout is quiet.

## What was not mutated

No tag, no Release object, no ref deletion, no branch-protection change, no product file. The
only mutations intended by this pass are this artifact and one append-only `audit` event on
CF-452. The version-stamp bump and any changelog section were deliberately not written: they
advertise a version nobody authorized, and landing them on main without the tag would make
every build from main claim an unreleased version.

## Carrier base

This artifact and the audit event were committed from a detached worktree at the certified
candidate `de0b9b4c` and rebased onto `6119ce02bdcd6db0a8a9bce0a556e6e810e61e06` (origin/main at
commit time), so the carrier itself is one commit on top of that tip and answers to its own
hosted run. Product delta between the certified candidate and the carrier base is 3 commits
(one `fix`, one `docs`, one `board`), touching: `scripts/github-app-token.py`,
`specs/HARNESS.md`, `tests/selftest.sh`, `docs/audits/CF-561-dispatch-probe.md`,
`scripts/dispatch_probe.py`, `.coding-hermes/board/tasks.jsonl`. None of them touches a release
surface, and the decision below is tip-independent: the blockers are the absent release
contract and the absent owner authorization, not the code. Any later advance of `main` is a
separate carrier, not this record's candidate.

## Unblock path

1. Owner statement naming the version and the baseline SHA (`de0b9b4c` or a later certified
   tip), recorded on CF-452 — this is the only thing that authorizes a first publication.
2. A committed release contract satisfying CF-452 criterion 1 (version scheme, what a tag
   means, notes source, publication trigger, artifact procedure), and a tag-triggered
   publisher or an explicit statement that distribution is git-ref-only.
3. Then: `git tag -a vX.Y.Z <certified-sha>` + push, `gh release create vX.Y.Z --notes-file
   <categorized notes with a Known issues section>`, verify `gh release view` and exact-SHA CI
   on the tag commit.
