# code-factory-docs 2026-12-03 (second delivery) — verify-node's status body is a per-run mktemp file, not a fixed /tmp path

Tick: `code-factory-docs-2026-12-03-14-37-14` (lane `code-factory-docs`), **second delivery** for
this tick id. The first delivery (memory key `/code-factory/tick/docs/2026-12-03-1437`, record
`488af601`) corrected the auth-gate prose (CF-569, closed on judged run `704ddee5` at `1080e83b`)
and filed CF-570 (handbook unit 17). This delivery names that execution and takes the
next-largest false claim no open row owns.
Base tree: `origin/main` = `08f2cbac6a0ecb6fb03acbb90322f381a459a8a7`.

## The claim the last week's commits made false

Handbook unit 36 (`docs/handbook/appendices/units/36-scripts-verify-node-sh.md`, pinned at
`e7cf075`, 2026-11-05) describes `scripts/verify-node.sh`'s gateway status body as a **fixed,
shared** `/tmp/node-status.json` and presents the stale-body auth-gate race as a live, measured
fail-open defect. Two commits falsified that cluster:

- `4207f68b` (2026-11-08, CF-224) replaced the fixed path with per-run `mktemp` staging
  (`git log -S 'node-status.json' -- scripts/verify-node.sh`: introduced `d948c168`, removed
  `4207f68b`).
- `50a66704` (2026-12-01, CF-271, row `complete`) closed the residual leak: before it, a run that
  died early or on a signal could still leave its body behind for the next run to grade. The
  commit added the EXIT trap plus INT/TERM/HUP routing and the selftest arms that pin all three
  directions. Until this commit the unit's core claim — "a stale body carrying
  `auth_required:true` passes a node that never sent it" — was still reachable through the leak
  path, so the claim's falsification completed inside this tick's window.

At the base tip, `grep -c node-status scripts/verify-node.sh` prints 0 (exit 1).

## Corrections (file:line at `08f2cbac`, all in `docs/handbook/appendices/units/36-scripts-verify-node-sh.md`)

| Where | Before (false at tip) | After |
|---|---|---|
| header, new banner (:10) | — | amendment naming both commits, the corrected sections, and the re-anchoring rule for the remaining `e7cf075` locators |
| §2a `mktemp` row (:35) | "five scratch files" cited at `:108` `:135` `:176` | six call lines stage eight scratch files — the status body `:218` plus seven leg files `:286` `:313` `:359` `:422` `:636`; WARN locator re-anchored to `:328` |
| §2a "a writable `/tmp`" row (:38) | "the status body path is **hard-coded**" `:62` `:72`; unwritable `/tmp` ⇒ `FAIL auth_gate` `:74` | per-run `status_body=$(mktemp)` `:218`, removed on EVERY exit (traps `:219-221`, `rm -f` `:247`), grep reads the same variable `:226`; measured: failed `mktemp` ⇒ `curl -o ""` exits 2 with no code ⇒ `000`/UNVERIFIED branch `:222` `:230`, never a `PASS auth_gate` |
| §4 state-files line (:143) | "`/tmp/node-status.json` … overwritten every run and read once"; "five `mktemp` scratch files, all removed before the verdict" | the body is one per-run `mktemp` file read once and removed on every exit; seven further scratch files across the legs |
| §6c defect row (:235) | "`/tmp/node-status.json` is a fixed, shared path … **fail-open** … `mktemp` is used everywhere else in the file" | marked **FIXED** (staging `4207f68b`, trap `50a66704`, CF-271 `complete`); the pre-fix measurement kept as dated history; the now-behaviour and the pinning selftest arm `:10309` named |
| §7 `TMPDIR` row (:255) | "the five `mktemp` scratch files … **`/tmp` is hard-coded regardless** for the status body" | all eight scratch files honour `TMPDIR`; no path in the file is hard-coded (`grep -c node-status` prints 0) |
| §8 arm note (:265) | the stale-`/tmp/node-status.json` arm "is the §6c race" (present tense) | dated as the pre-fix measurement; the arm's subject no longer exists; the stale-refusal direction is pinned by the CF-271 arm |

## The code path that proves the new statement

`scripts/verify-node.sh` at `08f2cbac`:

- `:218` `status_body=$(mktemp)` — per-run staging (the comment at `:213-217` names CF-271 and the
  concurrency measurement it answers).
- `:219-221` `cf271_status_cleanup()` + `trap … EXIT` + `trap 'exit 143' INT TERM HUP` — removal
  on every exit, including a signal.
- `:222` `code=$(curl -s -o "$status_body" -w '%{http_code}' --max-time 8 "$url" 2>/dev/null); code=${code:-000}`.
- `:226` the `auth_gate` grep reads `"$status_body"` — the same per-run variable.
- `:247` `rm -f "$status_body"` — the normal-path removal.
- `grep -c mktemp scripts/verify-node.sh` → 6 (the count the CF-271 arm pins verbatim);
  `grep -c node-status scripts/verify-node.sh` → 0.
- `tests/selftest.sh:10298-10309` — the CF-271 arm: a pre-seeded stale body at the fixture's
  relocated fixed path is refused (FAIL `auth_gate`, per-run path recorded, stale body untouched),
  the pre-fix control `4207f68b^` still PASSes on the same fixture (the arm can go red), and two
  concurrent runs grade distinct per-run bodies.

## Measured arms (this tick, this tree)

- `TMPDIR=/nonexistent-dir-xyz mktemp` → rc=1, empty stdout, `mktemp: failed to create file via
  template …` on stderr (staged probe, this host).
- `curl -s -o "" -w '%{http_code}' --max-time 3 http://127.0.0.1:1/` → rc=2,
  `curl: option -o: blank argument where content is expected`, no code on stdout — so a failed
  `mktemp` degrades to the `000`/UNVERIFIED branch, never to a graded `auth_gate`.
- `git show e7cf075:scripts/verify-node.sh | grep -c mktemp` → 3 call lines and
  `grep -c node-status` → 2: the unit was true at its own pin; the falsification is the two
  commits above, not an authoring error.
- `python3 scripts/master_doc_check.py --repo . --only 36- --strict` → `MASTER-DOC: PASS`
  (1 module VERIFIED, 0 errors, 0 warnings) before and after the edit.

## Found, not corrected here (named for the board)

- Unit 19 (`19-scripts-install-gitreins-sh.md`): the §2a `pip` row still describes the pre-CF-559
  check (`"$py" -m pip --version`, FAIL text `python3 -m pip is unavailable — run 'python3 -m
  ensurepip --user'`) — falsified by `4c03a29c` (2026-12-02); the §1 `--apply` contract omits the
  `.gitreins/config.yaml` precondition — falsified by `b03fcae0` (2026-12-03, CF-267 fix landed,
  row pending); the §1 "second lie surface" apply-path is closed by the same commit.
- Unit 08 (`08-scripts-check-scan-scope-py.md`): §6 defect rows 4 (case-sensitive token) and 5
  (prose mention satisfies) are both fixed by `31cffec7` (2026-12-01, CF-309); §1's "one sentence"
  rule description understates the parsed-code-span gate.
- Unit 36 §1 "grades six things" — the header comment now lists eight checks (legs 7 and 8 added
  by `0ec9634a` 2026-11-07 and `a3e30926` 2026-11-25, both outside this tick's window); the two
  new legs have no unit rows yet.

## Not measured

- No live node was provisioned; the script's runtime behaviour was read from the published tree
  and the two staged probes above, not from a node run.
- The full-suite gate result is reported in the tick's close-out (section 20 reds are pre-existing
  under CF-566: the arm hardcodes commit `7e76d934`, unreachable from `origin/main` in this
  worktree — `git merge-base --is-ancestor 7e76d934 HEAD` exits 1).

ch:trace row=CF-571 spec=docs/handbook/appendices/units/36-scripts-verify-node-sh.md wave=none:serial-tick test=tests/selftest.sh::cf271-arm doc=docs/handbook/appendices/units/36-scripts-verify-node-sh.md prompt=none:ephemeral-brief evidence=docs/audits/code-factory-docs-2026-12-03-unit36-verify-node.md witness=none:docs-only-correction-no-external-witness verdict=none:open-finding commit=none:open memory=none:recorded-at-closeout
STATUS: PASS
TIER: T3 -- the corrected claims were measured against the published tree (grep counts, locator reads) and the two failure-direction probes were executed on this host; master_doc_check PASS before and after the edit
EVIDENCE: docs/audits/code-factory-docs-2026-12-03-unit36-verify-node.md (this file); corrections table above; `python3 scripts/master_doc_check.py --repo . --only 36- --strict` prints MASTER-DOC: PASS
