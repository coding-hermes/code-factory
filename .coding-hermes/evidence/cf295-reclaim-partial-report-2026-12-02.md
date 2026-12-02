# CF-295 reproduction — reclaim_disk partial-delete with no report

Measured 2026-12-02T15:2xZ by lane `code-factory-ops-2026-12-02-14-55-07` at published tip
`gh/main = 4427c9295e768cb9251567396a11b0e859953731`, in a detached scratch worktree of that
exact ref (`~/.hermes/cache/scratch/cf-ops-2026-12-02-14-55-07`), ruff/tooling untouched.
Absolute home paths below are rendered as `~` per the publish-gate rule; the raw captures live
outside the worktree in `~/.hermes/cache/scratch/cf295-run{,.2}.{out,err}`.

## Arm 4 (gate arm) — PASS at this tip

    $ python3 scripts/reclaim_disk.py targets --help
    usage: reclaim_disk.py targets [-h]

    options:
      -h, --help  show this help message and exit
    rc=0

## Arm 1 — a mid-run error still loses the report (DEFECT LIVE)

Fixture `~/.hermes/cache/scratch/cf295-fixture` (all mtimes forced to 2026-11-01, TTL 0 so every
job dir is expired):

    .node/jobs/job1/a.txt      (1 file, readable)
    .node/jobs/job2/b.txt      (1 file, readable)
    .node/jobs/job2/locked/    (chmod 000 — iterating it raises EACCES)
    .cache/pip/                (empty build cache)

    $ python3 scripts/reclaim_disk.py run --root ~/.hermes/cache/scratch/cf295-fixture \
        --job-ttl-hours 0 --cache-ttl-hours 0 --json
    rc=2
    --stdout-- (empty)
    --stderr--
    reclaim: [Errno 13] Permission denied: '.../.node/jobs/job2/locked'

State after the run (`find ~/.hermes/cache/scratch/cf295-fixture -maxdepth 4`):

    .  .cache  .node  .node/jobs  .node/jobs/job2  .node/jobs/job2/locked

`job1` (with `a.txt`) and `job2/b.txt` were DELETED before the abort, yet stdout carries no JSON
document, no per-entry line, and no record of either deletion. Acceptance arm 1 ("a mid-run error
still emits the JSON with what was and was not deleted") is unmet.

Cause (read from the tip's source, `scripts/reclaim_disk.py`): `remove()` calls
`path.iterdir()` / `path.stat()` / `path.unlink()` with no per-entry `try/except` (lines 121-133);
the first `OSError` unwinds out of `reclaim()`, and `main()` catches it at lines 198-204, prints one
stderr line and returns 2 — before the entry loop (205) and the `--json` dump (221) ever run.

## Arm 2 — reclaimed_bytes counts a tree it reports as kept (DEFECT LIVE)

Fixture `~/.hermes/cache/scratch/cf295-fixture2`: `.node/jobs/job3/` holding `x.txt` (16 bytes,
old mtime) plus a symlink `s -> /etc/passwd` (refused by `safety_reason`).

    $ python3 scripts/reclaim_disk.py run --root ~/.hermes/cache/scratch/cf295-fixture2 \
        --job-ttl-hours 0 --cache-ttl-hours 0 --json
    rc=0
      skip  .node/jobs/job3/s — symlink not followed
      keep  .node/jobs/job3 — 0.0 MB freed from .../.node/jobs/job3 (children refused — job dir expired (759.4h > TTL 0h))
    {"reclaimed_bytes": 16, "reclaimed_mib": 0.0, ..., "entries": [ ..., {"name": ".node/jobs/job3",
      "bytes": 16, "action": "kept", "reason": "children refused — job dir expired (759.4h > TTL 0h)"}]}

After the run `ls -la ~/.hermes/cache/scratch/cf295-fixture2/.node/jobs/job3` shows only the
symlink `s`: `x.txt` is gone, the entry says `kept`, and `reclaimed_bytes` (16) is exactly that
tree's deleted-child bytes. So the headline byte figure counts bytes removed from a tree the same
document reports as kept, and the human line beside it says "0.0 MB freed" — a status/byte
contradiction inside one report.

Unit divergence is still in the source at this tip: the human line divides by `1000000` and calls
the result "MB" (line 217) while the JSON divides by `1048576` and calls it `reclaimed_mib`
(line 177) — two units in one output pair (acceptance arm 2's "one unit is used in both outputs").

## Arm 3 — no committed fixture proves any of this (UNMEASURED, not passing)

`tests/` contains no unreadable-cache fixture for the tool; the reproduction above is scratch-only
and is not a test. Arm 3 stays unmet until a committed fixture asserts the partial report.

## Acceptance status

| arm | status |
|-----|--------|
| 1 mid-run error still emits JSON | FAIL (live reproduction above) |
| 2 reclaimed_bytes counts only removed bytes, one unit | FAIL (kept-tree bytes counted; 1e6 vs 1048576) |
| 3 fixture with one unreadable cache proves partial report | UNMEASURED — no committed fixture |
| 4 gate arm `targets --help` | PASS (quoted above) |

Row kept pending. Bounded fix for the next fire (all inside `scripts/reclaim_disk.py` plus one
test): make `remove()` catch `OSError` per child and record `skipped:unreadable`; sum
`reclaimed_bytes` only over `action == "reaped"` entries (a partially removed tree must record its
removed children individually rather than a "kept" total); use one divisor in both outputs; add the
unreadable-cache fixture in `tests/test_reclaim.py`.
