# code-factory releng readiness — 2026-12-09 tick 06-03-35

Lane tick `code-factory-releng-2026-12-09-06-03-35`. Follow-on to
`docs/audits/code-factory-releng-2026-12-08.md` (candidate `a2e8f441`) and the ledger-only
passes at `2026-12-09-01-36-33` and `2026-12-09-02-52-43` (candidate `1add843d`).

## Decision

**NO CUT — NO-GO holds. No tag, no Release, no board row status change.**

First publication to a previously unused forge channel stays owner-gated, and the gate is
unchanged at this tip:

- CF-161 (`pending`) — the repo has no release contract: no `VERSION`, no `CHANGELOG`, no
  version scheme in specs, no publisher in the tree.
- CF-452 (`pending`, P1) — release readiness 2026-11-16 NO-GO; no owner statement naming a
  version and a baseline SHA exists on the row or in the board event ledger.
- CF-120 (`pending`) — `main` has no branch protection and no repo rulesets on a public
  repository (posture finding, not by itself a cut blocker).

## Certified candidate

- Candidate / published tip / checkout HEAD: `8145136f4f46fb52a0d494d772941c3799c49390`
  (`board: annotate CF-565 scheduled dispatch refusal`, committed 2026-12-08 23:25:47 -0500).
- Prior measured candidate: `1add843d4a77429fd75a80b661048b5baff57939`.
- Product identity: `git diff --name-only 1add843d..8145136f -- . ':!.coding-hermes'` exits 0
  with **empty output** (0 product paths); the range carries 1 bookkeeping path in total
  (`tasks.jsonl`). Product tree is byte-identical to the prior candidate; the decision is
  carried, and no gate result below is claimed as a fresh product measurement.

## Channel probes (this tick, exit status asserted)

- `git ls-remote --tags origin` (the `--tags` flag, no pattern): exit 0, **0 tags**.
- `gh release list --repo coding-hermes/code-factory`: **0 releases**.
- Distribution contract unchanged: no VERSION, CHANGELOG, Makefile release target,
  goreleaser.yml, Dockerfile or package manifest. The only workflow is
  `.github/workflows/selftest.yml`, whose `on:` block is `push: branches: [main]`,
  `pull_request`, `workflow_dispatch` — no tag trigger and no publish job. Even with owner
  authorization there is no in-tree publisher to route a cut through.

## CI at the exact SHA

- Run `48228919570`, head_sha `8145136f4f46fb52a0d494d772941c3799c49390`, event `push`,
  status completed, conclusion **success**.
- Job `secrets`: success, 5 steps executed (checkout, install the pinned scanner 8.30.1 and
  scan the tree, post steps). The secrets-scan job ran; this line makes no scope claim about
  it.
- Job `selftest`: success, 7 steps executed (checkout, pinned Go toolchain 1.26.5, ruff
  install, "Repo self-test gate", post steps). The gate step ran the repo's own
  `tests/selftest.sh`, not a fixture-only subset.

## Local clean-checkout verification

- Clean clone of the lane repo at `8145136f` in scratch (`git checkout` of the exact SHA),
  `git status --porcelain` → 0 paths. Host has `go1.26.5` and `ruff 0.15.22`, matching the
  CI pins.
- `gitleaks git --log-opts="--all" --config .gitleaks.toml --redact`: **2222 commits / 61.04 MB
  scanned across every ref that clone carries, 0 leaks, exit 0**. A directory-mode scan of the
  same checkout also scanned 6,998,396 bytes with 0 findings.
- `tests/selftest.sh` **UNVERIFIED — did not execute.** The gateway lifecycle guard refused
  the invocation twice with the identical signature: "the lifecycle guard could not scan
  this command or referenced script: the scan budget was exhausted (remote reads at depth
  1)". `tests/selftest.sh` is 640 KB, under the 1 MiB scan ceiling, so this is an
  environmental scan-budget ceiling, not a property of the script. This is the same refusal
  recorded by the two prior passes; the hosted exact-SHA run above is the executed evidence
  for the gate and is not a substitute for the requested local run.
- `python3 scripts/master_doc_check.py` at `8145136f`: **exit 1, 4 errors** —
  unit 08 `locator names no file: x.md:1`; unit 37
  `locator names no file: internal/scheduler/dispatch_leg.go:742`; unit 57 FACT-11 shared
  content word; `00-INDEX.md` claims `25-scripts-node-bus-worker-py.md` is VERIFIED while the
  gate computed RED. Identical error set to the one recorded at `a2e8f441`; **CF-585 stays
  live**. This is a doc-ledger red at the tip while CI is green, because CI only grades
  fixture repos.

## GitReins

- `git grep '8145136f4f46fb52a0d494d772941c3799c49390' refs/gitreins/history --
  '*/verdict.json'` → **exit 1, no verdict binds the candidate** (894 verdict files in the
  ref, successfully searched).
- Nearest graded ancestors: `6541a1f1` (run `df32b299`, `passed:false`,
  `pass_class:degraded`), `85175c33` (run `f42684e3`, `passed:false`,
  `pass_class:degraded`). The `1add843d` string hit in run `da96b921` is a tested ancestor —
  that verdict's own `commit` field is `c8a6a757` (`passed:false`, degraded).
- Candidate GitReins status: **UNVERIFIED** (no verdict at this SHA); the nearest-ancestor
  results are carried context, not a candidate judgment.

## Dogfood

- CF-489 (`pending`, P1) — node create dies at bunkerd's slice-limits stage on both hosts
  that answer. No dogfood run binds `8145136f`; candidate dogfood coverage **UNVERIFIED**.
  This is the leading user-visible known issue for any future cut.

## Commit census

No tags exist, so the range is the whole reachable history at `8145136f`, merges excluded:
`git rev-list --count --no-merges HEAD` = **1971**; all-commits 2059 (88 merges).

- Conventional syntax (`^[a-z]+(\(scope\))?!?: `): **1885** — feat 55, fix 219, other
  conventional types 1611 (board 814, docs 428, chore 221, test 30, handbook 29, dogfood 23,
  style 10, relabel/perf/ops/specs/harness and long-tail types).
- Non-conventional subjects: **86** (derived: 1971 − 1885; the buckets sum to the total).
- Breaking subjects (`!:` marker): **0**; `BREAKING CHANGE:` trailers: **0**. This is a
  marker-scan result, not proof of API compatibility; the product is a scripts/skills harness
  with no declared public API.
- Bump proposal, **informational only** (no contract exists to authorize it): `v0.1.0` — first
  publication, 55 feat commits, no breaking markers.

## Public posture

- License: MIT (`LICENSE` present); repository `private:false`, `visibility:public`.
- Secret scanning: **enabled**; secret-scanning push protection: **enabled**;
  non-provider-pattern scanning: disabled; validity checks: disabled; Dependabot security
  updates: disabled.
- Branch protection on `main`: `404 Branch not protected`; repo rulesets: `[]` — CF-120 open.
- Internal endpoint / private-address scan on the clean checkout: private-IPv4 pattern
  (`192.168.`, `10.`, `172.16-31.`, `100.99-129.`) matches **6 tracked files** — the two board
  files (`.coding-hermes/board/{events,tasks}.jsonl`) and four historical audit docs under
  `docs/audits/`. `.internal` hostname pattern: **0 files**. `localhost` appears in 5 files
  (4 docs, 1 script). No operational endpoint was found in shipped code paths; the board
  ledger and audit transcripts are historical residue, not live configuration. Personal data
  remains **unverified** (not audited this pass).

## Not mutated

No tag, no Release object, no workflow trigger, no board row status, no push to a mirror
remote beyond the carrier itself. This artifact and one append-only audit event on CF-452 are
the only writes; the ledger record is written after the carrier is pushed.
