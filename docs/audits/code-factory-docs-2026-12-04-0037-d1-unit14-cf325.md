# code-factory-docs-2026-12-04-00-37-34 — delivery 1: unit 14's defect register falsified by CF-325

Tick: `code-factory-docs-2026-12-04-00-37-34` (first delivery; no prior tick key, receipt or record).
Audited tip: `2863721f48f49227c126da233dab3b25a0856cc9` (origin/main at measurement time; unit 14 and
`scripts/github-app-token.py` are byte-identical to the previous tip `4a7ab203`, md5-verified, so every
measurement below was taken at `4a7ab203` and re-confirmed unchanged at `2863721f`).
Worktree: a detached lane worktree at the audited tip under this host's scratch root (the CF-050 publish
gate forbids absolute host-home paths in the tree, so the path is named by role, not by address). The
canonical checkout was not modified — it carries foreign staged board rows and superseded doc drafts from
another lane's writer.

## Selection (lane prompt: the largest documentation claim the last week's commits made false)

Window `git log --since=2026-11-27` over `scripts/` + `docs/`. Candidate fixes whose doc surfaces were
already corrected in-commit or by this lane's earlier ticks: CF-193/CF-569/CF-570 (auth gate YAML),
CF-297 (unit 35 + M3), CF-310 (specs/NODE.md), CF-309 (unit 08, CF-573), CF-560 (OPERATIONS + units 04/47),
CF-562 (unit 14 cites it already at :17). Open rows own the rest: CF-574 (unit 36 leg count), CF-576
(install-gitreins locators), CF-577 (install-hermes citations), CF-578/CF-579 (verify-node surfaces,
landed/filed by the sibling delivery of tick 2026-12-03-19-37-20 while this tick ran — see Boundaries).

Unowned and unfixed: `43e5fe40 2026-12-02 17:41:36 -0500` "fix(github-app-token): documented flags parse
as documented, and a mint write failure is a named FAIL (CF-325)" touched `scripts/github-app-token.py`
and `tests/selftest.sh` only — no doc. Unit 14
(`docs/handbook/appendices/units/14-scripts-github-app-token-py.md`) still records three defects as live
that this commit fixed, plus half of a fourth:

- **D-1** — "the documented `--check`/`--manifest` spellings exit 2 with `unrecognized arguments`":
  asserted at unit :41, :85, transcript 15 (:344-376), :507, :529, :593.
- **D-5** — "an unwritable destination is a traceback, not a FAIL": asserted at unit :34, :82,
  transcript 13 (:308-323), :509, :527, :533, :597.
- **D-10 (first half)** — "`--help` shows one subcommand's help": asserted at unit :538, :602.
- **D-11** — "no gate runs this file (`grep -c github-app tests/selftest.sh` = 0)": asserted at unit
  :539, :587, :603.

## Finding 1 (D-5) — the write failure is a named FAIL since 43e5fe40

Code at the audited tip (`scripts/github-app-token.py:629-634`): the `write_private(out, ...)` call is
wrapped in `try/except OSError` and prints `  FAIL  token — cannot write <path> (<err>)` then
`GITHUB APP TOKEN: FAIL (1) — nothing written`, exit 1. `write_private` itself is at :663 with
`os.makedirs` at :667.

Before/after probe (same offline-stub pattern as the committed selftest arm "github-app 4": the minter's
`load_rsa_key`, `check_key_file`, `mint` and `api` are replaced, so no network and no real key; the
destination's parent is a regular file, so `makedirs` must fail even as root):

    pre-fix blob (43e5fe40^:scripts/github-app-token.py):  rc=1, 1 Traceback, 0 "FAIL  token" rows
    audited-tip blob:                                      rc=1, 0 Tracebacks,
      "  FAIL  token — cannot write <block>/token ([Errno 17] File exists: '<block>')"
      "GITHUB APP TOKEN: FAIL (1) — nothing written"

The unit's own check-14 command re-run at the tip (stubbed minter, `--out /proc/self/nope/token`):

    rc=1
      FAIL  token — cannot write /proc/self/nope/token ([Errno 2] No such file or directory: '/proc/self/nope')
    GITHUB APP TOKEN: FAIL (1) — nothing written

What stays true (kept in the correction): the token is minted before the write, so a failed write orphans
a live installation token server-side; it dies within the hour. What is dead: "traceback", "nothing
catches it", "no named FAIL", "the only traceback".

## Finding 2 (D-1) — the documented one-flag spellings parse and run since 43e5fe40

The shim (`scripts/github-app-token.py:763-773`) now removes the flag it consumed: `--manifest` →
`manifest`, `--jwt` → `jwt`, `--out`/`--if-older` → `token`, anything else → `check` with the `--check`
token dropped; `-h`/`--help` are left to argparse. Measured at the tip (same stub driver):

    --check --env-file <app.env> --repo owner/repo   rc=0, full check row set (key, mint, 3 permissions, coverage)
    --manifest --name fixture-app                    rc=0, manifest JSON emitted

Unchanged arms (still true, re-measured): `bogus` → rc=2 `invalid choice`; `--if-older abc` → rc=2
`invalid int value: 'abc'` (real script, no stub needed — both fail at parse).

## Finding 3 (D-10, first half) — `--help` shows the whole interface

Real script, no stub: `python3 scripts/github-app-token.py --help` → rc=0,
`usage: github-app-token.py [-h] {check,token,manifest,jwt} ...` with all four subcommands described;
`-h` identical. The second half of D-10 is still true and is kept: `manifest --org` is parsed
(`scripts/github-app-token.py:755`) and never read (`grep -n 'args.org' scripts/github-app-token.py`
returns no read; `cmd_manifest` at :683 never touches it).

## Finding 4 (D-11) — a gate runs this file since 43e5fe40

    $ grep -c 'github-app' tests/selftest.sh        # was 0 over 3657 lines when the unit was written
    43
    $ wc -l tests/selftest.sh
    10628 tests/selftest.sh
    $ grep -n 'section github-app mint CLI' tests/selftest.sh
    677:say "  section github-app mint CLI (CF-325)"

The section (tests/selftest.sh:677-760) runs 8 arms against a stubbed minter: 1 `--check` runs the check
path, 2 `--manifest`/`--jwt` select their subcommand, 3 `--if-older` rejects junk before a young file can
skip, 4 unwritable destination gives a FAIL row without traceback, 5 the red control (a reverted shim
must fail arm 1), 6-8 the CF-562 key-validation arms. The suite is the commit-time gate (pre-commit hook
+ `gitreins task complete` tier-1), so the module now has the fixture the register entry asked for.

## Fix applied by this delivery

Unit 14 only. Every sentence that asserted D-1/D-5/D-10(help)/D-11 as live now records the fix, names
`43e5fe40` (CF-325) and cites the current code lines; the two transcripts (13, 15) are replaced with the
re-measured outputs above; the register entries are marked FIXED with the still-true halves kept (D-5's
orphaned-token warning, D-10's `--org` half); the header's Revision/Status rows name the re-measurement.
Line citations inside the rewritten sentences are re-pointed at the audited blob; the unit's remaining
citations are NOT re-derived here (see Boundaries).

## Boundaries / unverified

- **Locator drift beyond this row's scope.** The unit carries 177 distinct
  `[scripts/github-app-token.py:NNN]` citations measured at `6eea792` (2026-11-05); CF-325 and CF-562
  added ~27 lines, so most citations below the import block are shifted (e.g. :639-640 for `makedirs`,
  actually :667). Filed as a follow-up row (full unit-14 re-derivation, the CF-573/unit-08 shape). The
  citations inside the sentences this delivery rewrote ARE re-pointed.
- **Pre-existing residual, not this row:** unit :511 still says "which is exactly how D-4 stays invisible"
  although D-4 was fixed by CF-319 (the register at :532 says so). Noted for the follow-up row.
- **Sibling collision, disclosed.** While this tick ran, delivery 5 of tick
  `code-factory-docs-2026-12-03-19-37-20` (session c7d6e04b) was live in its own scratch worktree: it
  committed `2863721f` (CF-578, OPERATIONS.md verify-node enumeration) and pushed it mid-way through this
  delivery, then ran its judge. This delivery shares no file with it (unit 14 vs OPERATIONS.md), re-based
  onto `2863721f`, and re-verified its two subject files byte-identical across the rebase. The canonical
  checkout's foreign staged rows (CF-561 writer-mutex work) are untouched and unverified here.
- **No live GitHub call was made** — same boundary as the unit itself: the mint is stubbed, so "GitHub
  accepts the token" stays the code's assertion, not a measurement. The probes above are T3 (the real
  module executed end-to-end through `main()` with only the network boundary replaced); the committed
  selftest section plus the tier-1/tier-2 gates cover the script itself.

## Gates (run in the worktree after the unit-14 edit)

- `grep -c 'FileNotFoundError' docs/handbook/appendices/units/14-scripts-github-app-token-py.md` → 1
  (the D-5 register entry's `was:` history); `grep -c 'unrecognized arguments' <unit>` → 2 (the D-1
  register entry's and §6 item 1's `was:` history); `grep -cE 'BROKEN — defect(s)? D-(1|5)\b' <unit>` → 0;
  `grep -c 'no gate runs this file' <unit>` → 0; `grep -c 'traceback instead of a named FAIL' <unit>` → 0.
- `python3 scripts/master_doc_check.py --repo . --only 14- --strict` → `14-scripts-github-app-token-py.md
  VERIFIED ok`, `MASTER-DOC: PASS` (1 module, 0 errors, 0 warnings).
- The lane's own acceptance re-run against the edited tree: `probe-cf325.sh` → pre-fix blob rc=1 with 1
  traceback and 0 FAIL rows, tip blob rc=1 with 0 tracebacks and the named FAIL + verdict lines;
  `probe-usage.sh` → `--help`/`-h` rc=0 naming all four subcommands, `bogus` rc=2 invalid choice,
  `--if-older junk` rc=2 invalid int, `--check` rc=0 full row set, `--manifest` rc=0 manifest JSON,
  `grep -c 'github-app' tests/selftest.sh` = 43. Outputs unchanged by the doc edit (doc-only change).
- Tier-1 full suite under the commit-time guard and the gitreins judge; logs named in the close note.

## Markers

ch:trace row=CF-580 spec=docs/handbook/appendices/units/14-scripts-github-app-token-py.md wave=none:serial-tick test=none:doc-audit-no-arm doc=docs/handbook/appendices/units/14-scripts-github-app-token-py.md prompt=none:ephemeral-brief evidence=docs/audits/code-factory-docs-2026-12-04-0037-d1-unit14-cf325.md witness=none:doc-audit-no-external-witness verdict=none:open-finding commit=none:open memory=/code-factory/tick/docs/2026-12-04-0037

## Re-judge round (verdict b9372656, FAIL → fixed)

The first tier-2 judge graded 340773cf and FAILED the row on two present-tense
leftovers outside the register — the same miss class as the sibling's
OPERATIONS.md:236:

1. unit :91 — check 23's title still said "Nothing in the repository's gate
   touches this file" (D-11's premise as a live label). Rewritten: the gate
   covers the file; the eight github-app arms run from the mint CLI section
   (grounded in the guard log of the impl commit).
2. unit :500 — the observable-output table associated
   `GITHUB APP TOKEN: FAIL (1) — nothing written` with "key or mint failure"
   only, omitting the write-failure arm the CF-325 wrap added
   (scripts/github-app-token.py:629-633). Rewritten: key, mint or write
   failure, citations re-pointed to :607, :624 and :629-633.

While there, check 24 and transcript 20 were re-measured: the documented
invocation `master_doc_check.py docs/master --only 14- --strict` fails at this
tree ("no master doc root"); the working form is `--repo .`, and the ledger now
holds 13 facts (was 10). Both rows and the transcript carry the 2026-12-04
re-measurement.

Fresh gate after the fixes: `python3 scripts/master_doc_check.py --repo . --only 14- --strict`
prints `14-scripts-github-app-token-py.md VERIFIED ok`, `13 fact(s) in the
ledger`, `MASTER-DOC: PASS`, exit 0 (transcript 20 in the unit).
