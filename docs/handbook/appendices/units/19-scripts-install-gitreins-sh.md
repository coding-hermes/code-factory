# 19. scripts/install-gitreins.sh

| Field | Value |
|---|---|
| Path | `~/code-factory/scripts/install-gitreins.sh` — 282 lines, two modes in one file [scripts/install-gitreins.sh:1] |
| Repository | `code-factory` [scripts/install-gitreins.sh:2] |
| Revision | `7e0a180a` — the `origin/main` tip every locator below was measured against (worktree `cf-docs-2026-12-03-14-37-14`, 2026-12-03). The file's own last-touching commits since the previous measurement (`e7cf075`, 2026-11-05): `e759c51c` (2026-11-08, CF-266 — `--check` must not PASS a hook that cannot run), `4c03a29c` (2026-12-01, CF-559 — the pip row measures venv pip / parent ensurepip), `b03fcae0` (2026-12-03, CF-267 — `--apply` refuses an unconfigured repo) |
| Status | **VERIFIED — 255 locators, all resolve at `7e0a180a`; facts cited** |

## 1. Purpose and why it matters

- What it is: the **node-side** half of the commit gate. `--check` is the default mode [scripts/install-gitreins.sh:26] and prints one named row per piece — `python3`, `pip`, `gitreins`, `config`, `hook`, `identity` — returning non-zero if any row failed [scripts/install-gitreins.sh:76-148]. `--apply` refuses up front without an identity [scripts/install-gitreins.sh:154-155] and without a `$REPO/.gitreins/config.yaml` [scripts/install-gitreins.sh:157-158] — the repo's policy must exist before the installer arms anything. Only then does it install the binary at an exact pin into a `$HOME` venv, link it onto `PATH`, write the pre-commit hook (via a temporary file that is re-validated and renamed, never written in place [scripts/install-gitreins.sh:214-241]) and set the git identity, then re-run `check` as its own acceptance proof [scripts/install-gitreins.sh:264].
- Why the gate lives on the node at all: the foreman commits on the project's bunker, never on the control host [docs/handbook/appendices/units/_facts.md:21] (fact: FACT-01). The file's own header states the consequence — "without it the node writes commits nothing graded, and the control host only finds out when it pulls" [scripts/install-gitreins.sh:8-10].
- Why a venv and not `pip install --user`: Debian marks the system interpreter externally managed (PEP 668) [scripts/install-gitreins.sh:20-22]. **Measured on this host**: `/usr/lib/python3.14/EXTERNALLY-MANAGED` exists and `/usr/bin/python3 -m pip install --user …` answers `error: externally-managed-environment`. A dedicated venv under `$HOME` is the root-free route [scripts/install-gitreins.sh:23].
- Why pinned and not `curl | sh`: the version comes from the index at an exact pin, and the installed version is read back before it is trusted — "a version string is not evidence until it is measured" [scripts/install-gitreins.sh:12-13] [scripts/install-gitreins.sh:178-184].
- What breaks if it is ABSENT: node commits are ungraded, and the provisioning peer says so in its own rows — `FAIL  gitreins — absent on the node — commits from this host are ungraded` [scripts/bunker-provision.sh:390] and `FAIL  commit_hook — no pre-commit hook — the gate is not armed` [scripts/bunker-provision.sh:393]. The repo's suite also gates on the identity refusal, not on the install [tests/selftest.sh:4128-4134].
- What breaks if it LIES — the pre-CF-266 shape, and why it no longer works: the `hook` row used to be `test -x` plus `grep -q gitreins` — a text match, not an execution probe — and `installed()` fell back to `PATH` silently, so `--check` certified a hook pinned to a venv that did not exist (measured 2026-11-05 as defect D-1, below). Since `e759c51c` the row resolves the interpreter the hook would actually exec — the first uncommented token whose basename is exactly `gitreins` [scripts/install-gitreins.sh:54-74] — and FAILs when that path is absent or not executable, naming it [scripts/install-gitreins.sh:127-129]. `installed()` now reports provenance (`<version> <venv|path>` [scripts/install-gitreins.sh:40-52]), and a pin-matching binary that exists only on `PATH` is a FAIL, not a PASS, because the hook is pinned to `$VENV/bin/gitreins` [scripts/install-gitreins.sh:108-111]. Re-measured 2026-12-03 (§3 arms 9-10): the dead-hook configuration produces `FAIL  hook — … calls <venv>/bin/gitreins which does not exist or is not executable — every commit there fails closed until --apply`, never `GITREINS: PASS`.
- Second lie surface, re-scoped by CF-267: the heredoc at [scripts/install-gitreins.sh:217-229] is still the only hook producer in the file, but since `b03fcae0` `--apply` refuses to run it against a repo with no `.gitreins/config.yaml` — the precondition is checked before any install step [scripts/install-gitreins.sh:157-158] and again beside the hook write [scripts/install-gitreins.sh:199-200] [scripts/install-gitreins.sh:233-235], so the script can no longer manufacture a hook whose target repo is unarmed. A **pre-existing** hook keeps its own early exit — it exits 0 when the config is absent [scripts/install-gitreins.sh:223-225] — so commits in such a repo still land ungraded while `--check` separately reports `FAIL  config` [scripts/install-gitreins.sh:118]. The gate's presence and the gate's arming remain two different conditions; what changed is that this script no longer creates the split.

## 2. Dependencies and library contracts

### 2a. Runtime dependencies

| Dependency | Version | Where it must exist | Absence detected by |
|---|---|---|---|
| `bash` | 5.3.9 measured here; the script needs `set -uo pipefail`, `local` and unquoted-heredoc expansion [scripts/install-gitreins.sh:15] [scripts/install-gitreins.sh:217] | the interpreter on the shebang line [scripts/install-gitreins.sh:1] | **not detected** — the shell is already running by then; a `sh` without `pipefail` fails at line 15 before any row is printed |
| `python3` | 3.14.4 (`/usr/bin`) measured here; nothing in the file pins a minimum | on `PATH` on the node | `command -v python3` — `FAIL  python3 — absent — gitreins is a python package`, then `return 1`, which hides the other five rows [scripts/install-gitreins.sh:80-81]; in `--apply` the same probe returns 1 with `absent — cannot install gitreins` [scripts/install-gitreins.sh:152] |
| `pip`, as the install venv's own pip | pip 25.1.1 (ensurepip of `/usr/bin/python3`) measured here | inside `$VENV` once `--apply` has created it; before that, the parent's `ensurepip` is the bootstrap capability | Since `4c03a29c` (CF-559) the row measures the capability the installer actually uses: the venv's `pip` when `$VENV/bin/python` exists, else the parent's `ensurepip` [scripts/install-gitreins.sh:83-97]. It FAILs only when neither can provision the install venv: `no pip in $VENV and python3 -m ensurepip is unavailable — the install venv cannot be provisioned; install a python3 with ensurepip` [scripts/install-gitreins.sh:96]. The pre-CF-559 shape — demanding a pip *module* in the parent interpreter — false-red python-build-standalone toolchains, where pip is not a module and ensurepip is bundled [scripts/install-gitreins.sh:85-86] |
| `gitreins` at the pin | 0.17.1 (the pin) [scripts/install-gitreins.sh:19]; this host carries **0.23.0** on `PATH` (pipx) and no `$VENV`, so the row FAILs here (§3 arm 1) | `$VENV/bin/gitreins` — the path the hook pins; a `PATH` hit is reported but never accepted as the hook's interpreter [scripts/install-gitreins.sh:33-36] | `installed()` tries `venv_bin` then `path_bin` and returns `<version> <venv\|path>` [scripts/install-gitreins.sh:37-52]; the version is field 2 of `--version` [scripts/install-gitreins.sh:48]. Empty → `absent (no $VENV/bin/gitreins and none on PATH) — run --apply` [scripts/install-gitreins.sh:101]; venv mismatch → `version <v> from $VENV/bin/gitreins != pin <PIN> — run --apply` [scripts/install-gitreins.sh:106]; pin matching only on `PATH` → `version <v> at pin <PIN> but only on PATH (…) — $VENV/bin/gitreins is absent, so the pinned hook cannot run; run --apply` [scripts/install-gitreins.sh:111] |
| `venv` module of that interpreter | stdlib | same interpreter | `"$py" -m venv "$VENV"` failing produces `FAIL  venv — python3 -m venv failed (python3-venv missing?)` and `return 1` [scripts/install-gitreins.sh:173] |
| `git` | 2.53.0 measured here | on `PATH`; it also supplies the repo state the hook runs in | **implicit and silent in `--check`**: `git config --global user.name\|user.email` is read with `2>/dev/null \|\| true` [scripts/install-gitreins.sh:137-138], so a missing git binary and an unset identity are the same row: `FAIL  identity — git user.name/user.email unset` [scripts/install-gitreins.sh:142]. In `--apply` the write is graded: `could not set user.name` [scripts/install-gitreins.sh:246-247] |
| `awk` | POSIX awk, unpinned | on `PATH` | **not detected** — used only to take field 2 of `--version` [scripts/install-gitreins.sh:48]; its absence makes the version empty, i.e. it presents as `gitreins absent` (§6) |
| `scripts/lib.sh` | the repo's own file, 110 lines [scripts/lib.sh:1] | `$HERE/lib.sh`, resolved from the script's own directory [scripts/install-gitreins.sh:16-17] | **not detected**: sourced without a guard [scripts/install-gitreins.sh:17]. Measured 2026-11-05 by copying the script alone into an empty directory — `lib.sh: No such file or directory`, then `say: command not found`, `ok: command not found`, `bad: command not found`, exit **1**. That is a bootstrap crash, not named rows; the mechanism is unchanged at this tip |
| No network, socket, database or container | — | — | Verified by reading the whole file: the only outbound call is pip reaching the index through its own configuration [scripts/install-gitreins.sh:178]; the script opens no socket, reads no environment store and touches no service |

### 2b. Library contracts

| Import | Provider | Contract relied on | If it changes |
|---|---|---|---|
| `. "$HERE/lib.sh"` [scripts/install-gitreins.sh:17] | `scripts/lib.sh` | Four helpers and one shared counter: `say` = `printf '%s\n'` [scripts/lib.sh:5], `ok` = `  PASS  %s — %s` [scripts/lib.sh:6], `bad` = `  FAIL  %s — %s` **and** `FAILED=$((FAILED+1))` [scripts/lib.sh:7], `note` = `  ..    %s` [scripts/lib.sh:9], and `FAILED=${FAILED:-0}` [scripts/lib.sh:11] | The script's only exit gate is `[ "$FAILED" -eq 0 ]` [scripts/install-gitreins.sh:147] and its only tally is `bad`'s side effect, so renaming `bad` or dropping the increment turns `GITREINS: FAIL (n)` into `GITREINS: PASS` with the FAIL rows still printed. A missing `lib.sh` is a crash (§2a) |
| `say` call sites | `lib.sh` | One line, no format arguments beyond `%s` | The header row [scripts/install-gitreins.sh:78] and the verdict row [scripts/install-gitreins.sh:146] are what an operator greps for |
| `ok` / `bad` call sites | `lib.sh` | Two-argument rows only: `<key>` and `<message>`; the em dash and spacing belong to `lib.sh`, not to this file | Any consumer that parses `identity — ` [tests/selftest.sh:4130] breaks |
| `gitreins --version` [scripts/install-gitreins.sh:48] | the gitreins CLI, 0.17.1 | Output is `<name> <version>`; the version is whitespace field 2 | Measured today: this host's `gitreins --version` prints `gitreins 0.23.0`. A build that prints a bare `0.17.1`, or a decorated string, makes the pin comparison fail even at the right version [scripts/install-gitreins.sh:103-113] |
| `gitreins guard --quality-async` [scripts/install-gitreins.sh:227] | the gitreins CLI, 0.17.1 | The flag exists and means "run the repo-owned quality producer in the background instead of waiting for it" — verified from `gitreins guard --help` on this host (2 matches, §3 arm 7) | Removing or renaming the flag makes every commit in the repo fail closed at the hook; the hook has no version negotiation |
| `"$VENV/bin/python" -m pip install --upgrade --no-input "gitreins==$PIN"` [scripts/install-gitreins.sh:178] | pip | Exit status is the whole verdict; all output goes to `$HOME/.gitreins-install-$PIN.log` [scripts/install-gitreins.sh:176] so stdout of the installer stays clean | On failure the operator sees only `FAIL  install — pip exited <n> — log <path>` [scripts/install-gitreins.sh:186]; the reason is in the log, never on screen |

### 2c. Service contracts (both sides named)

| Peer | Direction | Transport | Payload | Other side (file:function) |
|---|---|---|---|---|
| Python package index | `pip` → index | HTTPS, pip's own auth/config; no URL in this file | `gitreins==0.17.1` pinned [scripts/install-gitreins.sh:19] [scripts/install-gitreins.sh:178] | The index resolver inside the venv's `pip`; on this host the venv interpreter is the only one that may install anything (PEP 668) [scripts/install-gitreins.sh:20-22] |
| `git commit` → repository hook | git → the hook file the script writes | `exec` of `.git/hooks/pre-commit`, cwd = repo root, exit status gates the commit [scripts/install-gitreins.sh:217-229] | Staged index is implicit; the hook reads `$REPO_ROOT/.gitreins/config.yaml` and exits 0 when it is absent [scripts/install-gitreins.sh:223-225] | `gitreins guard --quality-async` at the absolute venv path [scripts/install-gitreins.sh:227]. The other side of the *contract* is git's hook protocol itself; a live example with the same absolute-path pinning is the control-host hook `~/code-factory/.git/hooks/pre-commit` |
| `~/.gitconfig` | script → git config store | `git config --global` writes [scripts/install-gitreins.sh:246-249]; reads with `2>/dev/null \|\| true` [scripts/install-gitreins.sh:137-138] | `user.name`, `user.email`; optionally `CODING_HERMES_CO_AUTHOR` in a different store (below) | Consumer is git's commit path at commit time, and this script's own `check` on the next run — the only two readers |
| `$HOME/.hermes/.env` | script → file | append, created mode 600 [scripts/install-gitreins.sh:252-254] [scripts/install-gitreins.sh:258] | `CODING_HERMES_CO_AUTHOR=<Name <mail>>`, written once, guarded by `grep -q '^CODING_HERMES_CO_AUTHOR='` [scripts/install-gitreins.sh:255-259] | **No consumer in this repository** — `grep -rn CODING_HERMES_CO_AUTHOR` over the tree returns exactly the four writer lines [scripts/install-gitreins.sh:255-259]. Unit 27 does document the key as the canonical example of an unmanaged `.env` key that `node_env.py` reports as `WARN unmanaged:` — a warning about carry-forward, not a consumer of the value. Whether the trailer is applied is outside this repo |
| `scripts/bunker-provision.sh` probe | control host → node, and control host → its own rows | `bunker exec -- bash -lc` running a heredoc that echoes `gitreins=` and `precommit=` [scripts/bunker-provision.sh:360-361] | Two of the same artifacts this installer produces | Graded at [scripts/bunker-provision.sh:390-393] as `gitreins` and `commit_hook`. This is a **duplicate** of rows 3 and 5 of `check` [scripts/install-gitreins.sh:99-132] — including a copy of `installed()`'s venv-then-`PATH` logic [scripts/bunker-provision.sh:360] — not a caller of this script. The peer's copy still folds a `PATH` hit and a venv hit together, the ambiguity CF-266 removed here |
| `tests/selftest.sh` | suite → script | `bash -n`, then `/bin/bash … --apply` with empty identity [tests/selftest.sh:4128-4129] | `--apply --repo <repo> --author-name "" --author-email ""` | Asserts non-zero exit and the substring `identity — --author-name and --author-email are required` [tests/selftest.sh:4130-4133]. The same file carries the three CF-266 arms — `--check` must name a hook's absent interpreter, `--apply` must provision or refuse rather than write a dead hook, and a written hook must execute on a real commit [tests/selftest.sh:4136-4223] — and `tests/harness/cf267-install-gitreins.sh` proves the old installer armed a config-less repo while the current one refuses |

## 3. Verification

Run from a clean worktree of `7e0a180a`, 2026-12-03. The commands below are the literal ones executed; the transcripts are the literal output. Paths under the scratch root are elided to `<scratch>`.

| # | Check | Command | Expected | Last run | Result |
|---|---|---|---|---|---|
| 1 | The module's own gate, as a stranger runs it | `bash scripts/install-gitreins.sh --check` [scripts/install-gitreins.sh:279-280] | one row per piece, `GITREINS: PASS — the gate is present on this node` and exit 0 only if all six pass [scripts/install-gitreins.sh:146-147] | 2026-12-03 | **exit 1** — `FAIL  gitreins` (host carries 0.23.0 on `PATH`, pin is 0.17.1) and `FAIL  repo` (`$HOME/repo` does not exist on this host); the other four rows passed |
| 2 | Same gate against a repo that has no gate | `NODE_REPO=<plain-git-repo> bash scripts/install-gitreins.sh --check` [scripts/install-gitreins.sh:25] | `FAIL  config` + `FAIL  hook`, exit 1 | 2026-12-03 | **PASS** as specified — `FAIL  gitreins` (PATH 0.23.0 ≠ pin), `FAIL  config`, `FAIL  hook`, `GITREINS: FAIL (3)`, exit 1 |
| 3 | A node with no gitreins at all | `env -i PATH=/usr/bin:/bin HOME=<fresh> NODE_REPO=<repo> bash scripts/install-gitreins.sh --check` | `FAIL  gitreins … absent`, `GITREINS: FAIL (4)`, exit 1 | 2026-12-03 | **PASS** as specified — 4 named FAILs, exit 1 |
| 4 | The suite's own leg: parse + refuse anonymous | `bash -n scripts/install-gitreins.sh` then `/bin/bash scripts/install-gitreins.sh --apply --repo "$PWD" --author-name "" --author-email ""` [tests/selftest.sh:4128-4129] | syntax 0; refusal exit non-zero with the identity substring [tests/selftest.sh:4130-4133] | 2026-12-03 | **PASS** — `syntax_exit=0`, `refuse_exit=1`, row printed verbatim |
| 5 | Help path | `bash scripts/install-gitreins.sh --help` [scripts/install-gitreins.sh:274] | the usage block, exit 0 | 2026-12-03 | **exit 0**, but the block is still contaminated — defect D-3 is live (arm 11) |
| 6 | PEP 668 premise | `ls /usr/lib/python3.14/EXTERNALLY-MANAGED` and `/usr/bin/python3 -m pip install --user --dry-run --no-index x` | marker present, `--user` refused | 2026-12-03 | **PASS** — marker present; `error: externally-managed-environment` |
| 7 | Hook flag contract | `gitreins guard --help` | `--quality-async` listed | 2026-12-03 | **PASS** — 2 matches |
| 8 | CF-267 refusal: `--apply` with identity on a config-less repo | isolated `HOME`, repo without `.gitreins/config.yaml` [scripts/install-gitreins.sh:157-158] | `FAIL  config — … absent — initialize with: (cd "$REPO" && gitreins init)`, exit 1, **no hook written, no identity written** | 2026-12-03 | **PASS** — refusal verbatim, `hook_written=no`, `gitconfig_written=no` |
| 9 | CF-266 apply-side: pin on `PATH` only, config present, no network | stub `gitreins 0.17.1` on `PATH`, `PIP_NO_INDEX=1`, fresh `GITREINS_VENV` [scripts/install-gitreins.sh:166-170] | never writes a hook pinned to a missing interpreter: provision the venv or fail closed naming the row | 2026-12-03 | **PASS** — `..  gitreins 0.17.1 on PATH (…) is not the binary the hook pins to`, venv created, pip failed offline (`FAIL  install — pip exited 1`), `hook_written=no` |
| 10 | CF-266 check-side: a hook that names an absent interpreter | seeded hook pinning `<venv>/bin/gitreins` that does not exist [scripts/install-gitreins.sh:127-129] | `FAIL  hook — … calls <path> which does not exist or is not executable`, never `GITREINS: PASS` | 2026-12-03 | **PASS** — the row names the missing interpreter; the run also FAILs `gitreins` (pin on `PATH` only) and exits 1 |

Transcript 1 — the primary measurement, on this host, as delivered (`$HOME/repo` genuinely absent, and the host's gitreins is 0.23.0 against the 0.17.1 pin):

```
$ bash scripts/install-gitreins.sh --check; echo "EXIT=$?"
gitreins on the node — repo=~/repo pin=0.17.1
  PASS  python3 — Python 3.14.4
  PASS  pip — parent ensurepip pip 25.1.1 — --apply bootstraps the venv's own pip from it
  FAIL  gitreins — version 0.23.0 on PATH (~/.local/bin/gitreins) != pin 0.17.1 — run --apply
  FAIL  repo — ~/repo is not a directory — the gate has nothing to protect
  PASS  identity — totalwindupflightsystems <totalwindupflightsystems@gmail.com>

GITREINS: FAIL (2)
EXIT=1
```

Note what this run proves that the 2026-11-05 run could not: the `gitreins` row now reports the PATH hit *as a failure*, because the hook this installer writes would pin `$VENV/bin/gitreins`, which does not exist here. The old row could not tell the two sources apart; the new row refuses to.

Transcript 2 — checks 2 and 3 (scratch repos, isolated `HOME`):

```
$ NODE_REPO=<scratch>/bare bash scripts/install-gitreins.sh --check; echo "EXIT=$?"
  PASS  python3 — Python 3.14.4
  PASS  pip — parent ensurepip pip 25.1.1 — --apply bootstraps the venv's own pip from it
  FAIL  gitreins — version 0.23.0 on PATH (~/.local/bin/gitreins) != pin 0.17.1 — run --apply
  FAIL  config — <scratch>/bare/.gitreins/config.yaml absent — the gate has no policy
  FAIL  hook — no pre-commit at <scratch>/bare/.git/hooks/pre-commit — the gate is not installed there; run --apply
  PASS  identity — totalwindupflightsystems <totalwindupflightsystems@gmail.com>

GITREINS: FAIL (3)
EXIT=1

$ env -i PATH=/usr/bin:/bin HOME=<scratch>/home3 NODE_REPO=<scratch>/bare bash scripts/install-gitreins.sh --check; echo "EXIT=$?"
  PASS  python3 — Python 3.14.4
  PASS  pip — parent ensurepip pip 25.1.1 — --apply bootstraps the venv's own pip from it
  FAIL  gitreins — absent (no <scratch>/home3/gitreins-venv/bin/gitreins and none on PATH) — run --apply
  FAIL  config — <scratch>/bare/.gitreins/config.yaml absent — the gate has no policy
  FAIL  hook — no pre-commit at <scratch>/bare/.git/hooks/pre-commit — the gate is not installed there; run --apply
  FAIL  identity — git user.name/user.email unset — a commit from this node is unattributed

GITREINS: FAIL (4)
EXIT=1
```

Transcript 3 — check 4, the suite's leg:

```
$ bash -n scripts/install-gitreins.sh; echo "syntax_exit=$?"
syntax_exit=0
$ out=$(/bin/bash scripts/install-gitreins.sh --apply --repo "$PWD" --author-name "" --author-email "" 2>&1); echo "refuse_exit=$?"
refuse_exit=1
  FAIL  identity — --author-name and --author-email are required on --apply (a node that commits anonymously is worse than one that refuses)
```

Transcript 4 — check 8, the CF-267 refusal that replaced the old inert-hook shape:

```
$ HOME=<scratch>/home8 /bin/bash scripts/install-gitreins.sh --apply --repo <scratch>/noconfig \
    --author-name fixture --author-email fixture@example.invalid; echo "EXIT=$?"
  FAIL  config — <scratch>/noconfig/.gitreins/config.yaml absent — initialize with: (cd "<scratch>/noconfig" && gitreins init)
EXIT=1
hook_written=no
gitconfig_written=no
```

Transcript 5 — checks 9 and 10, the CF-266 arms (stub gitreins on `PATH`, no network):

```
$ HOME=<scratch>/cf266/home PATH=<scratch>/cf266/bin:/usr/bin:/bin PIP_NO_INDEX=1 GITREINS_VENV=<scratch>/cf266/venv \
    /bin/bash scripts/install-gitreins.sh --apply --repo <scratch>/cf266/repo \
    --author-name fixture --author-email fixture@example.invalid; echo "EXIT=$?"
  ..    gitreins 0.17.1 on PATH (<scratch>/cf266/bin/gitreins) is not the binary the hook pins to — installing the pin into <scratch>/cf266/venv
  ..    creating <scratch>/cf266/venv
  PASS  venv — <scratch>/cf266/venv
  ..    installing gitreins==0.17.1 into the venv
  FAIL  install — pip exited 1 — log <scratch>/cf266/home/.gitreins-install-0.17.1.log
EXIT=1
hook_written=no

$ NODE_REPO=<scratch>/cf266/repo2 GITREINS_VENV=<scratch>/cf266/venv PATH=<scratch>/cf266/bin:/usr/bin:/bin \
    HOME=<scratch>/cf266/home bash scripts/install-gitreins.sh --check; echo "EXIT=$?"
gitreins on the node — repo=<scratch>/cf266/repo2 pin=0.17.1
  PASS  python3 — Python 3.14.4
  PASS  pip — venv pip present (pip 25.1.1 from <scratch>/cf266/venv/lib/python3.14/site-packages/pip (python 3.14))
  FAIL  gitreins — version 0.17.1 at pin 0.17.1 but only on PATH (<scratch>/cf266/bin/gitreins) — <scratch>/cf266/venv/bin/gitreins is absent, so the pinned hook cannot run; run --apply
  PASS  config — <scratch>/cf266/repo2/.gitreins/config.yaml
  FAIL  hook — <scratch>/cf266/repo2/.git/hooks/pre-commit calls <scratch>/cf266/venv/bin/gitreins which does not exist or is not executable — every commit there fails closed until --apply
  FAIL  identity — git user.name/user.email unset — a commit from this node is unattributed

GITREINS: FAIL (3)
EXIT=1
```

The venv in transcript 5 exists because arm 9 created it before pip failed offline; arm 10's `pip` row reads that venv's bootstrapped pip. Arm 10's `FAIL  hook` names the interpreter the seeded hook would exec — the exact certification the pre-CF-266 row could not make.

## 4. Metrics emitted

**NONE.** No counter, histogram, gauge, span or timing is emitted anywhere: the file has no `date`, no duration measurement, no machine-readable output, and its entire vocabulary is `say`/`ok`/`bad`/`note` text [scripts/install-gitreins.sh:78-146] over `printf` [scripts/lib.sh:5-9]. The one countable quantity is `FAILED`, a shell variable incremented by `bad` [scripts/lib.sh:7] and consumed exactly twice — the verdict text `GITREINS: FAIL ($FAILED)` [scripts/install-gitreins.sh:146] and the exit status `[ "$FAILED" -eq 0 ]` [scripts/install-gitreins.sh:147]. Why none is appropriate: this is a one-shot installer/checker invoked by hand or by a provisioning step, with no rate, queue or latency to instrument; its durable record is the operator's terminal plus `$HOME/.gitreins-install-$PIN.log` for the pip leg [scripts/install-gitreins.sh:176]. Whether the gate is armed on a node is answerable only by re-running `--check` or by the peer's probe row [scripts/bunker-provision.sh:390-393]; nothing aggregates it.

## 5. Log lines it can generate

All rows are `printf` output; the format strings and spacing live in `lib.sh` [scripts/lib.sh:5-9]. Tag = **evidentiary** when the line was observed in the runs recorded in §3, **descriptive** when it is a literal string in the file that no recorded run reached.

- `gitreins on the node — repo=<path> pin=<version>` — **evidentiary**: the header, naming the two values every later row is judged against [scripts/install-gitreins.sh:78].
- `  PASS  python3 — Python 3.14.4` — **evidentiary**: the interpreter found, printed with its own `--version` [scripts/install-gitreins.sh:80].
- `  FAIL  python3 — absent — gitreins is a python package` — **descriptive**: the fatal first row; `return 1` immediately after [scripts/install-gitreins.sh:81].
- `  PASS  pip — venv pip present (…)` — **evidentiary** (arm 10): the venv already carries a pip [scripts/install-gitreins.sh:92].
- `  PASS  pip — parent ensurepip pip 25.1.1 — --apply bootstraps the venv's own pip from it` — **evidentiary** (arms 1-3): the CF-559 fallback — the parent's `ensurepip` is the capability that matters before the venv exists [scripts/install-gitreins.sh:94].
- `  FAIL  pip — no pip in $VENV and python3 -m ensurepip is unavailable — the install venv cannot be provisioned; install a python3 with ensurepip` — **descriptive**: the only pip FAIL; it names the remedy [scripts/install-gitreins.sh:96].
- `  FAIL  gitreins — absent (no <venv>/bin/gitreins and none on PATH) — run --apply` — **evidentiary** (arm 3): absence, naming both places that were searched [scripts/install-gitreins.sh:101].
- `  PASS  gitreins — version 0.17.1 at pin 0.17.1 from $VENV/bin/gitreins` — **descriptive**: the read-back found the pin *in the venv* [scripts/install-gitreins.sh:104].
- `  FAIL  gitreins — version <v> from $VENV/bin/gitreins != pin <PIN> — run --apply` — **descriptive**: drift at the pinned location [scripts/install-gitreins.sh:106].
- `  FAIL  gitreins — version <v> at pin <PIN> but only on PATH (<path>) — $VENV/bin/gitreins is absent, so the pinned hook cannot run; run --apply` — **evidentiary** (arm 10): the CF-266 row — the pin matches somewhere the hook will never call [scripts/install-gitreins.sh:111].
- `  FAIL  gitreins — version <v> on PATH (<path>) != pin <PIN> — run --apply` — **evidentiary** (arms 1-2): this host's row [scripts/install-gitreins.sh:113].
- `  PASS  config — <repo>/.gitreins/config.yaml` — **evidentiary** (arm 10): the policy file exists [scripts/install-gitreins.sh:118].
- `  FAIL  config — <repo>/.gitreins/config.yaml absent — the gate has no policy` — **evidentiary** (arms 2-3): [scripts/install-gitreins.sh:118].
- `  FAIL  config — <repo>/.gitreins/config.yaml absent — initialize with: (cd "<repo>" && gitreins init)` — **evidentiary** (arm 8): the `--apply`-side refusal that replaced the inert-hook write [scripts/install-gitreins.sh:158] [scripts/install-gitreins.sh:200] [scripts/install-gitreins.sh:234].
- `  PASS  hook — pre-commit calls <path> (executable)` — **descriptive**: the interpreter is resolved, not just grepped [scripts/install-gitreins.sh:131].
- `  FAIL  hook — no pre-commit at <repo>/.git/hooks/pre-commit — the gate is not installed there; run --apply` — **evidentiary** (arms 2-3): [scripts/install-gitreins.sh:122].
- `  FAIL  hook — <hook> is not executable — git skips it, so the gate never runs` — **descriptive**: [scripts/install-gitreins.sh:124].
- `  FAIL  hook — <hook> names no gitreins interpreter — it is not a GitReins gate` — **descriptive**: a hook without a callable `gitreins` token [scripts/install-gitreins.sh:126].
- `  FAIL  hook — <hook> calls <path> which does not exist or is not executable — every commit there fails closed until --apply` — **evidentiary** (arm 10): the dead-hook row [scripts/install-gitreins.sh:129].
- `  FAIL  repo — ~/repo is not a directory — the gate has nothing to protect` — **evidentiary** (arm 1): the row that fires on this host [scripts/install-gitreins.sh:134].
- `  PASS  identity — totalwindupflightsystems <totalwindupflightsystems@gmail.com>` — **evidentiary** (arms 1-2): the global identity read back [scripts/install-gitreins.sh:140].
- `  FAIL  identity — git user.name/user.email unset — a commit from this node is unattributed` — **evidentiary** (arm 3): both keys empty [scripts/install-gitreins.sh:142].
- `GITREINS: PASS — the gate is present on this node` — **descriptive**: the success verdict [scripts/install-gitreins.sh:146].
- `GITREINS: FAIL (n)` — **evidentiary** (arms 1-3, 10): the verdict carries the count, which is the only aggregate the script produces [scripts/install-gitreins.sh:146].
- `  FAIL  identity — --author-name and --author-email are required on --apply (a node that commits anonymously is worse than one that refuses)` — **evidentiary** (arm 4): the refusal the suite gates on [scripts/install-gitreins.sh:155] [tests/selftest.sh:4128-4134].
- `  PASS  gitreins — already at pin 0.17.1 in $VENV (no install)` — **descriptive**: the skip branch — now keyed on the *venv* source, so a `PATH`-only pin no longer skips the install [scripts/install-gitreins.sh:161-162].
- `  ..    gitreins <v> on PATH (<path>) is not the binary the hook pins to — installing the pin into $VENV` — **evidentiary** (arm 9): the CF-266 note that replaces the silent skip [scripts/install-gitreins.sh:167].
- `  ..    $VENV carries gitreins <v>, pin is <PIN> — installing the pin into $VENV` — **descriptive**: the venv-drift twin [scripts/install-gitreins.sh:169].
- `  ..    creating <venv>` — **evidentiary** (arm 9): `note`-formatted progress before the venv is made [scripts/install-gitreins.sh:172].
- `  PASS  venv — <venv>` — **evidentiary** (arm 9): [scripts/install-gitreins.sh:174].
- `  FAIL  venv — python3 -m venv failed (python3-venv missing?)` — **descriptive**: the only place the `venv` dependency is named [scripts/install-gitreins.sh:173].
- `  ..    installing gitreins==0.17.1 into the venv` — **evidentiary** (arm 9): progress; the pip output itself goes to the log, not the terminal [scripts/install-gitreins.sh:176-177].
- `  PASS  install — gitreins 0.17.1 in $VENV (log ~/.gitreins-install-0.17.1.log)` — **descriptive**: install plus the path of the swallowed pip log [scripts/install-gitreins.sh:181].
- `  FAIL  install — installed <v> (<src>) but the pin is <PIN> (log <path>)` — **descriptive**: pip succeeded and the read-back still disagreed — the row that catches a lying index [scripts/install-gitreins.sh:183].
- `  FAIL  install — pip exited <n> — log <path>` — **evidentiary** (arm 9): pip's status, with the log path as the only route to the reason [scripts/install-gitreins.sh:186].
- `  PASS  path — ~/.local/bin/gitreins -> <venv>/bin/gitreins` — **descriptive**: the symlink that puts the pinned binary on `PATH` [scripts/install-gitreins.sh:190].
- `  FAIL  path — could not link ~/.local/bin/gitreins` — **descriptive**: non-fatal; the run continues to the hook [scripts/install-gitreins.sh:191].
- `  PASS  hook — already present in <repo>, calls <path> (left untouched)` — **descriptive**: an existing hook is now **inspected** — it passes only when its resolved interpreter exists and is executable [scripts/install-gitreins.sh:203-205].
- `  FAIL  hook — existing <hook> calls <path> which does not exist or is not executable — every commit there fails closed; remove that hook and re-run --apply` — **descriptive**: the incumbent hook whose interpreter is gone [scripts/install-gitreins.sh:207].
- `  FAIL  hook — refusing to write <hook> — $VENV/bin/gitreins does not exist or is not executable, so a hook pinned to it would fail every commit` — **descriptive**: the CF-266 apply-side guard; never reached in arm 9 because pip failed first [scripts/install-gitreins.sh:212].
- `  PASS  hook — written, pinned to <venv>/bin/gitreins` — **descriptive**: the hook is written to a temporary file, re-checked for the config, then renamed over the target [scripts/install-gitreins.sh:214-237].
- `  FAIL  hook — could not create temporary hook beside <hook>` — **descriptive**: [scripts/install-gitreins.sh:216].
- `  FAIL  hook — could not write <repo>/.git/hooks/pre-commit` — **descriptive**: [scripts/install-gitreins.sh:231] [scripts/install-gitreins.sh:239].
- `  FAIL  repo — <repo> is not a directory` — **descriptive**: the `--apply`-side repo row [scripts/install-gitreins.sh:243].
- `  PASS  identity — user.name set to <name>` / `  FAIL  identity — could not set user.name` — **descriptive**: the write and its failure, one pair per key [scripts/install-gitreins.sh:246-249].
- `  PASS  co_author — CODING_HERMES_CO_AUTHOR appended to <env> (not printed)` — **descriptive**: the value is deliberately absent from the row [scripts/install-gitreins.sh:259].
- `  PASS  co_author — CODING_HERMES_CO_AUTHOR already present (not printed)` — **descriptive**: the idempotent arm [scripts/install-gitreins.sh:256].
- `unknown argument: --bogus` — **descriptive** at this tip: printed before the usage block, exit 2 [scripts/install-gitreins.sh:275] (the 2026-11-05 run observed it; not re-run this pass).

No level, logger, timestamp or destination exists: every line above is stdout from `printf`, and the only file either mode writes for diagnosis is the pip log [scripts/install-gitreins.sh:176].

## 6. Failure modes

Direction is the module's measured behaviour. `fail closed` = the run stops or exits non-zero; `fail open` = the artifact is still produced from a weaker source; `degraded` = the run continues with a missing row.

| Failure | Presents as | Direction | Distinguished from | Recovery |
|---|---|---|---|---|
| `python3` absent | `  FAIL  python3 — absent — gitreins is a python package` then `return 1` [scripts/install-gitreins.sh:80-81] | **fail closed**, and diagnostics-degraded: the other five rows are never printed, so the operator sees one FAIL for a node that is missing everything | The `--apply` arm prints `absent — cannot install gitreins` and returns before touching the venv [scripts/install-gitreins.sh:152] | install python3, rerun `--check` |
| pip capability missing | `  FAIL  pip — no pip in $VENV and python3 -m ensurepip is unavailable …` and the run **continues** [scripts/install-gitreins.sh:96] | **degraded in `--check`** (row fails, exit still non-zero at the end [scripts/install-gitreins.sh:147]); **fail closed in `--apply`** at the install [scripts/install-gitreins.sh:178-186] | A pip that exists but cannot reach the index fails later, at `FAIL  install — pip exited <n>` [scripts/install-gitreins.sh:186] | install a python3 with `ensurepip`, or provision the venv's pip |
| `gitreins` absent or below/above the pin | `  FAIL  gitreins — absent …` or one of the two version rows [scripts/install-gitreins.sh:101-113] | **fail closed** at the end of `check`; `--apply` treats any non-pin or `PATH`-only source as installable and repairs it into the venv [scripts/install-gitreins.sh:160-187] | Absent, venv-mismatch, `PATH`-only-at-pin and `PATH`-mismatch have four different wordings, but each is one FAIL | `--apply` |
| `awk` absent while `gitreins` is present | the version collapses to empty, so the row reads `absent` [scripts/install-gitreins.sh:48] [scripts/install-gitreins.sh:101] | **fail closed, misdiagnosed** — the operator is told the binary is missing when the parser is | A real absence also names the two searched paths; here the path text is `$VENV/bin/gitreins and none on PATH`, which is true, so the lie is in the word "absent" | install awk, or read `gitreins --version` by hand |
| Repo directory missing | `  FAIL  repo — <path> is not a directory — the gate has nothing to protect` [scripts/install-gitreins.sh:134] | **fail closed**, but the `config` and `hook` rows are skipped entirely [scripts/install-gitreins.sh:116-135], so one FAIL stands for three unknowns | A repo that exists but is unarmed produces the `config`/`hook` FAILs instead [scripts/install-gitreins.sh:118-132] | pass `--repo` / set `NODE_REPO` [scripts/install-gitreins.sh:25] [scripts/install-gitreins.sh:270] |
| `.gitreins/config.yaml` absent while a **pre-existing** hook exists | `  FAIL  config — … absent — the gate has no policy` [scripts/install-gitreins.sh:118]; the hook itself exits 0 [scripts/install-gitreins.sh:223-225] | **fail OPEN at commit time** — commits land ungraded — even though `--check` exits non-zero, because the two conditions are graded separately and nothing enforces `config` before a commit | `FAIL  hook` means there is no hook at all; this case has a hook that declines to act. `--apply` can no longer *create* this state (CF-267): it refuses the config-less repo before any write [scripts/install-gitreins.sh:157-158] | `gitreins init` in that repo, then re-run `--check` (the script's comment records the measured 0.17.1 install behaviour [scripts/install-gitreins.sh:195-198]) |
| Hook absent or not executable | `  FAIL  hook — no pre-commit at <repo>/.git/hooks/pre-commit — the gate is not installed there; run --apply` [scripts/install-gitreins.sh:122] | **fail closed** in the check; at commit time git simply runs nothing, i.e. **fail open** | A hook that exists but names no gitreins interpreter, or one whose interpreter is gone, lands in its own named row [scripts/install-gitreins.sh:126] [scripts/install-gitreins.sh:129] | `--apply` writes one [scripts/install-gitreins.sh:214-241], or `gitreins install` |
| Identity unset | `  FAIL  identity — git user.name/user.email unset — a commit from this node is unattributed` [scripts/install-gitreins.sh:142] | **fail closed in `--apply`** — it refuses before installing anything [scripts/install-gitreins.sh:154-155] | An identity that is set globally but wrong is indistinguishable here; the row only prints what it found [scripts/install-gitreins.sh:140] | pass `--author-name` and `--author-email`, or set `GIT_AUTHOR_NAME`/`GIT_AUTHOR_EMAIL` [scripts/install-gitreins.sh:27-28] |
| `python3 -m venv` fails | `  FAIL  venv — python3 -m venv failed (python3-venv missing?)` then `return 1` [scripts/install-gitreins.sh:173] | **fail closed** — no hook is written, so the repo stays unarmed rather than half-armed | A pip failure happens later and names pip [scripts/install-gitreins.sh:186] | install the distro's `python3-venv`, rerun |
| pip install fails or the read-back disagrees | `  FAIL  install — pip exited <n> — log <path>` or `installed <v> (<src>) but the pin is <PIN>` [scripts/install-gitreins.sh:183-186] | **fail closed** — `return 1` before the symlink and the hook, so nothing is left pointing at a wrong binary | A version mismatch on a pre-existing venv install is caught earlier, before any pip run [scripts/install-gitreins.sh:168-169] | read the log at `$HOME/.gitreins-install-$PIN.log` [scripts/install-gitreins.sh:176] |
| Symlink fails | `  FAIL  path — could not link ~/.local/bin/gitreins` [scripts/install-gitreins.sh:191] | **degraded** — no `return`, the hook is still written and still pins the absolute venv path, so the gate works for that repo and `gitreins` is simply not on `PATH` | A wrong pin fails earlier, at the install row [scripts/install-gitreins.sh:183] | create the link by hand, or fix `$HOME/.local/bin` permissions |
| An existing hook is present | `  PASS  hook — already present in <repo>, calls <path> (left untouched)` [scripts/install-gitreins.sh:205] | **fail closed on a dead incumbent** — since CF-266 the incumbent is inspected: if the interpreter it names is gone, the row is a FAIL naming the path, not a pass [scripts/install-gitreins.sh:203-207] | A hook without a callable gitreins token fails as `names no gitreins interpreter` [scripts/install-gitreins.sh:126] | remove the dead hook and re-run `--apply` |
| **D-1 — FIXED (CF-266, `e759c51c`)**: install skipped, hook still written with the venv path | pre-fix: `PASS  gitreins — already at pin (no install)` + `PASS  hook — written`, then every commit died `No such file or directory`. At this tip: the `PATH`-only pin produces the `but only on PATH` FAIL in `--check` [scripts/install-gitreins.sh:111] and the `is not the binary the hook pins to` note plus a real venv install (or a named refusal) in `--apply` [scripts/install-gitreins.sh:166-170] [scripts/install-gitreins.sh:209-212] | the 2026-11-05 lie is now three separate named rows, each **fail closed** | A correct install prints `PASS  install` and links a binary that exists [scripts/install-gitreins.sh:181-190] | fixed in the tree; the regression arms live at [tests/selftest.sh:4136-4223] |
| **D-6 — FIXED (CF-267, `b03fcae0`)**: `--apply` armed a config-less repo | pre-fix: hook written, `FAIL  config` afterwards, hook exits 0 forever. At this tip: `FAIL  config — … absent — initialize with: (cd "$REPO" && gitreins init)` before any install step, and again beside the hook write [scripts/install-gitreins.sh:157-158] [scripts/install-gitreins.sh:199-200] [scripts/install-gitreins.sh:233-235] | **fail closed**; no hook, no identity write (§3 arm 8) | A repo whose config appears *between* the precondition and the write still passes the re-check [scripts/install-gitreins.sh:233-235] | fixed in the tree; the regression test is `tests/harness/cf267-install-gitreins.sh` |
| `--repo` supplied with no value | `scripts/install-gitreins.sh: line 270: $2: unbound variable`, exit 1, no usage block [scripts/install-gitreins.sh:270] | **fail closed**, abrupt: `set -u` kills the shell mid-parse | An unknown flag prints `unknown argument:` plus usage and exits 2 [scripts/install-gitreins.sh:275] | pass a value |
| `lib.sh` missing beside the script | `lib.sh: No such file or directory` then `say: command not found` ×3, exit 1 [scripts/install-gitreins.sh:17] | **fail closed as a crash**, not as rows — the report is unreadable and the failure is not attributable from its text | Every other failure in this table is a named `  FAIL  <key> —` row [scripts/lib.sh:7] | restage the script with the repo's `scripts/lib.sh` |

## 7. Environment and settings it reads

| Setting | Where read | Default | Effect of missing |
|---|---|---|---|
| `--check` / `--apply` | positional parsed in the loop [scripts/install-gitreins.sh:269] | `--check` [scripts/install-gitreins.sh:26] | bare invocation is a check; nothing is installed |
| `--repo <path>` | arg parser [scripts/install-gitreins.sh:270] | `$NODE_REPO`, else `$HOME/repo` [scripts/install-gitreins.sh:25] | with no `--repo` and no variable, the gate is graded against `$HOME/repo` — the path a provisioned node actually uses |
| `--author-name <name>` | [scripts/install-gitreins.sh:271] | `$GIT_AUTHOR_NAME`, else empty [scripts/install-gitreins.sh:27] | empty on `--apply` is a refusal, exit 1 [scripts/install-gitreins.sh:154-155] |
| `--author-email <mail>` | [scripts/install-gitreins.sh:272] | `$GIT_AUTHOR_EMAIL`, else empty [scripts/install-gitreins.sh:28] | same refusal |
| `--co-author <Name <mail>>` | [scripts/install-gitreins.sh:273] | `$GIT_CO_AUTHOR`, else empty [scripts/install-gitreins.sh:29] | empty → the whole `.env` block is skipped silently [scripts/install-gitreins.sh:251] |
| `GITREINS_PIN` | `PIN="${GITREINS_PIN:-0.17.1}"` [scripts/install-gitreins.sh:19] | `0.17.1` | the default pin is used, and the log path changes with it [scripts/install-gitreins.sh:176] |
| `GITREINS_VENV` | `VENV="${GITREINS_VENV:-$HOME/gitreins-venv}"` [scripts/install-gitreins.sh:23] | `$HOME/gitreins-venv` | the default venv is used; the hook's absolute path is whatever this resolves to at write time [scripts/install-gitreins.sh:227] |
| `NODE_REPO` | `REPO="${NODE_REPO:-$HOME/repo}"` [scripts/install-gitreins.sh:25] | `$HOME/repo` | see `--repo` |
| `GIT_AUTHOR_NAME`, `GIT_AUTHOR_EMAIL`, `GIT_CO_AUTHOR` | [scripts/install-gitreins.sh:27-29] | empty | see the three flags above; note these are the *git* variable names, so an operator who already exports them gets them silently adopted |
| `$HOME/.local/bin` | `BINDIR="$HOME/.local/bin"` [scripts/install-gitreins.sh:24] | hard-coded | **no override**: the symlink target cannot be redirected without editing the file |
| `$HOME/.gitreins-install-$PIN.log` | [scripts/install-gitreins.sh:176] | `$HOME` | created by the redirect on the pip call [scripts/install-gitreins.sh:178]; the only record of a failed install |
| `$HOME/.hermes/.env` | [scripts/install-gitreins.sh:252] | created if absent, `chmod 600` [scripts/install-gitreins.sh:253-254] | only touched when `--co-author`/`GIT_CO_AUTHOR` is set; the value is written once and never printed [scripts/install-gitreins.sh:255-259] |
| The repo's `.gitreins/config.yaml` | `$REPO/.gitreins/config.yaml` [scripts/install-gitreins.sh:117] | must already exist; this script never creates it | `FAIL  config`; `--apply` refuses outright [scripts/install-gitreins.sh:157-158]; a **pre-existing** hook still exits 0 without it [scripts/install-gitreins.sh:223-225] |
| `PATH` | `command -v python3` [scripts/install-gitreins.sh:80], `command -v gitreins` [scripts/install-gitreins.sh:38] | inherited | an isolated `PATH` changes both rows at once — measured in §3 arm 3 |

The only secret-adjacent value in this file is the co-author string, and its handling matches the fleet rule's file half: created mode 600, written once, never echoed [scripts/install-gitreins.sh:252-259] (fact: FACT-05). It does arrive on argv (`--co-author`) [scripts/install-gitreins.sh:273], which that rule forbids for credentials; the value is a display name, not a credential, so the argv half is not exercised here.

## 8. Evidence of record

- **Measured 2026-12-03**, in a clean worktree of `7e0a180a` (`cf-docs-2026-12-03-14-37-14`), bash 5.3.9, git 2.53.0, python3 3.14.4 (`/usr/bin`), gitreins 0.23.0 on `PATH` (pipx) against the 0.17.1 pin: every transcript in §3 is literal terminal output, and every command in §3 was executed in the order listed. The primary run exits **1** on this host because the pin does not match the `PATH` binary and `$HOME/repo` does not exist — that measurement is the evidence, not a defect. The previous measurement (2026-11-05, `e7cf075`) is superseded; its D-1/D-6 defects are fixed in this tree and its pip row describes the pre-CF-559 check.
- **Suites that gate on this file**: `bash -n` plus the anonymous-identity refusal, asserted by substring [tests/selftest.sh:4128-4134]; the three CF-266 arms (dead-hook naming, provision-or-refuse, hook-executes-on-commit) [tests/selftest.sh:4136-4223]; and the CF-267 end-to-end regression `tests/harness/cf267-install-gitreins.sh`, which runs the pre-fix blob and the current script side by side. Nothing tests the symlink or the co-author append.
- **Peer duplication**: the provisioning probe re-implements `installed()` and grades the same two artifacts [scripts/bunker-provision.sh:360-361] [scripts/bunker-provision.sh:390-393], so the node's gate is asserted twice per provisioning run; the peer's copy still folds a `PATH` hit into the same row as a venv hit — the ambiguity CF-266 removed here — which is the peer's own gap, not this script's.
- **The evidence discipline this document follows** — a claim is only worth a re-runnable command, not a summary — is the project's own rule [docs/handbook/appendices/units/_facts.md:30] (fact: FACT-10). Per that rule, §3's commands are re-runnable as written; §5's descriptive rows are string literals, not measurements, and are tagged as such.

Defects measured while filling this section (documented, **not** fixed — `scripts/` is out of scope for this task), with the two the tree has since fixed marked as such:

1. **D-1 — FIXED (CF-266, `e759c51c`, 2026-11-08).** `--check` cannot distinguish "installed" from "on `PATH`", and `--apply` then wrote a hook to a path that did not exist. `installed()` now returns `<version> <venv|path>` [scripts/install-gitreins.sh:40-52]; a `PATH`-only pin is a named FAIL [scripts/install-gitreins.sh:111]; the hook-write refuses a missing interpreter [scripts/install-gitreins.sh:209-212]. Reproduced fixed end to end 2026-12-03 (§3 arms 9-10).
2. **D-2 — the header's stated premise about `gitreins install` is stale for the pinned version, now acknowledged in the file.** The old comment claimed `gitreins install` "skips a repo that already has .gitreins/config.yaml and writes no hook"; measured with 0.17.1 on 2026-11-05: `gitreins install` printed `Skipped: …/.gitreins/config.yaml` and still wrote both `.git/hooks/pre-commit` and `.git/hooks/pre-push` (672 and 263 bytes, exit 0). The current comment records that measured behaviour [scripts/install-gitreins.sh:195-198] and the script writes its own hook regardless — the documentation debt is repaid in the source.
3. **D-3 — `usage()` leaks shell code into the help output. STILL LIVE 2026-12-03.** `sed -n '2,16p'` [scripts/install-gitreins.sh:31] runs two lines past the comment block, which ends at line 14, so `--help` prints `set -uo pipefail` and `HERE="$(cd "$(dirname "$0")" && pwd)"` after the prose (re-measured, exit 0, §3 arm 11). Cosmetic, but it makes the documented usage block untrustworthy as a spec.
4. **D-4 — a flag with no value kills the shell instead of refusing. STILL LIVE 2026-12-03.** `--repo` with no argument hits `REPO="$2"` under `set -u` [scripts/install-gitreins.sh:270], producing `scripts/install-gitreins.sh: line 270: $2: unbound variable`, exit 1, and no usage block — while an unknown flag gets a proper `unknown argument:` + usage + exit 2 [scripts/install-gitreins.sh:275]. Two different refusal qualities for two adjacent operator mistakes.
5. **D-5 — the co-author consumer is not in this repository. STILL LIVE 2026-12-03.** `CODING_HERMES_CO_AUTHOR` is written to `$HOME/.hermes/.env` [scripts/install-gitreins.sh:258] and no file in this tree reads the name (grep returns only those writer lines). Unit 27 documents the key as `node_env.py`'s canonical unmanaged-key example — a warning surface, not a consumer. Whether the trailer is actually applied therefore cannot be verified from this repo, and the installer's `not printed` success row [scripts/install-gitreins.sh:259] is the only evidence an operator ever sees.
6. **D-6 — FIXED (CF-267, `b03fcae0`, 2026-12-03).** `--apply` never ran `gitreins install` or `gitreins init`, so it armed a repo that had no `.gitreins/config.yaml` with a hook that exits 0 forever. It now refuses before any install step [scripts/install-gitreins.sh:157-158] and re-checks beside the write [scripts/install-gitreins.sh:199-200] [scripts/install-gitreins.sh:233-235]; init is deliberately left to the operator, with the reason recorded in the file [scripts/install-gitreins.sh:195-198]. Reproduced fixed 2026-12-03 (§3 arm 8).
