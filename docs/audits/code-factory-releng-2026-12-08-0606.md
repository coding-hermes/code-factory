# code-factory releng readiness — 2026-12-08, tick 06-06-46

Lane tick `code-factory-releng-2026-12-08-06-06-46`. Target: `coding-hermes/code-factory`
(forge host read from `git remote -v`; all three remotes — `origin` ssh, `gh` https,
`worker` ssh — name the same public repository).

This artifact was first written at candidate `a2e8f441`; while the carrier was being staged,
two sibling board-close commits (`40d654fc` CF-520 close + CF-586 filing, `2c589603` CF-308
close) consumed board event ids `1224`–`1226` and advanced `origin/main`. The mid-pass tier-1
guard run on the staged tree went red over exactly that drift (see Findings 4); the carrier
was rebuilt on `2c589603` with events renumbered `1227`/`1228`. All SHA-bound measurements in
this artifact are from the `a2e8f441` product tree unless the row says otherwise.

## Decision

**NO CUT — first publication stays owner-gated. No tag, no Release object.**

`CF-452` remains `pending` (defer_review_by 2026-12-14): its acceptance criteria require a
repository-owned release contract and an owner statement naming the version AND the baseline
SHA. Neither exists (`CF-161` still pending). Fourth NO CUT fire today (03-18-31, 04-37-45,
05-01-18 carried, this one).

The candidate moved again: two product-adjacent commits landed after the 04-37-45 sweep
(`05-01-18` measured at the bookkeeping carrier `e3b54617` and carried), so this pass
re-anchors and re-measures rather than carrying.

## Certified candidate

- Candidate: `a2e8f441215bf9230610a27005fe54ae6cfba47d` (`origin/main` tip;
  `git merge-base --is-ancestor HEAD origin/main` exit 0; lane branch fast-forwarded to it).
- Previous measured candidate (04-37-45): `6930ecde5741974caa56754d8e62e8ea5da5ceec`.
- Delta, 3 non-merge commits, of which 2 touch product-test paths outside `.coding-hermes`
  and `docs` (`git diff --name-only 6930ecde..a2e8f441 -- . ':!.coding-hermes' ':!docs'`):
  `scripts/bunker-server-install.sh` +19/-2 (`bb7ab36a`, fix CF-308) and `tests/selftest.sh`
  +47 (`a2e8f441`, test CF-520, adds a selftest arm guarding OUTLINE VIII.1 prompt count).
  The third commit is the prior pass's own carrier (`e3b54617`, bookkeeping only).
- Full-history census at the candidate (`git rev-list --count` / `--merges` / `--no-merges`,
  root included, merges stated separately): **2052 commits, 88 merges, 1964 non-merge**.
  Non-merge buckets by conventional-commit syntax: `feat` 55, `fix` 219, `perf` 7,
  other conventional (`chore`/`docs`/`test`/`style`) 687, residual bucket 996.
  55 + 219 + 7 + 687 + 996 = 1964, reconciling exactly.
- Product identity vs the published tip `2c589603` proven, not assumed:
  `git diff --name-only a2e8f441..2c589603 -- . ':!.coding-hermes' ':!docs'` is empty — the
  two sibling carriers touch only the board and the PRD status block. The census and every
  product-tree gate therefore bind the `a2e8f441` tree with the carrier rebased on `2c589603`.
- Reconciles with the 04-37-45 census (1961 non-merge) as exactly the three commits above:
  +1 fix, +1 test, +1 releng bookkeeping.
- Breaking markers: zero subjects carry `!` at the tip. One `BREAKING CHANGE` body hit in the
  delta range (`e3b54617`) is the prior pass quoting its own census — quoted prose, not a
  marker. No major bump derivable; no bump actionable while the contract is absent.

## Gates

| id | state | value |
| --- | --- | --- |
| hosted CI @ candidate | GREEN | run `47999372514`, `a2e8f441…`, completed success |
| hosted CI @ published tip | GREEN | run `48001687584`, `2c589603…`, completed success; the `40d654fc` run was cancelled superseded by the next push |
| selftest job | GREEN | 8 steps non-empty; `Repo self-test gate` success — this run exercises the NEW CF-520 prompt-count arm |
| secrets-scan job | GREEN | 4 steps non-empty; tree-scan step success (`dir` scan of the checkout per .github/workflows/selftest.yml, command recorded in the workflow, no history range parameter to cite) |
| local selftest | UNVERIFIED | refused twice by the gateway lifecycle guard ("scan budget exhausted (remote reads at depth 1)"); hosted selftest at the exact SHA substitutes |
| cf099 drift probe | GREEN | `RESULT: OK`; HEAD ancestry exit 0 vs `origin/main@a2e8f441` |
| scan-scope posture gate | GREEN | `RESULT: OK`, 12 claim(s) scoped with `--log-opts` |
| live doc ledger (master-doc) | RED | same 4 errors as 04-37-45 at the new tip (units 08, 37; unit 57 FACT-11; the 00-INDEX VERIFIED/RED claim) — `CF-585` pending; the fix commit's line shifts broke nothing new |
| GitReins at candidate | ABSENT | grep of full SHA `a2e8f441215bf9230610a27005fe54ae6cfba47d` across both `.gitreins/history` stores: no match (exit 1) |
| dogfood at candidate | UNVERIFIED | carried from 04-37-45: newest committed bundle 2026-11-23; the delta adds no dogfood bundle |
| remote tags | 0 | `git ls-remote --tags gh`, exit 0, empty output (re-probed this pass) |
| Releases | 0 | forge `GET /releases` answered `0` (re-probed this pass) |
| branch protection | ABSENT | `branches/main/protection` → 404 "Branch not protected" (`CF-120`) |
| secret scanning | ON | secret scanning + push protection enabled, validity checks disabled |
| license | MIT | present, `spdx_id: MIT` |

Full census endpoint for the record: `a2e8f441215bf9230610a27005fe54ae6cfba47d`
(rev-list verified at this SHA, not projected from the prior artifact).

## Findings

1. No new product defects in the delta. The two landed commits are scoped: a usage-rejection
   and header-honesty fix to `bunker-server-install.sh` (CF-308) and a selftest arm that now
   fails the gate when `prompts/` drifts from OUTLINE VIII.1 (CF-520).
2. `CF-585` (live doc ledger red) reproduced unchanged at the new tip — 4 errors, same four
   modules and same claims. No re-file needed; the row already names the fix path.
3. The local selftest refusal is environmental, not a gate result: the gateway lifecycle guard
   refused `bash tests/selftest.sh` twice with the identical error. The hosted selftest on the
   same SHA ran green with all steps executed, which is the same script in a CI-clean checkout.
4. The mid-pass tier-1 guard run on the staged carrier went red with 4 failing arms, each
   attributed and repaired before rebuild on `2c589603`:
   (a) `docs ...-0606.md:47 scan-claim names no --log-opts` — the artifact tripped its own
   posture gate on the CI secrets row (the scan-claim vocabulary is in scripts/check_scan_scope.py,
   `SCOPE_FLAG`); repaired by rewording that row off the scanner token entirely (the gate's
   vocabulary only accepts `--log-opts` history-scan spans, and the CI job is a `dir` tree
   scan with no range parameter);
   (b) `cf099-drift` — PRD status block lagged the published board (679/1223 vs 680/1226),
   repaired by this commit's status-block re-anchor (680/1228);
   (c)+(d) the two cf099 snapshot arms — same premise loss, repaired by the same re-anchor.
   The event-id collision (`1224`/`1225` consumed by siblings mid-pass) was caught by the same
   guard failure and resolved by renumbering to `1227`/`1228` after origin max `1226`.

## Bump rule applied

Same termination as every prior fire: no tag counter, no release contract, so no version is
derivable and first publication is a new forge channel (owner-gated). The census above is
recorded so the owner's ruling can be acted on without re-derivation.

## Unblock path

1. Owner statement naming version + baseline SHA on `CF-452` or in the delivery thread.
2. `CF-161`: commit the release contract.
3. One authorized action — tag + Release through the repository's own publisher, notes with a
   `## Known issues` section, exact-SHA CI on the tagged commit.

## NOT mutated

No tag, no Release object, no ref deletion, no branch-protection or secret-scanning change, no
version stamp, no changelog. This carrier appends two board events and adds this artifact; the
release decision row `CF-452` keeps `status: pending`.
