# Part I — System arrangement

![System map](figures/system-map.svg)

The Factory arranges the components enumerated by `docs/SYSTEM-MODEL.yaml` on six
layers, joined by `CT-01`…`CT-30` plus `CT-06R` (Part IV), and exercised by
16 primary flows with explicit subflows (Part II). The model also names the two
external forge peers, the inference provider, authority and mutation broker.
A box on the map is a responsibility, not a path; the path that implements a box
lives in its `impl` note and may move without the system changing. Every box also
carries a role/host boundary: components tagged BUNKER execute inside the Bunker
deployment/execution boundary — the Bunker daemon's create/exec/cp surface, in a
profile selected by §1.6. Every model component has an explicit host value;
`external` denotes a provider, `authority` an independent failure domain, and
`controller-and-bunker` a separately instantiated service on both sides. Solid lines are interfaces that work as
documented, dashed lines are broken and named, dotted lines are designed but not
built.

The arrangement exists to serve the governing product definition (Part 0): a
person tells their agent what project or work they want, the agent turns that
intent into a Boardctl-backed plan, and the Factory builds the requested project
end to end against its acceptance criteria — while a deterministic
infrastructure-as-code management layer keeps the Factory's own infrastructure in
its declared state. The six layers are explanatory groupings that aid reading;
they may evolve as the design becomes complete and are neither a frozen
architecture nor a limit on the services the Factory may require. The stack reads
bottom-up: control decides, transport carries, execution does the work, memory
remembers, governance decides whether to believe the result, and evidence is what
a human finally reads. Counts are derived from the model's component/layer membership, including the
GUARD responsibility and external peers, rather than frozen prose totals. The
14 module chapters (M0–M13) remain implementation coverage; boundary peers and
new target responsibilities below do not acquire invented module ownership.

Four resolved decisions fix the arrangement and are repeated wherever they matter.
First, the project foreman runs **inside its Bunker**; Crier is the launch/return
boundary — the scheduler's envelope enters the Bunker through Crier, and the
foreman's response returns through Crier to the scheduler on the control host, which
records it and triggers subsequent processing. Second, **DuckBrain is installed in
every Bunker** and must expose the same logical project memory data/view as the
controller under Part V's same-namespace shared-Git profile; F3 defines local
commit acknowledgement and pending synchronization. This is specified target
behavior, not a measured installation claim. Third, the Task Router is future and not part
of the MVP, placed after Node and before Harness, and the MVP bypasses it — Hermes
is the fixed MVP harness. Fourth, the **Factory manager** — the deterministic
infrastructure-as-code management/reconciliation service and its desired/observed
state store — is a required component of the arrangement; it is specified in this
Part, registered in `docs/SYSTEM-MODEL.yaml`, and marked TARGET-UNIMPLEMENTED: not
yet built. Its language remains open; §1.9.2 fixes persistence semantics. The
CF2A-01/P5-A model contains manager and provider boundaries; wave C must regenerate
figures and the manifest caption from its digest before issuing the book.

## 1.1 General arrangement

The general arrangement drawing (above; regenerated from `docs/SYSTEM-MODEL.yaml`)
places the system's physical and trust structure:

- **The control host** holds the scheduler, the factory manager with its
  desired/observed state store, the credential issuers, the gateway and the
  inference proxy.
- **The Crier delivery boundary** separates control from execution. Every work
  crossing is labelled by payload and direction: the launch leg carries the
  signed envelope (`CT-02` → `CT-03`, LAUNCH); the return leg carries the
  foreman's durable response (`CT-06R` → `CT-06`, FOREMAN RETURN).
- **A representative project Bunker** contains the foreman, the Hermes worker
  (node, harness), the project checkout with its **embedded Boardctl board**, and
  the per-Bunker DuckBrain integration which must expose the same logical project
  memory data/view as the controller. No universal Bunker execution mode is
  assumed: image-backed and persistent-container profiles are chosen per Bunker,
  and memory uses the same-namespace shared-Git profile (F3).
- **The factory manager and its desired/observed state store** sit beside the
  scheduler on the control host. Its arrows carry its provisioning, readiness and
  binding updates **to** the Bunker (provision/install, replacement placement),
  **to** Crier (registration/routing bindings) and **to** the scheduler (target
  availability knowledge). Those arrows are dotted — designed, not built.
- **External Git providers are drawn as two, not one**: GitHub (measured
  credential machinery, M7) and GitLab (a required target provider with its own
  adapter and identity semantics, never assumed to inherit GitHub App behavior).
  Additional providers are identified by name when required, never inferred. Each
  provider sits behind its own credential trust boundary.
- **Credential trust boundaries are drawn as insets**: model access (node → proxy
  → upstream, the node never sees a provider key), forge credentials (issuer →
  install delivery → runtime file), and Bunker platform authentication. The
  insets distinguish who issues a credential, who delivers it, where it executes,
  and what may read it (§1.4).

Arrows on the map carry contract ids as cross-references into Part IV; layer
names are the explanatory groupings of the opening section and may evolve.

## 1.2 The normal operating sequence

The sequence below is the approved target for one foreman round. It is drawn in
Part II (F1) with the round loop and wave detail; the ordering and ownership
stated here govern, and Part II supplies the full procedures.

1. **Refresh and check the board.** The scheduler refreshes the repository and
   board copies — local and remote — *before* eligibility is judged, and a
   scheduler-owned board-check verifier classifies the result: work, no-work, or
   an unreadable board. An unreadable board is never dispatched against.
2. **Admit the lane.** Admission policy (cadence, capacity, fairness, pacing)
   decides whether a round runs now; refusals carry a named reason and release
   their reservations.
3. **Deliver and launch the foreman round.** The scheduler sends an identified
   foreman-round request with its **total-worker allowance** through Crier; the
   selected execution adapter launches the project foreman inside its Bunker.
4. **Select, claim and brief (wave 1).** The foreman reads the current board and
   project memory (local namespace queries remain a supported path when the
   DuckBrain HTTP service is unavailable), analyzes impact through Hilo, selects
   and claims useful compatible work, and assembles worker briefs with acceptance
   criteria, model/provider access and isolated workspaces.
5. **Workers implement under guard.** Each worker produces commits under the
   required GitReins guard and the independent acceptance process. Failed
   criteria return to correction; branch success remains distinct from verified
   merged/published work.
6. **Verify and publish.** The foreman verifies the integrated and published
   results as required — merged-tree proof, required checks — before counting any
   result.
7. **Update board and memory.** The foreman updates each task-board record with
   evidence, ensures every worker has a correlated DuckBrain entry describing its
   work, and creates a DuckBrain entry for the wave. If the DuckBrain HTTP path
   is unavailable but the local namespace is usable, it persists worker/wave
   records through supported native local persistence and tracks pending
   synchronization while continuing useful work.
8. **Recompute and form the next wave.** The foreman recomputes the work
   unblocked by those results and forms the next compatible wave while useful
   work **and remaining total-worker allowance** permit. **Wave boundaries do not
   replenish the budget**: the allowance is the total for the whole round,
   allocated by the foreman across compatible waves. It is a cap, not a quota —
   the foreman launches no unnecessary worker merely to exhaust it.
9. **Summarize and return.** At the end, the foreman creates a distinct DuckBrain
   summary for the complete round, linked to its worker and wave records, and
   returns through Crier a correlated report — all waves, task/worker outcomes,
   evidence, budget use, remaining work, and the **stop reason** (no useful work,
   allowance exhausted, or another named operating condition) — to the
   control-host scheduler. Final round records are durably captured locally, with
   local persistence, Git commit and remote synchronization reported as distinct
   states.
10. **Settle.** The scheduler durably records the round result; the end-of-lane
    repository/board refresh and verifier produce explicit results whose order
    and final-acceptance effect are defined so a required post-hook failure
    cannot be hidden by an earlier success record.

A task completing inside step 6 is what unlocks a later wave in step 8: the
outer loop of steps 4–8 repeats inside one round until stop, all within the
single round-wide worker allowance of step 3.

## 1.3 Components and responsibilities

Each entry states the component's purpose, form and execution location,
caller/trigger, owned decisions and state, inputs, outputs, consumers, failure
behavior, and pointers to its module chapter, contracts and settings. **Form**
separates runtime processes from prompts, configuration and libraries: a prompt
file is not a process, and a library is not a service. Source locators and
measured implementation coverage are evidence, kept in the entries and distinct
from approved target behavior.

### 1.3.1 Control — decides what should happen

**1. OPERATOR**
- **Purpose:** the human boundary — intent, priorities, approval.
- **Form/location:** human; no runtime process.
- **Caller/trigger:** conversational intent; approval requests arriving as
  `CT-18` artifacts (UNVERIFIED).
- **Owned decisions and state:** what projects are wanted and whether a result
  is accepted; the declared desired-state configuration of the Factory may be
  edited by the user or by an authorized agent acting on the user's behalf —
  never by Boardctl work authority (V2-SET-08).
- **Inputs:** approval artifacts, status readouts, events.
- **Outputs:** intent (conversational), lane declarations (`CT-01`), desired-state edits.
- **Consumers:** scheduler (lane config), factory manager (desired state).
- **Failure behavior:** not applicable; operator silence defers admission, it does not authorize work.
- **Pointers:** `CT-01` (UNVERIFIED — declared in `fleet.example.toml:15,35` and
  scheduler.db project rows; consumer `admission_mode.go:112`
  `admissionModeForProject`, M9 §6); desired-state authority Part V (target).

**2. SCHEDULER**
- **Purpose:** the control plane's clock and admission authority — whose turn it is.
- **Form/location:** runtime process (Go) on the control host.
- **Caller/trigger:** configured cadence tick or supported wakeup (F11).
- **Owned decisions and state:** lane admission (tasks vs cooldown), per-lane
  cadence/weight/pin, round issuance and settlement of every dispatch; the
  30-table SQLite execution record. Does not run work and does not know what a
  diff contains.
- **Inputs:** `CT-01` lane configuration and lane_seed extension, `CT-06` round
  reports and refreshed board copies.
- **Outputs:** `CT-02` round-admission.v1 inside cf2a.v1 (§1.9.6), admission
  refusals and settlement revisions. Legacy BuildDispatch fields are translated
  only with the persisted admission; their measured transport is not target proof.
- **Consumers:** crier (delivery), the operator's metrics surface (`/api/v1/metrics`, M9 §8).
- **Failure behavior:** gateway failure defers the tick rather than spawning
  (`no-exec-fallback=true`, M9 §5); load gate defers new spawns at threshold; an
  unreadable board is diagnosed, never dispatched.
- **Pointers:** M9 (`docs/handbook/chapters/M9-scheduler.md`); contracts `CT-01`,
  `CT-02`, `CT-06`; settings Part V (cadence, admission, pacing).

**3. FOREMAN (Hermes)**
- **Purpose:** turn a scope of board work into briefed, verified, published,
  recorded rounds — the operating agent of the project delivery loop.
- **Form/location:** LLM lane driven by seeded prompts and skills; runs **inside
  its Bunker** — a resolved decision, not an implementation detail. It never runs
  on the control host.
- **Caller/trigger:** the scheduler's round request delivered through Crier with
  the round's total-worker allowance (F1 step 2).
- **Owned decisions and state:** task selection and claims within eligible work,
  partitioning compatible work into waves, worker briefing, verification of
  returned evidence, board truth (row create/close/evidence via boardctl),
  worker/wave/round memory entries, and the round's stop reason. Does not grade
  its own homework — a judge seat does.
- **Inputs:** the delivered round request, board and memory reads (local
  namespace queries supported when the DuckBrain HTTP service is unavailable),
  worker results.
- **Outputs:** worker briefs, wave launches, `CT-14` board writes (UNVERIFIED —
  the store is measured at 357 rows/520 events, the foreman write wire is not
  exercised, M4 §6), `CT-15` DuckBrain decisions/findings through its own
  Bunker's instance (UNVERIFIED), `CT-06R` the durable return leg through Crier
  (UNVERIFIED until Part IV cites the producing call).
- **Consumers:** scheduler (via `CT-06` settlement), board, DuckBrain shared view.
- **Failure behavior:** continues useful work during temporary DuckBrain
  unavailability using supported local namespace persistence, keeping durable
  pending entries at worker, wave and round level for later synchronization
  (V2-Q-04); ends the round with a named stop reason; never infers project
  completion from one task or a quiet board.
- **Pointers:** no module chapter — boundary peer; `prompts/foreman.md` and
  `skills/code-factory-foreman` are its configuration (form: prompts, not a
  process); contracts `CT-05`, `CT-14`, `CT-15`, `CT-06R`.

**4. GITHUB CREDENTIALS**
- **Purpose:** mint, cache and refresh GitHub App installation tokens — forge
  authentication for the GitHub provider.
- **Form/location:** scripts (processes run on demand) on the control host.
- **Caller/trigger:** token refresh schedules and node installation runs (F12).
- **Owned decisions and state:** installation-token lifecycle for GitHub; never a
  token in argv (M7 §2). Does not mint the per-dispatch scoped token or the node
  tokens (M7 §12).
- **Inputs:** the App private key file (mode 0600).
- **Outputs:** CT-21 native installation credentials to the controller broker;
  Bunkers receive read-only access and attenuated capabilities (§1.9.7). M7 §6
  describes legacy node token-file delivery, not the fenced target.
- **Consumers:** broker credential custody and issuer refresh runs.
- **Failure behavior:** a failed mint yields no token file rather than a stale one; expiry is handled by refresh, not by extending scope.
- **Pointers:** M7 (`docs/handbook/chapters/M7-github.md`); contracts `CT-21`,
  M7-C1; settings Part V. GitHub is one provider of at least two: GitLab is a
  required target with its own adapter and identity semantics (§1.4, V2-ARR-06).

**5. SCOPE MINTER**
- **Purpose:** attenuate broker authority to one dispatch, not deliver a native
  GitHub write credential to a Bunker.
- **Form/location:** authority/broker service operation on the control boundary;
  fleet-gh-scope.py in M11 is legacy coverage.
- **Caller/trigger:** each admitted attempt and its authorized refresh.
- **Owned state:** capability hash, parent scope, attempt, fence and expiry.
- **Inputs / outputs:** repository/operation scope in; reference-bound capability
  out through the protected runtime-file path (§1.9.7).
- **Consumers:** resident adapter and broker validation, not arbitrary forge clients.
- **Failure behavior:** issuer/revocation outage refuses access; ending a process
  alone is not revocation.
- **Pointers:** CT-21, §1.9.7, F12; M11 legacy implementation evidence.

**6. FACTORY MANAGER** — *TARGET-UNIMPLEMENTED*
- **Purpose:** the deterministic infrastructure-as-code control service. It
  durably tracks declared desired deployment state and observed current state for
  the whole Factory, maps and manages the settings of participating systems
  through adapters, deterministically diffs and applies, and continuously
  reconciles drift and failures so the project execution environment remains
  available and correct. It coordinates the existing small tools so no operator
  or agent must learn and manually sequence every one of them.
- **Form/location (target):** a runtime management service on the control host
  with a durable desired/observed state store. The implementation language and
  HTTP framework remain open; the durable JSONL profile is §1.9.2 and the
  required wire grammar is §1.9.1 (V2-ARCH-01, V2-ARCH-03).
- **Caller/trigger:** declared events and cadence — authorized configuration
  update, drift detection, health/readiness observation, host-loss or placement
  failure, credential lifecycle operations.
- **Owned decisions and state:** the versioned desired-state schema and its
  generations; the durable observed inventory; reconciliation status; replacement
  placement and rebalancing within the declared eligible host pool; Crier
  registration/routing bindings and scheduler target-availability updates;
  lease/active-owner/fencing state for partitioned hosts. It never rewrites the
  user's desired access, capacity or policy intent as a side effect of an
  operational change (V2-SET-08), and it never improvises maintenance with an LLM
  — convergence is deterministic code.
- **Inputs:** versioned desired configuration (authorized API or declared-file
  update), observed state read back through adapters, health events, allocation
  requests.
- **Outputs:** deterministic plans/diffs, ordered adapter changes, effective-state
  readback, converged/degraded/failed status, binding updates to Crier and the
  scheduler, provisioning and replacement operations (F2), status/events/metrics
  via its versioned management API (§1.7).
- **Consumers:** operator and authorized agents (status, management), scheduler
  (availability knowledge), crier (bindings), provisioner (bootstrap work),
  monitoring and webhooks (allocation shortfalls, recovery states).
- **Failure behavior:** explicit degraded and unrecoverable states; retry/backoff,
  idempotent apply, partial-update recovery; when it cannot satisfy the declared
  allocation it exposes the exact shortfall and preserves the desired request
  rather than silently changing desired state; a partitioned old host is fenced
  by lease/active-owner semantics, not assumed dead (§1.8).
- **Pointers:** no module chapter — required target component (V2-ARCH-01);
  normative manager contracts `CT-24`–`CT-30` and `CT-06R` in Part IV §IV.1;
  desired-state and readback schema Part V §V.3/§V.6; state model §1.9.2–§1.9.4.

### 1.3.2 Transport — carries the decision

**7. CRIER (bus)**
- **Purpose:** the launch/return boundary between the control host and the
  Bunkers — delivery with per-agent signature, leases, replies, idempotency (M10 §2).
- **Form/location:** runtime process (Go) reachable from both sides.
- **Caller/trigger:** scheduler deliveries, node inbox pulls, replies, registrations.
- **Owned decisions and state:** durable inbox, leases, registration registry,
  reply routing. Does not decide, does not execute, holds no board admission (M4
  §12 B04); delivery is not task acceptance.
- **Inputs:** `CT-02` the scheduler's signed envelope, accepted by
  `internal/registry/handler.go:990` `HandleDeliver` into the durable inbox,
  verbatim after the CF-354 fix (PROVEN); `CT-04` the node's reply (PARTIAL);
  `CT-22` agent registration: normatively the authority creates `registration_id` and
  the class-`crier` credential reference at enrollment, the Crier registrar is the only
  actor that admits `register.v1` and allocates `node_id` and
  `registration_generation`;
  the node emits `register.v1` (outer `cf2a.v1`). Implementation coverage is
  unverified because no in-repo producer was measured (CF-276; M1 §6).
- **Outputs:** `CT-03` inbox message plus a 30-second lease, pulled by
  `scripts/node-bus-worker.py:1356,1383` with a signed GET and cleared by
  `/inbox/ack` (PROVEN); `CT-06` the completion event carried with ReplyTo
  correlation into the scheduler's durable inbox by
  `internal/registry/handler.go:170,1452` (PROVEN); `CT-08` hermes-session
  delivery POSTed by `internal/hermesession/hermesession.go:353 Client.Deliver`
  at the gateway origin (PROVEN).
- **Consumers:** node worker and dispatcher (inbox), scheduler (returns), gateway (sessions).
- **Failure behavior:** unacked messages redeliver after lease expiry; an empty
  list is not a lost message (M10 §11).
- **Pointers:** M10 (`docs/handbook/chapters/M10-crier.md`); contracts `CT-02`
  through `CT-04`, `CT-06`, `CT-08`, `CT-22`; settings Part V.

**8. HERMES GATEWAY**
- **Purpose:** controller telemetry/session readout; the resident Bunker adapter
  owns foreman execution. CT-08 is a Bunker-local session endpoint when used for
  work, never a controller execution fallback.
- **Form/location:** separate instances: read-only controller gateway and
  Bunker-local execution gateway under the project principal.
- **Caller/trigger:** crier session delivery; dashboard and status requests.
- **Owned decisions and state:** session records, `/api/status`, dashboard auth.
  Does not schedule and does not store the ledger.
- **Inputs:** `CT-07` model choice (UNVERIFIED), `CT-08` delivered messages
  (legacy coverage, platforms/api_server.py:1763). CT-20 terminates at the
  configured inference provider, not this telemetry gateway.
- **Outputs:** local session rows; model turns only in the Bunker instance.
- **Consumers:** the session store; crier's hermesession client.
- **Failure behavior:** its failure defers scheduler ticks (`no-exec-fallback=true`, M9 §5) — degradation, not fallback.
- **Pointers:** boundary peer — no module chapter; contracts `CT-07`, `CT-08`, `CT-20`.

**9. INFERENCE PROXY**
- **Purpose:** the only holder of the provider credential for node inference.
- **Form/location:** runtime process (`~/.hermes/` + `scripts` + `/cf-inference-proxy.py`) on the control host; this is a host path, not a repository path.
- **Caller/trigger:** node chat-completion requests.
- **Owned decisions and state:** provider credential custody; node admission by
  token; model allowlist; stream/buffer handling (M12 §2). No anonymous paid
  path; a node never sees a provider key.
- **Inputs:** `CT-19` chat completion with a node bearer token — the proxy half
  is measured (401 without a token); the node client half is config-wired with no
  call site in this repo (M12 §6).
- **Outputs:** `CT-20` forwarded inference upstream, 300-second timeout; usage
  JSONL per request (node, model, status, bytes, M12 §8).
- **Consumers:** nodes (responses), observability (usage records).
- **Failure behavior:** fail-closed at startup — no token file or no upstream key
  exits 2 (M12 §11); the upstream is a rumour with one side named and healthy
  streams are unframed to completion (M12 §6).
- **Pointers:** M12 (`docs/handbook/chapters/M12-inference-proxy.md`); contracts `CT-19`, `CT-20`, M12-C1, M12-C2.

**29. CHAT GATEWAYS (BUNKER HERMES)** — *SPEC-DERIVED (M13)*
- **Purpose:** give each bunker Hermes its own chat-gateway connections — Telegram
  first, gateway-platform agnostic — so a bunker can hold a chat identity of its own,
  deliver tick reports into configured chat threads, and remain fully operable when
  chat is absent (M13 §2).
- **Form/location (target):** Hermes `platforms.*` / `gateways.*` configuration inside
  each Bunker's `~/.hermes/config.yaml`, generated/merged by the provisioner; no
  runtime process of its own — the gateway legs are the Hermes gateway's own.
- **Caller/trigger:** chat platform events inbound; scheduler tick closeout outbound on
  lanes that carry a delivery target.
- **Owned decisions and state:** the bunker's own bot identity and its `token_env`
  reference — never the control host's token (M13 R1/R2). Chat delivery never gates
  task acceptance; the Crier boundary is unchanged (M13 R3).
- **Inputs:** the gateway config envelope (CT-31) merged at provision and re-sync; the
  referenced token variable resolved on the bunker itself.
- **Outputs:** tick report delivery to `deliver: telegram:<chat>:<thread>` lanes under
  the M9 deliver law (M13 R4).
- **Consumers:** the operator's chat threads; the scheduler lane remains the
  settlement path.
- **Failure behavior:** a dead or missing token fails the gateway fast with a named
  error (M13 R6); provisioning reports `GATEWAY_TOKEN_REF_UNRESOLVED` and the lane runs
  scheduler-only — never a silent hang (M13 §5).
- **Pointers:** M13 (`docs/handbook/chapters/M13-chat-gateways.md`); contract `CT-31`
  (SPEC-DERIVED, Part IV); settings Part V, M13 section.

### 1.3.3 Execution — does the work

**10. BUNKER DAEMON**
- **Purpose:** the Bunker deployment/execution boundary itself — hosts agent
  containers, provides create/exec/cp, per-agent home.
- **Form/location:** runtime process on the Bunker host.
- **Caller/trigger:** provisioner and dispatcher calls.
- **Owned decisions and state:** container lifecycle and per-agent homes. Does
  not own credentials or config; authentication is only one part of its platform
  role (V2-ARR-08).
- **Inputs:** `CT-23` create/exec/cp driven by `scripts/bunker-provision.sh:504`
  (UNVERIFIED — the calls were measured across M1's batteries; the daemon's
  accept side has no in-repo `file:function` to cite, M1 §6).
- **Outputs:** executing agent containers.
- **Consumers:** provisioner, dispatcher.
- **Failure behavior:** not specified in the register — a named gap; hosting
  lifecycle, isolation, resources, storage/mounts, networking and identity are
  Bunker responsibilities covered per profile in §1.6 and Part V.
- **Pointers:** boundary peer — no module chapter; contract `CT-23`, M1-C2.

**11. NODE**
- **Purpose:** one project per node — repo clone, seeded prompts/skills, env,
  identity, bus worker (M2 §2).
- **Form/location:** runtime processes inside its Bunker (`scripts/project-node.sh`,
  `scripts/node-bus-worker.py`); the node never executes on the control host.
- **Caller/trigger:** the leased inbox message (`CT-03`).
- **Owned decisions and state:** the project working copy, node identity, bus
  worker loop. Does not decide what to work on.
- **Inputs:** `CT-03` (the dispatcher is the second consumer of the same
  contract, M2 §6/M11 §6); `CT-21` the installation token file.
- **Outputs:** `CT-04` the reply — shape `:1176-1192` (PARTIAL: transport works, and the
  CF-355 settlement mismatch is resolved — the scheduler's `dispatchReplyVerdict` at
  `dispatch_leg.go:742-776` reads boolean `ok` and validates `status`, so the node's
  `status:"failed"` with no `ok` at `node-bus-worker.py:1180` settles as a FAIL; the
  sender guarantee remains RED, M2 §6); `CT-09`
  DuckBrain records (MISSING — zero calls, CF-329, M2 §6); `CT-10` board row
  events (BROKEN — no in-repo producer, M4 §6); `CT-11` turns to the session
  store (boundary wire, M2 §6); `CT-12` the staged diff via the pre-commit hook
  pinned at `scripts/install-gitreins.sh:124` (hook enforcement unproven, M3 §6);
  `CT-19` inference through the proxy; `CT-22` agent registration. The normative
  actor/data shape is the authority/controller-issued `registration_id` and
  class-`crier` credential reference followed by node `register.v1` (outer
  `cf2a.v1`); implementation coverage is unverified because no in-repo producer
  was measured (CF-276, M1 §6).
- **Consumers:** crier (reply), harness, proxy, gitreins.
- **Failure behavior:** a dead worker returns its row to blocked rather than
  letting it vanish (Part 0); redelivery replays only a recorded result (M11 §3 S2).
- **Pointers:** M2 (`docs/handbook/chapters/M2-dispatch.md`); contracts above.

**12. TASK-ROUTER** — *FUTURE, NOT PART OF THE MVP*
- **Purpose:** today, which model answers a prompt (lane chains, caps, PAYG
  ordering); in the stated future design intent, harness selection.
- **Form/location:** runtime service outside the covered code.
- **Caller/trigger:** prompt routing (model/provider) now; a future harness
  selection point after Node and before Harness.
- **Owned decisions and state:** routing tables and caps. The two selection roles
  are kept separate and never equated. Does not carry work.
- **Inputs / outputs:** `CT-07` the model choice for a prompt, in-band
  (UNVERIFIED — neither side has an in-repo `file:function`, the wire was not
  measured, M12 §6).
- **Consumers:** the Hermes gateway.
- **Failure behavior:** the MVP bypasses this point entirely — Hermes is the fixed MVP harness.
- **Pointers:** boundary peer; contract `CT-07`; placement decision Part 0.

**13. HARNESS**
- **Purpose:** the coding loop inside the node — Hermes (fixed MVP harness) plus
  codex, claude-code, opencode, pi, dsh at pins (M5 §2).
- **Form/location:** installed toolchains and scripts (`scripts/harness/*`)
  inside the node; form: process per run, installed at pinned versions.
- **Caller/trigger:** worker/dispatcher invocation.
- **Owned decisions and state:** the edit-test loop within a brief. Does not
  write the board.
- **Inputs:** briefs and workspaces from the foreman/worker flow.
- **Outputs:** commits and evidence; `CT-17` the conformance battery's per-leg
  verdict (check, apply, smoke, vars, memory) is UNVERIFIED — not run this round
  because it needs a live node, and vars and memory had no executor (CF-328, M5 §6).
- **Consumers:** foreman verification, gitreins guard.
- **Failure behavior:** harness support is earned per leg by the conformance
  battery, never assumed.
- **Pointers:** M5 (`docs/handbook/chapters/M5-harness.md`); contract `CT-17`; pins Part V.

**14. DISPATCHER**
- **Purpose:** the target resident adapter launches foreman/worker processes in
  its own Bunker cgroup and persists replay/control state. The legacy central
  dispatcher calls bunker exec from the controller under a lifecycle principal;
  that is not a Bunker-resident process with host-admin credentials (M11 §2).
- **Form/location:** runtime process (`~/crier-fleet/dispatcher.py`) inside the Bunker.
- **Caller/trigger:** the same `CT-03` inbox crier serves; its per-dispatch token
  comes from the scope minter (M11 §3 S4).
- **Owned decisions and state:** the replay ledger and execution lifecycle. May
  not decide admission or what the work is (M11 §2).
- **Inputs:** inbox messages; scoped token.
- **Outputs:** completion reaching the scheduler through crier — it always sends
  `ok`, the field `dispatchReplyVerdict` reads (M11 §6, under `CT-06`).
- **Consumers:** scheduler settlement.
- **Failure behavior:** the ledger replays a recorded result instead of re-running
  a redelivery (`dispatcher.py:470-475`) only for a task whose result reached the
  ledger before the crash (M11 §3 S2); the deadline kill terminates run.sh's
  process group, not the harness's own group, so the kill-the-group guarantee is
  withdrawn (M11 §2).
- **Pointers:** M11 (`docs/handbook/chapters/M11-dispatcher.md`).

**15. PROVISIONER**
- **Purpose:** qualify the host against a disk floor, create the container, mint
  identity, seed prompts/skills/env, connect the bus (M1 §2) — the install side
  of credential and configuration delivery (V2-ARR-08).
- **Form/location:** scripts (processes run on demand) — `scripts/bunker-provision.sh`,
  `scripts/project-node.sh`, `scripts/node-create.sh`.
- **Caller/trigger:** operator destroy/rebuild directives (M1 §5); factory
  manager replacement placement under the target architecture (§1.8).
- **Owned decisions and state:** host qualification, container creation, seeding.
  Does not certify the result — the verifier does (M1 §12).
- **Inputs:** manifests, credentials and configuration to install (issuance
  authority stays with the issuer; the installer delivers, it does not authorize).
- **Outputs:** `CT-23` create/exec/cp against the agent container (UNVERIFIED,
  see BUNKER DAEMON); seeded workspaces; the hygiene reap removes orphan homes
  and keys after a 60-minute grace (M1 §5); the seed reapplies from the manifest
  and names drift per file (M1 §3).
- **Consumers:** node, verifier, bunker daemon.
- **Failure behavior:** qualification failures refuse the host; a failed seed names drift rather than silently proceeding.
- **Pointers:** M1 (`docs/handbook/chapters/M1-provisioning.md`); contracts `CT-23`, M1-C2.

**16. LANDER**
- **Purpose:** broker-mediated publication to the declared destination ref,
  with mode-specific commit/tree proof (§1.9.7, F5). The origin/main ancestry
  rule is the measured merge-only implementation (M3 §2).
- **Form/location:** script (`scripts/land-node-branch.sh`), run on the merged tree.
- **Caller/trigger:** operator or configured foreman integration policy — the
  envelope names branch and commit, it does not call the lander (M3 §2).
- **Owned decisions and state:** the landing act itself; ancestry proof.
- **Inputs / outputs:** candidate branch and commit in; published tree and proof out.
- **Consumers:** foreman verification, board evidence.
- **Failure behavior:** no register row; a failed landing leaves the branch unmerged and the row open.
- **Pointers:** M3 (`docs/handbook/chapters/M3-repository.md`).

### 1.3.4 Memory — remembers what happened

**17. BOARD**
- **Purpose:** the append-only record of work and its state; the fleet's plan (M4 §2).
- **Form/location:** data files with the `boardctl` CLI; the board lives in each
  project repo — including the copy **embedded in the project checkout inside
  each Bunker** — so a local working copy and the remote copy are distinct until
  a recorded refresh or publication reconciles them. Scheduler hooks own their
  admission/settlement read copies; the foreman owns claim/publication retries
  through the canonical broker CAS (§1.9.6).
- **Caller/trigger:** foreman writes, verifier reads, refresh hooks.
- **Owned decisions and state:** row state and audit events — foreman-owned (the
  scheduler's settlement record is a separate execution record, V2-FLW-02). Not a
  run log — rows are reused across attempts.
- **Inputs:** `CT-10` node row events (BROKEN — no producer, M4 §6); `CT-13` the
  verdict that closes a row (completion requires `--evidence-run-id`; the
  verdict-to-close path was not re-run, M4 §6); `CT-14` foreman writes
  (UNVERIFIED, M4 §6).
- **Outputs:** board state to every reader; `board_read` resolves the board from
  origin/main when the working copy drifts (M4 §3).
- **Consumers:** scheduler admission, foreman selection, humans.
- **Failure behavior:** `board_lock` ERROR verdict — lock state unknown: stop and
  diagnose, never write (M4 §3).
- **Pointers:** M4 (`docs/handbook/chapters/M4-board.md`); impl
  `.coding-hermes/board/tasks.jsonl`, `scripts/boardctl`.

**18. DUCKBRAIN**
- **Purpose:** namespaced durable project memory — run records, findings, recall.
- **Form/location:** service plus **local Git-backed namespace repositories on
  the machine**; installed in every Bunker and on the control host. A resolved
  decision requires a per-Bunker instance to expose the same logical project
  memory data/view as the controller using Part V's same-namespace shared-Git
  profile; local commit is the write acknowledgement, remote sync is separate. Losing
  the HTTP server does not imply losing local memory access — local queries and
  supported local persistence run against the same project namespace, with
  synchronization and shared-view freshness handled separately (V2-Q-04).
- **Caller/trigger:** foreman, workers (through the designated writer — each
  worker must HAVE an entry; the user has not required direct worker write
  access), scheduler namespace sync (every 5 m, M9 §5), recall queries.
- **Owned decisions and state:** namespace data and its Git history. Does not own
  the plan or the code.
- **Inputs:** `CT-09` node run records (MISSING — CF-329, M2 §6); `CT-15`
  foreman decisions and findings through the Bunker's own instance (UNVERIFIED
  boundary, M9 §6); worker, wave and round entries under the target memory
  contracts (V2-FLW-02).
- **Outputs:** recall by project, week and lane (Part II, F3); the shared logical view.
- **Consumers:** foreman, operator, scheduler sync.
- **Failure behavior:** service unavailability degrades to supported local
  operations with pending synchronization tracked — it never silently promotes
  remote unavailability to lost records (V2-FLW-05).
- **Pointers:** boundary peer; contracts `CT-09`, `CT-15`; memory settings Part V (target).

**19. SESSION STORE**
- **Purpose:** every model turn, its model, tokens and cost. Not the plan, not the product.
- **Form/location:** SQLite data (`~/.hermes/state.db`).
- **Caller/trigger:** gateway writes.
- **Owned decisions and state:** session ledger only.
- **Inputs:** `CT-11` node turns written via the gateway (UNVERIFIED — both ends
  are the Hermes runtime, out of scope, M2 §6).
- **Outputs:** session history; the scheduler's `--reap-sessions` closes stale
  sessions, dry-run without `--apply` (M9 §5).
- **Consumers:** cost and usage reporting.
- **Failure behavior:** reap is dry-run by default — no destructive surprise.
- **Pointers:** boundary peer.

### 1.3.5 Governance — decides whether to believe it

**20. COMMIT GATE (gitreins)**
- **Purpose:** pre-commit grading — secrets, lint, tests — and the verdict that
  lands work (M3 §2).
- **Form/location:** binary invoked as a git hook inside the node.
- **Caller/trigger:** every commit (`CT-12`).
- **Owned decisions and state:** the commit verdict. Does not decide what to build.
- **Inputs:** the staged diff; the hook side is pinned at
  `scripts/install-gitreins.sh:124` (`$VENV/bin/gitreins guard --quality-async`),
  but that git invokes the hook is unproven (M3 §6, M3 §11).
- **Outputs:** `CT-13` the verdict that closes a row (UNVERIFIED, see BOARD).
- **Consumers:** foreman closeout, board.
- **Failure behavior:** where the gate is absent the pre-commit hook exits 0 — a
  silent bypass that must be disclosed (M3 §10).
- **Pointers:** M3 (`docs/handbook/chapters/M3-repository.md`); contracts `CT-12`, `CT-13`.

**21. DOC GATE**
- **Purpose:** whether a document is citable — sections, locators, facts, earned
  VERIFIED. A structural gate, not a truth verifier; it cannot tell whether a
  sentence is true (M6 §2).
- **Form/location:** script (`scripts/master_doc_check.py`).
- **Caller/trigger:** handbook builds over the foreman's skeleton and seat fills (Part II, F4).
- **Owned decisions and state:** structural citation verdicts.
- **Inputs / outputs:** `CT-16` the module status word, printed at
  `scripts/master_doc_check.py:263` (`MASTER-DOC: PASS|FAIL`, exit 1 on FAIL) —
  downgraded from PROVEN: the handbook build reads no MASTER-DOC output, so the
  receiver half is uncited (M6 §6).
- **Consumers:** handbook build (nominally).
- **Failure behavior:** FAIL exits 1.
- **Pointers:** M6 (`docs/handbook/chapters/M6-documentation.md`); contract `CT-16`.

**22. CONFORMANCE BATTERY**
- **Purpose:** whether a harness is supported, measured per leg on a real node (M5 §2).
- **Form/location:** script (`tests/harness-conformance.sh`).
- **Caller/trigger:** harness changes and pin bumps.
- **Owned decisions and state:** per-leg support verdicts. Does not install anything by itself.
- **Inputs / outputs:** `CT-17` the per-leg verdict into the harness record
  (UNVERIFIED — see HARNESS).
- **Consumers:** harness records, pins.
- **Failure behavior:** a failed leg removes the harness leg's support claim.
- **Pointers:** M5; contract `CT-17`.

**23. NODE VERIFIER**
- **Purpose:** the certification ladder — agent, gateway, auth, artifact, tree,
  seed — with VERIFIED earned per leg (M1 §11).
- **Form/location:** script (`scripts/verify-node.sh`).
- **Caller/trigger:** provisioning and verification runs; a procedure over the
  node, not a standing wire.
- **Owned decisions and state:** node certification state.
- **Inputs / outputs:** the node under test in; per-leg verdicts out. An
  unreachable port is UNVERIFIED (exit 3), not FAIL (M1 §10, CF-224).
- **Consumers:** provisioner, operator.
- **Failure behavior:** UNVERIFIED is distinct from FAIL — absence of evidence is not evidence of failure.
- **Pointers:** M1; contract M1-C2 context.

**24. SAFETY**
- **Purpose:** reap build caches and expired job dirs; refuse a gitleaks claim
  without its `--log-opts` scope (M8 §2).
- **Form/location:** scripts (`scripts/reclaim_disk.py`, `scripts/check_scan_scope.py`).
- **Caller/trigger:** periodic capacity maintenance (F6).
- **Owned decisions and state:** reclaim eligibility by TTL and scope.
- **Inputs:** filesystem state, scan-scope claims.
- **Outputs:** reclaimed space and retained/refused reasons. The target requires
  retention-index hold/tombstone CAS (§1.9.8); M8 §2's age-only deletion of cited
  evidence is a prohibited legacy deviation. Protected paths remain refused.
- **Consumers:** hosts, operators.
- **Failure behavior:** refusal is the safe direction; over-deletion is bounded by protected paths.
- **Pointers:** M8 (`docs/handbook/chapters/M8-safety.md`).

**25. DOC PANEL**
- **Purpose:** three seats grading a module independently; splits are reported,
  never voted away (M6 §3 S4).
- **Form/location:** scripts (`scripts/panel_loop.py`, `scripts/master_doc_panel.py`).
- **Caller/trigger:** module review cycles.
- **Owned decisions and state:** independent seat verdicts.
- **Inputs / outputs:** drafts in, findings out. A STOP exit is process success,
  not document acceptance (M6 §5).
- **Consumers:** documentation flow (F4).
- **Failure behavior:** a split seat is an outcome, not an error.
- **Pointers:** M6.

**26. SPINE GATE**
- **Purpose:** cross-chapter consistency — canonical CT ids cited,
  producer/consumer and state agreement, dangling references, count claims (M6 §3 S9).
- **Form/location:** script (`scripts/handbook_spine.py`).
- **Caller/trigger:** handbook builds over the chapter set.
- **Owned decisions and state:** consistency findings. It checks locator
  presence, not that the cited line exists (M6 §3 S9).
- **Inputs / outputs:** the book set in; findings out.
- **Consumers:** handbook delivery (F4).
- **Failure behavior:** findings fail the spine run.
- **Pointers:** M6.

**28. DIRECTIVE GUARD**
- **Purpose:** screen inbound work before Crier custody/launch; not the GitReins commit gate.
- **Form/location:** Crier middleware on the controller transport boundary.
- **Caller/inputs:** every CT-02 directive, authenticated sender and pinned policy digest.
- **Owned state:** policy generation, redacted classification receipt and quarantine reference.
- **Required behavior:** reserved-key/pattern validation precedes classification. Deny,
  timeout, malformed response or classifier outage returns `503 GUARD_UNAVAILABLE`
  or `403 GUARD_BLOCKED`; no custody acknowledgement or launch occurs. Only a
  valid allow verdict for the exact payload digest passes. Retries keep request ID.
- **Configuration:** administrators may change classifier pin/timeout (default 10 s),
  never enable fail-open for production. Unknown policy refuses startup. Offline
  qualification may simulate allow/deny, but cannot dispatch real work.
- **Consumers/proof:** Crier and scheduler receive typed refusal; Crier owns
  guard verdict/latency/outage counters. Replaying a denied digest cannot bypass
  quarantine. M10 §10's fail-open behavior is legacy deviation. [CT-02/03; F9]

**Boundary peers added by the target profile.** The authority owns authenticated
principals, revocations and owner epochs (§1.9.3), outside the controller failure
domain. The controller mutation broker owns fenced Git/board/memory publication
and dispatch capability checks, not task choice. GitHub and GitLab are distinct
external forge peers behind their own native issuers (§1.9.7); an external
inference provider receives only proxy-mediated traffic (CT-20). The model carries
these peers explicitly, with no claim of a measured adapter installation.

### 1.3.6 Evidence — what a human reads

**27. HANDBOOK**
- **Purpose:** the readable system description plus its own deficiency register.
- **Form/location:** build scripts (`scripts/gen_nasa_handbook.py`,
  `scripts/build_book.py`) over the markdown source; rendered PDF.
- **Caller/trigger:** documentation flow (F4) and delivery acceptance (F15/F16 era flows).
- **Owned decisions and state:** the approved target is the authority for
  normative requirements; this book records implementation coverage and
  deviations against it — the source snapshot is evidence, not the requirement.
- **Inputs:** `CT-16` the module status word (UNVERIFIED, see DOC GATE); chapters, model, registers.
- **Outputs:** `CT-18` the approval artifact to the operator (UNVERIFIED — the
  legacy renderer hardcodes the `master` subdirectory of `docs` and does not select the M*.md
  chapters, M6 §6).
- **Consumers:** the operator; reviewers.
- **Failure behavior:** build and check gates fail the delivery rather than ship a silent defect.
- **Pointers:** M6; contracts `CT-16`, `CT-18`.

## 1.4 Authority and interfaces

**Table 1.A — who decides what.** Every arrow has a stable contract id and a
human-readable meaning; complete versioned schemas live in Part IV.

| Decision area | Authority | Interface / contract | State |
|---|---|---|---|
| Board eligibility and claims | The foreman, against the refreshed board, via boardctl | `CT-14` | UNVERIFIED |
| Repository publication | Landing policy — lander ancestry proof (M3 §2), foreman integration per configured policy | M3 §2 / `CT-14` evidence | UNVERIFIED |
| Passing verdicts | Commit gate (gitreins) plus a separate independent acceptance judgment — never the foreman alone | `CT-12`, `CT-13` | UNVERIFIED |
| Memory writes and shared visibility | The designated supported writer persists worker-correlated entries through the per-Bunker DuckBrain; each worker must have an entry, direct worker credentials are not required | `CT-09`, `CT-15` | MISSING / UNVERIFIED |
| Scheduler settlement | The scheduler reads the correlated reply (`dispatchReplyVerdict`) | `CT-04`, `CT-06` | PARTIAL / PROVEN |
| Lane admission and round issuance | The scheduler | `CT-01`, `CT-02` | UNVERIFIED / PROVEN |
| Credentials (issuance) | Native issuers at their own boundaries — GitHub App (M7); GitLab equivalent via its own adapter; install scripts deliver, they do not authorize | `CT-21`, M7-C1 | UNVERIFIED |
| Effective configuration | The factory manager — desired vs observed vs effective readback; the configuration file is the desired-state authority, edited by the user or an authorized agent; Boardctl carries project work, never configuration authority | CT-24–CT-30; §1.9 (Part IV) | TARGET-UNIMPLEMENTED |
| Replacement placement and rebalance | The factory manager, within the declared eligible host pool; task choice stays with the foreman, lane admission with the scheduler, delivery with Crier, per-host execution with Bunker | target — V2-ARCH-01 | TARGET-UNIMPLEMENTED |

Duplicate-ownership notes: the node worker and the dispatcher are the two
consumers of the same `CT-03` inbox (M2 §6, M11 §6); a missing call in one
script never proves the whole factory lacks the capability — each wire's
producer and consumer are named in Part IV, and absence there is marked, not
inferred.

**Table 1.B — provider/identity responsibility matrix.** GitHub and GitLab are
both explicit; further providers are identified by name when required, never
inferred, and GitHub App semantics are never assumed to apply to GitLab
(V2-ARR-06). Installation/provisioning scripts are the credential and
configuration delivery actors: issuers keep issuance/scoping authority, installers
place references and material in required runtime locations.

| Identity | Issuer | Recipient and execution location | Scope | Secret reference and delivery | Renewal / revocation | Effective readback | Config owner |
|---|---|---|---|---|---|---|---|
| GitHub App installation token | GitHub App (M7 §5) | Controller broker custody, mode 0600 | Exact allowed repository and operations | Protected reference delivery; no native write token at node | Provider expiry/rotation/revoke, scoped denial probe | Allowed/denied repository operation, fingerprint/scope/expiry (§1.9.7) | M7 + §1.9.7 |
| GitLab project access token (target) | Enrolled project-token issuer (§1.9.7) | Controller broker only | Exact project; Developer/write_repository | Protected secret reference, 0600 file | At most one day; rotate, revoke and denial-probe (§1.9.7) | Project identity/scope/expiry and allowed/denied Git operations | Part V + §1.9.7 |
| Per-dispatch capability (target) | Authority/broker; legacy scope minter is coverage only | Bunker runtime file | Exact attempt/repository/operations/fence | 0600 reference delivery; no forge write secret | Online revocation at end/crash; maximum 300 s (§1.9.7) | Independent old-token denial through broker | §1.9.7 / F12 |
| Node bearer token | Control-host provisioning | Node token file | Inference proxy admission only | File at provision time; fail-closed check (M12 §6) | Reprovision; no in-place widening | 401 without a token (measured) | M12 settings |
| Crier agent identity | Registration exchange (`POST /agents`, M1-C1) | Node/foreman agent, inside its Bunker | Send/receive for one agent | Per-agent signature material from provisioning | Deregistration; registry check before reap (M1 §10) | Registration half not established (M1 §6) | Crier/Part V |
| DuckBrain project authorization | Namespace provisioning (F2) | Per-Bunker DuckBrain instance | One project namespace | Namespace credential at install; same logical view as controller (resolved decision 2) | Re-issuance on rebuild | Identity + namespace readback (F2) | Part V (target) |
| Bunker platform authentication | Bunker's own identity/role system | Controller and agent principals at the Bunker boundary | Agent lifecycle RPCs granted; operator management/system configuration denied (V2-FLW-07); `agent:self` restricted to its own Agent service and does not itself grant Bunkerd exec | Delivered by install/provisioning path | Revoke/reissue on compromise; revoked state preserved across restore (F15) | Role/gate mapping per operation; missing finer resource-scope enforcement is named, not assumed | Bunker profile config |
| Upstream inference key | Model provider | Inference proxy, control host | All provider spend | Control-host key file; nodes never see it (M12 §2) | Provider lifecycle | Startup fail-closed check (M12 §11) | M12 settings |

## 1.5 Operating limits, readiness and verification

**Table 1.C — important supported parameters.** Values marked *target* are
specification requirements whose defaults and enforcement are defined in Part V,
not existing settings.

| Parameter | Value / unit | Meaning | Pointer |
|---|---|---|---|
| Total-worker budget per round | workers, configurable (*target*) | The cap on total workers across **all waves** of one foreman round; never replenished at a wave boundary; a cap, not a quota — no unnecessary workers to exhaust it | V2-ARR-07; Part V (target) |
| Per-wave concurrent workers | workers, distinct ceiling | A runtime/platform concurrency ceiling defined separately from the round budget; **no separate fixed wave-count cap exists** — the user decision requires none | V2-ARR-07; V2-SET-06 |
| Retry/resume accounting | policy (*target*) | How failed starts, retries and resumes count against the round budget, so a crashed round cannot silently regain its allowance | V2-ARR-07; Part V (target) |
| Crier lease | 30 s | Inbox lease before redelivery | `CT-03` (PROVEN) |
| Proxy upstream timeout | 300 s | Forwarded inference deadline | M12-C2 |
| Safety reclaim TTL | 24 h | Age gate for cache/job reaping | M8 §3 S1 |
| Hygiene reap grace | 60 min | Orphan home/key grace | M1 §5 |
| DuckBrain namespace sync | 5 min | Scheduler namespace sync cadence | M9 §5 |
| NOOP-PACING | doubling to 8× the floor | No-artifact lane spacing | M9 §3 |
| Board store (measured) | 357 rows / 520 events | Round-13 measurement snapshot | M4 §6 |

**Readiness vocabulary.** These six words are used exactly as defined here
throughout the book:

| State | Meaning |
|---|---|
| **ready** | Observed effective state passes the readiness check for its scope — host/runtime liveness alone is never project readiness; readiness is verified with the actual authenticated, authorized operation or application behavior |
| **unavailable** | A dependency is absent or failing; work that requires it is deferred, and the absence is visible, not silent |
| **deferred** | Waiting on a named unblock trigger — an unmet dependency, capacity, admission pacing — with the trigger recorded |
| **failed** | Attempted and produced a typed failure; the attempt, correlation and evidence are retained |
| **unverified** | Built, transported or claimed, but no independent verification evidence exists; unverified is never promoted to complete by a tool's status word |
| **complete** | Closed with evidence at the right scope — task: board update + publication proof + verdict; wave: foreman entry; round: summary entry + settled return; project: accepted outcome against its criteria. One task, a quiet board, green formatting or successful transport never implies project completion |

**Operator / setup-agent verification checklist.** Before declaring a deployment
usable, verify each item against live state, not configuration intent:

1. The **deployment profile** in use matches the declared profile and its
   prerequisites (§1.6), with effective readback of the installed configuration.
2. **Credential scope**: each installed credential proves its permitted
   operations and its denied out-of-scope operations, without exposing values.
3. **Repository and board freshness**: the working board and the remote copy
   agree after a recorded refresh; drift is named, not assumed away.
4. **Shared-memory readback**: a record written through the Bunker's DuckBrain is
   readable through the controller's logical view (and pending-synchronization
   state is visible when the HTTP path is down).
5. **Launch/return correlation**: a dispatched round's run id and correlation id
   appear on the return leg and in the scheduler's settlement record.
6. **Durable result visibility**: task, wave and round results are visible from
   board, memory and scheduler records — local persistence, Git commit and
   remote synchronization reported as distinct states.
7. **Wave-budget readback** (next paragraph): the round's allowance and remaining
   amount are observable before, during and after the round.

**Wave-budget readback — a separate operational concept.** The round-wide
total-worker allowance and its **remaining amount** must be observable as a
first-class operational quantity: configured value, consumed amount (including
retry/resume accounting per declared policy) and remaining amount, readable at
any point in the round and reported in the round's return. This readback is
distinct from the per-wave parallel-worker capacity, which is a runtime ceiling,
and from any platform concurrency limit; no separate fixed wave-count cap is
required by the user decision (V2-ARR-07). Required progress, worker-budget and
stop-reason metrics are owned and served by their owning modules (F7, F14).

## 1.6 Deployment and topology profiles

All four topologies below are required target profiles (V2-ARCH-02), not measured
support claims. Profile qualification requires the exact release lock and F2
readback; an unqualified combination returns `PROFILE_UNSUPPORTED`. The control
plane is one manager writer plus scheduler, durable Crier, controller DuckBrain,
proxy and broker. The independent authority is outside that failure domain.
A project execution boundary holds the resident adapter, foreman, Hermes workers,
GitReins and local DuckBrain/session store. Bunkerd is a host service, not a
privileged socket exposed to a worker. [CT-23–CT-29]

| Profile | Installation and supervision | Durable volumes and execution composition |
|---|---|---|
| `kubernetes` | Operator-provided namespace and scoped service account; manager reconciles Deployments/StatefulSets through the Kubernetes adapter; non-root UID, read-only rootfs, dropped capabilities, no host network or Docker socket | one ReadWriteOnce PVC per stateful service and per project; manager replicas=1; image-backed Bunker only, with explicit state PVCs; pod restart never activates a binding |
| `compose` | Operator-provided rootless engine and Compose-v2 CLI; manager applies a pinned Compose bundle; restart policy unless-stopped; no privileged containers or host socket in project containers | named local volumes per stateful service/project; persistent-container or image-backed mode with the same explicit data volumes |
| `homelab-vpn` | Standalone user services on pre-enrolled VPN hosts; DNS names from the enrolled VPN identity resolve endpoints; changed address re-probes and creates a binding generation | standalone persistence rules; VPN is transport, not authorization; no assumption that VPN reachability proves forge/memory connectivity |
| `standalone` | User-space pinned binaries and rootless Bunkerd under a pre-enabled persistent user supervisor; restart-on-failure with 5-second delay | local POSIX data directories; persistent-container or image-backed mode; no ephemeral data root |

All profiles use Linux with user namespaces, cgroup-v2 process containment,
fsync-capable local ext4/XFS storage and a supported TLS stack. These are tested
capabilities, not permission to install root packages. Missing host prerequisites
are `HOST_PREREQUISITE_MISSING`; the installer never invokes sudo/apt or enables
privileged pods. Session/evidence/namespace/repository/journal data survive runtime
replacement; caches are separate disposable volumes. Manager state resides at
§1.9.2's root, project state at `$HOME/.local/state/code-factory/projects/<id>`;
Kubernetes/Compose mount these logical roots at `/state/<service-or-project>`.
Shared manager filesystems and two replicas writing one namespace checkout are
rejected. Memory exchange uses separate Git clones, not a shared mutable worktree.

Each service has a distinct certificate identity and HTTPS endpoint named
`authority`, `manager`, `crier`, `scheduler`, `memory`, `proxy`, or `bunker-<host>`
in `deployment.endpoints`. Defaults are manager 8443, authority 8444, Crier 8445,
scheduler 8446, memory 8447, proxy 8448, Bunkerd 8449; all bind loopback/private
interfaces only, with explicit endpoint ports required when not default.
Kubernetes Service DNS and Compose service DNS map those names; standalone/VPN
use operator-declared DNS. HTTP upstreams must sit behind the profile's TLS adapter
and remain loopback-only. No credential crosses plaintext. Certificate rotation
uses F12 and §1.9.3; expired identity disables readiness. Project workloads receive
only their own scoped capabilities; host lifecycle permission stays controller-side.
The inference upstream is an explicitly configured external provider, not the
control-host Hermes session endpoint. [CT-19–CT-23; F2/F12]

**DECISION SLOT A-RELEASE:** the owner selects a tested release lock with exact
OS/runtime/Kubernetes/Compose/Bunkerd/Hermes/Crier/DuckBrain/adapter artifact pins
and digests, or authorizes a qualification-only installation. Default is no
unmeasured release lock and production admission refused. Qualification mode
cannot dispatch project work. This specification supplies topology and protocol
requirements, not invented upstream version measurements. The lock includes
platform architecture, minimum host capabilities, TLS adapter pin, image digest,
volume layout and the §1.9.8 compatibility receipt. No `latest` or floating tag is
accepted. Public-cloud adapters remain lower priority. Terminal Jail is disabled
by default; enabling it requires the guarded-path probe and no fallback.

F2 installs buses before workspaces, verifies restart durability with a sentinel
per declared volume and an authenticated operation per endpoint, then performs
§1.9.4 activation. A supervisor restart starts unready, replays durable state and
re-probes; container-running/pod-ready alone never authorizes work. F13 changes
pins; F8 replaces owners. Profile and execution-mode changes create a new desired
generation and replacement, not an in-place reinterpretation of stored state.

## 1.7 The management service and its contracts

The factory manager's interfaces are specified before its implementation
(V2-ARCH-03):

- **A versioned management HTTP surface, published as OpenAPI**, covering:
  desired/observed state read and update, configuration validation, deployment/profile
  selection, host/Bunker/project inventory, provisioning and reconciliation
  operations, identity/access bindings, Crier/scheduler registration state,
  operation progress/status, typed errors, retries/idempotency, cancellation, and
  result/readback. Long-running operations are represented explicitly — request
  acceptance is never conflated with readiness.
- **Utility/adapter CLI or library contracts** with exact inputs/configuration,
  outputs/status/exit semantics, side effects, permissions and retry behavior.
  Upstream Bunker/Crier APIs and protocol definitions are reused under adapters;
  the design does not require every private script to become a separate HTTP
  service, and agents are never required to manually sequence all tools.
- **One source of truth for schemas**: management API schemas, configuration
  schemas, the state model, flow diagrams and conformance examples are kept
  consistent and versioned together.

The implementation language/HTTP framework remain open; wire types, persistence,
authentication, idempotency and concurrency are fixed in §1.9. CT-24–CT-30 already
exist in Part IV. TARGET-UNIMPLEMENTED means missing implementation evidence, not
permission to select incompatible schemas.

## 1.8 Host-loss replacement

When a host or Bunker deployment fails, orchestration recovers the intended
project runtime on an available eligible node (V2-ARCH-01). The target sequence:

1. **Detect and classify** the failure; persist a recovery incident with affected
   scope, last durable checkpoint and current observation quality (F8).
2. **Fence the old host.** A partitioned old host may still be running —
   unreachability does not prove termination, and replay is not always safe.
   Explicit active-owner/lease/fencing semantics prevent unsafe duplicate
   ownership before any replacement work starts; existing runtime/process state
   is inspected where reachable.
3. **Select an eligible replacement** from the project's declared host pool using
   current health and capacity; reserve the allocation and persist a resumable
   provisioning operation. Kubernetes may restore a pod on its own; that does not
   restore all application-level state or bindings, so the manager performs the
   remaining steps on orchestrated hosts too.
4. **Bootstrap the host/runtime** through the supported provision/install tools:
   prepare the project workspace, repository and **embedded board**, the local
   DuckBrain namespace/data, harness/configuration/credentials and required
   artifacts — restoring or cloning project state per the declared policy (F2).
5. **Verify effective capabilities and readiness** — repository access,
   application readiness, memory paths, runtime permissions, required service
   connectivity — with the failed operation itself where possible.
6. **Update bindings consistently**: Crier registration/routing and scheduler
   target/availability knowledge are reconciled so a later foreman round has a
   usable destination; only verified readiness enables admission.
7. **Resume work** and retain recovery evidence; reconcile late or duplicate
   results from the fenced host under the fencing decision.
8. **Expose shortfalls.** If the declared allocation cannot be satisfied — the
   manager cannot place all desired Bunkers on eligible surviving capacity — it
   preserves the desired request and reports the exact unsatisfied requirements
   and affected scope, with events/metrics under configured policy; it never
   silently changes desired state (V2-SET-08).

Steps carry resumable state, retries/backoff and idempotency; partial-update
recovery and versioned status/events are required, and both controller views
(desired and observed) are verified before the incident closes.

## 1.9 Normative management and distributed-state profile

This section resolves P5-A-01/02/04/05/07–11/14/15/18/19/21–24/33 for
`CF2A-01/P5-A`. It refines CT-01–CT-30 and Part V without claiming installed
support. The requirements below take precedence over the legacy coverage notes
in §1.3. References identify contracts, not proof that their implementations exist.

### 1.9.1 One wire and configuration authority

The canonical transport is Part IV §IV.1's `cf2a.v1` outer envelope. Its exact keys
are `schema_version` (literal `cf2a.v1`), `message_type` (route verb below),
`request_id`, `corr_id`, `sender` (authenticated principal ID), `created_at`
(RFC3339 UTC), and `body`. Body versions are independent: manager bodies use
`factory.v1`; round bodies use `round-admission.v1` and `round-report.v1`.
Every body includes `schema_version`. Unknown keys are refused except inside
`extensions`, an optional JSON object; null is permitted only where stated.
IDs, timestamps and SHA-256 digests use Part IV's lexical rules. JSON is UTF-8,
rejects duplicate keys and non-finite numbers, and uses RFC 8785 canonicalization
for digests. Native Git object IDs carry `{algorithm: sha1|sha256, value: hex}`;
they are not mislabeled SHA-256 content digests.

Part V's whole-document configuration and routes are canonical, not the older
`manager.v1` project-write routes. There is one integer `generation`, initially
zero (no accepted configuration); creation compares zero and writes generation
one. Every later accepted change writes the next integer. Global/project
revision tuples and `desired_generation` are not additional wire fields:
CT-26's desired-generation concept is this same `generation`. A project editor
submits the complete document with only its authorized project changed; the
manager compares all other fields to the current document and refuses cross-scope
changes. A concurrent file/API edit loses the same CAS, never silently merges.

The declared JSON configuration is authoritative intent, but only an accepted
immutable edition is executable. File editing writes a proposal, not the active
edition: the authenticated importer submits the exact bytes through the same
PUT/CAS path. The manager journals the canonical edition, operation and receipt
in one transaction, then materializes `config/generations/<generation>.json` and
atomically renames the active pointer with directory fsync. A crash between these
writes repairs the projection from the journal before serving reads. Manual edits
to a committed edition are `CONFIG_TAMPERED`; they never become a generation.
The manager never overwrites a user's rejected proposal or changes project intent.
An accepted global change marks affected bindings unready, wakes reconciliation,
and pauses new admission; unchanged effective project digests retain readiness.
Running rounds keep their pinned generation unless access is revoked, in which
case F8 control fences them. Revalidation failure remains degraded with a named
editor action; no silent project resubmission occurs. [CT-24–CT-28; Part V §V.0]

**HTTP grammar.** TLS with mutual authentication is mandatory (§1.9.3).
`Accept: application/json` and `X-Request-Id` are required on all requests;
mutations additionally require `Content-Type: application/json` and
`Idempotency-Key` (an ID). These match envelope `request_id` and body
`idempotency_key`; mismatch is `422 INVALID_FIELD`. GET has no body;
`X-Correlation-Id` is required and is echoed. The body of every mutation also
contains `idempotency_key`. No secret values occur in requests or responses.
Mutation deduplication key is `(principal, scope, route-verb, idempotency_key)`;
request digest is compared data, not part of the key. Same key/digest returns the
original status/body; changed digest is `409 IDEMPOTENCY_KEY_REUSED`. The manager
creates operation_id at accepted request commit, never asks a client to invent
an operation before reconcile. Request deadline is 30 seconds; a timeout requires
same-key retry or operation readback, not a fresh mutation.

| Route / message_type | Body fields beyond common version/key | Result data / HTTP status |
|---|---|---|
| `GET /v1/config` / `config.read` | none | `200 State`; no edition: `404 CONFIG_UNAVAILABLE` |
| `PUT /v1/config` / `config.update` | `operation_id: ID or null`, `expected_generation: integer >=0`, `scope: factory-control / project:<ID>`, `project_id: ID or null`, `node_id: ID or null`, `desired: factory.v1 document` | `202 Accepted` `{operation_id,generation,scope,desired_digest}`; CAS miss: `409 GENERATION_CONFLICT` |
| `POST /v1/validate` / `config.validate` | `desired: document` | `200 {valid: true, desired_digest}`; invalid: `422` |
| `POST /v1/reconcile` / `reconcile` | `generation: integer >=1`, `project_id: ID or null` (null means whole Factory) | `202 Accepted`; stale: `409 GENERATION_NOT_CURRENT` |
| `GET /v1/projects/{id}/state` / `project.read` | none | `200 State` restricted to project; absent: `404 PROJECT_UNKNOWN` |
| `GET /v1/operations/{id}` / `operation.read` | none | `200 Operation`; absent: `404 OPERATION_UNKNOWN` |
| `POST /v1/operations/{id}/cancel` / `operation.cancel` | `expected_state_version: integer >=1` | `202 Operation`; irreversible/race: `409 NOT_CANCELLABLE` or `STATE_CONFLICT` |
| `GET /v1/readiness/{project_id}` / `readiness.read` | none | `200 Readiness` only when ready, otherwise `503 NOT_READY` with Readiness in data |
| `GET /v1/inventory` / `inventory.read` | `kind=hosts / bunkers / projects`, optional `cursor`, `limit` 1..1000, default 100 | `200 {items: Observation[], next_cursor: ID or null}` |
| `GET /v1/events` / `events.read` | optional cursor/limit as above | `200 {items: event.v1[], next_cursor: ID or null}`; expired cursor: `410 CURSOR_EXPIRED` |
| `GET /v1/metrics` / `metrics.read` | none | `200 {samples: Part V §V.0.3 samples[], observed_at}` |
| `PUT /v1/rounds/{id}/progress` / `round.progress` | `sample: Progress` (§1.9.9) | `200 {accepted_seq: integer}` |
| `GET /v1/rounds/{id}/progress` / `round.read` | none | `200 ProgressView`; absent: `404 ROUND_UNKNOWN` |
| `POST /v1/rounds/{id}/control` / `round.control` | F8 control fields | `202 ControlReceipt`; stale fence: `409 STALE_OWNER` |

The `config.update` body is the one machine-readable schema shared by Part I, Part V,
M12 and CT-24. It has exactly `schema_version: "factory.v1"`, `operation_id`, `idempotency_key`,
`expected_generation`, `scope`, `project_id`, `node_id` and `desired`.
`scope` is explicitly `factory-control` or `project:<ID>`; `project_id` is the named ID
for project scope and null for global scope; `node_id` is null on configuration update
and exists only on the separate node-token administration operation. `operation_id` is
returned, not required: the manager allocates it at accepted commit, and the request may
carry it only as a retry hint, null on the first attempt or the previously returned value
on a retry of that same operation. It is excluded from `request_digest` as a declared
`excluded_derived` member, so an otherwise byte-identical retry with the returned ID
normalizes to the same digest and deduplicates to the same receipt. A supplied ID that
is not bound to that idempotency key is `422 INVALID_FIELD`; it never creates a second
effect or generation. A lost response is therefore recovered by the same key/digest or
by reading the accepted generation.

Every response is the outer envelope with original request/correlation IDs and
manager sender. Its body is `{schema_version: factory.v1, status: ok|accepted|error,
data: typed object or null, error: Error or null}`. `Error` is exactly
`{code: uppercase ASCII ID, message: redacted string, retryable: boolean,
field: JSON-pointer or null, current_generation: integer or null}`. Success has
null error; failure has non-null error. Authentication failures are `401`, role
failures `403`, malformed JSON `400`, unknown version/field `422`, conflicts `409`,
unavailable durability/authority `503`; unknown routes/methods return `404`/`405`.
`503` returns `Retry-After: 5`; clients retry the same identity, not a new effect.

| Type | Exact required members |
|---|---|
| Accepted | `operation_id: ID`, `generation: integer`, `status: accepted`, `scope: factory-control / project:<ID>`, `desired_digest: SHA` |
| State | `desired: document`, `observed: Observation[]`, `effective: document or null`, `generation: integer`, `status: operation-state`, `operation_id: ID or null` |
| Observation | `scope: ID`, `adapter_id: ID`, `observation_id: ID`, `observed_at: timestamp`, `values: resource object from capability schema`, `quality: fresh / stale / partial / unavailable`, `effective_digest: digest or null` |
| Operation | `operation_id`, `generation`, `project_id: ID or null`, `state`, `state_version: integer`, `plan_digest: digest or null`, `steps: StepResult[]`, `irreversible_started: boolean`, `error: Error or null` |
| Readiness | `project_id`, `profile`, `generation`, `binding_generation: integer`, `owner_fence: Fence`, `ready: boolean`, `probes: Probe[]` |
| Probe | `name: repository / board / memory / runtime / crier / scheduler / application`, `passed: boolean`, `observed_at`, `evidence_ref: digest`, `error: Error or null` |

Optional pagination cursors name a durable sequence and immutable query scope;
responses contain no cross-project entries. Empty lists remain lists. The public
OpenAPI artifact must encode these exact types and the Part V configuration
schema; its digest is pinned in the release manifest. Unknown nested adapter
objects are rejected unless the capability schema names them (§1.9.5).
Legacy project PUT and operation-ID reconcile routes return `410 ROUTE_RETIRED`
with the canonical route, and do not mutate. [CT-24–CT-30; Part IV §IV.1]

### 1.9.2 Durable records and acknowledgement

The reference profile has one manager writer on a local POSIX filesystem under
`$HOME/.local/state/code-factory/manager`; NFS/shared-volume multiwriter is refused.
Configuration and append-log records are Git-backed JSONL, not a live database.
A lifetime exclusive `flock` prevents a second local writer; the independent
fencing authority (§1.9.3) prevents a second host from becoming a writer. Readers
consume immutable snapshots at a committed sequence; transaction processing is
serializable. The manager serves no writes before replay and index validation.

Each transaction is one newline-terminated JSON object:
`{store_version: 1, seq: positive integer, tx_id: ID, previous_hash: digest,
changes: [{table, key, expected_version, version, value}], receipt: object or null,
hash: digest}`. The hash covers canonical bytes excluding `hash`; genesis uses
64 zeroes as previous_hash. Row versions increment by one; expected version zero
means create-only. Keys encode arrays of IDs, not delimiter concatenations.
The writer validates every CAS/constraint against the preceding committed state,
appends a complete transaction and newline, calls fsync on the file (and parent
on creation), and only then acknowledges or sends an outbox message. In-memory
indexes update as a unit after fsync; no observer sees half a transaction.

| Table / unique key | Persisted value, in addition to row version |
|---|---|
| config / generation | immutable canonical document and digest, principal, parent generation |
| current / singleton | accepted generation, store version, controller fence, active snapshot seq |
| operation / operation_id | Operation, request digest, plan, step intents, retry_at, cancel decision |
| dedupe / principal,scope,verb,idempotency_key | request digest, operation id, original HTTP status/body |
| observation / observation_id | Observation; scope/time index |
| reservation / reservation_id | host, project, operation, integer resource vector, expiry, state |
| binding / project_id | prepared generations, participant receipts, active generation, fence |
| incident / incident_id | scope, error, checkpoint, recovery operation, evidence digests |
| outbox / event_id,destination | payload digest, attempts, ack, next retry, terminal state |
| retention / resource_id | inode/object identity, state, holds, pending-sync, backup receipt |
| progress / round_id | greatest durable seq, Progress, received_at, fenced late samples |
| execution-control / control_id | round, action, control_version, state, checkpoint and error |
| backup / backup_id | policy digest, barrier participants, source checkpoints, manifest and state |

Uniqueness covers generation, transaction/event/observation IDs and the compound
keys above. Secondary indexes (operation state/retry time, reservation host/state,
incident scope, outbox next retry) are rebuildable, never independent authorities.
Request admission atomically commits config CAS when applicable, operation,
dedupe receipt and event outbox. Every operation transition commits its state,
step intent/result and corresponding event in one transaction. Capacity decisions
commit reservation and operation together. Binding activation commits active
pointer and activation event together. No external call runs inside a locked
transaction; its durable intent precedes it and readback resolves unknown outcomes.

**Cross-store crash procedure (III.M9.S3 / F8; P5G-02).** This manager
transaction format is not the scheduler's database format. M9 §17 specifies
the scheduler's SQLite WAL/synchronous FULL round, capacity, result, projection,
event and outbox records and the resident supervisor's fsynced worker ledger. The
scheduler owns admission and settlement; the foreman selects and requests workers,
while the resident supervisor owns the authoritative worker reservation, native
launch journal and result; Crier owns custody; the broker owns protected effect
mediation. Their transactions are local to each authority, not one distributed
transaction. Part IV §IV.1/IV.2 fixes the `cf2a.v1` wire and the
`round-admission.v1`, `worker-result.v1` and `round-report.v1` bodies.

For a reproducible interruption check, evaluate these rows independently, using
the identities and recovery scans in M9 §17 and the terminal mapping in §1.9.10:

| Last durable fact / interruption | Required recovery outcome |
|---|---|
| Admission committed; acknowledgement lost | Replay the original receipt or delivery identity; custody is not execution success. |
| Worker reservation, attempt intent and launch outbox committed; start uncertain | Query the original `launch_id`; observe running, import terminal, or quarantine if unavailable. Only authoritative `NEVER_ACCEPTED` permits the same-ID launch; an existing gated child follows M2 §15.2. |
| Result, digest, event and result-delivery outbox committed; input acknowledgement lost | Replay the same result/outbox; do not relaunch. A changed result is `RESULT_CONFLICT`. |
| Round result and projections committed; sink effect or receipt uncertain | Scan non-applied projections, read the destination before replay, and adopt only matching evidence; unavailable readback cannot prove success. |
| Report received; evidence, postcheck or settlement interrupted | Resume the same report/revision under §1.9.9, withhold success and follow-up until required proofs exist, and never rerun completed work. |

These are recovery branches, not claims that a distributed transaction commits
across stores. A crash before a local commit cannot justify its acknowledgement;
unknown external effects remain fenced until readback resolves them. Manager
admission dedupe uses the stored request digest and original receipt; changed
bytes are refused. For the actual versioned records, constraints, retry and
expired-claim scans, use M9 §17 rather than a second record schema here.

The exact transition groups, cross-store recovery algorithm and standalone vector
are M9 §17.1. They specialize this `store_version: 1` journal and the `cf2a.v1`
wire; they do not claim the current node worker has this durability. In particular,
M2 §10/§12 records that `save_seen` failure only warns, so redelivery after a
crash can re-execute; M11 §10 records its analogous crash-before-ledger gap.

ch:trace row=P5G-02 spec=docs/handbook/parts/I-system-arrangement.md#1.9.2-durable-records-and-acknowledgement wave=none:serial test=none doc=docs/handbook/parts/I-system-arrangement.md evidence=none:worker-local-handbook-change witness=none:repository-local-spec-only verdict=none commit=none memory=none

A torn final record is quarantined and truncated to the last verified newline
before restart; no acknowledgement can have depended on that uncommitted tail.
A hash/sequence error in a complete record is `STORE_CORRUPT`: stop writes and
restore a verified checkpoint plus intact suffix; never skip a middle record.
Process/power loss must preserve every fsync-acknowledged transition. Host/media
loss recovers only to the newest off-host verified backup (F15), not an invented
zero-loss guarantee. Git commits archive closed log segments; Git alone does not
replace fsync. A checkpoint contains sorted table/key row images, index metadata,
last sequence/hash and SHA-256 manifest. It is fsynced and atomically published;
compaction removes covered segments only after off-host readback and retention
holds permit it. Retained receipts prevent reuse of old idempotency keys; expired
receipt keys return `410 IDEMPOTENCY_EXPIRED`, never run again.

Store migrations use F13: offline copy, verify, atomic active-directory switch;
unknown store_version refuses startup. Required conformance kills the writer at
every append/fsync/rename boundary, races two CAS requests and two reservations,
starts two controllers, corrupts tail and middle records, and proves either the
single acknowledged state or the named fail-closed result. [CT-24–CT-30]

### 1.9.3 Authentication, fencing and mutation mediation

The bootstrap authority is an operator-held offline CA plus an independently
retained authority ledger. Client certificates contain one URI SAN
`urn:factory:principal:<id>` and clientAuth usage. The manager requires that SAN,
a trusted chain, validity and unrevoked serial before decoding a body; `sender`
must match it. A body `principal_id` is forbidden (`UNKNOWN_FIELD`). Server
certificates bind the configured DNS endpoint and serverAuth usage. TLS 1.3 is
required; client certificates last at most 24 hours and renew before 12 hours.
The authority's versioned bindings map principal to role and explicit project IDs;
role names in caller payloads have no effect. Revocation is checked online for
every mutation/admission; authority outage is `503 AUTHORITY_UNAVAILABLE`, not a
cached allow. Reads may use a role snapshot at most 30 seconds old and expose age.

Administrators may change all desired scopes and trust bindings. Project editors
may read/change/reconcile/cancel only their projects. Scheduler and foreman may
read their scopes and request execution control for their rounds; the
foreman may PUT progress only for its live fenced round. They cannot edit
infrastructure. Adapters may read their own steps and resolve only assigned secret
references. Observers read assigned scopes only. No manager API role reads secret
material. Bootstrap/recovery enrollment requires the offline operator key and a
one-use nonce consumed in the authority ledger; it revokes lost admin serials,
records the new binding and proves denial of the old certificate before reopening
writes. Losing the recovery key is an operator recovery stop, not unauthenticated
administrator creation. [CT-24; F2/F12]

A Fence is `{authority_id: ID, project_id: ID, epoch: integer >=1, owner_id: ID}`.
The independent authority serializes epoch allocation using the same durable
transaction rules as §1.9.2 and never reuses an epoch. Its controller record and
per-project records include active owner, monotonic deadline and revocation state.
Lease defaults are 60 seconds with renewal every 20 seconds. Expiry is judged by
the authority's monotonic clock, not caller wall time; authority restart expires
all leases and requires a fresh epoch. UTC timestamps are diagnostic only.
Replacement advances the epoch and marks the previous owner fenced in one
transaction. Failure to contact this authority prevents takeover and writes.

The control-host mutation broker, owned by the manager, is the only custodian of
forge write credentials and canonical board/memory publication credentials.
Bunkers receive read-only forge access and broker capabilities, never a credential
that bypasses fences. The broker serializes each project mutation with epoch
advance: `begin-effect(fence,effect_id,digest)` validates live ownership and logs
an in-flight intent; `finish-effect` records readback. Epoch advance waits for
in-flight external mutations to be resolved or their credentials revoked and
remote denial proven. An unknown in-flight push blocks takeover; lease expiry is
not proof that a remote write stopped. Git provider requests already accepted
must be read back before the new owner is activated. Direct human/provider writes
outside this broker invalidate the managed single-writer guarantee and trigger
`UNMANAGED_WRITER`, readiness false.

Board ref CAS, memory remote commits and Git publication all pass through that
broker. Crier binding changes and scheduler dispatch permission validate the
current fence online; revocation/fence changes serialize with admission grants.
F15 backup capture does not replace this authority: the manager's ordered
cross-store barrier checkpoints M9 scheduler state and M10 Crier custody, while
this independent authority supplies newer fences and revocations during isolated
restore. The restored manager must reconcile those values before a writer or
credential is admitted; an old backup watermark cannot authorize an old owner.
The target procedure is `cf.backup.v1` with `RESTORE_RESULT` and known-row
readback, and remains `TARGET-UNIMPLEMENTED` / `UNVERIFIED` until a live drill.
The Bunker-local memory writer may commit disconnected draft evidence, but marks
it pending authorization; a fenced draft cannot modify the canonical namespace.
M7 §17–17.1 specifies the resource transaction boundaries and deterministic
stale-owner/recovery oracle, including scheduler and Crier.
A stale owner cannot commit canonical state or publish; its late artifacts remain
quarantined. Ordinary GitHub/GitLab push credentials do not validate a Fence and
therefore cannot be delivered to the old host. [CT-10/14/21/28/29; F8]

**DECISION SLOT A-HA:** options are this single-writer manager with an independent
operator-owned authority service, or a separately specified quorum controller.
Default is the former; automatic multi-controller failover is unsupported.
Authority placement must be a different failure domain from the manager and its
backup. A deployment lacking that placement refuses replacement rather than
claiming partition safety. Recovery without a surviving authority follows F15's
revoke-all/new-authority procedure.

### 1.9.3a Authority and broker requests

The authority uses the same authenticated cf2a.v1 wrapper, typed Error and
durability rules, with body version `authority.v1`. Its allowed operations are
`POST /v1/enroll` (offline-key signed bootstrap/recovery nonce only),
`PUT /v1/principals/{id}` (administrator CAS role/scope bindings),
`POST /v1/revocations` (administrator credential reference/serial and reason),
`POST /v1/owners/{project_id}/acquire`, `/renew`, `/advance`,
`POST /v1/effects/begin`, `/finish`, and `GET /v1/owners/{project_id}`.
A reserved project ID `factory-control` names controller ownership. Acquire/advance
requires the controller principal, expected epoch, owner_id, operation_id and
idempotency_key; renew requires the exact Fence. Acquire only succeeds when no
owner is active, advance also requires completed prior-effect readback or provider
revocation proof. Success returns Fence, authority_seq and lease_remaining_s;
conflict is `STALE_OWNER`, unknown effect is `EFFECT_UNRESOLVED`. Renew does not
advance the epoch. Begin requires Fence, effect_id, input_digest, resource_ref and
credential_ref; success returns a durable effect receipt. Finish requires that
receipt and observed_result_digest; matching retry replays, changed digest is
`EFFECT_CONFLICT`. Only the enrolled broker may begin/finish effects.

The authority records principals by ID, certificate serials by issuer/serial,
nonces by digest, owners by project, effects by effect_id, and revocations by
credential reference. Rows carry version, sequence and a canonical payload digest
under §1.9.2's transaction format. Nonce consumption and first-admin enrollment
are one transaction. Credential revocation and capability denial are one authority
transition; remote-provider revocation remains pending until independently probed.
Online validation returns `{allowed: boolean, authority_seq, fence, reason}` and
never permits a cached allow after connection loss.

The broker accepts `POST /v1/effects` with body version `broker.v1`, capability
reference supplied in `Authorization: Bearer` (never JSON), plus effect_id,
owner_fence, repository/namespace reference, operation enum
`git_publish|board_cas|memory_sync`, input_digest and the corresponding schema from
§1.9.6/§1.9.7/F3. It authenticates the scoped Bunker certificate as well as the
capability. It returns `202` with effect_id/state or replays the original receipt;
`GET /v1/effects/{id}` returns state `pending|applied|refused|unknown`, result digest
or null, and typed error or null. Provider credentials never appear in either
response. It starts an external call only after authority begin and completes the
effect only after remote readback. F12 owns issuance/revocation, F5 owns publication,
F1 owns board mutations and F3 owns memory sync; these endpoints introduce no
uncontracted execution flow. [CT-10/14/15/21/29]

### 1.9.4 Operation transitions and binding activation

The transition relation is closed: `accepted → planned|degraded|failed|cancelled`;
`planned → applying|degraded|failed|cancelled`; `applying → converged|degraded|failed`;
`degraded → planned|applying|converged|failed|cancelled`. Degraded-to-converged
requires readback of all original effects, not skipping them. Degraded-to-cancelled
requires no irreversible intent; degraded-to-applying requires a valid saved plan
and renewed reservation. `converged`, `failed`, `cancelled` are terminal.
A retry of a terminal operation's idempotency key returns its original result;
a deliberate retry creates a new operation/key linked by `retry_of` in its plan.
It first discovers prior effects and never assumes failed means no effect.

Cancellation CAS and first irreversible-intent CAS compete on state_version in
the same journal lock. Irreversible means any credential issue/revoke, resource
create/delete, external config apply, publication, or binding activation; it is
recorded BEFORE dispatching that effect. Validate, plan and unused reservations
are reversible. If cancel wins, pending steps never execute and reservations
release. If intent wins, cancellation returns `NOT_CANCELLABLE`, even when the
call later times out. Readback and compensating reconciliation continue.
Retryable outage uses delays 5, 10, 20, 40, 80, 160, then 300 seconds capped;
ten failed attempts leave degraded awaiting operator retry, without erasing intent.

Binding activation is a prepare/commit protocol, not two unrelated updates.
The manager first marks the project unavailable and closes dispatch grants, drains
or fences old rounds (F8), allocates generation N+1 and probes the candidate.
It sends Crier and scheduler `binding.prepare.v1` containing project, generation,
fence, candidate endpoint, readiness digest and operation ID. Each durably stores
a non-routable candidate and returns `{participant_id, operation_id,
binding_generation, prepared_digest}`. Same tuple/digest replays; changed digest
is `BINDING_CONFLICT`. Only after both receipts and fresh probes exist does the
manager CAS its active pointer to N+1, fsync it, and emit `binding.commit.v1`.
Participant commit acknowledgements contain the same tuple and `active_digest`.
Admission stays false until both readbacks match the pointer.

On every dispatch the scheduler obtains a one-use grant from the manager binding
authority naming round, generation, fence, destination and expiry (30 seconds).
Crier validates/consumes that grant against the active pointer before custody;
the resident adapter revalidates fence/generation before launch. Authority outage
refuses launch. A grant is not a reusable offline lease. A crash with only Crier
prepared leaves no active candidate; a crash after pointer commit repairs both
participants from that pointer. Aborting before pointer commit removes candidates;
after commit recovery rolls forward or fences and creates a later generation,
never rolls the pointer backward. Thus N+1 accepted by Crier with scheduler timeout
admits neither generation until readbacks agree. [CT-26/28/29; F2/F8]

### 1.9.5 Adapter protocol and deterministic placement

Adapters run on the controller as pinned executables, not shell strings. Invocation
is `adapter --protocol factory-adapter.v1 --verb <verb>` with one UTF-8 JSON object
on stdin and one JSON result on stdout, bounded to 1 MiB; stderr is redacted
operator diagnostics. Verbs are `capabilities`, `validate`, `plan`, `reserve`,
`apply`, `discover`, `readback`, `release`. Exit 0 means a valid result, not a
successful effect; exit 2 means invalid input, exit 3 dependency unavailable, other
exit/signal/timeout means unknown outcome. Default call timeout is 60 seconds;
long steps use a returned effect handle and discover, never an unbounded process.

Requests contain `schema_version`, `verb`, `adapter_id`, `operation_id`, `step_id`,
`corr_id`, `generation`, `owner_fence`, `effect_id`, `input`, `input_digest` and
`reservation_id` (null before reserve). Capabilities uses null operation/step/fence
and empty input. Its result is `{protocol: factory-adapter.v1, adapter_id,
version_digest, verbs: enum[], resource_schemas: map of JSON Schemas,
idempotent_resources: string[], discovery_resources: string[]}`. Every input and
observed resource object validates against its pinned schema; unknown capabilities
refuse planning. Results are StepResult:
`{adapter_id, operation_id, step_id, effect_id, attempt: integer >=1,
status: planned|reserved|applied|absent|unknown|refused|released|observed,
output: schema-validated object, effective_digest: digest or null,
observed_at, error: Error or null}`. Non-success requires Error.

Plans contain ordered steps `{step_id, adapter_id, resource_type, input,
depends_on: ID[], irreversible: boolean, compensation: step_id or null}`.
The manager topologically orders ready steps by bytewise step_id, rejects cycles,
and hashes canonical plan bytes. Effect identity is SHA-256 of canonical
`[operation_id,step_id]`; retries change attempt, not effect_id or input_digest.
Before apply, the broker durably reserves that effect identity. The adapter must
use native request deduplication or create a resource with that exact unique name
and discover it by identity plus input digest. Create/credential issue without
such a discovery mechanism is `CAPABILITY_UNSUPPORTED`, not retryable creation.
On timeout, discover/readback runs first: matching effect returns the original
result, proven absence permits same-effect retry, unknown blocks progress.
Compensation is a separately journaled effect with its own identity and fence;
release never deletes a resource merely because reserve expired. [CT-23/25/26]

Capacity and requirements have exactly `cpu_millis`, `memory_bytes`, `disk_bytes`
(nonnegative integers; requirements positive), `capabilities` (sorted unique
strings), and `network_refs` (sorted endpoint IDs). No overcommit is allowed.
Free capacity is componentwise min(declared limit, measured total) minus observed
non-Factory usage minus all committed live allocations and unexpired reservations;
negative results clamp to zero. Each vector uses one observation at most 30 seconds
old with all required probes passing; absent units or partial observations exclude
the host. Allocation snapshots generation, observations and reservation versions.
Existing healthy allocations remain; missing replica ordinals are filled in order,
sorting eligible hosts by bytewise host ID and choosing first fit. Each choice
subtracts its requirement vector before the next. Reservation CAS rechecks all
versions under the manager journal lock; conflict restarts the calculation.
Reservations expire after 120 seconds unless renewed every 40 seconds; entered
irreversible effects remain allocated until discovery proves absence/deletion.
Shortfall reports unplaced replica count plus per-resource requested/allocated
vectors, never sums unlike units. Rebalance occurs only on desired pool/profile
change or failed readiness, not because a lexically earlier host reappeared.
[CT-27; Part V hosts/bunkers requirements; F2]

#### 1.9.5a Deterministic admission and placement algorithm (P5G-27)

Status: TARGET-UNIMPLEMENTED / UNVERIFIED. This is a design contract for the
deterministic scheduling and placement algorithm, not evidence that a two-phase
allocator, its reservation transactions or its snapshot arithmetic is deployed.
Source baseline `11b7835c8cc9974f83082987e7d4ee31d075535c` pins this
repository's Part I §1.9.5 placement arithmetic (P5-A-10), the M9 §16 ordered
admission and allocation rules (`docs/handbook/chapters/M9-scheduler.md`,
P5-C-09), the Part V declaration schema (`docs/handbook/parts/V-settings.md`),
the F1/F2 flow stages (`docs/handbook/parts/II-flows.md`), the evidence-phase
rules (`docs/handbook/parts/IV-contract-register.md`) and the work-derivation
chain (`docs/handbook/parts/VII-work-derivation.md`); it pins no external
scheduler, manager or host-agent version.

The question this subsection answers (P5G-27; sources P5-A-10, P5-C-09): given
identical lanes, board, clocks and hosts, what resource arithmetic, fairness,
freshness, ordering, tie-break and atomic reservation algorithm yields the same
admission and placement? The answer composes the two adopted surfaces — M9 §16
admission (scheduler) and Part I §1.9.5 placement (manager) — states them as
written, and reports the seams they leave open instead of silently resolving
them.

Actor: The scheduler owns admission and settlement: it evaluates the M9 §16
ordered predicates and two-phase allocation per evaluation, admits by namespace
reservation and merged capacity order, and settles the round — admit and settle
are scheduler hops under CT-01 and CT-06 (`docs/handbook/parts/VII-work-derivation.md`). The Factory manager owns host placement and its reservations: it selects eligible capacity, fills missing replica ordinals and rebalances only within the declared eligible host pool (§1.3 owned decisions; F2 step 2, which persists the allocation as a resumable provisioning operation); neither side writes the other's state, and evidence each side records stays phase-discriminated — `staged`, `source`, `integrated`, `publication` and `closure` are different records, and a staged record never names a commit that does not exist yet (`docs/handbook/parts/IV-contract-register.md`).
Data shape: Two distinct closed integer vectors, never conflated: the host capacity/requirement vector is exactly `{cpu_millis, memory_bytes, disk_bytes, capabilities, network_refs}` (§1.9.5; nonnegative integers with requirements positive, capabilities sorted unique), while the round admission `ResourceVector` is exactly `{cpu_millis, memory_bytes, max_output_bytes, worker_attempts, concurrency}` (M9 §16; `worker_attempts` 0..20000, `concurrency` positive) — all quantities are integers with explicit units, boolean-with-budget fields and untyped capacity strings are `INVALID_BODY`. Lane state: priority integer 0..9 default 5 (0 highest); weight integer 1..1000, a capacity cost and never a priority; `eligible_since` persisted when a lane first survives the safety predicates and not reset by capacity deferral; namespace reservation an integer slot count default 0 with `hard_cap` defaulting to global `max_concurrent`, their sum bounded by it (M9 §16; Part V §V.9 declares `{reserved: 0..1024 default 0, hard_cap: 1..1024 default max_concurrent}`). Hosts carry declared capacity limits — declared limit and observed availability are separate records (Part V `hosts[]`) — allocation considers only a project's declared `eligible_hosts` with no silent expansion, and bunker requirements name disk/memory/network/capability constraints. One evaluation consumes exactly one durable config generation, one board snapshot, one capacity snapshot and one authority clock instant. Weight above the total budget is `CONFIG_INVALID` at configuration time, not a permanently waiting candidate.
Ordering: Ordered predicates first, in M9 §16's fixed order of authority — disabled → `DISABLED`; invalid identity/profile → `INVALID_CONFIG`; unavailable ownership/health/load data → `UNKNOWN`; active round → `BUSY`; stale/unreadable board → `BOARD_UNAVAILABLE`; failed dependency/claim safety → `SAFETY_REFUSED`; tasks mode with no eligible task → `NO_WORK`; cadence or tasks-pacing not due → `NOT_DUE`; required hook plan invalid → `HOOK_REFUSED` — and only survivors enter allocation; a cooldown reporter without a board still requires its declared input snapshots and never receives a fabricated empty board. Fairness aging: effective priority is `max(0, priority - floor(wait_seconds / 300))`; the total candidate order is `(effective_priority, eligible_since, lane_id)` ascending, ties broken bytewise on the lane ID. Phase one visits namespaces in bytewise order and admits each namespace's oldest ordered candidates until its reserved slot count (including active rounds) is met. Phase two merges all remaining candidates in the same total order and admits those that fit, checked in this sequence: global slots, namespace `hard_cap`, host resources, weight budget — active plus newly reserved weights must not exceed the budget and every `ResourceVector` component must fit; a non-fitting lane is `CAPACITY_DEFERRED` and scanning continues. Every admitted round, in either phase, reserves host capacity in the same transaction: eligible hosts are sorted bytewise by host ID, first fit is applied componentwise on the free-capacity vector, each choice subtracts its requirement vector before the next, and free capacity is componentwise `min(declared limit, measured total)` minus observed non-Factory usage minus committed live allocations minus unexpired reservations, clamped at zero; missing replica ordinals fill in order. The allocator snapshots generation, observations and reservation versions, and writes no partial resource reservation.
Failure behavior: A non-fitting lane is `CAPACITY_DEFERRED` with the first failed check named, and nothing of it persists: all host, namespace and global reservations and the admission are one serializable transaction with snapshot versions, so a deferred lane leaves host ledgers, namespace slot counts, global slots and the weight running sum exactly as before — weight-budget exhaustion defers while slots remain free, and no overcommit is ever written. A CAS loss never patches a delta: the manager's reservation CAS rechecks all versions under the manager journal lock and conflict restarts the calculation (§1.9.5), and the scheduler's CAS loss reruns the complete evaluation (M9 §16). Freshness gates: a host vector uses one observation at most 30 seconds old with all required probes passing — absent units or partial observations exclude the host — and host reservations expire after 120 seconds unless renewed every 40 seconds; entered irreversible effects remain allocated until discovery proves absence or deletion, and release never deletes a resource merely because a reserve expired. An unreadable or stale board is `UNKNOWN`/`DEFERRED`, never an empty board; shortfall reports the unplaced replica count plus per-resource requested/allocated vectors, never sums of unlike units; continuous capacity exhaustion is exposed as oldest-eligible age, not an unconditional liveness promise. One hop may refuse — a refusal names a reason, and a silent drop is a defect, not a decision.
Recovery rule: After any failed or interrupted reservation, restart from snapshots, never from a remembered delta: recheck all reservation versions under the manager journal lock and rerun the complete evaluation on conflict or CAS loss. Reconcile by snapshot versions: committed live allocations stand, unexpired reservations keep counting against free capacity until they expire or release, and an expired reservation releases without deleting the resource. A previously deferred lane re-enters the next evaluation with its persisted `eligible_since` unchanged — deferral does not reset fairness state. Rebalance occurs only on a desired pool/profile change or failed readiness, never because a lexically earlier host reappeared; existing healthy allocations remain. Redelivery of a previously settled request is idempotent — reconciliation does not duplicate accepted publication and does not reset the round budget (F1 verification scenario 2, `docs/handbook/parts/II-flows.md`) — and unknown exec, transport or remote-effect state remains unknown until reconciled: no derivation step converts it into a fresh attempt, a second mutation or success.

Surface seams, reported rather than silently adopted. (1) Vector scope: M9 §16's
admission-time host fit checks the round `ResourceVector`, which has no
`disk_bytes`, `capabilities` or `network_refs` components, while the manager's
placement fit (§1.9.5, F2's disk floor, Part V bunker requirements) uses the
full requirement vector — the surfaces never define one unified vector, so a
lane can pass admission whose later placement fails on disk. (2) Phase-one
resource checking: M9 §16 defines the resource checks for phase two only; phase
one is bounded by the namespace's reserved slot count alone, so a reserved
namespace's oldest candidate is admitted before any host-resource check. This
subsection states both surfaces as written.

The deterministic vector below exercises the composed algorithm on a fixed
input and is checkable without a running scheduler. Evaluation instant
`t = 1000 s`; all five lanes survive the ordered predicates (tasks mode,
workable boards, cadence due), so the vector starts at allocation. Lane rows
are `namespace, priority, eligible_since, weight, cpu_millis, memory_bytes`:

| input | value |
|---|---|
| weight_budget | 12 |
| global_max_concurrent | 5 |
| clock_t | 1000 |
| namespace alpha reserved / hard_cap | 1 / 2 |
| namespace beta reserved / hard_cap | 0 / 3 |
| host h-a free cpu_millis / memory_bytes | 2000 / 4000000000 |
| host h-b free cpu_millis / memory_bytes | 2000 / 4000000000 |
| lane L-b | alpha, 5, 400, 4, 1000, 1000000000 |
| lane L-a | alpha, 4, 1000, 4, 1500, 2000000000 |
| lane L-e | beta, 5, 1000, 2, 500, 1000000000 |
| lane L-c | beta, 5, 700, 2, 500, 1000000000 |
| lane L-d | beta, 6, 1000, 9, 100, 100000000 |

Aging is visible twice: L-b has waited 600 seconds (`5 - floor(600/300)` →
effective priority 3) and L-c has waited 300 seconds (`5 - floor(300/300)` →
effective priority 4), which orders aged L-c ahead of the un-aged priority-4
lane L-a via the `eligible_since` key. Expected results, in admission order:

| lane | sort key (effective_priority, eligible_since, lane_id) | stage | outcome | placement | defer reason |
|---|---|---|---|---|---|
| L-b | (3, 400, L-b) | one | ADMITTED | h-a | none |
| L-c | (4, 700, L-c) | two | ADMITTED | h-a | none |
| L-a | (4, 1000, L-a) | two | ADMITTED | h-b | none |
| L-e | (5, 1000, L-e) | two | ADMITTED | h-a | none |
| L-d | (6, 1000, L-d) | two | CAPACITY_DEFERRED | unplaced | weight_budget |

Residual free-capacity ledger after the transaction:

| host | free cpu_millis | free memory_bytes |
|---|---|---|
| h-a | 0 | 1000000000 |
| h-b | 500 | 2000000000 |

L-d is deferred by the weight budget alone: a fifth global slot remains, beta's
`hard_cap` has room, and h-b could still fit its 100/100000000 vector — the
all-or-nothing transaction writes none of it, which the unchanged residual
ledger shows. L-b's phase-one admission is bounded by alpha's reserved slot
count and its placement follows the same first-fit walk in the same transaction
(seam 2 above). These vectors describe the contract, not a production
implementation.

Run from the repository root:

```bash
python3 -c '
import sys
doc = open("docs/handbook/parts/I-system-arrangement.md").read()
sec = doc.split("#### 1.9.5a")[1].split("\n### ")[0]
rows = []
for ln in sec.splitlines():
    s = ln.strip()
    if s.startswith("|") and s.endswith("|") and "---" not in s:
        rows.append([c.strip() for c in s.split("|")[1:-1]])
inp = {}
res = []
led = []
for c in rows:
    if len(c) == 2 and (c[0] in ("weight_budget", "global_max_concurrent", "clock_t") or c[0].startswith(("namespace ", "host ", "lane "))):
        inp[c[0]] = c[1]
    elif len(c) == 6 and c[0].startswith("L-"):
        res.append(c)
    elif len(c) == 3 and c[0].startswith("h-"):
        led.append(c)
budget = int(inp["weight_budget"])
slots = int(inp["global_max_concurrent"])
t = int(inp["clock_t"])
nsm = {}
hosts = {}
L = {}
for k, v in inp.items():
    p = k.split()
    if p[0] == "namespace":
        a, b = v.split("/")
        nsm[p[1]] = (int(a), int(b))
    elif p[0] == "host":
        a, b = v.split("/")
        hosts[p[1]] = [int(a), int(b)]
    elif p[0] == "lane":
        f = [x.strip() for x in v.split(",")]
        L[p[1]] = [f[0], int(f[1]), int(f[2]), int(f[3]), int(f[4]), int(f[5])]
eff = lambda l: max(0, L[l][1] - ((t - L[l][2]) // 300))
order = sorted(L, key=lambda l: (eff(l), L[l][2], l))
adm1 = []
nsact = {}
for n in nsm:
    nsact[n] = 0
used = 0
w = 0
for n in sorted(nsm):
    for l in order:
        if L[l][0] == n and nsact[n] < nsm[n][0]:
            adm1.append(l)
            nsact[n] += 1
            used += 1
            w += L[l][3]
            for h in sorted(hosts):
                if hosts[h][0] >= L[l][4] and hosts[h][1] >= L[l][5]:
                    hosts[h][0] -= L[l][4]
                    hosts[h][1] -= L[l][5]
                    L[l].append(h)
                    break
            break
adm2 = []
defer = {}
placed = {}
for l in order:
    if l in adm1:
        placed[l] = L[l][6]
        continue
    n = L[l][0]
    if used + 1 > slots:
        defer[l] = "global_slots"
        continue
    if nsact[n] + 1 > nsm[n][1]:
        defer[l] = "namespace_cap"
        continue
    hfit = None
    for h in sorted(hosts):
        if hosts[h][0] >= L[l][4] and hosts[h][1] >= L[l][5]:
            hfit = h
            break
    if hfit is None:
        defer[l] = "host_resources"
        continue
    if w + L[l][3] > budget:
        defer[l] = "weight_budget"
        continue
    adm2.append(l)
    nsact[n] += 1
    used += 1
    w += L[l][3]
    placed[l] = hfit
    hosts[hfit][0] -= L[l][4]
    hosts[hfit][1] -= L[l][5]
exp = []
for l in adm1 + adm2 + [x for x in order if x in defer]:
    stage = "one" if l in adm1 else "two"
    exp.append([l, "(%d, %d, %s)" % (eff(l), L[l][2], l), stage, "ADMITTED" if l in placed else "CAPACITY_DEFERRED", placed.get(l, "unplaced"), "none" if l in placed else defer[l]])
if res != exp:
    print("MISMATCH results")
    print("expected:", exp)
    print("document:", res)
    sys.exit(1)
want = [[h, str(hosts[h][0]), str(hosts[h][1])] for h in sorted(hosts)]
if led != want:
    print("MISMATCH ledger")
    print("expected:", want)
    print("document:", led)
    sys.exit(1)
print("P5G-27 vector OK: %d admitted, %d deferred, ledger h-a=%s h-b=%s" % (len(placed), len(defer), hosts["h-a"], hosts["h-b"]))
'
```

Exit 0 validates the section's inputs, sort keys, admission order, outcomes,
placements and residual ledger against the algorithm stated above; exit 1
prints the computed-versus-documented diff. This checks the specification
artifact only, not a live scheduler.

### 1.9.6 Canonical board, prompt and round identities

CT-05 is solely foreman → worker `worker-brief.v1` (Part IV §IV.1). Its `brief_ref`
and `brief_digest` refer to the exact immutable `cf.brief-input.v1` JCS bytes defined in
Part IV §IV.2 and M2 §15.1; they never refer to a reconstructed prompt or envelope.
The Factory foreman/manager owns the snapshot, CAS fetch and digest verification, and
replay. The worker-brief carries immutable skill and attachment references; the receiver
fetches those bytes from project CAS and verifies them before native start. Seeded lane
prompt/skill digests are a CT-01 configuration extension
`extensions.lane_seed: {prompt_digest, skills: [{name, digest}]}`; they are not
CT-05. CT-02 uses only `round-admission.v1`, never `round-request.v1`.
Its required fields are Part IV's `round_id, run_id, corr_id, task_scope,
total_budget, config_generation`; `task_scope` is a nonempty unique task-ID array,
a fixed authorization ceiling. Later waves may claim newly eligible tasks in that
array, not newly created/out-of-scope tasks. Initiative admission expands its
membership into that array at the admitted board revision. Extensions carry
`project_id, lane, board_revision, binding_generation, owner_fence, lane_seed`;
config_generation is the single accepted generation (§1.9.1).

Legacy translation requires a scheduler lookup: `run_id` and `corr_id` preserve
identity; lane resolves project and seed; board resolves the canonical repository
and admitted revision; decoded text_b64 must match the configured prompt digest.
The persisted admission supplies round_id, authorized task_scope, budget and
generation. No adapter guesses missing authority from free text; missing lookup
returns `LEGACY_ADMISSION_UNRESOLVED`. Legacy `ok` must agree with typed result
status or the result is `RESULT_CONFLICT`. [CT-01/02/04/05]

The board broker publishes a single Git commit containing both appended task row
and event plus `.coding-hermes/board/transactions/<operation_id>.json`:
`{schema_version: board-transaction.v1, operation_id, project_id, board_id,
transition, claim_group_id, group_claim, wave_plan_digest, tasks_digest,
events_digest}`. M4 §15.2 step 3 owns this membership, and it is closed:
`group_claim` is an array in request order, with one member even for a single-task
claim; each member carries `task_id`, `claim_id`, `claim_generation`,
`new_revision`, `row_digest` and `event_digest`; `wave_plan_digest` is
present exactly for `transition:"claim"` and absent for `renew`/`release`; the two
whole-file digests cover the complete resulting bytes. The marker carries no self
digest, no signature and no candidate OID. An earlier revision of this section
described the marker as `{operation_id, parent_revision, task_id, claim_id,
claim_generation, tasks_sha256, events_sha256}`; that shape is superseded, not an
alternative spelling, and a marker in it is a competing contract. The canonical
ref is the project's configured
`refs/heads/<destination>`; the broker uses Git receive-pack compare-old-OID to
new-OID ref update. The candidate has the advertised old OID as parent, cannot
force-rewrite history, and the server rejects if old OID changed. A local lock
alone is insufficient. A rejected CAS leaves canonical state unchanged; staged
local files are not readable committed state. A reader encountering a published
commit with absent/mismatched marker returns `PARTIAL_WRITE` and disables
scheduling for that project until repair from a verified parent, never half-reads.

Claims use CT-10's `claimant_id, claim_id, lease_expires_at, claim_generation`;
M4's owner_id/lease_until/fence_token are legacy aliases, not alternate keys.
Stale revision is `CLAIM_CONFLICT`, stale owner is `STALE_OWNER`; CONFLICT/FENCED
are translated only at the legacy boundary. Claim generation increments under
remote ref CAS and also checks the project Fence. The broker judges lease expiry
using its authority clock; default lease is 120 seconds, renewed every 40 seconds.
The foreman coordinates claim retries with the broker, which fetches and revalidates
dependencies and authorization and submits the new CAS, at most five conflicts before
named deferral. Scheduler owns its
pre-admission and post-result refresh only; it does not synchronize a foreman's
unpublished task changes. A successful CAS wakes scheduler eligibility at the new
revision. A lost acknowledgement is resolved by operation marker lookup before
any append. [CT-10/14; F1/F11]

### 1.9.7 Forge capability lifecycle and publication

GitHub installation tokens and GitLab project access tokens are broker-side only
in the target; node-delivered write tokens in M7/M11 are legacy coverage. GitLab
uses a project access token issued by the GitLab project-token API for the exact
numeric project ID, Developer access and `write_repository` scope; the broker
supports Git receive-pack publication, not privileged project administration.
A separate least-scope `read_api` credential may verify protected-ref policy;
no group or personal token reaches a Bunker. The enrollment operator supplies a
protected issuer reference authorized to create/revoke project tokens; the adapter
never grants itself issuer authority. Issue uses
`POST /api/v4/projects/{id}/access_tokens`, listing/discovery uses
`GET /api/v4/projects/{id}/access_tokens`, revoke uses
`DELETE /api/v4/projects/{id}/access_tokens/{token_id}`. Unique token name is the
effect_id; discovery of an issued token whose secret response was lost revokes it
before creating a separately recorded replacement effect. Required expiry is
at most one day (UTC provider date semantics); rotation begins twelve hours
before expiry, verifies same-project push in a disposable verification ref and
denial against an ungranted project, then revokes the old token and proves denial.
Unsupported API/tier/scope/branch policy returns `PROVIDER_CAPABILITY_UNSUPPORTED`.
The adapter records token ID, fingerprint, scope and provider expiry, never value.
Native API basis: [GitLab project access tokens API](https://docs.gitlab.com/api/project_access_tokens/),
create/list/revoke operations; Developer is access_level 30. Enrollment checks that
the configured instance supports these operations and the required token scope.
[CT-21; F12]

**DECISION SLOT A-GITLAB:** the operator selects/enrolls the GitLab instance,
project and issuer account; default is no enrollment and admission refused for
GitLab projects. This is not permission to use a personal account silently.

Per-dispatch authority is an opaque 256-bit broker capability, stored only as a
hash at the authority and delivered in a mode-0600 runtime file (not argv/log).
It binds project/repository, round/attempt, allowed operations, owner fence and
expiry: minimum of parent credential expiry, round deadline and now+300 seconds.
Refresh requires the live attempt and fence and never widens the parent scope.
Completion/cancel atomically marks the capability revoked before settlement;
a 20-second authority sweeper revokes tokens for non-live attempts. A stolen token
fails online authorization immediately after revocation and always at expiry,
regardless of whether the process/environment survived. A denial probe through
the broker verifies `401 CAPABILITY_REVOKED` using the old reference; cleanup alone
is not proof. If revocation/readback is unavailable, settlement remains pending
and no replacement publication is authorized. [CT-21/29; F8/F12]

Publication policy requires explicit destination ref (default `refs/heads/main`)
and mode `merge`, `fast-forward`, `squash`, or `rebase`. Broker CAS uses the last
verified remote base. A publication receipt contains candidate commit/tree,
base, mode, destination ref, accepted commit/tree, gate-run IDs and remote readback.
Merge/fast-forward require candidate ancestry in the accepted commit; squash
requires the exact tested squash tree; rebase records ordered old→new commit
mapping and tests the resulting tree. All modes require accepted commit ancestry
in the read-back destination and tree equality with the integration gate's tree.
Any base, tree, criteria, dependency-lock or gate-config digest change invalidates
ALL required integrated-tree gates; no path-based exemption is assumed.
The broker tests a detached candidate, publishes by CAS, and repeats integration
and gates after a CAS conflict. PR is an approval transport, not a fifth proof
mode; provider automatic merges that cannot bind the exact tested tree are refused.
[CT-12/13/14; F5]

#### 1.9.7a Publication retry and exact-tree proof (P5G-24)

Status: TARGET-UNIMPLEMENTED / UNVERIFIED. This is a design contract for publication
retry and exact-tree proof, not evidence that a publication broker, its receipts or
its CAS write are deployed. Source baseline `4000cc4f2e0eb671a8d1f391d0483054d6e5707a`
pins this repository's Part I §1.9.7 publication policy, Part II F5 stage map
(`docs/handbook/parts/II-flows.md`), the III.M3 repository chapter
(`docs/handbook/chapters/M3-repository.md`) and the III.M4 board chapter
(`docs/handbook/chapters/M4-board.md`); it pins no external forge, broker or GitReins
version. The shipped merge-only ancestry landing (`scripts/land-node-branch.sh`,
M3 §2/§10) is narrower: it pushes an explicit object and checks candidate ancestry
against a fetched tracking ref, which may be stale after fetch failure. It does not
implement the broker CAS or authoritative readback this subsection specifies.

The question this subsection answers (P5-A-20, P5-B-25, P5-B-26): what idempotency
key and state transition safely resume a failed push, handle remote movement, and
bind completion to an immutable tree/ref without circular self-hashing.

Actor: The publication broker (a target component; today an operator or an
out-of-repo foreman step, M3 §3 F3-5) owns integration, CAS publication and readback; the commit gate (CT-12, gitreins guard) and the independent source judge (CT-13) authorize the `integrated` transition; the foreman owns evidence-bound closure through the board (III.M4, M4 §6/§11). The board never publishes and the lander never closes: stage 3 cannot create a closeout and stage 5 cannot move a ref.
Data shape: A durable `publication_operation_id` is allocated once per task attempt and destination, before integration; a serialized, fenced broker journal allows at most one active generation per operation. An intent body contains `schema_version`, repository identity, operation ID, generation, destination ref, mode, candidate commit and tree, base commit, accepted commit and tree, criteria, dependency-lock and gate-config digests, and required gate-run IDs. Define `intent_id = SHA-256(UTF-8("publication-intent.v1") || JCS(intent))` where intent is exactly that body, excluding `intent_id`, signatures, readback, receipts and closeout. A changed input requires a new generation and key, not reuse. Retain prior generations and their outcomes. The publication receipt binds the intent and its accepted commit/tree, gate evidence, mode-specific mapping, destination and authenticated remote ref readback; its signature covers canonical receipt bytes excluding the signature. Closure (CT-14) separately references that receipt, accepted commit/tree and evidence run ID, and contains no hash of itself (`docs/handbook/parts/IV-contract-register.md`).
Ordering: Six ordered transitions, each durably recorded before its successor: (1) integrate at the last verified remote base, run every required integrated-tree gate and record gate run ids and the merged tree — state `integrated`; (2) mint and persist the `publication-intent.v1` record — the durable intent precedes the first external effect (§1.9.2); (3) publish by remote ref CAS — old value `base_commit`, new value the accepted commit; CAS is the only write primitive and an unconditional push is refused; (4) read back the destination ref, verify accepted-commit ancestry in the read-back destination and tree equality with the integration gate's tree (the §1.9.7 mode-specific proof), and record the readback — state `confirmed`; (5) the foreman validates the receipt and evidence and closes the row with `--evidence-run-id` (`boardctl update --status complete --evidence-run-id <id>`, M4 §11) — state `closed`; (6) closure never rewrites the published commit — the accepted commit is immutable, so completion binds to an object whose hash cannot change, never to the closeout artifact's own bytes.
Failure behavior: `PUSH_UNLANDED` requires authoritative proof of non-landing and quiescence, not merely a base readback; only then may the same key retry. A proven `CAS_CONFLICT` or `REMOTE_MOVED` supersedes the intent, and integration and all integrated-tree gates repeat at the new base with a new key. `READBACK_UNAVAILABLE` or an uncertain effect holds `published_pending`: no replacement publication or success is authorized. Any base, tree, criteria, dependency-lock or gate-config change invalidates all integrated-tree checks (§1.9.7). The same key never re-fires after supersession. An unknown push outcome is never resolved by a blind re-push.
Recovery rule: After any possibly issued CAS, including a crash before its response was journaled, query the authoritative remote and durable effect ledger before another write. A ref containing the accepted commit confirms only after the original gate, tree and mode-specific proofs pass. A ref at base permits the same CAS only if an authoritative, durable effect record proves this operation never landed and no earlier CAS remains in flight; absent that proof or under possible ref rewind (ABA), hold `published_pending` for reconciliation. A different tip supersedes only once non-landing and quiescence are proven; otherwise hold. A confirmed operation resumes board and memory closeout without republishing. A receipt is immutable; replay the original receipt, while changed bytes for its identity conflict. A board event or commit message is not publication proof.

The readback classification in the recovery rule is the exact-tree proof's decision
point, and it is tabulated below so it can be checked without a forge.
`ref_shows` classifies the destination ref read back after the push attempt (or after
a restart): `accepted` — points exactly at the accepted commit; `descendant` — the
accepted commit is an ancestor of the current tip, so the ancestry and tree proof
still hold and the work is published exactly once; `base` — still at `base_commit`;
`moved` — another tip that does not contain the accepted commit; `unavailable` — the
readback failed. For these rows only, assume the original gate/tree/mode proof is valid
and an authoritative ledger proves non-landing and quiescence for `base` and `moved`;
without those prerequisites the result is `published_pending` and no retry. A descendant
need not have the accepted tree itself: verify the accepted commit's tree against the gate.
`same_key_retry = 1` permits reissuing the same intent's CAS; other rows forbid it.
These vectors describe the contract, not a production implementation.

| case | ref_shows | state | same_key_retry |
|---|---|---|---|
| landed_exact | accepted | confirmed | 0 |
| landed_advanced | descendant | confirmed | 0 |
| not_landed | base | published_pending | 1 |
| remote_moved | moved | superseded | 0 |
| outcome_unknown | unavailable | published_pending | 0 |

Run `python3 -m unittest discover -s tests -p test_p5g24_publication_retry.py -v`
to validate the section, the decision vector and the negative controls; this checks
the specification artifact only, not a live forge.

#### 1.9.7b Forge credential least privilege lifecycle (P5G-26)

Status: TARGET-UNIMPLEMENTED / UNVERIFIED. This is a design contract for the
least-privilege forge credential lifecycle across both enrolled providers, not
evidence that an issuer, broker or live provider exchange is deployed. Source
baseline `6d469deaed0d4c754d789ec20be26bc6eed74717` pins this repository's
Part I §1.9.7 GitLab capability lifecycle, the F12 credential-lifecycle flow
(`docs/handbook/parts/II-flows.md` §2.12), the III.M7 GitHub chapter
(`docs/handbook/chapters/M7-github.md` §15/§16) and the Part V credential
settings (`docs/handbook/parts/V-settings.md`); it pins no external forge or
broker version. The measured provider source version for the GitHub leg is the
pinned API header `X-GitHub-Api-Version: 2022-11-28` (M7 §16): an unsupported
version refuses qualification. The GitLab leg keeps the project access tokens
API operations §1.9.7 already names; this subsection extends that lifecycle with
the explicit GitHub-App exchange and splits authority into the three publication
legs below instead of restating it.

Vocabulary is reconciled, not duplicated. Credential states are exactly M7 §16's
`mint_intent`, `mint_unknown`, `staged`, `active`, `revoke_pending`, `revoked`
and `expired`; refusal codes are M7 §16's `PROVIDER_MODE_UNSUPPORTED`,
`CAPABILITY_UNMAPPED` and `PROTECTED_REF_UNSUPPORTED` plus §1.9.7's
`PROVIDER_CAPABILITY_UNSUPPORTED`; enrollment, mapping and result records stay M7
§15's `cf.forge-trust.v1`, `cf.forge-mapping.v1` and
`cf.forge-credential-result.v1`. Nothing here widens §1.9.7's broker-side-only
rule: forge write tokens never reach a Bunker, and a node holds only a read-only
credential or an attenuated online-revocable capability (§1.9.7,
`specs/NODE.md`). The shipped minter (`scripts/github-app-token.py`, M7 S1) and
the shipped merge-only lander (`scripts/land-node-branch.sh`) are operator-run
coverage of single exchanges; neither implements the broker-held lifecycle this
subsection specifies.

| leg | GitHub App scope | GitLab scope | holder |
|---|---|---|---|
| clone/fetch | `contents:read` | `read_repository`, Reporter (20) | node runtime credential, read-only |
| worker-branch push | `contents:write` | `write_repository`, Developer (30) | broker only |
| protected-main publication | `contents:write` plus a protected-branch rule authorizing only the broker identity | `write_repository`, Developer (30) plus the same broker-only rule | broker only; force-push and bypass-admin disabled |

Actor: The controller-side issuer (M7 §15/§16) owns enrollment verification, mint, renewal and revocation against the provider; the broker (Part I §1.9.3) alone holds write-scope credentials and performs worker-branch push and protected-main publication under the §1.9.7 CAS policy; the Bunker node consumes only the clone/fetch leg or an attenuated capability and cannot mint, widen, rotate or merge protected main; the operator/owner authorizes enrollment, scope reduction and offboarding, with readback required for every state change.

Data shape: The durable credential record is `{operation_id, leg, mapping_generation, credential_ref, provider_credential_id, scope_digest, expires_at, state}`; `leg` is one of the three table rows, `scope_digest` is SHA-256 of the canonical requested scope, and `state` uses only the M7 §16 vocabulary above. Enrollment is a `cf.forge-trust.v1` record committed before issuance; every provider exchange normalizes into `cf.forge-credential-result.v1` carrying the adapter-pinned mapping generation. Secret material is never recorded: references, fingerprints, scopes and expiries only.

Ordering: Seven ordered exchanges, each durably recorded before its successor: (1) enrollment — the issuer verifies the provider/owner binding, key fingerprint and installation scope against the committed record and the mapping reaches ISSUABLE; (2) scope — the request is narrowed to exactly one leg and refused before any provider call when it exceeds the mapping; (3) issue — GitHub `POST /app/installations/{installation_id}/access_tokens` with explicit `repository_ids` and `permissions`, or the §1.9.7 GitLab create, and the returned repositories and permissions must equal the request; (4) verification — an allowed-operation probe, a denied out-of-scope probe and a readback of id, scope and expiry run before activation; (5) renewal — GitHub starts with 300 s headroom, GitLab uses §1.9.7's at-most-one-day expiry and twelve-hour margin, the replacement is verified before the old credential is revoked, and overlap is at most 60 s; (6) expiry — trusted issuer time passing `expires_at` marks the credential `expired`, never falsely provider-revoked; (7) revocation — provider DELETE expecting 204, follow-up metadata reporting revoked or 404 under issuer auth, then a denial probe proving the old authority is denied.

Failure behavior: Provider 401/403/404/409/429/5xx map to AUTH_FAILED/SCOPE_DENIED/BINDING_NOT_FOUND/PROVIDER_CONFLICT/RATE_LIMITED/PROVIDER_UNAVAILABLE (M7 §16); network loss is `ISSUANCE_UNKNOWN`, and only 429/5xx are retryable after lookup and reconciliation — never a blind second mint. A provider that cannot bind the broker-only protected-branch rule returns `PROTECTED_REF_UNSUPPORTED` and never receives a broader token. A lost mint response parks the credential in `mint_unknown`: GitLab reconciles by the unique operation name (§1.9.7); GitHub has no guaranteed token-recovery API, so the issuer waits the provider maximum lifetime or suspends the installation with denial proof before retry. An unmapped provider, token mode or capability returns `PROVIDER_MODE_UNSUPPORTED`/`CAPABILITY_UNMAPPED` before any provider call.

Recovery rule: After any possibly issued exchange, including a crash before its response was journaled, reconcile against the provider and the durable effect ledger before another write. Restore replays the mapping generation and the current revocation set (F15) and never resurrects a recorded-revoked credential. A staged-but-unactivated replacement activates by its fsynced receipt keyed by `operation_id`, never by re-mint. Failed renewal retains the desired policy with the old credential active only while valid and scope unchanged; failed remote revocation stays `revoke_pending` and blocks any takeover that needs denial proof. A denial probe through the broker, not cleanup alone, is the only accepted proof that old authority is dead.

The exchange rows below are the deterministic artifact: each of the seven
exchanges — provider enrollment, scope, issue, verification, renewal, expiry and
revocation — is independently checkable against one provider result, one end
state and one reissue bit. `reissue = 1` only for a reconciled `mint_unknown`;
a refusal row never reaches the provider. These vectors describe the contract,
not a production implementation.

| case | exchange | provider_result | end_state | reissue |
|---|---|---|---|---|
| enroll_verified | enrollment | installation/account read matches the `cf.forge-trust.v1` record | ISSUABLE | 0 |
| scope_excess_refused | scope | none; refused before any provider call | CAPABILITY_UNMAPPED | 0 |
| issue_equal_scope | issue | 201 with repositories and permissions equal to the requested leg scope | active | 0 |
| protected_rule_refused | issue | provider cannot bind a broker-only protected-branch rule | PROTECTED_REF_UNSUPPORTED | 0 |
| verify_allowed_and_denied | verification | allowed-operation probe passes; out-of-scope probe denied | active | 0 |
| renew_overlap | renewal | replacement verified before old expiry | active | 0 |
| expiry_issuer_time | expiry | none; trusted issuer clock passes `expires_at` | expired | 0 |
| revoke_confirmed | revocation | 204, then revoked-or-404 under issuer auth | revoked | 0 |
| mint_unknown_reconciled | issue | lost provider response, classified `ISSUANCE_UNKNOWN` | mint_unknown | 1 |

Validate the artifact and sweep the cited paths (test file
`tests/test_p5g26_forge_credential_lifecycle.py`):

```sh
python3 -m unittest discover -s tests -p "test_p5g26*.py"   # validates this section; exit 0 observed
missing=$(sed -n '/^#### 1\.9\.7b /,/^### 1\.9\.8 /p' docs/handbook/parts/I-system-arrangement.md | grep -oE '(docs|scripts|specs|tests)/[A-Za-z0-9_./-]+' | sort -u | while read -r p; do [ -e "$p" ] || echo "MISSING $p"; done); printf '%s\n' "$missing"; test -z "$missing"
```

The sweep prints no MISSING lines and exits 0; both checks cover the
specification artifact only, not a live forge.

### 1.9.8 Retention and compatibility

Every runtime workspace, evidence object, pending memory commit and backup enters
the retention index before use. A hold is `{hold_id, owner, reason,
resource_version, expires_at: timestamp or null}`; evidence and pending-sync holds
have no automatic expiry. Publishing evidence first acquires its hold, then writes
the reference. Cleanup CAS changes a resource from `live` to `deleting` only when
it has no live owner/hold, no pending sync, a verified required backup receipt,
TTL elapsed and no protected-path match. New acquisitions require `live`; they
cannot race a tombstone. The local resource agent locks the path, validates its
recorded device/inode (no symlink traversal), renames it into same-filesystem
quarantine and fsyncs before unlink. Failure retains the tombstone for retry;
a restored path with a new inode is a different resource. Unregistered/unknown
resources are retained. Publication/sync/worker startup all use this index;
a reaper without this integration is unsupported. [F6; CT-14/15/29]

A release lock contains every component artifact URL/SHA-256, platform, `protocol_versions`,
config/store schema versions, migration digest and acceptance receipt.
Allowed target wire set is cf2a.v1, factory.v1, factory-adapter.v1,
round-admission.v1, worker-brief.v1, worker-result.v1, round-report.v1,
board-transaction.v1, progress.v1, authority.v1, broker.v1, binding.prepare.v1,
binding.commit.v1, execution-control.v1, execution-checkpoint.v1, fanout.v1,
cf.backup.v1 and store_version 1. Components of different
binary versions may coexist ONLY when they advertise this exact set for their
roles and pass the same contract fixtures; unknown major schemas fail closed.
An upgrade never reinterprets an in-flight envelope. F13 drains old rounds before
changing a wire/store version; queued unsupported versions remain quarantined.
The order is authority/broker, manager store/runtime, Crier custody, memory/board
adapters, Bunker daemon/client, Hermes/runtime, scheduler admission last.
Backward-compatible binary replacement permits rollback before new writes;
store changes use copy/verify/switch, retain the old image, and prohibit old-binary
restart after new-schema writes. Recovery then either rolls forward with the
pinned repair migration or uses F15 isolated restore and explicit loss accounting.
A release missing a migration/recovery recipe is `UPGRADE_UNSUPPORTED`; missing or invalid
artifact integrity/qualification is `ARTIFACT_UNQUALIFIED`, and changed manifest bytes or
a stale generation fence is `GENERATION_CONFLICT`. These are the single F13 disposition
codes used by M1 §18.3.
[CT-17/23/24; F13]

### 1.9.9 Live round readout and settlement

The resident foreman journals `progress.v1` before every budget reservation,
worker-start, completion, wave boundary and stop; it also emits a heartbeat every
10 seconds. Progress contains `schema_version, project_id, round_id, run_id,
corr_id, owner_fence, seq, process_instance_id, observed_at, allowance, consumed,
reserved, remaining, waves, stop_reason, checkpoint_digest`. Counts are integers
>=0, allowance is fixed at admission, and remaining = allowance − consumed −
reserved. `waves` is an array of `{wave_id, state: planned|running|complete|blocked,
attempt_ids: ID[]}`; stop_reason is null while running, else
`no_useful_work|budget_exhausted|cancelled|paused|deadline|dependency_unavailable|failed`.
Seq survives restart; process_instance_id changes on restart, never round identity.
The start/consume policy follows the pinned Part V retry policy, never resets.

The authenticated Bunker writer PUTs progress to §1.9.1; manager checks identity,
fence, monotonic seq and budget invariants and fsyncs before ack. Same seq/digest
replays; changed digest is `PROGRESS_CONFLICT`; lower seq is `STALE_OBSERVATION`.
Disconnected samples queue locally by seq and flush in order after reconnect;
no sampled success substitutes for final evidence. GET returns
`{sample: Progress or null, received_at: timestamp or null, age_s: integer or null,
quality: fresh|stale|unavailable}`. Age uses controller receive time; fresh requires
age <=30 seconds and a live fence; otherwise stale, or unavailable if no sample.
Operators/observers see only their authorized projects. The same readout is
available locally from the resident journal with source/freshness explicit;
controller outage is not a fabricated zero. Foreman owns budget/wave facts,
manager owns ingestion age/sequence gaps, scheduler owns settlement counters.
Logs such as proxy JSONL are not served metric series. [CT-30; F7/F14]

Scheduler settlement has its own durable states: `received → awaiting_evidence →
postcheck_pending → settled_success|settled_failure|settled_partial|unknown`.
The immutable execution verdict is separate from final acceptance. A locally
committed but controller-inaccessible memory reference leaves awaiting_evidence;
local durability permits continued work, not controller acceptance. Crier custody
of the report alone is insufficient. The scheduler retries digest-addressed reads
every 30 seconds for 24 hours, then records unknown and an incident. Arrival after
that deadline creates an auditable reconciliation revision, never overwrites the
old settlement. Evidence loss is unverified, not success.

After all memory/evidence digests are verified in controller custody, required
refresh/verifier hooks run keyed by `(round_id,report_digest,hook_id,config_digest)`.
Hook failure leaves postcheck_pending with typed error and no success counter,
dependency wakeup or successful-lane follow-up. It retries read-only hooks at
30 seconds up to five times, then settles failure with reason `POSTCHECK_FAILED`.
An authorized retry appends a new settlement revision for the same report and
rechecks evidence; already published work is not executed again. Final success
requires passing execution verdict, evidence readback, capability revocation and
all required hooks. Failure/partial execution remains failure/partial even if
hooks pass. The scheduler increments final counters and issues follow-up only
once per final revision; correction events identify superseded revisions.
[CT-06/06R; F1/F3/F11]

#### 1.9.9a Offline memory custody and settlement (P5G-23)

Status: TARGET-UNIMPLEMENTED / UNVERIFIED. This is a design contract, not evidence
that the manager, receipts, enforcement or synchronization are deployed. Source
baseline `d5de281d5da8ab3ed24d548e5316d9b444930461` pins this repository's Part I
settlement rules and Part II F3 memory flow, not external DuckBrain or Crier versions.
The shipped node worker's missing DuckBrain integration is recorded in F3; no live
source version or operational conformance is asserted for those external systems.

Actor: The designated Bunker memory writer holds the local copy; the authenticated controller memory custodian verifies and durably receives it; the scheduler owns settlement, and the Factory manager owns storage retention and destructive resource release.
Data shape: A `memory-custody.v1` receipt binds project, namespace, round, run, Bunker principal and registration generation, owner fence, record IDs and payload digests, local Git commit, controller sync commit, durable controller receipt ID and time, and issuer/key ID; it is signed by the authorized controller custodian over canonical receipt bytes. A local signed assertion is not controller custody.
Ordering: Local fsync, commit and local readback precede a pending retention hold; after transfer the controller independently reads each record in the named namespace, verifies all IDs and digests and durable commit, then signs its receipt. Scheduler verifies signer authorization, signature, scope, current fence and the complete expected record set before durable receipt readback and transition to postcheck_pending. Crier report custody is not memory custody.
Failure behavior: Offline, stale fence, invalid or missing receipt, incomplete set, conflict, failed readback or authority outage leaves awaiting_evidence; no final success, success counter or success follow-up is allowed. At the 24-hour deadline append unknown and an incident; timeout is neither receipt nor permission to destroy the only copy.
Recovery rule: Retain the local data, Git objects and refs across restart, cleanup, rebuild and teardown until verified controller custody; reconnect, reconcile fences and retry the same IDs/digests, resolving conflicts as F3 requires. A late valid receipt appends a reconciliation revision and resumes postchecks without repeating work. If the only local copy is lost, record LOCAL_STORE_LOST and the loss interval; do not claim custody or success. Any exceptional destructive release requires explicit authorized loss acceptance, recorded as loss, never success.

The hold covers the storage and identity needed to recover the records, not every
compute resource: a worker process or compute slot may be released after its own
termination and fencing are verified, provided doing so cannot destroy the held
memory. Releasing the held volume, deleting its records or rebuilding over it requires
verified controller custody or the separately authorized loss-acceptance exception.
Receipt possession alone is insufficient: signature and current authority checks,
controller readback, record-set completeness and digest matches must all succeed.
Receipt replay with identical content is idempotent; a changed digest for the same
record or receipt identity is a conflict, not an overwrite. Revocation or an unavailable
fresh authority check blocks acceptance; preserving data is independent of whether a
compute lease expires. Postchecks and revocation still gate final success under §1.9.9.

The deterministic decision vectors below use `1` for true and `0` for false. `valid`
means every receipt, authority, scope, fence, full-set, digest and controller-readback
check above succeeds; `expired` means the evidence deadline has elapsed; `loss`
means authorized loss acceptance was durably recorded. `memory_release` concerns
only the held local memory, not a compute slot. An already recorded `unknown` stays
immutable: later valid custody creates a new revision. These vectors describe the
contract, not a production implementation.

| case | valid | expired | loss | state | memory_release |
|---|---|---|---|---|---|
| disconnected | 0 | 0 | 0 | awaiting_evidence | 0 |
| invalid_receipt | 0 | 0 | 0 | awaiting_evidence | 0 |
| deadline | 0 | 1 | 0 | unknown | 0 |
| accepted_loss | 0 | 1 | 1 | unknown | 1 |
| controller_custody | 1 | 0 | 0 | postcheck_pending | 1 |
| late_custody | 1 | 1 | 0 | postcheck_pending | 1 |

Run `python3 -m unittest discover -s tests -p test_p5g23_memory_settlement.py -v`
to validate the section, decision vectors and negative controls; this checks the
specification artifact only, not a live service.

### 1.9.10 Integrated authority, activation and terminal-state contracts (P6-01/08/10/12)

The following operations complete the peer boundaries summarized in §1.9.3a and §1.9.4.
They use the `cf2a.v1` envelope, mTLS principal, signed Crier profile where applicable,
`ResponseBody` and typed Error from §1.9.1. Each mutation body carries `schema_version`,
`idempotency_key` and `request_digest`; each route below adds exactly its listed fields.
A same-key/digest retry returns the original receipt, changed bytes return
`IDEMPOTENCY_KEY_REUSED`, and a lost reply is resolved by the named GET before any new
effect. Secret values never occur in JSON, argv, events or logs. All journal commits and
outbox insertion precede acknowledgement or external effects.

**Request and replay digest domains (P7-02).** `request_digest` and `replay_digest` are
separate, domain-separated values; neither contains itself or the other. For a request
body `B`, let `B′` be RFC 8785 JCS of `B` with `request_digest`, `replay_digest`,
`signature`, `idempotency_key` and any operation-declared hash-exempt retry hint such as
`config.update.operation_id` removed:

```text
request_digest = SHA-256(B′)
replay_digest  = SHA-256(UTF-8(message_type) || B′)
```

The formula names are distinct domains even though neither adds a byte prefix to the
canonical body. `B′` is the RFC 8785 canonical body, not a pretty-printed or re-encoded
form. The excluded-field list travels with every readback and deduplication record,
together with both digest values; an operation that uses one value for both names the
formula and records the pairing, while the default is two values. This rule applies to
certificate, capability, enrollment-grant, dispatch-grant, binding, secret-transfer,
configuration and cancellation requests and to their readback records. No consumer may
recompute a digest over a body containing the digest being checked. A same-key retry
with a fresh outer request ID is the same replay identity; a changed body is
`DIGEST_MISMATCH` or `IDEMPOTENCY_KEY_REUSED`, never a new effect.

**Launch identity under LCR-1 (P7-01).** The launching foreman preallocates `launch_id`
and a nonce before admission. The L0 `LaunchCommitment` contains the immutable
`BriefInput`, `launch_id`, nonce and owner identity; its `input_digest` covers only those
L0 fields and explicitly excludes `dispatch_id`, `execution_key`, `input_digest` itself
and every signature. The supervisor validates and persists that commitment first, then
derives each identity exactly once:

```text
execution_key = SHA-256(UTF-8("cf.execution-key.v1\n") || launch_id || "\n" || input_digest)
dispatch_id   = "d-" || SHA-256(UTF-8("cf.dispatch-id.v1\n") || launch_id || "\n" || input_digest)
```

`LaunchInput` carries the commitment and the derived identities, but its `input_digest`
is the commitment's immutable value; it is never recomputed over the materialized launch
object. The construction order is content, then record, then envelope. A reader
recomputes the same values from the same commitment; a mismatch is `CONTRACT_INVALID` or
`LAUNCH_CONFLICT`. Searching for a digest fixed point is forbidden.

**Certificate and capability lifecycle.** The authority owns these routes. `expires_at`
is UTC for display; monotonic remaining lifetime governs enforcement. A certificate
renewal request names the observed `registration_generation` and never allocates a new
one; the Crier registrar owns the single increment on its separate registration-renewal
operation, with at most the configured 60-second overlap for in-flight reads, and revokes
the old serial for mutations immediately.
A failed live revocation check is `AUTHORITY_UNAVAILABLE`, never a cached allow.

|| Route / body version | Additional request fields | Durable result and errors |
||---|---|---|
|| `POST /v1/certificates/renew` / `authority.v1` | registration_id, expected_generation, csr_der, public_key, requested_expires_at | `{registration_id,registration_generation,certificate_der,expires_at,credential_refs,authority_seq}`; wrong generation `REGISTRATION_CONFLICT`, weak/replayed key `UNAUTHORIZED` |
|| `GET /v1/registrations/{id}` | none | registration metadata, certificate serials, registration generation, revocation state and assigned credential references; never private material |
|| `POST /v1/capabilities/issue` / `authority.v1` | capability_id, subject_id, project_id, operations:ID[1..32], resource_refs:EvidenceRef[1..128], owner_fence, expires_at | `{capability_id,capability_ref,token_sha256,scope,expires_at,transfer_id}`; scope widening `FORBIDDEN`, lifetime above parent `CAPABILITY_EXPIRY_INVALID` |
|| `GET /v1/capabilities/{id}` | none | `issued|active|revoked|expired`, scope, token hash, expiry and current authority sequence |
|| `POST /v1/capabilities/{id}/revoke` / `authority.v1` | expected_authority_seq, reason | `200 {state:revoked,authority_seq}` only after online denial readback; otherwise `503 REVOCATION_UNVERIFIED` |
|| `POST /v1/capabilities/exchange` / `authority.v1` | capability_ref, operation, node_id, registration_generation | metadata plus one-use `transfer_id`; the secret itself follows only the sealed-transfer protocol below |

The Gateway consumes session/inference capabilities only. CT-08 session delivery and
CT-19/CT-20 inference are its complete authority: it may validate a capability, create a
durable session/turn and return usage or typed inference errors. It cannot enroll a Bunker,
issue or consume a dispatch grant, allocate execution identity, launch a worker, acknowledge
Crier custody, infer a worker verdict, or settle a round. A gateway-observed reply remains
evidence to be returned through Crier, never Scheduler settlement.

**One-use dispatch grant.** Scheduler requests `POST /v1/dispatch-grants` on the manager
with body version `dispatch-grant.v1` and fields `grant_id`, `project_id`, `round_id`,
`run_id`, `corr_id`, `binding_generation`, `owner_fence`, `destination:{agent_id,
endpoint_digest}`, `admission_digest`, and `requested_expiry_s:integer[1,30]`. The manager
validates the active pointer, fence, admission digest and destination, then stores
`issued` with token hash and expiry before returning `{grant_id,grant_ref,token_sha256,
expires_at,active_digest,transfer_id}`. The token is delivered only through the control
broker's sealed-descriptor transfer to the Scheduler UID. Scheduler presents it to Crier
in the authorization header; neither the token nor its file path enters the CT-02 body.

Before custody, Crier calls `POST /v1/dispatch-grants/consume` with the same body version
and `grant_id`, `token_sha256`, `delivery_id`, `round_id`, `binding_generation`,
`active_digest`, and its own `operation_id`. The manager compares the token hash and all
bound fields, then atomically transitions `issued → consumed` and inserts Crier's delivery
outbox marker. Success returns `{state:consumed,grant_id,delivery_id,authority_seq}`;
mismatch is `GRANT_CONFLICT`, replay with a different delivery is `GRANT_REUSED`, expiry is
`GRANT_EXPIRED`, and authority/store outage is `503 GRANT_UNAVAILABLE` with no custody.
An identical consume replays the original delivery receipt. `GET /v1/dispatch-grants/{id}`
returns `issued|consumed|expired|revoked`, the bound delivery ID and digests, and resolves
a lost acknowledgement without issuing a second grant. Crier delivery failure after consume
leaves the grant consumed and the round in return/reconciliation, never a second launch.

**Participant binding (the normative III.M9.S2/S3 / F2/F11 contract).** The Factory
manager is the sole activation authority. Crier and Scheduler are participants: each
owns its own durable candidate, prepare receipt and commit/active receipt, but neither
may declare the factory binding active or admit work from a local observation. They expose
the same routes under their enrolled service origins: `POST /v1/factory/bindings/prepare`,
`POST /v1/factory/bindings/commit`, and `GET /v1/factory/bindings/{generation}`.
Their principal role permits only their own `participant_id` and assigned project.

The binding identity is the tuple
`(project_id,binding_generation,owner_fence,prepared_digest,active_digest)`;
`binding_generation` and `owner_fence` fence old routes, `prepared_digest` hashes the
canonical candidate/readiness record, and `active_digest` hashes the manager's committed
pointer plus that candidate. `binding.prepare.v1` contains `operation_id`, `project_id`,
`binding_generation`, `owner_fence`, `participant_id`,
`candidate_endpoint:{url,tls_spki}`, `readiness_ref`, `readiness_digest`, and
`idempotency_key`. The participant verifies a fresh authenticated probe, fsyncs a
non-routable candidate and its receipt, then returns
`{participant_id,operation_id,binding_generation,prepared_digest,state:prepared}`.
The manager retains both participant receipts and the probe evidence in its operation
journal. Same tuple and digest replay the original receipt; a changed tuple or digest
is `BINDING_CONFLICT` and cannot overwrite the candidate.

Only after both durable prepare receipts and repeated authenticated probes match does
the manager CAS its active pointer from N to N+1, fsync the pointer and journal, and
then emit `binding.commit.v1`. The commit contains
`operation_id`, `project_id`, `binding_generation`, `owner_fence`, `participant_id`,
`prepared_digest`, `active_digest`, `committed_at`, and `idempotency_key`. Each participant
must atomically activate only its matching candidate, fsync its active pointer and receipt,
and return `{participant_id,binding_generation,owner_fence,active_digest,state:active}`.
GET returns `candidate|active|superseded|absent`, the tuple digests, and durable
operation ID. A participant acknowledgement is not proof that the other participant
committed.

The active pointer CAS is the commit record: it is the manager's decision that N+1 is the
only candidate eligible for readback. Recovery always reads that pointer and operation
journal. If the manager has committed but one participant's acknowledgement is missing,
it replays the same commit tuple until both participant readbacks match; it never rolls
back to N. If the pointer CAS did not commit, recovery may delete only non-routable
candidates. A readback with a different generation, fence or digest is `BINDING_NOT_ACTIVE`
and blocks every new grant. Two different candidates for the same idempotency key are
`BINDING_CONFLICT`; duplicate identical prepare/commit calls replay the original receipt.
No timeout is interpreted as a negative acknowledgement or as permission to issue N+2.

| Durable observation after interruption | Manager repair action | Dispatch result |
|---|---|---|
| no prepare receipt, or only one participant prepared | retain operation; retry missing prepare or abort the uncommitted candidate | no active replacement; old route remains fenced/unavailable and no new grant |
| both prepare receipts, pointer CAS absent | verify tuple, then commit pointer or abort candidates; never activate locally | no dispatch until a single pointer decision is durable |
| pointer CAS committed; one participant is `prepared`/receipt missing | read pointer, replay the same `binding.commit.v1`, then verify both readbacks | `BINDING_NOT_ACTIVE` / fail closed until both match |
| both participants active with exact tuple and digest | record commit receipts and close operation | one dispatchable binding: the exact pointer tuple only |
| duplicate identical request | return the durable receipt without another effect | unchanged; at most one active binding |
| mismatched generation, fence, prepared or active digest | retain evidence, return `BINDING_CONFLICT` or `BINDING_NOT_ACTIVE` as applicable | no grant, no custody, no launch |

This table is independently checkable from the manager journal, the pointer file and both
participant GET readbacks. Admission is therefore the conjunction
`manager_pointer == participant_Crier_active == participant_Scheduler_active`, with exact
`generation`, `fence`, `prepared_digest` and `active_digest` equality; otherwise it is
false. [CT-26/28/29; F2/F11; III.M9.S2/S3]

**Protected secret resolution and Bunker transfer.** The control broker socket is
`/run/factory/broker/secrets.sock`, owned and used by the control-broker service under
`factory-control`, with a base owner-only mode and no other role entry. The node-broker
socket is `/run/factory/node-broker/secrets.sock`, owned by the node-broker UID, with a
base owner-only mode and the installer ACL `u:factory-control:rw-`; the foreman and
worker have no entry. Neither socket is mounted into a worker namespace. A local request is one JCS
line, at most 65536 bytes: `{schema_version:"secret-resolve.v1",request_id,corr_id,
credential_ref,operation,idempotency_key,request_digest}`. `request_digest` is the
Part I §1.9.10 domain-separated value over the body excluding itself, `replay_digest`,
`signature` and `idempotency_key`. SO_PEERCRED supplies the principal; a caller
principal field is forbidden. The broker validates the online assigned-reference list,
operation, registration generation and revocation state. Success returns metadata
`{schema_version,request_id,credential_ref,fingerprint,expires_at,scope}` plus exactly one
SCM_RIGHTS descriptor for a sealed memfd. The descriptor carries `F_SEAL_SEAL`,
`F_SEAL_SHRINK`, `F_SEAL_GROW` and `F_SEAL_WRITE`; JSON contains no secret bytes. Errors
are `UNAUTHORIZED`, `CAPABILITY_REVOKED`, `REFERENCE_UNKNOWN` and
`RESOLVER_UNAVAILABLE`, with no descriptor on failure.

A cross-host installation starts with `POST /v1/secret-transfers` on the control broker,
body version `secret-transfer.v1`, fields `transfer_id`, `credential_ref`, `node_id`,
`registration_generation`, `operation`, `expires_at`, and `idempotency_key`. The broker
stores one assigned one-use transfer and returns only its metadata. The enrolled node
broker claims that transfer over mutually authenticated TLS to
`POST /v1/secret-transfers/{id}/claim`, including `transfer_id`, `node_id`,
`registration_generation`, `request_digest`, and `idempotency_key`. The response travels
inside the authenticated encrypted channel, is placed directly into a sealed memfd by the
node broker, and is acknowledged as `{transfer_id,state:delivered,fingerprint,expires_at}`
without contents. Identical claim replays metadata and offers the same still-open local
descriptor; after descriptor loss or process restart, a consumed transfer returns
`TRANSFER_CONSUMED` and requires an explicitly linked replacement transfer. M1 then stages
the descriptor atomically with owner-only permissions and readback. Fanout creates one
independently scoped transfer per consumer; no broadcast descriptor or shared environment
variable exists.

**Mediated socket access under the four-UID profile (P7-04; D2=A).** Every protected
AF_UNIX socket uses an explicit POSIX ACL plus directory traversal; no shared
supplementary group and no world-writable socket is permitted. `$HOME` in the socket
defaults is `factory-control`'s HOME, `/var/lib/factory/control`. The canonical control
path is therefore
`/var/lib/factory/control/.local/state/factory/supervisor/control.sock`, owned by
`factory-control`. Its ancestors are owned by `factory-control` with owner rwx and a named
`factory-foreman` ACL entry of execute-only (`u:factory-foreman:--x`) on each directory
from `/var/lib/factory/control` through `supervisor/`; the directory list bit is not
granted, so the foreman can traverse but cannot enumerate. The socket itself is created
with umask 077, then receives `u:factory-foreman:rw-` before `listen(2)`; its base owner
mode remains owner-only and the effective access is owner plus that named UID. Startup
reads back `getfacl` and fails closed with `SOCKET_ACCESS_UNSUPPORTED` if ACLs are
unavailable, the mask is widened beyond the named entries, or any ancestor lacks
traversal. The socket is never recreated without re-applying and re-reading the ACL.

The node-broker socket `/run/factory/node-broker/secrets.sock` is owned by
`factory-node-broker` and grants only `factory-control` the installer ACL
`u:factory-control:rw-`; the control-broker socket is owned and used by
`factory-control` and grants no foreman or worker entry. `factory-foreman` has no ACL on
either secret socket. `factory-worker` has no ACL on any control, broker or peer socket
and no mount that contains one. Authentication is still SO_PEERCRED plus the live fence,
registration generation, role and exact operation; the ACL only makes the connect
possible. On restart the socket inode is recreated, the ACL is re-applied before accept,
and a missing ACL leaves readiness false. On role revocation the named ACL entry is
removed, the supervisor closes matching peer sessions and rejects the next request; a
reissued role requires a new ACL generation recorded in the readiness receipt.

A signed profile may instead select the preconnected-descriptor mode
(`execution.socket_access=preconnected-fd`): the trusted launcher creates the connection,
passes one close-on-exec end to the intended role, and the supervisor authenticates the
launcher-issued capability and exact launch identity. The descriptor is not inherited by
the worker, is closed on role exit and is invalid after restart. If neither a valid ACL
path nor a valid preconnected descriptor is available, readiness is false; there is no
implicit fallback from one mode to the other.

The signed `factory-adapter-capabilities.v1` artifact named by Part V is the required
resource registry. It contains `schema_version`, `registry_digest`, `release_lock_digest`,
and `adapters:[{adapter_id,version_digest,resources}]`. Each resource entry is
`{resource_type,json_schema,idempotent_verbs,discovery_verbs}`. Required resource types
are `host`, `bunker`, `credential`, `endpoint`, `binding`, `release` and `runtime`.
Their schemas respectively validate Capacity/host identity; Bunker image/count/profile;
CredentialRef and revocation state; Endpoint and probe; binding tuple and generation;
SignedArtifact and qualification receipt; execution mode, supervisor/harness digests,
UID/mount/cgroup/network effective state. An adapter result or Observation that does not
validate against the pinned resource schema is `CAPABILITY_SCHEMA_MISMATCH`; an absent
resource type is `CAPABILITY_UNSUPPORTED`, not a manager-side improvised object.

**One terminal reduction and settlement mapping.** Execution outcome, transport,
projection and settlement remain separate records. The following table is exhaustive for
the named failure branches; each branch has one accounting effect and no duplicate launch.

|| Observed branch | Execution/round outcome and required disposition |
||---|---|
|| input refused or native launcher proves `NEVER_ACCEPTED` | attempt `fail` with phase `launch`; one proven never-started reservation refund; no commit or board close |
|| native acceptance unknown, process existence unknown, or control dies before start acknowledgement | attempt `unknown`/`START_UNKNOWN`; reservation stays held, execution quarantined, no retry until native readback and fence; settlement `settled_unknown` |
|| worker exits 0 without a schema-valid durable result | `UNKNOWN_RESULT`, round `unknown`; exit status is not a third verdict and not success |
|| worker dies after result and evidence are fsynced | adopt the original result; replay outbox only; no native relaunch |
|| worker/control dies after native start but before durable evidence | `unknown`, quarantine and reconcile native/board/Git/memory side effects before any new attempt |
|| definitive execution or required gate failure | attempt `fail`; same-worker correction owns the task until terminal disposition or allowance/deadline exhaustion |
|| execution passes and publication definitively fails | execution remains `pass`, task/round `partial`; no settled success |
|| commit/push/gate verdict or remote readback is uncertain | task `unverified`, round `unverified`; no closeout and no inferred commit |
|| all required evidence is uniformly unverified and the reconciliation window closes without new execution | round `unverified`; `settled_unverified`, a dedicated terminal with no success counter and no fresh execution |
|| cancellation wins before start with proof | attempt `cancelled`; `settled_cancelled`; only the proven never-started reservation is refunded |
|| cancellation wins for a native run and quiescence is proven | attempt `cancelled`; `settled_cancelled`; capacity releases after quiescence and no later result replaces it |
|| start expired with no process (`EXPIRED_START`) | attempt `fail`; `settled_expired`; no worker credit |
|| start deadline expired but process existence is unknown | attempt `unknown`, quarantined; `settled_unknown` |
|| empty authorized task scope or zero allowance | `settled_empty` with consumed 0; no worker launch and no success counter |
|| required memory sync is pending after local commit | execution outcome is retained; CT-06 `awaiting_evidence`, internally `REPORTED_PENDING_MEMORY`; work may continue locally, next round is blocked |
|| backup coordinator is lost | recover the same barrier while valid; lease expiry or backup deadline makes the operation `ABORTED`, permanently aborts upload, holds writers, and can never become complete |

Task reduction uses `unknown` if any required outcome is unknown; otherwise `fail` if any
required outcome fails; otherwise `partial` when verified and unverified outcomes are
both present or publication is partial; otherwise `unverified` if every required evidence
is unverified; otherwise `pass` only when every criterion and required publication passes.
Wave reduction applies the same ordered rule to its tasks. Round reduction applies it to
waves, then preserves a `partial` caused by any publication/projection failure even if
execution hooks later pass. `stop_reason` explains why scheduling stopped and never
changes this outcome.

The internal-to-CT-06 mapping is fixed: `RETURNED` maps to `received`;
`PROJECTIONS_PENDING` and VII's `REPORTED_PENDING_MEMORY` map to `awaiting_evidence`
when memory/evidence is missing and to `postcheck_pending` when a required postcheck is
unfinished; `CLOSED` maps to exactly one of `settled_success`, `settled_failure`,
`settled_partial`, `settled_unverified`, `settled_empty`, `settled_cancelled`,
`settled_expired`, `settled_unknown` or `settled_verified_then_reopened` according to the
reduction; unresolved `UNKNOWN` maps to `settled_unknown`. `settled_unverified`,
`settled_empty`, `settled_cancelled`, `settled_expired`, `settled_unknown` and
`settled_verified_then_reopened` are distinct terminal outcomes; none is an alias for
failure or success, and none is inferred from process absence or a fresh execution.
Physical slots release only after process quiescence, independently of logical pending
state. Allowance is never replenished, and the next round remains blocked until a terminal
settlement revision. POST hooks use the pinned plan's 1..5 attempts, default five for
read-only POST verification, at 30-second intervals within the original deadline.
Exhaustion settles failure with `POSTCHECK_FAILED`; it does not leave an indefinite retry
loop. Late evidence or an authorized retry appends a new reconciliation revision keyed by
keyed by `(round_id,report_digest,settlement_revision)`, reruns only readback/hooks, and never
reruns work or changes the immutable execution outcome. The original settlement stands;
`revisions` increments and the closure outcome is `settled_verified_then_reopened` when
the late evidence changes completeness.

Every operation above emits `factory.telemetry.v1` under Part V §V.10 with its Factory
identity, durable source sequence and typed network failure. Read-only lookup success does
not emit a state-change event. `docs/handbook/contract-vectors.json` is the common fixture
source for enrollment, lost grant/consume replies, one-sided binding acknowledgement,
certificate renewal, secret assignment, failed launch, worker/control death, commit
uncertainty, postcheck exhaustion and late evidence; module prose does not fork those cases.

### 1.9.11 Enrollment identity and trust bootstrap

This subsection is the normative first-registration contract. It specializes §1.9.3 and
§1.9.3a for a fresh Bunker; it does not replace their offline operator-key, certificate,
nonce, revocation or authority-ledger rules. The authority is the only actor that may
issue a bootstrap grant or mint a Bunker principal. The Crier registrar is the only actor
that may admit `register.v1` and allocate `node_id` and `registration_generation`. The operator, provisioner,
Scheduler, Crier worker, Gateway and any other third party may relay or verify these
objects but may not mint either credential or identity.

The bootstrap grant is a single-use, signed `enrollment-grant.v1` reference bound to the
exact registration tuple `(registration_id, project_id, profile_id, operation_id)` and to
the Bunker's public key. The grant file contains a `credential_ref`, never inline secret
material; its authority-side record contains `grant_id`, `registration_id`,
`project_id`, `profile_id`, `operation_id`, `public_key`, `nonce`, `issued_at`,
`expires_at` and `issuer_key_id`. The reference is delivered through the protected
Bunker-control channel in a mode-0600 file and is deleted after successful consumption.
A grant is valid for one operation only and is never placed in argv, JSON, logs or a
worker environment. `profile_id` is the live spelling everywhere; `profile` is not an
alternate enrollment field. The `node_id` is allocated by Crier, not supplied by the
Bunker.

The `register.v1` enrollment request is a closed body with exactly these required
members: `registration_id`, `agent_id`, `project_id`, `operation_id`,
`expected_generation: UInt` (the first registration sends `0`), `profile_id`,
`public_identity {certificate_der, key_id}`, `capabilities` (unique, at least one),
`idempotency_key` and `request_digest`. The caller never supplies `generation`; the
registrar allocates `registration_generation=1` for the first accepted registration and
returns exactly
`{registration_id, node_id, registration_generation, expires_at, credential_ref}`.
`registration_id` is already durable before this request. Its identity is
`(registration_id, operation_id, expected_generation, request_digest)`, where the
generation component is the caller's request value, never a value the caller has not yet
received.

The first exchange is ordered and has one wire/version pair only:

1. The authority validates the offline operator signature, tuple, expiry, nonce and
   public-key proof, then atomically consumes the grant. Bad, expired or replayed grants,
   wrong project/profile, a CAS-miss `expected_generation`, invalid proof and unavailable
   authority fail before allocation.
2. The Crier registrar accepts the authenticated `cf2a.v1` envelope with the closed
   `register.v1` body at `POST /v1/factory/registrations` (CT-22). The first request
   carries `expected_generation=0`. The registrar performs a durable duplicate lookup on
   `(registration_id, operation_id)` and `request_digest` before any first-generation CAS:
   an existing accepted record returns its original `node_id`, `registration_generation`,
   `expires_at` and `credential_ref` bytes and reopens no allocation. Only when no record
   exists does it compare `expected_generation` to the durable generation, then atomically
   allocate exactly one `node_id` and `registration_generation=1`. CT-21's
   `credential.install` then installs the returned class-`crier` `credential_ref` for that
   node. No worker-class principal, child identity or second allocation is permitted. The
   registrar exposes that durable registration at the single read route
   `GET /v1/factory/registrations/{registration_id}`, returning
   `{registration_id, node_id, registration_generation, state, expires_at, credential_ref}`;
   it is distinct from the authority's certificate-metadata read `GET /v1/registrations/{id}` and
   never returns secret material.
3. The node resolves the returned reference through the broker, installs the credential,
   and performs a signed Crier bus read under `CF2A-CRIER-1`. Only a verified read proves
   membership and permits M9 admission; installing a file or receiving HTTP 200 does not.

The admitted identity is exactly the Bunker principal and its one `node_id`,
`registration_id`, `project_id`, `profile_id`, registration `generation`, public-key
fingerprint, Crier endpoint and class-`crier` credential reference. Its scope is the
bound project, profile and generation, plus the explicitly listed Crier operations;
it cannot access another project or generation. Worker execution inherits this already
admitted node identity through the node's custody channel. A worker or child process
never registers and cannot claim a worker-class principal: M9 refuses that class before
allocation or launch with `WORKER_IDENTITY_FORBIDDEN`. Round, wave, worker and attempt
IDs are execution identities, not enrollment identities.

Failure is fail-closed and has no hidden allocation. A bad/expired/replayed grant,
wrong project/profile, a CAS-miss `expected_generation`, wrong key or failed authority
validation produces `ENROLLMENT_FAILED`; it allocates no durable `node_id`, registration
or credential.
A Crier registration refusal is also `ENROLLMENT_FAILED` with no durable identity. A
signed-read failure after the registration and credential are durably present produces
`DEGRADED`, closes M9 schedulability and retains the one allocated identity for
readback/recovery; it is not a second enrollment opportunity. Loss or removal of a
Bunker fences and revokes the identity and ends in `REMOVED` only after the revocation
and negative resource probe are recorded. A lost reply is not a new enrollment. Recovery
performs the durable duplicate lookup by `(registration_id, operation_id)` and
`request_digest`; if the accepted record exists it reads back the existing
`{registration_id,node_id,registration_generation,expires_at,credential_ref}` and resumes
the missing CT-21/read-proof step, otherwise it replays the original request bytes with
`expected_generation=0`. A first registration never resends an observed generation `1`
as `expected_generation`; that value belongs only to a separate certificate-renewal or
reissue operation, which names the observed generation in its own request type.

The idempotency tuple is `(registration_id, operation_id, expected_generation)` together
with the canonical request digest, where `expected_generation` is the caller's request
value. An exact repeat of the same tuple and digest returns the original `node_id`,
`registration_id`, registration generation and credential reference and performs no
allocation or installation. A changed tuple or request digest returns `REGISTRATION_CONFLICT`
(compare-and-swap refusal), and the registrar does not mutate state. If the reply is lost, the authority or Crier reads
back `GET /v1/factory/registrations/{registration_id}` and resumes the missing CT-21/read-proof
step; it never allocates a second identity.

| Deterministic state | Durable fact | Next action |
|---|---|---|
| `GRANT_READY` | exact tuple and one-use reference are valid | consume once; no identity yet |
| `ENROLLMENT_FAILED` | validation or registration failed before allocation | retain failure; repair trust/input and retry the same operation |
| `ENROLLED` | one node identity and class-`crier` reference are durable | install reference and prove signed read |
| `DEGRADED` | identity exists but signed read is unproven | no admission; read back and retry proof, never allocate |
| `VERIFIED` | identity, credential and signed read all match | M9 may admit the node |
| `REMOVED` | identity fenced/revoked and negative probe recorded | no reuse; replacement gets a new generation |

The hand-checkable cases are `CV-P5G-09-A` through `CV-P5G-09-E` in
`docs/handbook/contract-vectors.json`. They are the sole normative vector source for
fresh accept, exact repeat, conflicting generation, expired grant and worker-class
refusal. [CT-21/22; M1 §§14–15, 17.1–17.2; M9 §§15–16; M10 §15; VII §13]

ch:trace row=P5G-09 spec=docs/handbook/parts/I-system-arrangement.md#section-1911-enrollment-identity-and-trust-bootstrap wave=none:serial test=docs/handbook/contract-vectors.json::CV-P5G-09-A..E doc=docs/handbook/chapters/M1-provisioning.md prompt=none:worker-owned evidence=docs/handbook/contract-vectors.json witness=docs/handbook/contract-vectors.json verdict=none:foreman-runs-gitreins commit=none memory=none:foreman-writes
STATUS: partial
TIER: T1
EVIDENCE: docs/handbook/contract-vectors.json

ch:trace row=P5G-06 spec=docs/handbook/OUTLINE.md#part-iii--modules wave=none:serial-worker test=bash tests/selftest.sh doc=docs/handbook/parts/I-system-arrangement.md evidence=none:handbook-specification-no-live-binding-runtime witness=none:repository-local-spec-only verdict=none:foreman-runs-gitreins commit=none:worker-commit memory=none:foreman-writes
STATUS: complete
TIER: T0
EVIDENCE: docs/handbook/parts/I-system-arrangement.md and commit recorded by the foreman

## 1.10 The contract surface, as a count

The canonical register contains 32 rows: `CT-01`…`CT-23`, the foreman-return leg
`CT-06R`, the seven manager contracts `CT-24`…`CT-30`, and `CT-31` — the M13
chat-gateway config envelope — registered as SPEC-DERIVED with its
`docs/SYSTEM-MODEL.yaml` registration pending. Current implementation
coverage remains separate from this target count: historic transport coverage
appears under each model contract's legacy_coverage. All target wires remain
UNVERIFIED until the versioned target contract is exercised; a legacy PROVEN
transport cannot certify a new schema. Auxiliary boundary_edges are additional
legs of named canonical contracts, not new contract IDs. The target model has
33 component responsibilities including external peers; captions must derive this
count rather than retaining the former 27/28-box scope, and while CT-31 is outside
the model the map and its generated captions legitimately continue to derive their
contract count from `docs/SYSTEM-MODEL.yaml`. Wave C owns the out-of-scope
BOOK.yaml caption and rendered figure updates.

## 1.11 P5-A finding disposition and issue handoff

These entries specify target fixes, not implemented or live-verified behavior.
The owner accepts the combined issue after all waves; explicit decision slots
remain visible at their fail-closed defaults.

| Finding | Normative resolution |
|---|---|
| P5-A-01 | §1.9.2 transactional records, fsync, indexes, corruption and migration |
| P5-A-02 | §1.9.3/3a independent authority, resource-side broker and epoch protocol |
| P5-A-03 | F2.0 cold bootstrap, first administrator and generation one |
| P5-A-04 | §1.9.1 cf2a.v1/factory.v1 layering, routes, types and errors |
| P5-A-05 | §1.9.4 prepared participants, committed pointer and dispatch grants |
| P5-A-06 | F15.1 ordered barriers, consistency marker and post-backup revocation |
| P5-A-07 | §1.9.3 certificate principal, role scopes and recovery enrollment |
| P5-A-08 | §1.9.4 full transition relation and cancel/irreversible CAS |
| P5-A-09 | §1.9.5 CLI JSON protocol, capabilities, effect discovery and retries |
| P5-A-10 | §1.9.5 integer resource units, first-fit ordering and atomic reservation |
| P5-A-11 | §1.9.1 one generation, proposal import and durable active-edition publication |
| P5-A-12 | §1.6 concrete topology/volume/network profiles; A-RELEASE pin decision slot |
| P5-A-13 | Part V shared-Git choice applied to overview, arrangement, F3 and model |
| P5-A-14 | §1.9.9 awaiting_evidence and controller-custody deadline |
| P5-A-15 | §1.9.6 exact Git ref CAS, operation marker and claim vocabulary |
| P5-A-16 | F8.1 execution controls, checkpoint, quiescence/fenced_unknown and resume |
| P5-A-17 | §1.9.9 provisional versus final settlement and postcheck retry |
| P5-A-18 | §1.9.6 CT-05 worker brief; CT-01 lane_seed extension |
| P5-A-19 | §1.9.6 round-admission.v1, legacy translation and fixed authorization set |
| P5-A-20 | §1.9.7 / F5 mode-specific destination/tree proof and gate invalidation |
| P5-A-21 | §1.9.7 / F12 GitLab project-token lifecycle and A-GITLAB enrollment |
| P5-A-22 | §1.9.7 online attenuated capability, expiry, revocation and denial probe |
| P5-A-23 | §1.9.8 / F6 retention holds and delete-versus-acquire CAS |
| P5-A-24 | §1.9.8 / F13 compatibility set, rollout order and migration recovery |
| P5-A-25 | F16.1 required policy, target snapshot and aggregate truth table |
| P5-A-26 | SYSTEM-MODEL canonical CT-19–CT-30, manager and external provider legs |
| P5-A-27 | SYSTEM-MODEL target steps separated from legacy_steps; subflows registered |
| P5-A-28 | Explicit model host ownership; resident execution versus telemetry gateway |
| P5-A-29 | §1.3.5 GUARD responsibility and mandatory fail-closed production posture |
| P5-A-30 | Model-derived caption contract fixed; BOOK.yaml/rendered caption remains wave-C handoff |
| P5-A-31 | Sequential §1.6–§1.10 and CT-24–CT-30 signposts; regeneration release marker |
| P5-A-32 | Part 0 authority/target revision and model precedence; SPEC_CONFLICT refusal |
| P5-A-33 | §1.9.9 / F7/F14 live authenticated progress, sequence, freshness and owners |

Wave C must render boundary_edges and explicit dual-instance/external host labels,
retain target-only sequence figures, and derive the caption from view_contract.
Wave B's contract/settings/work-derivation edits must retain the selected
cf2a.v1/factory.v1/round-admission.v1 vocabulary and CT-05 worker-brief identity;
contradictory legacy cards are not alternative formats. These cross-wave files
are outside wave A's fence, so this handoff does not claim them corrected.

## 1.12 Observability schemas and health semantics (P5G-29)

Actor: The operator reads component surfaces; the scheduler contract lists health, live, status, events and metrics routes [docs/contracts/scheduler.md:11-20], Crier exposes `/health` [docs/contracts/crier.md:16-17], and the proxy contract lists `/api/health` [docs/contracts/nine-router.md:11-17]. The local Crier connection check emits a `bus_health` row [scripts/bunker-crier-connect.sh:64-75]. These are distinct surfaces, not a single aggregate health proof. Source-tree revision `96eeac58e9758eba77a4c795216addb263c3859f` pins the repository documentation and scripts cited here, not the versions deployed elsewhere.

Data shape: For the **target manager**, CT-30 defines event readout `{event_version, event_id, event_type, scope, payload}` or metric readout `{metric_schema_version, samples, observed_at}` [docs/handbook/parts/IV-contract-register.md:147-152]. The full target event carries `event_version`, `event_id`, `event_type`, `occurred_at`, `source`, scoped `project_id`, `generation`, applicable `operation_id`, and type-specific `payload` [docs/handbook/parts/V-settings.md:135-148]; each metric sample carries `metric_schema_version`, `metric_name`, `metric_type`, `unit`, bounded `labels`, `value` or `unknown`, `observed_at`, `collection_state`, and applicable `reset_at`/`start_time` [docs/handbook/parts/V-settings.md:187-203]. TARGET-UNIMPLEMENTED: these target manager schemas and their producers are not established as implemented by the repository-local evidence here; the cited scheduler and proxy contract pages list routes, not response schemas [docs/contracts/scheduler.md:11-20; docs/contracts/nine-router.md:9-17]. Do not treat the manager schema as the wire shape of those services.

Ordering: First establish process/transport liveness; then establish readiness through the actual authenticated, authorized operation or application behavior; finally examine each required component's scope and freshness rather than promoting one component's success to system readiness. This is the interpretation rule in §1.5, not a claim that every route enforces that sequence [docs/handbook/parts/I-system-arrangement.md:769-793]. The Hermes installer checks `/api/status` for HTTP 200 [scripts/harness/install-hermes.sh:314-316]; that response alone is not project readiness [docs/handbook/parts/I-system-arrangement.md:793-793].

Failure behavior: The Crier check reports non-200, including `000`, as a bad `bus_health` row [scripts/bunker-crier-connect.sh:70-75]. In the target contract a missing metric sample is unknown, not zero, and an absent readiness probe is unknown [docs/handbook/parts/V-settings.md:193-203]; absent or malformed required event fields cannot establish a conforming target event [docs/handbook/parts/V-settings.md:135-138]. TARGET-UNIMPLEMENTED: a shared cross-producer validator and a universal missing-field response are not established by these sources. Preserve missing or absent producer evidence as unknown; do not invent a healthy value.

Recovery rule: When any health surface disagrees with reality, distrust the summary and re-prove the affected operation with scoped, fresh end-to-end readback before restoring readiness; liveness alone is insufficient [docs/handbook/parts/VI-failure-risk.md:67-67; docs/handbook/parts/I-system-arrangement.md:793-793].

**Deterministic artifact — Crier probe decision table** [scripts/bunker-crier-connect.sh:70-75]:

| Observed HTTP code | `bus_health` row |
|---|---|
| `200` | `ok` |
| any other code or empty result (`000`) | `bad` |

Validate the two source branches from the repository root with `grep -nE '200\) ok "bus_health"|\*\)   bad "bus_health"' scripts/bunker-crier-connect.sh`; observed exit code: `0`. This validates branch presence, not live service readiness.
