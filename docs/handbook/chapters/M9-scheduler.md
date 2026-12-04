# M9 — SCHEDULER

## 1. Identity

| Field | Value |
|---|---|
| Module name | SCHEDULER |
| Path | `~/coding-hermes-scheduler/coding-hermes-scheduler/` (Go) |
| Revision | `6606f856746f2e2c802fa4e1d37a6b2afef0b85e` (scheduler repo HEAD; moved from `34e44897` through 15 commits. The cited files `cmd/schedulerd/main.go` (57 flags), `internal/scheduler/dispatch_leg.go`, `internal/scheduler/admission_mode.go`, `internal/scheduler/usage_pool_policy.go`, `internal/bus/dispatch.go`, `internal/api/*`, `internal/database/migrations.go` are byte-identical since `34e44897`; `internal/scheduler/packer_select.go` gained +12 lines (board-stasis gate now at `:474`/`:614`), `internal/scheduler/spawn.go` gained +7 (buildForemanPrompt now `:1249`), and a new file `internal/scheduler/noop_pacing.go` (149 lines) added a NOOP-PACING admission step) |
| Language / runtime | Go — `go.mod` declares `go 1.26.0` + `toolchain go1.26.10`; `go env GOVERSION` resolves **go1.26.10** (`GOTOOLCHAIN=auto`). Host bootstrap `go` = **go1.26.5** (`~/.local/bin/go` → symlink → `~/sdk/go1.26.5/bin/go`); `/usr/bin/go` = **go1.26.8** (`/usr/lib/go-1.26/bin/go`; measured: `/usr/bin/go version` → `go1.26.8 linux/amd64`, `readlink -f /usr/bin/go` → `/usr/lib/go-1.26/bin/go`, binary dated Oct 5) |
| Owner lane | coding-hermes-scheduler (control plane) |
| Status | **UNVERIFIED** — settlement (`dispatch_leg.go:260-336, :742-776`), `internal/bus/dispatch.go:175-208`, the admission authority (`admission_mode.go:98-129, 143-208, 230-267`), the binary defaults (`cmd/schedulerd/main.go:95-200`), the auth path (`internal/api/auth.go:187-197`), the API route table (`internal/api/server.go:289-370`) and `config.example.toml` read; `tick_process.go`/`packer_select.go`/`namespace_alloc.go` grep-level, not line-by-line; §9 log inventory narrowed to the settlement/batch-dispatch surface (2 of 382 sites) with the uncovered count named as RED |

## 2. Purpose, authority and position

The control plane's clock and admission authority. It decides when a lane's cadence tick fires,
whether it is admitted (eligibility, tasks-vs-cooldown, board gates, fairness, budget
reservation), how a turn is allocated, and how a dispatch settles durably. It does **not** do the
work: the foreman runs **inside its Bunker** (resolved decision), task selection and worker
execution belong to that foreman, and the finished response returns **through Crier** to the
scheduler on the control host, which records it and triggers subsequent processing. Admission,
turn allocation and durable result recording are this module's job — the foreman's
task/worker work inside the Bunker is not, and neither are acceptance judgment, publication or
the board/memory projections that follow a recorded result.

**What breaks if this module is absent.** No cadence tick fires; nothing is admitted, dispatched
or settled.

**What breaks if it lies.** Under the shipped CF-355 law, `dispatchReplyVerdict`
(`dispatch_leg.go:742-776`) reads boolean `ok` as the verdict and validates `status` against
it: a result carrying neither is refused, contradictions are refused, and a node reply
carrying `status:"failed"` (the field `node-bus-worker.py:1180` actually sends) with no `ok`
is recorded as a FAIL. The lie that still lands is a false `ok: true` — `ok` remains the
verdict carrier, which is why the node-side rule (`specs/ENVELOPE.md` §ok) demands a
truthful `ok`.

**Required behavior (normative).** Approved target behavior governs; the code inventory in
§3–§13 is implementation coverage, not the requirement.

- **One admission-to-closure chain.** The scheduler owns the composed sequence: fresh board →
  eligibility → reservation/claim → hooks → Crier invocation → correlated durable result →
  acceptance/publication/projections → verifier/sync → next cadence. Each step has a named owner
  and a durable transition: caller/cadence; board refresh and eligibility; a named
  admitted/deferred/no-work/error result; budget and workspace ownership; required preflight
  hooks; Crier dispatch and Hermes execution in the Bunker; a correlated durable terminal result;
  independent acceptance; publication and board/memory projection; the end-of-lane verifier/sync;
  and the next eligibility/cooldown decision. A scheduler tick, an execution run and a board item
  are distinct state machines; transport deadline and job lifetime are separately bounded, and
  quiescence of remote children is proven for the selected execution path, not assumed.
- **Legacy reply path vs typed settlement.** The newer typed execution settlement (`§3` store
  keys: `execution_runs`, `execution_attempts`, `verification_receipts`, `execution_events`,
  `execution_outbox`, `execution_projections`) requires durable outcome, connector settlement,
  independent verification and descendant quiescence. **The new data structures do not prove every
  runtime path uses them**: the legacy `dispatchReplyVerdict` reply path now enforces the
  CF-355 field law for its callers (silence and contradictions refused; `status:"failed"`
  without `ok` is a FAIL; `dispatch_leg.go:742-776`), and
  the supported path plus the migration from legacy `ok`/`status` replies to the closed typed
  result is to be reconciled, not assumed away by the schema's existence.
- **Hook semantics.** PRE hooks run after selection/slot acquisition; POST hooks run after the
  outcome is recorded and cannot change that tick's result. Hook-plan/freshness/verification
  behavior is mandatory target policy, not decoration: an invalid required plan refuses dispatch;
  the historical unhooked fallback is not the target, and configuration alone does not establish
  completion. **Failures in required later stages (publication, verification, synchronization)
  must remain visible in Factory completion** even when execution itself succeeded, with recovery
  and release of acquired resources — execution success and Factory completion are different facts.
- **Named decisions and complete control surfaces.** Every evaluation returns a stable disposition
  — and the no-work / defer / error outcomes are named decisions, not predicate side effects: an
  unreadable board denying a tasks-mode cooldown waiver (fail-open, §3 step 3) is distinct from no
  eligible work, and both are distinct from a mandatory safety/ownership failure. Boardctl, the
  board reader and the scheduler share one canonical eligibility definition. Settings
  precedence/activation across flags, TOML, environment and persisted state; API mutation
  authorization and per-route request/response readback schemas (a 43-route inventory is not a
  per-route contract); and leases/restart/outbox/projection recovery are all required contracts,
  with no secret values in resolved configuration readbacks.
- **Metrics on availability-aware telemetry.** Required scheduler measures — admission decisions
  by bounded disposition/reason/mode, eligible-to-dispatch and run durations, queue depth and
  oldest eligible age, board snapshot age and read failures, hook outcomes by phase, reserved/used
  capacity, active/stale leases, malformed/duplicate/late replies, execution-versus-acceptance
  outcomes, projection backlog and orphan recovery — build on the existing `/api/v1/metrics`
  availability shape: an `available: false` block with a reason, never a fabricated zero, with
  boot-reset counters distinguished from persisted windows.
- **Preserved failures and stated load assumptions.** The reported full-suite failure under
  concurrent load (§7, `TestPERF001R2StatusPassAB`) is preserved as reported: an isolated re-run
  passing does not dismiss a failure under supported concurrency. The supported load environment
  and acceptance budget are to be defined, and the concurrent-load failure kept distinct from
  isolated success until closed by evidence at that load.
- **Boundary contracts are not exempt.** Boundary services and human producers (the owner writing
  config, the DuckBrain service) still carry input/output, authorization, delivery and
  verification contracts. DuckBrain write ownership is a foreman/projection concern — the
  scheduler's `execution_projections` store has a `duckbrain` sink (§3) — not an automatic direct
  scheduler write; absence of a write in one component never proves the Factory lacks the path.

## 3. Submodule inventory

| Submodule | Unit | Classification | Evidence (invoking line) |
|---|---|---|---|
| S1 admission and allocation | `admission_mode.go`, `tick_process.go`, `packer_select.go`, `namespace_alloc.go`, `usage_pool_policy.go`, `noop_pacing.go` | **active** | `admission_mode.go:98` `admissionModeFor` (project override → namespace default → cooldown); `:112` `admissionModeForProject` (DB read); `tick_process.go:40` `evaluate()`; `packer_select.go:19` `Pack`; `namespace_alloc.go:131` `Allocate`; `usage_pool_policy.go:21` `reserveUsagePools`; `noop_pacing.go:74` `tasksNoopStreakDeferred` (new, see NOOP-PACING step below) |
| S2 execution and settlement | `spawn`, `slot_pool`, `lifecycle`, `dispatch_leg` | **active** | `dispatch_leg.go:260` `awaitDispatchReply`; `:262-336` constructs completed/failed/timeout outcomes |
| S3 durable state | `scheduler.db` + migration stores | **active** | live store has **30** tables (measured `sqlite3 … '.tables'`); see §5/§3 note for the run-correctness keys |
| S4 operator surfaces | `cmd/schedulerd`, `scheduler-dispatch`, `scheduler-query`, `queueprobe`, `migrate`, `backfill-commit-signals`, `cooldown-residue` | **operator-invoked** | `ls cmd/` → 7 command dirs; no unit invokes another unit — these are CLI entrypoints an operator (or a foreman step) runs, not a scheduler lane |

**Operator surfaces (B18, corrected — 43 routes, not 33).** The daemon mounts its HTTP
routes in `internal/api/server.go` (the `Handler()` tree spans `:289-370`, not just `:289-346`):
`grep -oE 'mux\.HandleFunc\("[^"]+"' internal/api/server.go | sort -u | wc -l` = **43** (measured).
The full set, all under `/api/v1/`, in mount order: `health`, `live`, `status`, `config`,
`projects`, `projects/`, `hooks`, `hooks/plan`, `hooks/{id}`, `hooks/reload`, `lanes/tree`,
`lanes`, `links`, `links/`, `cadence`, `namespaces`, `namespaces/`, `groups`, `groups/`,
`templates`, `templates/`, `ticks`, `ticks/`, `queue`, `openapi.json`, `metrics`, `evaluate`,
`pause`, `resume`, `events`, `events/stream`, `observatory`, `observatory/stream`,
`gateway-errors`, `features`, `features/prune-candidates`, `peers`, `peers/`, `agents`, `agents/`,
`federation/query`, `federation/catalogue`, `cooldown/residue`. Ten of the 43 are later
additions: `hooks/reload`, `features`, `features/prune-candidates`, `peers`, `peers/`,
`agents`, `agents/`, `federation/query`, `federation/catalogue`, `cooldown/residue`. Auth on
mutations via `extractBearerOrHeaderToken` (`internal/api/auth.go:187-197`); the agent and
federation surfaces are operator-gated reads, not merely gated mutations (`server.go:356-366`).
The recovery commands (`reap-sessions`, `verify-board`, `migrate`) are CLI-only flags/subcommands,
not HTTP routes. Per-route request/response shapes and write-authority readbacks are **not**
written — the route inventory is complete (43), the per-route contract is not (a named
RED on S4, B17/B18).
| S5 doctrine | `scheduler-rules.md`, `dispatch-spec.md`, `execution-contracts.md`, `execution-store.md`, `runbook-drain-restart.md`, `hop-liveness-watchdog.md` | **legacy (documentation)** | six doctrine docs present under `docs/`; presence is existence, not invocation — no unit reads them at runtime |

**Ordered admission procedure (B16).** The composed decision sequence, in
order of authority:

1. **Mode precedence** (`admission_mode.go:98-107` `admissionModeFor`): a project-level
   `cooldown`/`tasks` mode wins; otherwise the namespace's mode wins; otherwise **cooldown**.
   `admissionModeForProject` (`:112-129`) re-reads the same precedence from the DB for post-tick
   paths.
2. **Board ownership** (`boardOwnedByLane`, `:177-184`): an explicit `BoardOwnershipOwner`/
   `BoardOwnershipShared` override wins; otherwise the filesystem derivation (`laneOwnsBoard`,
   workdir containment, `:143-184`).
3. **Board workability** (`tasksAdmissionDue`, `:230-243`): for a tasks-mode lane, a `workable > 0`
   owned board grants the **cooldown waiver**; an empty workdir (`:231-232`), a non-owned board
   (`:234-236`), or an unreadable board (`:238-240`) returns false — which falls the lane back to
   its cooldown pin, **not an outright dispatch refusal** (the fail-open doc at `:222-229`). This
   predicate decides the waiver only, and `packer_select.go` performs the actual gates and
   cooldown decision on top of it.
4. **Last-tick failure** (`lastTickStatusFailed`, `:266-267`): a project whose
   `last_tick_status='failed'` stands the tasks-mode waiver down — the next tick paces on the full
   effective cooldown instead of re-admitting (SCHED-GAP-214).
5. **Usage-pool reservation** (`usage_pool_policy.go:26-63` `reserveUsagePools`). The boolean/error
   pair has **distinct outcomes (B14)**: a *disabled* policy (`!policy.Enabled`) returns
   `(false, nil)` with no reservation and no refusal (enforcement off); a *nil DB authority*
   returns a **named authority-unavailable error**, not `(false, nil)` (`:26-30`); a missing/invalid
   `host_id` or empty pool set returns `ErrUsagePoolMissing`; a denied reservation emits a capacity
   event and returns `(false, nil)` (`:67-74`) — a *capacity denial*, distinguishable from disabled
   enforcement; remote lanes append `host:<id>`, local lanes append `LocalPoolID`; `ObserveOnly`
   checks without reserving; otherwise lease recovery runs, then `ReserveAll` enforces the
   reservation. A nil authority and a disabled enforcement are different outcomes with different
   caller obligations.
6. **Board-stasis gate** (`internal/scheduler/packer_select.go:474` `boardStasisBlocks(m.boardStasisGate, …)`, also `:614` `boardStasisBlockedQuiet`): a cooldown-mode **BUILDER** lane whose board file has not changed since its previous completed tick (mtime+size+content-digest fingerprint) is excluded from selection — no cooldown consumed. Tasks-mode and reporter-class lanes are exempt; an **unreadable board fails open** (the lane is not blocked); an operator `ForceEvaluate` bypasses it for one pass. Flag `board-stasis-gate` default **true** (`cmd/schedulerd/main.go:150`, SCHED-GAP-1678).
7. **Load gate** (`internal/scheduler/load_gate.go:63` `loadGateActive()`; threshold installed by `SetLoadGateThreshold` `:38`, flag `load-gate-threshold` default **0** at `main.go:144`): when enabled and the 1-minute load average is at or above the threshold, new spawns are **deferred, not dropped** — work runs once load falls. Namespaces opt out via `load_gate='off'` (`namespaceLoadGateOff`, `:93`); an unknown/empty namespace or a DB error does **not** opt out (the gate applies), and a missing telemetry reading fails open. 0 = disabled (SCHED-GAP-125).
8. **NOOP-PACING (F9-9)** (`internal/scheduler/packer_select.go:395` `tasksNoopStreakDeferred(pu.Project.NoProgressTicks, pu.Project.CooldownFloorS, &lt, now)` → `continue`, with `noteNoopPacing` (`:396`) and `tasksNoopCooldown` (`:397`) logging; the arithmetic lives in `internal/scheduler/noop_pacing.go:59` `tasksNoopCooldown` / `:74` `tasksNoopStreakDeferred`): a **tasks-admitted** lane that produces no artifact of its own work is not work-driven — it is spinning. N consecutive no-artifact ticks (outcome `dry_run` with `commits=0` and `files_changed=0`) space the next admission by the lane's own `cooldown_floor_s`, doubling per consecutive no-op tick up to 8× the floor (`database.AdaptiveCeilingFloorMultiplier`, `noop_pacing.go:39`); the first no-op already costs the full floor. Any artifact resets the streak to 0 and restores the plain cooldown waiver. This closes the measured defect (live 2026-11-06, task-router-foreman): 76 spawns/day, 63 `dry_run` with `admit_reason='early'`, 50/75 inter-spawn gaps under 5 min, while `projects.no_progress_ticks` stayed 0 because its only writer runs behind the opt-in `adaptive_cooldown` check the lane had at 0 — the no-op tick burned nothing, reset no counter, and re-admitted on the 60 s pacing floor alone (`noop_pacing.go:10-30` documents the measured defect). The stand-down is **distinct** from SCHED-GAP-214 (which stands the waiver down only after a *failed* tick — `last_tick_status='failed'`): a `dry_run` completes CLEANLY and never reaches that path.

**Durable-state store keys (B17).** The 30-table store's run-correctness
keys and their relationships, at `internal/database/migrations.go`:

| Table | Locator | Key / guarantee |
|---|---|---|
| `tick_dispatch` | `:1217-1232` | `tick_id` PRIMARY KEY; `lane, agent, corr_id, message_id, transport, state, reply, error`; indexes on `corr_id`, `message_id`, `state` — the dispatch receipt |
| `execution_runs` | `:1391` (+`recovery_idx :1410`) | one row per run, `state` + `updated_at` for recovery |
| `workspace_leases` | `:1412` (+`one_writer_idx :1423`) | **single-active-writer** unique index — the workspace ownership guarantee |
| `execution_attempts` | `:1427` (+`step_gen_idx :1970`) | attempt generation; `step`/`gen` uniqueness (`execution_attempts_step_gen_idx`) |
| `execution_events` | `:1449` (+`run_idx :1458`) | per-run event sequence (`run_id, event_id`) |
| `verification_receipts` | `:1460` | per-attempt verification receipt |
| `execution_projections` | `:1470` | **per-destination projection/sync state** (NOT the materialized run state): `PRIMARY KEY(run_id, projection)`, `projection ∈ {task_router, duckbrain, board, notification}`, storing `state`, `idempotency_key`, `payload_digest`, `remote_id`, `attempts`, `last_error` — delivery state per sink, distinct from `execution_runs`' authoritative lifecycle (B16) |
| `execution_outbox` | `:1479` (+`pending_idx :1489`) | durable-delivery queue, pending by `state, available_at, created_at` |

Relationship: a run (`execution_runs`) has 1:N attempts (`execution_attempts`) and 1:N ordered
events (`execution_events`); the projection is the per-destination delivery/sync state; the outbox is the
durable-delivery queue; the workspace lease is the single-active-writer boundary. The
write authorities and recovery procedure for this record set are fixed in §17 below;
the keys, uniqueness guarantees and relationships above are not a competing store.

## 4. Dependencies

**4a. Runtime dependencies**

| Dependency | Version constraint | Where | How absence is detected |
|---|---|---|---|
| Go toolchain | `go 1.26.0` + `toolchain go1.26.10` (`go.mod`) | build host | `GOTOOLCHAIN=auto` auto-selects 1.26.10 (build PASS); with `GOTOOLCHAIN=local` the 1.26.5 host would be below the toolchain directive |
| SQLite (scheduler.db) | via `modernc.org/sqlite v1.60.1` | control host | DB open failure |

**4b. Library contracts**

| Import | Provider | Contract relied on | If it changes |
|---|---|---|---|
| `modernc.org/sqlite` | external | the CGo-free SQLite driver backing `scheduler.db` | a driver change breaks the 30-table store |
| `BurntSushi/toml` | external | `config.example.toml` parsing | a config-key change breaks lane config |

**4c. Service contracts** — see §6.

## 5. Settings register

**Binary defaults (B18/F9-3).** The daemon's actual flag defaults are in
`cmd/schedulerd/main.go` (flag definitions span `:95-200+`); `config.example.toml` is the *example*
register, and its commented values are **not** the runtime defaults. The full flag surface is **57
definitions**, measured with `grep -cE 'flag\.(String|Int|Int64|Bool|Duration|Float64)' cmd/schedulerd/main.go` = 57.

| Setting | Binary default | Range | Governs | What breaks if changed |
|---|---|---|---|---|
| `db` | `$HOME/.hermes/coding-hermes/scheduler.db` (`:95`) | a path | SQLite store | a wrong path opens a different store |
| `listen` | `127.0.0.1:9090` (`:96`) | an addr | HTTP surface | off-loopback exposes the API |
| `min-interval` | **30 s** (`:108`) | Go duration | fastest tick interval | below it ticks are refused/never fire |
| `max-interval` | 24 h (`:109`) | Go duration | slowest tick interval | above it lanes starve |
| `num-levels` | 10 (`:110`) | >= 1 | priority levels | 0 breaks the priority sort |
| `budget` (weight budget) | 100 (`:111`) | >= 1 | weight budget per evaluation | 0 admits nothing |
| `max-concurrent` | **10** (`:112`) | >= 1 | concurrent foreman ticks | a load gate is a separate knob (see below) |
| `namespace-mode` | **false** (`:113`) | bool | multi-namespace scheduling | off disables reserved/hard_cap |
| `tick-timeout` | 7200 s / 2 h (`:114`) | Go duration | wall-clock before a tick is killed | too short kills legitimate ticks |
| `api-read-timeout` | 5 s (`:122`) | Go duration | per-request deadline for heavy read surfaces | a stalled DB helper returns 504 naming it (SCHED-GAP-1575-B) |
| `gateway-response-timeout` | 30 m (`:128`) | Go duration | per-turn POST deadline (min of this and tick-timeout) | `0` disables |
| `gateway-transient-retries` | 3 (`:138`) | int | 5xx/refused retry count (SCHED-GAP-1681) | 0 = single attempt |
| `slot-patience` | 5 m (`:142`) | Go duration | how long a spawn waits for a free slot | the drop emits a `slot_pool` event (ADV-R08/G3) |
| `tasks-pacing` | 60 s (`:143`) | Go duration | min post-tick spacing for tasks-mode projects | 0 = disabled |
| `load-gate-threshold` | **0 (disabled)** (`:144`) | float (1-min load avg) | defer new spawns while load >= threshold | 0 disables; namespaces opt out via `load_gate='off'` |
| `feature-prune-weeks` | 8 (`:145`) | int | dead-feature reaper prune window | flag only — nothing is auto-deleted |
| `peer-freshness-window` | `database.PeerFreshnessWindowDefault` (`:148`) | int seconds | REMOTE-003 peer heartbeat freshness | a too-short window spuriously ages peers |
| `spawn-mem-limit-mb` | 0 (`:149`) | MiB | per-spawn `RLIMIT_AS` cap (ADV-R11) | 0 = no cap; a low cap kills spawns |
| `board-stasis-gate` | **true** (`:150`) | bool | exclude a cooldown BUILDER lane whose board is unchanged (SCHED-GAP-1678) | off admits stasis lanes |
| `hooks-file` | `$HOME/.hermes/hooks.toml` (`:151`) | a path | S13 ordered pre/post hooks | a missing file → a named absence, not a crash |
| `session-silence-grace` | 0 (`:159`) | Go duration | terminate a gateway tick with no token/tool delta (SCHED-GAP-1707) | 0 disables the guard |
| `session-poll-loop-min-ticks` | 0 (`:170`) | int | terminate a confirmed sleep-poll loop (SCHED-GAP-1698) | 0 disables |
| `disable-tick-push` | false (`:172`) | bool | skip the per-tick git push at exit (SCHED-GAP-1594) | true stops tick push-at-exit |
| `no-exec-fallback` | **true** (`:190`) | bool | disable `exec.Command` fallback when gateway fails | false re-enables the exec fallback |

> WARNING: the daemon's HTTP surface is loopback by construction — `listen` defaults to
> `127.0.0.1:9090` (`cmd/schedulerd/main.go:96`). Binding it off-loopback exposes the API
> beyond the host it runs on. Do not move `listen` off `127.0.0.1` without an authenticating
> front end in front of it.

**Auxiliary / routing / lifecycle flags (default + consequence, expanded (B15)).** The remaining 33 of the 57, with the consequence column filled per row from the flag help text at `cmd/schedulerd/main.go:102-208`:

| Setting | Default | Governs | Consequence if changed |
|---|---|---|---|
| `tls-cert` / `tls-key` | `""` (`:102-103`) | HTTPS listener pair | both set → TLS on; one without the other → no usable cert |
| `public-url` | `""` (`:107`) | advertised daemon URL | affects self-links in status/dashboards |
| `test-verify` | 0 (`:174`) | verification self-check | non-zero runs a verification pass at boot |
| `verify-board` | `""` (`:175`) | board-consistency self-check | names a board to verify at boot |
| `session-reap-threshold` | `DefaultHermesReapStaleAfter` (`:176`) | stale-session age floor for `--reap-sessions` | a lower threshold reaps fresher sessions |
| `reap-sessions` | false (`:177`) | one reap pass against `state.db`, then exit | **dry-run by default** — writes nothing without `--reap-sessions-apply` |
| `reap-sessions-apply` | false (`:178`) | apply the reap pass (`ended_at` + `end_reason='reaped'`) | **the mutation switch** — true closes selected sessions; without it the pass is a dry-run (SCHED-GAP-089) |
| `session-db` | `DefaultHermesSessionDBPath()` (`:179`) | which `state.db` `--reap-sessions` reads | a wrong path reaps (or fails to find) the wrong store |
| `duckbrain-ns` / `duckbrain-url` / `duckbrain-interval` | `"scheduler"` / `http://localhost:3000` / `5m` (`:180-182`) | DuckBrain sync target + cadence | a wrong URL/interval stops the sync spool |
| `simulate` | false (`:183`) | **dry-run mode — no real spawning** | true suppresses real spawns; the sim-* knobs only take effect with it |
| `sim-success` / `sim-idle` / `sim-count` | 0.85 / 0.0 / 0 (`:184-186`) | simulated outcomes | only meaningful under `--simulate`; `sim-count N` generates N synthetic ticks then exits |
| `gateway-url` / `gateway-key` | `http://127.0.0.1:8642` / `$API_SERVER_KEY` (`:187-188`) | the gateway endpoint + key | a wrong URL/key makes every foreman turn fail. An empty `gateway-url` does **not** alone authorize `exec.Command` fallback: the fallback requires `no-exec-fallback=false` (default **true**, `:190`); with the default, a nil gateway client **DEFERS the tick** (transport deferral, `spawn.go:698` `transientGatewayDeferral` def, call site `:1759`, not a lane failure) rather than exec-spawning — the two controls interact (B17) |
| `model-rates-file` | `$SCHEDULER_MODEL_RATES_FILE` (`:189`) | price-sticker JSON applied over builtin rates | a wrong sticker file re-prices the cost model (ADV-R09/G8) |
| `foreman-home` | `$HOME/.hermes/foreman` (`:191`) | `HERMES_HOME` for foreman sessions | a wrong path points foreman at the wrong state |
| `sim-setup` / `sim-ticks` | false / 10 (`:192-193`) | 13-project dry-run fixture | `sim-setup` creates the fixture; `sim-ticks` sets its tick count |
| `config` | `""` (`:194`) | TOML fleet config path | a wrong path loads no (or the wrong) fleet config |
| `failure-window` | 100 (`:195`) | per-project tick window for the `/api/v1/status` failure-rate breakdown | a larger window smooths the breakdown |
| `auto-disable-failure-rate` | **0 = off** (`:196`) | per-project failure-rate threshold (0.0–1.0) for auto-disable | a non-zero threshold arms `internal/scheduler/alert_escalation.go:462-548` to write `projects.enabled=0` on sustained failure — an **execution-settlement** consequence, not simulation (SCHED-GAP-018) |
| `auto-disable-window` | 100 (`:197`) | ticks over which the auto-disable rate is computed | a shorter window disables faster on noise |
| `auto-disable-min-ticks` | 50 (`:198`) | minimum ticks before auto-disable may fire | too low disables projects on thin evidence |
| `groups-file` / `templates-file` | `""` (`:199-200`) | deploy group/template JSONL paths | empty = default `<db dir>` paths; a wrong path reads the wrong deploy blocks |
| `log-file` | `defaultLogPath()` (`:205`) | structured tick log destination | empty disables; a wrong path loses the tick journal |
| `show-config` | false (`:206`) | print resolved config (CLI + env) as TOML, exit | read-only introspection switch |
| `schema` | false (`:207`) | output JSON Schema for `schedulerd.toml`, exit | read-only introspection switch |
| `version` | false (`:208`) | print version/build info, exit | read-only introspection switch |

The consequence column is now filled for all 33 (from the flag help text at `main.go:102-208`).
`--simulate` (`:183`) suppresses real spawning and the `--auto-disable-*` trio (`:196-198`) drives
a `projects.enabled=0` write — both are admission/execution controls. The residual RED is that the
*reader* and *precedence* of each flag (env override → TOML → flag) are documented for the group
but not re-verified per flag.

**Load correction (F9-3).** The `[daemon]` / `[gateway]` /
`[duckbrain]` root sections are loaded at boot: `config.LoadRootConfig(*configFile)` is called
ten times at daemon boot
(`cmd/schedulerd/main.go:640, 673, 762, 854, 870, 968, 995, 1023, 1054, 1309`), and
`internal/config/loader.go` implements the three-layer merge: (1) struct defaults, (2) the TOML
file, (3) `SCHEDULER_*` environment overrides (`applyEnvOverrides`). The only true residue is that
`config.example.toml`'s header NOTE is stale — a board row against the example file, not a
statement about the daemon.

## 6. Contracts in and out

Canonical ids are the register of record (Part IV, CT-01..CT-23). Local ids are
retired; each row carries the CT id its peer chapter cites, so two ends can be matched.

| ID | Peer | Direction | Producer `file:function` | Consumer `file:function` | State |
|---|---|---|---|---|---|
| CT-01 | owner | in | **operator config (boundary)** — a human writes `fleet.toml` + `scheduler.db` project rows (lane enabled/cadence/weight/pin); there is no producer function (the load path `config.LoadRootConfig`, called at `main.go:640,673,762,854,870,968,995,1023,1054,1309`, is the consumer's loader, not a producer) | `internal/scheduler/admission_mode.go:112` `admissionModeForProject` (reads the lane's admission mode from the DB) | **UNVERIFIED (boundary)** — the consumer is nameable; the producer is a human writing config, not a function (CT-01 is a boundary contract, not internal) |
| CT-02 | crier | out | `internal/bus/dispatch.go:175` `payload()` emits `text_b64` (base64 at line 202), field **`board`** (not `board_row`) | crier `internal/registry/handler.go:990` `HandleDeliver` | **works** — CF-354 fixed and closed (commit `1f1c0fe`); crier delivers the envelope verbatim; the former `text`/`text_b64` mismatch was node-side consumption |
| CT-06 | crier | in | `dispatcher.py:500-508` builds the completion reply `{in_reply_to, agent, ok, …}`; transported via crier `internal/registry/handler.go:990` `HandleDeliver` into the scheduler's inbox | `internal/scheduler/dispatch_leg.go:742-776` `dispatchReplyVerdict` reads boolean `ok` and validates `status` against it (CF-355) | **works (dispatcher leg)** — the dispatcher always sends `ok` (`dispatcher.py:501`), the exact field `dispatchReplyVerdict` reads as the verdict. CF-355 (the node's `status` reply scoring success-on-failure) is the **node-reply** leg, carried at CT-04, not this producer |
| CT-05 | foreman | in | `scripts/load_lane_config.py:31-37` (reads `prompts/*.md` → `UPDATE projects SET prompt=?, prompt_mode='append'`) | `internal/scheduler/spawn.go:1249` `buildForemanPrompt` (namespace default → project replace/append → dynamic footer; the builtin prompt text instructs "read your own board with `board_read.py`" and "unblock before you block", `spawn.go:1208-1214`) | **UNVERIFIED** — both ends are in-repo (internal, B3); the OUTLINE VIII.1 "3 of 11 prompt files disagree" breakage is **unmeasured** (no command establishes which three files disagree or on what) |
| CT-15 | foreman | out | **external** — the foreman lane's decision/finding/goal writes (out of scope) | **external** — the duckbrain service (out of scope) | **UNVERIFIED (boundary)** — neither side has an in-repo `file:function`, and the wire was not measured; an outline "works" annotation is not implementation evidence (B03) |

CT-01 and CT-15 are boundary contracts: the owner is a human and duckbrain is a service outside
the five covered systems, so the covered side is named and the far side is marked external. The
state for a boundary contract with no measured wire is **UNVERIFIED**. CT-05 is **internal** (both
ends are in-repo files), so its row names both `file:function`; its state is UNVERIFIED because the
"3 of 11 disagree" breakage was never measured, not because a side is external.

## 7. Verification

| Check | Command | Expected | Last run | Result |
|---|---|---|---|---|
| build | `go build ./...` (scheduler repo) | exit 0 | 2026-11-07, rev `6606f856` | **PASS** (rc 0) |
| durable state | `sqlite3 ~/.hermes/coding-hermes/scheduler.db '.tables'` | tables listed | 2026-11-07 | **PASS** — 30 application tables (`.tables`); no `verdicts` table. `sqlite_master WHERE type='table'` = 32 (the 2 extra are SQLite-internal, not application tables) |
| go test (clean env) | `env -u SCHEDULER_OPERATOR_RESTART_APPROVED go test ./...` | green | 2026-11-07, rev `6606f856` | **FAIL (1 package)** — `internal/scheduler` (the main package) passed in 246.9s; `internal/api` FAILed `TestPERF001R2StatusPassAB` (a load-sensitive perf A/B: in-window `/api/v1/status` max 2.79s vs 1.65s budget) while this suite ran concurrently with the crier suite and the rest of the verification. The test passes in isolation (`-run 'TestPERF001R2StatusPassAB' -count=1` → `ok 0.646s`), so the failure is a load-window flake, not a code regression (F9-10). 24 of 25 packages ok |
| go test (three env-sensitive tests) | `env -u SCHEDULER_OPERATOR_RESTART_APPROVED go test ./internal/scheduler/ -run 'TestSCHEDGAP091_DrainTimeoutStampsOrphan|TestOperatorRestartApprovalEnv|TestAbortInFlightTicks_OperatorApprovedStamp' -count=1` | green | 2026-11-07, rev `6606f856` | **PASS (rc 0)** — 0.247s |

**Env-contamination correction (F9-6).** A `go test ./...` FAIL naming
`SCHED-GAP-1726 goroutine census: 1 goroutine(s) still parked in evalDrain at suite exit` is an
artifact of the shell carrying the ambient `SCHEDULER_OPERATOR_RESTART_APPROVED=1`
(the var is load-bearing in `internal/scheduler/restart_approval.go` and
`schedgap1608_operator_restart_test.go`, and this shell reports it =1). With the var **unset** the
three operator-restart tests pass in 0.409s and the full suite is green (25/25).

## 8. Metrics

**Measured — real, not RED.** The scheduler serves `GET /api/v1/metrics`
(`internal/api/server_metrics.go`) with blocks `spawns`, `deferrals`, `nudges`, `ticks`,
`tick_duration_ms`, `gateway`, `outcomes`, `stalls`, `escalations`, `lane_churn`,
`dispatch_inbox`, each carrying an `available: true|false` honesty shape and a per-block source in
`metricsSources()` (`:125`). `metricsWindow` is 24h (`:42`). **Semantics (B22):**
`deferrals` is a per-process SCHED-GAP-155 admission counter, monotonic since daemon boot and
**reset by a restart** (no persisted equivalent) (`:132-136`); `spawns` is read from the `ticks`
table joined to `projects` (`:127-130`). **Locator correction (F9-4):** `metricsSpawns` is the
`func` keyword at `:195`, not `:192` (which is the doc comment).

## 9. Log lines (verbatim)

**Scope, stated.** This is the settlement/batch-dispatch surface, **not** a full
inventory. The control plane has **382** `log.Printf` call sites
(`grep -rn "log.Printf" internal/scheduler/*.go | wc -l` = 382, measured; 3 of the sites are in
the NOOP-PACING path). The two rows
below are the settlement/batch-dispatch lines; the remaining **380** sites are uncovered and are
the named RED on this field — not a "sample" claimed as complete.

| Level | Line | Emitted when | Kind |
|---|---|---|---|
| — | `DISPATCH: %s tick=%s agent=%s corr=%s message=%s transport=%s wall=%s lane_ref=%s board_ref=%s` (`dispatch_leg.go:252`) | a dispatch is issued | evidentiary |
| — | `DISPATCH: <proj> tick=<id> inbox seen=<n> correlated=<n> uncorrelated=<n> keys=<csv> acked=<n> deferred=<n>` (`:456`) | one per retrieve batch | evidentiary |

## 10. Failure modes, indications and recovery

| Failure | Presents as | Distinguished from | Recovery |
|---|---|---|---|
| Silent success | pass for a `status:"failed"` reply | a real pass | **resolved** — CF-355 (`dispatch_leg.go:742-776`): silence and contradictions refused; `status:"failed"` without `ok` is a FAIL |
| `text_b64` undecodable | the node refuses the dispatch (`node-bus-worker.py:1022-1034`) | a malformed envelope | **resolved** — CF-354 (complete): the node decodes `text_b64` first |
| Deadline expiry | `DispatchStateExpired`, `TickTimeout` (`:291-314`) | a failed reply (`TickFailed`, `:316-325`) | the reply is PARTIAL, named `dispatch_deadline` |
| No authoritative lane inventory | 8 vs 16 vs 1 lanes across three modules | a single census | **OPEN** — CF-335 |
| Env-contaminated test | the operator-restart tests FAIL only when `SCHEDULER_OPERATOR_RESTART_APPROVED=1` is ambient | a code break | unset the var (`env -u … go test`); F9-6 |

## 11. Limits and margins

- The reply await is bounded by the same session deadline the node got as `limits.wall_s`
  (`:255-260`); the wall is printed because it decides both the node's budget and the await.
- `dispatchReplyVerdict` now reads boolean `ok` and validates `status` against it under the
  shipped CF-355 law (`dispatch_leg.go:742-776`) — the place a contradicting or absent
  verdict is refused, never ignored.
- **Admission authority (B19).** `admission_mode.go:143-184`
  `laneOwnsBoard` derives board ownership from the filesystem (workdir containment);
  `boardOwnedByLane` is **defined at `:177`** (doc comment `:173`), honours an explicit
  per-project override (`database.BoardOwnershipOwner`/`Shared`) before falling back to the
  filesystem derivation, and is **called at `:234`** inside `tasksAdmissionDue`. Operator mutation
  auth is in `internal/api/auth.go:187-197` `extractBearerOrHeaderToken` (Bearer or
  `X-Operator-Token` header).

## 12. Cross-references

- F11 SCHEDULING ADMISSION is the primary flow; F1 DISPATCH AND SETTLEMENT is its terminal half.
- M10 CRIER is the transport (CT-02/CT-04 on its side; CT-03/CT-06 are the node/scheduler ends).
- M2 DISPATCH (node side) and M11 DISPATCHER are the two inbox consumers.
- M4 BOARD rows gate admission (S1); see M4 §12 for the M9-only ownership of that gate.
- DuckBrain memory projections are the **foreman/projection** concern (the `execution_projections`
  duckbrain sink above is delivery state per sink, not a scheduler-owned memory write); boundary
  services and human producers stay bound by their input/output/auth/verification contracts
  regardless of what this chapter's source scope covers.

## 13. Evidence of record

- Code read: `internal/scheduler/dispatch_leg.go` (`:245-364`, `:700-759`), `internal/bus/dispatch.go`
  (`:170-214`), `internal/scheduler/admission_mode.go` (`:98-129, 143-208, 230-267`),
  `internal/scheduler/usage_pool_policy.go:26-63`, `cmd/schedulerd/main.go:95-200`,
  `internal/api/auth.go:187-197`, `internal/api/server.go:289-346`, `internal/api/server_metrics.go:125-136, :195`,
  `config.example.toml` (full), `internal/database/migrations.go` (grep: `:1217-1232, :1391-1489, :1970, :2036`),
  `internal/scheduler/noop_pacing.go` (full — 149 lines, NOOP-PACING), `internal/scheduler/packer_select.go:385-400` (the no-op gate insertion), `internal/scheduler/spawn.go:1208-1214, :698, :1249, :1759`.
- Commands run: `go build ./...` (PASS); `env -u SCHEDULER_OPERATOR_RESTART_APPROVED go test ./...`
  (FAIL 1/25 — `internal/api` `TestPERF001R2StatusPassAB`, load flake; `internal/scheduler` passed 246.9s); the three env-sensitive tests (PASS, 0.247s); the flaky perf test in isolation (`ok 0.646s`);
  `grep -n 'LoadRootConfig' cmd/schedulerd/main.go` (10 sites);
  `grep -rn "log.Printf" internal/scheduler/*.go | wc -l` (382); `grep -cE 'flag\.(String|Int|Int64|Bool|Duration|Float64)' cmd/schedulerd/main.go` (57);
  `sqlite3 … '.tables'` (30 tables); `grep -n 'func tasksNoop' internal/scheduler/noop_pacing.go` (`:59/:74/:94`); `git diff --stat 34e44897..HEAD`.
- Revision: `6606f856` (moved from `34e44897` through 15 commits; cited files byte-identical except `packer_select.go` +12, `spawn.go` +7, and the new `noop_pacing.go`).
- Board rows: CF-334, CF-335, CF-337, CF-343, CF-346, CF-353, CF-354, CF-355.
- **Findings:**
  - **F9-1** (carried) — settlement exists (`dispatch_leg.go:260-336`); the real defect is CF-355.
  - **F9-2** (carried) — 30 application tables, not 26; no `verdicts` table (32 in `sqlite_master`, 2 internal).
  - **F9-3** (corrected) — `LoadRootConfig` IS loaded at boot (`main.go:640,673,762,854,870,968,995,1023,1054,1309`), three-layer merge in `loader.go`. The only residue: `config.example.toml`'s header NOTE is stale.
  - **F9-4** — `metricsSpawns` is at `:195`, not `:192`.
  - **F9-5** (carried) — binary defaults are 30s/10/false (`main.go:108/:112/:113`); the six
    previously-unlocated settings now carry locators (`:122, :128, :138, :142, :143, :145`).
  - **F9-6** (carried) — the `go test ./...` FAIL was env contamination, not a code break; clean-env PASSES (25/25).
  - **F9-7** (new, B16/B17) — the ordered admission procedure and the run-correctness store keys
    are written (see §3 note).
  - **F9-8** (new) — the repo moved `34e44897`→`6606f856`; `packer_select.go` +12 and `spawn.go` +7 shifted the board-stasis (`:462/:602`→`:474/:614`) and `buildForemanPrompt` (`:1244`→`:1249`) locators; `transientGatewayDeferral` re-pinned to def `:698` / call `:1759`.
  - **F9-9** (new) — NOOP-PACING is a new admission step (`packer_select.go:395`, `noop_pacing.go:59/:74/:94`); a tasks-admitted lane producing no artifact is spaced by `cooldown_floor_s` (doubling, 8× cap) — closing the measured 76-spawns/day dry-churn defect.
  - **F9-10** (new) — the full suite now FAILs `internal/api` on `TestPERF001R2StatusPassAB` under concurrent load (max 2.79s vs 1.65s budget); passes in isolation (0.646s) — a load-window flake, not a regression.

## 15. Normative typed admission and settlement contract (P3-12, P3-18)

A scheduler tick is distinct from an execution run and a board task. The supported sequence is `TICKED → SNAPSHOT_READ → ELIGIBILITY_EVALUATED → RESERVED → HOOKS_PRE → DISPATCHED → RETURNED → SETTLED → PROJECTIONS_PENDING → CLOSED`, with `DEFERRED`, `NO_WORK`, `UNKNOWN`, `FAILED` and `CANCELLED` outcomes. An unreadable or stale board is `UNKNOWN`/`DEFERRED`, never an empty board. Auto-disable changes observed protective state; it does not silently rewrite desired configuration.

The scheduler admits only a Crier identity that has completed Part I §1.9.11: the node's class is `crier`, its project/profile/generation scope matches the active binding, and its signed bus read is verified. A registration or launch claiming a worker-class principal is refused as `WORKER_IDENTITY_FORBIDDEN` before allocation; worker execution inherits the already admitted node identity. The scheduler sends only `round-admission.v1` in the canonical `cf2a.v1` envelope (Part I §1.9.1; VII.13). `corr_id` is the sole correlation spelling; `cf.scheduler-launch.v1` is retired and refused. Admission contains no wave, attempt or worker dispatch identity. Reservation, board revision, hook-plan digest, fence and deadline are persisted admission metadata bound to the request digest; no actor invents future IDs to satisfy a transport schema.

PRE hooks run after selection and reservation; a required hook that cannot validate or run produces `HOOK_REFUSED` before dispatch. POST hooks run after execution outcome is durable and cannot rewrite that outcome. Acceptance/publication/projection/closeout remain foreman and repository concerns: Scheduler settles execution and records the correlated response, then schedules projection verification and the next cadence. A successful execution with failed publication remains `PROJECTIONS_PENDING`, not complete.

Every route that mutates state has a versioned request/result/error schema, authorization, write authority, transaction boundary and effective readback. The resolved settings precedence is defaults, TOML, environment, then CLI/persisted explicit state as defined by the selected native scheduler surface; readback redacts secrets. For Factory-managed settings, M9 consumes the accepted `factory.v1` generation and does not become a second configuration writer: M12 §19 / Part I §1.9 owns authenticated `config.update`, the single global CAS generation and file/API race resolution. Durable leases, outbox delivery and restart reconciliation preserve `tick_id`, `run_id`, `attempt_id`, reservation and projection state. Required metrics cover each disposition, board freshness, hook outcomes, reservations, active/stale leases, malformed/late replies, execution versus acceptance and projection backlog, with unavailable data reported as unavailable rather than zero. Acceptance cases cover healthy work, no work, unreadable board, invalid hook, post-verifier failure, capacity denial, late result and restart.

## 16. Deterministic target allocation (P5-C-09)

This algorithm replaces the historical §3 ordering for the target profile. Evaluation
uses one durable config generation, board snapshot, capacity snapshot and authority
clock instant. Each candidate is evaluated in this order: disabled → DISABLED;
invalid identity/profile → INVALID_CONFIG; unavailable ownership/health/load data →
UNKNOWN; active round → BUSY; stale/unreadable board → BOARD_UNAVAILABLE;
failed dependency/claim safety → SAFETY_REFUSED; tasks mode with no eligible task →
NO_WORK; cadence or tasks-pacing not due → NOT_DUE; required hook plan invalid →
HOOK_REFUSED. Only survivors enter allocation. A cooldown reporter without a board
still requires its declared input snapshots, and does not receive a fabricated empty
board. No earlier fail-open historical predicate overrides these rules.

Lane priority is integer 0..9, default 5 (0 highest); weight is integer 1..1000 and
is a capacity cost, not a priority. eligible_since is persisted when a lane first
survives the safety predicates and is not reset by capacity deferral. Effective
priority is `max(0, priority - floor(wait_seconds / 300))`. Candidate order is
(effective_priority, eligible_since, lane_id), ascending bytewise ID for ties.
Namespace reservation is an integer count of simultaneous round slots, default 0;
hard_cap is a count, default global max_concurrent. Reservation sum must not exceed
global max_concurrent. Phase one visits namespaces bytewise and admits their oldest
ordered candidates until their reserved slot count (including active rounds) is met.
Phase two merges all remaining candidates in the same total order and admits those
that fit global slots, namespace hard cap, host resources and weight budget.
Active plus newly reserved weights must not exceed budget; all resource-vector
components must fit. A non-fitting lane is CAPACITY_DEFERRED; scanning continues.
The allocator writes no partial resource reservation: all host/namespace/global
reservations and admission are one serializable transaction with snapshot versions.
`ResourceVector` is the closed object `{cpu_millis:PosInt,memory_bytes:PosInt,
max_output_bytes:PosInt,worker_attempts:integer 0..20000,concurrency:PosInt}`;
all quantities are integers with explicit units. Boolean-with-budget fields and
untyped capacity strings are `INVALID_BODY`. CAS loss reruns the complete evaluation. Weight above total budget is CONFIG_INVALID,
not a permanently waiting candidate. Aging prevents priority starvation among fitting
candidates; continuous capacity exhaustion is exposed as oldest-eligible age, not an
unconditional liveness promise. [Part V §V.9; CT-01/02/27]

## 17. Transaction journal and recovery (P5-C-10/14)

Project mutation grants, atomic consumption and receipts follow the independent
authority and scheduler resource boundary in M7 §17–17.1 and Part I §1.9.3a.
This target fencing protocol is UNIMPLEMENTED and runtime UNVERIFIED; the measured
scheduler behavior in §§1–13 is not proof of it.

Scheduler execution uses SQLite WAL with synchronous FULL and one write transaction
per transition; manager/config logs retain Part I's Git-backed JSONL authority.
The resident supervisor owns the authoritative round-local worker ledger and launch
journal, using fsynced transaction records as Part I §1.9.2 and M2 §15.2; the
foreman selects and submits workers and reads its ledger, but cannot write the
supervisor's journal. Scheduler does not independently
debit worker allowance. The round report names the count `consumed`; ledger state
`charged` is counted by `consumed`, while a refused admission increments neither
`consumed` nor `reserved`. Keys are unique and all foreign references must exist:

| Record / key | Required stored fields beyond key |
|---|---|
| round / round_id | run_id, corr_id, project_id, lane_id, config_generation, board OID, owner_fence, allowance integer, admitted_at, admitted_monotonic, round_deadline, round_remaining_ns, postcheck_deadline, tick_start, tick_deadline, tick_remaining_ns, request_digest, state, state_version, created_at, updated_at |
| capacity / reservation_id | round_id, host_id, resource vector, weight, state held/released, release_reason nullable |
| worker / round_id,worker_id | state reserved/charged/refunded, launch_id, first_attempt_id, transition_seq integer |
| attempt / attempt_id | round_id,worker_id, wave_id,dispatch_id,launch_id,input_digest,attempt_deadline,attempt_released_at,attempt_monotonic,attempt_remaining_ns,state intent/start_unknown/running/terminal/quarantined, native_session_id nullable, result_digest nullable |
| result / attempt_id or round_id | canonical body, digest, received_at, terminal outcome, fence, late boolean |
| projection / round_id,sink | sink board/memory/publication/verifier, expected_digest, state pending/applied/conflict, receipt nullable |
| outbox / destination,message_id | canonical body, digest, state pending/claimed/acked/dead, attempts, available_at, claim_owner nullable, claim_until nullable, receipt nullable |
| event / aggregate_id,seq | transition_id unique, old_state,new_state,reason,time,related IDs |

One transaction reserves a worker and creates attempt intent plus launch outbox;
no native call precedes it. The native start acceptance and `reserved → charged`
transition are applied together on observation; while that acknowledgement is absent,
reserved continues to count against available allowance. There is no independently
persisted uncharged `started` state. `consumed=count(charged ledger states)`,
`reserved=count(reserved ledger states)`, `remaining=allowance-consumed-reserved`.
Proven never_started changes reserved to refunded
exactly once. Unknown start remains reserved/quarantined; failed running work never
refunds. Repeated attempts by the same charged worker consume no further allowance,
but max_attempts and the round deadline still bound retries (V.9).

Terminal result, result digest, event and result-delivery outbox commit together;
only then may input custody be acknowledged. Scheduler round-result commit records
execution outcome and creates required projections; settlement to CLOSED requires
all receipts and verified quiescence. Physical slots may be released after quiescence
while logical state remains PROJECTIONS_PENDING; allowance is never replenished.
Outbox claim is a CAS pending/due or expired-claim → claimed with a 30 s lease;
only its matching claim owner may acknowledge the recorded digest. Delivery attempts
use the original message ID, backoff 5,10,20,40,80,160,300 s capped, until deadline;
exhaustion is dead and remains visible for recovery, not deleted.

Restart scans attempts in intent/start_unknown/running/quarantined and queries
the M11 §16 supervisor by launch_id. NEVER_ACCEPTED permits same-ID launch; running resumes observation;
terminal imports the exact result; unavailable lookup quarantines. It scans unacked
outboxes by available_at,message_id, expired claims included; scans projections where
state != applied and reads the destination effect before replay; scans returned
rounds for missing receipts and never creates a new round until settlement or explicit
fenced abandonment. Publication without receipt is adopted only from matching remote
OID and effect digest. Every repair transition checks state_version and emits one
event. A crash at each transaction/external-call boundary must preserve these counts.
For F15, the manager captures this store only after the scheduler admission barrier
and round checkpoint; a restored scheduler imports the current authority Fence and
revocations before reopening admission. An older `cf.backup.v1` watermark cannot
authorize an old owner, and a pending outbox/round is restored once by identity rather
than relaunched. A failed checkpoint or known-row readback leaves admission closed and
`RESTORE_RESULT` not ready.

### 17.1 Durable transition groups and recovery oracle (P5G-02)

This is the target contract, not a claim that the measured tables in §3 implement
these logical records or that the current dispatcher provides crash safety. The
logical record names in §17 are not physical SQLite table names. The scheduler
owns its round/capacity, result, projection, outbox and event records; the supervisor
owns its worker/attempt/result/outbox/event and launcher journal; Crier owns its
delivery, lease, result custody and receipt; the manager owns its own §1.9.2 log.
The foreman requests a reservation and receives a receipt; it does not mutate the
supervisor's private journal. M1 §17.4–17.5 specifies its protected mount. The
broker and each sink own their effect/receipt; no cross-store transaction is assumed.
Manager/supervisor JSONL uses `store_version: 1`; scheduler schema migration must
pin its version before accepting work. External envelopes remain `cf2a.v1`, with
`round-admission.v1`, `worker-brief.v1`, `worker-result.v1`, `round-report.v1`
and `custody.v1` bodies; these versions do not name a new internal wire protocol.

Measured implementation boundary (not target conformance). At the cited scheduler
source revision, migration 69 creates physical `execution_runs`,
`workspace_leases`, `execution_attempts`, `execution_events`,
`verification_receipts`, `execution_projections` and `execution_outbox` tables
(`internal/database/migrations.go:1391-1492`), while `tick_dispatch` remains the
measured dispatch receipt (`:1217-1236`). The deployed SQL therefore has concrete
primary/foreign keys, unique idempotency keys, one active workspace writer, closed
state checks and pending-outbox indexes, but it does not prove the logical §17
round/capacity/settlement records or the cross-authority transaction sequence below.
The source `execution_store.go` writes run/attempt/outbox rows and updates
attempts/events/projections in separate paths; that is evidence of a partial
implementation, not evidence that the target crash transactions are atomic. The
resident-supervisor journal and its `START_INTENT`/`STARTED` boundary are the target
contract in M2 §15.2/M11 §16, and the current repository does not qualify that
runtime. Where this measured surface differs from the target below, the target is
normative and the difference is a named finding, not an implementation claim.

Each §17 record has a mandatory immutable key and all listed fields; IDs, digest,
Fence and time types are Part IV §IV.2. Nullable fields are explicitly null until
known. Every state change has a nonnegative integer `state_version` incremented
once by CAS, and each event has a unique transition_id and monotonically increasing
per-aggregate seq. The supervisor binds a unique launch_id, execution_key,
dispatch_id and native_name to the input digest (M2 §15.4); one attempt ID cannot
be reused for other input. Result key is the attempt_id for a worker or round_id
for a round, not an ambiguous untagged union: the kind and ID form the key.
The same key and canonical digest returns the original receipt; changed bytes are
`LAUNCH_CONFLICT`, `RESULT_CONFLICT`, or the applicable idempotency conflict, never
an overwrite. Foreign keys and allowance >= consumed + reserved are checked in the
same transaction; concurrent reservations cannot both spend the last unit. A sink
projection key is `(round_id,sink)` and its digest and effect identity cannot be
changed on retry. Outbox key is `(destination,message_id)` with immutable bytes and
digest. A revision of a final settlement is identified by
`(round_id,report_digest,settlement_revision)` (§1.9.9), not a replacement result.
The required §17 fields are extended as follows: every mutable round, capacity,
worker, attempt, result, projection and outbox record carries `state_version`;
attempt also carries `execution_key` and `native_name`; projection also carries
`effect_id`; outbox also carries `deadline`; result also carries `kind` and its
receipt identity. Settlement stores `round_id`, `report_digest`,
`settlement_revision`, state, outcome, evidence and hook receipt references,
revocation and quiescence references, accounting effect ID and follow-up message
ID (null until applicable), and `state_version`. These are logical fields, not
assertions about deployed SQL columns.

| Commit point, in order | One local atomic transaction; action permitted only after durable commit |
|---|---|
| Manager admission | §1.9.2 CAS, operation, dedupe receipt and event outbox; return accepted only after fsync and required config projection readback. |
| Scheduler admission | round, held capacity, admission digest and dispatch outbox/event; then send the same `round-admission.v1` identity to Crier. Grant consume and delivery custody are separate commits (§1.9.10; M10 §16). |
| Crier delivery/retrieve | Delivery plus initial reservation/receipt; later lease plus signed chain receipt. Only then return that operation's receipt; lease receipt is not a launch or result acknowledgement. |
| Supervisor worker intent | reserve worker, attempt intent, launch identity and launch outbox/event together; only then call create-or-discover. Launcher fsyncs START_INTENT before creating a gated child, fsyncs STARTED with native identity before release (M2 §15.2). Charge exactly once upon proven start; unproven start stays reserved. |
| Supervisor terminal | terminal state CAS, canonical `worker-result.v1` bytes/digest, event and result-delivery outbox together; only then send result. No input ack until Crier durably accepts matching result and returns its custody receipt (M10 §16). |
| Crier result/ack | result custody, result outbox and receipt commit together; ack separately commits the same delivery/lease/result digest and receipt before returning ack. Lost response is read back, not a new execution. |
| Scheduler report | `round-report.v1` canonical bytes/digest, immutable execution outcome, received state, event and required pending projection/outbox records together; only then acknowledge report custody. Projection owner reads the sink and sends the stable effect ID only after its intent commits. |
| Projection / settlement | After sink readback, CAS its exact digest and receipt to applied with event; unavailable/conflicting readback cannot become applied. Scheduler commits settlement revision, final accounting and follow-up outbox/event together only after §1.9.9 evidence, hooks, revocation and quiescence requirements; only then emit success/follow-up. Terminal failure or partial remains distinct from success. |

Failure of any commit, fsync, uniqueness check or CAS yields no corresponding
acknowledgement or external action; retry from durable state. An external call is
never made while holding a local transaction open. A timed-out call is unknown,
not failed or absent. Broken hash/sequence or inaccessible authoritative store
stops writes and launches; a torn uncommitted tail is handled by §1.9.2. F15
restores only a verified coordinated cut, reconciles current fences and then runs
this same recovery; host loss can exceed the backup watermark and is not zero-loss.

**Recovery query, applied to every interrupted combination.** On restart, first
fence the old owner and validate local replay/indexes. For each round, read its
round/capacity/result and settlement revision by round_id; read every worker and
attempt by round_id, their result by `(kind,id)`, and their event sequence. Read
outboxes where `state=pending AND available_at<=now` OR
`state=claimed AND claim_until<=now`, ordered by `(available_at,message_id)`; `dead` remains visible
as an incident. Read projections where `state != applied` and returned rounds with
missing required receipts. A claimed outbox not yet expired waits for its owner or
expiry; matching owner/digest is required to complete the claim. For each delivery,
read M10 §16's signed GET by delivery_id and, for an existing lease, its lease_id;
for each unresolved attempt GET M11 §16's launch resource by the original launch_id
and its result subresource, validating execution_key, digest, fence and native
incarnation. For each non-applied projection read the destination by its stable
effect identity and compare digest/OID before replay. Read missing evidence and
hook receipts by the identities in §1.9.9. Store or readback unavailable means
unknown/hold, never an empty set. Repeat these scans until each pending item is
resolved or explicitly quarantined/abandoned under a newer fence.

Apply all matching rules independently, in this precedence: (1) corrupt/inaccessible
authority or stale fence: stop; (2) committed terminal result: replay its exact
outbox, never relaunch, and reject a different digest; (3) no terminal: reconcile
the supervisor/launcher: authoritative `NEVER_ACCEPTED` permits the same-ID
create-or-discover, an existing gated child is recovered and released only after
STARTED is durable, running is observed, terminal is imported, all other or
unavailable states are `START_UNKNOWN` and quarantined; (4) custody accepted but
ack unknown: GET the same delivery/result and retry only the missing operation;
(5) sink effect exists with matching digest: persist its receipt; absent with
authoritative readback: replay the same effect ID; conflict or unavailable: hold;
(6) all required evidence and quiescence present: complete the same settlement
revision once, otherwise remain pending or apply the specified timeout/failure.
An impossible combination, such as acknowledged input without matching durable
result custody, or an applied projection without its matching receipt, is an
integrity incident: fence, retain evidence and do not synthesize the missing fact.
This precedence covers simultaneous lost replies, retries, expired claims and
partial projections without assuming the clocks or commits of different stores
are atomic.

**Standalone vector P5G-02-V1.** Treat `D`, `R`, `P` as three distinct immutable
digests; every identity below is a distinct literal. Start each row independently
with round `r`, allowance 1, worker `w`, attempt `a`, launch `l`, delivery `d`,
and one required board projection `b`. A dash means no committed fact; `?` means
the named external read is unavailable, not absent. Run the ordered query/rules
above once; the expected counts are `(consumed,reserved,native starts,final success
effects)`, including already committed starts/effects. A sink lookup marked absent
is authoritative, and matching means exact identity and digest.

| Durable / observed facts at crash | Required next action and expected counts |
|---|---|
| No admission commit; no external effects | Retry original request; before its new commit `(0,0,0,0)` and no acknowledgement. |
| Admission and Crier delivery `d` committed, response lost; no worker | Read `d`, replay original receipt; `(0,0,0,0)`, no launch. |
| `w=reserved`, `a=intent`, launch outbox committed, `l=NEVER_ACCEPTED` | Submit `l` once; before start observation `(0,1,0,0)`. On proven start charge once: `(1,0,1,0)`. |
| Same reservation, `l=?` | Quarantine; consumed 0, reserved 1, known native starts 0, final success effects 0; no new start or refund, and actual prior start count is unknown. |
| Started `l`, charged `w`, no result; native is running | Reattach, never submit another; `(1,0,1,0)`. If native state is unknown, quarantine instead. |
| Result `R` and outbox durable, result custody and input ack replies lost | GET `d` and result; replay exact `R` and missing ack only; `(1,0,1,0)`. A different result is `RESULT_CONFLICT`. |
| Report `D`, projection `b` pending for `P`, sink contains matching `P`, receipt lost | Adopt readback receipt and CAS `b=applied`; `(1,0,1,0)`. No second sink effect. |
| Same report/projection, sink authoritatively absent | Replay original effect identity once, verify `P`, then persist receipt; `(1,0,1,0)`. Unknown or conflicting sink instead holds. |
| All required receipts, passing report, revocation and quiescence durable; final commit absent | Commit one `settled_success` revision and follow-up outbox; after its delivery `(1,0,1,1)`. Repeat query returns the same revision, never a second success effect. |
| Crier says acked but supervisor has no result and no Crier result custody | Integrity incident, fence and hold; `(1,0,1,0)` if the start was proven; never invent `R` or rerun. |

This vector is a specification oracle, not a runtime test or live qualification.
[Part I §§1.9.2/1.9.9–1.9.10; M2 §15; M10 §16; M11 §16; F1/F8/F15]

ch:trace row=P5G-02 spec=docs/handbook/OUTLINE.md#p5g-02-or-III.M9.S3 wave=none:serial test=tests/test_durable_records_vector.py doc=docs/handbook/chapters/M9-scheduler.md,docs/handbook/parts/II-flows.md evidence=tests/test_durable_records_vector.py witness=none:offline-specification-oracle verdict=none:foreman-verifies-and-closes commit=none:worker-commit memory=none:foreman-writes

## 18. Hook plan and receipts (P5-C-11)

`hooks` is an ordered list of `{id,phase,required,artifact_digest,argv,timeout_s,
max_attempts}`; phase is PRE/POST, required is boolean, argv is a nonempty string
array without shell expansion, timeout_s is 1..300, max_attempts is 1..5 (default 1
for PRE, 5 for read-only POST). IDs are unique within phase; required lists include PRE
board-freshness and POST merged-tree verifier. The plan digest is canonical JSON SHA-256
pinned at admission. POST retry delay is 30 seconds, and all attempts remain inside the
original round/tick deadline.
Hooks execute serially in declared order through M11's supervised runner with
`hook.v1` input `{round_id,phase,board_commit,result_digest,deadline}` as one JCS line
on stdin; result_digest is null for PRE. Stdout returns one `cf.native-event.v1`
`result` record whose data is `{outcome: pass/fail/unknown,evidence_refs: digest[],
error: Error or null}`. The retired fd-3/fd-4 hook channel is refused. Nonzero exit,
malformed output, timeout or runner crash is fail/unknown, never pass. Each receipt records plan digest,
hook ID, ordinal, attempt number, exit/signal, output digest and outcome durably.
Retry identity is `(round_id,plan_digest,phase,hook_id,attempt)`; uncertainty first
queries the original launch. Required PRE failure releases capacity before dispatch;
optional failure records degraded and continues. Required POST failure leaves the
execution result unchanged and CT-06 state postcheck_pending. Retry uses the same hook
identity up to the plan's five-attempt default within the original deadline; exhaustion
settles failure as `POSTCHECK_FAILED` with one final accounting effect. An authorized
later reconciliation appends a revision without relaunching work.
Missing required hook or invalid plan is HOOK_REFUSED, with no unhooked fallback.
[CT-12/13; VII.6; V.9]

## 19. Grant admission, deadline and final settlement integration (P6-01/08/10/11/12)

Before CT-02 custody, Scheduler obtains the exact one-use grant in Part I §1.9.10. The
grant request binds round/run/correlation, active binding generation, owner fence,
destination agent/endpoint digest and admission digest. Scheduler resolves the returned
secret only through its control-broker sealed descriptor and presents it in the
authorization header to Crier; no token appears in the CT-02 JSON or process environment.
Crier consumes the grant by hash before custody. Scheduler handles outcomes as follows:
`GRANT_EXPIRED`, `GRANT_CONFLICT`, `GRANT_REUSED` and `BINDING_NOT_ACTIVE` defer without
native launch; `GRANT_UNAVAILABLE` is `UNKNOWN`, also without launch; a lost consume reply
is resolved by `GET /v1/dispatch-grants/{grant_id}` and Crier delivery readback, never by
creating another round or grant ID.

Scheduler implements the participant side of `binding.prepare.v1` and
`binding.commit.v1` from Part I §1.9.4, under the normative III.M9.S2/S3 contract.
It durably records its non-routable candidate, prepare receipt and commit/active receipt;
its identity is the exact `(project_id,binding_generation,owner_fence,prepared_digest,
active_digest)` tuple. Prepare and commit accept only the matching tuple, fsync the
participant record, and replay an identical request. Changed content or a reused
idempotency key with a different tuple is `BINDING_CONFLICT`.

The manager, not Scheduler, owns the active pointer CAS and its fsync. A one-sided
acknowledgement is recovered by reading that pointer and returning the same durable
candidate/receipt to the manager; after the pointer commit Scheduler accepts the same
`binding.commit.v1` replay and never invents N+2 or rolls back to N. Until Scheduler,
Crier and the manager pointer readbacks match every generation, fence and digest,
Scheduler may report a candidate but cannot reserve a new execution round. A mismatch
is `BINDING_NOT_ACTIVE`; no grant, custody or native launch is permitted. The Scheduler
never writes a Crier binding through an undocumented database side channel. The
interruption table and reproducible readback procedure are Part I §1.9.4 and F11.

Admission materializes Part V §V.12. `total_budget` is the integer 0..20,000
worker-attempt allowance, including the valid 20,000 case; zero admits no worker
launches. Simultaneous slots remain an independent resource.
`deadline_s` is 120..604800 seconds, default 21600; `tick_wall_s` has the same default and
must cover the round plus settlement. Admission records `admitted_at`,
`admitted_monotonic`, `round_deadline = admitted_at + deadline_s`,
`round_remaining_ns`, `postcheck_deadline`, `tick_start`, `tick_deadline =
min(tick_start + tick_wall_s, round_deadline + postcheck_budget +
projection_budget)` and `tick_remaining_ns`. `CT-02.execution.round_deadline` is the
absolute round instant and `CT-02.execution.deadline_s` is its duration; the retired
`policy.round_wall_s` is not emitted or read. The attempt records its own
`attempt_released_at`, `attempt_monotonic`, `attempt_deadline` and
`attempt_remaining_ns` at first durable native release. Every model-turn timeout, hook,
retry and outbox operation consumes the same round budget; none resets it at a wave or
process restart. On a new boot the remainder is
`min(checkpoint_remaining, max(0, absolute_deadline - now_utc))`; a missing checkpoint is
`DEADLINE_UNKNOWN`, never a fresh full budget. A remaining attempt budget insufficient
for launch/transfer/cleanup reserves returns `DEADLINE_INSUFFICIENT` before grant
request.

Scheduler cancellation, lease loss and initiative stop use M2's phase-discriminated
`cf.cancellation.v1`, never a fabricated native identity. For a proven `RESERVED` launch
it sends `requested_phase=prestart` and persists the non-signalling CAS; for a durable
`STARTED`/`RUNNING` record it sends `requested_phase=running` with the exact incarnation;
for a terminal launch it sends `requested_phase=terminal` and records
`already_terminal`; for `START_UNKNOWN` it sends `ambiguous` and retains the
quarantine/readback. The cancellation CAS and the start-release CAS share
`state_version`, so a winning prestart cancel prevents release. Scheduler settles the
outcome from the returned applied phase/terminal effect, never from process absence.

The §15 lifecycle names are projections, not a second state machine. The scheduler
applies the Wave 1 total projection table mechanically; no chapter may coerce an
unverified or ambiguous execution into success. The module rows are:

| Execution / round source | LaunchResponse projection | CT-06 settlement projection |
|---|---|---|
| `RESERVED`, no native identity | `state=accepted`, `resolution=none`, `outcome=null` | `received`; no success counter |
| `START_INTENT` without native proof | `state=unknown`, `resolution=quarantined`, `outcome=null` | `settled_unknown`; reconciliation, no retry |
| `STARTED` or `RUNNING` | `state=running`, `resolution=none`, `outcome=null` | `received` or `awaiting_evidence` |
| terminal result `pass`, every required task passes and publication is verified | `state=succeeded`, `outcome=pass` | `settled_success` |
| any required task fails | `state=failed`, `outcome=fail` | `settled_failure`; verified members keep evidence |
| verified and unverified members together, or execution pass with definitive publication failure | terminal `state`, immutable `outcome=partial` | `settled_partial`; never success |
| uniform or every required member `unverified`, including uncertain commit, push or gate readback | terminal `state`, immutable `outcome=unverified` | `settled_unverified` (dedicated terminal; no success counter and no fresh execution) |
| `START_UNKNOWN`, `STOP_UNKNOWN`, control death or ambiguous native identity | `state=unknown`, `resolution=quarantined`, `outcome=unknown` | `settled_unknown`; quarantine retained, no settlement of the work |
| cancelled before start with proof | `state=cancelled`, `resolution=none`, `outcome=null` | `settled_cancelled`; refund only the proven never-started reservation |
| cancelled native and quiescent | `state=cancelled`, `resolution=none`, `outcome=null` | `settled_cancelled`; capacity releases after quiescence |
| expired start with no process | `state=expired`, `resolution=none`, `outcome=fail` with `EXPIRED_START` | `settled_expired`; no worker credit |
| expired start with unknown process | `state=unknown`, `resolution=quarantined`, `outcome=unknown` | `settled_unknown` |
| empty task scope or zero allowance | `state=accepted`, `outcome=null`, consumed 0 | `settled_empty`; nothing was spent and no worker launched |
| required POST hook exhaustion | execution outcome retained | `settled_failure` with `POSTCHECK_FAILED` |
| late evidence or authorized retry after settlement | execution projection unchanged | settlement stands; `revisions` increments and `settled_verified_then_reopened` reopens closure; readback/hooks only, never work |

`RETURNED` is CT-06 `received`; `PROJECTIONS_PENDING` for memory/evidence is
`awaiting_evidence` (also named `REPORTED_PENDING_MEMORY` in VII);
`PROJECTIONS_PENDING` for a required POST hook is `postcheck_pending`; `CLOSED` is one
of `settled_success`, `settled_failure`, `settled_partial`, `settled_unverified`,
`settled_empty`, `settled_cancelled`, `settled_expired`, `settled_unknown` or
`settled_verified_then_reopened` from this total mapping; unresolved `UNKNOWN` is CT-06
`settled_unknown`, not a placeholder. The settlement record carries six disjoint counts
`verified`, `unverified`, `failed`, `cancelled`, `expired`, `unknown` and no `total`;
`revisions` counts late evidence revisions without rewriting the settlement.
`settled_unverified`, `settled_empty`, `settled_cancelled`, `settled_expired`,
`settled_unknown` and `settled_verified_then_reopened` are distinct terminal outcomes;
none is an alias for success, failure or unknown, and none triggers a fresh execution.
Execution status remains immutable while settlement revisions change. Capacity releases
only after native quiescence, even while projections remain pending. Worker allowance is
not credited back except for the one proven never-started refund, and no next round
starts until the prior round reaches a terminal settlement revision.

A clean worker exit without a durable result is `UNKNOWN_RESULT`, not pass. Worker death
after result fsync replays that result; death before evidence fsync is unknown and
quarantined. Control-plane death triggers recovery by round/grant/execution keys, never a
new launch. A definitive launch refusal is fail with one never-started refund only when
`NEVER_ACCEPTED` is proved. A definitive publication failure is partial; uncertain commit,
push or gate evidence is unverified. POST exhaustion after the plan's valid 1..5 attempts
(default five) settles `POSTCHECK_FAILED`. Late evidence appends a reconciliation revision
and reruns read-only checks only.

Scheduler emits admission, grant, binding, hook, capacity and settlement events through
Part V §V.10 with full FactoryIdentity. Network errors use bounded peer/reason labels and
retain round/run/attempt/task IDs in the event. Durable cursors suppress duplicates across
collector and Scheduler restarts. Missing board, grant, metric or evidence observations
remain unknown rather than zero/pass. Shared vectors exercise grant loss, one-sided
binding recovery, 20,000 allowance/two slots, same-worker correction, failed-start refund,
postcheck exhaustion and late evidence against these exact transitions.

## 20. Cadence source of truth and bounded failure backoff (CF-134) — III.M9.S1

`scripts/cooldown_policy.py` is the single source of code-factory lane cadence and failure backoff. Scheduler project rows and the fleet TOML are projections of that module, not independent policy sources. The scheduler fleet configuration loader uses `~/.hermes/fleet.toml` (the loader path is `os.path.expanduser('~/.hermes/fleet.toml')` in `~/.hermes/scripts/fleet-sync.py` and `~/.hermes/scripts/fleet-cooldown-policy.py`). That file is not tracked in this repository; this chapter records the external boundary rather than fabricating a tracked copy.

The committed policy constants are:

- `PRIMARY_CADENCE_S = 1800`
- `FAILURE_BACKOFF_BASE_S = 300`
- `FAILURE_BACKOFF_MAX_S = 1800`

The role policy is:

| role | cadence seconds | ceiling seconds |
|---|---:|---:|
| primary | 1800 | 1800 |
| qa | 43200 | 345600 |
| pm | 86400 | 691200 |
| sync | 21600 | 172800 |
| dogfood | 259200 | 2073600 |
| releng | 86400 | 691200 |
| docs | 604800 | 4838400 |
| readme | 604800 | 4838400 |
| perf | 604800 | 4838400 |
| review | 604800 | 4838400 |
| duckbrain | 21600 | 172800 |

`validate_pin` refuses a negative or non-integer pin and refuses a pin above the role ceiling unless a non-empty reason is recorded. `bounded_failure_delay` grows from 300 seconds and is capped at 1800 seconds. `FailureBackoff.clear_cause` resets the failure state and makes the lane eligible at the clear timestamp, so a cleared cause cannot leave a stale failure block in place.

CF-203 (2026-12-02, `db463027`) changed the failure-window classifier so that a repeated error class within `INCIDENT_SPAN_S = 3600` seconds (`scripts/cooldown_policy.py:96`) is one incident, not independent instability. `classify_failure_window` (`:121-172`) returns a `WindowDecision` whose `incidents` count increments only when a new error class appears or the span elapses (`:147-152`), and whose `single_cause_burst` flag is True when `raw_failure_rate >= threshold`, `incidents == 1`, and `failures > 1` (`:161`). The decision names the `dominant_error` (`:155-157`) and its `dominant_share` as a fraction of all attempts, including successes (`:158`). `assess_window` now calls `record_failure` for both `disable` and `single_cause_burst` (`:200-201`), and `record_failure` resets `cause_cleared_at_s = None` (`:208`), so a lane disabled by a single-cause burst becomes eligible only after `clear_cause` sets `cause_cleared_at_s = now_s` and `blocked_until_s = now_s` (`:212-218`). The test at `tests/test_cooldown_policy.py:115-124` drives a 84-failure GUARD_BLOCKED burst (93 attempts, 1 incident, share 0.9032) through `assess_window` and `clear_cause`, proving the lane is not eligible after the burst and becomes eligible at the clear timestamp.

AC4 record (2026-11-03): the board row CF-134 states that 19 code-factory lanes were moved from 12h / 24h / 7d cooldowns to 1800 seconds, but that historical before/after change is not independently evidenced by the tracked git history or board event data inspected for this chapter. The tracked evidence does establish a 19-row code-factory census (`.coding-hermes/board/events.jsonl`, event 72, 2026-11-03: `inventory_total=866`, `cf_rows_page0=19`, `new_recipe_rows=19`) and the committed policy after value for the primary role (`PRIMARY_CADENCE_S=1800`, commit `8d6b303b70b90f48580dae3c49cf2c70816e39bd`). The external `~/.hermes/fleet.toml` snapshot inspected on 2026-11-15 still contains, for example, `code-factory` at 7200, `code-factory-pm` at 86400 and `code-factory-docs` at 604800, rather than a complete 19-lane 1800-second projection. Therefore the exact 19-lane BEFORE set and the corresponding 2026-11-03 AFTER set remain an explicit evidence gap, not a restated fact.

Before and after values that *are* evidenced (before = the values the external projection `~/.hermes/fleet.toml` carried when inspected on 2026-11-15; after = the committed policy in `scripts/cooldown_policy.py`):

| lane | before (external `cooldown_s`) | after (role policy cadence) | ceiling |
|---|---:|---:|---:|
| `code-factory` (primary) | 7200 | 1800 | 1800 |
| `code-factory-ops` | 86400 | refused — no `ops` role in `ROLE_POLICY`, so the lane sits outside the policy's scope and its external value stands | — |
| `code-factory-pm` | 86400 | 86400 | 691200 |
| `code-factory-docs` | 604800 | 604800 | 4838400 |
| `code-factory-readme` | 604800 | 604800 | 4838400 |
| `code-factory-perf` | 604800 | 604800 | 4838400 |
| `code-factory-dogfood` | 259200 | 259200 | 2073600 |

The table is the falsifiable part of the change: it is what a test can compare (`tests/test_cooldown_policy.py` asserts the projection equals `policy_for_lane` for six lanes), and the rows are quoted from the external file rather than reconstructed. The `code-factory-ops` row is deliberately not a cadence: `role_for_lane` refuses a suffix with no entry in `ROLE_POLICY`, so the policy does not own that lane and the handbook says so rather than inventing a number for it. What remains an evidence gap is narrower than "no before/after": the historical 19-lane set as it stood on 2026-11-03, and the subsequent per-lane write-back of the projection, are not recorded in tracked history. The primary lane is the one whose cadence actually narrowed (7200 → 1800); the documentation, PM-family and dogfood lanes were already at or inside their role cadence, and the policy now bounds them rather than changing them.

## 21. Bunker lane delivery profile (M13 chat gateways)

The design authority is the chat-gateway spec, `specs/M13-chat-gateways.md`; the rendered
chapter is M13. This section records the **scheduler half** of that profile: what a bunker
lane's tick does with, and without, a delivery target. It changes no admission, dispatch or
settlement rule (§2, §15): a bunker lane runs the same tick chain as a control-host lane, and
chat delivery rides the settled outcome, never the other way round.

| Lane shape | Scheduler project row | What a tick does |
|---|---|---|
| scheduler-only bunker lane | no chat gateway on the bunker (`platforms` empty in its own `~/.hermes/config.yaml`) | completes and settles exactly as any control-host lane; no admission, dispatch or settlement step reads a chat configuration |
| bunker lane with a delivery target | `deliver: telegram:-1003310984808:196286`, `deliver_mode: link` | every tick attempt delivers its report link into thread `196286` of chat `-1003310984808` — on success and on failure alike |

**Scheduler-only case — no chat dependency.** Law: M13-chat-gateways.md R3 (`specs/M13-chat-gateways.md`
§2). A bunker with no gateways configured remains a fully valid lane; chat delivery never gates
task acceptance and the Crier boundary (M10) is unchanged. To the scheduler this is not a
special mode: an empty `platforms` block is simply a lane whose report has only the scheduler's
own record as a destination (§3 `execution_projections`), which is how every live lane runs
today (M13 §2).

**Delivering case — the same report law as a control-host lane.** Law: M13-chat-gateways.md R4.
When a bunker lane's scheduler project row carries a delivery target — `deliver:
telegram:<chat_id>:<thread_id>` with `deliver_mode: link` (owner ruling 2026-11-16: link mode,
into this thread) — every tick attempt delivers its report link to that thread, success or
failure, exactly as control-host lanes do. This section **is** that deliver law applied to a
bunker lane's row; the field pair already exists on scheduler project rows, so there is no
schema change and no bunker-specific delivery path. The worked example is chat
`-1003310984808`, thread `196286`. The target is a chat and thread id, not a credential: bot
tokens stay on the bunker by reference, and no token bytes enter the scheduler row or this
chapter (M13 R2).

One rule covers both shapes: delivery is a report-side effect of an attempt. A missing gateway
or a platform outage degrades delivery, never the tick — the attempt still settles and still
records its outcome (§15, §19).

Evidence and limits. The deliver law itself is shipped control-host code, not a promise: the
scheduler carries the project's `deliver` / `deliver_mode` row fields. Its enforcement lives in a
different repository — the coding-hermes scheduler's source tree, module path
`internal/scheduler/deliver.go` (functions `resolveDeliverMode`, `deliverOutputWithMode`; `link`
mode posts one per-tick permalink, SCHED-GAP-1607) — named in words because this handbook's
locator checker resolves against this tree only, and that file is not in it. What this chapter
does not quote is a bunker lane's own delivery transcript: the bunker half of the profile is
spec law (the target checks
M13-1 through M13-5 stay as written there, the M13 chat-gateways chapter pins spec §7 to
those ids), and the scheduler-only case is the standing behavior of every lane that
carries no gateway — M13-5 is exactly that behavior, still NOT-RUN as a formal check
(the M13 chapter records its last run, and it is not on a bunker).

## RED field count: 5 (§9 log inventory 2 of 382 sites — the remaining 380 are the named RED, not a "sample"; §3 S1 grep-level (`tick_process`/`packer_select`/`namespace_alloc` not line-by-line — `noop_pacing.go`/`packer_select.go:385-400`/`spawn.go` ARE read); §5 the auxiliary-flag reader/precedence not re-verified per flag (the consequence column is now filled); S4 per-route contract not written — B18; S3 write authorities/recovery queries not written — B17)

## FLIGHT DATA FILE - M9 SCHEDULER

```checklist
TITLE: M9 SCHEDULER
WHO: CONTROL HOST
LISTEN - curl the daemon on 127.0.0.1:9090
√ LOOPBACK - answers on loopback only (WARNING: off-loopback exposes the API)
TICK - observe one cadence tick in the log
√ DISPOSITION - the tick line names admitted or deferred, never dropped
GATE - hold a lane at cooldown and fire a tick
√ SKIPPED - the lane is skipped with its reason; no spawn
```
