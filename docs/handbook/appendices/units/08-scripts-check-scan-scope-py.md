# 08. scripts/check_scan_scope.py

| Field | Value |
|---|---|
| Path | `~/code-factory/scripts/check_scan_scope.py` — 248 lines [scripts/check_scan_scope.py:1] |
| Repository | `code-factory` [scripts/check_scan_scope.py:1] |
| Revision | `8f133661` — the `origin/main` tip every locator below was measured against; the file's own last-touching commit is `31cffec7` (2026-12-01, "feat(check_scan_scope): claim token case-insensitive; --log-opts parsed from a gitleaks code span (CF-309)"), introduced by `5794a492` (CF-163 AC3) |
| Status | **VERIFIED — 207 locators, all resolve; facts cited** |

## 1. Purpose and why it matters

### Commit-gate secrets scanner boundary (CF-341)

This posture checker never performs a scan, and no file in this repository produces
the pre-commit secrets row. That row comes from the external GitReins guard
(`gitreins guard`, engine `0.17.0` at pin `d3015c4a`), which owns **two** scanners and
picks between them at run time:

| Scanner | What it is | Runs when | Coverage |
|---|---|---|---|
| `gitleaks` | the real scanner, a separate binary | always tried first: the guard spawns `gitleaks protect --staged --source . --verbose --no-banner [--config .gitleaks.toml]` and lets `PATH` resolve the program (gitreins `engine/guard_manager.py`, lines 2586-2611) | full rule corpus and entropy detection, at the scope `.gitleaks.toml` derives here |
| the built-in fallback | `_builtin_secrets_scan()`, in-process Python (gitreins `engine/guard_manager.py`, line 2922) | the `gitleaks` exec raises `FileNotFoundError` (`:2693-2713`) or any other exception (`:2714-2715`); under `--full` at `:2786-2802` | a fixed provider-pattern table only, with the skips listed below |

The expected path is a hint, not the resolution rule. On that `FileNotFoundError` the
guard names the operator's `$HOME/go/bin/gitleaks` —
`expected = os.path.join(os.path.expanduser("~"), "go", "bin", "gitleaks")`, gitreins
`engine/guard_manager.py`, line 2697, repeated at `:2788` — prints `gitleaks not found
at expected path … using the built-in secrets scanner instead` with an install hint
(`:2699-2704`), records `GITLEAKS_SCANNER = SCANNER_NOT_RUN` (`:2712`), and the
console row then reads `✓ secrets — clean (builtin cross-check; gitleaks not on PATH)`.
The path is `$HOME`-relative, so it is host-specific by construction: on a bunker agent
the same code prints that agent's own home path, not this one. And it is *not* how the
guard finds the scanner — the guard execs a bare `gitleaks` and relies on `PATH`
carrying it, which is why the hint names where a `go install` would have put it.

Why that path is written `$HOME`-relative here and not expanded: §61's publication
gate (`cf050_publish_gate`, [tests/selftest.sh:8953-8980]) refuses any absolute
host-home path in the published tree with a baseline of zero, board and evidence
excluded — measured, not assumed: an expanded spelling in this file turns the suite
red with `  FAIL  publish paths — baseline 0, current 1; paths:
docs/handbook/appendices/units/08-scripts-check-scan-scope-py.md`. CF-341's own
acceptance command greps this file for the expanded literal, so the two criteria are
mutually exclusive; the `$HOME` form is the one the guard itself derives, and it keeps
the suite green.

What the fallback cannot detect, read off its source rather than asserted: it skips
documentation outright — any path containing `.memory-bank/`, `docs/`,
`CONTRIBUTING.md`, `SECURITY.md`, or ending `.md` (`:3100-3104`) — skips every test
file (`_is_test_file`, `:3111`), skips any content over 1 MB (`:3129`, `:3135`),
honours `.gitleaks.toml` `[allowlist] paths` (`:3091`), and matches only a fixed table
of whole-word provider patterns: OpenSSH/RSA/EC/PGP private keys, `ghp_`/`gho_`,
`glpat-`, `sk-`, `AKIA…`, AWS secret keys, `AIza…`, `dop_v1_`, `sk_live_`/`rk_live_`,
Azure `AccountKey`, `xox[baprs]-`, and generic api_key/JWT/password/token shapes.
There is no entropy check and no rule corpus. A secret that is none of those shapes,
is split across a line break, is base64 or otherwise encoded, or lives in a `.md`
file, a test file or a >1 MB artifact is invisible to it — which is exactly the
content the real scanner exists to catch. A clean fallback row means "the shapes it
knows are absent", never "no secret is present", and a scope `RESULT: OK` says even
less: only that the allowlist block matches `git status --ignored`.

What this repository now does about it, and what it cannot do. `scripts/gitleaks_scope.py`
owns the tier-1 scope, so it is where the boundary is stated in code: when `gitleaks`
is not on `PATH` — the same test the guard's exec makes — every `--write` and
`--check` run prints a WARN naming the guard's expected install path and the
fallback's blind spot, before its own verdict
[scripts/gitleaks_scope.py:111-136] [scripts/gitleaks_scope.py:493-497]. Exit
statuses are unchanged, because CF-307's rule still holds: a scope can be in sync
while the scanner is not installed, and an absent scanner must be visible without
blocking a commit. What an in-repo change cannot do is rewrite the pre-commit row
itself: the degradation is emitted by the external guard, so this repository can now
make the condition loud on the scope route and name the expected path, but the
`✓ secrets — clean (builtin cross-check …)` row stays as it is until the producer
changes. That upstream change is still owed; §6 carries it as a live defect.

CF-341 verification (measured 2026-12-11, worktree of `9e3d76d3`, Python 3.14.9,
user `kara`):

| # | Check | Command | Result |
|---|---|---|---|
| 1 | Absent scanner -> WARN naming the expected path, scope still `OK`, rc 0 | `PYTHONDONTWRITEBYTECODE=1 python3 -B tests/test_scan_scope.py` (arm `test_a_…`) | **PASS** — `WARN  gitleaks-scope: gitleaks is not on PATH … expected install path <fixture home>/go/bin/gitleaks`, then `RESULT: OK` |
| 2 | Green control: scanner on `PATH` -> no WARN | same suite, arm `test_c_binary_on_path_is_silent` | **PASS** — no `WARN` in the output |
| 3 | Scanner at the expected path but off `PATH` -> still a WARN (the guard execs from `PATH`) | same suite, arm `test_b_…_off_path_still_warns` | **PASS** |
| 4 | RED control: the same fixture under the pre-fix source prints no WARN | same suite, arm `test_d_pre_fix_source_reads_clean_with_no_warn`, which loads `9e3d76d3:scripts/gitleaks_scope.py` | **PASS** — old code: `RESULT: OK`, no `WARN`; new code on the identical tree: WARN |
| 5 | RED control out-of-band: revert only the emission on the real tree | `scanner_warning` replaced by a no-op, then `main(["--check"])` at the repo root | **PASS** — reverted run fails arm 1's assertion (`AssertionError`), live run satisfies it; the bytes are the only difference |
| 6 | The suite really runs these arms | `grep -n test_scan_scope tests/selftest.sh` | [tests/selftest.sh:2328] invokes the file, so a green run covers arms 1-4 |
| 7 | Nothing here blocks a commit | exit status of every arm above | rc 0 in all four: the WARN is a row, not a failure |

Two limits worth stating plainly. First, the WARN samples *this* process's `PATH`; a
hook that runs with a different `PATH` can still fall back silently, so the WARN is
evidence about the scanner's availability, not proof of which scanner ran — only the
guard's own row in `.gitreins/history/` carries `SCANNER_NOT_RUN`. Second,
`python3 scripts/gitleaks_scope.py --check` exits 1 in this worktree for a reason
that predates CF-341: the derived set and the committed block disagree on
`.ruff_cache/`, and the pre-fix source (`git show 9e3d76d3:scripts/gitleaks_scope.py`)
prints the identical `FAIL … not the derived set in derived order`. That drift is
`.gitleaks.toml` business, not this unit's, and `--write` is the recorded remedy.

- What it is: a **posture-doc gate**, not a scanner. It never runs a scan, never shells out and never opens a socket: the only I/O is one directory listing per surface plus `read_text` on the files it polices [scripts/check_scan_scope.py:109-188]. Its rule, restated from the module docstring [scripts/check_scan_scope.py:2-28]: a line that names the scanner — the bare token `gitleaks`, any case, so `Gitleaks` counts but a config path such as `.gitleaks.toml` or an artifact name such as `cf-master-gitleaks.json` does not — is a claim, and a claim is satisfied only by a real command: an inline code span whose **first shell token** is `gitleaks` (case-insensitive) and which also carries an `--log-opts` or `--log-opts=<range>` token [scripts/check_scan_scope.py:72] [scripts/check_scan_scope.py:75] [scripts/check_scan_scope.py:86-88] [scripts/check_scan_scope.py:91-106].
- The scope it declares, and only this scope: every file matching `code-factory-releng-*.md` directly inside `docs/audits` (one `os.scandir` listing plus a case-sensitive `fnmatch.fnmatchcase` on the entry name, so exactly one directory depth and no descent) plus the single fixed path `docs/SECURITY-TRIAGE.md` [scripts/check_scan_scope.py:64-66] [scripts/check_scan_scope.py:120-126] [scripts/check_scan_scope.py:144-159]. Nothing else in the tree is read — not `docs/master`, not `README.md`, not `docs/audits/*` under any other file name.
- How a path is judged in or out: membership is decided by the entry **name** at exactly one depth [scripts/check_scan_scope.py:125], and the fixed file is appended only when `os.path.lexists` is true [scripts/check_scan_scope.py:150-152]. A surface the gate cannot read is not an empty surface: a missing, non-directory or unlistable `docs/audits`, a dangling symlink, a non-regular file or an unreadable document raises `UnreadablePath` and exits 2 naming the path and reason [scripts/check_scan_scope.py:78-79] [scripts/check_scan_scope.py:112-130] [scripts/check_scan_scope.py:153-157] [scripts/check_scan_scope.py:177-180]. Plain absence of the optional fixed file is not fatal, but the OK line names it (`not present — not read`) so a reader can tell "not present" from "not read" [scripts/check_scan_scope.py:228-230].
- Why a command-span rule at all: a green scan without a recorded revision range is not a posture claim, because the range is undefined at the claim site. This repo publishes an unrelated `master` lineage — 772 commits, none an ancestor of `main` — and the recorded `gitleaks detect --redact --log-opts="--all"` arm reports 547 findings in 64 commits, all 64 on `master` [docs/audits/code-factory-releng-2026-11-04-CF-163-AC3.md:77]. The same repository therefore reads green on `main` and red on `master`, and only the `--log-opts` value tells a reader which one a green covered [scripts/check_scan_scope.py:22-26]. The earlier substring rule graded prose as compliance and missed capitalised claims; the parsed span is what lets a reader tell which surface a green covered [scripts/check_scan_scope.py:26-28].
- What breaks if this module is ABSENT: the delivery path notices at two suite legs, not one. `tests/selftest.sh` §34 invokes it on the real tree and on scoped/unscoped fixtures [tests/selftest.sh:3084] [tests/selftest.sh:3095] [tests/selftest.sh:3107], and the CF-307 leg runs its surface-resolution unit tests [tests/selftest.sh:2257] [tests/test_scan_scope.py:1]. Thirty-one tracked files name it (`git grep -l check_scan_scope -- . ':!.gitreins' ':!docs/master'`): the script, both suite callers, the board's events and tasks, `docs/ACCEPTANCE-PLAN.md`, `docs/PRD-code-factory.md`, `docs/SYSTEM-MODEL.yaml`, `docs/UNIT-MAP.yaml`, `scripts/master_doc_manifest.json`, seven releng audit docs, this unit and three other handbook surfaces. `.github/workflows/selftest.yml` exists and runs the suite (its own header names `tests/selftest.sh`), so the checker reaches CI through §34, but no workflow and no hook names the checker directly (`grep -rn check_scan_scope .github/ .githooks/ .gitreins/config.yaml` is empty, and the one `pre-commit` hook carries no mention). A doc can still land on `main` with an unscoped `gitleaks` claim carrying no `--log-opts` and only a later suite run will say so. That is not hypothetical: commit `a1c7bb24` added a board bookkeeping table whose two lines carry the literal `gitleaks` with no `--log-opts`, and the published tip went red on its own gate until it was repaired in `89950649` (both commits resolve at this Revision; the `.gitreins/history` patch files the 2026-11-05 revision of this unit cited for them have since been pruned by the judge tooling, so the commits are the durable citation).
- What breaks if it LIES: it cannot tell a run from a shape. The test is a parsed inline code span — first token `gitleaks`, a later `--log-opts` token [scripts/check_scan_scope.py:99-105] — so a perfectly formed `gitleaks … --log-opts="--all"` span that was never executed passes, and a claim count of `0` means the token never matched, not that a scan ran clean (arm G). What it can no longer miss, and did miss before CF-309: a claim spelled `Gitleaks` (arm L, now a violation), a prose sentence stating the flag was *not* passed (arm M, now a violation), and a code span that contains both strings but starts with another command, such as the gate's own `FAIL` row (arm M2, not a claim command). A `RESULT: OK` therefore asserts one narrow thing — *every line naming the scanner carries a scope-naming command span* — and never that a scan ran at that scope. Putting it plainly: this module's green is a **shape** check on prose, and a reader who treats it as a scan attestation is over-reading it.
- Who consumes the verdict: `tests/selftest.sh` §34 asserts the real tree is green, that a fixture with the bad form exits 1 with the named row, and that the same fixture passes once the scope is named in a span [tests/selftest.sh:3083-3114]; the CF-307 leg asserts the surface-resolution unit tests pass [tests/selftest.sh:2253-2261]. The governance row for §34 names board `CF-163` AC3 [docs/ACCEPTANCE-PLAN.md:204]; the board row itself is `.coding-hermes/board/tasks.jsonl:138`, cited by id because the board is append-only [docs/handbook/appendices/units/_facts.md:29] (fact: FACT-09).

## 2. Dependencies and library contracts

### 2a. Runtime dependencies

| Dependency | Version | Where it must exist | Absence detected by |
|---|---|---|---|
| `python3` | measured 3.14.9 here; the source is 3.7+ by construction (every annotation is a string under `from __future__ import annotations` [scripts/check_scan_scope.py:54], including the `str \| None` and `list[str]` forms [scripts/check_scan_scope.py:91] [scripts/check_scan_scope.py:131]) | Any host that runs the suite or a foreman gate; invoked as `python3 -B` by both suite callers [tests/selftest.sh:3084] [tests/selftest.sh:2257] | The invocation exits 127/2 and §34 arm 1 reports `  FAIL  posture docs scan-scope checker not green (exit N)` [tests/selftest.sh:3088] |
| A readable repo tree with `docs/audits` | n/a | The root argument, or the directory containing `scripts/` [scripts/check_scan_scope.py:207-210] | Missing root → `RESULT: FAIL (unreadable path)`, exit 2 [scripts/check_scan_scope.py:211-214]; missing/unreadable `docs/audits` → `UnreadablePath`, exit 2 [scripts/check_scan_scope.py:112-130] (measured, §3 arms 21-22 and 8) |
| No binary, no network, no database | — | — | Verified by reading the whole file: imports are `argparse`, `fnmatch`, `os`, `re`, `stat`, `sys`, `pathlib` [scripts/check_scan_scope.py:56-62]; `os` is used only for `scandir`/`stat`/`lexists`/`readlink` [scripts/check_scan_scope.py:112-156], and `grep -nE 'environ\|getenv\|subprocess\|socket\|urllib\|requests' scripts/check_scan_scope.py` returns nothing. The claim token is a compiled regex, so the tool being checked need not be installed [scripts/check_scan_scope.py:72] |

### 2b. Library contracts

| Import | Provider | Contract relied on | If it changes |
|---|---|---|---|
| `__future__` [scripts/check_scan_scope.py:54] | stdlib | `annotations` only — annotations stay unevaluated strings | Nothing at runtime; the module still imports and runs |
| `argparse` [scripts/check_scan_scope.py:56] | stdlib | One optional positional, `nargs="?"`, `default=None`, no sub-commands and no flags [scripts/check_scan_scope.py:200-205]; a second positional is a usage error with exit 2 [scripts/check_scan_scope.py:206] | The `default=None` arm is what makes the root script-relative; a required positional would break every caller that passes no argument [tests/selftest.sh:3084] |
| `fnmatch` [scripts/check_scan_scope.py:57] | stdlib | `fnmatchcase` is case-sensitive and matches the entry **name** only, so `*` never crosses a directory and never matches a leading dot by accident of case [scripts/check_scan_scope.py:125] | These two behaviours are half the scope definition: a nested doc is invisible (arm H) and a dot-prefixed doc is invisible (arm Y) |
| `os` [scripts/check_scan_scope.py:58] | stdlib | `os.scandir` raises `OSError` on an unlistable directory, which is what makes an unreadable `docs/audits` a fail-closed exit 2 instead of the old glob's silent `[]` [scripts/check_scan_scope.py:120-130]; `os.path.lexists` sees a dangling symlink where `exists` would not [scripts/check_scan_scope.py:112] [scripts/check_scan_scope.py:150]; `os.stat` + `stat.S_ISDIR` type-check the surface [scripts/check_scan_scope.py:114-119]; `os.readlink` names the target in the dangling-symlink message [scripts/check_scan_scope.py:136-137] | `scandir` swallowing `EACCES` again would reopen defect 1; `lexists` replaced by `exists` would reopen defect 2 |
| `re` [scripts/check_scan_scope.py:59] | stdlib | `CLAIM_RE` with `re.IGNORECASE` and token-boundary lookarounds [scripts/check_scan_scope.py:72]; `CODE_SPAN_RE` matching single-backtick inline spans, never fence lines [scripts/check_scan_scope.py:75] | A case-sensitive `CLAIM_RE` reopens defect 4; a span regex that matched fences would let a fenced block satisfy a claim |
| `pathlib` [scripts/check_scan_scope.py:62] | stdlib | `Path.is_symlink` / `Path.exists` / `Path.is_file` for the dangling and not-a-regular-file arms [scripts/check_scan_scope.py:135-139] [scripts/check_scan_scope.py:153-158]; `Path.read_text(encoding="utf-8", errors="replace")` [scripts/check_scan_scope.py:178]; `Path.resolve` (non-strict) for the root [scripts/check_scan_scope.py:208-210] | `read_text` losing `errors="replace"` would crash on arm N's invalid UTF-8 instead of grading the line |
| `sys` [scripts/check_scan_scope.py:61] | stdlib | `sys.exit(main())` — the process status is `main`'s return value [scripts/check_scan_scope.py:247-248]; `0` clean, `1` violation, `2` unreadable or bad argv [scripts/check_scan_scope.py:50-51] | Every caller grades on the status: §34 arm 1 needs 0 [tests/selftest.sh:3085], arm 2 needs 1 [tests/selftest.sh:3096], arm 3 needs 0 [tests/selftest.sh:3108]. A changed meaning of 2 would silently reclassify the unreadable arms |

### 2c. Service contracts (both sides must be named)

| Peer | Direction | Transport | Payload | Other side (file:function) |
|---|---|---|---|---|
| `tests/selftest.sh` §34 | caller → gate | argv (`<repo-root>`) + captured `2>&1` stdout + exit status [tests/selftest.sh:3084] | `python3 -B <root>/scripts/check_scan_scope.py <root>` → text rows | `main()` in the gate [scripts/check_scan_scope.py:191-244]; caller side is the top-level section body, no function [tests/selftest.sh:3083-3114]. The caller asserts the literal line `RESULT: OK` *and* rc 0 [tests/selftest.sh:3085-3086], the regex `^  FAIL  audit-scope: .*:1 gitleaks claim names no --log-opts` *and* rc 1 [tests/selftest.sh:3096-3098], and `RESULT: OK` again on the repaired fixture [tests/selftest.sh:3107-3109] |
| `tests/selftest.sh` CF-307 leg | caller → gate's unit tests | exit status of `tests/test_scan_scope.py` [tests/selftest.sh:2257] | 13 test functions over the surface-resolution arms (unreadable dir, dangling symlink, root one level off, readable-but-empty, unscoped, scoped) | the leg prints `  PASS  scan scope names every surface outcome (unreadable != empty)` [tests/selftest.sh:2258] and fails the suite otherwise [tests/selftest.sh:2260] |
| The posture-doc corpus | gate → docs | file reads, one byte stream per file, `errors="replace"` [scripts/check_scan_scope.py:178] | `docs/audits/code-factory-releng-*.md` and `docs/SECURITY-TRIAGE.md`, line by line [scripts/check_scan_scope.py:64-66] | The docs themselves carry the claims; seven glob files and one fixed file match today, and their twelve `gitleaks` claim lines all name `--log-opts` in a command span (§3 arm 1 reports 12 claims across them) |
| Operator / foreman CLI | operator → gate | argv + exit status | `python3 scripts/check_scan_scope.py [<repo-root>]` [scripts/check_scan_scope.py:47-48] | The module's own usage block [scripts/check_scan_scope.py:47-51]; the historical CF-163 evidence rows call it in exactly this form [docs/audits/code-factory-releng-2026-11-04-CF-163-AC3.md:58-59] |
| Governance | row → gate | none — a named link | board `CF-163` AC3 ↔ `tests/selftest.sh` §34 | [docs/ACCEPTANCE-PLAN.md:204] names the row and the script as the section's subject; the board row is appended at [.coding-hermes/board/tasks.jsonl:138] |

## 3. Verification

All rows below were executed on 2026-12-03 in a detached worktree of `8f133661` (`~/.hermes/cache/scratch/cf-docs-1937/wt`) with Python 3.14.9, as user `kara` (not root, so permission arms are real). The transcript after the table is the literal stdout of one run of the fixture script; `$S` is `<worktree>/scripts/check_scan_scope.py` and `$F` is the scratch fixture root `$TMPDIR/cf573-probes`, with the working directory set to `$F` so each argument is the relative name shown. Absolute scratch paths in the transcript are elided to `$TMPDIR` and `<worktree>`.

Fixture note, because the rows matter: every glob fixture is a **scratch** file named `docs/audits/code-factory-releng-2026-11-03.md` — the same *relative* name as a doc that exists in this repo — because the gate prints only root-relative names, and a purely invented name would make the quoted rows unresolvable to a reader following them. The file read was always the scratch copy under `$TMPDIR`; no repo doc was modified, and the real tree is green (§3 row 1, 12 claims). Arms I, J, K and U create `docs/audits` first: the CF-307 surface resolution checks the audit surface before the fixed file, so without it those arms measure the missing-surface exit instead of the fixed-file behaviour they name.

| # | Check | Command (cwd, argument) | Expected | Last run | Result |
|---|---|---|---|---|---|
| 1 | Real tree, no argument, cwd `/` | `python3 $S` (cwd `/`) | `OK … 12 gitleaks claim(s) name their --log-opts in a command span`, rc 0 — proves the default root is script-relative, not cwd-relative [scripts/check_scan_scope.py:207-210] | 2026-12-03 | **PASS** |
| 2 | In scope, compliant claim | `$S A` | 1 claim, rc 0, and the OK line names the absent fixed file `(docs/SECURITY-TRIAGE.md not present — not read)` [scripts/check_scan_scope.py:228-230] | 2026-12-03 | **PASS** |
| 3 | In scope, bad form on line 1 | `$S B` | one row naming `…md:1`, `RESULT: FAIL (1 violation(s))`, rc 1 [scripts/check_scan_scope.py:221-227] | 2026-12-03 | **PASS** |
| 4 | Five violations over both surfaces | `$S O` | five rows, sorted by path then line — `docs/SECURITY-TRIAGE.md:1, :2` before `docs/audits/…:2, :3, :4`. The fixture's third glob line (`gitleaks two --log-opts="--all"` as bare prose, no code span) was compliant under the substring rule and is a violation under the span rule — the fifth row [scripts/check_scan_scope.py:99-105] [scripts/check_scan_scope.py:187] | 2026-12-03 | **PASS** |
| 5 | Fixed file is a directory | `$S I` | `docs/SECURITY-TRIAGE.md is not a regular file`, rc 2 [scripts/check_scan_scope.py:156-157] | 2026-12-03 | **PASS** |
| 6 | Scandoc mode 000 | `$S S` | `unreadable (Permission denied)`, rc 2 — fail closed on a per-file read error [scripts/check_scan_scope.py:177-180] | 2026-12-03 | **PASS** |
| 7 | Glob hit is a broken symlink | `$S W` | `is a dangling symlink (-> …)`, rc 2 [scripts/check_scan_scope.py:135-137] | 2026-12-03 | **PASS** |
| 8 | `docs/audits` is mode 000 | `$S T` | `…/docs/audits unreadable (Permission denied)`, rc 2 — `os.scandir` raises where `Path.glob` used to return `[]`; **was defect 1, fixed by `b52df08a`** [scripts/check_scan_scope.py:120-130] | 2026-12-03 | **PASS** (fail closed) |
| 9 | Fixed file is a dangling symlink | `$S J` | `docs/SECURITY-TRIAGE.md is a dangling symlink (-> …)`, rc 2 — **was defect 2, fixed by `b52df08a`** [scripts/check_scan_scope.py:153-155] | 2026-12-03 | **PASS** (fail closed) |
| 10 | Posture doc, wrong name | `$S G` (`docs/audits/other-posture.md`) | `audit surface read, 0 posture docs (docs/SECURITY-TRIAGE.md not present — not read)`, rc 0 — out of scope by construction, and the message no longer claims there are none | 2026-12-03 | **PASS** (by design) |
| 11 | Posture doc, nested | `$S H` (`docs/audits/archive/…`) | same OK line, rc 0 — the name match does not descend [scripts/check_scan_scope.py:125] | 2026-12-03 | **PASS** (by design) |
| 12 | Posture doc, dot-prefixed | `$S Y` (`docs/audits/.code-factory-releng-hidden.md`) | same OK line, rc 0 — `*` does not match a leading dot | 2026-12-03 | **PASS** (by design) |
| 13 | Empty readable surface | `$S K` | `audit surface read, 0 posture docs (… not present — not read)`, rc 0 — the documented "nothing to police is OK" arm [scripts/check_scan_scope.py:44-45] [scripts/check_scan_scope.py:231-232] | 2026-12-03 | **PASS** (by design) |
| 14 | Claim spelled `Gitleaks`, no span | `$S L` | violation row `:1`, rc 1 — the claim token is case-insensitive and the line carries no compliant span; **was defect 4, fixed by `31cffec7`** [scripts/check_scan_scope.py:72] | 2026-12-03 | **PASS** (caught) |
| 15 | Prose mention of the flag | `$S M` | violation row `:1`, rc 1 — a sentence saying `--log-opts` was *not* passed names the token but is not a command span; **was defect 5, fixed by `31cffec7`** [scripts/check_scan_scope.py:91-106] | 2026-12-03 | **PASS** (caught) |
| 16 | Invalid UTF-8 on a claim line | `$S N` | the violation is still reported, rc 1 — `errors="replace"` keeps the line readable [scripts/check_scan_scope.py:178] | 2026-12-03 | **PASS** |
| 17 | `docs/` symlinked outside the root | `$S E` | violation found, rc 1, row names the **in-root** path `docs/audits/…md:1` — **defect 6, still live** [scripts/check_scan_scope.py:134] | 2026-12-03 | **FAIL (defect 6)** |
| 18 | One glob hit symlinked outside | `$S F` | same: rc 1, in-root name — **defect 6, still live** | 2026-12-03 | **FAIL (defect 6)** |
| 19 | Fixed file symlinked outside | `$S U` | same: rc 1, in-root name — **defect 6, still live** | 2026-12-03 | **FAIL (defect 6)** |
| 20 | Root argument is a symlink | `$S V-link` | rc 1 — `resolve()` makes the root the real directory, the relpaths stay root-relative [scripts/check_scan_scope.py:208] | 2026-12-03 | **PASS** |
| 21 | Root does not exist | `$S does-not-exist` | `… is not a readable directory`, `RESULT: FAIL (unreadable path)`, rc 2 — names the **resolved** path [scripts/check_scan_scope.py:211-214] | 2026-12-03 | **PASS** |
| 22 | Root is a regular file | `$S not-a-dir` | same row, rc 2 | 2026-12-03 | **PASS** |
| 23 | Root one level too deep | `python3 scripts/check_scan_scope.py docs` (real tree) | `…/docs/docs/audits missing — there is no scan surface to read`, rc 2 — a plausible operator typo now fails closed; **was defect 7, fixed by `b52df08a`** [scripts/check_scan_scope.py:112-113] | 2026-12-03 | **PASS** (fail closed) |
| 24 | Two positionals | `$S A B` | argparse usage error, rc 2, and **no `RESULT:` line** [scripts/check_scan_scope.py:206] — **defect 8, still live** | 2026-12-03 | **FAIL (defect 8)** |
| 25 | Capitalised claim, compliant span | `$S L2` (`` `Gitleaks detect --log-opts="--all"` ``) | 1 claim, rc 0 — the first-token test lowercases before comparing [scripts/check_scan_scope.py:101] | 2026-12-03 | **PASS** |
| 26 | `FAIL`-prefixed span naming both strings | `$S M2` (`` `FAIL  audit-scope: … gitleaks claim names no --log-opts` ``) | violation row `:1`, rc 1 — a span whose first token is not `gitleaks` is not a claim command [scripts/check_scan_scope.py:101-102] | 2026-12-03 | **PASS** (excluded) |
| 27 | In-repo red/green gate | `bash tests/selftest.sh` | §34 three arms: `PASS  posture docs name their scan scope`, `PASS  unscoped claim -> FAIL audit-scope`, `PASS  scoped claim -> OK` [tests/selftest.sh:3086] [tests/selftest.sh:3098] [tests/selftest.sh:3109]; CF-307 leg `PASS  scan scope names every surface outcome (unreadable != empty)` [tests/selftest.sh:2258]; whole suite `SELFTEST: PASS`, rc 0 | 2026-12-03 | **PASS** |

Row 24's note: because argparse exits before `main` prints anything, a wrapper that greps for `RESULT:` on an exit-2 invocation sees an empty string rather than a FAIL marker. §34 never passes two positionals, so nothing in the suite depends on the marker being present at rc 2 — but a future caller that does would misread it.

Setup — the fixture script, with only the absolute script path elided and a comment added to each deliberately non-compliant line so that this document stays inside its own rule (`$G` is the scratch name that mirrors the repo doc, `$X` the fixed path):

```
S=<worktree>/scripts/check_scan_scope.py
F=$TMPDIR/cf573-probes
G=docs/audits/code-factory-releng-2026-11-03.md      # name copied from an existing repo doc
X=docs/SECURITY-TRIAGE.md                            # the one fixed file, by real path
SCOPED='| Secrets | `gitleaks detect -c .gitleaks.toml --redact --log-opts="--all"` | clean |'
UNSCOPED='| Secrets | `gitleaks detect -c .gitleaks.toml --redact` | clean |'   # bad form: no --log-opts

chmod -R u+rwX "$F" 2>/dev/null; rm -rf "$F"; mkdir -p "$F"
for d in A B E F G H L M N O S V W Y L2 M2; do mkdir -p "$F/$d/docs/audits"; done
mkdir -p "$F/J/docs" "$F/K/docs" "$F/I/$X" "$F/H/docs/audits/archive" "$F/outside/audits" "$F/outside/files"
mkdir -p "$F/I/docs/audits" "$F/J/docs/audits" "$F/K/docs/audits"
: > "$F/not-a-dir"; rm -rf "$F/E/docs/audits"

printf '%s\n' "$SCOPED"   > "$F/A/$G"
printf '%s\n' "$UNSCOPED" > "$F/B/$G"
ln -s "$F/outside/audits" "$F/E/docs/audits"
printf '%s\n' "$UNSCOPED" > "$F/outside/audits/code-factory-releng-2026-11-03.md"
printf '%s\n' "$UNSCOPED" > "$F/outside/files/real.md"
ln -s "$F/outside/files/real.md" "$F/F/$G"
printf '%s\n' "$UNSCOPED" > "$F/G/docs/audits/other-posture.md"
printf '%s\n' "$UNSCOPED" > "$F/H/docs/audits/archive/code-factory-releng-2026-11-03.md"
ln -s "$F/gone.md" "$F/J/$X"
printf '%s\n' '| Secrets | Gitleaks detected nothing | clean |' > "$F/L/$G"   # bad form: capitalised claim, no span, no --log-opts
printf '%s\n' 'A gitleaks run described in prose: we did not pass --log-opts here.' > "$F/M/$G"
printf '%s\n' '| Secrets | `Gitleaks detect --log-opts="--all"` | clean |' > "$F/L2/$G"
printf '%s\n' 'The gate prints `FAIL  audit-scope: <relpath>:<line> gitleaks claim names no --log-opts` on a violation.' > "$F/M2/$G"
printf '| Secrets | `gitleaks detect` \xff\xfe | clean |\n' > "$F/N/$G"        # bad form: no --log-opts
printf '%s\n' 'clean line' 'gitleaks one' 'gitleaks two --log-opts="--all"' 'gitleaks three' > "$F/O/$G"   # bad form: no code span on the claim lines
printf '%s\n' 'gitleaks fixed one' 'gitleaks fixed two' > "$F/O/$X"   # bad form: no --log-opts
printf '%s\n' 'gitleaks detect' > "$F/S/$G"; chmod 000 "$F/S/$G"                   # bad form: no --log-opts
printf '%s\n' 'gitleaks detect' > "$F/V/$G"; ln -s "$F/V" "$F/V-link"             # bad form: no --log-opts
ln -s "$F/gone.md" "$F/W/$G"
printf '%s\n' "$UNSCOPED" > "$F/Y/docs/audits/.code-factory-releng-hidden.md"
printf '%s\n' 'gitleaks detect' > "$F/outside/files/triage.md"                    # bad form: no --log-opts
mkdir -p "$F/U/docs/audits"; ln -s "$F/outside/files/triage.md" "$F/U/$X"
mkdir -p "$F/T/docs/audits"; printf '%s\n' 'gitleaks detect' > "$F/T/$G"; chmod 000 "$F/T/docs/audits"   # bad form: no --log-opts
```

```
=== real tree, no argument, cwd=/
  OK  audit-scope: 12 gitleaks claim(s) name their --log-opts in a command span
RESULT: OK
rc=0

$ python3 $S A
  OK  audit-scope: 1 gitleaks claim(s) name their --log-opts in a command span (docs/SECURITY-TRIAGE.md not present — not read)
RESULT: OK
rc=0

$ python3 $S B
  FAIL  audit-scope: docs/audits/code-factory-releng-2026-11-03.md:1 gitleaks claim names no --log-opts
RESULT: FAIL (1 violation(s))
rc=1

$ python3 $S O
  FAIL  audit-scope: docs/SECURITY-TRIAGE.md:1 gitleaks claim names no --log-opts
  FAIL  audit-scope: docs/SECURITY-TRIAGE.md:2 gitleaks claim names no --log-opts
  FAIL  audit-scope: docs/audits/code-factory-releng-2026-11-03.md:2 gitleaks claim names no --log-opts
  FAIL  audit-scope: docs/audits/code-factory-releng-2026-11-03.md:3 gitleaks claim names no --log-opts
  FAIL  audit-scope: docs/audits/code-factory-releng-2026-11-03.md:4 gitleaks claim names no --log-opts
RESULT: FAIL (5 violation(s))
rc=1

$ python3 $S I
  FAIL  audit-scope: docs/SECURITY-TRIAGE.md is not a regular file
RESULT: FAIL (unreadable path)
rc=2

$ python3 $S S
  FAIL  audit-scope: docs/audits/code-factory-releng-2026-11-03.md unreadable (Permission denied)
RESULT: FAIL (unreadable path)
rc=2

$ python3 $S W
  FAIL  audit-scope: docs/audits/code-factory-releng-2026-11-03.md is a dangling symlink (-> $TMPDIR/cf573-probes/gone.md)
RESULT: FAIL (unreadable path)
rc=2

$ python3 $S T
  FAIL  audit-scope: $TMPDIR/cf573-probes/T/docs/audits unreadable (Permission denied)
RESULT: FAIL (unreadable path)
rc=2

$ python3 $S J
  FAIL  audit-scope: docs/SECURITY-TRIAGE.md is a dangling symlink (-> $TMPDIR/cf573-probes/gone.md)
RESULT: FAIL (unreadable path)
rc=2

$ python3 $S G
  OK  audit-scope: audit surface read, 0 posture docs (docs/SECURITY-TRIAGE.md not present — not read)
RESULT: OK
rc=0

$ python3 $S H
  OK  audit-scope: audit surface read, 0 posture docs (docs/SECURITY-TRIAGE.md not present — not read)
RESULT: OK
rc=0

$ python3 $S Y
  OK  audit-scope: audit surface read, 0 posture docs (docs/SECURITY-TRIAGE.md not present — not read)
RESULT: OK
rc=0

$ python3 $S K
  OK  audit-scope: audit surface read, 0 posture docs (docs/SECURITY-TRIAGE.md not present — not read)
RESULT: OK
rc=0

$ python3 $S L
  FAIL  audit-scope: docs/audits/code-factory-releng-2026-11-03.md:1 gitleaks claim names no --log-opts
RESULT: FAIL (1 violation(s))
rc=1

$ python3 $S M
  FAIL  audit-scope: docs/audits/code-factory-releng-2026-11-03.md:1 gitleaks claim names no --log-opts
RESULT: FAIL (1 violation(s))
rc=1

$ python3 $S L2
  OK  audit-scope: 1 gitleaks claim(s) name their --log-opts in a command span (docs/SECURITY-TRIAGE.md not present — not read)
RESULT: OK
rc=0

$ python3 $S M2
  FAIL  audit-scope: docs/audits/code-factory-releng-2026-11-03.md:1 gitleaks claim names no --log-opts
RESULT: FAIL (1 violation(s))
rc=1

$ python3 $S N
  FAIL  audit-scope: docs/audits/code-factory-releng-2026-11-03.md:1 gitleaks claim names no --log-opts
RESULT: FAIL (1 violation(s))
rc=1

$ python3 $S E
  FAIL  audit-scope: docs/audits/code-factory-releng-2026-11-03.md:1 gitleaks claim names no --log-opts
RESULT: FAIL (1 violation(s))
rc=1

$ python3 $S F
  FAIL  audit-scope: docs/audits/code-factory-releng-2026-11-03.md:1 gitleaks claim names no --log-opts
RESULT: FAIL (1 violation(s))
rc=1

$ python3 $S U
  FAIL  audit-scope: docs/SECURITY-TRIAGE.md:1 gitleaks claim names no --log-opts
RESULT: FAIL (1 violation(s))
rc=1

$ python3 $S V-link
  FAIL  audit-scope: docs/audits/code-factory-releng-2026-11-03.md:1 gitleaks claim names no --log-opts
RESULT: FAIL (1 violation(s))
rc=1

$ python3 $S does-not-exist
  FAIL  audit-scope: $TMPDIR/cf573-probes/does-not-exist is not a readable directory
RESULT: FAIL (unreadable path)
rc=2

$ python3 $S not-a-dir
  FAIL  audit-scope: $TMPDIR/cf573-probes/not-a-dir is not a readable directory
RESULT: FAIL (unreadable path)
rc=2

=== cwd=docs one level too deep (real tree)
  FAIL  audit-scope: <worktree>/docs/docs/audits missing — there is no scan surface to read
RESULT: FAIL (unreadable path)
rc=2

=== two positionals
usage: check_scan_scope.py [-h] [root]
check_scan_scope.py: error: unrecognized arguments: B
rc=2
```

What the real tree is measured to contain: seven files match the glob and `docs/SECURITY-TRIAGE.md` is appended [scripts/check_scan_scope.py:120-126] [scripts/check_scan_scope.py:144-159]; the twelve claims are `docs/audits/code-factory-releng-2026-11-04-CF-161.md:25`, two in `docs/audits/code-factory-releng-2026-11-04-CF-163-AC3.md` (`:48`, `:77`), `docs/audits/code-factory-releng-2026-11-04-CF-163.md:25`, `docs/audits/code-factory-releng-2026-11-06.md:250`, four in `docs/audits/code-factory-releng-2026-11-14.md` (`:126`, `:127`, `:183`, `:218`), two in `docs/audits/code-factory-releng-2026-11-15.md` (`:143`, `:212`) and `docs/audits/code-factory-releng-2026-12-02.md:117`. `docs/SECURITY-TRIAGE.md` is scanned and contributes zero claims, which is why the count is 12 and not more. The 2026-11-05 revision of this unit counted 8 claims at the same command; the count grew because four releng docs landed since, and the per-file line sets shifted because the CF-309 token no longer counts `.gitleaks.toml`-style config paths or `cf-master-gitleaks.json`-style artifact names as claims [scripts/check_scan_scope.py:68-72] — a claim is still a line that pairs the scanner token with a `--log-opts` command span.

Self-application: the gate polices `docs/audits/`, not `docs/handbook/`, so nothing in this document is in its scope today. The 2026-12-03 revision of this paragraph asserted the file was written to the same rule anyway and that `grep -n gitleaks docs/handbook/appendices/units/08-scripts-check-scan-scope-py.md | grep -v -- --log-opts` printed nothing. Measured on 2026-12-11, both halves were already false: that crude grep prints 18 lines, and the gate's rule is stricter than "the line also mentions `--log-opts`" — prose naming the flag is not a command span — so copying this file to `docs/audits/code-factory-releng-cf341-probe.md` and running the gate over it reports `RESULT: FAIL (60 violation(s))`, most of them the rule prose and quoted gate output in §3 and §5. Widening `AUDIT_PATTERN` to `docs/handbook/` would therefore redden this unit on 60 lines; it is a source change plus a rewrite of the quoted rows, not a one-line edit. The CF-341 boundary section above adds lines that name the scanner without a scope because they describe the scanner's path and blind spot, not a scan's outcome — the token rule cannot tell those apart, which is the rule's declared limit, not a claim of compliance here.

## 4. Metrics emitted

**NONE.** There is no counter, histogram, gauge, exporter, span, duration or log level anywhere in the file: `grep -cE 'logging|logger|metric|counter|prometheus|histogram|time\.' scripts/check_scan_scope.py` returns `0`, and the only `span` hits in the file are the docstring's and comments' prose uses of the word "span" (`grep -cE '\bspan\b'` returns 12, all prose — measured), not instrumentation. The complete output surface is ten `print` calls [scripts/check_scan_scope.py:212-243]. The one number the module does emit is the claim count in its success line [scripts/check_scan_scope.py:239-242] — `12` on this tree, `0` when a doc spelled the token in a form the regex excludes (arm G) — and it is a prose-count, not a measurement of how many scans were run or how many findings exist.

Why none is appropriate: this is a single-shot CLI gate invoked once per suite run over eight files, so there is no rate, queue depth or latency worth instrumenting. The quantity an operator would actually want — how many `gitleaks` claims carrying `--log-opts` were ever checked, how many failed, how often the gate is skipped — is not recorded anywhere: the module writes no file, no store and no state [scripts/check_scan_scope.py:191-244], and the callers keep only the printed rows [tests/selftest.sh:3084-3113]. Dispatch rate, failure counts and liveness are therefore not measurable from this module's own output; they are reconstructable only by re-running it, which is the point of a re-runnable gate [docs/handbook/appendices/units/_facts.md:30] (fact: FACT-10).

## 5. Log lines it can generate

All ten `print` sites, verbatim from source (the `{SCOPE_FLAG}` placeholder in the source expands to the literal `--log-opts`); the module has no level, logger or destination, so every line goes to stdout and is captured by the caller's `2>&1` [tests/selftest.sh:3084].

| Level | Line (verbatim) | Emitted when | Kind |
|---|---|---|---|
| — | `  FAIL  audit-scope: {root} is not a readable directory` | `root.is_dir()` is false after `resolve()` — nonexistent root or a regular file [scripts/check_scan_scope.py:211-212] | **evidentiary** — names the resolved path that failed |
| — | `RESULT: FAIL (unreadable path)` | that case, and again for any `UnreadablePath` [scripts/check_scan_scope.py:213] [scripts/check_scan_scope.py:219] | **evidentiary** — the exit-2 marker; note it does **not** carry a count |
| — | `  FAIL  audit-scope: {exc}` | the surface could not be read: `docs/audits` missing / not a directory / unlistable, a dangling symlink, a non-regular file, or a selected file that fails `read_text` [scripts/check_scan_scope.py:112-130] [scripts/check_scan_scope.py:135-139] [scripts/check_scan_scope.py:153-157] [scripts/check_scan_scope.py:177-180] [scripts/check_scan_scope.py:218] | **evidentiary** — carries the path and the reason (`Permission denied`, the symlink target, the not-a-regular-file case) |
| — | `  FAIL  audit-scope: {relpath}:{lineno} gitleaks claim names no --log-opts` | a line names the scanner and carries no compliant command span [scripts/check_scan_scope.py:182-186] [scripts/check_scan_scope.py:221-224] | **evidentiary** — one row per violation, `path:line` exactly as an editor would open it |
| — | `RESULT: FAIL ({len(violations)} violation(s))` | at least one violation [scripts/check_scan_scope.py:225-226] | **evidentiary** — the count is the number of rows printed above it (measured: 5 rows, `(5 violation(s))`, arm O) |
| — | `  OK  audit-scope: audit surface read, 0 posture docs{missing}` | the surface was read and holds no matching document [scripts/check_scan_scope.py:231-232] | **descriptive** — distinct by measurement from every failure arm: an empty root (arm K), a mis-named doc (G), a nested doc (H) and a dot-prefixed doc (Y) all print this line, and no unreadable surface can reach it |
| — | `  OK  audit-scope: {docs_read} posture doc(s) read, 0 gitleaks claim(s){missing}` | documents were read and none named the scanner [scripts/check_scan_scope.py:233-237] | **descriptive** — a count of zero means the token never matched, so no `--log-opts` span was required of any line |
| — | `  OK  audit-scope: {claims} gitleaks claim(s) name their --log-opts in a command span{missing}` | at least one claim, no violations [scripts/check_scan_scope.py:238-242] | **descriptive** — the count is the number of claim-token lines that carried a compliant span |
| — | `RESULT: OK` | clean run, exit 0 [scripts/check_scan_scope.py:243] | **evidentiary** for the file set it scanned, **descriptive** about scope — §34 grades on this exact string [tests/selftest.sh:3085] |
| — | `usage: check_scan_scope.py [-h] [root]` + `check_scan_scope.py: error: unrecognized arguments: B` | argparse rejected the argv before `main` ran [scripts/check_scan_scope.py:192-206] | **evidentiary** — stderr, exit 2, and no `RESULT:` line at all (arm 24) |

Consumer-side rows that quote it: `  PASS  posture docs name their scan scope`, `  PASS  unscoped claim -> FAIL audit-scope` and `  PASS  scoped claim -> OK` [tests/selftest.sh:3086] [tests/selftest.sh:3098] [tests/selftest.sh:3109], `  PASS  scan scope names every surface outcome (unreadable != empty)` [tests/selftest.sh:2258], plus `  FAIL  posture docs scan-scope checker not green (exit $rc)` when the first arm breaks [tests/selftest.sh:3088].

## 6. Failure modes

Direction is the module's behaviour as measured, not a preference: **fail closed** means a non-zero exit stops the suite; **fail open** means the run reports `RESULT: OK` while a real violation or a missing surface goes unexamined.

| Failure | Presents as | Direction | Distinguished from | Recovery |
|---|---|---|---|---|
| External pre-commit secrets producer: `gitleaks` absent from `PATH` | a clean secrets row produced by the fallback — `✓ secrets — clean (builtin cross-check; gitleaks not on PATH)` — plus the hint `gitleaks not found at expected path <home>/go/bin/gitleaks — using the built-in secrets scanner instead`, which is logged at debug and carried as `warning` (gitreins `engine/guard_manager.py`, lines 2693-2713) | **live, external** — the producer is not in this repository, so no in-repo change can rewrite that row; the CF-341 scope WARN only makes the same condition loud on the scope route (§1), emitting `  WARN  gitleaks-scope: gitleaks is not on PATH …` with rc 0 [scripts/gitleaks_scope.py:111-136] | the in-repo WARN does not run either scanner and does not inspect the guard's `PATH` — a hook with a different `PATH` can still fall back with no WARN anywhere in this repo | fix the producer to raise the secrets row to WARN and print which scanner ran, then re-run the six logged cases; until then read `SCANNER_NOT_RUN` out of `.gitreins/history/<date>/<run>/` rather than trusting the row text |
| A doc line names a `gitleaks` claim with no compliant `--log-opts` span | `  FAIL  audit-scope: <relpath>:<lineno> …` + `RESULT: FAIL (n violation(s))`, exit 1 [scripts/check_scan_scope.py:221-227] | **fail closed** — the intended case, and the only case that exits 1 | The unreadable arms exit 2 with `RESULT: FAIL (unreadable path)`; a violation run never prints `unreadable` | add the scope as a command span on that line, or drop the claim |
| `docs/audits/` is unreadable (mode 000, ACL, or a mount that went away) | `  FAIL  audit-scope: <path> unreadable (Permission denied)`, exit 2 — `os.scandir` raises where the old `Path.glob` returned `[]` [scripts/check_scan_scope.py:120-130] | **fail closed** — was **defect 1**, fixed by `b52df08a` (CF-307); the 2026-11-05 measurement printed `no posture docs found`, exit 0 | An empty-but-readable surface prints `audit surface read, 0 posture docs` and exits 0 (arm K) | restore the mode; the exit-2 row names the path and reason |
| `docs/SECURITY-TRIAGE.md` is a dangling symlink | `  FAIL  audit-scope: docs/SECURITY-TRIAGE.md is a dangling symlink (-> <target>)`, exit 2 [scripts/check_scan_scope.py:153-155] | **fail closed** — was **defect 2**, fixed by `b52df08a`; the 2026-11-05 measurement dropped the surface silently, exit 0 | Plain absence of the optional file is not fatal and is named in the OK line [scripts/check_scan_scope.py:228-230] | repoint or delete the link |
| A posture doc exists but is not named `code-factory-releng-*.md` in `docs/audits/`, or is nested one level deeper, or is dot-prefixed | `  OK  audit-scope: audit surface read, 0 posture docs …`, exit 0 | **fail open** by construction — the scope is a name pattern at one depth [scripts/check_scan_scope.py:64-65] [scripts/check_scan_scope.py:125]; the **message** half of **defect 3** was fixed by `b52df08a` (it no longer claims there are none), the scope half is the declared design | An in-scope doc with a violation prints a `path:line` row instead | rename the doc into the pattern, or widen the constants (a code change, not a setting) |
| The claim is spelled `Gitleaks` / `GITLEAKS`, or the token is split across a line break | a capitalised claim with no compliant `--log-opts` span is a violation row, exit 1 (arm L) [scripts/check_scan_scope.py:72] [scripts/check_scan_scope.py:101] | **fail closed** — was **defect 4**, fixed by `31cffec7` (CF-309); the 2026-11-05 measurement reported `0 gitleaks claim(s)`, exit 0. A token split across a line break still matches neither line — that half remains | A compliant capitalised claim is counted (`1 gitleaks claim(s) … in a command span`, arm L2) | write the claim as a command span; keep the token on one line |
| The claim line mentions the flag in prose, e.g. stating `--log-opts` was *not* passed | violation row, exit 1 (arm M) — the line names the scanner but carries no command span [scripts/check_scan_scope.py:91-106] | **fail closed** — was **defect 5**, fixed by `31cffec7`; the 2026-11-05 measurement passed it, exit 0 | A span that starts with another command (`FAIL …`) is not a claim command either (arm M2) | put the real command in an inline code span |
| `docs/`, `docs/audits/` or the fixed file is a symlink to a tree outside the root | the violation is found and reported, but the row names the **in-root** path (`docs/audits/…md:1`) although the bytes came from outside the root [scripts/check_scan_scope.py:134] [scripts/check_scan_scope.py:176-186] | **fail open on scope, fail closed on the violation** — the declared roots are silently widened, and the report cannot be used to tell where the file really lives — **defect 6, live** | No message, no marker, no realpath in the output | inspect the tree for symlinks; `find . -type l` before trusting a green or a red |
| The operator points the root one level off (`docs` instead of the repo root) | `  FAIL  audit-scope: <resolved>/docs/audits missing — there is no scan surface to read`, exit 2 (arm 23) [scripts/check_scan_scope.py:112-113] | **fail closed** — was **defect 7**, fixed by `b52df08a`; the 2026-11-05 measurement was a silent green | The green arm on the real tree reports `12 gitleaks claim(s) name their --log-opts in a command span` | pass the repo root, or no argument at all (the default is script-relative [scripts/check_scan_scope.py:207-210]) |
| The root does not exist, or is a regular file | `  FAIL  audit-scope: <resolved path> is not a readable directory` + `RESULT: FAIL (unreadable path)`, exit 2 [scripts/check_scan_scope.py:211-214] | **fail closed** | A violation run exits 1 and carries a count; this carries none | pass a directory |
| A selected file cannot be read (directory in its place, mode 000, broken symlink) | `  FAIL  audit-scope: <relpath> unreadable (<reason>)` or `is not a regular file` / `is a dangling symlink`, exit 2 [scripts/check_scan_scope.py:135-139] [scripts/check_scan_scope.py:153-157] [scripts/check_scan_scope.py:177-180] | **fail closed** — the message names the relpath and the reason | The root-level arm names a directory instead of a relpath | fix the mode or the link |
| The document is not valid UTF-8 | the claim is still found; `errors="replace"` substitutes and the line is tested as text [scripts/check_scan_scope.py:178] | **fail closed on the claim** — no crash, no skip | Nothing: a corrupt line and a clean line are tested identically, so byte corruption elsewhere in the doc is normalized without notice | repair the encoding |
| Two positionals are passed | argparse usage error on stderr, exit 2, and **no `RESULT:` line** [scripts/check_scan_scope.py:206] | **fail closed** by status, but the marker a wrapper greps for is absent — **defect 8, live** | Every other exit path prints a `RESULT:` line | pass one root, or none |

## 7. Environment and settings it reads

There is exactly one setting, and it is argv — the module reads no environment variable, no config file and no credential (measured: `grep -nE 'environ|getenv' scripts/check_scan_scope.py` returns nothing; imports are `argparse`, `fnmatch`, `os`, `re`, `stat`, `sys`, `pathlib` [scripts/check_scan_scope.py:56-62], with `os` used for directory listing and link inspection only).

| Setting | Where read | Default | Effect of missing |
|---|---|---|---|
| `root` positional | `parser.add_argument("root", nargs="?", default=None)` [scripts/check_scan_scope.py:200-205] | `None` → `Path(__file__).resolve().parent.parent`, i.e. the directory above `scripts/` [scripts/check_scan_scope.py:207-210] | The gate scans the tree it lives in, independent of cwd (measured from cwd `/`, arm 1) |
| Relative `root` | `Path(args.root).resolve()` [scripts/check_scan_scope.py:207-208] | resolved against the **caller's cwd** | A relative argument from the wrong directory now fails closed when the surface is missing (arm 23) |
| `AUDIT_DIR` / `AUDIT_PATTERN` | module constants `docs/audits` / `code-factory-releng-*.md` [scripts/check_scan_scope.py:64-65] | fixed in code | Not settable by flag, env or config; widening them is a source change plus a suite run |
| `FIXED_FILES` | module constant `("docs/SECURITY-TRIAGE.md",)` [scripts/check_scan_scope.py:66] | fixed in code | Same; a missing member is named in the OK line, not silently dropped [scripts/check_scan_scope.py:228-230] |
| `CLAIM_RE` / `SCOPE_FLAG` / `CODE_SPAN_RE` | module constants [scripts/check_scan_scope.py:67] [scripts/check_scan_scope.py:72] [scripts/check_scan_scope.py:75] | fixed in code | The rule's grammar is not configurable, which is what makes §34's regex assertions stable [tests/selftest.sh:3096-3097] |
| `-h` / `--help` | argparse [scripts/check_scan_scope.py:192-199] | off | Prints the one-line description naming the rule and CF-163 AC3 |
| Exit status | `sys.exit(main())` [scripts/check_scan_scope.py:247-248] | — | `0` clean [scripts/check_scan_scope.py:243-244], `1` violations [scripts/check_scan_scope.py:225-227], `2` unreadable or bad argv [scripts/check_scan_scope.py:206] [scripts/check_scan_scope.py:211-214] |

No secret, token, path-to-credential, host or URL is read here, so the fleet rule that credentials travel as file paths at mode 600 [docs/handbook/appendices/units/_facts.md:25] (fact: FACT-05) has no surface on this module: the only paths it touches are the root and the files under it.

## 8. Evidence of record

- **Measured 2026-12-03** in a detached worktree of `8f133661` (`~/.hermes/cache/scratch/cf-docs-1937/wt`), Python 3.14.9, user `kara`. The §3 transcript is one run of one script against a fixture tree under `$TMPDIR`, in the arm order printed; the exit codes quoted are the shell's `$?` after each invocation. The pre-CF-309 measurements of 2026-11-05 (at pin `b9f56e6`, 118-line script) are kept in this section's defect register as dated history; the full 2026-12-03 arm set and the citation-resolution log are in `docs/audits/code-factory-docs-2026-12-03-unit08-scan-scope.md`.
- **Gate of record**: `bash tests/selftest.sh` → `SELFTEST: PASS`, rc 0 (run 2026-12-03 in the same worktree), with §34's three arms all PASS (`posture docs name their scan scope`, `unscoped claim -> FAIL audit-scope`, `scoped claim -> OK`) [tests/selftest.sh:3083-3114] and the CF-307 leg PASS (`scan scope names every surface outcome (unreadable != empty)`) [tests/selftest.sh:2257-2261]. The suite's other `FAIL` lines in its log are the negative controls it is designed to print, not failures of the suite.
- **The gate's own red/green history**: CF-163 delivered the script in `5794a492`, and a later bookkeeping commit (`a1c7bb24`) added two lines carrying the literal `gitleaks` with no `--log-opts`, which turned the published tip red on this very gate until the repair in `89950649` restored `RESULT: OK`. All four commits resolve at this Revision; the `.gitreins/history/2026-11-04/*/commit.patch` citations the 2026-11-05 revision carried for the last two were pruned by the judge tooling and no longer resolve anywhere, so the commits themselves are the citation. That is the module doing its job on real material, and it is why the rule is asserted in the suite rather than trusted to reviewers.
- **Delivery provenance**: `5794a492` ("docs(posture): a gitleaks claim must name its scan scope (CF-163 AC3)" — that is, name its `--log-opts`) added the file; `5fc2cbdf` is a ruff-format wrap of the violation `print` [scripts/check_scan_scope.py:221-224]; `b52df08a` (CF-307, 2026-11-07) made every unreadable surface fail closed; `31cffec7` (CF-309, 2026-12-01) replaced the substring rule with the parsed command span and the case-insensitive token. The board row is `CF-163` at [.coding-hermes/board/tasks.jsonl:138]; per the board's append-only rule [docs/handbook/appendices/units/_facts.md:29] (fact: FACT-09) rows are cited by id, and per rule 3 an evidence line must be a re-runnable command rather than a commit message [docs/handbook/appendices/units/_facts.md:30] (fact: FACT-10) — which is why §3 carries commands and exit codes, not assertions.
- **Assertion scope**, unit by unit:

| Unit | Assertion |
|---|---|
| Surface resolution: scandir membership, fixed-file append, fail-closed raises [scripts/check_scan_scope.py:109-159] | **measured** — arms 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 21, 22, 23 |
| Line classification: claim token × command span [scripts/check_scan_scope.py:86-106] [scripts/check_scan_scope.py:181-186] | **measured** — arms 2, 3, 4, 14, 15, 16, 25, 26 |
| Unreadable-file boundary [scripts/check_scan_scope.py:177-180] | **measured** — arms 5, 6, 7 (exit 2 each) |
| Unreadable-**directory** boundary [scripts/check_scan_scope.py:120-130] | **measured** — arm 8 (exit 2); the CF-307 unit tests pin the same arm [tests/selftest.sh:2257] |
| Root resolution (default, relative, symlink, non-directory) [scripts/check_scan_scope.py:207-214] | **measured** — arms 1, 20, 21, 22, 23, 24 |
| Symlink behaviour inside scope | **measured** — arms 7, 9, 17, 18, 19 (no realpath check exists; the exit-1 arms still name in-root paths — defect 6) |
| Sorting and count of the `RESULT:` line [scripts/check_scan_scope.py:187] [scripts/check_scan_scope.py:226] | **measured** — arm 4 prints five rows in path-then-line order and counts 5 |
| Behaviour on Python < 3.7 | **ASSUMED-untested** — no such interpreter exists on this host; the claim rests on `from __future__ import annotations` making every annotation a string [scripts/check_scan_scope.py:54] |
| Windows / case-insensitive filesystems | **not this module's surface** — no caller runs it there; the fnmatch and `relative_to` semantics would differ and nothing here depends on them |

Defects measured while filling this section, with their status at this Revision (`8f133661`). Fixed rows keep their 2026-11-05 pre-fix measurement as dated history:

1. **FIXED 2026-11-07 by `b52df08a` (CF-307).** An unreadable directory was indistinguishable from an empty one: `Path.glob` returned `[]` when `docs/audits` was mode 000, so the gate printed `no posture docs found` and exited 0. Now `os.scandir` raises and the run exits 2 naming the path and reason [scripts/check_scan_scope.py:120-130] (arm 8).
2. **FIXED 2026-11-07 by `b52df08a` (CF-307).** A dangling symlink at the fixed path silently removed that surface (`exists()` false → never appended). Now it raises `is a dangling symlink (-> <target>)`, exit 2 [scripts/check_scan_scope.py:153-155] (arm 9).
3. **PARTIALLY FIXED 2026-11-07 by `b52df08a` (CF-307).** The message half: a readable surface holding no matching document now reports `audit surface read, 0 posture docs` instead of `no posture docs found` [scripts/check_scan_scope.py:231-232] (arms G, H, Y, K). The scope half stands by design: membership is still a file-name pattern at one depth [scripts/check_scan_scope.py:64-65] [scripts/check_scan_scope.py:125], so a mis-named, nested or dot-prefixed posture doc is still not scanned.
4. **FIXED 2026-12-01 by `31cffec7` (CF-309).** The token test was case-sensitive: `Gitleaks` was not a claim and an unscoped capitalised claim (no `--log-opts` span) read as `0 gitleaks claim(s)`, exit 0. The token is now case-insensitive with boundary lookarounds [scripts/check_scan_scope.py:72], and the same fixture exits 1 with a violation row (arm L); a compliant capitalised span is counted (arm L2).
5. **FIXED 2026-12-01 by `31cffec7` (CF-309).** Presence of the flag anywhere on the line used to satisfy the rule, so a sentence stating `--log-opts` was *not* passed passed. A claim is now satisfied only by an inline code span whose first token is `gitleaks` and which carries a `--log-opts` token [scripts/check_scan_scope.py:91-106]; the prose fixture exits 1 (arm M), and a span that starts with another command is not a claim command (arm M2).
6. **LIVE (measured 2026-12-03, arms E/F/U).** Symlinks widen the declared scope silently, and the report cannot say so: a `docs/` or `docs/audits/` symlink (or a symlinked file) outside the root is followed, and the violation row names the in-root path because the relpath is built lexically [scripts/check_scan_scope.py:134]. Nothing in the output distinguishes a finding inside the root from one read outside it.
7. **FIXED 2026-11-07 by `b52df08a` (CF-307).** A root one level off (`docs` instead of the repo root) was a silent green (`no posture docs found`, exit 0). Now the missing surface raises and the run exits 2 (arm 23) [scripts/check_scan_scope.py:112-113].
8. **LIVE (measured 2026-12-03, arm 24).** Exit 2 from argparse carries no `RESULT:` marker: a wrapper that greps `RESULT:` sees an empty string on a usage error [scripts/check_scan_scope.py:206], while every path inside `main` prints one.
