# M3 — REPOSITORY

## 1. Identity

| Field | Value |
|---|---|
| Module name | REPOSITORY |
| Path | `~/code-factory/scripts/` — `clone_lane.py`, `repo_freshness.py`, `land-node-branch.sh`; gates via `install-gitreins.sh` + `.gitleaks.toml` |
| Revision | `fbc19cbc807de729e25c358fa7e94207b912f010` (code-factory HEAD at verification; `land-node-branch.sh`/`clone_lane.py`/`repo_freshness.py` byte-identical since `47d68b4`; `install-gitreins.sh` has since moved — `e759c51c` (CF-266), `4c03a29c` (CF-559), `b03fcae0` (CF-267) — and every install-gitreins locator in this chapter was re-derived at `b33ab329` on 2026-12-03 under CF-575; `tests/selftest.sh` grew +150 lines to 5,002 in `08a2c8a..fbc19cb` — every §1/§7 arm locator re-pinned, see §7) |
| Language / runtime | bash 5.3.9 + Python 3.14.9 (measured) |
| Owner lane | code-factory (node-side clone + control-host landing) |
| Status | **VERIFIED (source + both shipped arms)** — `land-node-branch.sh` (308 lines), `install-gitreins.sh` (282 lines at `b33ab329`; read in full at 180 lines under `fbc19cbc`, locators re-pinned under CF-575), `clone_lane.py` (130 lines) read in full; the shipped landing arm `cf213-land-node-branch` (`tests/selftest.sh:2464-2730`) and the freshness arm `cf244-node-freshness` (`:3434-3671`) were both run standalone (`SHIPPED_LANDING_ARM_RC=0`, `LANDING_ARM_FAILURES=0`; `SHIPPED_FRESHNESS_ARM_RC=0`, `FRESHNESS_ARM_FAILURES=0`); `repo_freshness.py` body not read line-by-line (its 662-line source is unread, though its behaviour is exercised by the cf244 arm's 13 sub-cases). **S3 hook *enforcement* is UNVERIFIED (B10):** the landing arm proves landing behaviour, not that git invokes the installed pre-commit gate — a disposable rejecting-commit fixture that resolves the effective `core.hooksPath` and proves a refused commit cannot advance HEAD is the missing evidence (§11) |

## 2. Purpose, authority and position

Gives the node the right tree and gives finished work its path into `origin/main`
(`land-node-branch.sh`). It decides what a landing may publish (an explicit
`<merge_sha>:refs/heads/<main>`, never `HEAD`), what the gate may allow, and when a clone is too
stale. It may not decide what work is *worth* landing — that is the foreman/board (M4).

**What breaks if this module is absent.** The node has no right tree and work cannot leave it.
`land-node-branch.sh` is the landing path for a finished node task — the result envelope names
`branch` and `commit` (`node-bus-worker.py:1187-1188`) and this script is what an operator (or an
out-of-repo foreman step) runs with `--branch/--commit` to merge them. **Nothing in-repo invokes it**
(F3-5): `grep -rn 'land-node-branch' scripts/ tests/` matches the script itself (`scripts/land-node-branch.sh:2,4,120`) and the selftest arm (`tests/selftest.sh:2464,2470,2471,2472,2478,2507,2730` — the BEGIN banner, the `bash -n` syntax arm, and the `cf213` usage arm). The envelope *names* the fields; it does
not *call* the lander. M3 owns F5 LANDING, a primary flow — but the landing step is operator-triggered.

**What breaks if it lies.** A landing that reports success without the commit actually in
`origin/main` is the exact defect the script is built to refuse: it pushes an explicit object,
re-fetches, and proves `git merge-base --is-ancestor` (`:278-300`). The PASS row belongs to the
proof, never to the merge (`:23`).

## 3. Submodule inventory

| Submodule | Unit | Classification | Evidence (invoking line) |
|---|---|---|---|
| S1a clone a lane row | `clone_lane.py` | **operator-invoked (optional)** | `clone_lane.py:129` `main()` is the entrypoint; `grep -rn 'clone_lane' scripts/ tests/` matches only the file itself and `tests/test_clone_lane.py` — no lane/cron/timer/unit invokes it (B07 / B09 re-grade: was misclassified **active** on the strength of a `main()` entrypoint, which proves executability, not activation) |
| S1b track freshness | `repo_freshness.py` | **unproven** | no in-repo invoker measured — `grep -rn 'repo_freshness' scripts/ tests/ config/` matches a comment (`verify-node.sh:155`), a docstring (`node_freshness.py:7`), and a selftest parse check (`tests/selftest.sh:2329`); the OUTLINE *active* rule is not satisfied by evidence, and the body is unread. **CF-297 (2026-12-02) changed the verdict contract** (code is authority; the audit text above pre-dates it): any `FAIL` row ⇒ `FRESHNESS: FAIL`; a run that measured nothing ⇒ `FRESHNESS: UNVERIFIED` (never `PASS`); a `WARN` whose fetch failed ⇒ `FRESHNESS: UNVERIFIED`; `--gate` exits 1 on all three, so an unproven measurement can no longer read as fresh. Unmeasurable workdirs are named in aggregate (`unmeasurable (N): <name> [<kind>]`) and `--json` carries `measured`, `verdict_status`, `verdict`. Proven by the CF-297 arm in `tests/selftest.sh` plus a pre-fix red control |
| S2 land a branch | `land-node-branch.sh` | **operator-invoked (optional)** | owns F5 LANDING; **no in-repo invoker** — `grep -rn 'land-node-branch' scripts/ tests/` matches only the script itself and `tests/selftest.sh` (syntax + usage arms). An earlier citation that it is "invoked by the node's result envelope" was fabricated (B04); an operator or out-of-repo foreman step runs it with `--branch/--commit` from the envelope. Since CF-315 the lander also settles **attribution**: `--run-id` (else `$CF_RUN_ID`) turns on a `run_trailer` assertion over the landed commit's body (`:191-211`), so a landing whose commit lacks the trailer (`:202-203`) or carries a different id (`:205-206`) is refused before any ref moves; with no run id supplied it lands and prints `not asserted` (`:210`) |
| S2b node commit path | `scripts/node-commit.sh` | **operator-invoked (optional)** | the node's commit entry point, added by CF-315; no in-repo invoker — `grep -rn 'node-commit' scripts/ tests/` matches the script and the selftest arm only. It commits in the node workdir and writes `Run-Id: <run_id>` as the body's trailer from `--run-id`, else `$CF_RUN_ID` (`:85`); no run id at all is a **refusal**, not a default (`:86-87`), and a body already carrying a different trailer is refused rather than rewritten (`:121-127`) — one commit cannot carry two run ids |
| S3 commit hooks and gates | `install-gitreins.sh`, `.gitleaks.toml`, `core.hooksPath` | **active** | hook generated by `install-gitreins.sh:203-241` into the target repo's `.git/hooks/pre-commit` (untouched-if-present `:203-208`, CF-266 dead-interpreter refusal `:209-212`, write path `:213-241`); `.gitleaks.toml` `[allowlist].paths` excludes generated bytecode (`'''__pycache__/'''`, `'''\.pyc$'''`, `:57-58`) because **tier-1 grades the working tree** (`gitleaks detect --no-git`) while the **commit guard grades staged files only** — on 2026-11-07 tier-1 reported rule `private-key` at `the generated test-node-provisioning bytecode file:35` (the synthetic PEM fixture `tests/test_node_provisioning.py` writes to prove a 0644 deploy key is refused) and failed verdict `c46e82aa` (CF-003) with lint, tests and tier-2 all PASS; bytecode is gitignored, so the exclusion cannot hide a key that is committable |
| S4 worktree lifecycle | `worktree_census.py` | **operator-invoked (optional)** | `python3 scripts/worktree_census.py` reports every registry entry; `reap` defaults to dry-run, and only `reap --apply` can remove eligible linked trees. Fixture and mutation coverage: `python3 -m unittest tests.test_worktree_census`, invoked by the CF-390 selftest arm |

**Finding F3-2.** `clone_lane.py` does **not** clone a git repository. It clones a **lane row** in
the scheduler DB: it reads the source `projects` row (`:74`), copies its fields (`:82-97`), and
INSERTs/UPDATEs the destination (`:107-118`) with `enabled=0` (`:88`) and `repo_url`
`local:~/code-factory` (`:89`). The node's actual git checkout is produced by the provisioner (M1),
not by `clone_lane.py`.

## 4. Dependencies

**4a. Runtime dependencies**

| Dependency | Version constraint | Where | How absence is detected |
|---|---|---|---|
| git | any (`rev-parse`, `merge-base`, `worktree`, `ls-remote`) | control host | `refuse workdir "not a git worktree"` (`:124`) |
| bash | >= 4 | control host | `set -u` + `lib.sh` helper abort |
| gitreins (gate) | `== 0.17.1` pin | node venv, absolute path | `bad "gitreins" "version $ver from $VENV/bin/gitreins != pin $PIN — run --apply"` (`install-gitreins.sh:106`; PATH-only variant `:113`) |
| gitleaks rules | `sk-api-key`, `ghp_`, `glpat-`, `AIza` custom rules | `.gitleaks.toml:11-33` | gitreins guard run |

**4b. Library contracts**

| Import | Provider | Contract relied on | If it changes |
|---|---|---|---|
| `lib.sh` | this repo | `ok`/`bad`/`say`/`note` | `refuse` (`land-node-branch.sh:53-58`) is local, not shared |
| gitreins guard | external | Tier 1 guards on staged changes, `--quality-async` | a bare `gitreins` on PATH can run a different version (DF-011) |

**4c. Service contracts** — see §6.

## 5. Settings register

| Setting | Default | Range | Governs | What breaks if changed |
|---|---|---|---|---|
| `GITREINS_PIN` | `0.17.1` (`install-gitreins.sh:19`) | exact version | gate binary pin | a non-matching installed version → `bad "gitreins" "version … != pin"` (`:106`) |
| `GITREINS_VENV` | `$HOME/gitreins-venv` (`:23`) | a `$HOME` path | where the pinned binary lives | the hook hardcodes this venv path (`:227`); moving it breaks the hook |
| `REMOTE` / `MAIN` | `origin` / `main` (`land-node-branch.sh:38`) | git ref names | push/fetch targets | a different remote is an explicit operator choice |
| `--run-id` / `CF_RUN_ID` | unset; `--run-id` wins, else `CF_RUN_ID` (`land-node-branch.sh:196`, `node-commit.sh:85`) | a bare identifier `^[A-Za-z0-9][A-Za-z0-9._-]*$`, max 128 chars (`node-commit.sh:89-90`) | whether the `Run-Id:` trailer is written and asserted | **set** and the landed commit lacks it or names a different id → `LAND: REFUSED — run_trailer` and no ref moves; **unset** → the lander lands and prints `not asserted` (`:210`), while `node-commit.sh` refuses the commit outright (`:86-87`) |
| `GATE` (`--gate-cmd`) | **empty** (`:41`), set only by `--gate-cmd` (`:114`) | a shell command | the optional pre-merge gate | **when empty, no gate runs** (`run_gate` guards `[ -n "$GATE" ] || return 0` at `:81`): `land-node-branch.sh` publishes with no project gate by default |
| `repo_freshness --bound` | 0 (`repo_freshness.py:559`) | int commits | behind-count before a workdir is FAIL | a higher bound tolerates a staler workdir |
| `repo_freshness --gate` | off (`:565`) | flag | exit 1 when any workdir FAILs | without it a stale row does **not** fail the process |
| `repo_freshness --strict` | off (`:570`) | flag | escalate WARN (unmeasurable) → FAIL | without it an unknown measurement does **not** fail |
| `repo_freshness --no-fetch` | off (`:575`) | flag | measure local refs only, no network | on it avoids mutation/fetch |
| `repo_freshness --max-fetch-age` | None (`:581`) | seconds | FAIL when the last fetch is older | off by default |
| `repo_freshness --jobs` | 8 (`:588`) | int | parallel workdir probes | lower serialises |
| `repo_freshness --timeout` | 60 s (`:591`) | int | per-git-command timeout | too low fails slow remotes |
| `.gitleaks.toml` `[allowlist].paths` | bytecode entries `'''__pycache__/'''` + `'''\.pyc$'''` (`.gitleaks.toml:57-58`) | unanchored regex list matched against the file path | **which files tier-1 grades** | tier-1 grades the **working tree** (`gitleaks detect --no-git`) while the commit guard grades **staged files only**; bytecode is gitignored, so the exclusion can only drop files that can never be committed. Without it tier-1 reports rule `private-key` at `the generated test-node-provisioning bytecode file:35` (2026-11-07) and no verdict on this repo can pass. Deleting the entries reds `tests/selftest.sh` §34 `bytecode-allowlist-loadbearing`; widening one (e.g. `.*\.py`) mutes real sources and reds `bytecode-allowlist` / `bytecode-allowlist-control` |

**Gate-by-default correction (F3-3).** `land-node-branch.sh:38` initialises `GATE=""`; `:108` sets it
only from `--gate-cmd`; `run_gate` (`:74`) guards `[ -n "$GATE" ] || return 0` (`:75`) and is called
at `:192`/`:206`. A landing with no `--gate-cmd` runs **no** project gate.

## 6. Contracts in and out

Canonical IDs come from the 31-entry Part IV §IV.2.4 registry. CT-12 owns gate
execution and CT-13/14 own evidence-bound board closeout. M3-C1/M3-C2 below are
historical local observations, not additional cross-system IDs or target qualification.

| ID | Peer | Direction | Producer `file:function` | Consumer `file:function` | State |
|---|---|---|---|---|---|
| CT-12 | gitreins | out | **in-repo, generated** — `install-gitreins.sh:213-241` writes the pre-commit hook into the target repo's `.git/hooks/pre-commit` (heredoc `:217-229`, config re-validated `:233-235`, renamed into place `:236`); the hook `cd`s and invokes `gitreins guard --quality-async` against the **already-staged** changes — it does **not** stage the diff itself (B08) | **external** — the gitreins binary the hook invokes (out of scope) | **UNVERIFIED (boundary)** — the hook side is in-repo and nameable; the wire to the judge binary was not measured; "works" is not asserted without a measured observation (B03) |
| M3-C1 | git remote (origin) | out | `land-node-branch.sh:278` `git push $REMOTE $merge_sha:refs/heads/$MAIN` | the remote's `refs/heads/<main>` (external) | works (explicit object, never `HEAD`) |
| M3-C2 | node | in | `scripts/node-bus-worker.py:1187-1188` builds `branch`/`commit` (the reply envelope's `git_field(…rev-parse…)` entries) | `land-node-branch.sh:127-149` resolves `MAIN_REF` and `branch_ref` (operator-triggered, not auto-invoked — F3-5) | works (both must be fetchable; the envelope names the fields, an operator runs the lander) |
| M3-C3 | git history (the commit body) | out | `scripts/node-commit.sh:85-127` writes `Run-Id: <run_id>` as the body's last trailer; the run id is `--run-id`, else `$CF_RUN_ID` | `land-node-branch.sh:199-211` reads the landed commit's body (`git log --format=%B`) and asserts the trailer equals `--run-id`/`$CF_RUN_ID` when one is supplied | works (CF-315) — closes TRACE.md §4 **T6** for the node's commit path and the landing that publishes it. The board side of T6 (a row event naming `run_id`) is **not** closed by this contract |

The M3-C2 producer is nameable: it is
`node-bus-worker.py`'s reply envelope (`:1176-1192`), specifically the `branch`/`commit` fields at
`:1187-1188`. Naming both sides does **not** make S2 "active" — the
consumer (`land-node-branch.sh`) is operator-triggered, not called by the envelope (F3-5).

## 7. Verification

| Check | Command | Expected | Last run | Result |
|---|---|---|---|---|
| shell parse | `bash -n scripts/land-node-branch.sh` | exit 0 | 2026-11-06 | PASS |
| run-attribution arms (CF-315) | `bash` on the §42 body embedded in `tests/selftest.sh` (`:4102-4175`) | `node-commit.sh` writes a grep-findable `Run-Id:` trailer and refuses with no run id; lander refuses a missing trailer and a mismatched trailer naming both values, and still lands when no run id is supplied | 2026-11-20 | **PASS** — `ARM FAILURES=0`; discriminates: the same body run against the pre-fix lander (`git show HEAD~:scripts/land-node-branch.sh`) prints `ARM FAILURES=5` with `unknown argument: --run-id` |
| python compile | `python3 -m py_compile scripts/clone_lane.py scripts/repo_freshness.py` | exit 0 | 2026-11-06 | PASS |
| landing arm (shipped) | `tests/selftest.sh` arm `cf213-land-node-branch` (`:2464-2730`) | gate rejection, dry-run, successful landing, fresh-clone proof, repeat landing, refused push, no-ff isolation | 2026-11-07 | **PASS** — `SHIPPED_LANDING_ARM_RC=0`, `LANDING_ARM_FAILURES=0` (the arm creates a bare origin + clean clones and exercises all seven behaviours; B07) |
| freshness gate | `tests/selftest.sh` arm `cf244-node-freshness` (`:3434-3671`) | freshness sub-cases PASS (sync, drift, dirty edit, detached HEAD, no-origin, bunker mode, provisioning fallback, `--apply` node.json record) | 2026-11-07 | **PASS** — `SHIPPED_FRESHNESS_ARM_RC=0`, `FRESHNESS_ARM_FAILURES=0` (13 sub-cases against disposable local git fixtures, run standalone) |
| tier-1 secrets scope | `python3 scripts/gitleaks_scope.py --check` then `gitleaks detect --no-git --no-banner --redact` (repo root) | `RESULT: OK`, then `no leaks found`, exit 0 | 2026-11-21 | **PASS** — `RESULT: OK (7 derived ignored root(s) match .gitleaks.toml, 0 dormant)` and `INF scanned ~5479023 bytes (5.48 MB)` in 3.73 s, `no leaks found`, exit 0. The scope is DERIVED (§III.M3.S3): on `cfe075c9` the same command reported **38 findings, 28 under `.node/` + 10 under `.tmp/`, 0 under any tracked path**, `scanned ~132731913 bytes (132.73 MB)` in 57.5 s, exit 1. Before CF-383 the same defect reported rule `private-key` at `the generated test-node-provisioning bytecode file:35`. Tier-1 grades the **working tree**; the commit guard grades **staged files only**, which is why the guard was clean on the same tree (the leading `~` is gitleaks' own approximately marker in its scan log) |
| bytecode allowlist arm (shipped) | `tests/selftest.sh` §34 arms `bytecode-allowlist`, `bytecode-allowlist-control`, `bytecode-allowlist-loadbearing` | bytecode clean; a PEM outside `__pycache__` still reported; entry removal re-reports the bytecode | 2026-11-07 | **PASS** — the bytecode-allowlist PASS reported no finding for a PEM in generated test bytecode (18 bytes graded), `PASS  bytecode-allowlist-control`, `PASS  bytecode-allowlist-loadbearing`. Mutation-checked: deleting the two entries reds arm 1 only; widening the allowlist to `.*\.py` reds all three (`scanned ~0 bytes` — the `~` is gitleaks' approximately marker, so this reads "approximately zero bytes scanned", the anti-vacuity guard) |
| secrets scope arms (shipped) | `tests/selftest.sh` §34 arms `secrets-scope-drift`, `secrets-scope`, `secrets-scope-control` (`:2757-2879`) | an ignored root the script never saw is named MISSING and its canary reported; after `--write` every ignored canary is ungraded with bytes > 0 and a byte-identical second write; a PEM outside every ignored root is still reported | 2026-11-21 | **PASS** — `PASS  secrets-scope-drift`, `PASS  secrets-scope — ignored canaries (incl. a root the script never saw) graded clean (82 bytes read)`, `PASS  secrets-scope-control`. Mutation-checked both ways: reverting `derive_paths` to the CF-383 hand list (`.tmp` + `.node`) reds drift + green (`2 unnamed`, `1 leaked`) with control still PASS; a blanket `plain\.py$` allowlist entry reds control alone (`no leaks found`) |

**Behavioral verification (B07).**
`tests/selftest.sh` arm `cf213-land-node-branch` (`:2464-2730`) ships a disposable local
bare remote plus clean worktree fixture and exercises gate rejection (`:2547-2551`), dry-run
(`:2558-2565`), successful landing and fresh-clone proof (`:2572-2586`), repeat landing
(`:2597-2606`), refused push (`:2627-2632`) and no-ff isolation (`:2662-2725`). The arm
was run independently: `SHIPPED_LANDING_ARM_RC=0`, `LANDING_ARM_FAILURES=0`. The landing behaviours
are now exercised; what remains unread line-by-line is `repo_freshness.py` (the freshness half),
not the landing half.

**Note (B04).** An earlier citation used "selftest.sh arm 41 / arm 51 / arm 33" — `selftest.sh` is
**5,002 lines** (measured `wc -l tests/selftest.sh`) with *named* arms
(`cf213-land-node-branch`, `cf244-node-freshness`,
`cf250-seed-drift`, `board-arm`, …), and `grep -nE '\barm (33|41|51)\b' tests/selftest.sh` returns
nothing. The numbered-arm pointers are unrepeatable; they are replaced with the named arms above.
The arm locators `:2464-2730` (cf213) and `:3434-3671` (cf244) still resolve exactly at this line
count (re-pinned after `tests/selftest.sh` grew +150 lines in `08a2c8a..fbc19cb`).

<a id="III.M3.S3"></a>
### III.M3.S3 — commit hooks and gates: the tier-1 secrets scope is derived, never hand-listed

**What the gate is.** `.gitreins/config.yaml` runs three tier-1 guards on every commit —
`secrets` (gitleaks), `lint` (`bash -n` over staged shell; the Python lane grades `*.py`) and
`tests` (`bash tests/selftest.sh`, `test_mode: full`, `test_timeout: 900`). A red tier-1 reds every
verdict in the repository whatever lint, tests and tier-2 say, so the secrets gate's *scope* is a
verdict-wide fact, not a detail.

The guard budget must nest `hook_timeout > test_timeout > suite runtime`.
The repo-owned `scripts/check_guard_budget.py` checks the first relation; a truncated hook can
report a fail-open PASS (CF-217). Suite runtime must be measured separately.

**The defect (measured 2026-11-21 on `cfe075c9`).** The `secrets` step runs
`gitleaks detect --no-git`, which grades the WORKING TREE: artifact content git can never commit is
graded as if it were source. That tree carried **38 findings — 28 under `.node/`, 10 under `.tmp/`,
0 under any tracked path** (`git ls-files` carries no path beneath either root, and
`git check-ignore -v .tmp .node` names both ignore rules), `INF scanned ~132731913 bytes (132.73 MB)`
in 57.5 s, exit 1. CF-383 fixed one instance by hand-adding generated bytecode (`__pycache__/`,
`\.pyc$`) to `[allowlist].paths` and that is the recurring defect: a hand-maintained set means the
next artifact root (`.tmp/`, `.node/`, or anything tomorrow) silently reds the gate again.

**The scope is now derived.** `scripts/gitleaks_scope.py` is the single declared scope.

| Action | Behaviour |
|---|---|
| `--write` | reads `git status --ignored --porcelain -z`, collapses every ignored instance to the deepest ancestor git still ignores that holds no tracked file, drops roots a static `[allowlist].paths` entry already covers, regex-escapes the rest, and rewrites ONLY the block between `# BEGIN gitleaks-scope (generated)` and `# END gitleaks-scope (generated)` in `.gitleaks.toml`; sorted, atomic, idempotent (a second run is a byte-identical no-op) |
| `--check` | re-derives the same set; exit 0 in sync, 1 with every MISSING root named (ignored content the block does not cover), 2 when the tree or the config cannot be used. An entry whose path is absent from the tree is reported DORMANT rather than stale: a fresh checkout has no `.tmp`/`.node` artifacts yet, and failing there would teach operators to skip the gate |

No root name is hard-coded in the script, and that is proved rather than asserted: the shipped
GREEN arm creates `.artifact-canary/`, a root written after the script existed, and requires the
drift gate to name it and the rewrite to silence its canary.

**The exclusion is scoped, not a mute.** Every file under an ignored root is proven uncommittable
by git before it is excluded, so the exclusion cannot hide a key that could reach a commit: a
synthetic PEM at a synthetic plain Python fixture under the tests directory is still REPORTED, both in the arm and in the repo-level
measurement. Detection is unchanged — only the content git can commit is graded.

**Measured after the fix** (same command, same tree): `no leaks found`,
`INF scanned ~5479023 bytes (5.48 MB)` in 3.73 s, exit 0. The scan still reads megabytes, so a clean
verdict is not an empty one (CF-378 doctrine: a gate whose empty case passes is decoration).

**Arms of record.** `tests/selftest.sh` §34, three arms over one scratch repo (`:2757-2879`):
`secrets-scope-drift` (`--check` names every uncovered root *and* the canary is really reported
before the rewrite), `secrets-scope` (after `--write`, canaries in `.tmp/`, `.node/`,
`node_modules/`, `__pycache__/` and `.artifact-canary/` are ungraded, bytes read > 0, and a second
write is byte-identical) and `secrets-scope-control` (the same PEM outside every ignored root is
still reported). Both directions are mutation-checked: reverting the derivation to the CF-383 hand
list (`.tmp` + `.node` only) reds the drift and green arms while the control arm stays PASS, and
adding a blanket `plain\.py$` entry to the allowlist reds the control arm alone — a mute is caught,
not tolerated.

**Operator runbook.** Run `python3 scripts/gitleaks_scope.py --check` in review. When it names a
MISSING root, run `--write` and commit the regenerated block together with the artifacts that
introduced it. Never hand-edit inside the markers: the block is generated, and `--check` is what
keeps that true.

<a id="III.M3.S4"></a>
### III.M3.S4 — worktree lifecycle: census, live writer, reap

**Create and isolate.** The foreman creates a task branch and a separate linked checkout
with `git worktree add -b <task-branch> <path> origin/main`. Each worker writes only in its
assigned checkout, not a sibling's index or working tree. Creation does not prove ownership:
record the assigned path and worker process, and retain unfinished work until it is landed.

**Census.** Run `python3 scripts/worktree_census.py` from the repository. The default repository
is the one containing the script; `--repo <path>` selects a different registry. Argument parsing
precedes all probes, so `--help` does not inspect the live registry. The script reads
`git worktree list --porcelain -z` and emits exactly one WORKTREE line per registered entry:
JSON-quoted literal path (including escaped newlines), branch ref or `detached`, registered HEAD
SHA, tested `merged` or `unmerged`, dirty path count, and owner pid(s) or `no-live-writer`.
`merged` means `git merge-base --is-ancestor <HEAD> origin/main` returned 0; return 1 means
`unmerged`. This tests the local tracking ref without fetching or claiming remote freshness.
Missing paths, failed git commands or unknown ancestry remain named rows, never omitted or
invented as merged; unknown measurements exit 2. Dirty paths come from
`git status --porcelain -z --untracked-files=all`; a rename counts as one status entry, and each
untracked file counts separately. `GIT_OPTIONAL_LOCKS=0` prevents index refresh writes.
The SUMMARY reports count, merged/unmerged, dirty-tree and live-writer-tree tallies, unknown
measurements and removals. Dirty and live tallies overlap; they are not additive partitions.

**A live writer is a conservative cwd owner.** Scan `/proc/*/cwd` for this uid only. A process
owns a tree if its cwd equals the tree's resolved path or lies beneath it at a separator
boundary; a sibling with the same character prefix does not own it. Every matching pid is
named, even a sleeping shell, not just processes whose command looks like a coding worker.
Per-pid disappearance or access errors are silently ignored; a failure to enumerate `/proc`
refuses the operation. This Linux, same-uid view is not proof about other users, containers
with invisible pids, editors running outside the tree, or a new writer starting after the scan.
`no-live-writer` means no owner was observed, not that unclaimed work is disposable.

| Observed class | Disposition |
|---|---|
| live writer | Preserve and name every matching pid, whether the tree is clean or dirty |
| dirty | Preserve and name owner pid(s) or the literal `no-live-writer`; resolve ownership and salvage or land the changes, never delete to reduce a count |
| clean + merged + no writer | Reapable only if linked, unlocked and all measurements succeeded |
| clean + unmerged | Preserve: HEAD is unlanded work, even if no worker is currently present |

**Land before reap.** The worker commits and returns branch/HEAD plus gate evidence; the
foreman validates, integrates and publishes (§§15–17), then refreshes the tracking ref before
using ancestry as a retention decision. Ancestry does not replace grading or publication proof.
The main worktree is always preserved, even when `--repo` names a linked tree. Locked, missing
and unmeasurable entries are preserved with named reasons; this tool does not prune registrations
or delete branches.

**Reap is dry-run by default.** `python3 scripts/worktree_census.py reap` prints WOULD-REAP for
eligible trees and `REFUSED <path> — <reason>` for every skipped tree, without deleting anything.
Apply requires `python3 scripts/worktree_census.py reap --apply --quiesced-by "<who/what guarantees no worker admission>"`.
An absent, empty or whitespace-only assertion is a hard REFUSED apply (exit 2), before any
removal or WOULD-REAP. The operator must stop worker admission and name its guarantor in
`--quiesced-by`; every apply refusal and REAPED line echoes that assertion. This records an
operator claim, not tool-verified proof of quiescence and not an atomic lock. There is no
proc-scan bypass. Apply revalidates registry, HEAD, status, ancestry and cwd owners immediately
before git removal without force, then verifies path and registration absence. The scan → remove
window remains: an uncooperative process can enter after the final scan. A post-removal cwd scan
reports `REMOVED-WITH-RACE` with `POST-REMOVE-WRITER-DETECTED pid=...` for observed owners
(including deleted cwd paths), or `POST-REMOVE-CWD-UNRESOLVED pid=...` for still-live same-uid
pids whose cwd newly becomes unreadable. Already-inaccessible pids and exited/zombie processes
are not evidence of a new race. Either detection exits 2 and stops further removals, never a bare
REAPED success. Unresolved cwd is uncertainty, not proof that the pid owned this tree; processes
that exit or leave before the post-scan and writers outside this uid/pid view can still evade
observation. The required operator assertion remains the admission safety boundary.

**Live registry disposition (CF-390).** The foreman's 197-entry registry, re-measured at worker
start, has grown beyond the row's historical 150. Apply the four classes above per entry, not a
blanket age or count target: all dirty trees are preserved, naming an observed owner or
`no-live-writer`; all live-owned or unlanded trees stay. Only measured clean, merged, writer-free
linked trees are candidates for a later authorized reap. This delivery censuses and dry-runs the
real registry only; all deletion proofs, including the intentionally broken live-writer guard,
run in disposable fixture registries.

## 8. Metrics

**RED — none (absence-proved).** Landing and freshness emit no counters.
`grep -nE 'prometheus|Counter|Gauge|Histogram|/metrics' scripts/land-node-branch.sh
scripts/clone_lane.py scripts/repo_freshness.py` → 0 matches. Land-count, refusal-count and latency
are answerable only by reading the `LANDED:` / `LAND: REFUSED` rows.

## 9. Log lines (verbatim)

**Scope (B09, measured).** `grep -cE '\b(ok|bad|warn|note|say)\s+"' scripts/land-node-branch.sh` = **35** helper call sites. The 5 rows below are the evidentiary landing/installer rows; the generic per-row helper surface is not inventoried one-per-site — the uncovered count is a named RED on this field, not a "sample" claimed complete.

| Level | Line | Emitted when | Kind |
|---|---|---|---|
| — | `LANDED: %s @ %s in %s/%s (pushed %s, tip %s)` (`:304`) | ancestry proof passes | evidentiary |
| — | `LAND: REFUSED — %s` (`:58`) | any precondition fails before merge | evidentiary |
| — | `LAND: FAIL (%d)` (`:307`) | push did not land the commit | evidentiary |
| — | `LAND: DRY-RUN — 0 commands run, nothing merged or pushed, no ref moved` (`:244`) | `--dry-run` | evidentiary |
| — | `PASS  run_trailer — %s carries Run-Id: %s` (`:208`) | the landed commit's body carries the run id this landing is attributed to | evidentiary |
| — | `FAIL  run_trailer — %s carries no 'Run-Id:' trailer …` (`:203`) / `… carries Run-Id: %s, but this landing is attributed to Run-Id: %s …` (`:206`) | the asserted run id is absent from the landed commit, or names a different run | evidentiary |
| — | `FAIL  run_id — the run id is required …` (`node-commit.sh:87`) | a node commit attempted with no `--run-id` and no `$CF_RUN_ID` | evidentiary |
| — | `installed ${ver:-nothing} (${src:-nowhere}) but the pin is $PIN (log $log)` (`install-gitreins.sh:183`) | installed version != pin | evidentiary |

## 10. Failure modes, indications and recovery

| Failure | Presents as | Distinguished from | Recovery |
|---|---|---|---|
| Branch not a descendant | `refuse descendant … rebase the branch` (`:202`) | a commit-not-on-branch refusal | rebase the node branch onto remote main |
| `--no-ff` would publish strays | `refuse no_ff_local … would publish them on its push` (`:223`/`:227`) | ff-only refusal | fast-forward or reset local main first |
| Push accepted but proof fails | `LAND: FAIL` with `NOT an ancestor` (`:295`) | a merge conflict | re-run; investigate remote branch movement |
| Post-push fetch failed | `post-push fetch failed … verifying against the tracking ref` (`:288-289`) | a fresh remote proof | ancestry test falls back to the tracking ref; `ls-remote` disagreement only warns (`:299`) |
| Gate silently not run | `pre-commit` hook exits 0 when `.gitreins/config.yaml` absent (hook body `install-gitreins.sh:223-225`) — since CF-267 (`b03fcae0`) `--apply` refuses to arm a repo with no config (`:157-158`, re-checked `:199-200` and `:233-235`), so the installer no longer manufactures that state; it survives only where a config is removed after install; and `--gate-cmd` unset runs no gate at all (`run_gate` guard `land-node-branch.sh:80-81`) | a graded commit | by design but dangerous — the bypass must be disclosed when used (M3.S3, quorum 5/5) |
| Node commit with no run id | `LAND: REFUSED — run_id …` from `node-commit.sh:87`; the commit is never made | a git failure — HEAD does not move and no commit object exists | pass `--run-id <id>` or export `CF_RUN_ID`; the id is the dispatch it serves |
| Landed commit carries no trailer | `LAND: REFUSED — run_trailer — <sha> carries no 'Run-Id:' trailer …` (`:203`) | a stale node tree (committed before CF-315) | recommit on the node through `scripts/node-commit.sh --run-id <id>`; the lander never writes a trailer at merge time |
| Landed commit carries a different run id | `LAND: REFUSED — run_trailer — <sha> carries Run-Id: A, but this landing is attributed to Run-Id: B` (`:206`) | a wrong `--run-id` on the lander, or a reused branch from another attempt | land with the id the commit names, or fix the attribution on the node; both values are printed |
| Landing attributed to nothing | `note run_trailer — not asserted …` (`:210`) | a correct assertion | the artifact stays unattributable by choice — the row's run id was not supplied, and the note names the trailer the commit actually carries |

## 11. Limits and margins

- The landing script refuses, naming the measured value, before merging anything (`:11-20`).
- The gate runs in a detached worktree at the node's commit so it measures the node's tree, not
  main's (`:60`, `:175-191`).
- **Hook effectiveness is not proven by hook presence (B11, read).**
  Since CF-266 (`e759c51c`) the `--check` hook row resolves the interpreter the hook would exec —
  the first uncommented token whose basename is exactly `gitreins` (`install-gitreins.sh:58-74`) —
  and FAILs when that path is absent or not executable (`:119-135`). Since CF-267 (`b03fcae0`)
  `--apply` refuses a repo with no `.gitreins/config.yaml` before any install step (`:157-158`,
  re-checked `:199-200` and `:233-235`); the hook it writes (`:213-241`) still exits 0 when the
  config is absent (`:223-225`), so a config removed after install leaves commits ungraded. The
  installer does **not** resolve the effective `core.hooksPath`, and a generated hook file does not
  prove git invokes it. A disposable rejecting-commit fixture is the missing evidence; none is
  shipped.

## 12. Cross-references

- F5 LANDING is the primary flow M3 owns.
- M4 BOARD records the closeout; a commit message claiming a closeout is not one.
- M0 SHARED CONTRACT supplies `ok`/`bad`/`say`.
- The gate installer `install-gitreins.sh` is **M5.S3** (the installer); M3.S3 owns the hook
  behaviour and the bypass disclosure. One unit, two chapters, this is the arbitration.

## 13. Evidence of record

The guard budget rule and its repo-owned checker are recorded in §III.M3.S3 (CF-217/CF-522).

- CF-390: `python3 scripts/worktree_census.py` reconciled 197 WORKTREE rows with 197 entries from `git worktree list --porcelain` on 2026-11-21 during implementation: merged=87, unmerged=110, dirty=42, live-writer=1, unknown=0, removed=0. `python3 scripts/worktree_census.py reap` named all 197 entries (129 REFUSED with reasons, 68 WOULD-REAP); registry bytes and every path were unchanged, and `git worktree list` line count stayed 197 before/after. An unclaimed dirty checkout was explicitly reported with dirty=3 and owner=`no-live-writer`, not treated as residue. `python3 -m unittest tests.test_worktree_census` exercises 15 fixture tests; its scratch guard-deletion control actually removes the live fixture's path and registration while its process lives, then the same live-writer preservation test exits 1. No live-registry apply was run.

- Code read: `land-node-branch.sh` (308 lines), `install-gitreins.sh` (282 lines at `b33ab329`), `clone_lane.py` (130 lines).
- Commands run: `bash -n scripts/land-node-branch.sh`; `python3 -m py_compile scripts/clone_lane.py
  scripts/repo_freshness.py`; the `cf213-land-node-branch` arm extracted and run standalone
  (`SHIPPED_LANDING_ARM_RC=0`, `LANDING_ARM_FAILURES=0`); the `cf244-node-freshness` arm extracted
  and run standalone (`SHIPPED_FRESHNESS_ARM_RC=0`, `FRESHNESS_ARM_FAILURES=0`, 13 sub-cases);
  `grep -nE '\barm (33|41|51)\b' tests/selftest.sh` (0 matches); `wc -l tests/selftest.sh` (5,002).
- **Findings:**
  - **F3-1** (carried) — `clone_lane --to == --from` guard ships: `refuse_same_lane` (`:38-45`)
    is called at `:65-68`, *before* `sqlite3.connect` (`:70`); CF-357 is `complete`.
  - **F3-2** — `clone_lane.py` clones a **lane row**, not a git repository (`:74-118`).
  - **F3-3** — `--gate-cmd` defaults to empty (`:38`); no gate runs without it (`:74-75`).
  - **F3-4** (new) — the numbered "arm 41/51" citations were unrepeatable (`selftest.sh` arms are
    named). A former failure-mode row citing an F841 at `panel_loop.py:114` was **false**:
    `grep -nE 'rc\s*=|rc=' scripts/panel_loop.py` → 0 matches (the file assigns no such `rc`); the
    row is removed rather than re-pointed at a defect that does not exist.
  - **F3-5** (new) — `land-node-branch.sh` has no in-repo invoker (grep matches only the script +
    selftest arms); an earlier citation that it is "invoked by the node's result envelope" was
    fabricated. S2 is
    operator-invoked (optional); the envelope names `branch`/`commit` but does not call the lander.

## 14. Wave-2 redline — review requirements (target behavior vs implementation coverage)

Per the CF2A-01 review handoff (§1.7, §2): **approved target behavior governs this chapter**; the
source locators, selftest-arm results and grep counts in §§1–13 are implementation coverage
evidence, not authority. M3 is the **repository** module: it manages per-project repository
readiness and publication; it does **not** define the worker execution contract (a prior spoken
description of M3 as the execution contract was corrected in the record, review notes M3).

**R1 — Per-project repo/gate management placement (required).** The chapter must state which
repository-management responsibilities are central and which belong to each managed project
repository: hooks, gate policy and secret-scanning configuration are **per-project** (each target
repo carries its own hook/policy/configuration); the central scripts supply the management
utilities. Placement fixes already established and to be kept normative: `clone_lane.py` copies a
**scheduler row** — it is scheduler configuration and belongs with M9, or its presence in M3 must
be explicitly justified (review notes M3, proposal "module scope and lifecycle"); the **actual git
checkout is a separate provisioning action owned by M1**; GitReins performs grading; Gitleaks
supplies secret-scanning rules; the foreman/board owns task selection and closeout. One normative
lifecycle flow is required: M1 checkout creation → M9 admission/refresh → M2 result delivery →
foreman authorization → M3 branch validation/gating/landing → remote proof → M4/decision-memory
closeout — with caller, location (node vs control host) and trigger for every step.

**R2 — Mandatory vs optional gate policy, and guard vs acceptance judge (required).** The policy
must define which Tier-1 guards, acceptance-judge grades and project/CI checks are **mandatory**
at which boundaries, and what happens when policy/binary/hook configuration is missing, the wrong
version, or ineffective. Current coverage shows the gap the policy must close: `--gate-cmd`
defaults empty and no gate runs without it (F3-3), and the generated hook exits 0 when
`.gitreins/config.yaml` is absent (§11) — a disclosed bypass is not a policy; required production
behavior and authorized-exception semantics must be stated. Two distinct roles must not be
conflated: the **guard** (commit-time, staged changes — CT-12) rejects bad commits; the
**acceptance judge** (GitReins) independently grades the work. Neither a successful commit, an
empty gate command, nor a passing ancestry test is acceptance evidence by itself.

**R3 — Worker branch vs merged/published tree; landing/closure ownership (required).** The
landing contract must reconcile the node-result-branch mode (the landing helper merges a named
remote branch/commit) with the foreman worktree mode (worker branches stay local; only the
foreman pushes), and document auto-merge and PR modes as explicit supported paths. Branch-tree
grading and merged-tree verification are different checks; the chapter must say who performs each
and require evidence for the object **actually published** (the explicit merge object, never
HEAD — §2). Ownership is fixed by the resolved architecture: the **foreman** — running inside its
Bunker, with Crier as the launch/return boundary (handoff §1.1) — authorizes landing and owns
publication and closure; M4 records the closeout. The landing utility's lack of an in-repo caller
(F3-5) means it is operator/foreman-invoked; the envelope naming `branch`/`commit` does not call
the lander.

**R4 — Verdict/evidence bound to exact objects (required).** Verdicts and evidence must bind to
the exact implementation commit, the exact integration (merged) tree and the exact published
object — with remote/ref identity and observation time. The landing helper's command-line
contract currently carries no mandatory verdict/evidence input (§13 source finding): the required
behavior is that a landing without a bound accepted verdict and retained evidence references is
refused, and that a **best-effort refresh warning can never silently establish publication
proof** — post-push fetch failure must leave visible uncertainty (the §10 row's tracking-ref
fallback is coverage evidence of the gap, not the target behavior).

**R5 — Publication concurrency, retry and authentication (required).** Specify the owner of
serialized integration per repository/branch, worktree isolation, competing remote updates,
conflict handling and revalidation; idempotency across restart/retry; preservation of worker
output; the merged-locally-but-not-pushed state and its recovery; and bounded retry/escalation
with named recovery actors. Authentication: cross-reference the M1/M7 credential owner — minimum
read/fetch, worker-branch push and protected-main/PR-merge permissions per supported forge; whose
identity operates on node vs control host; and behavior on expired or insufficient credentials.
M3 does not mint credentials (review notes M3, proposal "repository authentication").

**R6 — Version reconciliation (required).** The installed GitReins pin (0.17.1, §5) and the
current upstream releases must be reconciled: the chapter must state the intended supported
release, the installed pin, migration/compatibility behavior, and must not assume current
upstream changes have reached the factory's older default pin (review notes M3, change 2). The
same reconciliation applies to hook-path semantics: the shipped hook-installer checks a
conventional `.git/hooks/pre-commit` without resolving an effective `core.hooksPath` (§11) — the
required behavior is effective-invocation proof (a deliberately rejected commit that cannot
advance HEAD), which is also the missing evidence named in §1's status.

**R7 — Required repository metrics (required).** Freshness checks and lag/age/unmeasurable
results, gate runs/outcomes/skips, landing attempts and refusals by reason, merge/push/proof
outcomes and durations, retries/conflicts, and publication-to-closeout failures — each with
meaning, units, bounded labels, emitter/collector/readout owners and verification (review notes
M3, proposal "required repository metrics"). §8's absence-proved RED is current coverage only.

## 15. Normative gate, publication and closeout contract (P3-12, P3-14)

M1 creates the project checkout; M9 refreshes and admits it; the Bunker foreman authorizes landing; M3 validates, gates, integrates and proves publication; M4 records closeout. The foreman is the sole publication owner for the selected repository/branch. The operator-invoked lander is an adapter, not an independent authority.

A landing request is the complete `schema_version: cf.landing.v1` type in §17.2, including claim identity and owner_fence. The request is refused unless the verdict is passing, its criteria and exact source tree match, the required gate set is present, credentials have the required read/push/merge scope, and the remote freshness observation is within policy. `--gate-cmd` empty is therefore a non-production configuration, not an implicit acceptance.

| Phase | Required proof | Failure state and retry |
|---|---|---|
| validate | source commit/tree and branch ancestry | `INVALID_SOURCE`; rebase and issue a new request |
| gate | mandatory guard, project checks and independent acceptance verdict | `GATE_FAILED` or `VERDICT_UNKNOWN`; no merge |
| integrate | serialized owner lock, fresh target ref and ff/no-ff policy | `CONFLICT` or `STALE_TARGET`; refresh and revalidate |
| publish | explicit merge object pushed to named remote/ref | `MERGED_NOT_PUBLISHED`; retain the local object and retry |
| verify | fetch remote, compare object/tree digest and ancestry at observation time | `PUBLISH_UNPROVEN`; never downgrade to PASS on a fetch warning |
| close | evidence-bound M4 event and projection readback | `PUBLISHED_NOT_CLOSED`; idempotent closeout with the same request id |

The publication gate runs `git grep -lIE '/home/[a-z][a-z0-9_-]*/' HEAD`, excluding `.gitreins` and `.coding-hermes/board`, with baseline 0; `.gitreins/history/` is not tracked, so a clone of `main` carries no `commit.patch` or `verdict.json` judge bundles. Since CF-470 the same gate also refuses a private IPv4 literal over the index union `HEAD`, with baseline 0 and a FAIL row that names the anchored pattern and every offending `file:line`; what a published appendix may say about a node address, and the placeholder it must use instead, is stated once in `docs/handbook/chapters/M6-documentation.md` §III.M6.S7.

The pre-commit guard and acceptance judge are different: the guard evaluates staged changes, while the judge evaluates the work against criteria. A passing ancestry check does not replace either. Integration is one writer per `(project_id,target_ref)`; competing updates are re-fetched, the tree is revalidated, and only then retried. Repeated requests with the same idempotency key return the existing result without a second publication. Credential expiry or insufficient scope is a refusal owned by M7, not a scope expansion by M3.

Required metrics cover freshness age, gate attempts/outcomes/skips, verdict unknowns, conflicts, merge/push/proof outcomes, retries and publication-to-closeout lag. The landing result names the exact source, merge and published objects, remote/ref and observation time. Acceptance cases cover absent verdict, stale proof, concurrent target movement, push failure, merged-but-unpublished recovery and repeated closeout.

## 16. Pass-4 publication evidence profile (P4-PUBLICATION-01)

The publication contract uses `schema_version: cf.landing.v1` and the policy uses
`schema_version: cf.gate-policy.v1`; §17 defines their complete fields. One policy generation is selected for each
`(project_id, target_ref)` and is immutable for a request. It names required Tier-1
guards, project checks, acceptance-judge criteria, allowed integration mode and
freshness limits. A missing, wrong-version or ineffective guard, judge, hook or
project check is `POLICY_UNAVAILABLE`, never an implicit pass; an explicitly
approved exception records principal, reason, expiry and the omitted check.

Each publication evidence record uses `schema_version: cf.evidence.v1`, with
`kind` selecting the following closed shape. Fields commit/merge_commit/object are
GitOID, tree_digest is SHA, branch/target_ref/ref are GitRef, policy_generation is
PosInt, checks/revalidated_checks are M3 §17.1 CheckResult arrays, verdict_ref is
EvidenceRef, source_refs is GitOID[], remote is HTTPSURL, ancestry is boolean,
and observed_at/fetched_at are Time. No self commit identity is embedded.

| Object | Required fields | Meaning |
|---|---|---|
| source | `commit`, `tree_digest`, `branch`, `policy_generation`, `checks`, `verdict_ref`, `observed_at` | the worker branch exactly tested |
| integration | `merge_commit`, `tree_digest`, `target_ref`, `source_refs`, `revalidated_checks`, `verdict_ref`, `observed_at` | the fresh tree produced by integration |
| published | `remote`, `ref`, `object`, `tree_digest`, `ancestry`, `fetched_at`, `observed_at` | the exact object proven at the remote |

The source verdict cannot close a landing by itself. The foreman, inside its Bunker,
serializes integration for a project/target, refreshes the target ref, and re-runs
the required checks whenever the merge changes the tree. Equivalence is accepted only
when the integration tree digest equals the tested source tree and all policy
criteria remain applicable; otherwise the merged tree receives a new verdict. Crier
is the launch/return boundary, and Scheduler records the return; the operator-invoked
lander is an adapter and never a second publication authority.

Publication uses the explicit merge object, not `HEAD`. After push, the foreman fetches
the named remote/ref and compares object id, tree digest and ancestry at one observation
time. A fetch or push acknowledgement lost after the request yields
`PUBLISH_UNPROVEN`, not success; reconciliation queries the remote before retrying.
`MERGED_NOT_PUBLISHED` retains the local merge object for retry. A moving target yields
`STALE_TARGET`, requiring refresh and revalidation. The same idempotency_key replays
its original acceptance receipt; §17.2 resumes unfinished effects without repeating
a proven successful push. Only fresh publication evidence followed by the M4 closure
transaction can close work.

M1/M7 provide read-only node access and broker-held publication scopes. Expiry or
insufficient scope refuses. M0 §16.1 specifies metric types/labels; project, target
and policy generation are event fields, not unbounded metric labels.

### 16.1 Change, criterion and mechanical-gate records (P6-03, P6-13)

Change is `{id:ID,task_id:ID,claim_generation:UInt,run_id:ID,base:GitOID,
head:GitOID,tree_digest:SHA,worktree_ref:EvidenceRef,publication_ref:EvidenceRef|null,
created_at:Time}`. Its immutable revision binds one attempt's staged evidence; it is
not another name for a board revision. **Criterion** is exactly the canonical closed
`cf.criterion.v1` object from M0 §16.2, `docs/SYSTEM-MODEL.yaml` and
`conformance/schemas/cf2a.criterion.schema.json`:
`{schema_version:"cf.criterion.v1",id:ID,description:Text,argv:string[1..64],
cwd:string,timeout_s:UInt,expected_exit:Int,oracle_digest:SHA256}`. `description` is the
one human text field;
`text` and `verification` are legacy projection names kept only as migration evidence
and are never executable fields, and M3 declares no local criterion field list. A
legacy `{id,text,verification}` object is accepted only through the named lossless
adapter when it supplies executable `argv`, `cwd`, `timeout_s`, `expected_exit` and
`oracle_digest`; otherwise it is `MIGRATION_INCOMPLETE` and cannot be executed. A
predicate accepts an executable argv, bounded cwd/timeout, expected exit and a digest of
the named source oracle. Self-authored PASS text alone is not evidence.

A staged-guard execution binds `{task_id,claim_generation,run_id,base,head,tree_digest}`.
It refuses an unbound or changed staged set with `STAGED_IDENTITY_MISMATCH`, records
each check's measured output as EvidenceRef and emits `staged-guard.v1` with overall
pass/fail/unavailable. An unavailable prerequisite is unknown, never pass. The guard
artifact is an input to review, not a model verdict. CV-04-A carries the Criterion bytes;
CV-12-A covers the mechanical/model/publication matrix.

### 16.2 Independent review verdict (P6-03, P6-13)

The independent reviewer receives the Change, accepted Criterion set, staged-guard
artifact and exact staged tree. It emits the shared `cf.verdict.v1`; `overall=accept`
requires every applicable criterion `status=pass`, every required staged-guard check
pass, matching run/change/tree identity and reviewer_id distinct from the implementer.
A failed criterion yields needs_work; missing/unavailable evidence yields uncertain.
Neither uncertain nor needs_work is FAIL mechanical-gate output. Model judgment never
rewrites the mechanical artifact. Acceptance evaluates criterion results and source
evidence; prose confidence is not a substitute. Section 17.1 adds the publication-policy
fields to the same verdict.

### 16.3 Publication and post-publication pipeline (P6-13)

1. The accepted Change and verdict enter `cf.landing.v1`; §17.2 binds accepted_verdict_ref,
   base, source and integration identity before an effect.
2. Integration creates or confirms the expected_oid/tree_digest, revalidates a changed
   tree and persists the publication request before push.
3. The publisher compares remote base, applies the accepted object and records push_error
   without treating HTTP success as remote evidence.
4. A fresh fetch names observed_oid/observed_tip and remote_tree_digest. The exact object
   or its proven descendant is accepted; the accepted object's own tree must match.
5. Required postchecks run against that remote object. publication.v1 becomes applied
   only when identity, tree and postchecks pass; a lost response stays unknown.
6. Only then M4 §15 settles the board row. `PUBLISH_UNPROVEN`, `STALE_TARGET`,
   `MERGED_NOT_PUBLISHED` and `RETRY_EXHAUSTED` retain their separate states.

## 17. P5 gate policy, publication recovery and evidence custody

This section resolves P5-B-23–27. Part I §1.9.7 owns the four publication modes;
Part IV §IV.2 owns digest types; M4 §15 owns board transactions. The broker, not the
worker, holds native protected-ref credentials and serializes effects with epoch
advance. A pre-push client fence test alone is not authorization. M7 §17–17.1
specifies the resource CAS, readback and stale-owner recovery oracle; the target
protocol is UNIMPLEMENTED and runtime UNVERIFIED.

### 17.1 Policy and verdict

`cf.gate-policy.v1` is a closed object: schema_version, project_id (ID), generation
(PosInt), target_ref (GitRef), mode (`merge`, `fast-forward`, `squash`, `rebase`),
release_lock_ref (EvidenceRef), required_checks (CheckSpec[1..100]), criteria
(Criterion[1..100]), freshness_s (integer[1,300], default 30), verdict_ttl_s
(integer[1,86400], default 3600), exception_approvers (ID[]), policy_digest (SHA).
The policy digest excludes only itself. CheckSpec is `{id:ID,kind:secrets/lint/test/
build/judge/board-validator,argv:Text[1..100],timeout_s:integer[1,7200],
applicability:all/code/document/board,required:boolean}`. argv elements are executed
without shell interpolation in a detached exact-candidate worktree. Network is denied
except declared gate endpoints. Empty commands and unknown/skipped required results
refuse `POLICY_UNAVAILABLE` or `GATE_UNAVAILABLE`.

The MVP required set is secrets, repository lint, repository tests, repository build
when a build artifact exists, independent criteria judge, and board-validator for
board changes. Documentation requires source lint, semantic/evidence review and
render gates if an artifact is delivered; board-only closure requires the closure
validator below. A missing project-specific command is a blocking policy gap, not a
silent SKIP. Default timeouts are secrets/lint/board-validator=120 s,
tests and build=1800 s, judge=600 s. Each record states applicability evaluated against
the source/integration delta; changing the base invalidates all integrated-tree checks.

Judge result extends the shared `cf.verdict.v1` core: `{schema_version:"cf.verdict.v1",
run_id:ID,reviewer_id:ID,target:{change_id:ID,tree_digest:SHA},
source_commit:GitOID,integration_commit:GitOID,tree_digest:SHA,policy_digest:SHA,
criteria_digest:SHA,criterion_results:[{id:ID,status:pass/fail/unknown,
evidence:EvidenceRef[]}],overall:accept/needs_work/uncertain,claims:string[],
limitations:string[],created_at:Time,checks:CheckResult[],observed_at:Time,
expires_at:Time,evidence_refs:EvidenceRef[]}`. CheckResult is
`{id:ID,status:pass/fail/unknown/skip,exit_code:integer|null,duration_ms:UInt,
evidence_ref:EvidenceRef,error:Error|null}`. Signal/timeout/missing result is
unknown, not exit 0. Every required criterion/check must pass and overall must be
accept; the reviewer is not the implementer principal and verifies actual bytes,
not a worker's summary.

Exception is a signed owner record `{policy_digest,check_id,artifact_digest,
approver_id,reason,issued_at,expires_at,signature}` with maximum 24 h lifetime.
The approver is in exception_approvers and the offline owner trust set. Default
exception_approvers is empty. Evidence identity, secret protection, fence validation,
publication readback and independent criteria judgment are never waivable. A permitted
exception yields publication qualification `ACCEPTED_WITH_EXCEPTION`, visibly distinct
from an unqualified accept; the verdict's overall field remains accept and closure
records the exception digest. Decision slot B-GATES: qualify installed GitReins 0.17.1 with
this policy or adopt a newer signed-lock release; default blocks production
qualification until negative hook and judge fixtures pass. Installed version is not
upstream compatibility evidence; no undocumented auto-upgrade occurs.

### 17.2 Landing request and resumable publication

The closed `cf.landing.v1` body is schema_version, request_id, idempotency_key,
project_id, task_id, claim_id (ID), claim_generation (PosInt), owner_fence (Fence),
repository (Repository), source_commit (GitOID), source_branch/target_ref (GitRef),
expected_target (GitOID), tree_digest (SHA), accepted_verdict_ref (EvidenceRef),
evidence_refs (EvidenceRef[]), policy_generation (PosInt), policy_digest (SHA).
The source digest and verdict bind the source object; after integration the journal
also records the exact candidate and accepted integration verdict. Expired claim or
fence refuses at begin-effect, and epoch advance waits for finish-effect/readback.

The dedupe key is `[project_id,target_ref,idempotency_key]`; changed input is
IDEMPOTENCY_KEY_REUSED. The initial POST returns a durable operation handle, never
claims publication from an accepted request. GET returns current phase. Same-key
POST replays the initial response; it neither repeats a completed push nor prevents
the operation's recovery worker from completing an unfinished phase. The worker uses
one stable effect_id per candidate push, attempts at 5,10,20,40,80 s (five attempts),
then `RETRY_EXHAUSTED` pending an authorized resume of the same operation. Before each
attempt it fetches the destination and checks effect state: accepted candidate already
an ancestor means no second push; known failure with unchanged base permits same-object
CAS retry; unknown remote state remains PUBLISH_UNPROVEN without blind retry. Changed
base produces STALE_TARGET and a new integration candidate/gates within the operation,
with new candidate effect_id and a preserved old-candidate record. The old effect must
be resolved before another candidate is sent. No second logical landing key is minted.

Remote verification accepts the exact accepted object as the tip OR its proven ancestor
in a later tip. Its own tree must equal the tested integration tree; a descendant's
tree need not equal it. The receipt records both accepted_object and observed_tip plus
fetched_at and ancestry. A stale tracking ref or unavailable fetch cannot establish
this fact. If a new base changes tree, criteria, dependencies or gate config, every
required integration gate runs again. [Part I §1.9.7.] This is the one accepted-object
rule: M0 §16.2's `publication.v1` carries the same two values as `expected_oid` (the
accepted object) and `observed_oid` (the observed tip), and no chapter may require
exact tip equality instead.

### 17.2.1 Independent mechanical, judgment and postcheck settlement (P6-08)

Mechanical execution and model judgment are independent evidence channels. The
versioned artifacts, their phase discrimination and their exact subjects are the single
family defined in M0 §16.2 (`staged-guard.v1`, `source-judgment.v1`,
`integrated-guard.v1`, `integrated-judgment.v1`, `publication.v1`,
`closure-validator.v1`); M3 supplies the execution and settlement, not a second shape.
A staged record names no future commit; the source judgment names the implementation
commit and tree; the integrated records are rebound after every merge, rebase or CAS
refresh; the closure validator names the closure commit and its published parent. A
guard artifact additionally carries `argv:string[]`, `cwd:Path`, `expected_exit:int`,
`actual_exit:int|null`, `stdout_ref:EvidenceRef`, `stderr_ref:EvidenceRef` and
`timeout_s:PosInt`. A judgment artifact carries `judge_release:EvidenceRef`,
`rubric_digest:SHA` and bounded rationale evidence references. Unknown records
unavailable or inconclusive evidence; it is not pass and not a mechanical fail.

`staged-guard.v1` runs against the exact staged tree and index digest before
integration. `integrated-guard.v1` runs against the exact post-integration tree.

**Recording a mechanical check and granting the protected publication effect are
separate acts.** The table below is the single publication decision rule for M3,
M4 §15.4, F5 and VII; no chapter states a second permission rule. "Required" means the
gate policy (§17.1) marks the artifact class as requiring an independent accepted
judgment — that is the default and the only baseline this plan authorizes. A judgment
that policy requires and that is unavailable, `needs_work` or `uncertain` never
authorizes a protected write.

| # | Mechanical set | Required judgment | Protected publication effect | Row state |
|---|---|---|---|---|
| 1 | all required checks pass | `accept` | **AUTHORIZED** | publish, verify, then close |
| 2 | all required checks pass | `needs_work` | **DENIED** — correction under the same task and claim | completion null |
| 3 | all required checks pass | `uncertain` | **DENIED** — reconcile the judge | completion null |
| 4 | all required checks pass | unavailable | **DENIED** — no product-policy exception widens this row | completion null, blocked with the measured reason |
| 5 | any required check fails | any | **DENIED** — a model pass cannot waive a mechanical fail | correction or blocked with the failed evidence |
| 6 | any required check unknown | any | **DENIED** — unknown never becomes pass | unsettled |
| 7 | all required checks pass | policy requires none for this artifact class | **AUTHORIZED on the mechanical set** — a scope declaration, not an unavailable judgment | publish, verify, close |
| 8 | all required checks pass | signed owner exception per §17.1 | **AUTHORIZED_WITH_EXCEPTION**, visibly distinct from an unqualified accept | closure records the exception digest |
| 9 | any | no applicable policy row | **DENIED** — `POLICY_UNAVAILABLE` | nothing published |

A staged mechanical pass therefore permits integration and the integrated gates; it
does not publish. A source or integrated judgment never publishes by itself and never
erases an already proven remote publication. If policy requires that judgment for
closure, `unknown` leaves completion null and reconciliation open. A mechanical fail
always blocks landing; a model pass cannot waive it.

Postchecks are named independently as build, test, security, policy, provider
readback and board-closure validation. Each has its own state, retry count,
deadline and evidence. Failure of one required postcheck blocks the closeout that
depends on it without rewriting unrelated postchecks to failure. A provider
outage therefore makes publication `unknown`, while a mechanical test pass stays
pass. The closure reducer evaluates the tuple
`(staged_guard,integrated_guard,required_judgments,required_postchecks,publication)`;
it does not collapse the tuple into the first failing or unavailable component.
CV-12-A is the matrix oracle: uncertain publication is not a push failure,
uncertain judgment does not rewrite mechanical evidence, and close requires exact
remote readback.

### 17.3 Non-self-referential closeout

Implementation I and tested/published integration P are immutable objects. The
completion event certifies P, not the later board-only closure C. C has P (or a verified
descendant containing P) as its base and changes only board rows/events/transaction
markers. A separate closure validator proves the permitted paths, row/event pairing,
criteria/verdict/evidence digests and P's remote ancestry; it never pretends the full
tree of C equals P. If C changes any implementation, policy or dependency file it is
not a closure-only commit and requires a new full integration verdict. A closure
receipt in the broker journal names C after its ref update; neither C's marker nor
its event embeds C's own hash. Claim markers likewise omit the candidate OID;
the candidate's Git parent and the broker effect journal record the relevant OIDs,
as specified by M4 §15.2 and Part I §1.9.6. This removes the recursive demand to
re-grade the commit that records the grade.

### 17.4 Evidence references and loss recovery

EvidenceRef is `cas+sha256://<project_id>/<64-lowercase-hex>`; the hash names immutable
raw bytes. The authenticated evidence service supports `PUT /factory/v1/evidence/<project>/<digest>`
with content type/length, and `GET` on the same path. PUT compares bytes before storing,
refuses mismatches (`DIGEST_MISMATCH`) and never replaces existing content. Authorization
requires project scope and current broker effect for publication; readers require
project scope. TLS/client identity follows M1. Receipts are signed JCS
`{schema_version:"cf.evidence-receipt.v1",ref,size_bytes:UInt,media_type:Text,
writer:ID,stored_at:Time,replicas:[{store_id:ID,verified_at:Time,digest:SHA}],
issuer_key_id:ID,signature:Base64url64}` using domain `CF2A-EVIDENCE-1\n`.

Local evidence is durable after file and directory fsync. Accepted publication/settlement
requires two verified copies in distinct failure domains, at least one controller-readable
after Bunker destruction. The service re-GETs and hashes both copies before issuing a
replicated receipt. A worker-local path or untracked `.gitreins/history` path is never
an accepted EvidenceRef. Upload uses outbox retries; absent remote custody is
EVIDENCE_UNAVAILABLE and blocks closure, not local work. Exact digest readback and
signed receipt verification are required even on HTTP 200.

A task completion/round/backup reference creates a nonexpiring retention hold before
publication. Pending-sync data is also held. Unreferenced failed-run evidence has a
minimum 90-day retention; root release requires an owner-signed tombstone, a verified
backup and 30-day grace. No age-only reaper removes rooted evidence. Backup manifest
is `{schema_version:"cf.evidence-backup.v1",backup_id:ID,board_revision:GitOID,
objects:[{ref:EvidenceRef,size_bytes:UInt,receipt_ref:EvidenceRef}],
authority_seq:UInt,created_at:Time}`; its own digest is stored in an independent
signed backup receipt, not recursively in itself. Restore walks every reference,
checks all bytes/receipts/holds and board markers before scheduling resumes. A lost
replica is repaired from the verified survivor; no surviving copy means UNVERIFIED,
incident and blocked closeout. M0 §16.1 specifies gate, publication and projection
telemetry and stale/recovery alerts.

## RED field count: 3 (Metrics §8 — absence-proved; §1 status — `repo_freshness.py` body not read line-by-line (behaviour exercised by the cf244 arm, source unread) and S3 hook *enforcement* UNVERIFIED (the landing arm proves landing behaviour, not that git invokes the installed pre-commit gate); §9 inventory 5 of 35 helper call sites)

## FLIGHT DATA FILE - M3 REPOSITORY

```checklist
TITLE: M3 REPOSITORY
WHO: NODE OPERATOR
TREE - git -C $HOME/repo status; origin and branch read back as seeded
√ CLEAN - the seeded tree is the pinned ref, worktree clean
HOOK - read .git/hooks/pre-commit
√ PINNED - hook runs the ABSOLUTE gitreins path (install-gitreins.sh:227), never bare gitreins
PUSH - git push --dry-run from the worktree
√ REMOTE - push reaches origin or names the exact credential gap
```

## 18. Release gates and disposition evidence (P5G-30)

Actor: The node operator supplies the change and arms the commit hook; the landing operator invokes the lander with a branch and commit [scripts/install-gitreins.sh:194-241; scripts/land-node-branch.sh:107-125]. See §2 for the landing contract and §17 for the proposed publication policy.

Data shape: Landing emits named PASS/FAIL rows and a `LANDED` line with commit, pushed SHA and remote tip, not a durable receipt [scripts/land-node-branch.sh:297-338]. The gitleaks policy extends defaults and has explicit exclusions; its finding/log is scan evidence, not an in-repo release receipt [.gitleaks.toml:5-14,35-58]. The installer emits named check rows and `GITREINS: PASS` or `FAIL` plus exit status, proving installation checks, not the guard's verdict [scripts/install-gitreins.sh:76-148]; the hook passes the guard's exit status to Git [scripts/install-gitreins.sh:217-229]. Selftest emits named failures, a summary and `EXIT=0` or `EXIT=1` [tests/selftest.sh:21-44,70-97,107-122]. TARGET-UNIMPLEMENTED: a unified, durable commit-bound release evidence object and disposition recorder are not supplied by these entrypoints; proposed disposition means `fixed` with fresh passing evidence, `waived` with reason and authority, or `deferred` with a named owner; neither waiver nor deferral is a pass.

Ordering: The installed hook invokes tier-1 at commit time, configured with secrets and selftest; the lander checks prerequisites and runs its optional caller-supplied gate on the commit before merge and push, then checks remote ancestry [scripts/install-gitreins.sh:217-229; .gitreins/config.yaml:12-23; scripts/land-node-branch.sh:129-147,213-236,278-338]. No ordering between the internal secrets and tests lanes is established by this configuration. TARGET-UNIMPLEMENTED: no mandatory orchestrator requires all four checks or resolves their disagreement. Under the proposed §17.2 decision rule a required mechanical fail or unknown blocks publication regardless of a passing judgment; a landing ancestry PASS proves ancestry, not a clean secrets scan [scripts/land-node-branch.sh:213-223,316-325].

Failure behavior: A supplied landing gate that fails refuses landing; an omitted gate silently returns success, and dry-run does not execute it [scripts/land-node-branch.sh:77-103,213-223,235-236]. The installer check fails on a missing config or hook, but its generated hook exits zero if config is missing — a state `--apply` itself refuses to create since CF-267 [scripts/install-gitreins.sh:116-135,146-147,157-158,217-229]. Config allows skips and documents failed gates as blocking [.gitreins/config.yaml:24-32]. Selftest exits nonzero on failure or abort [tests/selftest.sh:25-44,60-70]. TARGET-UNIMPLEMENTED: mandatory release-level refusal for missing evidence, including an omitted landing gate, and enforcement of the disposition policy; warnings are not evidence of a pass. Freshness is a separate dispatch probe whose unmeasurable cases warn unless strict, not a release disposition [scripts/repo_freshness.py:27-46]; lane cloning changes scheduler rows, not release evidence [scripts/clone_lane.py:1-7,82-119].

Recovery rule: Hold release on any red or missing required evidence; record its gate, commit, outcome and either fix, reasoned authorized waiver, or named-owner deferral, then obtain the applicable fresh evidence and apply §17.2 before release. TARGET-UNIMPLEMENTED: persistence, authorization and enforcement of this operator rule; a deferred or waived red must not be relabelled green. The source surface for this section is pinned to commit `96eeac58e9758eba77a4c795216addb263c3859f`, the pre-edit tree read for the cited scripts and configuration.

Deterministic configuration vector (configuration only, not a gate run):

| Config entry | Expected |
|---|---|
| secrets | true |
| lint | true |
| tests | true |
| test_command | bash tests/selftest.sh |

Validate from the repository root with `grep -nE '^  (secrets|lint|tests|test_command):' .gitreins/config.yaml`; observed exit **0**, returning lines 13, 14, 15 and 22 with the values above. The command reports matching configuration; it does not run a scan, guard, or battery [.gitreins/config.yaml:12-23].
