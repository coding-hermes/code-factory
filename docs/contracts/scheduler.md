# scheduler — control-plane API (contract page)

## Role

The coding-hermes fleet scheduler: decides whose turn it is, renders the directive, dispatches
the tick over the bus, and awaits the reply. It is the consumer of every result envelope this
repo's nodes produce (`docs/REPOSITORIES.md`, `scheduler` row).

## Routes or commands

HTTP API, default listen `127.0.0.1:9090` (`cmd/schedulerd/main.go:106`; override
`SCHEDULER_LISTEN`/`--listen`). Route table registered in `internal/api/server.go:293-382`
(`Handler()`): `/api/v1/health`, `/api/v1/live`, `/api/v1/status`, `/api/v1/config`,
`/api/v1/projects` + `/api/v1/projects/{name}` (PUT, full object), `/api/v1/wakes`,
`/api/v1/hooks[/{id}|/plan|/reload]`, `/api/v1/lanes[/tree]`, `/api/v1/links[...]`,
`/api/v1/cadence`, `/api/v1/namespaces[/{id}]`, `/api/v1/groups[/{id}]`, `/api/v1/templates[/{id}]`,
`/api/v1/ticks[/{id}]`, `/api/v1/evaluate`, `/api/v1/pause`, `/api/v1/resume`, `/api/v1/events[+`/stream`],
`/api/v1/observatory[/stream]`, `/api/v1/gateway-errors`, `/api/v1/queue`, `/api/v1/openapi.json`,
`/api/v1/metrics`, `/api/v1/features[/prune-candidates]`, `/api/v1/peers[/{id}]`,
`/api/v1/agents[/{name}]`, `/api/v1/federation/{query,catalogue}`, `/api/v1/cooldown/residue`.

## Auth

Mutation gate, not a login system (`internal/api/auth.go:14-57`, SCHED-GAP-1602): reads are
open; every mutating route requires ONE shared operator credential, accepted as HTTP Basic,
`Authorization: Bearer <token>`, or the raw `X-Operator-Token` header (`auth.go:138-148, 187-204`).
Credential sources here: `SCHEDULER_OPERATOR_TOKEN`, or read from schedulerd's
`/proc/<pid>/environ` (`scripts/configure_family.py:146-166`; `scripts/add_family_lanes.py:37-56,
79` sends `Authorization: Bearer`). Fail-closed: no configured credential ⇒ mutations refused
503 before any handler runs (`internal/api/auth_gate.go:10-14, 52`). Every decision writes an
`api.auth` events row (allowed INFO, refusals MEDIUM).

## Failure codes

- Error body shape: `{"error": "<msg>"}` (`internal/api/server_helpers.go:78-80`).
- `405` non-GET on GET-only reads (e.g. `server.go`, `health` handler).
- `401` missing/invalid operator credential on a mutation, with `X-Operator-Auth: required`
  and (basic mode) `WWW-Authenticate: Basic realm="scheduler operator"`
  (`internal/api/auth_gate.go:77-86`; writer `internal/api/auth.go:214-220`).
- `503` authOff fail-closed misconfiguration arm (`internal/api/auth_gate.go:52, 79-83`).
- `504` a heavy read that outlives its per-request deadline, naming the stalled helper
  (`internal/api/server_helpers.go:157-183`).
- `500` with the error text on store failure (`internal/api/gateway_errors.go:56-58`).
- Auth outcome vocabulary in audit rows (SCHED-GAP-1619, `internal/api/auth.go:73-82`):
  `allowed`, `refused-unauthenticated`, `refused-bad-credential`, `refused-no-credential`.

## Result handling (the half this repo's envelope must satisfy)

- Correlation order: `in_reply_to` first, then `corr_id`, then the original dispatch echoed
  inside `task` (string or object) — `internal/scheduler/dispatch_leg.go:693-729`
  (`correlateDispatchReply`).
- Verdict: boolean `ok` is the verdict; `status` (`completed`/`failed`/`refused`) is validated
  against it, never read instead of it (CF-355). `ok:true` with status absent or `completed`
  succeeds; `ok:false` is a failure with the reason from `error_b64` (decoded) first, then
  plain `error` first among `error`/`err`/`reply`/`text`/`message`, then a named default —
  unless `status:"completed"` contradicts it; `ok:true` with `status:"failed"`/`"refused"` is
  a named refusal; no boolean `ok`: `completed` is refused (completed requires `ok:true`),
  `failed`/`refused` is a FAIL with the reason, anything else is refused — absence never
  reads as success; the node's own words reach the tick via `reply_b64` (reply text below) —
  `dispatch_leg.go:731-776` (`dispatchReplyVerdict`, `dispatchReplyStatuses`).
- Reply text: `reply_b64` decoded first, then `reply`/`answer`/`text`/`message`/`output`,
  else the whole payload as JSON — `dispatch_leg.go:805-817` (`dispatchReplyText`).
- Expiry sentence: `no correlated reply for corr=<corr> (message=<id>) within <budget>` —
  `dispatch_leg.go:390`.

## Failure/contract source

- Routes: `internal/api/server.go:293-382`.
- Auth: `internal/api/auth.go` (SCHED-GAP-1602) + `internal/api/auth_gate.go` (SCHED-GAP-1602/1619).
- Result handling: `internal/scheduler/dispatch_leg.go:380-504, 693-839`.

## Code-factory dependents

- `scripts/configure_family.py:52` (API base `http://127.0.0.1:9090`), `:146-166` (operator
  token from env or `/proc/<pid>/environ`), `:361` (POST `/api/v1/projects`), `:373`
  (PUT `/api/v1/projects/<name>`).
- `scripts/add_family_lanes.py:12` (same default API base), `:102` (project path),
  `:160-184` (GET project / POST `/api/v1/projects` with Bearer token).
- `specs/ENVELOPE.md` §Result, §ok is the verdict, §Correlation semantics — the scheduler's
  reading of `ok`, `in_reply_to`, `corr_id` and `reply_b64` is the envelope's consumer side.

## Measured against

`~/coding-hermes-scheduler/coding-herms-scheduler` (repo `coding-hermes/scheduler`),
origin/main at `9c9f0fa289ac9d5ae7894553ba83b1bb1b629edb` (commit date 2026-11-30
04:45:31 -0500). CF-536 re-derived every scheduler citation on this page at that tip;
the previous stamp (`f5fbe321b00a5bda2bc627236ad06497c990bd28`, measured 2026-11-22)
predated the CF-355 verdict-mapping landing, so its `dispatch_leg.go` line numbers were
stale.

measured against 444d24341fe32a59f517783ff6ba38f02620f63a on 2026-12-01 (UTC); the
scheduler files defining every citation on this page are byte-identical between
9c9f0fa (2026-11-30) and this tip.

Handbook mapping: evidence for I.5 (contract register) and I.9 (services described only from
the client side) per `docs/handbook/OUTLINE.md:46,50-52`.
