# CF-561 — dispatch recurrence instrument and the measured fault

Chapter: **III.M2** (dispatch) / flow **F1** (dispatch and settlement). This document
records the instrument CF-561 AC3 asks for, the measurements taken on 2026-12-02, and
the two legs of the row that remain owner-gated.

## What this row is about

Every lane in this family dispatches work by spawning a one-shot agent
(`hermes -z …` / `hermes chat -q …`). When the gateway cannot create a session, that
spawn returns a refusal and the worker log stays empty. Nothing in this repository
measured that, so a dead dispatch path looked exactly like a quiet tick: no worker, no
diff, no error on any surface a foreman reads.

## Measured state, 2026-12-02 22:20–22:30Z

| Measurement | Value | Command |
| --- | --- | --- |
| Gateway health | `{"status": "ok", "platform": "hermes-agent", "version": "0.23.5"}` | gateway health endpoint |
| Session store | `59,154,636,800` bytes (59.15 GB) | `stat -c %s ~/.hermes/state.db` |
| Store WAL at 22:26:40Z | `373,140,192` bytes | recorded by the probe |
| Store WAL at 22:27:42Z | `398,383,432` bytes | recorded by the probe |
| Bare one-shot spawn | `rc=1`, `Gateway connection failed; no local fallback`, 42.8 s | `python3 scripts/dispatch_probe.py --timeout 60` |
| Bare spawn with output redirected | `rc=124`, zero bytes, 120 s | same probe under a 120 s bound |

The gateway's own session-control log carries the cause in one line:

```
WARNING gateway.session_controls: session.create storage failure for profile=default
session_id=None: database is locked (in-process state.db writer mutex exceeded write patience)
```

So the health endpoint is green while admission is unavailable: `ok` measures the
process, not the store. That asymmetry is why a status check was never able to catch
this fault.

The WAL grew 24 MB in the two minutes between the two probe runs, which is what
"contends" means here — the store is not idle-bloated, it is actively churning.

A second shape matters for any future probe: with output redirected to a file the spawn
hung to the timeout and returned nothing, while the piped form of the same command
answered the refusal in seconds. A probe that reads an empty result as "slow model"
will record a wedged admission path as healthy.

## The instrument

`scripts/dispatch_probe.py` runs one bare spawn, classifies the result, appends a dated
JSONL record, and exits non-zero on anything but a real answer.

| Leg | How it is produced | Expected |
| --- | --- | --- |
| green | the live gateway answers | `outcome: ok`, exit 0 |
| red | `--stub-refusal` points the probe at a stub `hermes` that reproduces the refusal class | `outcome: refused`, red control PASS |
| timeout | child returns nothing inside the bound | `outcome: timeout` — never `ok` |

Classification requires **both** `rc == 0` and answer text; a zero-byte success is
`no_answer`, not a pass. Records go to `~/.hermes/logs/code-factory-dispatch-probe.jsonl`
(gitignored by location, so the schedule cannot dirty the checkout), and each record
carries the store and WAL byte sizes, which is the before/after measurement AC2 needs.

Schedule installed on the control host (every 6 hours, off the minute marks the other
entries use):

```
23 */6 * * * cd ~/code-factory && python3 scripts/dispatch_probe.py >> ~/.hermes/logs/code-factory-dispatch-probe.cron.log 2>&1 # CF-561 dispatch recurrence instrument
```

(home prefix elided in this line per the publication-path gate; the installed entry
carries the absolute path)

## Both runs, this tick

```
$ python3 scripts/dispatch_probe.py --timeout 60
{"rc": 1, "outcome": "refused", "elapsed_s": 42.8,
 "answer": "Error: Gateway connection failed; no local fallback",
 "store_bytes": {"state.db": 59154636800, "state.db-wal": 373140192}}
EXIT=1

$ python3 scripts/dispatch_probe.py --stub-refusal --timeout 20
{"rc": 1, "outcome": "refused", "mode": "red-control",
 "answer": "Error: Gateway connection failed; no local fallback"}
RED CONTROL: PASS — the probe reports the refusal class
EXIT=0
```

The red control here is a stub that reproduces the refusal class; it is **not** a
stopped live gateway. Stopping the gateway on the control host is owner-gated, so that
variant of the AC3 control remains unrun and is recorded as such rather than claimed.

## What is not done, and why

- **AC1** requires a bare spawn to exit 0 at the fix tip. It cannot: the store is
  59.15 GB and admission is refused now. This tick binds no green-spawn proof.
- **AC2** requires a named remediation with before/after measurements. The remediation
  is a store reclaim on the control host (checkpoint/vacuum of `~/.hermes/state.db`,
  with the gateway's sessions drained). It is a heavyweight, service-affecting write on
  the box every lane shares, so it is owner-gated for an unattended tick. The single
  command that unblocks this row is the owner's reclaim run; the probe's records above
  are the "before" side of the measurement and the same probe supplies the "after".

The instrument is landed so the next tick closes AC1/AC2 against measurements rather
than against a remembered report.
