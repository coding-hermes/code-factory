# Docs tick code-factory-docs-2026-12-03-14-37-14 — third delivery (delta): unit 19 re-anchored, CF-572 closed

Base: `7e0a180a` (origin/main, 2026-12-03). Worktree: `cf-docs-2026-12-03-14-37-14` (detached at `7e0a180a`; the shared checkout `~/code-factory` was carrying foreign staged review-lane rows CF-566/567/568 and was left untouched). This is the tick's third delivery: the first wrote `code-factory-docs-2026-12-03.md`, the second filed CF-572/573/574 as findings; this one fixes CF-572 instead of re-filing anything.

## What was false

`docs/handbook/appendices/units/19-scripts-install-gitreins-sh.md` was pinned to blob `e7cf075` (2026-11-05). Three commits since then falsified it: `e759c51c` (CF-266, 2026-11-08), `4c03a29c` (CF-559, 2026-12-01), `b03fcae0` (CF-267, 2026-12-03). 53 of its 218 locators resolved to removed or rewritten code, and three claims no longer described the script.

## Claims corrected (file and line for each)

1. `docs/handbook/appendices/units/19-scripts-install-gitreins-sh.md` §2a pip row — was `"$py" -m pip --version` / "run `python3 -m ensurepip --user`"; now names the CF-559 behaviour: the row measures the install venv's own pip when `$VENV/bin/python` exists, else the parent's `ensurepip`, and FAILs only when neither can provision the install venv. Proven by `scripts/install-gitreins.sh:83-97` (FAIL text at :96) at `7e0a180a`.
2. Unit 19 §1 `--apply` contract — was silent on the config precondition; now names the CF-267 refusal: `--apply` refuses a repo without `.gitreins/config.yaml` before any install step (`scripts/install-gitreins.sh:157-158`), re-checking beside the hook write (:199-200, :233-235), so the installer can no longer manufacture an armed-but-unconfigured hook.
3. Unit 19 §1 "second lie surface" bullet — was scoped to the hook heredoc as a whole; now scoped to **pre-existing** hooks: the hook's own early exit (`:223-225`) still lets commits land ungraded in a config-less repo, and `--check` reports `FAIL  config` (:118) — but this script no longer creates that state.
4. Header Revision re-pinned `e7cf075` → `7e0a180a`, which contains `b03fcae0` (`git merge-base --is-ancestor b03fcae0 7e0a180a` → 0). Every locator in the unit was re-verified against that blob: 255 locators, 0 dead (mechanical check: every `[file:line]` parses and its line range exists in the cited file; 18 spot content assertions pass). The stale `_facts.md` cites were remapped to content: FACT-01 is `_facts.md:21`, FACT-10 is `_facts.md:30`.
5. `docs/handbook/appendices/units/27-scripts-node-env-py.md` lines 17 and 204 — two citations of the `CODING_HERMES_CO_AUTHOR` append pointed at `install-gitreins.sh:150-157`, the pre-CF-267 location; now `:252-258`, the live block.

## What was re-measured (T3/T4 arms, transcripts in the unit)

- Host `--check` (arm 1): exit 1, `FAIL  gitreins` (PATH carries 0.23.0 vs pin 0.17.1) and `FAIL  repo` (`$HOME/repo` absent here) — the measurement is the evidence, not a defect.
- Config-less repo (arm 2) and isolated env (arm 3): 3 and 4 named FAILs, exit 1.
- Suite leg (arm 4): `bash -n` 0; anonymous `--apply` refused, exit 1, `FAIL  identity — --author-name and --author-email are required …`.
- CF-267 (arm 8): `--apply` with identity on a config-less repo → `FAIL  config — … initialize with: (cd "$REPO" && gitreins init)`, exit 1, `hook_written=no`, `gitconfig_written=no`.
- CF-266 apply-side (arm 9): stub `gitreins 0.17.1` on `PATH`, `PIP_NO_INDEX=1` → `..  gitreins 0.17.1 on PATH (…) is not the binary the hook pins to`, venv created, offline pip failed `FAIL  install — pip exited 1`, `hook_written=no`.
- CF-266 check-side (arm 10): seeded hook naming an absent interpreter → `FAIL  hook — … calls <venv>/bin/gitreins which does not exist or is not executable — every commit there fails closed until --apply`, `GITREINS: FAIL (3)`.
- D-3 (arm 11): `--help` still leaks `set -uo pipefail` and `HERE=…` past the comment block, exit 0 — documented live, not fixed (`scripts/` out of scope for a docs tick).

Probe transcripts: `cf-docs-2026-12-03-14-37-14-probe/probe.txt` (arms 1-7) and `cf-docs-2026-12-03-14-37-14-probe/arms8-11.txt` under the tick scratch root; locator verifier `cf-docs-2026-12-03-14-37-14-verify.py` (255/0, 18 spot checks). Spine gate after the edit: `python3 scripts/handbook_spine.py` → `chapters=14 canonical contracts=18 findings=0`.

## Claims I could not verify

- D-5 stands: `CODING_HERMES_CO_AUTHOR` has no consumer anywhere in this repository (grep returns only the writer lines); whether the trailer is applied cannot be verified from this repo. Documented as such, not asserted.
- The `lib.sh`-missing bootstrap crash was measured 2026-11-05 and the mechanism (unguarded source at `install-gitreins.sh:17`) is unchanged at this tip; not re-run this pass — flagged in the unit as a prior measurement.

## Scope left open

CF-573 (unit 08 vs `31cffec7`) and CF-574 (unit 36 eight-leg census) remain pending and unfixed; both were filed by the second delivery and are out of this delta.
