# PRD — code-factory

**Goal.** Turn a bare bunker agent into a node that can receive a unit of work, execute it in a
repo with a real harness, and return evidence a stranger can verify — repeatably, without root,
and without a human in the loop.

## Requirements

Every "Verified by" cell names the command, exit code or number that decides the requirement. A
cell that says **no test** means the repository ships nothing that can fail on that requirement
today; `CF-083` tracks the gap and `docs/ACCEPTANCE-PLAN.md` carries the per-requirement status.
Quoting a green selftest as proof of a requirement it does not exercise is the failure mode this
column exists to prevent.

The `ID` column is a **requirement namespace**, not the board's task-id namespace. `CF-101`–`CF-112`
identify requirements in this document. That the two namespaces are disjoint is **no longer true**:
at `171bf23` the board carried no row for them (`jq -r 'select(.id=="CF-110") | .id'` printed
nothing), but at `9f7cd648` (2026-11-20) it carries one row per id for the four ids this tick
checked — `CF-101`, `CF-102`, `CF-104` `pending`, `CF-110` `blocked` — so the same spelling now
resolves to a requirement cell *and* a board row, and the `jq` command above prints `CF-110`
instead of nothing. A citation must therefore name its namespace in words ("requirement `CF-104`"
vs "row `CF-104`"); the gate arm `CF-182` owns cannot lean on id shape, only on an explicit
namespace tag. An id that resolves to neither a row nor a row of the table below is still drift.

| ID | Requirement | Verified by |
|---|---|---|
| CF-101 | A node is created by one command from a project + repo + harness triple. | **No test.** `scripts/project-node.sh --apply --project X --repo Y --harness hermes` must exit 0 and leave `$HOME/.node/node.json` parseable. The staging gap that used to kill this path at layer 00 is closed (`CF-075`, commit `77caa02`; selftest §16 runs `node-create.sh --staged-files` and the staged entry point, and fails when `scripts/disk_floor.py` is dropped from the manifest), so nothing shipped dies there any more — but no end-to-end creation is recorded either. The open defect on this path is `CF-080` (`--apply` clones after the bus layer has already failed), so the cell is unproven, not green. |
| CF-102 | Every layer reports `PASS`/`FAIL` with the value it measured. | `bash tests/selftest.sh` §2 (exit nonzero with named `  FAIL  tool:` rows — a `FAILED: unbound variable` bootstrap crash is a FAIL of the test itself) and §14 (`NODE: FAIL (n)` equals the printed `  FAIL` row count). Per-layer arms, measured at `f49d85b`: layer 00 by §3 (`--layers 00`, exactly one `FAIL reach:` row) and §20 (apply-mode reclaim-then-refuse), layer 20 by §14 (`--layers 20`), layer 40 by §4/§4b (`--layers 40`), layer 30 only inside §15's `--layers 30,40` pair. **Layer 10 gained arms**: `grep -n 'layers 10' tests/selftest.sh` = 8 hits at `9f7cd648` (2026-11-20), up from 0 at `f49d85b`, each one a `project-node.sh --check --layers 10` invocation (three of them adding `--kinds`). **Layer 90 is still unasserted**: `grep -n 'layer 90' tests/selftest.sh` = 1 hit at `9f7cd648`, and that hit is the `CF-289` comment at `tests/selftest.sh:5195`, not an arm. So the requirement is still PARTIAL, never satisfied: a PASS needs one arm per layer 00/10/20/30/40/90, each running `scripts/project-node.sh --layers NN` and printing exactly the FAIL rows `specs/NODE.md` specifies for that layer. |
| CF-103 | Creation is idempotent; a second run changes nothing. | **No test.** Required: two `--apply` runs in one fixed `$HOME`; the second exits 0 and `find "$HOME/.node/node.json" "$HOME/repo" -type f -exec sha256sum {} +` is byte-identical across the pair. A second run that rewrites `node.json`'s `created_at` fails. The previous wording ("second run prints `unchanged` per layer") named an output no shipped script emits — `grep -cE '(PASS|FAIL|WARN|SKIP).*unchanged' scripts/project-node.sh` = 0 at `2f07051`. A tree-wide `grep -rn unchanged scripts/` is NOT a usable measure of this cell: it returns 8 non-comment hits from unrelated tooling (`node_identity.py`, `bunker_config_gen.py`, `install-codex.sh`), which is why the citation is file- and predicate-scoped. |
| CF-104 | No root, no apt: all artifacts user-space under `$HOME`. | **No test.** No `sudo`/`apt-get` gate exists in the tree — `grep -rniE 'sudo\|apt-get' tests/` = 0 hits at `9f7cd648` (2026-11-20) — and the root refusal is only partial: `grep -rn 'id -u' tests/ scripts/` = 4 hits at `9f7cd648`, up from 0 at `f49d85b`, of which three are real `[ "$(id -u)" -eq 0 ]` refusals (`scripts/harness/install-dsh.sh:750`, `scripts/harness/install-claude-code.sh:460` and `:527`) and the fourth is a `SKIP` message at `tests/selftest.sh:2662` that prints the uid without gating anything. None of the three inspects a ladder transcript for `sudo`/`apt` lines, and no arm exercises them with a stubbed `id -u`. Required: a committed check that exits nonzero on uid 0 and on any `sudo`/`apt` line in the ladder transcript it is handed, plus a red arm in `tests/selftest.sh` that plants one (a transcript file containing `sudo apt-get install x`, and a stubbed `id -u` printing `0`) and asserts the named `  FAIL  no-root:` row; today neither the transcript check nor the stub exists, so the requirement is unproven. |
| CF-105 | Downloads are pinned and digest-checked before use. | `bash tests/selftest.sh` §5: `fetch_verified` accepts the matching sha256 and refuses the all-zero digest (both arms must appear as `  PASS`). Covers the helper only — no installer's own download is audited. |
| CF-106 | The harness is a parameter, not an assumption. | **No test.** A pass requires every row of `specs/HARNESS.md#the-contract` to be exercised for two adapters and printed as `PASS` with its value. Only `hermes` is measured; `opencode` `--apply` refuses by design, so this requirement cannot pass today and must not be reported as satisfied. The verdict half is tested: `bash tests/selftest.sh` §59 arms (a)–(c) drive one stub adapter whose only difference is its row counts — `WARN` → `UNVERIFIED` exit 3, `FAIL` → `FAIL (n)` exit 1, all-`PASS` → `PASS` exit 0 — and the same section runs the `CF-141` probe against the real `install-opencode.sh --check` (PATH stub, two `WARN` rows → `OPENCODE: UNVERIFIED`, not `PASS`), the pre-fix adapter at `d4f2600` on the same fixture as the red control, the verdict every shipped adapter's `--check` actually prints against its own row counts, and the `install-hermes.sh` interpreter refusal ending `HERMES: FAIL (1)` instead of exiting with no summary. `specs/HARNESS.md` "The verdict line" is the vocabulary's authority. What remains open is the row-set half: the two legs (`install-opencode.sh --check`, `install-hermes.sh --check`) do not yet print the same contract row set, every row `PASS`. |
| CF-107 | A node proves itself with a round trip whose artifact digest is recomputed on the control host. | **No test.** Required: `scripts/verify-node.sh --agent A --server S --port P --artifact PATH` exits 0 with matching 64-hex digests, and exits nonzero after one byte of the pulled artifact is mutated. A node-reported digest alone is never a pass (`specs/ENVELOPE.md`, `AGENTS.md` rule 10). |
| CF-108 | Credentials arrive as one bundle, mode 600, never as an argument; deleted after use. | **No test.** `tests/selftest.sh` §6 only greps for literal `KEY=` assignments in the tree; it proves nothing about argv, logs, mode or deletion. Required: `stat -c '%a' <bundle>` = `600`, zero occurrences of the synthetic value in the provisioning transcript and `/proc/<pid>/cmdline`, and `test ! -e <bundle>` after provisioning. |
| CF-109 | A node refuses work below a measured disk floor, naming the number. | **Partial test.** `bash tests/selftest.sh` §12 (floor resolution and malformed-value refusal) and §13 (`FAIL disk-floor` before any install). The **below-floor boundary is untested** — no arm forces free space under the floor and asserts the refusal names both the measured free space and the floor. The arm is cheap and needs no real disk: `free_gb` is `df -Pk "$1" | awk 'NR==2{printf "%.1f", $4/1048576}'` (`scripts/lib.sh:32`), so a PATH-local `df` stub whose second line carries `1048576` in column 4 must make `bash -c '. scripts/lib.sh; require_disk . 5'` exit 1 and print exactly `  FAIL  disk — 1.0 GB free < floor 5 GB at .` (measured at `f49d85b` with that stub), while the same stub at `5242880` (5.0 GB) must print the `PASS disk` row and exit 0. |
| CF-110 | Destroying a node and re-running creation reproduces it with no manual step. | **No test — and the destroy path that ships is for the wrong object.** `grep -rn destroy scripts/*.sh` = 13 hits at `9f7cd648` (2026-11-20), up from 2 at `bc68e59`. Of those, one is a real code path: `scripts/bunker-provision.sh:679` defines `destroy()`, refuses without `--yes` (`:681`), and dispatches `bunker destroy "$AGENT" --server "$SERVER"` at `:686`, reachable from the `destroy)` arm at `:753`. It destroys a **bunker agent**, not the node `node-create.sh` builds, and `scripts/node-create.sh:173` still prints `cleanup required: bunker destroy …`, handing the operator a manual command instead of destroying anything. So the requirement is unsatisfiable in v1 and still blocked — now on wiring the node teardown to the shipped agent-destroy path, not on the absence of any destroy path. Blocked on CF-008; until that lands this row must be reported BLOCKED, never PASS. |
| CF-111 | A node's manifest records project, repo, ref, harness, gateway port, node id, created-by. | **No test, and the field list contradicted `specs/NODE.md`.** The spec's manifest requires ten fields — `node_id`, `project`, `repo.{origin,ref,path}`, `harness.{name,version,port}`, `bus.{agent_id,base}`, `created_by`, `created_at` — and the spec is the design authority (`AGENTS.md` rule 1), so this row now names the same ten. Required: a parse-and-assert check over `$HOME/.node/node.json` that fails naming each absent key; none ships today — `grep -rn 'bus\.agent_id\|harness\.port\|repo\.ref' tests/` = 0 at `2f07051`. A `grep -rln node.json tests/` is NOT a usable measure of this cell: it now returns hits only because other arms write fixture manifests under that name (`node_identity.py`'s namespace edit, the bus worker's fixtures), and none of them asserts a single one of the ten fields. The writer currently omits two of them (CF-078). |
| CF-112 | The scheduler can target a node by lane; removing the target returns the lane to the local path with no code change. | **No test.** The requirement names `dispatch-targets.jsonl`, but no script or test references that file (`grep -rl dispatch-targets scripts tests` = 0 hits) — the artifact does not exist in the shipped code. Required: add the target, run one real tick and record its id plus the delivered directive; remove it, run a second real tick, and show the lane ran locally with `git diff` on the repo empty between the two ticks. |

## Out of scope (for v1)

- Multi-node scheduling policy (which node gets which lane) — scheduler's job.
- Harness-specific prompt engineering — the harness adapter's job.
- Model selection — task-router's job.

## Acceptance for the first milestone

One project (crier), one node, one directive that travelled over crier and reached a Hermes
gateway, one commit produced there, one artifact digest verified back on the control host, and a
recorded FAIL when the gate is made to fail.

**Status 2026-12-07T15:48Z (board re-measured at this commit's tree plus this commit's CF-452 audit event — 678 task rows, 1217 events: 337 complete, 21 in_progress, 5 blocked, 315 pending; 0 duplicate task ids, 0 malformed lines; 4 duplicate event ids (`336`, `970`, `971`, `1126`) are inherited from the pre-existing ledger): NOT MET; membership unchanged.** This block re-anchors the census in the same commit that appends the code-factory-releng tick `code-factory-releng-2026-12-07-15-42-30` audit event on `CF-452` (event `1217`, renumbered from the event-id colliding `1216` minted before the sibling ops carrier landed): the releng sweep re-measured the release decision at origin/main `8230aa04` and confirmed NO-GO on first publication — zero remote tags and zero Release objects, no release contract in the tree (no VERSION, no CHANGELOG, no Makefile release target, no goreleaser, no Dockerfile, no package manifest; only `.github/workflows/selftest.yml`, which has no tag trigger and no publish job), and no owner statement naming a version and baseline SHA. Hosted CI run `47813637288` is green at the candidate; hosted `selftest` green substitutes the local leg, which was refused by the gateway lifecycle guard (scan budget) before running. The sweep artifact is `docs/audits/code-factory-releng-2026-12-07.md` (sha256 `eec73637766cac6e6918af943eba7867f9d9828b7da9f470a195f482a0bdd0ac`); `CF-452.defer_review_by` was refreshed `2026-12-01` -> `2026-12-14` in the same commit. No product code changed. The eleven open defects read unchanged at `8230aa04`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-07T15:51Z (board re-measured at this commit — 678 task rows, 1216 events: 337 complete, 21 in_progress, 5 blocked, 315 pending; counts re-verified live by `scripts/pre-push-census-check.sh` at this tip; 0 duplicate task ids, 0 malformed lines; 4 duplicate event ids (`336`, `970`, `971`, `1126`) are inherited from the pre-existing ledger): NOT MET; membership unchanged.** This block re-anchors the census in the same commit that appends the code-factory-ops tick `code-factory-ops-2026-12-07-15-42-30` audit event on `CF-565` (event `1216`): the fire-2 verification of the predecessor `code-factory-ops-2026-12-07-06-06-15` contract. AC2 is now proven from a SCHEDULED firing — the cron line (`23 */6 * * * cd /home/kara/code-factory && python3 scripts/dispatch_probe.py`) ran fixed code (the canonical checkout carries fix `2e8e9202`, `merge-base --is-ancestor` = yes at head `8230aa04`) and the newest scheduled record at `~/.hermes/logs/code-factory-dispatch-probe.jsonl` reads 2026-12-07T11:23:51Z rc=0 outcome=ok answer=OK elapsed_s=50.0 binary=/home/kara/.local/bin/hermes resolved_via=fallback:/home/kara/.local/bin/hermes, with zero post-fix rc=127 records (last not-found record: 2026-12-07T05:23:01Z, pre-fix). AC1 was measured by the predecessor fire; AC3 is met-with-disclosure (the red control records outcome=refused while the control command exits 0 by the shipped CF-561 design). `CF-565` stays `pending`: AC4 (selftest arm + acceptance-plan mapping row) is unmet at this tip — grep `dispatch_probe` over `tests/selftest.sh` and `docs/ACCEPTANCE-PLAN.md` answers 0 hits — and needs a code fire. Carried live state: the Hermes session store grew 59.15GB (12-02) → 61.48GB (06:49Z) → 61,582,139,392 bytes (this fire), WAL 67,108,864 bytes; CF-561's AC2 reclaim remains owner-gated. No product code changed. The eleven open defects read unchanged at `9ce13de4`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-07T11:41Z (board re-measured at `d97fef81`, plus this commit's CF-550 close event — 678 task rows, 1215 events: 337 complete, 21 in_progress, 5 blocked, 315 pending; 0 duplicate task ids, 0 malformed lines; 4 duplicate event ids (`336`, `970`, `971`, `1126`) are inherited from the pre-existing ledger): NOT MET; membership unchanged.** This block re-anchors the census in the same commit that closes `CF-550` (event `1215`; the fix `d97fef81` was FF-merged from wt/CF-550 after judge run `0b637d63` graded it there: tier-1 PASS, tier-2 COMPLETE with `pass_class=degraded` from the empty second-pass reviewer, disclosed) and that closes `CF-582` (event `1214`, judge run `71da76a3` PASS graded at `808515bb`, `pass_class=degraded` because tier-2 coverage was ungraded on the z.ai glm-5.3-flash 429; tier-1 and fix_verification PASS) and that appends four work-claim events (events `1210`-`1213`) written by the CF fast-loop foreman tick of 2026-12-07T09:0XZ: `CF-576` (docs locator remap; worker morph-dsv41flash-1017 in wt/CF-576), `CF-550` (vars-leg flake fix; worker kimi-latest@morph in wt/CF-550), `CF-148` (lane-split execution; worker deepseek-flash@deepseek in wt/CF-148 — the code half already landed at fe3d2ee0/722ade71, the worker executes the sanctioned 2026-11-29 per-lane worktree split and the two-way scan evidence), and `CF-582` (claimed as close-on-evidence: the product `1bf70b29` is live at the tip, gitreins task `CF-582` started and its judge launched in the background; the row closes on the verdict). No product code changed. The eleven open defects read unchanged at `9ce13de4`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-07T06:49Z (board re-measured at `2e8e9202` plus this commit's audit append — 678 task rows, 1209 events: 335 complete, 19 in_progress, 5 blocked, 319 pending; 0 duplicate task ids, 0 malformed lines; 4 duplicate event ids (`336`, `970`, `971`, `1126`) are inherited from the pre-existing ledger): NOT MET, membership unchanged.** This block re-anchors the census in the same commit that appends the code-factory-ops tick `code-factory-ops-2026-12-07-06-06-15` audit event on `CF-565` (event `1209`): the CF-561 dispatch probe's PATH-trust defect — every scheduled firing since the instrument landed recorded rc=127 "hermes not found on PATH" because the script resolved the binary with `shutil.which` only and the cron runner's PATH misses `~/.local/bin` — is fixed by commit `2e8e9202` (resolution chain `HERMES_BIN` > `$PATH` > `~/.local/bin/hermes` > the hermes-agent checkout binary, with `binary` and `resolved_via` recorded in every probe), measured live at the fix tip under `env -i PATH=/usr/bin:/bin` (fallback resolution, outcome ok, rc=0, answer OK, 88.4s; `HERMES_BIN` binds, 111.6s; the red control records outcome=refused with probe rc=1 while the control command itself exits 0 by the shipped CF-561 design — the literal CF-565 AC3 "exits non-zero" clause is unmet by construction and disclosed, not redefined). The same two runs are bare one-shot spawns that SUCCEEDED at 06:20-06:22Z, so CF-561's 2026-12-02 "every one-shot spawn refused" verdict is stale as of this measurement; its AC1/AC2 (green spawn at a fix tip plus a named store reclaim) remain open and the session store has grown to 61,480,013,824 bytes. `CF-565` stays `pending`: AC2 needs a post-fix SCHEDULED-firing record (the canonical checkout was fast-forwarded to `2e8e9202`, so the 11:23Z cron firing runs fixed code and the next fire pastes that record), and AC4 (selftest arm + acceptance-plan mapping) is deferred to a code fire. The same-commit re-anchor is forced by the CF-563 pre-push census gate now active on this repository (`scripts/pre-push-census-check.sh`): a board append whose tree carries a stale census is refused at push, so the previous split board-commit-then-docs-commit pattern can no longer push. The eleven open defects read unchanged at `2e8e9202`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-05T19:05Z (board at this commit — 678 task rows, 1208 events: 335 complete, 19 in_progress, 5 blocked, 319 pending; re-measured at `ffc9dcdf`, which carried 677/1206; 0 duplicate task ids, 0 malformed lines; 4 duplicate event ids are inherited from the pre-existing ledger): NOT MET; six live blockers.** The preceding sync commits added eight executable GATE ARMs under `CF-458` and created `INT-CI-20261205-02` for the superseded e51a12f6 CI failure, so the board at this ref is 678 rows / 1208 events: 335 complete, 19 in_progress, 5 blocked, 319 pending (the 334 -> 335 complete and 1207 -> 1208 event step is the sync tick code-factory-sync-2026-12-05-18-09-11 closing `INT-CI-20261205-02` verification-only on judged tip `2a5e9e95`, commit `1bc524eb`, verdict `d754f991`; this block re-anchors the census at that close). The row's 2026-11-05 title claimed no landing step existed, but `scripts/land-node-branch.sh` and its section-42 `cf213-land-node-branch` selftest arms have shipped; the row is retitled and rescoped to name the shipped arms as MET and the residual as the missing in-repo caller plus the landed-sha record, with acceptance anchored on `grep -rn 'land-node-branch' scripts/`, full-suite `SELFTEST: PASS` plus 41 section-42 `PASS` rows, and the `detail.landed_sha` event field. (The full suite does not print `CF213 fails=0`; that token exists only in the standalone appendix extraction.) No product code changed. The eleven open defects read unchanged at `1d16f8ba`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`). Five of the eleven carry a recorded DISPROVED premise (`CF-132`, `CF-136`, `CF-137`, `CF-138`, `CF-139`) and their `defer_review_by` 2026-12-04 has passed; they are not live product defects pending disposition. The milestone remains blocked by the six rows without a disproved premise: `CF-001`, `CF-002`, `CF-004`, `CF-080`, `CF-110`, `CF-112`. CI failure 47306490891 at a08f5998 was the section-39 PRD-events drift (1202 vs 1204) and is superseded by green run 47308000924; it is filed as `INT-CI-20261205-01`.

**Status 2026-12-04T09:33Z (board re-measured at `a08f5998` — 676 task rows, 1204 events: 334 complete, 19 in_progress, 5 blocked, 318 pending; 0 duplicate task ids, 0 malformed lines; 4 duplicate event ids are inherited from the pre-existing ledger): NOT MET, membership unchanged.** This block re-anchors the census after the board published the tier-1 completion receipts for `CF-263` (run `c34b5660`, commit `2e7d9a9b`) and `CF-282` (run `a56bf101`, commit `669c24e2`). The published tip moved from `669c24e2` (676/1202) to `a08f5998` (676/1204) when those two `task_completed` events landed; no task row was added or removed. The eleven open defects read unchanged at `a08f5998`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-04T08:10Z (board re-measured at `02e104a6` — 676 task rows, 1201 events: 331 complete, 19 in_progress, 5 blocked, 321 pending; 0 duplicate task ids, 0 malformed lines; 4 duplicate event ids are inherited from the pre-existing ledger): NOT MET, membership unchanged.** This block records the `CF-579` close on top of the census the sibling commit `a6aa192f` re-anchored to the published ref (`02e104a6`, 676/1201). The close itself emitted one event at 08:17Z, so the local board after this commit is 676 rows / 1202 events (332 complete / 320 pending), while the published ref this block describes remains 676/1201 until the close is pushed. The change is a locator correction in `docs/THREAT-MODEL.md` and `docs/OPERATIONS.md`, not a new work unit. The eleven open defects read unchanged at `02e104a6`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-04T06:55Z (board re-measured at `02e104a6` — 676 task rows, 1201 events: 331 complete, 19 in_progress, 5 blocked, 321 pending; 0 duplicate task ids, 0 malformed lines; 4 duplicate event ids are inherited from the pre-existing ledger): NOT MET, membership unchanged.** This block re-anchors the census after the `CF-583` board-close commit `7d31e57d` (docs tick code-factory-docs-2026-12-04-00-37-34, delivery 3: the OPERATIONS.md CF-077 warn table claimed to list every `warn` call site of `scripts/verify-node.sh` but named 9 drifted rows while the script carries 14 sites — the three M13 gateway warns `gateway_config` `:617`, `gateway_tokens` `:645` and `gateway_token_env` `:657` had no row; implementation commit `197ced11` adds the three rows with verdict strings and effects read verbatim from the script at the closing tip, measures the preamble's completeness claim (14 sites) and assigns the stale pins of the older rows to `CF-195`, and judged run `0c3cdfa0` graded 4/4 criteria with tier-1+tier-2 PASS at `197ced11`; the superseded runs `2bc16479` (tier-2 evaluator 429, tier-1 PASS at the same commit) and `e89aedd0`/`4b95c366` (tier-1 red from fleet-env contamination in the judge's guard, the same tree green under both the commit hook and a direct selftest run) are preserved unbound and disclosed in the close commit). The +1 event over the 05:20Z census is the `CF-583` completion, landed by `7d31e57d`; the 329 -> 330 complete / 322 -> 321 pending shift is that same close; this commit changes no board file, and the split from the close is forced by the section-39 cf099 snapshot leg, which grades this block against the published ref and so cannot see a close and its census in one tree. The eleven open defects read unchanged at `7d31e57d`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-04T02:30Z (board re-measured at `1d8edfe3` — 673 task rows, 1197 events: 328 complete, 19 in_progress, 5 blocked, 321 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors the census after the `CF-580` board-close commit `1d8edfe3` (the docs-lane first delivery of tick code-factory-docs-2026-12-04-00-37-34: handbook unit 14's defect register presented D-1, D-5, D-11 and the help half of D-10 as live although `43e5fe40` (2026-12-02, CF-325) had fixed them — the back-compat shim now consumes its flag, the `write_private` call is wrapped in a named FAIL, and `tests/selftest.sh:677-760` runs the mint CLI section; implementation commits `340773cf` (register, checks 14/17, transcripts 13/15) and `ecde3c53` (re-judge fixes: check 23's label, the observable-output FAIL row, check 24 and transcript 20 re-measured at `--repo .`), judged run `34fa3c70` with 4/4 criteria plus a derived code-behaviour proof graded and `pass_class=judged` at `ecde3c53`; the superseded run `8cc4d9c5` (verdict `b9372656`) failed `340773cf` on the two present-tense leftovers and is preserved unbound; exact-head CI runs `47242262080` (`340773cf`) and `47245838775` (`ecde3c53`) green; tier-2 on the 9router kimi lane). Counts include this commit's own board events: the `CF-580` and `CF-581` creations and the `CF-580` completion, which is the whole of the +2 rows and +3 events and the 327 -> 328 complete / 320 -> 321 pending shift; the split from the close is forced by the section-39 cf099 snapshot leg, which grades this block against the published ref and so cannot see a close and its census in one tree. `CF-581` is filed pending for the unit's remaining 177 `6eea792`-pinned locators. The eleven open defects read unchanged at `1d8edfe3`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-04T02:05Z (board re-measured at `1794cf20` — 671 task rows, 1194 events: 327 complete, 19 in_progress, 5 blocked, 320 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors the census after the `CF-578` board-close commit `1794cf20` (the docs-lane fifth delivery of tick code-factory-docs-2026-12-03-19-37-20: `docs/OPERATIONS.md` enumerated eight verify-node checks in two places — the step-3 runbook sentence at `:148` and the tracked-command inventory cell at `:236` — while `ab6be000` (2026-12-02, CF-162) had added a ninth graded verdict, the fail-closed bus endpoint probe; implementation commits `2863721f` (step 3) and `b469fc49` (the inventory cell, rebased onto the sibling CF-580 commit `340773cf` before push), judged run `cf941c19` with 3/3 criteria graded and `pass_class=judged` at `b469fc49` — tier-1 full selftest green; the superseded run `8d0b1350` (verdict `01ce6c33`) failed `2863721f` on the `:236` instance and is preserved unbound; exact-head CI run `47243440777` green at `b469fc49`; tier-2 on the 9router kimi lane). Counts include this commit's own board events: the `CF-578` and `CF-579` creations, the `CF-574` scope note and the `CF-578` completion, which is the whole of the +2 rows and +4 events and the 326 -> 327 complete / 319 -> 320 pending shift. The eleven open defects read unchanged at `1794cf20`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-03T23:57Z (board re-measured at `aead4de7` — 669 task rows, 1190 events: 326 complete, 19 in_progress, 5 blocked, 319 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors the census after the `CF-573` board-close commit `aead4de7` (the docs-lane fourth delivery of tick code-factory-docs-2026-12-03-19-37-20: handbook unit 08 pinned `e7cf075` and presented as live two defects `31cffec7` (2026-12-01, CF-309) fixed — the case-sensitive claim token and the flag-anywhere rule — understated the §1 rule as a same-line substring test when the gate now parses an inline code span whose first shell token is `gitleaks` (case-insensitive) carrying an `--log-opts` token, and cited moved or pruned surfaces; implementation commit `720e2856` re-derived the unit at `8f133661`: 207 locators all resolve, defect rows 4/5 FIXED by `31cffec7` and rows 1/2/7 FIXED by `b52df08a` with the 2026-11-05 pre-fix measurements kept as dated history, row 3 PARTIALLY FIXED, rows 6/8 re-measured LIVE, 23 fixture arms plus the real-tree, one-level-off-cwd and two-positional arms re-run, judged run `35f02bd2` with 6/6 criteria graded (3 task + 3 derived) and `pass_class=degraded` — skipped checks: the diff-review leg read a 0-byte working-tree diff at the graded commit, while tier-1 lint/secrets/tests and every criteria leg passed and re-derived the numbers independently — exact-head CI run `47222723034` green; tier-2 on the 9router kimi lane). The +1 event over the 22:03Z census is the `CF-573` completion, landed by `aead4de7`; this commit changes no board file, and the split is forced by the section-39 cf099 snapshot leg, which grades this block against the published ref and so cannot see a close and its census in one tree. The eleven open defects read unchanged at `aead4de7`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-03T22:03Z (board re-measured at `675d112d` plus this commit's close — 669 task rows, 1189 events: 325 complete, 19 in_progress, 5 blocked, 320 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors the census in the commit that closes `CF-575` (the docs-lane third delivery of tick code-factory-docs-2026-12-03-19-37-20: the M3-repository chapter pinned `install-gitreins.sh` as byte-identical since `47d68b4` at 180 lines while `e759c51c` (CF-266), `4c03a29c` (CF-559) and `b03fcae0` (CF-267) moved it to 282 lines and re-scoped the `--apply` contract to refuse a repo with no `.gitreins/config.yaml`; implementation commits `ed2c412f` (the 17-site correction, which also files `CF-576` for the same stale-locator class in M5-harness, parts II/V/I and unit 22) and `675d112d` (repair of the `:214-241` hook span the judge falsified on the merits — line 214 is `local hook_tmp`, the hook-handling block opens at `:203`), judged run `bd7ff3e4` with `pass_class=judged` and 7/7 criteria graded (5 task + 2 derived), confirmatory re-grade `32866b01` PASS at the same tree, exact-head CI run `47206010583` green — three earlier runs are preserved unbound: `471cc3a6` (tier-1 suite timeout at the 900s cap under a three-suite host pile-up, tier-2 dead on the z.ai 429), `ce72d5e3` (tier-1 red on the section-39 cf099 census drift this row's own publish commit introduced, repaired by `63ce1611`'s re-anchor), and `72235774` (tier-2 merits FAIL on the hook span and a criterion premise, repaired in `675d112d`); tier-2 judged on the 9router kimi lane after the z.ai lane 429'd). Counts include this commit's own board event: the `CF-575` completion, which is the whole of the +1 event at an unchanged 669 rows and the 324 -> 325 complete / 321 -> 320 pending shift. The eleven open defects read unchanged at `675d112d`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-03T21:08Z (board re-measured at `c8937726` plus this commit's close-and-file — 669 task rows, 1188 events: 324 complete, 19 in_progress, 5 blocked, 321 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors the census in the commit that closes `CF-570` (the docs-lane fourth delivery: handbook unit 17 re-derived at `63ce1611`, which contains `b982803f` — 304 locators (189 distinct) resolve, the YAML-subset sentence names the constructs the reader accepts, the refusal vocabulary is six reasons each measured through the real parser, and D-1/D-2/D-4 are rewritten as FIXED; implementation commit `c8937726`, judged run `e3856f73` with 5/5 criteria graded PASS and `pass_class=degraded` — the adversarial reviewer leg 409'd on the kimi lane, and retries `507aad13` (glm-5.3-flash, reviewer 429 weekly cap) and `76fa01e4` (deepseek-flash, reviewer 402) are preserved unbound — exact-head CI run `47194906455` green) and files `CF-577` (sibling handbook surfaces cite install-hermes.sh at pre-`b982803f` lines; `CF-576` was taken by a sibling lane mid-tick). Counts include this commit's own board events: the `CF-570` completion and the `CF-577` creation, which is the whole of the +1 row and +2 events. The eleven open defects read unchanged at `c8937726`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-03T20:14Z (board re-measured at `ed2c412f` plus this commit's one-row claim flip — 668 task rows, 1186 events: 323 complete, 20 in_progress, 5 blocked, 320 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors the census in the commit that claims `CF-570` for docs delivery 4 of tick code-factory-docs-2026-12-03-14-37-14 (handbook unit 17 re-derivation at the current blob, per the row's remap procedure): the claim moves one row pending -> in_progress and appends one `task_updated` event, which is the whole of the +1 event and the 19 -> 20 in_progress / 321 -> 320 pending shift at an unchanged 668 rows. The eleven open defects read unchanged at `ed2c412f`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-03T17:26Z (board re-measured at `74e822b2` — 666 task rows, 1182 events: 322 complete, 19 in_progress, 5 blocked, 320 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors the census in the commit that closes `CF-571` (the docs-lane second delivery: handbook unit 36's fixed `/tmp/node-status.json` status-body cluster and its live fail-open race row had been falsified by `4207f68b` (CF-224 per-run mktemp staging) and `50a66704` (CF-271 EXIT/INT/TERM/HUP traps); implementation commit `798bcffa`, judged run `8dc89752` with `pass_class=judged` and 5/5 criteria graded, exact-head CI run `47152582887` green — the first judge attempt was terminated before grading after the task create warned criterion 3's proof payload was prose-shaped, and is preserved unbound) and files `CF-572` (handbook unit 19 pip row and `--apply` contract), `CF-573` (handbook unit 08 defect rows 4-5 and the understated §1 rule) and `CF-574` (handbook unit 36 six-leg count against legs 7-8). Counts include this commit's own board events: the `CF-571` row, its completion, the `CF-572`, `CF-573` and `CF-574` rows and the delivery audit event, which is the whole of the +4 rows and +6 events. The eleven open defects read unchanged at `74e822b2`: `CF-001`, `CF-002`, `CF-004`, `CF-080`, `CF-110`, `CF-112`, `CF-132`, `CF-136`, `CF-137`, `CF-138`, `CF-139`.

**Status 2026-12-03T16:05Z (board re-measured at `4c80bdd8` — 662 task rows, 1176 events: 321 complete, 19 in_progress, 5 blocked, 317 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors the census in the commit that closes `CF-569` (the docs-lane correction of the public-bind auth-gate prose: `docs/OPERATIONS.md:84` and `:94`, `docs/THREAT-MODEL.md:46`, `:65` and `:81`, `specs/NODE.md:45` and `:56`, and `docs/MVP-PLAN.md:42` had described the pre-`b982803f` reader; implementation commit `1080e83b`, judged run `704ddee5` with `pass_class=judged` and 5/5 criteria graded, exact-head CI run `47130746706` green — the two earlier judge runs, `3fffbad9` and `ed368d53`, were `pass_class=degraded` on provider faults and are preserved unbound) and files `CF-570` (handbook unit 17 re-derivation at the current blob). Counts include this commit's own board events: the `CF-569` row, its completion, the `CF-570` row and the delivery audit event, which is the whole of the +2 rows and +4 events. The eleven open defects read unchanged at `4c80bdd8`: `CF-001`, `CF-002`, `CF-004`, `CF-080`, `CF-110`, `CF-112`, `CF-132`, `CF-136`, `CF-137`, `CF-138`, `CF-139`.

**Status 2026-12-03T13:05Z (board re-measured at `b82de3a5` — 660 task rows, 1172 events: 320 complete, 19 in_progress, 5 blocked, 316 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors the census in the commit that closes `CF-193` verification-only (the public-bind auth gate fix landed earlier in `b982803f`; the closing verdict is run `a1d62993`, task `CF-193`, graded at `27772a46`, tier-1 and tier-2 both PASS with `pass_class=judged` and every leg tool-verified — the two earlier runs on that row, `6e56ac31` and `3336d43b`, were `pass_class=degraded` because the tier-2 lane answered `429`, and `e38bd967` was INCOMPLETE on an evaluator cap). Counts include this commit's own board event: the `CF-193` completion event, which is the whole of the +1 event and of the +1 complete. The eleven open defects read unchanged at `b82de3a5`: `CF-001`, `CF-002`, `CF-004`, `CF-080`, `CF-110`, `CF-112`, `CF-132`, `CF-136`, `CF-137`, `CF-138`, `CF-139`.

**Status 2026-12-03T12:05Z (board re-measured at `bbe09ce4` — 660 task rows, 1171 events: 319 complete, 19 in_progress, 5 blocked, 317 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors the census in the commit that closes `CF-326` verification-only (the board_drift parse/usage/empty-board fix landed earlier in `b298c552`; verdict run `0327065d` grades live HEAD `d6c9b53f` with tier-1 PASS over the full selftest and `pass_class=degraded` because the tier-2 lane answered `429`) and files `CF-565` (the `CF-561` dispatch probe is inert on its schedule: both cron firings recorded rc=127 `hermes not found on PATH`). Counts include this commit's own board events: the CF-326 completion event plus the CF-565 row and its single `task_created` event, which is the whole of the +1 row and +2 events. The eleven open defects read unchanged at `bbe09ce4`: `CF-001`, `CF-002`, `CF-004`, `CF-080`, `CF-110`, `CF-112`, `CF-132`, `CF-136`, `CF-137`, `CF-138`, `CF-139`.

**Status 2026-12-03T10:12Z (board re-measured at `dfa76c4d` — 659 task rows, 1169 events: 318 complete, 19 in_progress, 5 blocked, 317 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors the census in the commit that salvages the stranded 2026-12-03T01:43Z wave: three commits its session left unlanded (`b982803f` CF-193, `b03fcae0` CF-267, `a74d8475` P5G-37) were verified against their own criteria, rebased and fast-forwarded onto main, and the board commit `dfa76c4d` carries notes for those three rows plus the new row `CF-564` (section 64's dsh layer arm FAILs inside the full selftest and PASSes solo on the same tree). Counts include this commit's own board events: one new row and its single `task_created` event, which is the whole of the +1 event. None of the three salvaged rows is closed — the tier-2 lane answered `429` on two runs and the one graded re-grade failed a task criterion that demands an exit status the row itself does not require. The eleven open defects read unchanged at `dfa76c4d`: `CF-001`, `CF-002`, `CF-004`, `CF-080`, `CF-110`, `CF-112`, `CF-132`, `CF-136`, `CF-137`, `CF-138`, `CF-139`.

**Status 2026-12-03T02:55Z (board re-measured at `43c0e6d4` — 658 task rows, 1168 events: 318 complete, 19 in_progress, 5 blocked, 316 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors the census in the commit that records `CF-203`'s close (the one-cause burst / eligible-after-fix / named-dominant-error change, product commit `db463027`, chapter III.M9.S1) — the board-close commit appended the row's completion event, so the published ref advanced to `43c0e6d4`. The verdict bound to the row is run `0382bf6d`, tier-1 and tier-2 both PASS, `pass_class=judged`, graded at `4bfb9561`, whose hosted CI run `47022657672` is green. The eleven open defects read unchanged at `43c0e6d4`: `CF-001`, `CF-002`, `CF-004`, `CF-080`, `CF-110`, `CF-112`, `CF-132`, `CF-136`, `CF-137`, `CF-138`, `CF-139`.

**Status 2026-12-03T02:05Z (board re-measured at `df52e848` — 658 task rows, 1167 events: 317 complete, 19 in_progress, 5 blocked, 317 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** Carrier for the 2026-12-03T01:2x-02:0x board-close flurry (CF-148/CF-203/CF-162 closes appended events without re-anchoring, so section 39 cf099 arms and hosted CI went red at 263a2372) — counts here include this commit's own repair event. Counts include this commit's own board events. The eleven open defects read unchanged at `df52e848`: `CF-001`, `CF-002`, `CF-004`, `CF-080`, `CF-110`, `CF-112`, `CF-132`, `CF-136`, `CF-137`, `CF-138`, `CF-139`.

**Status 2026-12-03T02:50Z (board re-measured at `263a2372` — 658 task rows, 1166 events: 317 complete, 19 in_progress, 5 blocked, 317 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors the census in the commit that closes `CF-562` (the `--if-older` credential-ordering half of `CF-325`, chapter III.M7.S1), which also appends the row's completion event; the fix landed as `019a6bb4` with hosted CI run 47010824050 green (selftest + secrets) and the verdict run `3687f242` bound to that commit (passed=true, pass_class=degraded: the tier-2 evaluator 429'd and left both criteria ungraded, recorded on the row). The eleven open defects read unchanged at `263a2372`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-03T01:55Z (board re-measured with this commit — 658 task rows, 1164 events: 315 complete, 19 in_progress, 5 blocked, 319 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block also closes CF-148 and records the CF-053 AC4 disposition: lane_target.py now attaches the shared-workdir reason to every bad row and no lane workdir was repointed.. The eleven open defects read unchanged: `CF-001`, `CF-002`, `CF-004`, `CF-080`, `CF-110`, `CF-112`, `CF-132`, `CF-136`, `CF-137`, `CF-138`, `CF-139`.

**Status 2026-12-03T01:40Z (board re-measured at `d82b8efb` — 658 task rows, 1162 events: 315 complete, 19 in_progress, 5 blocked, 319 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors the census in the commit that carries the `CF-562` fix — `github-app-token.py --if-older` validates `GITHUB_APP_PRIVATE_KEY_FILE` (present, exactly 0600, parseable) before it may skip, chapter III.M7.S1 — and it demonstrates the `CF-556` law it is written under: the published ref moved three times inside this tick (657/1161 -> 658/1162 and two further tips), so the census is re-measured at the published ref immediately before the commit instead of inherited. The eleven open defects read unchanged at `d82b8efb`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-03T00:55Z (board re-measured at `db463027` — 658 task rows, 1162 events: 314 complete, 19 in_progress, 5 blocked, 320 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors the census in the commit that appends `CF-562` — the `--if-older` credential-ordering half of `CF-325`'s criterion 2, measured still standing after `43e5fe40` closed that row on the narrower junk-integer reading — appending event 1161; it supersedes the `a33d95d8` block, which recorded the releng readiness sweep's NO-GO for a first publication (no repository-owned release contract, no owner statement naming a version and a baseline SHA). The eleven open defects read unchanged at `62dc239c`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-02T21:45Z (board re-measured at `c2fc01ae` — 656 task rows, 1157 events: 313 complete, 19 in_progress, 5 blocked, 319 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors the census in the commit that closes `P5G-32` (M6 §17, carrying product commit `b6e5af13`) as a verification-only row graded at `c2fc01ae`, appending event 1157; `P5G-29` and `P5G-30` were closed in `41ac944d` on product commits `5c583042` and `5f852e0d`. The eleven open defects read unchanged at `c2fc01ae`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`). PM tick `code-factory-pm-2026-12-02-19-48-36` measured the same block from a second angle in board-only commit `e39a99d8`: twelve rows whose acceptance criteria carried unexpanded `<placeholder>` tokens were rewritten to name the concrete value each row already measures, moving the acceptance gate from 116 to 104 failing rows over an unchanged status set, and six of the eleven blockers are PARKED rather than being worked — `CF-001` and `CF-139` (both P0), `CF-132`, `CF-136`, `CF-137` and `CF-138` carry `deferred: true` with `defer_review_by: 2026-12-04` and a `defer_reason` naming the dispatcher-defect wave. A deferred row is still open, so the milestone stays unclaimable; the consequence a reader needs is that no lane will pick any of those six up before that review date.

**Status 2026-12-02T21:25Z (board re-measured at `c2fc01ae` — 656 task rows, 1154 events: 310 complete, 19 in_progress, 5 blocked, 322 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors the census in the same commit that closes `CF-476` (a committed-tree drift mode for `scripts/board_drift.py`, chapter III.M4.S2, product commit `c2fc01ae`), appending event 1154. The eleven open defects read unchanged at `c2fc01ae`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-02T20:25Z (board re-measured at `6d0d532e` — 656 task rows, 1153 events: 309 complete, 19 in_progress, 5 blocked, 323 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors the census in the same commit that closes `P5G-28` on product commit `6d0d532e` (M12 §20, stream pass-through and usage persistence at the commit point), appending event 1153. The eleven open defects read unchanged at `6d0d532e`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-02T19:00Z (board re-measured at `c2461830` — 655 task rows, 1151 events: 308 complete, 19 in_progress, 5 blocked, 323 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors the census in the same delivery that moved it: `c2461830` closes `P5G-31` and `P5G-33` on content commit `1b037e5b` (M8 §18 safety profiles and executor enforcement; Part VI §37 cleanup safety and concurrent reaping), appending events 1145 and 1146, and it supersedes the stale duplicate status paragraph that a prior re-anchor left behind at 1148 events. The eleven open defects read unchanged at `c2461830`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-02T13:18Z (board re-measured at `e1e222b3` — 655 task rows, 1143 events: 302 complete, 20 in_progress, 5 blocked, 328 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors after the CF-560 close `e1e222b3` (verification-only on evidence run `c86afdcc`, judged PASS at `3c0c35a0`). The eleven open defects read unchanged at `e1e222b3`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-02T12:37Z (board re-measured at `b0bb9cdc` — 655 task rows, 1142 events: 301 complete, 21 in_progress, 5 blocked, 328 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors after the CF-560 close `b0bb9cdc` (verification-only on evidence run `c86afdcc`, judged PASS at `3c0c35a0`). The eleven open defects read unchanged at `b0bb9cdc`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-02T12:10Z (board re-measured at `3f36b2e8` — 655 task rows, 1141 events: 300 complete, 22 in_progress, 5 blocked, 328 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors after the CF-560 close `3f36b2e8` (verification-only on evidence run `c86afdcc`, judged PASS at `3c0c35a0`). The eleven open defects read unchanged at `3f36b2e8`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-02T12:06Z (board re-measured at `3f36b2e8` — 655 task rows, 1141 events: 300 complete, 22 in_progress, 5 blocked, 328 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors after the CF-560 close `3f36b2e8` (verification-only on evidence run `c86afdcc`, judged PASS at `3c0c35a0`). The eleven open defects read unchanged at `3f36b2e8`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-02T11:42Z (board re-measured at `fbe4fef7` — 655 task rows, 1137 events: 300 complete, 18 in_progress, 5 blocked, 332 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors after the CF-560 close `fbe4fef7` (verification-only on evidence run `c86afdcc`, judged PASS at `3c0c35a0`). The eleven open defects read unchanged at `fbe4fef7`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-02T11:31Z (board re-measured at `580d75a6` — 655 task rows, 1136 events: 299 complete, 18 in_progress, 5 blocked, 333 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors after the CF-560 close `580d75a6` (verification-only on evidence run `c86afdcc`, judged PASS at `3c0c35a0`). The eleven open defects read unchanged at `580d75a6`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-02T10:50Z (board re-measured at `d354cce2` — 655 task rows, 1135 events: 298 complete, 18 in_progress, 5 blocked, 334 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors after the CF-560 close `d354cce2` (verification-only on evidence run `c86afdcc`, judged PASS at `3c0c35a0`). The eleven open defects read unchanged at `d354cce2`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-02T10:35Z (board re-measured at `d354cce2` — 655 task rows, 1135 events: 298 complete, 18 in_progress, 5 blocked, 334 pending; 0 duplicate ids, 0 malformed lines): NOT MET.** The eleven open defects read unchanged at `02dc549e`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`) ; `CF-080`, `CF-132` (`pending`) ; `CF-110`, `CF-112` (`blocked`). This block re-anchors after the CF fast-loop landings of `02dc549e` (CF-560: the signed-read UNVERIFIED verdict is reachable — exit 3 with remedies — and the dead unsigned-read arm is removed with its handbook caveats replaced by the measured path; unnumbered selftest arm with a da309d1f red control) and `39adc302` (CF-458 batch 5: gate arms on 8 rows, CF-216/CF-317 honestly skipped, audit 142→134 failing). 1134 events counted at `59ab1748` (CF-264 closed on evidence run 46fcfe59, judged PASS at `d70f1abf`).

**Status 2026-12-02T06:01Z (board re-measured at `77b8a92c` — 655 task rows, 1129 events: 292 complete, 18 in_progress, 5 blocked, 340 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors after this driver's CF-560 filing + CF-264 second re-scope `77b8a92c` (CF-560 NEW: the crier-connect UNVERIFIED exit-3 arms are dead code, RED measured by judge run `551a55c8` item 4 with fixture curl + fixture bunker — 401/403 → `CRIER: NOT CONNECTED (1)`, no fixture reaches exit 3; CF-264 re-scoped to the corrected citation artifact + handbook CF-560 caveats; duplicate-dispatch disclosure inside: the sibling canon lane's `f8b0270d` closed CF-271/CF-279/CF-296/CF-300 on their own graded evidence from the same wave worktrees, kept theirs, 654→655 rows, 1127→1129 events). The eleven open defects read unchanged at `77b8a92c`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-02T05:29Z (board re-measured at `50a66704` — 654 task rows, 1127 events: 292 complete, 18 in_progress, 5 blocked, 339 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors after the CF fast-loop close of `CF-271`, `CF-279`, `CF-296`, `CF-300` (evidence runs `ff0593f8`, `5effb79e`, `65d2832a`, `a79be482`, each tier-1 full selftest EXIT=0 + tier-2 COMPLETE with zero ungraded criteria at the pre-rebase equivalent tree `d2420800`; the five product commits were then rebased onto `9d5ac45c` with per-commit diffs preserved, and task-complete re-grades the landed tip; 1123→1127 events). The eleven open defects read unchanged at `50a66704`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-02T04:52Z (board re-measured at `c14a79b0` — 654 task rows, 1123 events: 288 complete, 18 in_progress, 5 blocked, 343 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors after the CF-310 close `c14a79b0` (gitreins judge `dd043d69` tier-1 full selftest PASS + tier-2 PASS; node_freshness now reports a failed fetch regardless of behind, --json usage refusals are JSON, and the --workdir docstring names its ref-only fetch; product commit `8c7f721a`, 1122→1123 events). The eleven open defects read unchanged at `c14a79b0`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-02T04:35Z (board re-measured at `31cffec7` — 654 task rows, 1122 events: 287 complete, 18 in_progress, 5 blocked, 344 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors after the CF-309 close `31cffec7` (gitreins judge `8691f3b7` tier-1 full selftest PASS + tier-2 PASS; check_scan_scope claim token is case-insensitive and `--log-opts` is parsed from a gitleaks command span, 1121→1122 events). The eleven open defects read unchanged at `31cffec7`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-02T03:38Z (board re-measured at `9d585461` — 654 task rows, 1121 events: 286 complete, 18 in_progress, 5 blocked, 345 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors after the CF-261 verification-only close `9d585461` (gitreins verdict `446c26a5` tier-1 full selftest EXIT=0 + tier-2 COMPLETE at tip `ac695b30`; task-complete re-grade `12459de1` Overall PASS, pass_class degraded disclosed; 1120→1121 events). The eleven open defects read unchanged at `9d585461`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-02T02:45Z (board re-measured at `4c03a29c` — 654 task rows, 1120 events: 285 complete, 18 in_progress, 5 blocked, 346 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors after the CF-559 root-cause fix `4c03a29c` (install-gitreins `check()` pip probe now measures venv pip / parent ensurepip — the host-only CF-266 red that blocked every local commit is gone; CF-559 re-scoped in place in the same commit, 1119→1120 events). The eleven open defects read unchanged at `4c03a29c`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-02T00:54Z (board re-measured at `0a9e5fbc` — 653 task rows, 1117 events: 285 complete, 18 in_progress, 5 blocked, 345 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors after the CF-53 rip close `0a9e5fbc` (CF-530, CF-536, CF-537 complete on evidence runs `7875a63e`, `916bc8c9`, `529b1a6d`; the close appended three board events, 1114→1117). The eleven open defects read unchanged at `0a9e5fbc`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-01T23:28Z (board re-measured at `0117a23d` — 653 task rows, 1114 events: 282 complete, 19 in_progress, 5 blocked, 347 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors after the releng audit commit `0117a23d` appended one audit event (1113→1114) with no row change; it follows the sync tick board close `cc1a6baa` (`INT-CI-20261130-02` complete — verification-only close of the disposition committed in `9fc1400b`: gitreins run `29aa23e3` graded the saved note PASS at `a628d13e` (pass_class `degraded`, disclosed in the row note), task-complete re-grade verdict `86e2c788` Overall PASS with the row's gh command set re-run live; named failure `46331420365` superseded by `c13e6734`, hosted CI `46698033970` success at `a628d13e`; structural write-path repair stays with pending `CF-556`). The eleven open defects read unchanged at `0117a23d`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-01T10:26Z (board re-measured at `1534a3d0` — 653 task rows, 1112 events: 281 complete, 19 in_progress, 5 blocked, 348 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors after the sync tick board close `1534a3d0` (CF-531 complete — verification-only close bound to gitreins run `c36a20b0`, verdict `854bc3e8`, task-matched, graded at `ed7fc408`; re-grade attempt `cc46e975` FAIL/needs_review is the standing stale-PRD class and is disclosed in the row note) and filed `CF-558` (guard host-toolchain arm load-flake, off-by-one `sub_e2d2d7`). The eleven open defects read unchanged at `1534a3d0`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-01T08:45Z (board re-measured at `222ec42e` — 652 task rows, 1110 events: 280 complete, 19 in_progress, 5 blocked, 348 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** This block re-anchors after `222ec42e` filed `CF-557` (the TR-251 close deadlock above: `boardctl` refuses `complete` for `INT-CI-20261130-02` without a task-matched PASS run, and `gitreins task complete` refuses while the row is pending — both refusals quoted verbatim in the row); the row itself remains `pending` with its disposition committed in `9fc1400b`. The eleven open defects read unchanged at `222ec42e`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-12-01T08:12Z (board re-measured at `9fc1400b` — 651 task rows, 1109 events: 280 complete, 19 in_progress, 5 blocked, 347 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** The `CF-532` close commit `9fc1400b` landed the row `complete` at `d3870f1e` bound to gitreins run `a9becc2e` (console `6f39b965`: tier-1 full battery PASS, tier-2 PASS COMPLETE, fix_verification 0 findings, Overall PASS), and the gitreins lifecycle recorded a second Overall PASS re-grade `89c46e07`; it also committed the `INT-CI-20261130-02` disposition note (assessed run `46331420365` at `4ac7afb4`, arms `cf099-snapshot-green` and `cf099-snapshot-rows-red`, superseding green runs `46340538161` at `c13e6734`, `46583274776` at `5b35c9df`, `46588076199` at `d3870f1e`; structural repair left with pending `CF-556`). That row stays `pending`: TR-251 requires a task-matched grading run before `complete`, and four seat runs (`f211c37f`, `4bcf8be3`, `730686de`, `46ae7df0`, `b87d290a` lineage) each capped overall FAIL on the row still being pending — the circularity is now itself a filed blocker rather than a silent loop. The `in_progress` count rose 17→19 because the paused fast-build loop's `CF-536` and `CF-540` claims are carried in the committed tree; this tick did not act on them. This paragraph re-anchors the live block to the published census (the write-path defect tracked by `CF-556` still requires a separate re-anchor commit after every board append). The eleven open defects read unchanged at `9fc1400b`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-11-30T19:22Z (board re-measured at `b4374dd2` — 651 task rows, 1105 events: 279 complete, 17 in_progress, 5 blocked, 350 pending; 0 duplicate ids, 0 malformed lines): NOT MET, membership unchanged.** The `INT-CI-20261130-02` filing commit `b4374dd2` appended its row and event without re-anchoring the live block, and hosted run `46352509150` failed the selftest gate on that tip (the failed-step log was not retrievable; the failing arms were re-derived locally on the same tree: `cf099-drift` census plus the two `cf099` snapshot arms — block 650/1104 vs published 651/1105). This paragraph re-anchors the block to the published census ahead of the CF-556 write-path fix. The same commit lands the CF-532 chapter section (section 21 bunker lane delivery profile in M9, citing specs/M13-chat-gateways.md R3 and R4), completed in worktree wt/CF-532 (claimed by the fast-build loop at 12:35:27Z alongside CF-536/CF-540 without landing; this sync tick verified the claim sessions in state.db, re-verified the section against the spec, and landed it). The eleven open defects read unchanged at `b4374dd2`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-11-30T02:12Z (board re-measured at `1ca7f66c` — 650 task rows, 1104 events: 279 complete, 17 in_progress, 5 blocked, 349 pending; 0 duplicate ids,
0 malformed lines): NOT MET, membership unchanged.** The CF-555 close landed in `1ca7f66c` (row `complete` at worker commit `ba0674b7`, judge run `ffd4fa3c`
overall PASS; the task-complete re-grade `992d93bb` passed at the same tip with a degraded pass class — disclosed in the row note). The close event moved
the board from 1103 to 1104 events; this paragraph re-anchors the live block ahead of the CF-556 write-path fix.
The eleven open defects read unchanged at `1ca7f66c`: `CF-001`, `CF-002`, `CF-004`,
`CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`);
`CF-110`, `CF-112` (`blocked`).

**Status 2026-11-30T00:56Z (board re-measured at `eef714c1` plus the CF-556 filing committed here:
650 task rows, 1103 events: 278 complete, 17 in_progress, 5 blocked, 350 pending; 0 duplicate ids,
0 malformed lines): NOT MET, membership unchanged.** `INT-CI-20261129-01` classified the hosted
selftest failures this evening as one class: `§39 cf099-drift` grades the live status block's census
against the board at the published ref, and every board commit that appends a row or an event moves
the ref without re-anchoring the block. Run `46310989518` failed at `39a545ba` (block 647/1096, ref
648/1097 — the CF-555 filing), run `46323400476` failed at `406a6fa3` (block 648/1097, ref
649/1101 — four board commits landed unanchored), and run `46330030614` failed at `ca349244` (the
classifier closeout event). Commit `c1474529` re-anchored the block and run `46327631887` is the
exact green successor on that head; the classifier row's closeout event landed in `ca349244` and
the full re-anchor is `eef714c1` (run `46330936123` green). `CF-556` was filed `pending` (P3,
chore): the write path must own the re-anchor, not a follow-up commit; this paragraph is that
filing's anchor.
The eleven open defects read unchanged at `eef714c1`: `CF-001`, `CF-002`, `CF-004`,
`CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`);
`CF-110`, `CF-112` (`blocked`).

**Status 2026-11-29T21:16Z (board re-measured at `39a545ba` — 648 task rows, 1097 events: 277
complete, 17 in_progress, 5 blocked, 349 pending; 0 duplicate ids, 0 malformed lines): NOT MET,
membership unchanged.** `CF-555` was filed `pending` (P3, reader defect: `scripts/board_read.py
--next` prints a row whose `deferred` flag is true and whose `defer_review_by` is still future, so
the deferred, premise-disproved `CF-132` was handed to two consecutive foremen as next work; the
fix row names `P3B-28` as the eligibility umbrella rather than re-designing it). Filing commit
`39a545ba` appended one task row and one event, so this paragraph re-anchors the live block.
The eleven open defects read unchanged at `39a545ba`: `CF-001`, `CF-002`, `CF-004`, `CF-136`,
`CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112`
(`blocked`).

**Status 2026-11-29T21:05Z (board re-measured at `4ec99c85` — 647 task rows, 1096 events: 277
complete, 17 in_progress, 5 blocked, 348 pending; 0 duplicate ids, 0 malformed lines): NOT MET,
membership unchanged.** `CF-545` closed `complete` (formatter-only re-wrap of
`scripts/node_gateways_merge.py` so the whole-tree formatter gate is green at `81b5d4a1`; judge run
`1aa81ca9` verdict `39e06086` and `task complete` run `316b2042` both graded that tip; the
board-close commit `4ec99c85` appended the event this paragraph re-anchors, and the hosted selftest
that went red on `3e242b2a` for the same one-event lag is the class this re-anchor closes).
The eleven open defects read unchanged at `4ec99c85`: `CF-001`, `CF-002`, `CF-004`, `CF-136`,
`CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112`
(`blocked`).

**Status 2026-11-29T19:00Z (board re-measured at `3e242b2a` — 647 task rows, 1095 events: 276
complete, 17 in_progress, 5 blocked, 349 pending; 0 duplicate ids, 0 malformed lines): NOT MET,
membership unchanged.** `CF-232` closed `complete` (docs correction: the foreman runs on the
project bunker node, not the control host — `AGENTS.md` and `specs/FLEET-MEMORY.md` corrected;
judge run `f2809b67` verdict `3509e6b7` PASS DEGRADED at the graded tip `561e89d6`, re-graded by
`task complete` as run `41dcc5c2` verdict `2b39910b` PASS, and its own board-close commit
`3e242b2a` appended the event that this paragraph re-anchors).
The eleven open defects read unchanged at `3e242b2a`: `CF-001`, `CF-002`, `CF-004`, `CF-136`,
`CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112`
(`blocked`).

**Status 2026-11-29T16:32Z (board re-measured at `4205515f` — 647 task rows, 1094 events: 275
complete, 17 in_progress, 5 blocked, 350 pending; 0 duplicate ids, 0 malformed lines): NOT MET,
membership unchanged.** `CF-049` closed `complete` by verification (rebase-residue row, resolution
(a) recorded: rebase state absent, HEAD attached `refs/heads/main`, 0 ahead of `origin/main`,
stale 0-byte board lock removed, `bash tests/selftest.sh` PASS committed as
`.coding-hermes/evidence/cf049/selftest-2026-11-29-pass.out`; judge run `b4804403` verdict
`f16c9d80` tier1+tier2 PASS pinned to `318aeb8c`, the evidence-only commit disclosed as
completion debt in the row note) since the `2026-11-29T14:41Z` paragraph below; the board-close
commit `4205515f` appended one event, so this paragraph re-anchors the live block per the
fail-closed probe contract. The eleven open defects read unchanged at `4205515f`: `CF-001`,
`CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132`
(`pending`); `CF-110`, `CF-112` (`blocked`).

**Status 2026-11-29T14:41Z (board re-measured at `d46ccc21` — 647 task rows, 1093 events: 274
complete, 17 in_progress, 5 blocked, 351 pending; 0 duplicate ids, 0 malformed lines): NOT MET,
membership unchanged.** `CF-554` closed `complete` (the section=80 DispatcherPin arm repaired at
`eb3382c5`; judge `ee6ded58` tier1+tier2 PASS; the section=80 red that taxed every commit onto the
`--no-verify` exception is gone) since the `2026-11-29T12:58Z` paragraph below; the board-close
commit `d46ccc21` moved the census, so this paragraph re-anchors the live block per the fail-closed
probe contract. The eleven open defects read unchanged at `d46ccc21`: `CF-001`, `CF-002`, `CF-004`,
`CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`);
`CF-110`, `CF-112` (`blocked`).

**Status 2026-11-29T12:58Z (board re-measured at `d204645a` — 647 task rows, 1092 events: 273
complete, 17 in_progress, 5 blocked, 352 pending; 0 duplicate ids, 0 malformed lines): NOT MET,
membership unchanged.** `P5G-27` closed `complete` and one row arrived (`CF-554`, the section=80
selftest red) since the `2026-11-29T10:31Z` paragraph below; the board-close commit `d204645a`
moved the census, so this paragraph re-anchors the live block per the fail-closed probe contract.
The eleven open defects read unchanged at `d204645a`: `CF-001`, `CF-002`, `CF-004`,
`CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`);
`CF-110`, `CF-112` (`blocked`).

**Status 2026-11-29T10:31Z (board re-measured at `ad01040f` — 646 task rows, 1090 events: 272
complete, 17 in_progress, 5 blocked, 352 pending; 0 duplicate ids, 0 malformed lines): NOT MET,
membership unchanged.** Ten rows closed `complete` since the `2026-11-27T18:45Z` paragraph below
(`CF-426`, `CF-543`, `CF-551`, `CF-552`, `CF-553`, `INT-CI-20261128-01`, and the P5G wave rows
`P5G-23` through `P5G-26`); the three rows that arrived inside the window (`CF-552`, `CF-553`,
`INT-CI-20261128-01`) all closed `complete` in it. A fresh end-to-end demonstration remains
unverified; the open defects below prevent claiming the milestone is met.
The eleven open defects read unchanged at `ad01040f`: `CF-001`, `CF-002`, `CF-004`,
`CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`);
`CF-110`, `CF-112` (`blocked`).
Leg-adjacent rows outside the blocker list, one clause each: `CF-365` (in_progress on the board)
calls for a directive-leg probe: one scheduler dispatch consumed by the node bus worker
`--once`; its current execution status was not verified here. `CF-347` (blocked) is the node
credential-law spec gap and stops none of the four legs. `CF-121` re-anchored this block to the
published ref: `docs/audits/cf099-prd-drift-probe.sh` now grades the census this paragraph
states against the board at `origin/main` (its `CF099_REF` override names another ref), so the
present-tense counts above go stale loudly instead of silently.

**Status 2026-11-27T18:45Z (board re-measured at `34fb1aa7` — 643 task rows, 1073 events: 262
complete, 17 in_progress, 5 blocked, 359 pending; 0 duplicate ids, 0 malformed lines): NOT MET,
membership unchanged, one leg-adjacent probe now in flight.** Thirty rows closed `complete` since
the `daf27fbb` paragraph (`CF-163`, `CF-240`, `CF-246`, `CF-335`, `CF-345`, `CF-346`, `CF-355`,
`CF-360`, `CF-361`, `CF-366`, `CF-385`, `CF-475`, `CF-526`, `CF-528`, `CF-529`, `CF-533`,
`CF-534`, `CF-535`, `CF-538`, `CF-539`, `CF-542`, `CF-544`, `CF-546`, `CF-547`, and the tightened
P5G wave rows `P5G-17` through `P5G-22`). A keyword scan of titles and acceptance fields found
12 candidate rows, but this is not an exhaustive search for milestone evidence and the closure
claims were not independently verified. A fresh end-to-end demonstration remains unverified; the
open defects below prevent claiming the milestone is met. The eleven open defects read unchanged at `34fb1aa7`: `CF-001`, `CF-002`, `CF-004`,
`CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`);
`CF-110`, `CF-112` (`blocked`). Leg-adjacent rows outside the blocker list, one clause each:
`CF-365` (in_progress on the board) calls for a directive-leg probe: one scheduler dispatch
consumed by the node bus worker `--once`; its current execution status was not verified here.
`CF-347` (blocked) is the node credential-law spec gap and stops
none of the four legs. The 2026-11-22T15:58Z paragraph below remains the trail for the
`CF-131` close.

**Status 2026-11-22T15:58Z (board re-measured at `daf27fbb` — 619 task rows, 1007 events: 232
complete, 17 in_progress, 4 blocked, 366 pending; 0 duplicate ids): NOT MET, one leg closed and
the open list shrinks.** Supersedes the open-defects membership of the `14:25Z` paragraph below:
`CF-131` closed `complete` (code `e3794bfa`, merges `f4f9f39f`/`16f99fd1`, verdicts `dd1b39f9`/
`257da803`) and left this list 2026-11-22 — a completion reply that echoes the task body no longer
refuses `403 GUARD_BLOCKED`; the node carries dispatch-controlled text only as bounded identity in
plain members, `deliver()` declines a guard-shaped body with a named `guard` row before any POST,
and the guard transcription is pinned to crier's shipped seed table with a completeness check. The
eleven remaining open defects read `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`,
`CF-139` (`in_progress`); `CF-080`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`). The three
absent legs stand unchanged: no `complete` row is a commit produced on a node, none recomputes an
artifact digest from pulled bytes on the control host, and none records a FAIL from a deliberately
broken gate. The `14:25Z` paragraph is left in place as the trail.

**Status 2026-11-22T14:00Z (board re-measured at `e6b23a80` — 616 task rows, 998 events: 228
complete, 16 in_progress, 4 blocked, 368 pending; 0 duplicate ids): NOT MET, no membership change
in the blocker list and no leg change.** Two rows closed `complete` since the `12:40Z` paragraph
(`CF-316` — the fleet-memory index writer, and `CF-336` — the public-template boundary in the
tracked docs); neither title nor acceptance criteria names a commit produced on a node, a digest
recomputed from pulled bytes on the control host, or a FAIL from a deliberately broken gate, so the
three absent legs and the three documented false-positive keyword hits stand. `CF-131` reads
`pending` in the committed board at this tip; the working-copy line that flips it to `in_progress`
with a `wt/CF-131` worktree stamp is an uncommitted live-writer claim from
2026-11-22T13:40:02Z and is deliberately not counted here. The open defects remain the same
twelve at their committed-tree statuses: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`,
`CF-138`, `CF-139` (`in_progress`); `CF-080`, `CF-131`, `CF-132` (`pending`); `CF-110`, `CF-112`
(`blocked`). This paragraph certifies the membership scan only; the three-leg row-by-row reading
is still the one the `2026-11-20T07:12Z` block describes.

**Status 2026-11-22T12:40Z (board re-measured at `854441a7` — 616 task rows, 994 events: 226
complete, 18 in_progress, 4 blocked, 368 pending): NOT MET, no membership change and no leg change.**
The census at this tip parses with no malformed line and no duplicate id. Eight rows closed
`complete` between `878e8c71` and `854441a7` (`CF-253`, `CF-313`, `CF-321`, `CF-322`, `CF-390`,
`CF-513`, `CF-515`, `CF-522`, plus the newly created `CF-523`); none of the nine is a commit produced
on a node, none recomputes an artifact digest from pulled bytes on the control host, and none
records a FAIL from a deliberately broken gate — the same keyword scan over the 226 `complete`
rows' titles and acceptance criteria reproduces only the three documented false-positive hits
(`CF-202`, `CF-396`, `CF-443`) and gives none of the new closes. Two further rows (`CF-316`,
`CF-336`) moved `pending` → `in_progress`, and `CF-524` arrived `pending`; `CF-512` (the tier-1
`hook_timeout` fail-open guard) is still `pending` at this tip, and `CF-133` remains `complete`.
The open defects at this tip are therefore the same twelve the paragraph below re-read at
`878e8c71`: `CF-001`, `CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` (`in_progress`);
`CF-080`, `CF-131`, `CF-132` (`pending`); `CF-110`, `CF-112` (`blocked`). This paragraph certifies
the membership scan only; the three-leg row-by-row reading is still the one the
`2026-11-20T07:12Z` block describes.

**Status 2026-11-22T00:48Z (board re-measured at `878e8c71` — 614 task rows, 980 events: 217
complete, 16 in_progress, 4 blocked, 377 pending): NOT MET, and one membership correction.** This
paragraph supersedes the membership of the blocker list in the status blocks below, not the
measurements those blocks record: `CF-133` closed at `59953ec2` (tier-1 `PASS`, evidence run
`6370118d`, closed 2026-11-21T15:52:08Z), and it was still `pending` at every tip the earlier
blocks pin (`0d50d6f0`, `f49fb016`, `9f7cd648`, `fc26da9b`), so those lists were correct when they
were written. The open defects are therefore twelve, re-read by id at `878e8c71`: `CF-001`,
`CF-002`, `CF-004`, `CF-136`, `CF-137`, `CF-138`, `CF-139` `in_progress`; `CF-080`, `CF-131`,
`CF-132` `pending`; `CF-110`, `CF-112` `blocked`. The nine further `in_progress` rows and the two
further `blocked` rows named in the blocks below are unchanged, and the census parses 614 rows with
no malformed line and no duplicate id. Twenty-two rows closed `complete` between `9f7cd648` and
`878e8c71`; by title and acceptance-criteria scan none of them is a commit produced on a node, none
recomputes an artifact digest from pulled bytes on the control host, and none records a FAIL from a
deliberately broken gate, so the three absent legs are unchanged. This paragraph certifies that
membership scan only: the three-leg check itself was last measured at `9f7cd648`, and re-certifying
it needs the row-by-row reading those blocks describe, not a title grep.

**Status 2026-11-21T11:43Z (board re-measured at `f49fb016` — 604 task rows, 963 events: 210
complete, 16 in_progress, 4 blocked, 374 pending): NOT MET, and the three legs are still absent —
re-scanned rather than re-asserted.** The scan behind the 2026-11-20 paragraph was re-run at
`fc26da9b` over the title and acceptance criteria of all 209 then-`complete` rows for the three legs.
It returned seven hits and each was read: `CF-013` and `CF-202` are absence findings that *name* the
missing digest recomputation, `CF-302` and `CF-315` are the commit-attribution rows, `CF-396` and
`CF-443` match the word "broken" in an unrelated sense, and `P5G-12` is the release-manifest
specification. None is a commit produced on a node, none recomputes an artifact digest from pulled
bytes on the control host, and none records a FAIL from a gate deliberately made to fail. At
`f49fb016` the same seven rows were re-read by id and all seven are still `complete`; the one row
that has closed since — `CF-507`, the `--check` agent row measuring a named agent id rather than an
exit status — adds no hit, because it names no commit produced on a node, no digest recomputed from
pulled bytes and no deliberate gate FAIL. So the leg status is unchanged, and is stated with the hits
that were inspected and rejected rather than by absence of evidence. The open defects at `f49fb016`
are the thirteen blocker rows at their 2026-11-20 statuses — `CF-001`, `CF-002`, `CF-004`, `CF-136`,
`CF-137`, `CF-138`, `CF-139` `in_progress`; `CF-080`, `CF-131`, `CF-132`, `CF-133` `pending`;
`CF-110`, `CF-112` `blocked` — plus the nine further `in_progress` rows `CF-003`, `CF-005`,
`CF-053`, `CF-079`, `CF-204`, `CF-206`, `CF-249`, `CF-268`, `CF-483` and the two further `blocked`
rows `P5G-05`, `P5G-09`. The 374 `pending` rows are open by definition and are not enumerated here.

**`complete` does not mean gradable, and this paragraph measures the legs accordingly.** At
`fc26da9b`, 41 of 209 `complete` rows (19%) and 136 of 375 `pending` rows (36%, 31 of them P0/P1)
carry acceptance criteria containing no command, path, exit code or number — text a reader can agree
with but nobody can re-run. The `P5G` specification wave is the worst case: 33 of its 38 rows carry
the same three-clause prose ("the normative specification answers this question explicitly"), and 14
of them (`P5G-01`, `-02`, `-03`, `-04`, `-06`, `-07`, `-08`, `-10`, `-11`, `-12`, `-13`, `-14`,
`-15`, `-16`) were closed `complete` on it. Those rows are a record of what the wave's authors
believed, not evidence that the specification exists; certifying the milestone means reading the
chapter, never counting the row. This tick converted `P5G-17` through `P5G-33` — the 17 `pending` P1
rows in that wave — from prose into four re-runnable arms: the cited chapter contains a section that
names the row id (`grep -c 'P5G-17' <chapter>` >= 1) and carries the five labelled lines `Actor:`,
`Data shape:`, `Ordering:`, `Failure behavior:`, `Recovery rule:`; the section ships one deterministic
artifact plus the command that validates it and its exit code; every repository path it cites resolves
(`test -e` on each extracted path prints nothing); and the section pins the version or commit it was
measured against. The row is not tightened because the text reads better — it is tightened because a
stranger can run those four checks and get an answer. Left for later ticks: 119 bare `pending` rows
and the 41 bare `complete` ones, which are a measurement problem (nothing can re-open them
mechanically) before they are a documentation problem.

**Status 2026-11-20T07:12Z (board re-measured at `9f7cd648` — 590 task rows, 930 events: 195
complete, 16 in_progress, 4 blocked, 375 pending): NOT MET, and the three legs the 2026-11-04
paragraph names as absent are still absent.** Checked by scanning every `complete` row at
`9f7cd648` for the three legs: no complete row is a commit produced on a node, no complete row
recomputes an artifact digest from pulled bytes on the control host, and no complete row records a
FAIL from a deliberately broken gate. The nearest rows and why each falls short: `CF-315`
(`1d2c889d`) makes a node commit *attributable* — `Run-Id:` trailer plus the selftest §42 proof —
but no node has produced one; `CF-302` hardens the lander's refusal of an unattributed branch, not
the digest round trip; `CF-110` stays `blocked` on node teardown. The counts and prose in the
2026-11-04 paragraph below still reproduce at the tips it names; it is superseded only where this
paragraph measures a changed tree. It supersedes the 2026-11-04 blocker leg in measurement, not in
membership: the open defects these three legs still depend on are `CF-001`, `CF-002`, `CF-004`,
`CF-136`, `CF-137`, `CF-138` and `CF-139` (`in_progress`), `CF-080`, `CF-131`, `CF-132` and
`CF-133` (`pending`), and `CF-110` and `CF-112` (`blocked`) — all thirteen re-checked on the board
at `0d50d6f0`, none `complete`, and the closed-membership reasons in the 2026-11-04 list below still
stand.

**Status 2026-11-04T09:34Z (board re-measured at `aef18d2` — 161 task rows, 322 events: 54 complete,
8 in_progress, 99 pending; the previous snapshots still reproduce at the tips they name — `171bf23`
carried 158 rows / 308 events at 52/8/98 and `bc68e59` 148 / 273 at 49/8/91; the node-run evidence
below is the 02:35Z measurement at `d02916e`): NOT MET.** One leg moved since the `80fca8b`
measurement: a directive is now recorded arriving at a node and executing there. The dispatch at
19:37:51 handed the node the envelope itself as its prompt (`CF-139`, P0, open), and two later node
runs ended `exit 124` at a 32.1 s caller-derived kill instead of the old 243.4 s constant, with the
node's inbox empty afterwards (`CF-137`, `CF-138`, both `in_progress` pending a resolvable verdict).
Those runs are the board's and the implementing commits' record; no re-runnable control-host proof of
them ships in this repository, so the leg is named, not certified. Still absent: a commit produced on
a node, an artifact digest recomputed from pulled bytes on the control host, and a recorded FAIL from
a deliberately broken gate there. `CF-075` and `CF-077` remain closed (`77caa02` + selftest §16;
`1232f7a` + §17/§18) — with one reader trap disclosed rather than hidden: `CF-077`'s verdict artifact
(`.gitreins/history/2026-11-03/410022a2/verdict.json`) binds `1dfb58b8`, the pre-rewrite copy of the
same fix, and no branch contains that object; the closure stands on the row's `commit_hash`
`1232f7a`, which is an ancestor of `origin/main` (`CF-181`, open, owns the repair of that pointer). The other row this list gained on 2026-11-04, the node-create `CRIER_URL` gap
`CF-126`, was closed at `85f852b` on the `dd7f64bc` verdict, so it is not listed among the blockers.
Rows that are open, leg-adjacent and deliberately EXCLUDED from the blocker list, one clause each so membership stays decidable at `aef18d2`: `CF-162` (verify-node.sh has no bus leg) and `CF-163` (the public `master` lineage) stop none of the four legs and stay board-only, as do the three rows the dogfood lane filed after the `1aeb0c7` measurement — `CF-172` (a layer-40 message tells the caller to pass `--repo` it already passed), `CF-173` (the layer-00 reach probe records `000` when `--max-time` cuts a transfer, so a URL that answered 200 reads unreachable) and `CF-174` (a harness `version` row prints `PASS` with an empty measurement) — plus `CF-183` (the
adapter certified any `hermes` on `PATH` as the pin, so the harness-identity row could not fail; it
CLOSED at `5069c0a` on verdict `a539f890`, so it is no longer an open row and leaves this list — the
reason it was never a leg blocker stands: the directive leg needs a gateway that answers, not a
certified pin). The list is open rows only, and that is checkable rather than editorial:
`jq -r 'select(.id=="CF-183")|.status' .coding-hermes/board/tasks.jsonl` printed `complete` at
`aef18d2`, which is why it moved here. Every other open row is outside these legs by subject — v1-scope features (`CF-003`, `CF-006`), node sizing (`CF-007`), scheduler throughput (`CF-134`) and the repository/tooling rows below `P1`.
<!-- milestone-blockers:begin -->
The open defects this milestone's legs depend on are `CF-080` (`--apply` clones
the workspace after the bus layer has already FAILED, manufacturing the repo-with-no-bus node
`AGENTS.md` rule 9 forbids), the never-exercised legs `CF-001` (scheduler→crier dispatch has never
completed a full arm/tick cycle), `CF-004` (no round trip through the node's own gateway), requirement
`CF-110` (no destroy path ships — a requirement id from the table above, which also carries a board row
of the same id; the row is `blocked`, so this id now resolves as `row=blocked`, not as a
requirement with no row) and requirement `CF-112` (no `dispatch-targets.jsonl` consumer ships —
likewise both a requirement row and a `blocked` board row, never `complete`), one row that stops
a leg and was missing from this list before 2026-11-04 — `CF-002` (P0: a node turn dies at
`agent init failed: No inference provider configured`, so the "commit produced on a node" leg cannot
be reached) — plus the dispatch
defects the live runs exposed: `CF-132` (no receive-side idempotency key), `CF-136` (a dispatch row never reaches a terminal state when its
tick times out), `CF-137` (a failed dispatch is never acked, so it redelivers the same failure
forever) and `CF-138` (the dispatcher still kills a real task on a caller-derived timeout — 32.1 s in
the 02:35Z runs; the old 243 s constant the row's title names is in no shipped file, `grep -rn '243'
scripts/ specs/` = 0 hits) far below the 15 m 40 s the scheduler budgets for the same tick — then
`CF-139`.
<!-- milestone-blockers:end -->

Closed since this list was written (`row=complete`, so it is no longer a blocker and the check
rejects a citation of it): `CF-133` — the node emitted a result dialect `specs/ENVELOPE.md` did not
define; the completed/failed envelope now carries `harness.served_model` as `specs/ENVELOPE.md:96`
defines it (code `b9d60860`, close `09ca606a`, verdict `839c3bb6`), with the requested-vs-served
gap it cannot close by itself left open as `CF-521`. It left this list 2026-11-21, the day the row
closed. Then `CF-131` — a completion reply that echoes the task body was refused `403
GUARD_BLOCKED`, so the tick never settled; the node now carries dispatch-controlled text only as
bounded identity in plain members (verbatim text stays in base64 `reply_b64`), `deliver()` declines
a guard-shaped body with a named `guard` row before any POST, and the guard transcription is
pinned byte-for-byte to crier's shipped seed table with a completeness check (code `e3794bfa`,
merge `f4f9f39f`, coverage completion `16f99fd1`, verdicts `dd1b39f9`/`257da803`). It left this
list 2026-11-22, the day the row closed. Then `CF-150` — the documented create path staged no `dashboard.basic_auth`, so
`install-hermes.sh` refused the public bind and a node created by the documented path never started
the gateway the directive leg has to reach (reproduced 2026-11-04T06:13Z:
`installer_basic_auth=3 create_path_basic_auth=scripts/node-create.sh:0,scripts/project-node.sh:0,`
plus `refused: a public bind needs dashboard.basic_auth`, probe exit 0). Closed 2026-11-07: layer 20
of `scripts/project-node.sh` runs the staged `scripts/node_gateway_auth.py` before the adapter, and
`tests/selftest.sh` §55 holds the refusal and the staged-block pass as a pair.
The list is decidable, not editorial: every id cited in it resolves to exactly one of two
namespaces — `row=<status>` from `jq -r 'select(.id=="<id>") | .status' .coding-hermes/board/tasks.jsonl`,
or `requirement-only` when the id names a row of the requirements table above and no board row carries
it (at `171bf23`: `CF-110` and `CF-112`, which had never been rows). That rule stands; what changed on
2026-11-16 under CF-421 is which namespace those two fall in — each requirement now owns a board row of
its own id, so `CF-110` and `CF-112` resolve `row=blocked` and no id in the list is requirement-only any
more. The check is `bash docs/audits/prd-blocker-resolution.sh`: it prints `row=<status>` or `requirement-only` for every id in the list above and exits 0 only when each resolves, is still open, and carries a `Verified by` cell. Then read
`jq -r 'select(.status!="complete") | [.id,.priority] | @tsv' .coding-hermes/board/tasks.jsonl`, and
require every open row whose failure stops one of the four legs named above to appear here; rows
outside those legs (v1 scope features such as foreign harnesses or the deploy-key lane) belong to the
board, not the milestone. The milestone cannot be claimed while any row above is open.
`docs/ACCEPTANCE-PLAN.md` records per-requirement state; its summary is the authority for what has
actually run.
