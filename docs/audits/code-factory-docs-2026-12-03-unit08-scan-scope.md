# code-factory docs lane — unit 08 scan-scope correction (CF-573)

- Tick: `code-factory-docs-2026-12-03-19-37-20` (docs lane, correction deliverable)
- Row: `CF-573` — "Unit 08 (check_scan_scope) is stale against the CF-309 rewrite: two fixed defects still presented as live, the rule description understated, header pinned to e7cf075"
- Worktree: `~/.hermes/cache/scratch/cf-docs-1937/wt`, detached at `8f133661` (published `gh/main` tip at tick start)
- Date: 2026-12-03, Python 3.14.9, user `kara` (not root, so permission arms are real)

## 1. Selection

`CF-575` was this tick's first-delivery row and is already closed at the published ref (verified: row status complete, `commit_hash` ancestor of `gh/main`, evidence doc present). Of the remaining open docs rows, `CF-573` is the largest claim the week's commits made false: `31cffec7` (2026-12-01, CF-309) rewrote `scripts/check_scan_scope.py` (118 → 248 lines), fixed defect-register rows 4 and 5, and replaced the substring rule the unit still described; `b52df08a` (2026-11-07, CF-307) had already fixed rows 1, 2, 7 and the message half of 3. The unit still pinned `e7cf075` and presented all of it as live. `CF-574`, `CF-576`, `CF-577` name other surfaces and stay open (§7).

## 2. Claims corrected (old statement → new statement → proof)

| # | Old claim (unit @ e7cf075) | New statement | Proof |
|---|---|---|---|
| 1 | Header Revision `e7cf075`, "155 locators" | Revision `8f133661`, 207 locators, all resolve | `git log -1 --format=%h 8f133661`; §4 below |
| 2 | §1: rule is "a line that names the scanner … satisfied when the same line also names `--log-opts`" (same-line substring) | §1: a claim is satisfied only by an inline code span whose first shell token is `gitleaks` (case-insensitive) carrying an `--log-opts` token | `scripts/check_scan_scope.py:72` (`CLAIM_RE … re.IGNORECASE`), `:75` (`CODE_SPAN_RE`), `:91-106` (`scoped_command`, first-token test at `:101`) |
| 3 | §6 row 4: case-sensitive token is a LIVE defect ("Gitleaks … reads as 0 gitleaks claim(s), exit 0") | FIXED by `31cffec7`; same fixture now exits 1; compliant capitalised span counted | arm L (`FAIL … :1 gitleaks claim names no --log-opts`, rc 1) and arm L2 (`OK … 1 gitleaks claim(s)`, rc 0) in §3 |
| 4 | §6 row 5: flag-anywhere satisfies the rule (prose "we did not pass --log-opts" passes) — LIVE | FIXED by `31cffec7`; prose mention is a violation, rc 1 | arm M (`FAIL … :1 …`, rc 1); arm M2 (`FAIL`-prefixed span naming both strings is not a claim command, rc 1) |
| 5 | §6 row 1: unreadable `docs/audits` → silent green — LIVE | FIXED by `b52df08a`; exit 2 naming path and reason | arm T (`…/docs/audits unreadable (Permission denied)`, rc 2); `scripts/check_scan_scope.py:120-130` |
| 6 | §6 row 2: dangling fixed-file symlink silently dropped — LIVE | FIXED by `b52df08a`; exit 2 `is a dangling symlink (-> …)` | arm J, rc 2; `scripts/check_scan_scope.py:153-155` |
| 7 | §6 row 3: message claims "no posture docs found" | PARTIALLY FIXED by `b52df08a`: message now `audit surface read, 0 posture docs (… not present — not read)`; scope half (name pattern, one depth) stands by design | arms G/H/Y/K (rc 0, new message); `scripts/check_scan_scope.py:231-232` |
| 8 | §6 row 7: root one level off → silent green — LIVE | FIXED by `b52df08a`; exit 2 `missing — there is no scan surface to read` | arm 23 (cwd=`docs` on the real tree, rc 2); `scripts/check_scan_scope.py:112-113` |
| 9 | §6 rows 6, 8: symlink widening, argparse rc 2 without `RESULT:` — LIVE | STILL LIVE, re-measured 2026-12-03 | arms E/F/U (rc 1, in-root path names); arm 24 (argparse usage error, rc 2, no `RESULT:` line) |
| 10 | §3: "eight claims" on the real tree; §34 at `tests/selftest.sh:1608-1639`; no `.github/`; CF-163 at `docs/ACCEPTANCE-PLAN.md:141`; `_facts.md` at `:16/:20/:21`; history patches `a257fbd6`/`f09c06d5` cited | twelve claims (four releng docs landed since); §34 at `:3083-3115` + CF-307 leg `:2253-2261`; `.github/workflows/selftest.yml` exists and runs the suite (checker reaches CI through §34, nothing names it directly); CF-163 at `:204`; `_facts.md` FACT-05/09/10 at `:25/:29/:30`; the history patches are pruned — the commits `a1c7bb24`/`89950649` are the durable citation | `python3 scripts/check_scan_scope.py` from cwd `/` (`12 gitleaks claim(s)`, rc 0); `git ls-files .github`; `git cat-file -e` on the patch paths (absent); per-line `sed -n` checks in §4 |

## 3. Defect re-measurement (fixture arms)

Harness: `~/.hermes/cache/scratch/cf-docs-1937/arms.sh`; raw transcript `arms-transcript.txt`; the elided transcript embedded in the unit §3 is `arms-elided.txt` (scratch paths → `$TMPDIR`, worktree → `<worktree>`; 0 host-path leaks). 23 fixture arms plus real-tree, one-level-off-cwd and two-positional arms against the worktree script at `8f133661`. Results: rows in the unit §3 table; every arm's expected and measured output matched. First run had a fixture setup bug (arms I/J/K/U missing `docs/audits`, so they measured the missing-surface exit instead of the fixed-file arm); fixed in the harness and re-run clean — the unit's fixture note discloses this.

## 4. Citation resolution

Checker: `~/.hermes/cache/scratch/cf-docs-1937/citecheck.py` — extracts every `[file:line]` / `[file:a-b]` citation from the corrected unit and asserts the file exists in the worktree and the line is in range. Result: **207 citations, all resolve** (scripts/check_scan_scope.py 129, tests/selftest.sh 33, docs/handbook/appendices/units/_facts.md 10, docs/audits/code-factory-releng-2026-11-04-CF-163-AC3.md 8, .coding-hermes/board/tasks.jsonl 2, docs/ACCEPTANCE-PLAN.md 2, tests/test_scan_scope.py 1, and the unit itself in prose). Content spot-checks (sed -n on the cited line) matched the claim for the rule constants (`:72`, `:75`), the first-token test (`:101`), the relpath (`:134`), argv (`:206`), the OK/FAIL prints (`:232`, `:243`), §34 (`:3084`, `:3098`), the CF-307 leg (`:2258`), the governance row (`docs/ACCEPTANCE-PLAN.md:204`) and FACT-09/10 (`_facts.md:29-30`).

Self-application: `grep -n gitleaks docs/handbook/appendices/units/08-scripts-check-scan-scope-py.md | grep -v -- --log-opts` prints nothing (every line naming the scanner also names the flag). Host hygiene: `grep -c home/kara` on the unit = 0. Metrics claim: `grep -cE 'logging|logger|metric|counter|prometheus|histogram|time\.' scripts/check_scan_scope.py` = 0; the 12 `\bspan\b` hits are docstring/comment prose (measured).

## 5. Suite

`bash tests/selftest.sh` (full, via `gitreins guard` tier-1 tests lane, worktree `~/.hermes/cache/scratch/cf-docs-1937/wt`): **SELFTEST: PASS**, exit 0, wall 621s — guard log `.gitreins/logs/guard-20261203T224643.664673Z.log` (line 1189 `SELFTEST: PASS`, line 22 `[PASS] tests (full) passed=true exit_code=0 wall=621.0s`). §34's three arms and the CF-307 leg are inside that run. Tier-1 overall: DEGRADED PASS (secrets clean; lint skipped — no Python staged, the designed `allow_skips` case per `.gitreins/config.yaml`'s CF-031 comment).

One environmental false red preceded this run and is disclosed: the first guard attempt (log `guard-20261203T223540.305208Z.log`) failed §39 cf099-drift with "PRD status block says 1189 events, published ref origin/main carries 1188" — the worktree's `origin/main` tracking ref was stale at `675d112d` (the live remote was already `8f133661`; verified by `git ls-remote origin main`). `git fetch origin main` healed the tracking ref and the re-run is the PASS above. No repo content was wrong; the arm read a stale local ref.

## 6. What this evidence does not claim

- Defects 6 (symlink scope widening) and 8 (argparse rc 2 carries no `RESULT:` marker) are live behaviour, re-measured, and remain documented as live in the unit's defect register. No code was changed.
- `CF-574` (install-gitreins.sh locators in M5/II/I/V/unit 22), `CF-576` (install-hermes.sh locators in units 17/22/36/39, parts I/V, M5) and `CF-577` stay open for later ticks; nothing here verifies or falsifies them.
- The 2026-11-05 pre-fix measurements are kept in the unit as dated history at pin `b9f56e6`; they were not re-run at the old blob.

ch:trace row=CF-573 spec=docs/handbook/appendices/units/08-scripts-check-scan-scope-py.md wave=none:serial-tick test=none:doc-audit-no-arm doc=docs/handbook/appendices/units/08-scripts-check-scan-scope-py.md prompt=none:ephemeral-brief evidence=docs/audits/code-factory-docs-2026-12-03-unit08-scan-scope.md witness=none:doc-correction-no-external-witness verdict=none:pending-judge commit=none:pending memory=/code-factory/tick/docs/2026-12-03-1937
