# code-factory-docs-2026-12-03-19-37-20 — delivery 5: verify-node bus verdict omission

Tick: `code-factory-docs-2026-12-03-19-37-20` (re-fire; deliveries 1-4 closed CF-569/570/571/573,
filed CF-572/574/575/576/577).
Audited tip: `4a7ab203657c8080c1a22617c3bd744fecd3b9c5` (origin/main == gh/main at measurement time).
Worktree: a detached lane worktree at the audited tip under this host's scratch root (the CF-050
publish gate forbids absolute host-home paths in the tree, so the path is named by role, not by
address). The canonical checkout was not modified — it carries foreign staged board rows
CF-566/567/568 and superseded doc drafts.
Canonical board: `.coding-hermes/board/tasks.jsonl` at the audited tip.

## Finding 1 (CF-578) — OPERATIONS.md:148 enumerates eight graded checks; the script grades nine since ab6be000

Claim under audit (docs/OPERATIONS.md:148, one line; quoted prefix):

    $ grep -n 'for eight checks' docs/OPERATIONS.md
    148:3. Use `scripts/verify-node.sh --agent ID --server NAME --port PORT ...` from the control host for eight checks, in order: (1) agent alive and exec-able; (2) gateway reachable ...; and (8) chat gateway config parsing, zero token-shaped bytes in the node home, and `token_env` resolution. ...

Falsification window: `ab6be000 2026-12-02 20:08:19 -0500` "fix(verify-node): probe the node bus endpoint and fail closed (CF-162)":

    $ git log -S 'bus_reachable' --oneline -- scripts/verify-node.sh
    ab6be000 fix(verify-node): probe the node bus endpoint and fail closed (CF-162)

The new graded verdicts, measured at the audited tip (`sed -n '420,451p' scripts/verify-node.sh`):

- The bus base is parsed out of the node's manifest (`~/.node/node.json`) fetched through
  `bunker exec` during the leg-7 read (`scripts/verify-node.sh:413-441`).
- `:443` — an unreadable manifest or absent/invalid `bus.base` prints `FAIL bus_manifest`.
- `:445` — `<bus.base>/health` is probed from the control host with `--max-time 8`.
- `:448` — a 2xx answer prints `PASS bus_reachable`.
- `:449-450` — `000` (no answer) and any other code print `FAIL bus_unreachable`.
All three failure shapes fail closed; there is no WARN or skip arm. The probe runs inside the
script's own `# 7.` section (`grep -n '^# [0-9]\+\.' scripts/verify-node.sh` prints sections 1-8;
the eighth is `# 8. the chat gateway this node carries` at `:541`), so the enumeration in
OPERATIONS.md:148 lists every graded check except this one: a node whose bus is dead fails
verification while the runbook's list never mentions the check.

Fix applied by this delivery: OPERATIONS.md:148 now enumerates nine graded checks — (7) the bus
endpoint reachable and healthy, folded out of the leg-7 manifest read with the citations above;
(8) manifest-recorded harness matches the harness on the node; (9) chat gateway config parsing,
zero token-shaped bytes, and `token_env` resolution — and the "Step 8 notes" reference becomes
"Step 9 notes". The remainder of the line (the CF-379 seed explanation and the
`BUNKER_SERVER`/`--server` paragraph) is untouched.

## Finding 2 (CF-579) — THREAT-MODEL.md verify-node citations point at the pre-move blob

    $ grep -n 'scripts/verify-node.sh' docs/THREAT-MODEL.md
    47:| Gateway verification checks status, auth marker, and unauthenticated stats response | **Existing (source):** `scripts/verify-node.sh:38–58,73–74`; ...
    48:| Optional host-side artifact digest comparison | **Existing (source):** `scripts/verify-node.sh` lines 60–71 | ...
    81:6. Gateway auth uncertainty is failure, not warning: **enforced for the measured probes** at `scripts/verify-node.sh:43–58,73–74` ...

Measured at the audited tip (`sed -n '38,58p' scripts/verify-node.sh`): lines 38-58 are the
argument parser and the `--port` validation ladder (CF-270); lines 60-71 are the same port
validation. The auth-gate probes live in the script's `# 3.` section (`scripts/verify-node.sh:255`)
and the optional artifact digest in `# 4.` (`scripts/verify-node.sh:283`). The citations resolve to
unrelated code. Filed open (P5) for the owning docs worker; the fix remaps the three citations and
names the sections' current lines at the close-time tip.

## Boundaries / unverified

- Unit 36's six-leg count is owned by open row CF-574 (filed before ab6be000; its premise says
  "eight"). This delivery re-measures the drift to nine and notes it on CF-574; the unit re-derivation
  stays CF-574's dispatch.
- Live probing of a real node's bus endpoint was not run (no node allocated this tick); the finding is
  a source-vs-doc differential (T2) for CF-579 and a doc correction verified against the script's own
  arm coverage for CF-578. The selftest CF-063 arm and the tier-1 judge run cover the script itself.
- The canonical checkout's staged foreign rows (CF-566/567/568) and superseded dirty doc drafts are
  untouched and unverified here; they belong to the review lane's writer and the fleet harvester.

## Gates (run in the worktree after the OPERATIONS.md edit)

- `grep -c 'for eight checks' docs/OPERATIONS.md` → 0; `grep -c 'bus_reachable' docs/OPERATIONS.md` → 1.
- Citation endpoints at the audited blob: `grep -n 'bus_reachable\|bus_manifest\|bus_unreachable' scripts/verify-node.sh` → :443 bus_manifest, :448 bus_reachable, :449-450 bus_unreachable (plus the ABSENT-arm bus_manifest at :534).
- `python3 scripts/master_doc_check.py --repo . --strict` → `54-docs-operations-md.md VERIFIED ok`; overall `MASTER-DOC: FAIL` on 4 pre-existing errors outside the touched file (unit 08 locator `x.md:1`, unit 37 locator `internal/scheduler/dispatch_leg.go:742`, unit 57 FACT-11 ledger mismatch, plus RED status rows on units 40-42). None of the erroring modules were touched by this delivery; OPERATIONS.md is unit 54 and verifies clean. The unit-08 error one day after CF-573's re-derivation is reported as an observation for the next pass, not re-filed here.
- Tier-1 full suite runs under the commit-time guard and the gitreins judge; its log is named in the close note.

## Markers

ch:trace row=CF-578 spec=docs/OPERATIONS.md#6-dispatch-and-round-trip-verification wave=none:serial-tick test=none:doc-audit-no-arm doc=docs/OPERATIONS.md prompt=none:ephemeral-brief evidence=docs/audits/code-factory-docs-2026-12-03-1937-d5-verify-node.md witness=none:doc-audit-no-external-witness verdict=none:open-finding commit=none:open memory=/code-factory/tick/docs/2026-12-03-1937
ch:trace row=CF-579 spec=docs/THREAT-MODEL.md#existing-controls-and-proof-status wave=none:serial-tick test=none:doc-audit-no-arm doc=docs/THREAT-MODEL.md prompt=none:ephemeral-brief evidence=docs/audits/code-factory-docs-2026-12-03-1937-d5-verify-node.md witness=none:doc-audit-no-external-witness verdict=none:open-finding commit=none:open memory=/code-factory/tick/docs/2026-12-03-1937
