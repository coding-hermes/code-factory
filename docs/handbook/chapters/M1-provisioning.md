# M1 — PROVISIONING

## 1. Identity

P5-B-39 reconciliation: the following identity/locator table is historical source
coverage at its stated revision, not a current-HEAD assertion. The P5 source snapshot
`fb11e92c1580b98e2e8d64cb9a81cdcb3ef64f02` contains a 510-line verify-node.sh
(`wc -l`), including the later usage fix in `fe63289e58b554d46afce69ea25bbced35d329e1`.
The 241-line identity review and 504-line ladder review are superseded inventories;
no fresh live ladder run is claimed. Their old line locators remain dated source
references, not executable target definitions. §§15–17 specify the current target.

| Field | Value |
|---|---|
| Module name | PROVISIONING |
| Path | `~/code-factory/scripts/` — `bunker-server-install.sh`, `disk_floor.py`, `bunker-provision.sh`, `bunker_config_gen.py`, `node-create.sh`, `bunker-crier-connect.sh`, `node_identity.py`, `node_gateway_auth.py`, `node_seed.py`, `node_seed_drift.py`, `node_env.py`, `bunker_exec.py`, `verify-node.sh`, `node_freshness.py` |
| Revision | `fbc19cbc807de729e25c358fa7e94207b912f010` (code-factory HEAD; `scripts/verify-node.sh` changed in `47d68b4..08a2c8a` — commit `f1d5cfb`, CF-270 — so every §9/§10/§11 ladder locator is re-pinned against the 241-line file; `scripts/node-create.sh` changed in `08a2c8a..fbc19cb` — commit `85a7271`, CF-150 — staging `node_gateway_auth.py` as the eighth staged file, already reflected in §3 S3 and §11) |
| Language / runtime | bash 5.3.9 + Python 3.14.9 (measured) |
| Owner lane | code-factory (node-side) |
| Status | **UNVERIFIED (bodies)** — `bunker-provision.sh` `--check` probe, config loader (`:95-123`), CLI (`:561-609`), `destroy` (`:550-558`), `disk_floor.py` `resolve()` (`:115-141`), `verify-node.sh` (`:22-510`, current 510-line ladder), `node_identity.py` (111 lines, full), `node_seed.py` (405 lines, apply/build/check state machine) read; `node_env.py` (589), `node_seed_drift.py` (731), `node_freshness.py` (771), `bunker_exec.py` (51, the exec-stream ceiling both probes import), `bunker_config_gen.py` (724) read at their **settings surface** (argparse + constants), bodies not line-by-line; `node_gateway_auth.py` docstring read (B03 — it writes dashboard basic-auth, not a registration); body not line-by-line |

## 2. Purpose, authority and position

Turns a bare host into a node: identity, bus membership, a seeded repo. It decides whether a
host qualifies (disk floor), what identity and credentials a node carries, and what seed
(prompts, skills, env) it starts with. It may not decide what the node *runs* — that is M2/M5.
Provisioning without seeding produces a node that cannot work, which is why the two are one
module (`docs/UNIT-MAP.yaml:9`).

**What breaks if this module is absent.** A bare host never becomes a node: no identity, no bus
membership, no seeded repo, so the scheduler has nothing to dispatch to and every lane sits in
the inbox until it expires.

**What breaks if it lies.** The certification boundary is explicit: a printed `--apply` PASS is
not readiness, and a required leg that was not measured remains UNVERIFIED. The current
provisioner evidence is offline fixture evidence only; no live bunker certification is claimed.
The remaining known finding is that `verify-node.sh` can certify `VERIFY: PASS` when checkout
freshness is unmeasurable unless strict freshness is requested (B05; see §11).

**CF-214 control-host provisioner.** `scripts/bunker-provision.sh --config <file> --check` parses
the config as data, reports measured rows, and leaves no staged probe behind. `--apply` reuses an
existing agent, transfers one mode-600 credential bundle as a file, installs credentials under
`$HOME/.node/auth` at mode 600, deletes the bundle on both sides, stages the node identity and
plumbing, and delegates the bus proof. `--destroy` requires `--yes` and names the exact agent and
server before removal. Command-line values override the config for the documented target and
credential-file inputs.

`scripts/bunker-crier-connect.sh --check|--apply` measures the exact
`<crier>/agents/<agent>/inbox` route. It reports `CONNECTED` only for HTTP 200; 401, 403, 404 and
000 are named distinctly. If available, the node-side signed-read result is additional evidence,
not a replacement for the route measurement. `tests/selftest.sh` section 40 proves these behaviors
with network-free fixtures, including absent config, a shell line in config, missing bunker client,
destroy without `--yes`, command-line precedence, credential residue/leakage, and Crier status
classification. The fleet skill copy is outside this repository and is expected at
`~/.hermes/skills/coding-hermes/code-factory-bunker/SKILL.md`.

- `verify-node.sh` certifies `VERIFY: PASS` even when checkout freshness was **unmeasurable**
  (B05): the checkout leg prints WARN but does not set UNVERIFIED, unlike the seed leg (see §11).

## 3. Submodule inventory

| Submodule | Unit | Classification | Evidence (invoking line) |
|---|---|---|---|
| S1 qualify the host — disk floor | `disk_floor.py` | **active** | `disk_floor.py` is invoked by `project-node.sh:173` (`python3 "$HERE/disk_floor.py" … resolve …`), not by `bunker-provision.sh` (F1-4). `node_hygiene.py footprint` is invoked by `project-node.sh` layer 00 (the row that admits the measured node footprint against that floor) and `node_hygiene.py reap` by `bunker-server-install.sh` when `BUNKER_HOMES_DIR`/`BUNKER_KEYS_DIR` are named (CF-003) |
| S1 qualify the host — bunker server | `bunker-server-install.sh` | **operator-invoked (optional)** | no invoker — a test arm is not a lane/cron/timer/unit. The accepted CLI is `--check`, `--json`, and `--reap-orphans`; generic `--apply` is a named exit-2 refusal because no measured install path exists, and unsupported or extra arguments fail closed. |
| S2 create the container + config | `bunker-provision.sh`, `bunker_config_gen.py`, `node-create.sh`, `bunker-crier-connect.sh`, `deploy_key.py` | **operator-invoked** | `bunker-provision.sh` is the orchestrator (probe `:175-249`) but has **no in-repo invoker** — `grep -rn 'bunker-provision' scripts/` matches `bunker-provision.sh` itself (`:2,5,6,7,178,336,522`) and `bunker_config_gen.py` (`:2,4,337,492`, docstring/description text naming the config it generates); an operator runs it (finding 2). `deploy_key.py install` is invoked by `node-create.sh --deploy-key` inside the new agent (CF-003) |
| S3 identity and bus membership | `node_identity.py`, `node_gateway_auth.py` | **active** | `node_gateway_auth.py` staged and run inside `bunker-provision.sh:516-528`; `node_identity.py` at `:551-566` — step 7, **after** the `node-create.sh` → `project-node.sh` ladder in step 6, so its keys land last; `project-node.sh` layer 20 runs `node_gateway_auth.py` only, and an earlier reading that attributed the `node_identity.py` call to that layer is corrected here (CF-289 — the source carries no such call). Both writers of `$HOME/.node/node.json` now merge instead of replace; see the S3 merge contract below |
| S4 seed prompts/skills/env | `node_seed.py`, `node_seed_drift.py`, `node_env.py` | **active** | `node_seed.py build` at `bunker-provision.sh:454`; `node_env.py --check` at `:147` / `--apply` at `:426` |
| S5 prove the node works | `verify-node.sh`, `node_freshness.py` | **active** | `verify-node.sh` is the certification ladder (`:22-510`); `node_freshness.py` is folded in at `:299-323`; the full verdict and warning contract is III.M1.S5 |
| S6 provisioning generations and retry lifecycle | `bunker-provision.sh` (`--check`/`--apply`/`--destroy`), `project-node.sh` (layer ladder), `node_seed.py`, `node_identity.py`, `node_env.py`, `deploy_key.py`, `configure_family.py` (BUSY_ATTEMPTS retry) | **mixed: active + operator-invoked** | `bunker-provision.sh` has no in-repo invoker (S2 row above); `node_seed.py`/`node_identity.py`/`node_env.py`/`deploy_key.py` are staged and run by it (`:454`, `:551-566`, `:147`, `:426`, CF-003); `configure_family.py` is operator-invoked against the scheduler DB (CF-356). The operation/generation answer and its shipped gaps are III.M1.S6 |

**S2 staged set (CF-087).** `node-create.sh --staged-files` prints the manifest of files the node
receives, and that manifest is validated before an agent is spawned: a reference the runtime
follows but the set does not carry is a named `FAIL  staged_set — <file> references unstaged <ref>`,
not a node that dies on its first line. The validator reads every spelling of a `HERE` reference
(`$HERE/x`, `${HERE}/x`, and either quote style around it) in **every** staged member — the entry
point, `lib.sh`, the `.py` bodies, the selected adapter, `deploy_key.py` — not only
`project-node.sh` and `harness/install-$HARNESS.sh`: at 23114f4 the matcher was
`\$HERE/([a-zA-Z0-9_./$-]+)`, so `${HERE}/unstaged.py` passed (exit 0, full manifest) and a
reference appended to `lib.sh` was never read at all. Each reference is resolved the way the
referring script resolves it — a reference inside `harness/<file>` is relative to `scripts/harness/`
(`../lib.sh` → `lib.sh`), `$HARNESS` is the selected harness, a directory or a path that leaves
`scripts/` is not a member candidate — and the staged set is **derived**: the transitive closure of
those references from `project-node.sh` and `lib.sh`, plus Python sibling imports resolved from
staged `.py` members at the runtime path. The worker's `from harness_memory import ...` therefore
resolves `harness/harness_memory.py`, which is declared and staged at `~/harness/harness_memory.py`
(the worker adds that directory to `sys.path`). The two explicit sidecars still remain:
`deploy_key.py` (run by `--deploy-key`, which lives in `node-create.sh`) and
`harness/harness-vars.sh` (the harness contract every adapter sources, so a foreign adapter that
does not name it still gets it). The derived closure is asserted equal to the declared manifest in
both directions. A member the entry point needs therefore cannot be missing from the list, and a
listed member nothing references cannot ride along. Verification:
`bash tests/node-create-staged-set.sh all` (arms `spellings`, `members`, `derive`, `nested`; each
mutates a private copy of `scripts/` in a temporary directory and reads the mutated copy's
`--staged-files`), wired into `bash tests/selftest.sh` §16. A Python member that is not at
`scripts/` root resolves its imports against its own directory first, then the `harness/` root
(CF-437), and the `nested` arm proves both branches resolve and that an unstaged sibling is
refused by name.

**S3 identity-file contract (CF-289).** `$HOME/.node/node.json` has two writers and one shape, and
**both merge** — neither may replace the document:

- `project-node.sh` layer 90 (`:998-1113`) owns `node_id`, `project`, `repo{origin,ref,path}`,
  `harness`, `bus.base`, `freshness`, `created_by` and `created_at`. It reads the document that is
  already there, sets only those keys, merges `bus` one level down (a sibling key an identity writer
  put under `bus` survives, and `bus.base` is the `CRIER_BASE`/`CRIER_URL` the create path exported
  rather than the documented placeholder), and writes the union back atomically at mode 600 — the
  same write discipline `node_identity.py` uses.
- `node_identity.py` (`set_path`/`main`, `:26-107`) owns the identity keys a provisioner supplies —
  `agent`, `namespace`, `duckbrain.namespaces[]`, `provisioned_by`, `provisioned_at` — and merges
  them into whatever layer 90 wrote.

The failure this fixes: the pre-CF-289 layer 90 dumped a fresh dict through `open(path, "w")`, so an
`--apply` after the identity step deleted every key it did not know about and still exited 0. The
fixture measures exactly that on the pre-fix script (exit 0, mode still 600, `agent`, `namespace`,
`duckbrain` and `provisioned_by` gone), and the keys are consumed, not decorative:
`node-bus-worker.py:420-431` takes the agent and the bus URL out of `node.json`. An existing document
that is not a readable JSON object is now a named `FAIL manifest — … is not a readable JSON object
(…); left untouched`, and the ladder does not rewrite it: it cannot tell which keys matter, so it
refuses instead of guessing.

**S4 seed state machine (B06).** `node_seed.py` is three commands:

- `build` (`:114-164`) — on the control host: walks the manifest (`DEFAULT_MANIFEST`,
  `config/node-seed.txt`, `:43`), hashes every file (`sha256 per file`), writes the tarball and
  the digest record; `ok("seed_record", …)` at `:164`.
- `apply` (`:205-328`) — on the node, in order: (1) extract to a staging dir with path-traversal
  refusal (`:207-225`); (2) verify **every** recorded digest against the staged file — any
  mismatch or missing file aborts with `nothing installed`, return 1 (`:226-247`); (3) classify
  each `prompts/` and `skills/` file as **new / changed / removed / local-only** against the prior
  seed record (`:249-278`); (4) with `--force`, `rmtree` the destination and `copytree` wholesale
  (`:280-291`); without `--force`, copy only **new** files and *preserve* changed/removed/local-only
  files, reporting each (`:292-318`); (5) write the applied record `seed-applied.json`
  (`applied_at`, `applied_to`, `:320-327`).
- `check` (`:333-…`) — compare the node against the record.

The preserve-by-default semantics determine whether a provisioned node actually carries the
intended procedure: without `--force`, a node-local edit to `prompts/foreman.md` survives the
seed and is reported `preserved … (changed locally; --force to replace)` — a later `verify-node.sh`
seed leg will flag it as drift. The `--force` path **does** report the affected paths before
deleting: `node_seed.py:280-288` prints `changed <path>`, `removed <path>` and
`local-only <path> (removed by --force)` for every new/changed/removed/local-only file, then
`rmtree` at `:290`. An earlier citation that the `--force` path "deletes without reporting them as data loss" was **false** (B02): force is destructive and names the affected paths; whether that constitutes a sufficiently
explicit warning/confirmation is a separate question.

## 4. Dependencies

**4a. Runtime dependencies**

| Dependency | Version constraint | Where | How absence is detected |
|---|---|---|---|
| bash | >= 4 | node + control host | undefined `lib.sh` helper aborts |
| python3 | 3.x | node + control host | `command -v python3` empty → FAIL row |
| `bunker` CLI | resolved via `have bunker` (PATH order, `lib.sh:41-45`; `bunker-provision.sh:181`) — **not** an absolute path | control host | `bad "bunker_cli" "no bunker client on PATH"` (`:182`) |
| crier bus | reachable | `http://<crier-host>:8767` | `reach:` FAIL row / non-200 |

**Node bootstrap library (CF-298).** Before argument parsing or any provisioning layer,
`project-node.sh` initializes its own `FAILED` counter and checks that the adjacent `lib.sh`
is a readable regular file. If it is absent or unreadable, it prints `FAIL  lib.sh` with
its path and exits 1; a source failure is also a named refusal. This does not depend on
`set -u`. `bash tests/test_cf298_missing_lib.sh` exercises both nounset variants using
isolated script copies without the library; it does not certify a live node.

The S2 control-host provisioner, `bunker-provision.sh`, carries the same readable-regular-file
and source-failure guards before argument parsing or helper use (CF-261). A missing library
prints `  FAIL  lib.sh — missing or unreadable: <path>` to stderr and exits 1; a source failure
prints `  FAIL  lib.sh — could not source: <path>` and exits 1. The isolated two-line-config
fixture, `bash tests/test_cf261_missing_lib.sh`, verifies the missing-library refusal is
non-zero, contains the exact named row, and emits neither PASS rows nor `command not found`.

ch:trace row=CF-298 spec=docs/handbook/chapters/M1-provisioning.md test=tests/test_cf298_missing_lib.sh evidence=tests/test_cf298_missing_lib.sh witness=none:fixture-only verdict=none:pending commit=none:pending memory=none:pending
ch:trace row=CF-261 spec=docs/handbook/chapters/M1-provisioning.md test=tests/test_cf261_missing_lib.sh evidence=tests/test_cf261_missing_lib.sh witness=none:fixture-only verdict=none:pending commit=none:pending memory=none:pending

**4b. Library contracts**

| Import | Provider | Contract relied on | If it changes |
|---|---|---|---|
| `lib.sh` | this repo | `ok`/`bad`/`FAILED`/`have`/`require_disk`/`fetch_verified` | any rename breaks every provisioner script |
| `disk_floor.py` | this repo | `resolve()` precedence — cli `:127` > env `:129` > `[disk]` config `:130-140` > role default `:141` | floor resolution silently changes admission |

**4c. Service contracts** — see §6.

## 5. Settings register

**`disk_floor.py` (S1):**

| Setting | Default | Range | Governs | What breaks if changed |
|---|---|---|---|---|
| `ROLE_DEFAULTS` | `{"worker": 5, "builder": 10, "full": 20}` GiB (`disk_floor.py:40`) | 1..4096 GiB (`MIN_GIB`/`MAX_GIB`) | admission floor per role | a value outside the range is refused (`:85-91`); role-table parity is gated by `tests/selftest.sh` section 65 |
| `DEFAULT_ROLE` | `"worker"` (`:41`) | one of the role keys | which floor applies when no role is named | an **unknown explicit role is refused**, not defaulted (F1-2; raise at `:123-125`) |

<a id="III.M1.S1"></a>
### III.M1.S1 — target-server spawn capability (qualify the host, CF-490)

The S1 gates in this tree — `scripts/bunker-server-install.sh --check` (client, server entry,
`bunker list|status --server`, control tools, disk) and `disk_floor.py` through
`project-node.sh` layer 00 — qualify **only this control host and the node's own filesystem**. Neither
asks the target server to create a container, so neither can answer whether that server is
**spawn-capable**, and the S1 question therefore has a second half that no shipped `--check` answers:
"can this agent host land a per-agent container slice?" The gate for that half is the operator
preflight `bunker status --server <name>`, plus the create path's own refusal class (III.M1.S2).

Measured on 2026-11-17 (twice, `within 40 reads` and `within 5 reads` for the same unsatisfiable
state): a host whose cgroup v2 swap accounting leaves `memory.swap.max` at `max` cannot converge
bunkerd's containment landing, which wants `memory.swap.max = 0`. The read budget in bunkerd's text
is not a flake counter — the refusal is deterministic, and a retry cannot clear it. The host fix
(swap accounting on the agent host) is a host-owner step outside this repository; what this
repository owns is naming the class and the preflight (fixture
`tests/selftest.sh::cf490-host-spawn-class`, live transcript
`docs/audits/code-factory-CF-490-2026-11-17.md`, runbook `docs/OPERATIONS.md` §1 "The target server
must be spawn-capable").

<a id="III.M1.S2"></a>
### III.M1.S2 — create the container and its configuration

**Spawn-stage host refusals (CF-490).** `scripts/node-create.sh` classifies a bunkerd spawn refusal
by its final diagnostic. When that diagnostic names the container slice — it contains
`slice-limits`, `containment landing`, `bar swap` or `memory.swap.max` — the refusal is the TARGET
HOST's capability, not a factory failure: the script prints exactly one
`FAIL host — <server> cannot spawn an agent: <stage>` row (the stage read from `failed at stage
<stage>:`) followed by exactly ONE remedy line naming the host setting (cgroup v2 swap accounting so
`memory.swap.max` can be 0) and the preflight (`bunker status --server <name>`), and exits 1. The
per-run log path and the final diagnostic stay in the row (CF-056). Every other spawn refusal —
quota exhausted, transport error — keeps the plain `FAIL spawn — failed; log=…; final diagnostic:
…` row. Verified offline, both arms plus a red control against the pre-fix script at 70d02621:
`bash tests/selftest.sh` §16, fixture `cf490-host-spawn-class`.

**`bunker-provision.sh` (S2):**

| Setting | Default | Range | Governs | What breaks if changed |
|---|---|---|---|---|
| config keys | `PROJECT AGENT SERVER REPO REF HARNESS NAMESPACE NAMESPACES TTL CRIER_URL DUCKBRAIN_URL GIT_AUTHOR_* CONFIG_SET_* *_TOKEN_FILE …` (`:38-46` declares the full var surface; `:108-123` loads it) | KEY=VALUE lines only | provisioning inputs | an unknown key is refused (`:119`); a non-`KEY=VALUE` line is refused (`:103`) |
| `TTL` | **6h** (spawn fallback `${TTL:-6h}` at `:356`) | a Go duration | container spawn TTL | an absent/empty TTL falls back to 6h, not an error |
| mode | `check`/`apply`/`destroy` (`:561-609`) | one of three | what the run does | `--destroy` requires `--yes` and a non-empty `--agent`, else exit 2 (`:552-554` — `:550` is `destroy() {`) |
| `--node-env-file` | none | a path; a leading `~/` is expanded | which declared profile (`ENV_<NAME>=…` / `@path`) the apply stages on the node | an unreadable path is named twice — in the `inputs` row and in `  FAIL  env_profile — NODE_ENV_FILE <path> is unreadable` (`:337`) — before any host is touched |
| path-valued flags — `--config` plus the seven `*_FILE` flags | none | a path | the file the flag names | **a leading `~/` in any path-valued flag is expanded to `$HOME` before use** (`expand_tilde`, `:68`, called in every path arm `:695-714`); a flag that skipped it handed `load_config` and the `env_profile` row the literal `~/…` (CF-262) |

**What the `--check` rows measure (CF-507, `III.M1.S2`).** Each row states the value it compared,
never a proxy for it. The `server` row is the server name appearing in `bunker list` output; the
`agent` row is the configured `AGENT` id appearing in `bunker info` output — **not** the client's
exit status. A client that answers rc 0 and prints nothing (a shim, a hollow transport) used to
certify `PASS  agent — <id> exists ()` with empty parentheses and let the run probe a node it had
never seen, while the `server` row drew the opposite conclusion from the same empty client; it is
now `FAIL  agent — client printed 0 bytes for info <agent-id> (rc 0 does not name the agent)`,
quoting the byte count it measured, and the run stops there. A non-zero exit keeps the
`FAIL  agent — <agent> absent — run --apply to create it` wording; an id present in the output
PASSes, and the parenthetical quotes the first line the client printed. The rows after `agent`
(`repo`, `node_json`, `auth_*`, `crier_*`, `git_credential`, `gateway_auth`, `gitreins`,
`commit_hook`, `harness`) are the key=value lines the staged probe printed from inside the node.
Both arms are mechanised offline in `tests/test_bunker_provision_agent_row.py`; the red control was
the same stub client against the pre-fix script, which printed `PASS  agent — demo-node exists ()`.

**`node_seed.py` (S4):**

| Setting | Default | Range | Governs | What breaks if changed |
|---|---|---|---|---|
| `--manifest` (build) | `config/node-seed.txt` (`:43`, `:374`) | a path | which files enter the seed | a wrong manifest seeds a different procedure |
| `--budget` (build) | **16 MiB** (`DEFAULT_BUDGET`, `:44`, `:377`) | bytes | **aggregate uncompressed source-file byte ceiling** — `node_seed.py:130-140` sums `os.path.getsize(path)` per manifest file and compares the *total* against `args.budget` **before** the archive is created (`:147-150`); compression, tar headers and filesystem overhead are **not** bounded by this check (B05) | a larger budget admits a bloated seed; a budget under the raw source total is refused (`seed_budget` FAIL, return 1, `:135-140`) |
| `--force` (apply) | false (`:387-390`) | flag | wholesale replace of `prompts/`+`skills/` | true deletes node-local edits via `rmtree` (`:290`) after reporting each affected path (`:280-288`) — destructive, names what it removes |
| `--home` (apply/check) | `~` (`:383`, `:393`) | a path | the node `.hermes` root | a wrong home installs/checks the wrong tree |

**`bunker_config_gen.py` (S2, settings surface):**

| Setting | Default | Range | Governs | What breaks if changed |
|---|---|---|---|---|
| `--harness` | `hermes` (`:107`, `:515`) | one of the adapters this tree ships (the `scripts/harness/` installers, e.g. `scripts/harness/install-hermes.sh`) or a name the adapter table in `specs/HARNESS.md` declares — this writer copies the flag into `HARNESS` unvalidated (`:515` → `:324`) and `bunker-provision.sh:631` forwards it to the create path, so the `--harness H` row of the `node-create.sh` table below is authoritative for how the name is judged: a typo is one named row listing the shipped set, a spec-declared adapter with no installer here is a separate row naming `specs/HARNESS.md` and CF-006, and `--help`/`-h` exit 0 with `CRIER_URL` and `BUNKER_SERVER` unset | the node's default harness — the `HARNESS` line every generated config carries | a wrong default writes a wrong `HARNESS` into every generated config; nothing here refuses it, so the name is first judged on the create path against the two sets above |
| `--ref` | `main` (`:106`, `:516`) | a git ref | the seeded branch | a wrong ref seeds the wrong tree |
| `--ttl` | `6h` (`:108`, `:517`) | a Go duration | config TTL | a wrong TTL expires containers early |
| `--force` / `--check` | off / off (`:523-524`) | flags | rewrite-a-differing-config / read-only drift check | `--check` is read-only; `--force` rewrites a differing config. `--check` also fails a CRLF or bare-CR config with `CRLF line endings — expected LF` / `CR line endings — expected LF`; a write run normalises to LF and prints `PASS  normalised` (CF-327) |

`NAMESPACE` is a project fact, not a selection fact. The generator resolves every registry row that shares the derived repo target, computes the namespace agreement over that whole set, and only then decides which configs the `--project`/`--prefix` selectors emit. Equivalent selectors for one project therefore produce byte-identical `<project>.conf`, and scoping to a satellite cannot write a namespace the full family would reject (CF-327; tests/selftest.sh section 46). An operator-added key from the provisioner's allowlist (`NAMESPACES`, `CRIER_URL`, `GIT_AUTHOR_*`, extra `*_FILE` paths, `CONFIG_SET_*`) is carried as `SKIP  preserved` rather than reported obsolete, while an unknown key remains `obsolete key <KEY>` with exit 1.

**`node_env.py` (S4, settings surface — B07).** The env-file writer's controls:

| Setting | Default | Range | Governs | What breaks if changed |
|---|---|---|---|---|
| `--env-file` | none (required with `--config-set`) | a path | which declared profile is read | absent + no `--config-set` → `Refusal` "nothing declared" (`node_env.py:484-485`) |
| `--config-set` | none, **repeatable** (`:474-481`) | `KEY=VALUE` | additional overrides applied after the file | a malformed set is refused at parse (`:476`) |
| mode | **required** — `--check` or `--apply` (`:482-483`) | one of two | whether the run mutates | no mode → `Refusal` "one of --check or --apply is required" |
| `HOME` | required (`:491-494`) | env | where the paths resolve | unset → `Refusal` "HOME is unset" |
| target paths | `$HOME/.hermes/.env` + `$HOME/.hermes/config.yaml` (`:495-496`) | fixed | what is rewritten | a wrong HOME rewrites the wrong tree |
| mode of the target files | `600` (`node_env.py:516-517`, `:569-578`) | octal file mode | whether each seeded target is owner-only | an existing target at another mode is `FAIL` in `--check` and corrected by `--apply`; an absent target is noted until seeded |
| unmanaged variables | carried forward (`:548-556`) | per-variable | variables present in the node's `.env` but not declared | each unmanaged var emits `WARN unmanaged:<name>` and `note "{n} unmanaged var(s) would carry forward on a re-provision"` — preserved, not dropped |

<a id="III.M1.S4"></a>
### III.M1.S4 — node environment file and its file mode

`--check` reads the mode of `$HOME/.hermes/.env` and `$HOME/.hermes/config.yaml` and FAILs (non-zero), naming the octal mode, when either existing target is not 600 (`node_env.py:516-517`, `:569-584`). A target that does not exist yet is noted rather than failed (`node_env.py:569-574`). `--apply` corrects an existing target to mode 600 and says so in its summary; a second `--apply` is a no-op (`node_env.py:588-608`).

ch:trace row=CF-268 spec=docs/handbook/chapters/M1-provisioning.md#III.M1.S4 wave=none:serial test=tests/selftest.sh evidence=tests/selftest.sh witness=none:worker-local verdict=none:judge-pending commit=none:foreman-writes memory=none:foreman-writes

<a id="III.M1.S5"></a>
### III.M1.S5 — prove the node works

The shipped verifier is authoritative for this surface. `scripts/verify-node.sh` parses arguments before any bunker call. `--server NAME` is an explicit bus-server value; when it is absent, `SERVER` falls back to `BUNKER_SERVER` after parsing. Either one is sufficient. With neither, the script prints `set BUNKER_SERVER or pass --server <name>` and exits 2. `--help` and a bare invocation print usage and exit 2 before server, port, transport or bunker validation. `tests/selftest.sh` CF-063 proves these branches, including `--server` without `BUNKER_SERVER` by advancing to transport validation.

The gateway/auth verdicts are exact: `/api/status` must return 200 with `"auth_required": true`; unauthenticated stats pass only for 401, 302 or 403. A 000 transport result is not an HTTP refusal: the gateway and unauthenticated-stats rows warn, call `unverified()`, and contribute to `VERIFY: UNVERIFIED`, exit 3. A non-200 HTTP response such as 404, 500 or 200 on the unauthenticated stats route is `FAIL unauth_refused`; any FAIL wins over UNVERIFIED. The `bunker-exec` transport is a counted FAIL because its request never leaves the node.

Every verifier warning site is listed here. Line numbers are derived from the current `scripts/verify-node.sh`; the two branch-specific rows at 231–232 and 261/263 are separate emitted branches of one call-site statement.

| Source | Warning | Verdict effect |
|---|---|---|
| `verify-node.sh:183` | `node_ip`: only a loopback address was reported | warns and leaves the gateway unmeasurable; the final verdict is UNVERIFIED unless a FAIL also exists |
| `verify-node.sh:184` | `transport`: node-address loopback cannot be used from the control host | same unverified transport outcome |
| `verify-node.sh:231–232` | `gateway_reachable`: declared endpoint returned 000; internal probe answered 200 or did not answer | calls `unverified()`; `VERIFY: UNVERIFIED`, exit 3 |
| `verify-node.sh:241` | `gateway_reachable`: no endpoint was available after address resolution | calls `unverified()`; `VERIFY: UNVERIFIED`, exit 3 |
| `verify-node.sh:261` | `unauth_refused`: declared endpoint returned 000; internal stats returned 401/302/403 | calls `unverified()`; `VERIFY: UNVERIFIED`, exit 3 |
| `verify-node.sh:263` | `unauth_refused`: declared endpoint returned 000 and internal stats also did not answer | calls `unverified()`; `VERIFY: UNVERIFIED`, exit 3 |
| `verify-node.sh:269` | `unauth_refused`: no endpoint was available for stats | calls `unverified()`; `VERIFY: UNVERIFIED`, exit 3 |
| `verify-node.sh:318` | `checkout_freshness`: checkout could not be measured | warning only; no `unverified()` call, so this can still end `VERIFY: PASS`, exit 0 unless strict freshness or another leg changes it |
| `verify-node.sh:383` | `seed_drift`: seed could not be measured | calls `unverified()`; `VERIFY: UNVERIFIED`, exit 3, or FAIL with `--strict-seed` |
| `verify-node.sh:457` | `harness_identity`: manifest has no measured version | calls `unverified()`; `VERIFY: UNVERIFIED`, exit 3 |

The terminal precedence is explicit in the script: `FAILED > 0` prints `VERIFY: FAIL (n)` and exits 1; otherwise `UNVERIFIED > 0` prints `VERIFY: UNVERIFIED — …` and exits 3; otherwise it prints `VERIFY: PASS` and exits 0. A verifier PASS is not a full work certification: the control host still needs a real dispatch/result round trip and independently recomputed artifact digest.

**The bus leg (CF-162).** A verifier PASS used to coexist with a node whose recorded bus was unreachable: the ladder covered the agent, the gateway, the auth gate, artifacts, checkout identity, seed digests, the harness and the chat-gateway config, but nothing read the node's bus identity or probed the bus, so a manifest still carrying the built-in example default (`http://crier.example:8767`, written when `CRIER_BASE` is unset) certified clean. The leg now reads `bus.base` from the node's `$HOME/.node/node.json` through `bunker exec` and probes `<bus.base>/health` from this host with an 8 s bound. A `2xx` answer prints `PASS  bus_reachable — <base> -> <code>`; any other answer, including `000` and a timeout, prints `FAIL  bus_unreachable — <base> -> <code>` and the run exits 1; an absent, unreadable or bus-less manifest prints `FAIL  bus_manifest` naming the path it looked for. Both directions are FAILs — there is no WARN and no skip arm, because an unmeasurable bus is exactly the node this certification must refuse. The composite inherits it: `node-create.sh` prints `NODE CREATED` only after a green verifier, so a red bus leg ends the create as `NODE INCOMPLETE`, exit 1. `tests/selftest.sh` §81 proves all four arms hermetically and grades the immutable pre-fix verifier from `c70c3cf9` on the same fixture, where it still prints `VERIFY: PASS` with no bus mention. The manifest writer's precedence is `CRIER_BASE`, then `CRIER_URL`, then the example default (`scripts/project-node.sh` layer 90), while layer 00 requires and probes `CRIER_URL` and the create path forwards `CRIER_URL` only; the README quick start and `docs/OPERATIONS.md` now name that asymmetry.

ch:trace row=CF-273 spec=docs/handbook/OUTLINE.md#node-side-modules wave=none:serial test=tests/selftest.sh doc=docs/OPERATIONS.md evidence=none:worker-probes-captured-in-report witness=none:live-node-not-required-for-doc-reconciliation verdict=none:foreman-runs-gitreins commit=none:worker-sha memory=none:foreman-writes
STATUS: complete
TIER: T1
EVIDENCE: docs/OPERATIONS.md

**`node_freshness.py` (S5, settings surface — B07).** The `--path`

| Setting | Default | Range | Governs | What breaks if changed |
|---|---|---|---|---|
| `--path` | `repo` (`:704-709`) | a remote path (relative to agent home) | which checkout is measured | a wrong path measures a different tree |
| `--timeout` | **180 s** (`:710-719`) | int >= 1 | per-command bunker exec timeout | `< 1` is refused: `--timeout must be >= 1, got N` → `RESULT: FAIL (usage…)`, `EXIT_USAGE` (`:732-733`); above the 300 s exec-stream ceiling it is refused before any network call (`:745-751`, see "A bunker exec budget is capped at 300 s" below) |

**A bunker exec budget is capped at 300 s.** `bunker exec` streams one gRPC call whose client deadline is fixed at 300 s on the client side, so `--timeout` cannot buy more: a larger budget is spent on the node while the call dies at the client after five minutes, having measured nothing (measured 2026-11-21: `--timeout 600` around a 330 s remote `sleep` ended `deadline_exceeded … Client.Timeout exceeded while awaiting headers` at a real 5m0.106s). Both `scripts/node_freshness.py` and `scripts/node_seed_drift.py` therefore REFUSE a `--timeout` above the ceiling before any network or bunker call: `RESULT: FAIL (usage: --timeout 900 exceeds the bunker exec stream ceiling (300s); the client deadline is fixed — stage the run and detach, or keep the budget <= 300s)` at `EXIT_USAGE`, with the `bunker` binary never executed (pinned by `tests/test_bunker_exec_ceiling.py`). The number and that sentence live once, in `scripts/bunker_exec.py`, which both probes import, so a flag cannot drift from the deadline it quotes. A budget at or below 300 s behaves exactly as before, and local mode (`--workdir`, `--home`) opens no exec stream at all — its `--timeout` is a plain subprocess budget and is neither capped nor refused.

**`node-create.sh` (S2, create path — CF-003):**

| Setting | Default | Range | Governs | What breaks if changed |
|---|---|---|---|---|
| `--harness H` | `hermes` | one of the adapters this tree ships (the `scripts/harness/` installers, e.g. `scripts/harness/install-hermes.sh`) | which adapter runs the work inside the node | the name is judged against two run-time sets before anything is staged: a name in neither is `FAIL harness — '<h>' is not an adapter: this tree ships …` listing the derived set, and a name `specs/HARNESS.md` declares with no installer here is a different row citing the spec and CF-006, so a typo and an unshipped adapter never read the same (CF-125). `--help`/`-h` print the usage block and exit 0 with `CRIER_URL` and `BUNKER_SERVER` unset |
| `--deploy-key FILE` | none | an SSH private key, owner-only mode | injects the per-repo credential at spawn | a readable key is refused (`FAIL deploy_key — … mode 0644`) **before any agent is spawned**; unset means the node clones with whatever identity it has |
| `--gomodcache PATH` | none | an **absolute path on the node** | points the node at a sealed shared module cache | a relative path is refused (`FAIL gomodcache`); unset leaves a private cache and layer 10 prints the WARN |
| `--ref R` | `main` (or `NODE_REF`) | a git ref | the branch or tag cloned | unchanged by CF-003 |

**`deploy_key.py` (S2):**

| Setting | Default | Range | Governs | What breaks if changed |
|---|---|---|---|---|
| subcommand | — | `install` / `check` / `show` | mutating install / read-only proof / fingerprint listing | `check` never writes; `show` prints sha256 prefixes, never key material |
| key file mode | — | `0600` or `0400` accepted | who can read the key | `0644` is `FAIL key_mode` and **nothing is installed** |
| key body | — | a private OpenSSH/PEM header | accepted material | a public key (`ssh-*`, `ecdsa-*`) is `FAIL key_file` |
| remote form | — | `git@host:path` or `ssh://[user@]host[:port]/path` | what a deploy key can authenticate | HTTPS/local forms are `FAIL repo` naming why |
| `--replace` | off | flag | rotation of a key already registered for that repo | a different key without it is refused, so a rotation is never silent |

**`node_hygiene.py` (S1):**

| Setting | Default | Range | Governs | What breaks if changed |
|---|---|---|---|---|
| `footprint --working-room-mib` | **2048** (`WORKING_ROOM_MIB`) | MiB | headroom added to the measured components before admission | a shortfall is `FAIL footprint:room` naming the bytes short |
| `footprint --floor-gib` | none (measured only) | GiB | whether the total is admitted against the resolved floor | without it the layer notes the total is measured but not admitted |
| `footprint --modcache` | none → `not-declared` | path | whether the shared cache counts toward the footprint | an undeclared cache is named, never a silent zero |
| `reap --min-age-minutes` | **60** | minutes | grace before an orphan is removed | a younger entry is kept (an agent being created is not an orphan) |
| `reap --registry` | none — **required** | id list or `bunker list` output | which ids are live | absent/unreadable → `FAIL reap_registry`, nothing removed |

**Config-vs-CLI precedence (locator re-pinned).** `load_config` (`:96-123`) parses the file as data
(never sources it), then the CLI flags are re-applied on top — "the command line always wins"
(`:589`). Six flags were assigned during parsing and then overwritten by `load_config`, so they
are applied again after the config (`:604-609`) — a documented precedence bug fixed by re-ordering.
(The code's own comment at `:601` still says "five"; the re-apply block is **six** assignments:
`DUCKBRAIN_URL`, `GITHUB_TOKEN_FILE`, `DUCKBRAIN_TOKEN_FILE`, `CRIER_AGENT_KEY_FILE`,
`CRIER_AUTH_TOKEN_FILE`, `S3_ENV_FILE`.)

**Floor precedence (verified, F1-3).** `disk_floor.py:115-141` `resolve()` applies, in order:
`--disk-floor` (cli, `:127`) → `NODE_DISK_FLOOR` (env, `:129`) → `[disk]` config key
(`{role}_gib`, then `default`, `:130-140`) → `ROLE_DEFAULTS[role]` (`:141`).

### Disk floor

**Layer 40 build-cache boundary (CF-040).** Layer 40 establishes only the project-repository
clone and its checkout-freshness measurement. It does not create, seed, wire, or measure a build
cache for artifacts produced from that checkout. Build-cache bytes are therefore excluded from the
provisioning footprint and disk-floor budget; this is a documented no-cache boundary, not a
measurement of a zero-byte cache. The sealed Go **module** cache remains a separate layer-10
capability: its measured bytes are module-cache bytes and must not be described as a layer-40 build
cache. Any future build cache requires a separately measured implementation and acceptance row
before it may be named in the specification, handbook, footprint, or floor.

ch:trace row=CF-040 spec=docs/handbook/chapters/M1-provisioning.md#disk-floor wave=none:serial test=none:worker-doc-boundary doc=docs/handbook/chapters/M1-provisioning.md evidence=docs/handbook/chapters/M1-provisioning.md witness=none:documentation-boundary-only verdict=none:foreman-judge commit=none:worker-commit memory=none:foreman-closeout

<a id="III.M1.S6"></a>
### III.M1.S6 — Provisioning generations and retry lifecycle (P5G-20)

Board row P5G-20 (CF2A-01 design-review gap, deduped root cause; source findings
P5-B-14, P5-C-21, P5-C-22; the Part IV register maps P5-B-14 to this chapter's
§17.2 at `docs/handbook/parts/IV-contract-register.md:791`) asks what operation
discriminator, generation precondition, durable credential states and retry rule
distinguish resume, upgrade, replace, rotation, revoke and conflict after a crash.
The answer below is chapter III.M1's contribution to flow F2 PROVISIONING AND
CERTIFICATION (`docs/handbook/OUTLINE.md`): F2's exit rule — certification legs
passing, or the exact failed or unmeasurable legs named, with CREATED ≠ VERIFIED —
is what this vocabulary must respect, because none of the operations below
certifies by itself; each re-enters the §17.2 stage ladder and re-runs the §17.4
readback before VERIFIED is reachable again. Every claim is grounded in this
chapter's own normative surfaces (§15, §16, §17.1, §17.2, §17.4, §18.2, §18.3),
cross-checked against M7 §15 (`docs/handbook/chapters/M7-github.md`) and M12 §15
(`docs/handbook/chapters/M12-inference-proxy.md`), and named against the shipped
surfaces at code-factory commit `fe3d2ee08d04e7bc046638ba1290e1732e51bd12`
(short `fe3d2ee0`, the source revision of this change). Where the shipped tree has
no implementation the claim stays UNVERIFIED rather than adopted, and that absence
is named with its measurement, not papered over.

Competing vocabulary, reconciled only where the sources support it: certificate
"renewal" (§17.1 — a re-serial on the Crier registrar's separate
registration-renewal operation), credential "rotation" (M7 §15, M12 §15 —
owner-authorized class operations) and deploy-key "replace"
(`scripts/deploy_key.py --replace`) are the same class of operation —
owner-authorized, per-class generation, overlap-windowed — and §18.2 states the
shared rule outright ("rotation is a separate operation"; tokens are never
recreated from defaults or copied from a manifest). The chapter does not collapse
the three names into one; it fixes the rule and leaves each class naming its own
owner, because R4 requires separate authorities. "Revoke" is distinguished from
"replace": a replace revokes the old credentials as a step inside fencing (§16),
while a standalone revocation creates no generation — it invalidates at the
current generation (`revoked_at`, M12 §15) and must be proven at the resource
boundary (§17.1), never by deleting a file.

Actor: The controller/provisioner issues every `cf.provision.v1` operation
(discriminator `operation`: `create` | `resume` | `upgrade` | `replace` | `remove`,
§17.2); the credential authorities are separate actors per class — the Crier
registrar allocates `node_id`/`registration_generation` and owns the single
renewal increment (§17.1), the forge mapping owner owns mapping generations
(M7 §15), the proxy owner administers node-token `rotate`/`revoke`/`offboard`
(M12 §15), the release manager owns the F13 operation journal (§18.2), and a
controller restart reloads the last durable state and resumes by generation
(§15). Shipped coverage at `fe3d2ee0`: the operator-invoked control-host
provisioner (`scripts/bunker-provision.sh`), the CF-008 destroy/create replay
helper (`scripts/node-lifecycle-supervisor.py`) and the `deploy_key.py --replace`
rotation gate; no shipped code implements `cf.provision.v1` operations, so the
controller/provisioner half of this answer is specification-only (UNVERIFIED).

Data shape: The operation discriminator is the closed `operation` member of the
closed `cf.provision.v1` request — `create`, `resume`, `upgrade`, `replace`,
`remove` — with `generation` (PosInt) and `expected_generation` (UInt) as the CAS
members and no field null (§17.2). Durable records: `cf.node.v1` carries
`revision` (PosInt) CAS'd under the shared `.node.lock` flock (§17.4); each
`CredentialRef` carries class/generation/expires_at/issuer (§17.1); the forge
mapping and the node-token carry their own `generation` plus `revoked_at`
(M7 §15, M12 §15); the seed applied record `cf.seed-applied.v1` carries
`generation` and `manifest_digest` (§17.4). Durable credential states: per-class
staged/active/revoked/expired inside the mapping states
`REGISTERED → INSTALLED → PAIRED → ISSUABLE → ACTIVE`, `ACTIVE → RENEWING →
ACTIVE`, any live state → `SUSPENDED` or `OFFBOARDED` (M7 §15); the provisioning
state enum is the §17.2 set `DECLARED … REMOVED`, and UNVERIFIED is a check
outcome, never a provisioning state.

Ordering: create CASes `expected_generation=0` and installs generation=1;
upgrade/replace CAS N→N+1 with a NEW operation id + idempotency key only after
drain/fence; remove compares the current N and allocates no runtime; resume
allocates nothing (§17.2, §16). Inside an operation the order is fixed: trust and
enrollment precede credential-dependent private clone (§17.2 stages 3–6, P5-B-13);
credential installation is O_EXCL temp → chmod 0600 → fsync → rename (§17.1);
both `cf.node.v1` writers take `.node.lock`, reread `revision`, merge only their
owned fields, increment, fsync+rename (§17.4); the seed switches wholesale through
one atomic `current` symlink and a crash before the switch keeps the old tree
(§17.4). Rotation ordering: certificate renewal starts at half lifetime, the new
serial is verified by readback, overlaps the old serial for exactly 60 s for
in-flight reads, then the old serial is revoked and mutations use only the new
generation (§17.1); M7 renewal overlaps only when both credentials are valid and
M12 rotation overlaps only within a declared window (M7 §15, M12 §15).

Failure behavior: An exact retry (same operation id + idempotency key + input)
replays the original receipt and allocates nothing; reusing an idempotency key
with changed input is `IDEMPOTENCY_KEY_REUSED`, not an upgrade; a conflicting
generation is a compare-and-swap refusal (§15, §17.2); changed grant/key under the
same registration_id is `REGISTRATION_CONFLICT` (§17.1); an `expected_revision`
miss at `cf.node.v1` is `IDENTITY_CONFLICT`, and malformed input preserves the old
file and refuses (§17.4). Any nonterminal stage enters DEGRADED — an enrollment
failure is `ENROLLMENT_FAILED` with no durable identity — and dependents do not
run (§17.2); a failed upgrade keeps the previous generation or enters
`REPLACEMENT_REQUIRED` and never reports the new generation ready (§16). A
revocation is proven by a negative probe at the resource — `401
CAPABILITY_REVOKED` or certificate refusal is the proof; deleting the file is not
(§17.1) — and the M12 node-token invalidates immediately on revoke/decommission
(M12 §15).

Recovery rule: Resume the last completed stage after dependency readback under
the SAME `operation_id`, `generation` and `manifest_digest` with a distinct
request id + idempotency key (§17.2); a lost acknowledgement is resolved by `GET
operation/{operation_id}` plus component receipts and the same-manifest retry is
an idempotent read/continue (§18.3); a crash between effect and acknowledgement
is closed by receipt replay — every acknowledgement is journaled/fsynced before
it is returned (§17.2) — never by re-execution; a crash with a changed input
cannot reuse the key, it is a new operation at N→N+1. Shipped half at `fe3d2ee0`:
`scripts/node-lifecycle-supervisor.py replay` reconstructs destroy/create node
state from the recorded state (`tests/test_node_lifecycle.py`, CF-008), a seed
re-apply without `--force` preserves node-local edits and reports each one, a
second `node_env.py --apply` is a no-op, and a different deploy key without
`--replace` is refused so a rotation is never silent; `cf.provision.v1`
resume-after-crash itself is UNVERIFIED (no shipped implementation).

The deterministic artifact is the operation state table. Every cell is grounded
in the surface it cites:

| Operation | Discriminator | Generation precondition (CAS) | Durable transition | Crash/conflict class | Retry rule after a crash |
|---|---|---|---|---|---|
| create | `operation:"create"`, new operation_id + idempotency_key | compares expected_generation=0 and installs generation=1 (§17.2) | DECLARED → ADMITTED → CREATED → ENROLLED → PROVISIONED → CONNECTED → VERIFIED (§15) | duplicate (project_id,node_id,generation) is idempotent; conflicting generation is a compare-and-swap refusal (§15) | exact retry replays the original receipt and allocates nothing (§17.2) |
| resume | same operation_id, same generation, same manifest_digest; distinct request_id + idempotency_key (§17.2) | compares the durable generation and allocates nothing | re-enters at the last completed stage of the operation journal (§17.2) | none — resume is defined as the crash-recovery operation | returns current progress, then resumes only unfinished idempotent stages after dependency readback (§17.2) |
| upgrade | new operation_id + idempotency_key (§17.2) | compares N and installs N+1 after drain/fence (§17.2, §16) | drain Crier retrieval, refuse new admission, snapshot manifest + credential generations, install the new digest, same effective readback, switch registration only after VERIFIED (§16) | IDEMPOTENCY_KEY_REUSED (reused key, changed input — §17.2); GENERATION_CONFLICT (manifest bytes or fence changed — §18.3) | lost acknowledgement → GET operation/{operation_id} + component receipts; same-manifest retry is idempotent read/continue; a failed upgrade keeps N or REPLACEMENT_REQUIRED and never reports the new generation ready (§18.3, §16) |
| replace | new operation_id + idempotency_key (§17.2) | compares N and installs N+1 (§17.2) | fence old Bunker, revoke its credentials, preserve evidence, then provision the new generation; revoked credentials are never inherited (§16, §15) | same class as upgrade (§18.3) | drained work settles by its recorded identity; lost acknowledgement never causes a second launch (§18.2) |
| remove | compares current N without allocating a new runtime (§17.2) | no new generation is installed | verify no active lease, revoke all five credential classes, archive the records, delete only owned mounts, REMOVED is terminal (§16, §17.2) | unproven revocation is a failure: 401 CAPABILITY_REVOKED or certificate refusal is the proof (§17.1) | re-runnable only as a new operation; removal records are retained (§16) |
| rotate | owner-authorized per-class operation: registrar renewal names the observed registration_generation (§17.1), forge rotate (M7 §15), node-token rotate (M12 §15) | each class increments its own generation on its own SEPARATE operation (§18.2) | ACTIVE → RENEWING → ACTIVE; renewal starts at half lifetime, new serial read back, overlaps the old for exactly 60 s, old serial then revoked (§17.1) | a rotation without recorded authorization is refused (`pass --replace to rotate it`, scripts/deploy_key.py:286-294) | the overlap window carries in-flight reads; mutations use only the new generation (§17.1) |
| revoke | authority POST /v1/revocations naming the exact ref/serial (§17.1) | no generation increment — same-generation invalidation (`revoked_at`, M12 §15) | credential → revoked; affected readiness immediately invalidates (§17.1, M12 §15) | revocation proven by negative probe at the resource; deleting the file is not proof (§17.1) | never resurrected: restore reissues or revokes according to the recorded generation (M7 §15) |

Conflict after a crash is then a numbered procedure over four conflict classes
with disjoint keys and owners, so a crash can never be mistaken for a second
attempt:

1. Replay the operation journal for the caller's (operation_id, idempotency_key):
   if the recorded input digest matches, return the recorded receipt — nothing
   re-executes (§17.2 exact retry; §17.1: an identical nonce/digest returns the
   saved receipt, and a crash after issue returns the same certificate/refs).
2. Key matches but input differs → `IDEMPOTENCY_KEY_REUSED` (§17.2): the caller
   must mint a new operation id + key; it is never silently an upgrade.
3. Input matches but the durable generation or fence moved → a compare-and-swap
   refusal / `GENERATION_CONFLICT` (§15, §18.3): re-read the durable generation,
   then either resume under the same operation_id (step 1) or upgrade with a new
   operation at N→N+1.
4. The conflict plane names the owner: `REGISTRATION_CONFLICT` — changed
   grant/key under the same registration_id, Crier registrar (§17.1);
   `IDENTITY_CONFLICT` — `expected_revision` miss at `cf.node.v1` under
   `.node.lock`, both identity writers reread and merge only owned fields
   (§17.4). Malformed identity input preserves the old file and refuses.

Validation of the deterministic artifact — `tests/test_p5g20_provisioning_lifecycle.py`
parses this section and checks the five labelled lines, every cited path and each
table row against the expected vector (the red control is the same command against
the pre-change chapter, where the section is absent: all five arms fail, exit 1):

```bash
python3 tests/test_p5g20_provisioning_lifecycle.py
```

Observed at `fe3d2ee0` plus this change: exit 0, five tests pass (header/row-id
citation, five labels exactly once, source revision named, every cited path
resolves, every state-table row carries its invariant tokens).

The table above is the specification-side vector. The chapter's standing rule makes
the shipped scripts the authority for runtime behaviour, so the shipped halves named
in the facets get their own executed vector:
`docs/audits/p5g20-probe-provisioning-lifecycle.py` imports the shipped modules and
drives the real bounded retry rule, the durable identity merge and the seed digest
state machine offline (temporary directories only; no network, no bunker call,
nothing written outside the temporary directory):

```bash
python3 docs/audits/p5g20-probe-provisioning-lifecycle.py
```

Observed at `fe3d2ee0` plus this change; exit 0, byte-identical across repeated
runs (the only content-derived token is the fixture digest `3f4425820c31`, the
sha256 prefix of the fixed probe fixture `seed-v1\n`):

```
retry_attempts 5
retry_backoff [0.25, 0.5, 1.0, 2.0, 4.0]
retry_classify busy_locked=True busy_busy=True not_busy=False
retry_outcomes configured/already/failed reason='no project row to configure' sleeps=0
identity_merge rc=0/0 mode=600 merged=True idempotent=True
identity_keeps_schema ['bus', 'namespace']
identity_refused_unreadable rc=1 untouched=True named=True
seed_build rc=0 files=1 digest=3f4425820c31
seed_apply rc=0 mode_ok=True applied_record=True
seed_drift rc=1 named=True
seed_preserve rc=0 content=node-local edit named=True
seed_force rc=0 content=seed-v1
P5G20 PROBE: PASS
```

exit 0. Every token is a facet value in shipped code: `retry_*` is the Recovery
rule's bounded busy retry (`scripts/configure_family.py:63-65`, `:189-196`,
`:209-266`); `identity_*` is the durable identity store's merge, idempotency and
refusal contract (`scripts/node_identity.py:19-38`, `:69-79`, `:95-104`); `seed_*`
is the digest-record state machine's build/apply/check/preserve/force rules
(`scripts/node_seed.py:114-168`, `:205-332`, `:333-362`). The rows the probe cannot
drive are the rows the table answers NO on — there is no `--resume`/`--upgrade`
operation flag, no `expected_generation` comparison and no credential authority in
the tree to call (the absence measurements in the Actor facet).

ch:trace row=P5G-20 spec=docs/handbook/OUTLINE.md#node-side-modules wave=none:serial-worker test=tests/test_p5g20_provisioning_lifecycle.py doc=docs/handbook/chapters/M1-provisioning.md prompt=none:ephemeral-brief evidence=docs/audits/p5g20-provisioning-generations-2026-11-26.md witness=none:offline-deterministic-vector-no-live-node verdict=none:foreman-verifies-and-closes commit=none:worker-commit memory=none:foreman-writes

### III.M1.S7 — Bootstrap network and dependency reachability (P5G-21)

This is a **target contract**, not a claim that a firewall, offline installer, or
memory replication is implemented. Source inspection is pinned to code-factory
commit `49f62e597dd0a4c95fbe97d474b100224f3d7e82`: the measured surfaces are
`scripts/project-node.sh` (layer 00 and Go probe), `scripts/install-go.sh`,
`scripts/install-node.sh`, `scripts/harness/install-hermes.sh`,
`scripts/install-gitreins.sh`, `scripts/bunker-provision.sh`, and
`specs/NODE.md`. These pins describe repository source, not a live node or a
version of Crier, DuckBrain, a package index, or a firewall.

Actor: The controller declares and approves the phase-specific network policy and artifact manifest; the node runs the checks and the controller independently verifies receipts. The network operator enforces the policy; neither a URL in configuration nor a successful health check proves enforcement.
Data shape: Each dependency record contains phase, purpose, exact approved destination and port or local artifact identifier, immutable version and expected digest where applicable, and a non-secret evidence reference. A manifest must enumerate transitive packages and source revisions; credentials are file references, never payloads or logs. Runtime service addresses are deployment-specific, not universal hostnames.
Ordering: Approve the manifest and policy before bootstrap; establish bus membership before workspace, verify artifact bytes before use, then verify each required dependency from the actual node execution context before admission. Switch to the narrower runtime policy only after bootstrap; recheck effective policy and service reachability at that boundary.
Failure behavior: Deny undeclared egress; missing, unreachable, mismatched or unverified required dependencies block the affected stage and admission. A health response alone is not proof of package availability, memory synchronization, or policy enforcement. Do not silently fall back to public internet or report an unmeasured leg as passing.
Recovery rule: Preserve the failed stage and non-secret diagnostic; restore the approved route or supply a verified artifact, then retry the failed idempotent stage under the same approved manifest. A changed destination, artifact, digest, or policy requires renewed approval and revalidation; never reuse stale reachability evidence as a fresh check.

| Phase / purpose | Permitted destination or offline material | Required proof before proceeding |
|---|---|---|
| bootstrap / bus | Exact approved Crier endpoint | Node-context health and authenticated bus operation; preserve bus-before-workspace ordering |
| bootstrap / artifacts | Exact approved artifact hosts or an approved local bundle | Manifest pin and digest verified before execution; all transitive dependencies present |
| bootstrap / workspace | Exact approved repository endpoint or verified pinned local repository snapshot | Verify repository identity and revision before use |
| runtime / control | Exact approved Crier and inference gateway endpoints | Node-context authenticated operation and effective policy verified |
| runtime / memory | Exact approved DuckBrain endpoint, or approved durable offline transfer | Namespace-scoped write and independent readback at the controller; reconcile before claiming a shared view |
| runtime / dependencies | Approved local sealed cache or explicitly approved runtime dependency endpoint | Offline build from cache or actual dependency resolution through the approved endpoint |
| either / other | No undeclared destination | Deny; no implicit fallback |

Offline material is not a blanket bypass: it must be staged into a persistent
mount, verified against the manifest, and cover the full dependency closure. A
cache miss blocks that operation; offline memory writes remain pending until
transferred and independently read back, rather than being called synchronized.
The offline alternative is a target design, not a claim that current installers
support it. Runtime endpoints are not automatically authorized during bootstrap,
nor are bootstrap package hosts automatically authorized at runtime.

**Measured source boundary.** At the pinned commit, layer 00 probes configured
Crier `/health` by GET and `https://pypi.org/simple/` by HEAD, requiring HTTP 200;
it does not prove the rest of this policy. The Go installer fetches a pinned
archive with `fetch_verified` and also probes the configured Go proxy; the Node
installer uses a verified archive. The Hermes and GitReins installers invoke pip
with version pins, not a complete digest-locked transitive bundle in these cited
calls. The provisioner probes DuckBrain namespace HTTP status (including 404),
not a write/readback synchronization. Thus offline bootstrap, full egress
restriction, dependency closure and shared-memory convergence remain UNVERIFIED.
A PyPI preflight failure also means the current unmodified layer 00 cannot be
claimed to support a fully offline run, even when local artifacts exist.

The deterministic validation artifact is the table above. From the repository
root run `python3 tests/test_p5g21_network_contract.py`: it parses that table,
checks every expected row, and tests both a positive vector and negative vectors
(removing an allowlist restriction and the memory readback). It validates the
specified contract only, not deployed enforcement or live reachability.

ch:trace row=P5G-21 spec=docs/handbook/OUTLINE.md#node-side-modules wave=none:sync-lane-inline test=tests/test_p5g21_network_contract.py doc=docs/handbook/chapters/M1-provisioning.md prompt=none:ephemeral-brief evidence=none:deterministic-vector-in-test witness=none:offline-deterministic-vector-no-live-node verdict=none:foreman-verifies-and-closes commit=none:worker-commit memory=none:foreman-writes

### III.M1.S8 — Evidence custody and retention (P5G-25)

This is a **target contract**, not a claim that an evidence resolver, a retention-index
enforcer or a Bunker-loss recovery path is implemented. Source inspection is pinned to
code-factory commit `42b4ee61420aa36e886f13f16c3bebd5cd941f6e`: the measured surfaces are
Part I §1.9.7a and §1.9.8 (`docs/handbook/parts/I-system-arrangement.md`), Part IV
§IV.2.8, §IV.5.2 and the artifact register (`docs/handbook/parts/IV-contract-register.md`),
Part VI §35.1 (`docs/handbook/parts/VI-failure-risk.md`), and the III.M3
(`docs/handbook/chapters/M3-repository.md` — its §17.4 defines the evidence reference,
receipts, holds and loss recovery this subsection synthesizes for the provisioning
controller) and III.M4 board chapter (`docs/handbook/chapters/M4-board.md`). The pin
covers repository source only — no external forge, Bunker host, object store or
gitreins/boardctl binary version is pinned by it.

The question this subsection answers (CF2A-01, source finding P5-B-27): how can a fresh
controller resolve and authenticate every evidence reference after Bunker loss, and what
retention rule prevents accepted evidence from being deleted?

Actor: The evidence service owns content-addressed custody: it refuses `DIGEST_MISMATCH` on store, never replaces stored bytes and signs `cf.evidence-receipt.v1` receipts under `CF2A-EVIDENCE-1` (M3 §17.4); the publisher acquires the non-expiring retention hold before the reference is written; the evidence owner — the foreman acting through the board (M4 §10) — is the only actor that may sign a tombstone or supersede accepted evidence; the fresh controller resolves, re-verifies and repairs but never mints, re-derives or deletes; and the local resource agent alone executes deletion, after the §1.9.8 cleanup conditions hold. No actor authenticates evidence by where the bytes were found — only by what they hash to.
Data shape: An evidence reference is a content address, `cas+sha256://<project_id>/<64-lowercase-hex>`, naming immutable bytes (M3 §17.4) together with its phase subject — `staged`, `source`, `integrated`, `publication` or `closure` (§IV.5.2) — and the digest of its signed receipt; the digest is the identity, so any byte-identical copy resolves to the same evidence. Accepted evidence is the `publication`/`closure` subject `{commit_oid, tree_digest}`: the accepted object lives as git objects at the authoritative remote, the graded run as a run-id-bound evidence run (`--evidence-run-id`, M4 §6/§11) and the closeout in the in-repo board record; storing requires two verified copies in distinct failure domains with at least one controller-readable after Bunker destruction (M3 §17.4). Backups are `cf.evidence-backup.v1` manifests whose own digest lives in an independent signed receipt under `CF2A-BACKUP-1` (VI §35.1), never inside the manifest itself.
Ordering: Write order is object → hold → reference: bytes durable in two distinct failure domains first, the replicated receipt issued only after the service re-reads and hashes both copies, then the non-expiring retention hold, then the reference that names the digest (M3 §17.4); a closeout binds `--evidence-run-id` only afterwards (M4 §6/§11). Read order on a fresh controller is reference → copy → readback → admit: read a surviving copy, re-read and hash the bytes, verify the signed receipt, re-prove accepted-object ancestry on a fresh fetch (§IV.5.2 publication readback), and only then admit; exact digest readback and signed receipt verification are required even on HTTP 200.
Failure behavior: A copy whose digest readback differs is refused — `DIGEST_MISMATCH`, the bytes named and never admitted, and the retention-index entry never deleted. A reference with no surviving controller-readable copy is `EVIDENCE_UNAVAILABLE`: it blocks closure instead of leaving it silently complete, raises the incident, forbids synthesis, and stays UNVERIFIED until restore (M3 §17.4). `PUBLICATION_DRIFT` (§IV.5.2) refuses a rewritten accepted object. An age-only reaper never removes rooted evidence, and removing rooted evidence without an owner-signed tombstone, a verified backup and the elapsed grace is refused (fail closed). A commit message or a chat claim is never resolution proof (M4 §10).
Recovery rule: After Bunker loss the fresh controller re-resolves every reference from the surviving copies — content addressing makes a byte-identical survivor the evidence of record — verifies each receipt, re-proves accepted-object ancestry on a fresh fetch, repairs the lost replica from the verified survivor, and rebuilds the retention index from durable records; restore checks all bytes, receipts, holds and board markers before scheduling resumes (M3 §17.4). The retention decision is the second table below: the non-expiring hold bars deletion until the owner signs a tombstone, the grace elapses and a verified backup receipt exists; both deletable vectors require that verified backup, so neither accepted evidence nor the last copy of anything is ever destroyed (M3 §17.4, §1.9.8).

The resolution decision after Bunker loss is tabulated so it can be checked without a
Bunker. The copy column reads a surviving controller-readable copy outside the lost host
(authoritative remote object, out-of-Bunker replica or backup store); the readback
column is the recomputed SHA-256 of those bytes compared against the reference; the
verdict is the admission state and the action binds the controller. These vectors
describe the contract, not a deployed resolver.

| case | surviving copy | digest readback | verdict | controller action |
|---|---|---|---|---|
| copy_verified | yes | exact digest readback | authenticated | admit the survivor as the evidence of record under the same digest; re-verify the signed receipt; the non-expiring hold carries over; repair the lost replica from this survivor |
| copy_corrupt | yes | digest mismatch | refused | quarantine the bytes and name the mismatch (`DIGEST_MISMATCH`); never admit them; never delete the retention-index entry; fetch the other failure domain's copy or restore from backup |
| no_copy | no | not computable | unverified | raise the incident and block every closeout binding the reference (`EVIDENCE_UNAVAILABLE`); never synthesize content; restore only through the `cf.evidence-backup.v1` manifest and its independent signed receipt |

The retention decision is tabulated separately; every vector assumes
`protected_path = 0` (a protected-path match refuses deletion outright, §1.9.8).
`tombstone_signed` marks the owner-signed tombstone that is the only release path for a
rooted hold; `backup_verified` marks a verified backup receipt for the object's current
version; `grace_elapsed` means the tombstone's 30-day grace for rooted evidence, or the
90-day minimum retention for unreferenced failed-run evidence, has passed. Deletion
requires no live hold, that verified backup and the elapsed grace together — exactly two
vectors permit it, and both require the backup, so no deletion can ever destroy the
last copy. These vectors describe the contract, not a deployed reaper.

| case | hold_live | tombstone_signed | backup_verified | grace_elapsed | delete_allowed |
|---|---|---|---|---|---|
| accepted_rooted | 1 | 0 | 1 | 0 | 0 |
| accepted_tombstoned_no_grace | 1 | 1 | 1 | 0 | 0 |
| accepted_released_no_backup | 0 | 1 | 0 | 1 | 0 |
| accepted_released_ready | 0 | 1 | 1 | 1 | 1 |
| unrooted_unexpired | 0 | 0 | 1 | 0 | 0 |
| unrooted_no_backup | 0 | 0 | 0 | 1 | 0 |
| unrooted_ready | 0 | 0 | 1 | 1 | 1 |

**Measured source boundary.** At the pinned commit the contracts above are specified but
their enforcers are not shipped by this repository: nothing in `scripts/` answers
`cas+sha256://` storage, keeps a retention index or hold registry, signs tombstones or
verifies `cf.evidence-backup.v1` manifests, and `scripts/board_evidence_check.py` is a
census report, not a gate (M4 §7). The gitreins evidence-run history and the external
`boardctl` binary are surfaces the contract depends on but does not implement, and a
worker-local or untracked history path is never an accepted reference (M3 §17.4);
`scripts/land-node-branch.sh` proves ancestry for pushed objects and neither resolves a
lost host nor enforces holds. Resolution after Bunker loss, cross-failure-domain
replication, hold enforcement, tombstone release and restore are therefore
TARGET-UNIMPLEMENTED / UNVERIFIED; the tables above are checked for internal consistency
only.

The deterministic validation artifact is the pair of tables above. From the repository
root run `python3 -m unittest discover -s tests -p test_p5g25_evidence_custody.py -v`:
it parses both tables, checks every vector, cross-checks each verdict against the rule
it tabulates, and runs negative controls (lifting the accepted-evidence hold bar,
blocking the only sanctioned deletion, deleting without a verified backup receipt,
authenticating corrupt bytes, silently authenticating a lost reference, and re-arming an
age-only reaper). It validates the specified contract only — not a deployed evidence
service, hold registry or restore path.

ch:trace row=P5G-25 spec=docs/handbook/OUTLINE.md#node-side-modules wave=none:serial-worker test=tests/test_p5g25_evidence_custody.py doc=docs/handbook/chapters/M1-provisioning.md prompt=none:ephemeral-brief evidence=none:deterministic-vector-in-test witness=none:offline-deterministic-vector-no-live-bunker verdict=none:foreman-verifies-and-closes commit=none:worker-commit memory=none:foreman-writes

## 6. Contracts in and out

M1's canonical edges are CT-22 (enrollment/registration) and CT-23 (Bunker
provisioning/exec). Part IV §IV.2.4 retires M1-C1/M1-C2 to coverage-import aliases.
The following citations describe legacy source coverage, not target qualification.

| ID | Peer | Direction | Producer `file:function` | Consumer `file:function` | State |
|---|---|---|---|---|---|
| CT-22 | crier | out | **Normative target:** the authority/controller consumes the single-use tuple-bound `enrollment-grant.v1` reference, creates `registration_id` and the class-`crier` credential reference, while the Crier registrar is the only actor that admits `register.v1`, allocates `node_id` and `registration_generation` and returns that reference; the node then emits the CT-22 outer `cf2a.v1` / body `register.v1` request at `POST /v1/factory/registrations` and proves a verified signed bus read before scheduling. **Implementation coverage:** no in-repo producer was measured — `bunker-crier-connect.sh` only stages `$HOME/.node/crier.json` and probes the inbox via `node-bus-worker.py --check` (`:13`, `:33`, `:53`, `:114-118`); it does **not** issue the registration request or write `auth/crier.token` (B06). **Neither `node_identity.py` (`:50-107`, merges/replaces local JSON) nor `node_gateway_auth.py` (`:70-162`, writes dashboard basic-auth + a password file) registers an agent** (B03); this measured absence is tracked as CF-276 and is not a gap in the target contract. | crier `internal/registry/handler.go:598` `HandleRegister` (legacy implementation coverage) and `:613` `HandleRegisterByID` (legacy implementation coverage) — target contract is CT-22 `register.v1` at `/v1/factory/registrations` | **UNVERIFIED** — the token/registration exchange was not re-run; the implementation producer is absent from the measured in-repo surface, while the normative actor and wire are specified above |
| CT-23 | bunker daemon | out | `lib.sh:107` `bunker_exec` | external public CLI/protocol | UNVERIFIED — legacy short-call observations lack a version-bound target qualification record |

## 7. Verification

| Check | Command | Expected | Last run | Result |
|---|---|---|---|---|
| shell parse | `for f in scripts/bunker-crier-connect.sh scripts/bunker-provision.sh scripts/bunker-server-install.sh scripts/node-create.sh scripts/verify-node.sh scripts/install-node.sh; do bash -n "$f"; done` (the three bunker scripts enumerated explicitly — this is the same set the earlier `bunker-*.sh` glob matched) | exit 0 | 2026-11-07 | PASS |
| python compile | `python3 -m py_compile scripts/disk_floor.py scripts/node_identity.py scripts/node_gateway_auth.py scripts/node_seed.py scripts/node_seed_drift.py scripts/node_env.py scripts/node_freshness.py scripts/deploy_key.py scripts/gomodcache.py scripts/node_hygiene.py` | exit 0 | 2026-11-07 | PASS |
| disk floor unit | `python3 tests/test_disk_floor.py` | 12 tests pass | 2026-11-06 | **PASS** (rc 0) |
| credential / runtime / cache / footprint / reap battery | `python3 tests/test_node_provisioning.py` | 23 tests: 0644 key refused, HTTPS remote refused, public key refused, rotation gated, per-host config merge, node pin read back, wrong digest installs nothing, lying binary fails, sealed cache builds with `GOPROXY=off` and refuses to grow, footprint components exact, orphan reap spares live ids and symlinks | 2026-11-07 | **PASS** (rc 0; `MEASURED shared GOMODCACHE 2097910 bytes; sealed rebuild added 0 bytes`) |
| layer wiring (10/40/00) | `bash tests/selftest.sh` §58 | `PASS tool:node — $HOME/node-toolchain/current/bin/node (v22.22.3)`, `PASS repo_key` + `PASS repo_key:config`, a 0644 key → `FAIL repo_key` **and** `FAIL repo_clone — not attempted`, `PASS footprint` / `PASS footprint:floor` | 2026-11-07 | **PASS** (fixtures only) |
| **F2 legs (CREATED vs VERIFIED)** | `node-create.sh --project P --repo git@gitlab… --deploy-key K` then `verify-node.sh --agent A --server S` | the clone succeeds under the per-repo key, the repo's suite runs (node-dependent tests included), the sealed Go module cache adds 0 bytes, `VERIFY: PASS` | not run | **UNVERIFIED** — needs the real read-only deploy key and a fresh bunker node; this repo proves the mechanism, not the grant |
| gateway auth staged before the adapter | `bash tests/selftest.sh` §55 (`project-node.sh --apply --project <p> --layers 20` in a fixture home) | `PASS gateway_auth — dashboard.basic_auth present …; password in …/.node/auth/gateway.pass (mode 600, value not printed)` and the adapter's `PASS gateway_start — /api/status -> 200`; the same adapter still refuses without the block | 2026-11-07 | **PASS** (fixture only — no live node run) |
| verify-node transport (CF-224) | `bash tests/selftest.sh` §62 | the pre-fix `bf16c05` verifier has no `--transport` (`unknown arg`, exit 2) and certifies a loopback-only node `VERIFY: PASS`; this tree refuses the same fixture `VERIFY: UNVERIFIED`, PASSes `node-address`/`published-port`/`tunnel` runs with the transport named in the row, names a dead published port (`no published port for cf-fixture:10800`) without printing `000`, and grades `--transport bunker-exec` `VERIFY: FAIL (2)` | 2026-11-08 | **PASS** (offline fixtures only — no bunker, no network; `docs/audits/cf-224-verify-transport-2026-11-08.md`) |
| verify-node usage and verdict contract (CF-273) | `bash -n scripts/verify-node.sh`; `bash tests/selftest.sh` CF-063 arm and §17/§62 fixture | `--server NAME` alone is sufficient; with neither server source the script names the refusal and exits 2; the fixture proves stats 000 becomes WARN/`VERIFY: UNVERIFIED`, exit 3, while HTTP 404/500/200 are FAIL | current tree | **PASS** (offline fixtures only; no live bunker contacted) |
| staged-set validator (CF-087) | `bash tests/node-create-staged-set.sh all` | four spellings of one unstaged reference in the entry point, one arm per staged member (`lib.sh`, `disk_floor.py`, `install-node.sh`), a needed member dropped from the declared set and an unreferenced member added both exit nonzero with a named `staged_set` row, and the printed set is closed under every reference its own members carry: `STAGED_SET: PASS` | 2026-11-09 | **PASS** (offline probe, 1.1 s; the pre-fix `node-create.sh` from 23114f4 scores `STAGED_SET: FAIL (5)`) |
| spawn/staging failure diagnostics (CF-056) | `bash tests/selftest.sh` §16 (`tests/selftest.sh::cf056-spawn-staging-failure`) | a staging failure names the failed artifact and emits no later `PASS provision`; a spawn failure names a unique per-run log containing the agent id and its final diagnostic | 2026-11-10 | **PASS** (offline fixture only — no live bunker evidence) |
| host spawn-refusal class (CF-490) | `bash tests/selftest.sh` §16 (`tests/selftest.sh::cf490-host-spawn-class`) | one `FAIL host — fixture-server cannot spawn an agent: slice-limits` row, exactly one remedy line carrying `cgroup v2 swap accounting` + `memory.swap.max` + `bunker status --server fixture-server`, the log file and the final diagnostic kept verbatim, no `FAIL spawn` row and no later `PASS`; the red control runs the same arm against 70d02621 and prints only the bare `FAIL spawn` row (0 host rows, 0 remedy lines) | 2026-11-17 | **PASS** (offline fixture only — the live refusal is a transcript, not a run from here) |
| identity-file union (CF-289) | `bash tests/selftest.sh` §47 — the `CF-289-node-json-union` arms; preconditions `bash -n scripts/project-node.sh`, `python3 -m py_compile scripts/node_identity.py` | `PASS CF-289-node-json-union — identity-then-apply leaves agent/namespace/duckbrain/provisioned_by AND the ladder's keys (mode 600, exit 0)` plus the red control `PASS pre-fix 23114f4 exits 0 while deleting agent/namespace/duckbrain/provisioned_by — this arm discriminates` | 2026-11-09 | **PASS** (offline fixture only — the identity step and the ladder both run on a fixture home; no live node run) |
| certification ladder | `scripts/verify-node.sh --agent <id> --server <host>` on a live node | per-leg observation | not run | **UNVERIFIED** (needs a live node; legs documented in §11) |

**The real-host obligation (CF-348).** A provisioning module is accepted on a real host, never on a
fixture. Every row above that is marked `fixture only` certifies a MECHANISM — the real scripts
driven against a throwaway `HOME` and a stub transport — and a mechanism that has never met a host
is a claim, not a grant. The named acceptance run is this pair, in this order, against a node this
tree created:

```bash
bash scripts/node-create.sh --project <p> --repo <clone-url> --deploy-key <key-file>
bash scripts/verify-node.sh --agent <agent-id> --server <bunker-host>    # → VERIFY: PASS
```

The first command clones under the read-only per-repo key (mode 600, never in argv, injected by
`scripts/deploy_key.py`) and writes the node manifest; the second re-measures what that manifest
claims, leg by leg, as listed in §11. The acceptance evidence for any provisioning row is the second
command's `VERIFY: PASS` line with the node named, plus the first command's exit 0, quoted in the
row's `evidence` field. A fixture run may be quoted there only as `fixture only`, which is not
`PASS` — a passing repository self-test is not proof that a requirement is accepted
(`docs/ACCEPTANCE-PLAN.md`). On the day this paragraph was written the pair had not been run: the
F2 row and the certification-ladder row above read `UNVERIFIED`, and `tests/harness-node-e2e.sh`
states in its header that its live-node slice is unverified too. A row whose live leg still reads
`UNVERIFIED` cannot be closed as accepted; the honest close is the board's deferred record
(`deferred: true` with a `defer_review_by` date, read by `scripts/board_read.py`), never a PASS line
on fixture evidence.

**Cold-bootstrap specification proof (P5G-04).** Run from the repository root;
the first command prints `0` (and grep exits 1 for no match), the second prints the
CT-22 and A5 actor/registration rows, the third prints the IV register fixture and
the M1 CT-22 row, and the fourth prints A5 including both failure states and resume
identity. Line numbers in the output are navigation aids, not asserted values.

```bash
forbidden='named spec'; forbidden="$forbidden gap"; grep -c "$forbidden" docs/handbook/chapters/M1-provisioning.md
grep -nE 'authority/controller.*CT-22.*register[.]v1' docs/handbook/chapters/M1-provisioning.md
grep -nE 'cf2a[.]v1.*register[.]v1' docs/handbook/parts/IV-contract-register.md docs/handbook/chapters/M1-provisioning.md
grep -F '| A5 | Bus membership:' docs/handbook/chapters/M1-provisioning.md | grep -E 'ENROLLMENT_FAILED|DEGRADED|operation_id|manifest_digest'
```

## 8. Metrics

**RED — none (absence-proved).** No provisioner script exports counters, gauges or
histograms — `grep -nE 'prometheus|Counter|Gauge|Histogram|/metrics' scripts/bunker-provision.sh
scripts/disk_floor.py scripts/verify-node.sh scripts/node_env.py scripts/node_freshness.py scripts/node_gateway_auth.py scripts/node_gateways_merge.py scripts/node_hygiene.py scripts/node_identity.py scripts/node_seed.py scripts/node_seed_drift.py scripts/bunker_config_gen.py
scripts/node-create.sh scripts/bunker-crier-connect.sh scripts/bunker-server-install.sh` → 0 matches.
Provisioning rate, refusal rate and per-leg latency are answerable only by reading the log.

## 9. Log lines (verbatim)

**Scope (B09, measured).** `grep -cE '\b(ok|bad|warn|note|say)\s+"' scripts/bunker-provision.sh scripts/verify-node.sh` = **128 + 52** helper call sites at the current tree. The warning inventory below covers every verifier warn site; the broader helper count is not a claim that every PASS/FAIL/NOTE site is tabulated here. The current tree has 7 verifier warn statements (10 emitted branches).

| Level | Line | Emitted when | Kind |
|---|---|---|---|
| — | `  PASS  %s — %s` / `  FAIL  %s — %s` (`lib.sh:6-7`) | every provisioner row | descriptive (see M0 F0-4) |
| — | `  FAIL  reach:%s — %s` | an unreachable crier URL | evidentiary |
| — | `installed under \$HOME/.node/auth at mode 600: <file>=600` (`bunker-provision.sh:417`) | `--apply` credential row | evidentiary — the node reports each installed file mode; any non-600 mode is a FAIL (CF-214) |
| — | `RESULT: FAIL` (`verify-node.sh:76`) | the `agent_alive` leg fails early (before the terminal `VERIFY:` forms) | evidentiary — an early-branch failure that exits 1, distinct from `VERIFY: FAIL (N)` (B24) |
| — | `VERIFY: PASS` / `VERIFY: FAIL (N)` / `VERIFY: UNVERIFIED — …` (`verify-node.sh:502-510`) | ladder exit | evidentiary |

## 10. Failure modes, indications and recovery

| Failure | Presents as | Distinguished from | Recovery |
|---|---|---|---|
| Missing `lib.sh` | named missing-library refusal before checks execute | a measured check failure | restore the repository-owned scripts/lib.sh, then rerun check; the old undefined-helper diagnostic is superseded (P5-B-40) |
| Credential mode mismatch or bundle residue | `FAIL auth — installed but not mode 600: <file>=<mode>` or `FAIL auth_bundle — could not delete …` | a measured 0600 install with both copies deleted | fix the node permissions or cleanup path; re-run `--apply` (CF-214) |
| Unknown explicit role | `FAIL disk-floor: unknown role …`, exit 2 (`disk_floor.py:123-125`, `:169-171`) | an absent role (which defaults to worker) | pass a valid role or drop the flag (F1-2) |
| Gateway auth block absent at layer 20 | `FAIL gateway_start — refused: a public bind needs dashboard.basic_auth in ~/.hermes/config.yaml — block absent` from the adapter | a staged block — `project-node.sh` layer 20 runs `node_gateway_auth.py` before the adapter and prints `PASS gateway_auth — dashboard.basic_auth present …` (CF-150) | re-run `project-node.sh --apply`; a `dashboard` block that carries no **direct-child** `basic_auth:` stays a counted FAIL (producer exit 2, file left byte-identical) and needs a human. The structural rule (CF-292, tightened in round 2) is the indentation the consumer gate parses: the block is the run of indented, blank and comment lines after `dashboard:`, ending at the first column-0 key, and `basic_auth:` counts only at the block's **child indent** — so a `basic_auth:` under a sibling top-level key is *not* protection (it used to be certified by an eight-line window), a `basic_auth:` under one of dashboard's own child keys (`dashboard.child.basic_auth`) is *not* protection either (the first CF-292 fix still accepted any indented line), and a direct one passes however deep it sits (permanently pinned by `tests/test_node_gateway_auth.py`) |
| Unreachable port, or no transport to it | exit 3 `VERIFY: UNVERIFIED` naming the transport it could not use — `no published port for cf-node:10800`, `no tunnel endpoint …`, `no route from this host to …` (`verify-node.sh:217-228`) | a measured **non-200** through a working transport (FAIL, `:229`), and a probe that never left the node (`--transport bunker-exec`, a counted FAIL at `:198-201`) | read the `transport` row and declare a path the control host can take: `--transport published-port` or `--transport tunnel`, each with `--transport-address HOST:PORT` (CF-224) |
| `--destroy` without `--yes` | `refusing to destroy without --yes (would remove agent $AGENT on $SERVER)`, exit 2 (`:552`) | an authorised destroy | pass `--yes` and a non-empty `--agent` (`:553` also refuses an unset AGENT) |
| Deploy key readable by group/other | `FAIL repo_key — … mode 0644 — group/other can read it (chmod 600)` and, with no clone yet, `FAIL repo_clone — not attempted — the declared deploy key is unusable (see repo_key)` | a working key (`PASS repo_key — … mode 600`) | `chmod 600` the key and re-run; `node-create.sh --deploy-key` refuses it before spawning anything |
| Shared module cache writable or drifted | `FAIL modcache_seal — N writable path(s)` / `FAIL modcache_manifest — ±N bytes since seal` | a sealed cache (`PASS modcache_seal — … read-only (no write bits, owner included)`) | `gomodcache.py seal` on the prewarm host; a node must never write the shared cache |
| Footprint above the floor or the working room | `FAIL footprint:room — X required (Y + 2048 MiB working room) > Z free — short S` / `FAIL footprint:floor — … exceeds the N GiB floor` | a footprint with headroom (`PASS footprint:room — … headroom …`) | reap (`node_hygiene.py reap`, `reclaim_disk.py run`) or move the node; admission refuses before the host fills |
| `node.json` present but not a JSON object | `FAIL manifest — <path> is not a readable JSON object (…); left untouched` and `NODE: FAIL (1)` | a first run with no file at all (layer 90 writes a fresh document) | inspect or restore the file; the ladder refuses rather than replacing a document whose keys it cannot read (CF-289) |
| Orphan homes/keys on the server | `bunker-server-install.sh --check` classifies the server-reported counts, and the exit status is the verdict (CF-495): all-zero counts print `PASS residue — 0 orphan users, 0 orphan homes, 0 orphan keys, 0 stale linger entries (server-reported)` then `RESULT: PASS`, exit 0; **any non-zero count** prints `FAIL residue — N orphan users, N orphan homes, N orphan keys, N stale linger entries (server-reported)` followed by the reap hint (`node_hygiene.py reap (CF-003)`; `BUNKER_HOMES_DIR`/`BUNKER_KEYS_DIR` name the server-side directories accessible from the control host) and ends `RESULT: FAIL (N)`, exit 1; an unparseable status block stays `WARN residue — server-reported counts could not be parsed`, exit 0 | zero server-reported counts (`PASS residue`, exit 0); an unparseable status block is residue **unmeasured**, not clean — it stays a WARN and never fails; for the filesystem reaper, `PASS orphans — none — … live entries kept` | `--check` reports the bunker server's status counts only. Reap with `bunker-server-install.sh --reap-orphans` / `node_hygiene.py reap` (CF-003), with `BUNKER_HOMES_DIR`/`BUNKER_KEYS_DIR` naming the server-side directories accessible from the control host, then re-run `--check` until it returns `RESULT: PASS` (exit 0); while any count is non-zero the run exits 1, so a leaking host cannot pass a status-reading check. For an unparseable block, inspect `bunker status --server <name>` first. Reaper output remains `FAIL orphans — N orphan(s) would be reaped …` or `PASS orphans — reaped N …`. Generic `--apply` is an explicit unsupported refusal |
| Target server cannot land a per-agent slice | `FAIL host — <server> cannot spawn an agent: <stage>; log=…; final diagnostic: bunker: spawn agent: internal: … failed at stage slice-limits: containment landing did not converge within N reads: containment landing: memory.swap.max = "max", want "0" (bar swap)`, followed by exactly one remedy line, exit 1 (`node-create.sh`, CF-490) | a factory-side refusal — quota exhausted or a transport error keeps the plain `FAIL spawn — failed; log=…; final diagnostic: …` row, and a *staging* failure keeps its own `FAIL staged`/`FAIL provision` rows (CF-056) | enable cgroup v2 swap accounting on the target host so `memory.swap.max` can be set to 0 (a host-owner step: nothing in this repo does it), then preflight with `bunker status --server <name>`; the `within N reads` budget is not a flake counter — the refusal is deterministic, so a retry is wasted. Fixture `tests/selftest.sh::cf490-host-spawn-class`; live transcript `docs/audits/code-factory-CF-490-2026-11-17.md` |

## 11. Limits and margins

- The probe is staged via `bunker cp` then `bunker exec` (`bunker-provision.sh:225-226`), not
  inlined — an inlined heredoc shipped literal backslashes and reported a fully-provisioned node
  as empty.
- Every `bunker exec` call in the probe runs under `timeout 45`/`timeout 60` (`:187`, `:225-226`).
- **Layer 20 stages the block its adapter gates on (CF-150), in this order.** `project-node.sh`
  creates `$HOME/.node/auth` mode 700, runs
  `python3 "$HERE/node_gateway_auth.py" "$HOME/.hermes/config.yaml" "$HOME/.node/auth/gateway.pass"`
  — the password is generated on the node, written at mode 600, never printed and never in argv —
  and only then invokes `harness/install-$HARNESS.sh --apply`, whose `gateway_start` row is the
  gate. An existing **direct-child** `basic_auth` block is left untouched (a re-run changes nothing); a
  `dashboard` block that carries no direct-child `basic_auth:` is a counted FAIL row and is not
  overwritten — the producer reads the block structurally (the run of indented, blank and comment lines
  after `dashboard:`, ending at the first column-0 key) and accepts `basic_auth:` only at the block's
  child indent, so a `basic_auth:` belonging to a sibling top-level key does not pass, nor does one under
  a child key of `dashboard` (`dashboard.child.basic_auth`, which the adapter's parse reads at depth 1
  and refuses), while a direct one passes however deep it sits (CF-292, round 2;
  `tests/test_node_gateway_auth.py`).
  `--check` reports the block read-only through the **same module**
  (`python3 "$HERE/node_gateway_auth.py" --check <config>`, delegated at
  `scripts/project-node.sh:705-743`) and FAILs when the block is absent, naming the refused bind
  (CF-395). The row keeps its "presence only — the adapter's gate is the authority" label, and the
  fallback it uses when `python3` or the module is unavailable (`tests/selftest.sh`'s empty-`PATH`
  arm is the live case) implements the same four rules rather than a looser approximation of them —
  so the standalone preflight and its own `--apply` path can no longer certify different nodes.

  **One indentation rule, three readers (CF-395).** `dashboard.basic_auth` protects the bind only
  when all four of these hold: (1) the block is the run of indented, blank and comment lines after
  a bare `dashboard:` at column 0, ending at the first non-blank, non-comment column-0 line, so
  comments and blank lines never end it; (2) the block's indentation is consistent — a line deeper
  than the mapping in force may only follow a key that opened a block (`key:` with no inline
  value), siblings share one indent, and nothing in the block is shallower than its first child, so
  a `dashboard:` whose children disagree is invalid YAML, not a pass; (3) `basic_auth:` sits at the
  block's DIRECT-child indent — `dashboard.child.basic_auth`, a sibling top-level key's
  `basic_auth:`, and a column-0 `basic_auth:` are all a different path, while a direct one passes
  however deep in the block it sits; and (4) `basic_auth` is a block mapping whose `username` and
  `password` are both non-empty string scalars — a valueless `basic_auth:`, an empty or
  quoted-empty value, and a non-string scalar such as `password: 1234` are all the gate's "empty
  value". The three readers are the producer `scripts/node_gateway_auth.py` (whose `--check` mode
  prints the verdict in the gate's own vocabulary), the standalone preflight
  `scripts/project-node.sh --check` (which delegates to it), and `check_public_bind_auth` in
  `scripts/harness/install-hermes.sh` (which authorises the bind and stays the authority whenever
  they disagree); `tests/gateway_auth_parity.sh` holds every shape the contract names identical
  across all three — and across the shell fallback both as its own helper and as the row that
  reaches it when the producer is absent — by comparing their verdicts rather than asserting a
  list, and each rule is pinned in `tests/test_node_gateway_auth.py`.
- **Certification ladder** (`verify-node.sh`, **510 lines** at this tree — the current source includes argument/server resolution, transport validation, the named-transport rows below step 1 and the terminal verdict precedence):
  - `:53-68` **port validation (CF-270)** — `--port` is validated **before any use**: a digit test (`:53-56`, `case "$PORT" in ''|*[!0-9]*)`), a 5-digit length cap (`:59`, `[ "${#PORT}" -le 5 ]`), then two `verify-node: --port must be digits 1-65535 (got: …)` → exit 2 refusals (`:60-63`; and `:65-68`), with a base-10 re-expansion `PORT=$((10#$PORT))` at `:64` between them. A non-digit `--port` is refused here and no longer interpolates into the remote `bash -lc` shell.
  - `:73-121` **transport validation (NEW legs, CF-224)** — `--transport` is one of `node-address` (default), `published-port`, `tunnel`, `bunker-exec` (`:75-81`, anything else prints the accepted set and exits 2); `published-port`/`tunnel` **require** `--transport-address HOST:PORT` (`:84-88`), split into `T_HOST`/`T_PORT` (`:89-93`), and the port carries the same digit/1-65535 rule as `--port` (`:100-115`); an address with a transport that does not use one is refused (`:117-120`). `NODE_TRANSPORT`/`NODE_TRANSPORT_ADDRESS` (read at `:30-31`) are the spawn-path form; flags win.
  - `:135-141` `agent_alive` — `bunker exec … echo ALIVE $(hostname)` must return `ALIVE*`; on
    failure `:140` prints `RESULT: FAIL` and exits 1 **before** any terminal `VERIFY:` form.
  - `:163-192` **transport rows (NEW leg, CF-224)** — the transport in force is printed as its own
    `PASS transport — <name> <host>:<port> …` row before the probe, so a run cannot be read as a LAN
    check when it was not one: `node-address` prints the `hostname -I` address (`:180-182`) and
    **refuses** a loopback one (`:173-178` — a probe to `127.0.0.1` from here measures the control
    host), the two declared transports print their endpoint from the flags (`:185-188`), and
    `bunker-exec` states up front that the probe will not leave the node (`:189-190`).
  - `:194-237` `gateway_reachable` — the probe always runs on the control host, in this shell's own
    process tree. `--transport bunker-exec` is a counted **FAIL** naming the loopback code it
    measured (`:198-201`), never a PASS. A 200 prints `$url -> 200 (transport: <name>)` plus the
    `auth_required:true` gate (`:209-212`); `000` from a working transport is a named WARN that also
    sets UNVERIFIED — `no published port for cf-node:10800`, `no tunnel endpoint …`, `no route from
    this host to …` (`:217-228`) — and a **non-200** answer stays a FAIL (`:229`). No row prints a
    bare `000` any more (CF-224 criterion 4).
  - `:239-266` `unauth_refused` — `/api/system/stats` must return 401/302/403, never 200; a `000`
    with no transport is a WARN that sets UNVERIFIED and names the transport (`:247-259`).
  - `:267-279` `artifact_digest` — sha256 of the staged artifact compared node-vs-host, only when
    `--artifact` is given.
  - `:280-318` `checkout_freshness` — `node_freshness.py` measures branch/HEAD/ancestor/lag; default
    maps PASS→PASS, drift/dirty→FAIL, unmeasurable→WARN; `--strict-freshness` promotes
    unmeasurable→FAIL. **Asymmetry (B05):** the checkout unmeasurable case prints `warn` at `:312`
    **without calling `unverified()`**, so the gate can still finish `VERIFY: PASS` (exit 0) with an
    unmeasured checkout. The seed leg (below) does call `unverified()`, which is why a
    seed WARN yields `VERIFY: UNVERIFIED` (exit 3) but a checkout WARN does not — a false-green path
    when freshness is an acceptance condition and `--strict-freshness` was not passed.
  - `:319-387` `seed_drift` — `node_seed_drift.py` re-runs the seeder's own check; PASS→PASS,
    drift→FAIL, unmeasurable→WARN **which sets UNVERIFIED, not PASS** (`unverified "seed_drift: …"`
    at `:381`, CF-291); `--strict-seed` promotes unmeasurable→FAIL.
  - `:388-494` `harness_identity` — the manifest's harness name/version re-measured on the node
    (CF-006); an unmeasured version is WARN + UNVERIFIED.
  - `:495-504` precedence — `VERIFY: FAIL (N)` at `:496` (exit 1), `VERIFY: UNVERIFIED — …` at
    `:500` (exit 3), `VERIFY: PASS` at `:504` (exit 0). FAIL wins over UNVERIFIED; UNVERIFIED (with
    the leg name) is distinct from FAIL ("nothing is broken and nothing is proven — CF-224").

## 12. Cross-references

- F2 PROVISIONING AND CERTIFICATION is the primary flow this module owns. The CF-003 legs sit on
  it: the per-repo deploy key is a **precondition** of the repo leg (layer 40), the Node runtime and
  the sealed module cache are **provisioning** of layer 10, and the footprint row is the **admission**
  half of layer 00. CREATED still means `node-create.sh` returned `NODE CREATED`; VERIFIED still means
  `verify-node.sh` returned `VERIFY: PASS` — the new legs do not blur that line, and a fixture run
  (§58) is explicitly not a certification.
- M0 SHARED CONTRACT supplies `require_disk`/`have`/`bunker_exec`.
- M3 REPOSITORY owns the seeded clone this module creates.
- M5 HARNESS owns the harness the provisioner certifies.

## 13. Evidence of record

- Code read: `bunker-provision.sh:38-46, 95-123, 147, 175-249, 354-358, 424-495, 518-533, 550-611`,
  `disk_floor.py:40-44, 136-167`, `verify-node.sh:22-510`, `node_identity.py` (full),
  `node_seed.py:43-44, 114-164, 205-333, 373-394`; settings surfaces of `node_env.py`,
  `node_seed_drift.py`, `node_freshness.py`, `bunker_config_gen.py`.
- **CF-003 slice, read and re-measured 2026-11-07:** `scripts/deploy_key.py` (whole file),
  `scripts/install-node.sh` (whole file), `scripts/gomodcache.py` (whole file),
  `scripts/node_hygiene.py` (whole file), `scripts/node-create.sh` (staged set `:31-40`, key
  preflight `:95-113`, injection `:160-185`, provision env `:190`), `scripts/project-node.sh`
  (layer 00 footprint `:242-260`, layer 10 node `:390-424`, layer 10 `go:modcache` `:488-505`,
  layer 40 `repo_key` `:853-889`, `core.sshCommand` `:916-925`), `scripts/bunker-server-install.sh`
  (`:60-89`), `tests/test_node_provisioning.py`, `tests/selftest.sh` §58.
- `docs/UNIT-MAP.yaml:26-77` (M1 S1–S5).
- **CF-289 slice, read and re-measured 2026-11-09:** `scripts/project-node.sh` layer 90
  (`:998-1113`, whole block), `scripts/node_identity.py` (whole file), `scripts/bunker-provision.sh`
  (`:547-568`, the identity step and its ordering after step 6), `scripts/node-bus-worker.py`
  (`:411-431`, the `node.json` consumers), `tests/selftest.sh` §47 (`CF-289-node-json-union` arms).
  The pre-fix control is the same fixture run against `git show 23114f4:scripts/project-node.sh`,
  which exits 0 and leaves `mode 600` while dropping every identity key — measured on a fixture
  home, never on a live node.
- Board rows: CF-192 (auth gate), CF-224 (unreachable = UNVERIFIED), CF-379 (zero-file seed),
  **CF-003** (deploy key + node runtime + shared module cache + footprint + orphan reap).
- **Findings:**
  - **F1-6** (new, CF-003) — the layer-40 error text already said
    `repository access failed; private repos need a deploy key`, but **no stage injected one**:
    `node-create.sh` staged eight files and copied no credential, and the control host only reached
    the private GitLab through an `insteadOf` rewrite. The message named a remedy the system did not
    implement. `--deploy-key` + `deploy_key.py` close the mechanism; the live clone remains
    UNVERIFIED in this repo.
  - **F1-7** (new, CF-003) — layer 10 graded `have node`, an ambient PATH binary, and never
    provisioned a runtime, so a node could print `PASS tool:node` for a binary it did not own (and a
    fresh node with no `node` failed 11 Go tests that shell out to it). `install-node.sh` +
    owned-path precedence fix both halves; the spec said `node: node --version read back` and was
    silent about provisioning, now stated.
  - **F1-8** (new, CF-003) — `specs/NODE.md` counted **656 MB of module cache per node** with no
    mechanism behind the number. `gomodcache.py` makes it shared and sealed, and the fixture measures
    the property: 2,097,910 bytes seeded once, **0 bytes added** by a sealed rebuild with
    `GOPROXY=off`.
  - **F1-1** (resolved by CF-214) — the provisioner now measures the node-reported mode for
    each installed auth file, fails on a non-600 result, and proves the staged bundle is deleted;
    the offline fixture covers both red arms. No live node was used for this result.
  - **F1-9** (CF-214 boundary) — the fleet skill copy is installed outside this repository; this
    chapter and the repo skill name the same commands, while the selftest treats an absent fleet
    copy as a note on clean hosts.
  - **F1-2** — unknown explicit role raises `FloorError` (`disk_floor.py:123-125`, exit 2); only an
    absent role defaults to worker.
  - **F1-3** — floor precedence read and confirmed (`:115-141`).
  - **F1-4** (carried) — an earlier citation said `disk_floor.py` is "invoked by bunker-provision.sh"; measured,
    the caller is `project-node.sh:173`. `node_seed.py`'s caller is `bunker-provision.sh:454`.
  - **F1-5** (new, B05) — the checkout leg's unmeasurable→WARN does **not** set UNVERIFIED, so
    `VERIFY: PASS` is reachable with an unmeasured checkout; the seed leg does set it. Asymmetric
    false-green path.

## 14. Wave-2 redline — review requirements (target behavior vs implementation coverage)

Per the CF2A-01 review handoff (§1.7, §2): **approved target behavior governs this chapter**; the
source locators, grep counts and test ladders in §§1–13 are implementation coverage evidence, not
authority. The normative provisioning specification — required behavior and its stable contracts —
must let a reader build the intended system independently of the current script layout
(handoff §1.7; review notes M1, user-directed change 1). Resolved architecture applied throughout:
the project foreman runs inside its Bunker; Crier is the launch/return boundary; the scheduler on
the control host records the returned response (handoff §1.1); DuckBrain is installed/integrated in
**every** Bunker and must expose the same logical project-memory data/view as the controller
(handoff §1.2); Terminal Jail is optional, **disabled by default**, and Bunker supplies baseline
protection independently of it (handoff §1.3–§1.4); Hermes is the fixed MVP harness with the exact
Hermes/Oh My Hermes build pinned, and Task Router is future/non-MVP, placed after Node and before
Harness (handoff §1.5).

**R1 — Two separate onboarding flows, each with caller and next consumer (required).**

*Flow A — new-host/Bunker onboarding* (creates a schedulable node):

| # | Step | Caller / location | Next consumer | Failure behavior |
|---|---|---|---|---|
| A1 | Admission: disk floor + footprint vs role floor | operator/orchestrator, control host (`disk_floor.py` via `project-node.sh` layer 00) | all later steps | refuse before the host fills; nothing created |
| A2 | Bunker server prep (homes/keys, orphan reap) | operator, control host (`bunker-server-install.sh`) | A3 | server-level refusal, nothing spawned |
| A3 | Agent create + per-Bunker config generate/readback | operator via `bunker-provision.sh --apply` / `node-create.sh` | A4 | partial artifacts named; destroy/retry contract below |
| A4 | Credentials issued and installed — all five classes (R4) | control host + node, per class issuer | A5–A9 | a class that fails to install blocks its dependent legs only |
| A5 | Bus membership: Crier identity + registration/token exchange, verified signed read | **Normative actor/data:** Part I §1.9.11 governs first registration: the authority consumes the tuple-bound single-use `enrollment-grant.v1`, creates `registration_id` and the class-`crier` credential reference, while the Crier registrar admits `register.v1`, allocates `node_id` and `registration_generation` and returns that reference; the node then performs CT-22 `register.v1` (outer `cf2a.v1`, target `POST /v1/factory/registrations`) and proves a verified signed bus read before it is schedulable. **Implementation coverage:** `bunker-crier-connect.sh` only stages `$HOME/.node/crier.json` and probes the inbox; no in-repo registration producer was measured (CF-276), as recorded in the CT-22 coverage row. | M2 dispatch | enrollment failure sets `ENROLLMENT_FAILED`; a failed or unproven signed bus read sets `DEGRADED` and the node is **NOT** schedulable; stage-6 private clone and other dependents do not run. Resume the last completed stage under §17.2 with the same `operation_id`, `generation` and `manifest_digest`. |
| A6 | Repo + **embedded board** checkout (the board ships inside the project repo, M4) | provisioner (M1 owns the checkout; M3 manages it afterwards) | M3/M4 | seed drift gates readiness |
| A7 | Harness install: **exact Hermes/Oh My Hermes build pin** + tools/settings | provisioner via M5 installers | M5 lifecycle | version readback required, not name-only |
| A8 | Inference access: node-scoped proxy credential + endpoint/model policy + **end-to-end inference proof** | M1 provisions; M12 owns the proxy credential chain | M5 run path | config-present-without-a-successful-request is not readiness |
| A9 | DuckBrain integration in the Bunker, same logical memory view as controller | provisioner + memory sync owner | M1–M12 memory projections | local Git-backed namespace is durable during HTTP outage; pending-sync, conflict and freshness states are read back; unsupported multi-host topology is refused |
| A10 | Readiness: certification ladder **plus effective-behavior validation** (R5); machine-readable readiness report | `verify-node.sh` | **M9 admission** — only a verified node is schedulable | CREATED ≠ CONFIGURED ≠ CONNECTED ≠ VERIFIED |

*Flow B — new-project onboarding* (introduces an application/repo to the factory): caller is the
operator on the control host; steps: scheduler project/lane row creation (`clone_lane.py` copies a
**scheduler row** with `enabled=0` — it is scheduler configuration, not a git operation, F3-2) →
actual repository checkout as a separate provisioning action (Flow A's repo leg / M1) → per-project
board init in the project repo (M4 `boardctl init`) → per-project hook/gate policy (M3
`install-gitreins.sh` + project `.gitleaks.toml`) → forge identity/credential mapping (M7). Next
consumer: **M9 admission** reads the board; **M2 dispatch** when the lanes activate. Both flows
must state who triggers each step, which component runs it, and the success/failure transitions —
an abbreviated wildcard config surface does not satisfy the contract (review notes M1, observations).

**R2 — Stable request, artifact, readiness and partial-failure contracts (required).** Request:
the complete supported config/CLI/environment interface with validation, defaults and precedence
(CLI > config file > role defaults — the documented precedence, §5), and a minimal full example
for a fresh node. Artifacts: stable schemas and postconditions — node identity, repository
location/ref, credential ownership/permissions, bus identity/token state, seed manifest/digest/
applied record, and a machine-readable readiness report with an explicit required-check list and
an unavailable-result policy. Partial failure: how failures propagate, what partial artifacts
remain, what is safely retryable (idempotent re-run vs forced reseed), what cleanup/teardown
destroys, and what evidence is required before the node becomes schedulable. Who records
successful/failed provisioning, writes durable memory and closes any board item must be assigned
to an owning orchestrator via a result/evidence contract — not invented as direct module writes
(review notes M1, change 10 and observation).

**R3 — Full Bunker provisioning list (required).** Provisioning must cover, as one normative
list: compatible Bunker CLI/daemon/profile/capabilities; the chosen execution context
(host-user / fresh image-backed / persistent container / detached unit — matched versions and
effective capabilities, not assumed containment); the **exact pinned Hermes/Oh My Hermes build**;
tools and settings; the project repo **with its embedded board**; the Crier identity; authenticated
inference access; and DuckBrain on every Bunker (review notes M1 + handoff §1.2, §3-M1). The
harness installation chain connects to M5 through a precise integration contract; Task Router is
future and outside this list.

**R4 — Distinct credential classes (required).** Five classes with separate authorities/producers, scopes,
delivery, renewal and revocation, never interchangeable: (1) forge/GitHub (app installation,
scoped tokens, deploy keys — clone/fetch vs push vs merge permissions documented separately; a
read-only deploy-key proof does not establish publication capability); (2) Crier bus
(the authority/controller creates the class-`crier` credential reference at enrollment, the Crier registrar admits `register.v1` and allocates `node_id` and `registration_generation`;
the node performs CT-22 `register.v1` and the signed-read proof); (3) Bunker-control;
(4) proxy/model access (node-scoped, preserving the control-host provider-secret boundary —
provider keys are **not** copied to workers); (5) memory/DuckBrain. Each needs issuer, secure
installation, expiry, renewal, revocation and error reporting (review notes M1, changes 4/8;
handoff §3-M1).

**R5 — Deployment-specific safe defaults, per-Bunker configuration with readback, and
effective-behavior validation before readiness (required).** No universal Bunker execution mode is
selected (handoff §1.8): the chapter must publish safe defaults/guidelines per deployment profile
and support per-Bunker Factory configuration with setup **and readback** (a written config is not
a read-back config). Before a node is declared ready, provisioning must validate **effective**
host/isolation/resource/network/storage settings and real cross-host memory, inference and repo
use — install success alone is insufficient (handoff §3-M1). This subsumes the snapshot's measured
false-green paths (F1-1 credential-mode claim, F1-5 unmeasurable-checkout PASS): the target
behavior is that no readiness verdict may rest on an unverified or unmeasured leg.

**R6 — Provisioning metrics (required).** Attempts/outcomes, stage failures and refusals by
reason, readiness results and useful step durations — each with meaning/type/unit, bounded
dimensions, an identified emitter and readout (review notes M1, change 11). §8's absence-proved
RED is current coverage only.

## 15. Normative provisioning, enrollment and readiness contract (P3-12, P3-15, P3-23)

The specified, not yet release-qualified, MVP profile is a user-space, image-backed Bunker with a persistent mounted node home. The profile supports a pinned Hermes/Oh My Hermes build, a project checkout containing the embedded board, Crier membership, node-scoped proxy access and local Git-backed DuckBrain. Kubernetes, Compose, homelab and standalone modes are not universal guarantees; each is unsupported unless it supplies the same readback and conformance rows.

| Stage | Durable input and output | Required refusal / recovery |
|---|---|---|
| admission | declared profile, role, disk floor, footprint; `profile_id` and `generation` | unknown profile, insufficient measured headroom or unreadable host state refuses before spawn |
| create | `node_id`, `project_id`, repository identity `{forge, host, owner, repo, ref}` and credential references, never credentials in the identity | duplicate `(project_id,node_id,generation)` is idempotent; conflicting generation is a compare-and-swap refusal |
| enrollment | controller principal, Bunker principal, tuple-bound single-use bootstrap reference, trust key/certificate fingerprint, Crier registration id and endpoint | §1.9.11 consumes the grant, allocates `node_id` and `registration_generation`, installs class-`crier`, then proves the signed read; missing trust, wrong project/profile, a CAS-miss `expected_generation`, expired identity or registration refusal leaves `ENROLLMENT_FAILED` with no durable identity; failed read leaves `DEGRADED` and unschedulable |
| provision | pinned artifacts and per-class credential references; seed manifest and digest | each artifact is digest-checked; partial installation records completed stages and retries only idempotent stages |
| readiness | effective readback for profile, repo, Crier, harness, proxy inference and memory; machine-readable report | any unavailable or unmeasured required leg is `UNVERIFIED`, never READY; readiness is not inferred from file presence |
| replace/remove | old generation fenced, new generation read back, revocations retained | replacement cannot inherit revoked credentials; removal preserves audit evidence and destroys only owned state |

Five credential classes remain separate: forge, Crier bus, Bunker control, inference proxy and DuckBrain memory. Each class has an issuer, scope, mode-600 file reference, expiry metadata, renewal owner, revocation operation and readback result. The controller never copies a provider key into a Bunker. `agent:self` does not grant daemon administration; every operation is checked against `(principal, project_id, bunker_id, resource, generation)` at the resource boundary.

The normative state sequence is `DECLARED → ADMITTED → CREATED → ENROLLED → PROVISIONED → CONNECTED → VERIFIED`, with `DEGRADED`, `REPLACEMENT_REQUIRED` and `REMOVED` terminal or recovery states. Only `VERIFIED` may be admitted by M9. The readiness report carries `report_version`, `node_id`, `project_id`, `generation`, per-check status and observation timestamp. A controller restart reloads the last durable state and resumes by generation; a Bunker loss fences the old identity before replacement. Acceptance cases cover an invalid credential mode, a stale certificate, a private repository with the wrong credential, an unavailable memory service with local persistence intact, and a successful restart with all identities unchanged.

The target metrics are stage attempts, refusal reasons, artifact digest failures, enrollment/readiness outcomes, effective-generation lag and step duration, with `project_id`, `profile_id` and `generation` as bounded labels. The manager owns collection and readout; a printed PASS row is not readiness evidence.

## RED field count: 4 (Status §1 — `node_env`/`node_seed_drift`/`node_freshness`/`bunker_config_gen` bodies not read line-by-line; §7 certification ladder not run on a live node; Metrics §8 — absence-proved; §9 inventory 5 of 141 helper call sites — the descriptive rows not tabulated one-per-site)

## FLIGHT DATA FILE - M1 PROVISIONING

```checklist
TITLE: M1 PROVISIONING
WHO: CONTROL HOST
CHECK - ./scripts/bunker-provision.sh --config <conf> --check
√ ROWS - node/agent/repo/auth rows PASS; a lone FAIL inputs is a replay gap, not a node defect
APPLY - ./scripts/bunker-provision.sh --apply
√ RESOLVED - one resolved line names project, agent, server, repo, ref, harness, namespace, TTL
BUS - bunker-crier-connect.sh --stage, then --apply, then re-probe the inbox
√ 200 - signed read accepted, queue depth printed
ROSTER - read fleet_agents.json and fleet-repo-scope.json
√ MEMBER - the agent is in both stores before any dispatch
```

## 16. Deployment profile summary (P4-DEPLOY-01, refined by §17)

The target profile is `bunker.user-image.v1`, a rootless execution profile requiring
capability and release qualification under §17.3. It is not a universal Bunker mode. The profile manifest is the
source of truth and is immutable for one provisioning generation:

| Field | Required value or rule |
|---|---|
| `profile_id` | `bunker.user-image.v1` |
| `artifact` | an OCI image or equivalent user-space archive named by digest, plus the Hermes artifact URL, version `0.19.0`, and SHA-256; a tag or version without a digest is refused |
| `host` | Linux user namespace, `uidmap`, `fuse-overlayfs`, `slirp4netns`, `git`, Python `>=3.11,<3.14`, and the pinned Bunker CLI/protocol; capability probes must pass before create |
| `runtime` | rootless image-backed container or equivalent user-space Bunker, no privileged mode, no host root, and no ambient provider credential |
| `mounts` | whole persistent HOME and a separate read-only module cache; §17.4 specifies every retained path, owner, mode and replacement/removal rule |
| `network` | §17.4 phase-specific authority/Crier/forge/proxy/memory/DNS allowlist plus bootstrap-only signed artifact mirror; effective routes are read back |
| `identity` | one `node_id`, `project_id`, profile generation and Bunker principal; repository identity `{forge, host, owner, repo, ref}` is separate from every `credential_ref` |
| `credentials` | five references (forge, Crier, Bunker control, inference proxy, DuckBrain); references identify owner, scope, mode, expiry and revocation generation, never secret values |
| `persistence` | the node home and evidence mount persist across restart; image-layer changes do not; the readiness report records the actual persistence result |

Bootstrap uses the complete `cf.provision.v1` request and ordered stages in §17.2.
Trust, enrollment and a verified bus read precede credential-dependent private clone.
Effective mounts, network, repository, board, credential scope, harness, inference and
local/remote memory are measured before certification; liveness alone is insufficient.

The result uses `schema_version: cf.provision-result.v1` and §17.2's complete
state/version fields, including DECLARED and ENROLLMENT_FAILED. UNVERIFIED belongs
to check outcomes, not the provisioning state enum. Same-key replay, resume and
N→N+1 upgrade/replace are distinct operations with the §17.2 CAS preconditions.

Upgrade drains Crier retrieval, refuses new admission, snapshots the manifest and
credential generations, installs the new digest in a replacement generation, runs the
same effective readback, then switches the registration only after `VERIFIED`. A
failed upgrade keeps the previous generation or enters `REPLACEMENT_REQUIRED`; it
never reports the new generation as ready. Replacement first fences the old Bunker,
revokes its credentials, preserves evidence and then provisions the new generation.
Removal verifies that no active lease remains, revokes all five credential classes,
archives the readiness and operation records, and deletes only owned mounts. These
procedures are specified target behavior; the live profile and cross-host operations
remain `UNVERIFIED` until their stated readbacks are run.

## 17. P5 executable provisioning profile

This section resolves P5-B-03/06/13–19. Types and canonical serialization are Part IV
§IV.2; authority, certificates, broker-only write credentials and journal durability
are Part I §§1.9.1–1.9.3a. These protocols specify required behavior, not installed
capabilities. Any earlier stage list is a summary of the ordered stages below.

### 17.1 First trust, registration and credential exchange

The offline operator CA is Ed25519 (RFC 8032); public keys are 32-byte raw values,
base64url without padding; private keys never leave their originating custodian.
Certificates are X.509 DER carried as base64, with the SAN and usages in Part I
§1.9.3. The operator provisions a read-only trust bundle containing CA certificate,
authority DNS name, server SPKI SHA-256 and permitted project into the fresh Bunker
through the authenticated Bunker-control channel. A failed chain/DNS/SPKI check
refuses before any enrollment secret is sent; trust-on-first-use is forbidden.
The Bunker generates its own key and PKCS#10 CSR. The initial Bunker-control credential
is operator-owned, not obtained through the bus it is creating.

The authority issues one enrollment grant, signed offline, as the single-use
`credential_ref` `enrollment-grant.v1` bound to exactly
`(registration_id, project_id, profile_id, operation_id)` and the Bunker's
`public_key`. Its authority-side record is `{schema_version:"enrollment-grant.v1",
 grant_id:ID, registration_id:ID, project_id:ID, profile_id:ID,
 operation_id:ID, public_key:Base64url32, nonce:Base64url32, issued_at:Time,
expires_at:Time, issuer_key_id:ID}` plus `signature:Base64url64`; it carries no
inline secret material. Lifetime is at most 600 s. The signature covers UTF-8
`CF2A-ENROLL-1\n` followed by JCS of the object excluding signature. The nonce uses
32 cryptographically random bytes. `registration_id` is controller-allocated before
first exchange, not `registration_generation`. The reference is delivered in a
mode-0600 file, removed after successful consumption, and is never argv, JSON, log or
worker environment. The Bunker does not supply `node_id`; Crier allocates it.

`POST /v1/enroll` is the sole client-certificate exception: TLS 1.3 authenticates
the pinned authority server; grant signature and proof of possession authenticate
the client. Body is `authority.v1` with idempotency_key, grant, csr_der and
public_key. The request has X-Request-Id, X-Correlation-Id, X-Nonce (fresh 32 bytes),
X-Created-At, X-Key-Id and X-Signature. Signature bytes are Ed25519 over the UTF-8
string `CF2A-REQUEST-1\n<METHOD>\n<path>\n<request_id>\n<corr_id>\n<created_at>\n<nonce>\n<sha256(JCS(body))>`
with no final LF, signed by the Bunker key. No query is permitted on enrollment;
other signed routes sort percent-encoded query pairs bytewise and include them in
path. The authority rejects more than 30 s clock skew (`CLOCK_SKEW`), an expired
or revoked grant (`GRANT_EXPIRED`/`UNAUTHORIZED`), reused nonce with different digest
(`REPLAY_CONFLICT`) or wrong key/scope (`UNAUTHORIZED`). Nonce/digest/receipt retention
is at least 24 h after credential expiry. An identical nonce/digest returns the saved
receipt and performs no issue operation. A fresh nonce with the same idempotency key
and body digest also returns the original receipt.

The authority atomically consumes the grant and records certificate serial,
registration_id, agent/project binding, public-key fingerprint and authority sequence
using the Part I journal. It does not allocate `node_id` or `registration_generation`;
those belong to the Crier registrar's first accepted registration. A certificate
renewal names the observed `registration_generation`; the Crier registrar owns the single
increment on its separate registration-renewal operation. First registration never asks
a caller for an unallocated generation. Changed grant/key
under the same registration_id is `REGISTRATION_CONFLICT`. Response data is
`{registration_id, certificate_der, expires_at, credential_refs:CredentialRef[], authority_seq}`;
this certificate is public, not a bearer secret. A crash after issue returns the same
certificate/refs. The node then uses mTLS plus the Crier-signed request to
`POST /v1/factory/registrations` with the closed `register.v1` body (Part IV):
`registration_id`, `agent_id`, `project_id`, `operation_id`, `expected_generation`,
`profile_id`, `public_identity`, `capabilities`, `idempotency_key` and `request_digest`.
The legacy `/factory/v1/registrations` spelling is an alias only at the migration adapter. This adapter is not a
claim that legacy POST /agents already implements this wire. Crier checks the live
authority binding, performs the durable duplicate lookup before the first-generation
CAS, persists the registration, allocates exactly one `node_id` and
`registration_generation=1`, and returns
`{registration_id,node_id,registration_generation,expires_at,credential_ref}` before any
inbox read. An exact replay returns those original bytes and allocates nothing.

CredentialRef is `{id:ID,class:forge/crier/bunker/proxy/memory,subject:ID,
project_id:ID,operations:ID[],generation:PosInt,expires_at:Time,issuer:ID}`.
A local installer resolves it only through the protected AF_UNIX broker protocol in Part I
§1.9.10. The node-broker socket is not in the worker mount namespace; SO_PEERCRED and the
enrolled principal's assigned ref list authorize the request. The response is a sealed file
descriptor (SCM_RIGHTS), not JSON secret bytes. Cross-host transfer uses one assigned
`secret-transfer.v1` per consumer and registration generation; fanout never shares a
descriptor. The installer copies it into an O_EXCL temporary file under the service-owned
credential staging directory, chmods 0600, fsyncs and renames; parent directories are 0700,
owner UID is the exact service consumer UID, no symlink is accepted. Readback returns
fingerprint, effective scope, expiry and mode, never contents. Revocation at the authority
and a negative probe at the resource are required before a replacement becomes ready.
The controller transfers only read-only forge credentials to the node; protected
writes use broker capabilities (Part I §1.9.7). Proxy credentials cannot expose
upstream provider keys. Every installed class has separate issuer and revocation id.

Crier read proof is signed
`GET /v1/factory/deliveries/<delivery_id>?request_id=<id>&idempotency_key=<key>`
(or the collection form with agent/state plus the same signed-read parameters)
under the single `CF2A-CRIER-1` profile in M10 §16. The former unversioned
`GET /agents/<agent_id>/inbox/stats` example and `CF2A-REQUEST-1` Crier variant are
retired: `CF2A-REQUEST-1` remains the authority enrollment profile only. The Crier
response binds request/response principals, registration generation, request
ID/idempotency nonce, exact body digest and lease/custody receipt. Duplicate GET
nonce replays its saved observation, not a fresh read. The route map is normative:
`/factory/v1/registrations` is the legacy adapter alias for
`POST /v1/factory/registrations`; `/agents` and `/agents/*/inbox/*` are legacy-only
and return `410 ROUTE_RETIRED` for target clients.
Revocation is authority `POST /v1/revocations`, then readback of the exact ref/serial
and a negative probe at the resource boundary. `401 CAPABILITY_REVOKED` or certificate
refusal is proof; deletion of a file is not. Renewal starts at half lifetime (12 h
for the maximum 24 h certificate). The new serial is verified by readback, overlaps
the old serial for exactly 60 seconds for in-flight reads, and the old serial is then
revoked; mutations use only the new generation. Admission stops at expiry. All enrollment,
renewal, denial and failure records use M0 §16.1 telemetry without nonce/key values.
A grant signed by an unknown operator, duplicate first request, changed CSR retry,
clock-skew failure, lost response and revoked read are mandatory conformance cases.

### 17.2 Ordered stages, complete request and resume

Only this dependency order is executable: (1) validate request/release lock and disk;
(2) reserve host capacity and create Bunker with persistent mounts; (3) install trust
and enroll; (4) install Crier credential and prove signed bus read; (5) install
read-only forge/proxy/memory references; (6) clone exact repository object and embedded
board; (7) install seed and Hermes/omh from the release lock; (8) measure inference,
local/remote memory and effective isolation; (9) activate readiness/binding. A private
clone never precedes its credential, and clone failure leaves a bus-visible degraded
node. Each stage records input digest, start intent, result and artifact refs in the
operation journal. Dependents do not run after failure. No automatic destroy erases
diagnostics.

The `cf.provision.v1` request has these exact required members (closed object):
operation_id, request_id, project_id, node_id (ID); profile_id literal
`bunker.user-image.v1`; generation (PosInt); expected_generation (UInt);
operation (`create`, `resume`, `upgrade`, `replace`, `remove`); manifest_digest (SHA);
repository `{forge:github/gitlab,host:DNS,owner:ID,repo:ID,ref:GitRef,commit:GitOID}`;
credential_refs (one ref per required class); idempotency_key (ID); manifest (below).
No field is null. A create compares expected_generation=0 and installs generation=1;
upgrade/replace compares N and installs N+1 with a new operation/key after drain/fence.
remove compares current N without allocating a new runtime. Reusing a key with changed
input is `IDEMPOTENCY_KEY_REUSED`, not an upgrade. Resume references the same
operation_id, generation and manifest digest with a distinct request/idempotency key;
it returns current progress and resumes only unfinished idempotent stages after discovery.
An exact retry replays the original receipt; GET operation reads subsequent progress.

Manifest fields are `release_lock_ref:EvidenceRef`, `role:worker/builder/full`,
`disk_floor_gib:integer[1,4096]`, `ttl_s:integer[60,604800]`, `namespace:ID`,
`endpoints:{authority,crier,forge,proxy,memory,artifact_mirror,dns}` (Endpoint each),
`mount_root:AbsolutePath`, `seed_ref:EvidenceRef`, `network_phase:bootstrap/runtime`.
Endpoint is `{host:DNS,port:integer[1,65535],tls_spki:SHA}`; DNS uses port 53 and
an empty tls_spki string only. The minimal request contains all fields; optional
settings are absent and supplied by the following defaults: worker floor=5 GiB,
builder=10, full=20, ttl_s=21600, network_phase=bootstrap. The request is materialized
with these values before hashing, so omitted/defaulted requests have identical intent.

The target CLI accepts `--request FILE` (UTF-8 JSON), `--config FILE` and repeatable
`--set KEY=JSON`; it never sources config. The complete KEY set is the top-level request
member names above plus `role`, `disk_floor_gib`, `ttl_s`, `namespace`, `endpoints`,
`mount_root`, `seed_ref`, `release_lock_ref` for manifest members. A config line is
ASCII KEY, `=`, one JSON value; blank lines and lines beginning `#` are ignored;
inline comments, duplicate keys, shell expansion, unknown keys, unquoted strings and
empty RHS are refused. Precedence is explicit CLI sets > request JSON > config >
role defaults; conflicting duplicate CLI sets refuse. The sole ambient exception is
NODE_DISK_FLOOR, between CLI/request and config; all other CF/provision environment
values are ignored. A missing required member is `INVALID_FIELD` before spawn.
This is a target adapter grammar, not an assertion about existing shell flags.
A complete create example is specified in Part IV §IV.3 using declared fixture refs;
it cannot certify a real installation.

The durable state enum is DECLARED, ADMITTED, CREATED, ENROLLED, PROVISIONED,
CONNECTED, VERIFIED, ENROLLMENT_FAILED, DEGRADED, REPLACEMENT_REQUIRED, REMOVED.
UNVERIFIED is a check outcome, never a provisioning state. The forward sequence in
§15 applies; any nonterminal stage may enter DEGRADED (enrollment failure uses
ENROLLMENT_FAILED), then resume the last completed stage after dependency readback.
VERIFIED→DEGRADED on drift/expiry; VERIFIED→REPLACEMENT_REQUIRED on lost state;
REMOVED is terminal. Results include operation_id, generation, state, completed_stages
(ordered unique stage numbers 1..9), artifact_digests (SHA[]), readiness_report_ref
(EvidenceRef or null), failure_ref (EvidenceRef or null), state_version (PosInt).
Mutation effects and result are journaled/fsynced before acknowledgement.

### 17.3 Release lock and owner decision B-RELEASE

No complete qualified release lock is evidenced by this issue. Therefore the profile
is SPECIFIED, NOT QUALIFIED, and apply/admission refuses `RELEASE_LOCK_UNAPPROVED`.
Hermes 0.19.0 and omh 4.0.5 are proposed compatibility targets, not proof of a complete
reproducible deployment. This resolves the former false claim of a qualified profile
without inventing a download or digest. Decision slot B-RELEASE (shared with A-RELEASE):
options are qualify the existing pins as one integrated bundle, or select and qualify
a newer complete bundle. Default is neither; release owner supplies a signed lock and
live certification before installation. It cannot be waived by a caller-supplied hash.

The release owner publishes immutable `cf.release-lock.v1` with the complete shape and
ordering in §18.1. Its target platform/architecture, compatible Factory/body/store schema
versions, source/build identity, qualification receipts, issuer key and signature are
mandatory. Artifact entries carry the §18.1 fields (including exact version, full SHA-256,
byte size, media type, install path, dependencies and provenance). Required inventory
includes image/archive, Bunker client/daemon, Python, Hermes, omh, omh-config, Node, Go,
GitReins, Boardctl, DuckBrain, supervisor, dispatcher/proxy/harness adapters, policy,
trust/receipt artifacts and every transitive wheel/npm archive/OS library. A lock with
unresolved dependencies, floating tags, ellipses or an absent architecture refuses.
The signature is Ed25519 on `CF2A-RELEASE-1\n` plus JCS excluding signature; the offline
operator trust bundle pins the release signer. omh-config is content-addressed
configuration including exact plugins and enablement; a package version is not integrated
configuration. The target protocol compatibility set is Part I §1.9.8 plus the schemas
in Part IV §IV.2.

Existing full source pins, not qualification evidence, are:

| Artifact | Source URL | SHA-256 |
|---|---|---|
| Node v22.22.3 linux-x64 | https://nodejs.org/dist/v22.22.3/node-v22.22.3-linux-x64.tar.xz | `2e5d13569282d016861fae7c8f935e741693c269101a5bebcf761a5376d1f99f` |
| Node v22.22.3 linux-arm64 | https://nodejs.org/dist/v22.22.3/node-v22.22.3-linux-arm64.tar.xz | `1c4a9933a5e45bc88f54f70b5f91232c127ec49f1a5989d23fb85824c7adf9b7` |
| Go 1.26.5 linux-amd64 | https://go.dev/dl/go1.26.5.linux-amd64.tar.gz | `5c2c3b16caefa1d968a94c1daca04a7ca301a496d9b086e17ad77bb81393f053` |
| Go 1.26.5 linux-arm64 | https://go.dev/dl/go1.26.5.linux-arm64.tar.gz | `fe4789e92b1f33358680864bbe8704289e7bb5fc207d80623c308935bd696d49` |

Sources: `scripts/install-node.sh:26-28`, `scripts/install-go.sh:7-9` at the source
revision of this change. These values are copied from source, not re-downloaded here.

### 17.4 Network, mounts, storage transactions and certification

Bootstrap permits only the manifest endpoints, including artifact_mirror and memory,
over their pinned transports, plus the declared DNS resolver. Artifacts and dependency
archives come from the signed mirror; redirects outside its allowlist refuse. Go cold
cache proof uses a mirrored module/sum database or a preloaded signed cache with
GOPROXY=off; no arbitrary internet exception exists. Before runtime admission the
provisioner disables artifact-mirror egress, reads back the firewall policy and records
its digest. Runtime permits authority, Crier, forge read endpoint, proxy, memory and
DNS. Broker mutation endpoint is served by authority's declared endpoint. Each failed
or unexpected connection invalidates network readiness. [M5 §16; Part I §1.6.]

The persistent-HOME requirement is implemented as separate, non-overlapping volumes, not
one worker-writable root containing the enforcement records. `/var/lib/factory/control`
(owner `factory-control`, mode 0700) holds supervisor journals, launch/budget records,
retention state, policy and service credentials; only the supervisor mounts it read-write.
`/var/lib/factory/foreman` (owner `factory-foreman`, mode 0700) holds the foreman HOME,
Hermes sessions, configuration and board work; the worker sees none of it.
`/var/lib/factory/worker` (owner `factory-worker`, mode 0700) holds the worker HOME,
`repo`, `worktrees` and attempt scratch. `/var/lib/factory/memory` and
`/var/lib/factory/evidence` are distinct durable mounts: the local memory writer and
evidence broker own their protected roots, while the foreman and worker reach them only
through their scoped writer sockets. `/var/lib/factory/node-broker` (owner
`factory-node-broker`, mode 0700) stages sealed credentials and is not mounted by either
harness. Release/toolchain and shared-cache mounts are read-only. Restart preserves every
volume and its ownership; no mount masks another and no path is a symlink.

Replacement copies journal/evidence/pending-memory snapshots under a new identity and
revokes old auth; it never copies reusable write credentials. Uninstall preserves evidence,
session history and pending memory under retention holds; only the signed owned_paths list
is deletable after M3 backup receipt readback. Control, retention and credential records are
never offered for ordinary worker deletion or modification. The effective UID, mount
read/write modes, socket visibility, descriptor seals and negative access probes are part
of readiness evidence; a directory-permission assertion without those probes is not proof.

`node.json` schema is `cf.node.v1`: schema_version, revision (PosInt), node_id,
project_id, generation, agent, namespace (ID), repo (Repository), harness
`{name:"hermes",release_lock_ref:EvidenceRef}`, identities
`{service_uid:UInt,foreman_uid:UInt,worker_uid:UInt,node_broker_uid:UInt}`,
profile_digest:SHA, bus `{base:HTTPSURL,
registration_id:ID,registration_generation:PosInt}`, duckbrain
`{namespaces:ID[],root:AbsolutePath}`, created_by/provisioned_by (ID),
created_at/provisioned_at (Time), freshness `{commit:GitOID,observed_at:Time}`.
No secret and no unregistered field is allowed. Both writers take the same
`.node/node.lock` exclusive flock, reread revision, compare expected_revision,
merge only their §3-owned fields, increment revision, fsync temporary file, rename,
fsync parent and release. Conflict is `IDENTITY_CONFLICT`; malformed input preserves
the old file and refuses. Atomic rename without the shared lock/CAS is insufficient.

Seed is `cf.seed.v1` with seed_id, generation, release_lock_ref, entries
`[{path:relative-path,mode:0644/0755,size:UInt,digest:SHA}]`, issuer_key_id, signature.
Entries sort bytewise by path, are unique, restricted to prompts/skills/config, and
forbid absolute paths, `..`, symlinks, hardlinks, device nodes and duplicate tar entries.
Total expanded bytes are at most 16777216. Archive SHA-256 is in the signed release lock;
seed signature uses `CF2A-SEED-1\n` plus JCS excluding signature. Applied record is
`{schema_version:"cf.seed-applied.v1",seed_id,generation,manifest_digest,
installed_tree_digest,applied_at,operation_id}`. Extraction/verification occurs in a
new immutable generation directory. A single atomic current symlink switches the whole
seed after fsync; prompts/skills/config consumers resolve through that pointer.
Force-reseed requires an explicit operation and retained old-generation snapshot;
crash before pointer switch uses old tree, afterward uses new tree and repairs the
applied-record projection from the journal. Mixed multi-directory copies never count
as applied. Local edits are detected, preserved as evidence and refuse forced switch
without recorded operator authorization.

Readiness check names are profile, disk, mounts, network, identity, repo, board,
Crier, harness, inference, memory-local and memory-remote. Each is
`{name,status:PASS/FAIL/UNVERIFIED,observed_at:Time,evidence_ref:EvidenceRef,error:Error|null}`.
Initial VERIFIED requires all live legs PASS and certificate/fence validity; a
report expires after 86400 s or earlier credential expiry. Admission rechecks live
fence/binding and observation age <=30 s for repo/board/authority. Artifact/config
change, credential revocation, mount/network drift or corrupted local memory immediately
invalidates it. A remote-memory outage after certification permits already admitted
work with local Git durability and pending-sync; new admission requires remote freshness
<=300 s. Beyond 300 s the node is DEGRADED, new admission stops, and existing work
may finish locally but cannot settle until controller-readable evidence exists.
Unknown/corrupt local memory stops work immediately. There is no false VERIFIED from
an unavailable initial remote leg. Recovery performs fresh readbacks and creates a new
report; historical reports remain immutable. [Part I §1.9.9; Part II F3.]

### 17.5 Signed configuration resolution and enforced containment (P6-07/08/09)

Provisioning consumes only the accepted `factory.v1` generation and the signed artifacts
it names. `manifest.release_lock_ref` must equal the EvidenceRef in
`artifacts[policy.release_lock_ref]`; the supervisor and Hermes artifact references must
equal `execution.artifact_ref` and `execution.harness_artifact_ref`; the signed profile
must match `profiles[profile].signed_profile_ref`. The provisioner downloads each object
from the declared artifact mirror, recomputes its digest, verifies the release-owner
signature and recursively validates the adapter capability registry before writing the
operation's `DECLARED` record. An unsigned, missing, mismatched or incomplete object is
`ARTIFACT_UNQUALIFIED`; a caller-provided replacement path or hash is not accepted.
The composed and deliberately unready examples are Part V §§V.7/V.11, not alternate
provisioning schemas.

The resolved profile records four distinct Linux identities. Numeric UIDs are allocated
once by the manager from the signed profile and persisted in `cf.node.v1.identities` as
`service_uid`, `foreman_uid`, `worker_uid` and `node_broker_uid`; names below are canonical account
labels. `factory-control` runs only the supervisor, retention owner and launcher.
`factory-foreman` runs the fenced foreman and its harness. `factory-worker` runs ordinary
worker attempts. `factory-node-broker` runs secret transfer and sealed staging. No two
roles share a UID, supplementary group, writable HOME or capability set. Every role has
`no_new_privileges`, no host devices, no host PID/network namespace and no added Linux
capabilities; cgroup v2 CPU, memory and PID limits are service-owned.

|| Interface | Visible to | Access contract |
||---|---|---|
|| `$HOME/.local/state/factory/supervisor/control.sock` | supervisor and `factory-control`; `factory-foreman` for launch only | `supervisor.v1` HTTP-shaped `PUT /v1/launches/{launch_id}`, query/reconciliation and role-guarded service operations for the live fence only; owner `factory-control`, base owner-only mode, named ACL `u:factory-foreman:rw-`, ancestor traversal `u:factory-foreman:--x`, peer-UID verification; worker mount has no socket |
|| `/run/factory/<project>/worker-result.sock` | supervisor and `factory-worker` | one-way native-event/result writes for the current execution key; no submit, cancel, resume or other-attempt read; owner `factory-control`, named ACL `u:factory-worker:rw-` only |
|| `/run/factory/node-broker/secrets.sock` | node broker and the `factory-control` installer | `secret-resolve.v1` plus SCM_RIGHTS; owner `factory-node-broker`, named installer ACL `u:factory-control:rw-`, no foreman or worker entry; absent from foreman/worker mounts |
|| `/var/lib/factory/control` | `factory-control` | read-write service journal and policy root; all other roles have no mount |
|| `/var/lib/factory/foreman` | `factory-foreman` | read-write foreman HOME; read-only release mounts; no worker mount |
|| `/var/lib/factory/worker` | `factory-worker` | read-write worker HOME/worktree only; control, peer worktrees and policy are absent |
|| `/var/lib/factory/memory` | local memory writer | writer socket mediates foreman/worker append; neither can edit Git refs or resolution records directly |

**Socket access (P7-04; D2=A).** `$HOME` in the control path is
`factory-control`'s HOME, `/var/lib/factory/control`, not the invoker's HOME. On each
directory from that root through `.local/state/factory/supervisor/`, the owner keeps rwx
and the `factory-foreman` ACL entry is execute-only (`u:factory-foreman:--x`); the list
bit is withheld so the foreman can traverse but cannot enumerate protected state. The
socket is created under umask 077, receives `u:factory-foreman:rw-` before `listen(2)`,
and is verified with `getfacl` plus a socket connect probe. Base owner mode remains
owner-only; the effective permissions are owner plus the named foreman entry, never a
shared group. The node-broker socket grants only `factory-control` the installer entry
`u:factory-control:rw-`; the foreman and worker have no entry. The worker-result socket
grants only `factory-worker` the named entry for its one-way result channel. ACL
inheritance is explicit on each directory; no default ACL widens a sibling path.

Startup and restart reapply the ACL before accepting and read it back. Missing ACL
support, a narrowing/acl mismatch, a widened mask, or an ancestor without traversal is
`SOCKET_ACCESS_UNSUPPORTED`, refuses readiness and leaves admission closed. A role
revocation removes its named entry, closes matching peer sessions and increments the ACL
generation in the readiness receipt; revocation never relies on `chmod` alone. The
alternative signed mode is `execution.socket_access=preconnected-fd`: the trusted
launcher passes one close-on-exec endpoint to the intended role, the supervisor
authenticates the launcher-issued capability and launch identity, and the descriptor is
not inherited by a worker and is invalid after restart. There is no implicit fallback
between ACL and preconnected mode; if the selected mode cannot be proved, readiness is
false.

The foreman's mediated launch carries its fenced capability in an inherited sealed
descriptor, not an environment variable. The supervisor checks SO_PEERCRED, the live
`owner_fence`, registration generation, role and exact `supervisor.v1` launch body before accepting.
A worker cannot use that descriptor: it is close-on-exec outside the foreman launcher,
the worker mount excludes `control.sock`, and the supervisor rejects `factory-worker` for
every launch or administrative operation. Worker native results use the separate one-way channel and are
accepted only for the preassigned execution key and process incarnation.

Readiness executes negative probes as the ordinary worker: open the control root; alter a
launch, budget or retention record; resolve another scope's credential; connect to the
supervisor or node-broker socket; submit/cancel/resume an execution; write the signed
policy; and access a peer worktree. Every attempt must fail with `EACCES`,
`SOCKET_NOT_PRESENT` or `CAPABILITY_SCOPE_DENIED` and produce no mutation. Positive probes
prove that the fenced foreman can submit CT-05 and append local pending memory while the
worker can return its own result and write only its worktree. The probe receipt includes
UIDs, mount table, socket modes and ACLs, cgroup values and policy digest. Terminal Jail remains
optional/off; these kernel/service boundaries are the baseline and cannot be bypassed by
 a cooperative harness.

## 18. Normative release manifest and F13 upgrade/rollback contract (P5G-12)

`cf.release-lock.v1` is the one normative release manifest. “Release lock”, “release
manifest” and `release-lock` are the same object; no component-local manifest or
`ReleaseManifest` schema is permitted. The Factory release manager is authoritative for
resolving/signing the complete lock, choosing the target generation, coordinating the
operation journal and final readback. It does not own component implementation,
credential issuance/revocation, Crier custody, scheduler admission policy, board state or
inference accounting; those owners provide receipts and remain authoritative for their
stores. M5, M11 and M12 consume only the manager-accepted lock.

### 18.1 Complete `cf.release-lock.v1` shape

The manifest is RFC 8785 JCS, UTF-8, no trailing LF. The Ed25519 signature covers
`CF2A-RELEASE-1\n` plus JCS with `signature` omitted:

```text
{schema_version:"cf.release-lock.v1",release_id:ID,manifest_digest:SHA-256,
 factory_version:Version,compatible_factory_versions:SortedVersionSet,
 compatible_schema_versions:SortedSchemaSet,protocol_versions:SortedProtocolVersionSet,
 target:{platform:linux,architecture:amd64|arm64,os_version:ID|null},
 source:{repository:HTTPSURL,commit:GitOID,tree_digest:SHA-256},
 build:{builder:ID,build_id:ID,reproducible_inputs_digest:SHA-256,
        toolchain_versions:Sorted[{name,version,digest}]},
 artifacts:SortedArtifact[],
 qualification:{qualification_ref:EvidenceRef,status:qualified|unqualified,
                 conformance_receipts:SortedEvidenceRef[]},
 issuer_key_id:ID,signature:{algorithm:ed25519,value:Base64url64}}
```

Each artifact entry has `{kind,name,version,platform,architecture,url,digest,size,
media_type,install_path,source_ref,build_ref,depends_on,protocol_versions,provenance}`.
`kind` is one of
`binary`, `image`, `script`, `adapter`, `policy`, `trust`, `receipt`. Digest is lowercase
64-hex SHA-256, size is exact bytes, URL is HTTPS or a declared content-addressed mirror,
and dependencies are sorted. Provenance contains immutable source commit or registry
digest, builder/build id and a signed receipt reference. The inventory includes every
binary/image, install and migration script, dispatcher/proxy/harness adapter, gate and
migration policy, operator trust bundle, receipt policy and transitive dependency needed
by the profile. Architecture/platform, compatible Factory/body/store schema versions and the
`protocol_versions` compatibility set
are mandatory; arrays and IDs are unique and bytewise sorted. Missing, unresolved,
unsigned, wrong-size/digest, unsupported platform/version or unqualified receipt is
`ARTIFACT_UNQUALIFIED`; nothing executes or migrates. The Node and Go hashes in §17.3
are source-pinned examples only, not external release qualification.

### 18.2 Deterministic upgrade and preservation

The release manager journals `operation_id`, `idempotency_key`, `expected_generation`,
`owner_fence`, `manifest_digest`, `phase` and `state_version`, then performs exactly:
(1) qualify/resolve the lock; (2) verify signature, digest, size, platform, dependency
closure and compatibility; (3) fence the manager, refuse concurrent operations, stop new
admission and drain or checkpoint in-flight work; (4) stage all artifacts/migrations in a
new immutable generation; (5) create and verify the F15 pre-migration backup, retain its immutable
`cf.backup.v1` content digest in an isolated generation, and record the separate
operation/publication receipt; (6) apply transactional/copy-on-write
migration and atomically switch the active pointer; (7) postcheck binary/config/schema
versions, token scope/generation, Crier/scheduler/proxy receipts and in-flight checkpoint;
(8) finalize receipts/outbox and reopen admission. Version output alone is not success.

Tokens are never recreated from defaults or copied from a manifest: issuer, token id,
scope digest, expiry, revocation state and generation remain in the credential authority;
rotation is a separate operation. In-flight launches retain launch_id, execution_key,
attempt_id, lease, owner fence, native identity, checkpoint and result/outbox state.
A drained launch resumes or settles by that identity; a lost acknowledgement never causes
a second launch. Old work may use a new generation only when declared schemas are
compatible and the live fence matches; otherwise it remains held/quarantined.

### 18.3 Failure, rollback and interrupted recovery

Missing/partial/mismatched/unsupported artifacts, failed migration or failed postcheck
leave the old verified pointer active, make the new generation unavailable and record a
typed failure. `ARTIFACT_UNQUALIFIED` means artifact integrity, qualification, platform
or compatibility is absent or invalid; `GENERATION_CONFLICT` means the manifest bytes or
generation fence changed; `UPGRADE_UNSUPPORTED` means the release has no declared
migration or recovery recipe. Before new-schema writes, rollback discards the stage and
reconciles the old pointer. After an irreversible or new-schema write, old-binary rollback
is forbidden: restore the pre-migration backup from step (5) in an isolated generation or
perform compatible forward repair, then prove readback before reopening admission. Lost
acknowledgement is resolved by `GET operation/{operation_id}` plus component receipts; the
same manifest retry is idempotent read/continue.

| Interrupted phase | Recovery query/readback | Deterministic next state |
|---|---|---|
| `QUALIFYING`/`VERIFYING` | journal, lock digest/signature, artifact receipts | `ARTIFACT_UNQUALIFIED` if incomplete; else `STAGING` |
| `DRAINING`/`CHECKPOINTING` | fence, admission, leases, launch checkpoints | resume drain; hold work; no duplicate launch |
| `STAGING` | staged inventory and per-artifact digests | discard incomplete stage or resume idempotently |
| `MIGRATING` | migration journal, source/target schema, step (5) backup receipt | continue or isolated restore; no old-binary rollback after target write |
| `ACTIVATING` | active pointer and fsync/receipt record | complete pointer CAS or retain last durable pointer |
| `POSTCHECKING` | effective versions, schema, token generation, receipts | retry readback; old generation or repair hold |
| `FINALIZING`/lost acknowledgement | operation id, outbox/result receipt, state version | replay finalization; never reinstall or rerun work |

Unknown or unavailable readback is not success: admission stays closed and the generation
fenced until an operator-approved restore or forward repair produces a new receipt. This
is a repository-local specification/vector only; no live release artifact or runtime
qualification is claimed.

ch:trace row=P5G-12 spec=docs/handbook/OUTLINE.md#f13-upgrade-and-migration wave=none:serial-worker test=none:handbook-vector doc=docs/handbook/chapters/M1-provisioning.md evidence=docs/handbook/contract-vectors.json witness=none:runtime-artifact-unverified verdict=none:not-yet-judged commit=none:not-yet-published memory=none:foreman-writes
STATUS: partial
TIER: T0
EVIDENCE: docs/handbook/contract-vectors.json

