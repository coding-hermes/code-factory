# CF-295 — reclaim_disk partial-report fix: arms re-measured

Lane: `code-factory-ops` · tick `code-factory-ops-2026-12-02-14-55-07` (re-entry; predecessor
event 1140) · fire date 2026-12-02.

- Fix commit: `8ac118ef886fda99eb3430c9829972812ca91b7f` (published on `gh/main`; both changed
  files verified byte-level from the published tree).
- Pre-fix baseline for red-proof: `scripts/reclaim_disk.py` as at `af6fd09a` (content unchanged
  since `29036875`).
- Tier-1 guard on the fix commit: PASS (secrets, lint, tests full) —
  `.gitreins/logs/guard-20261202T165545.367807Z.log`.

## What changed (`scripts/reclaim_disk.py`)

1. `remove()` wraps the per-entry removal in `try/except OSError` and records
   `skipped:unreadable` instead of unwinding past the entry loop into `main()`'s rc=2 handler.
   Before: the first mid-run `OSError` aborted the process after readable siblings had already
   been deleted, with no JSON document emitted.
2. `reclaimed_bytes` sums only entries whose `action == "reaped"`; a kept or skipped tree's bytes
   are no longer reported as freed.
3. One divisor in both outputs: the human line prints MiB (`/1048576`), matching the JSON
   `reclaimed_mib` field (was decimal MB `/1000000`, ~4.9% apart).
4. `tests/test_reclaim.py` gains `test_unreadable_child_skipped_and_json_emitted`: a committed
   mode-000 directory inside an aged cache proves the partial report.

Disclosure: a partially removed cache (some children reaped, one unreadable) is recorded
`kept`, so the bytes freed from its readable children are not counted in `reclaimed_bytes` —
conservative understatement, chosen because the row's arm 2 names only `reaped` entries.

## Arms (literal row acceptance), measured at the published tip `8ac118ef`

Fixture: aged readable cache `.cache/pip` holding a 1,500,000-byte blob (large enough that
decimal-MB and MiB differ) plus aged `.cache/go-build` containing a mode-000 directory
`locked`.

### Arm 1 — a mid-run error still emits the JSON with what was and was not deleted

```
arm1_rc=0
arm1_stderr_bytes=0
arm1_json_parsed=yes
arm1_unreadable_entries=1
arm1_unreadable_name=.cache/go-build/locked
arm1_entry action=reaped name=.cache/pip bytes=1500000 reason=build cache expired (48.0h > TTL 24h)
arm1_entry action=skipped name=.cache/go-build/locked bytes=0 reason=skipped:unreadable
arm1_entry action=kept name=.cache/go-build bytes=4096 reason=children refused — build cache expired (48.0h > TTL 24h)
```

### Arm 2 — reclaimed_bytes counts only removed bytes, one unit in both outputs

```
arm2_reclaimed_bytes=1500000        (only the reaped cache; the kept tree's 4096 is excluded)
arm2_reclaimed_mib=1.431
  reap  .cache/pip — 1.4 MiB freed from …/.cache/pip (build cache expired (48.0h > TTL 24h))
  keep  .cache/go-build — 0.0 MiB freed from …/.cache/go-build (children refused — …)
arm2_human_mib_lines=2
arm2_human_mb_lines=0
```

### Arm 3 — a fixture with one unreadable cache proves the partial report

```
python3 -m unittest tests.test_reclaim.Reclaim.test_unreadable_child_skipped_and_json_emitted
Ran 1 test in 0.071s
OK
```

Full file: `Ran 13 tests … OK` (arm 3 fixture plus the twelve pre-existing arms).

### Arm 4 (gate) — `targets --help`

```
usage: reclaim_disk.py targets [-h]
arm4_rc=0
```

## Red-proof (the arms can fail)

Same probe against the pre-fix script (`af6fd09a` blob) in an isolated scratch dir:

```
arm1_rc=2
arm1_stderr_bytes=95
json decode: Expecting value (no JSON document on stdout)
```

That is the exact failure shape recorded at fire 1 (event 1140: rc=2, empty stdout, deletions
already performed).

## Provenance notes

- Authored by the ops lane directly: the gateway dispatch path was a silent no-op at tick time
  (`hermes -z` with the configured worker model returned empty output, rc 0, and created no
  `session_model_usage` row), so no dispatched worker produced this change.
- A sibling lane landed `dc8c32c8` (PRD re-anchor to the `bf25da3b` census) while this commit's
  first guard run was in flight; the duplicate PRD hunk was dropped and only the reclaim fix
  remains in `8ac118ef`.
