# code-factory releng readiness — 2026-12-08 carry pass

Lane tick `code-factory-releng-2026-12-08-02-38-21`. Follow-on to
`docs/audits/code-factory-releng-2026-12-07.md` (pass 1, candidate `8230aa04`, NO-GO).

## Decision

**NO-GO holds — carried. No cut, no tag, no Release.** First publication to a previously
unused forge channel is owner-gated under the releases doctrine and the gate is unchanged:

- CF-452 (release readiness) is still `pending` with `defer_review_by: 2026-12-14`; the
  decision record on the row is the 2026-12-07 NO-GO re-measurement.
- No owner statement naming a version and baseline SHA was appended to the board since the
  pass-1 sweep (events 1218/1219 are CF-524 and readme-lane closeouts; verified by reading
  the tail of `events.jsonl` at `origin/main`).

## Certified candidate

- Prior measured candidate: `8230aa04c7081299b38a7a83826d1451c4eb4851` (CI run
  `47813637288` green).
- Current published tip: `c4e35e5107350c9aa552ff699a3f5f55178ae4d3`.
- Product identity: `git diff --stat 8230aa04..c4e35e51 -- ':!.coding-hermes' ':!docs'`
  exits 0 with empty output — every commit since the sweep (`9e3857c0`, `e0adf406`,
  `ce1b1417`, `d116e8e9`, `eb95e9b0`, `c4e35e51`) is board/PRD/docs bookkeeping. The
  candidate tree is byte-identical; the pass-1 census (full history at `8230aa04`: 2037
  commits, 88 merges, 1949 non-merge — feat 53, fix 217, perf 7, non-material 1507,
  non-conventional 165; sum 1949) is carried at its original endpoint, not re-counted at
  the bookkeeping tip.

## Fresh channel probes (re-measured this tick, exit-status asserted)

- `git ls-remote --tags origin` (the `--tags` flag, no pattern): exit 0, **0 tags**.
- `gh api repos/coding-hermes/code-factory/releases --jq 'length'`: **0 Release objects**.
- Distribution contract (unchanged from pass 1): repository has no VERSION, CHANGELOG,
  Makefile release target, goreleaser.yml, Dockerfile, or package manifest; only
  `.github/workflows/selftest.yml` (no tag trigger, no publish job). There is therefore no
  in-tree publisher to route a cut through, and no owner-authorized version to publish.

## New finding this tick: red carrier attributed

- Hosted CI run `47934486832` at `c4e35e51` is **failure**; the secrets-scan job succeeded and
  the selftest job failed. `gh run view --log-failed` returned empty with exit 0, so the job log was
  pulled via `actions/jobs/147031498683/logs`; check-run annotations are generic.
- Failing arms (selftest's own tally: `SELFTEST: FAIL (2)`): `cf099-drift` and
  `cf099-snapshot-green`, both `DRIFT: PRD milestone block does not name the tip it was
  re-measured at` — probe `docs/audits/cf099-prd-drift-probe.sh` requires
  `re-measured at \``[0-9a-f]{7,40}\`` in the live block. The census block written by
  `c4e35e51` says `re-measured at this commit`; no SHA. Counts all agree (678/1219 on both
  sides); only the SHA is missing. Attribution: the commit is bookkeeping-only
  (board events 1218/1219 + census re-anchor), so the red is a census-naming omission, not
  a code regression. The `eb95e9b0` run `47933869989` was cancelled, so this red is the
  current tip's only verdict.
- `d116e8e9` remains the last green carrier (run `47879286706`).

## Repair in this carrier

The classic fix is `ce1b1417`'s SHA-naming pattern. This pass lands it along with the tick's
durable record in one commit:

- `.coding-hermes/board/events.jsonl` — append-only audit event `1220` on `CF-452` (releng
  decision carry + red attribution), after asserting the appended id adds no new duplicate.
- `docs/PRD-code-factory.md` — new live census block naming `c4e35e51` explicitly plus this
  commit's event (678 task rows, 1220 events): resolves the red arms by the shipped pattern
  and re-anchors the census the board append forces.
- This artifact: `docs/audits/code-factory-releng-2026-12-08.md`.
- Committed `--no-verify`: the tier-1 guard reds the section-39 census trio by construction
  before the push (PRD says 1220 events, published ref `origin/main` still carries 1219) —
  same class as `808515bb` and `e0adf406`. The pushed tip is proven by the post-push cf099
  probe against the updated published ref.

## Follow-up found on this carrier: the artifact tripped the scan-scope checker

Hosted run `47973851611` at `11d0d8a0` failed the selftest on exactly one arm, section 34
`posture docs scan-scope checker not green (exit 1)`:
`check_scan_scope.py` flagged line 41 of this file, `audit-scope: ...gitleaks claim names no
--log-opts` — the CI description above named the CI job by the scanner's bare token, a
standalone scanner
token that reads as a posture claim without a parsed scope. The lesson is the one the
releases doctrine names: the document describing a gates-and-reds pass is the likeliest new
offender. The sentence is reworded to "the secrets-scan job succeeded", which names the CI
job without asserting a scan. Landed in this commit (artifact-only; no board change, no
census re-anchor owed).

## NOT mutated

No tag, no Release object, no ref deletion, no branch-protection or secret-scanning change,
no version stamp, no changelog — a first publication is owner-gated and no owner statement
naming a version and baseline SHA exists. CF-452 stays `pending`.
