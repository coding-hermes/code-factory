# Evidence — code-factory-docs-2026-12-04-0037, delivery 2 — unit 36 re-derived (CF-574)

ch:trace row=CF-574 spec=docs/handbook/appendices/units/36-scripts-verify-node-sh.md test=tests/selftest.sh::cf162_section doc=docs/handbook/appendices/units/36-scripts-verify-node-sh.md evidence=docs/audits/code-factory-docs-2026-12-04-0037-d2-unit36-cf574.md witness=path@origin:docs/handbook/appendices/units/36-scripts-verify-node-sh.md memory=/code-factory/tick/docs/2026-12-04-0037

## Selection

Redelivery d2 of slot `2026-12-04-0037`. d1 (verified at the published tip
`ef455a6e` before selection: CF-580 `complete` @ `ecde3c53`, CF-581 filed,
evidence `code-factory-docs-2026-12-04-0037-d1-unit14-cf325.md`) took unit 14.
The next-largest falsified documentation claim on this lane's surface: unit 36
(`docs/handbook/appendices/units/36-scripts-verify-node-sh.md`) said
`scripts/verify-node.sh` "grades six things". The script grades nine — legs 7
(harness identity, `0ec9634a`, CF-006), 8 (M13 chat gateway, `a3e30926`,
CF-531) and the bus verdict inside leg 7 (`ab6be000`, CF-162) all landed after
the unit's `e7cf075` anchor. `docs/OPERATIONS.md` was already corrected to nine
under CF-578, so the handbook contradicted the runbook — a contradiction, not
staleness. Row CF-574 was pending and unowned (the 19-37 sibling's foreman
note explicitly left it with a re-scope note).

All line numbers below are measured at `ef455a6e` (published tip at selection).

## Claims corrected (each with the command that proves the new statement)

1. **"grades six things" → nine.** Unit §1 (:14) and §6b (:226) said six legs.
   Proof: `grep -c 'ok "\|bad "\|warn "\|note "' scripts/verify-node.sh` and
   the header list at `scripts/verify-node.sh:8-16`; the leg-8 comment still
   says "Legs 1-7" (:542) and OPERATIONS step 3 names nine
   (`docs/OPERATIONS.md:148`). Corrected in §1, §6b, Status.
2. **Exit-vocabulary locators.** The closing ladder was cited at :206-:214;
   it lives at `scripts/verify-node.sh:667` (`VERIFY: FAIL ($FAILED)`, exit 1),
   :668-673 (UNVERIFIED branch, `say` :671, `exit 3` :673), :675 (`VERIFY:
   PASS`, exit 0). The usage exits moved :29/:32/:35 → :47 (unknown arg), :51
   (no `--agent`), :78 (no server); the `RESULT: FAIL` early abort :53 → :146.
   Re-pointed everywhere in §1/§2b/§2c/§3/§4/§5/§6a/§6c/§7. Probes re-run
   2026-12-04: no-args / `--help` / `--bogus` / `--check` all exit 2 with the
   expected line (`/tmp/d2-*.out` on the tick host).
3. **lib.sh-absent arm: "six `command not found` lines, then `FAILED:
   unbound variable`" → four lines, exit 1, no ladder death.** Measured
   2026-12-04 by copying the script to a lib.sh-less directory: `say` at :140,
   `bad` and two `say` at :146, exit 1 — the alive leg's failure arm exits
   before the ladder. Corrected in §2a (:28), §3 (:88), §6c (:256), §8 (:282).
4. **Warn-site census: "six `warn` sites" → fourteen.** `grep -n 'warn "'
   scripts/verify-node.sh` prints 184 185 241 242 251 271 273 279 328 393 496
   617 645 657. Corrected in §6b (:225 area); the three leg-8 sites are also
   the subject of new board row CF-583 (OPERATIONS' CF-077 table lists nine
   verify-node rows against the fourteen sites — measured
   `awk 'NR>=99 && NR<=132' docs/OPERATIONS.md | grep -c 'verify-node.sh:'`).
5. **§5 log-line table gained the 16 rows of legs 7–9** (bus_manifest/
   bus_reachable/bus_unreachable, harness_identity ×4 + note, gateway_config
   ×3 + note, gateway_tokens ×3, gateway_token_env ×2), each quoting the
   verbatim string from `scripts/verify-node.sh:443-663` and its UNVERIFIED
   coupling (:497, :618, :646). The four closing `VERIFY:` rows re-pointed to
   :667/:671/:673/:675 with the full UNVERIFIED reason list (:244, :252, :275,
   :280, :397, :497, :618, :646).
6. **§6b inversion.** The runbook no longer contradicts the script (CF-578
   fixed it); the table now records agreement (:148 nine checks, :94 auth
   paragraph, :236 inventory) plus the one remaining gap (the warn-table
   completeness defect → CF-583). Heading retitled.
7. **Scratch-file census: "seven further `mktemp`" (§4 :141) and "six call
   lines stage eight scratch files" (§2a :37) and "all eight `mktemp` scratch
   files" (§7 :270) → six call lines, six files.** `grep -n 'mktemp'
   scripts/verify-node.sh` prints 218 286 313 359 422 636.
8. **§8 closing-gate claim was false.** `python3 scripts/master_doc_check.py
   docs/master --only 36- --strict` prints `FAIL  no master doc root at
   docs/master`, `MASTER-DOC: FAIL`, exit 2 (re-run 2026-12-04). The checker
   gates `docs/master`, which this tree does not carry; no committed checker
   parses this unit (`grep -rn '36-scripts\|unit 36' tests/ scripts/
   .github/` → nothing). The bullet now says so and names the real guards:
   the locator census and the selftest arms.
9. **Live proof of legs 7–9:** `tests/selftest.sh` §81 run standalone
   (`CF162_ONLY=1`) → `S81_RESULT FAILED=0`: unreachable bus `FAIL
   bus_unreachable` 000 exit 1, reachable bus `PASS bus_reachable` 200 exit 0,
   absent manifest `FAIL bus_manifest` fail-closed, node-create refuses a red
   bus, pre-fix `c70c3cf9` verifier false-PASSes the same fixture; `PASS
   harness_identity` and the `gateway_config` R3 note visible in the same
   output (`s81-full.out`, 53 rows, on the tick host).
10. **Status header census refreshed:** 407 locators, 185 distinct, 0
    unresolved — re-runnable: `python3 census.py <clone-root>` (regex
    `\[([a-zA-Z0-9_./-]+):(\d+)(?:-:(\d+))?\]`, each cite must exist and be in
    range). The old hand-typed count (366/142) was itself stale at the tip
    (367/145 before this edit) and is now generated, not typed.
11. **Small falsified citations fixed in passing:** the "header refuses the
    cheap substitute" quote moved :15 → :17; the scope bullet's OPERATIONS
    cite :201 → :236; the 500-char cut :143 → :321; the §5 usage-line quote
    gained the `--transport` flags the measured line carries; §7 defaults
    block :20 → :29 and the BUNKER_SERVER fallback described as after-parse
    (:50), matching the script.

## Claims NOT verifiable this delivery (left dated, disclosed in the unit)

- The §3 ladder arms and the three real control-host runs keep their
  2026-11-05 measurements; re-running them needs the `cf-node` fixture host.
  Only their exit-code citations were re-pointed (results unchanged).
- The leg 1–6 rows of §5 keep their `e7cf075` verbatim quotes; the message
  texts have drifted and re-quoting them is the unit's full re-derivation,
  not this row. Named in the unit's 2026-12-04 amendment.
- Leg-attribution of legs 7/8 to `0ec9634a`/`a3e30926` is from the board
  record; `ab6be000` (bus verdict) is corroborated by OPERATIONS §6b.

## Board

- CF-574 → complete, commit = this delivery's product commit.
- CF-583 filed: OPERATIONS CF-077 warn table lists 9 verify-node rows against
  the script's 14 `warn` call sites; the three leg-8 sites (:617, :645, :657)
  are missing entirely. Pin drift stays with CF-195.
