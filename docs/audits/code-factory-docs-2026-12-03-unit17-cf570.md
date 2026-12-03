# Docs tick code-factory-docs-2026-12-03-14-37-14 — fourth delivery (delta): unit 17 re-derived, CF-570 closed

Base: `63ce1611` (origin/main, 2026-12-03; contains `b982803f`, verified `git merge-base --is-ancestor b982803f 63ce1611` → 0). Workdir: isolated clone `~/.hermes/cache/scratch/cf-docs-d4/clone` on branch `tick/cf570-docs-d4`; the shared checkout `~/code-factory` was behind 9 and carrying foreign staged review-lane rows CF-566/567/568 plus an untracked CF-561 audit, and was left untouched. This is the tick's fourth delivery: the first three wrote `code-factory-docs-2026-12-03.md`, closed CF-569/CF-571, and closed CF-572; this one fixes CF-570. The row was claimed in commit `63ce1611` (one row pending → in_progress, one `task_updated` event, PRD census re-anchored in the same commit).

## What was false

`docs/handbook/appendices/units/17-scripts-harness-install-hermes-sh.md` was pinned to blob `b31c232` (2026-11-05, 307-line script). `b982803f` (CF-193, 2026-12-02) rewrote the embedded YAML reader and later commits added the CF-229 contract surface, the CF-192 occupied-port gate, the CF-150 writer path and the CF-473 remedy text; the script is now 529 lines. 55 of the unit's 247 locator spans pointed into rewritten regions, and the claims built on them no longer described the script.

## Claims corrected (file and line for each)

All in `docs/handbook/appendices/units/17-scripts-harness-install-hermes-sh.md` at the new pin `63ce1611`:

1. **The subset sentence (the row's AC 2).** Was: "Any config syntax outside that subset (aliases, tags, flow collections, multiline scalars) is refused as `block absent (invalid YAML)`". Now names what the reader accepts — block mappings, block sequences (nested or at the key's own indent), flow sequences of scalars, block scalars (`|` and `>` with chomping/indent indicators), plain/quoted scalars — and names the unsupported-construct refusal with its current line. Proven by the subset comment `scripts/harness/install-hermes.sh:145-151`, the construct refusals `:248-253` and `:259-261`, the refusal emit `:386-387`, and measured arms H (flow sequence parses and certifies) and I (block scalar parses and certifies) in §3 check 14.
2. **The refusal vocabulary (the row's AC 3).** Was: five reasons. Now six, each with its line: `block absent` (`:394`), `commented` (`:393-394`), `block absent (config unreadable)` (`:362`), `block absent (invalid YAML)` (`:388-389`), `empty value (username and password must both be non-empty)` (`:396-400`), `unsupported construct (<name>) at line N` (`:386-387`). All six reproduced through the real parser in §3 check 14 (arms A, C, D, E, F, G, J).
3. **The one-call-site claim.** Was: "`check_public_bind_auth` is called from exactly one place, inside `--apply`". Now: two call sites — the occupied-port arm (`scripts/harness/install-hermes.sh:446`) and the `--apply` start path (`:503-504`). D-2 rewritten as FIXED (CF-192 `complete`); measured in §3 check 13 (stub listener, with and without `basic_auth`).
4. **The CF-150 premise.** Was: "no step in node-create.sh, project-node.sh or install-hermes.sh stages dashboard.basic_auth … `CF-150` = `pending`". Now: `node-create.sh` stages `node_gateway_auth.py` (`scripts/node-create.sh:71-80`), layer 20 runs it under `--apply` (`scripts/project-node.sh:691-707`), board `complete`. D-1 rewritten as FIXED.
5. **The mode-argument claim (D-4).** Was: "the file has no argument parser and no usage block"; a typo was silently a check. Now: `cfv_parse_args` refuses an unknown argument by name, exit 2 (`scripts/harness/harness-vars.sh:166`), and a usage block exists (`scripts/harness/install-hermes.sh:35-74`). Measured in §3 check 5 (`--aply` → `FAIL  args — refused: unknown argument '--aply' — see --help`, `CONTRACT: REFUSED (args)`, exit 2). D-4 rewritten as FIXED (CF-229 `complete`).
6. **Header Revision re-pinned** `b31c232` → `63ce1611`; every locator re-derived: 192 spans remapped mechanically through difflib equal blocks (all 265 endpoints content-identical at both blobs), 55 hand-derived against the new code, 0 unresolved of 304 locators (189 distinct) at the new pin. The `_facts.md` cites were remapped to content: FACT-05 is `_facts.md:25` (the old cite `:16` now lands on the anchor-schema note), and the facts table is `_facts.md:21-33` (the header's old `:37-38` is blank).
7. **Walked-table repairs beyond the named claims:** the `basic_auth` occurrence census five → eight (`:17,:48,:391,:393,:395,:445,:454,:522`); the verdict is now the `lib.sh` helper with the UNVERIFIED arm (`scripts/lib.sh:28-34`, called at `install-hermes.sh:528-529`); the python FAIL row carries the CF-473 remedy (`:114`); the fatal python gate still prints the verdict (CF-141, `:422`); the parent's "exit code ignored" claim is falsified — a non-zero rc with zero FAIL rows now adds a parent-side FAIL (`scripts/project-node.sh:769-771`); the suite covers CF-192 (`tests/selftest.sh:7920-7938`) and carries 27 config fixtures including the accepted/refused construct arms (`:1049-1248`, `:1177-1179`); the I4 invariant re-quoted (`specs/HARNESS-MATRIX.md:55-59`); new defect D-7 filed in-unit (`CF_WORKDIR` == `$HOME` refuses as "outside $HOME", `scripts/harness/harness-vars.sh:247-250`, measured).

## What was re-measured (T3 arms, transcripts in the unit §3)

Host: python3 3.14.9, python3.12 3.12.13 (`~/.local/bin`) and 3.12.16 (`/usr/bin`), hermes 0.23.5+2.g81c87c7, no `~/hermes-venv`, nothing on `:10800`.

- Arms 1-4 (the original four `--check` arms): same shapes as 2026-11-05 plus the thirteen `contract:` recording rows on every run, the remedy text on the python row, and `HERMES: FAIL (n)` after the fatal gate.
- Arm 5 (`--aply`): exit 2 named refusal (was: silent check).
- Arm 7 (lone copy): now dies on lines 22-23 (both libraries) then `cfv_load_env: command not found`, `CFV_HELP: unbound variable`.
- Arms 11-12 (`--help`, `--contract` empty and complete): exit 0 usage; `contract:required` refusal naming all six dropped names; `HERMES: CONTRACT PASS` on the complete set. First 12b attempt also measured D-7 (workdir == HOME refused).
- Arm 13 (CF-192): stub HTTP 200 on `:18099`; fixture without `basic_auth` → the exact CF-192 row with reason `block absent`; fixture with a valid block → `PASS  port` + `PASS  status_probe — /api/status -> 200`.
- Arm 14 (vocabulary): six refusal reasons reproduced through the real parser; flow-sequence and block-scalar fixtures certify.

Probe transcripts: `arms.txt` and `arms2.txt` under the tick scratch root (`~/.hermes/cache/scratch/cf-docs-d4/`); remap table `remap.json` (192 auto / 55 manual); locator verifier `verify_unit.py` (304 locators, 0 unresolved, 22 content assertions OK, the eight-occurrence census exact). Gates after the edit: `python3 scripts/master_doc_check.py --only 17- --strict` → `MASTER-DOC: PASS` (unit VERIFIED, 0 errors 0 warnings); `python3 scripts/handbook_spine.py` → `findings=0`.

## Claims I could not verify

- `--apply` was not executed (it creates a venv and installs from the index): every start/install row remains descriptive prose backed by the committed fixtures, as before. The `status_probe` 200 was answered by a stub, not a real gateway.
- The `UNVERIFIED` verdict arm (WARN rows, no FAIL) is source-read only (`scripts/lib.sh:31`); no arm in this pass produced it.
- D-3, D-5, D-6 stand re-measured or source-confirmed; D-6 (no re-probe/reap after a slow start) was not executed — `--apply` is out of scope.

## Scope left open

CF-573 (unit 08) and CF-574 (unit 36) remain pending and unfixed, owned by later deliveries. New finding filed this delivery: sibling handbook surfaces (units 22, 26, 29, 33, 36, 38, 39, chapter M5, parts I and V) cite `install-hermes.sh` at pre-`b982803f` line numbers; the prose is largely current but the locators are stale (CF-576).
