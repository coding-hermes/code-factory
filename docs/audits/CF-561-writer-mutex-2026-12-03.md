# CF-561 — who holds the writer mutex (census, 2026-12-03)

Row: CF-561 — control-host worker dispatch is dead while the gateway session store contends.

This artifact re-measures the row's claim at the 2026-12-03 tip and adds the one piece the
2026-12-02 note did not have: **which in-process writer holds the mutex while
`session.create` gives up.**

Capture window: 2026-12-03 11:23Z–12:42Z (host clock -05), host `karaHermes-mde-7840hs`.

## 1. The store has not been reclaimed

| measurement | bytes | source |
|---|---|---|
| `state.db` at 2026-12-02 22:26Z (row note) | 59,154,636,800 | CF-561 foreman_note |
| `state.db` at 2026-12-03 12:31Z | 59,154,636,800 | `stat -c %s ~/.hermes/state.db` |
| `state.db` at 2026-12-03 12:47Z (instrument record) | 59,154,636,800 | `~/.hermes/logs/code-factory-dispatch-probe.jsonl` |
| `state.db-wal` 2026-12-02 22:26Z | 373,140,192 | row note |
| `state.db-wal` 2026-12-03 12:47Z | 270,098,992 | instrument record |

The store is byte-identical across ~14 h: AC2's reclaim has not happened. Only the WAL moved.

## 2. Three spawn forms, all refused

| form | at | rc | answer |
|---|---|---|---|
| `hermes chat -q … -s coding-hermes-worker -Q` | 12:29:56Z | 1 | `Gateway did not answer session.create` |
| `hermes -z '…'` (no skill preload) | 12:36:02Z | 1 | `Gateway connection failed; no local fallback` |
| `scripts/dispatch_probe.py` (sanctioned instrument) | 12:47:37Z | 1 | `storage_unavailable`, 51.3 s elapsed |

The bare form failing rules out the skill-preload path as the cause: the refusal is at
session creation on the gateway, not in the worker transport.

## 3. Holder census — 69 events, two dominant holders

Parsed from `~/.hermes/logs/errors.log*` lines of the form
`in-process writer mutex unavailable within write patience … held by thread … (held for Ns)`.

| holder site | events | hold range |
|---|---|---|
| `routing:SQLiteRoutingRepository.replace_routing_entries` | 24 | 1.3 s – **46.1 s** |
| `messages:_execute_transcript_write` | 21 | 0.8 s – 7.1 s |
| `coordination:…refresh_turn_lease` / `refresh_compression_lock` | 8 | 0.0 s – 0.2 s |
| `sessions:_write_model_config_patch`, `touch_session_activity`, others | 16 | ≤ 0.5 s |

Longest observed hold: **46.1 s at 06:29:39 -05**, immediately preceded by a 15.8 s hold of the
same site at 06:29:08.

## 4. Mechanism

`persistence/sqlite/gateway/routing.py:113-130` — `replace_routing_entries()` rebuilds the whole
scope inside the single global writer mutex:

```
DELETE FROM gateway_routing WHERE scope = ?
executemany(INSERT … )      # one row per route
SELECT session_key FROM gateway_routing WHERE scope = ?
```

On a 59 GB store with an 85 %-full filesystem that write is slow, and every other writer —
including `session.create` admission — waits behind it. The mutex patience of the admission path
is shorter than a routing rewrite, so admission fails while a rewrite is in flight.

This is **not** a foreign SQLite writer and not evidence of store corruption; the log line says so
explicitly ("Not a foreign SQLite writer; the refused write is retried or deferred by its caller").

## 5. Instrument caveat (owned by CF-565)

The scheduled runs of `scripts/dispatch_probe.py` at 23:23Z, 05:23Z and 11:23Z each record
`rc=127, answer="hermes not found on PATH"` — a cron-environment PATH artifact. Those records
cannot distinguish "gateway refused" from "instrument could not find its own binary". CF-565
already owns that defect; this artifact only cites it.

## 6. What this does not establish

- No reclaim, rotation or gateway restart was performed: both are service-affecting writes on the
  shared control host and stay owner-gated under CF-561 AC2.
- The `replace_routing_entries` cost was measured as *mutex hold time*, not profiled per statement;
  the DELETE/INSERT split has not been timed separately.

## Recommendation (not applied)

1. AC2 reclaim of the store (owner-gated) — unchanged prerequisite.
2. Upstream (`hermes-agent`): stop holding the global writer mutex across a whole-scope routing
   rebuild — diff the scope (`upsert_routing_entry` already exists) or move the rebuild off the
   request path. Requires a gateway restart, so it is owner-gated too.
