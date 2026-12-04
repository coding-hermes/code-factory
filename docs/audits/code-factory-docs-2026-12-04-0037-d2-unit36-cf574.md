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

## Addendum — judge-caught second pass (run 132d58ea, 2026-12-04)

Judge run 132d58ea at `a9676007` failed one derived criterion: locator
*semantics*. Every cite passed the in-range census, but the CF-270 port
validation had moved the script's ladder down ~160 lines and the first pass
had re-pointed only the ladder and usage exits. Re-derived in this pass, each
replacement line read with `sed -n '<n>p'` before it was written:

- §1 bullets: transport-gap decision `:64/:66` → `:205/:230`; "PASS would be
  a lie" `:66` → `:231`; CF-224 000000 `:60/:66` → `:210/:230`; 401 bullet
  `:92/:97` → `:261/:271`; scope `:50/:90` → `:143/:222/:259/:445`.
- §2a/§2b/§2c contract rows: bunker exec `:50/:57/:68/:107/:109` →
  `:143/:169/:175/:285/:413/:612`; curl `:62/:90` → `:222/:259/:445`;
  children `:136/:179` → `:314/:378`; freshness `:131/:133/:135` →
  `:309/:311/:313`; seed `:172/:174/:179` → `:355/:357/:378`; sha256
  `:107/:110/:111` → `:285/:287/:289`; helpers → `:145/:175/:318/:321`;
  fold arms `:181/:182/:183/:191` → `:380/:382/:385/:393`.
- §3 measured rows: `:71/:73/:74/:79/:81/:82/:85/:86/:92/:93/:97/:98/:102/
  :107/:111/:112/:114/:133/:148/:150/:183/:189/:192/:194` → the post-CF-270
  anchors (`:224/:227/:228/:241/:243/:261/:262/:271/:273/:285/:287/:289/
  :291/:311/:326/:328/:382/:391/:393/:397`).
- §5 leg rows and §6a/§6c/§7 tables: same map; the `--port` defect row is
  rewritten from a present-tense hole to the measured CF-270 refusal (exit 2,
  `verify-node: --port must be digits 1-65535`, no canary file — measured
  this delivery), and `--transport-address` gets the same digit rule
  `:106-:113`.
- Census after the pass: `total=417 distinct=176 unresolved=0` (was 407/185).

Runs: 1813269a FAIL/degraded (tier-1 board drift from sibling landings
mid-judge; tier-2 5/5 PASS), 132d58ea FAIL/judged (the semantics finding
above), run 3 pending at the delivery tip.

## Addendum 2 — run dffb2c00 findings and fixes (2026-12-04)

Judge run dffb2c00 at `633c66d1` (FAIL/degraded) caught three real defects
and one self-defeating criterion:

- REAL: the scratch-file census counted matching LINES (`grep -c` = 6) as
  files. `grep -oF '$(mktemp' | wc -l` = 8 calls: lines 313 and 359 stage two
  files each. §2a/§4/§7 and the amendment now say eight scratch files across
  six call lines.
- REAL: the no-agent rows cited :47 (the unknown-arg branch); the guard is
  :51 (`[ -z "$AGENT" ] && { usage; exit 2; }`). Both rows re-pointed.
- REAL: §1's "What breaks if it lies" bullet cited :218 (the mktemp staging
  line) for the CF-224 defect; the 000000 explanation comment is :210.
- CRITERION BUG (mine): the stale-ladder grep `2(0[6-9]|1[0-4])` also matches
  the now-valid :209/:210 anchors. Re-scoped to `2(0[6-8]|1[1-4])`; the
  criteria now pin :51 for no-agent and :210 for the CF-224 cite, and split
  the mktemp line-count (6) from the call-count (8).

Census after fixes: see Status cell. Run 4 pending at the delivery tip.
