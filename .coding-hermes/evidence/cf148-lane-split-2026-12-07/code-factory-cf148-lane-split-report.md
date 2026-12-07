# CF-148 lane split — scheduler config change + scan evidence

Evidence location: `.coding-hermes/evidence/cf148-lane-split-2026-12-07/` (the
CF-050 §61 publish gate rejects absolute host-home paths under docs/audits; the
raw scan dumps quote live paths, which is what the evidence tree exists for).

Date: 2026-12-07. Executor: wt/CF-148 worker (live config change lane of row CF-148).
Scope: the code-factory lane family only, per the row's sanctioned split ruling.

## What changed (live scheduler state)

The 11 code-factory lanes (DB census, `GET /api/v1/projects`) all resolved to one
checkout `/home/kara/code-factory`. Each now points at its own linked worktree:

| Lane | New workdir |
|---|---|
| code-factory-foreman | /home/kara/worktrees/cf-lane/code-factory-foreman |
| code-factory-sync | /home/kara/worktrees/cf-lane/code-factory-sync |
| code-factory-pm | /home/kara/worktrees/cf-lane/code-factory-pm |
| code-factory-dogfood | /home/kara/worktrees/cf-lane/code-factory-dogfood |
| code-factory-docs | /home/kara/worktrees/cf-lane/code-factory-docs |
| code-factory-readme | /home/kara/worktrees/cf-lane/code-factory-readme |
| code-factory-releng | /home/kara/worktrees/cf-lane/code-factory-releng |
| code-factory-perf | /home/kara/worktrees/cf-lane/code-factory-perf |
| code-factory-review | /home/kara/worktrees/cf-lane/code-factory-review |
| code-factory-ops | /home/kara/worktrees/cf-lane/code-factory-ops |
| code-factory-qa (disabled) | /home/kara/worktrees/cf-lane/code-factory-qa |

Every worktree: real git root, branch `cf-lane/<lane>`, HEAD `9ce13de4` (= origin/main).

Write method: `GET /api/v1/projects/<name>` (row nests under `project`), change
`workdir`, `PUT` the **raw row object** to `/api/v1/projects/<name>` with
`X-Operator-Token` (token read from the schedulerd environ; never echoed, logged or
written). `PATCH` is 405 as documented. A `{"project": ...}`-wrapped PUT returns 200
but is a silent no-op — the raw object is the only shape that persists.
After each PUT the row was re-GET-ed and the persisted workdir verified (11/11 OK).

## Deviations the API forced, disclosed

1. **Worktree path shape.** The brief's `…/cf-lane-<lane>` was refused by the
   scheduler itself (HTTP 400): `workdir … is off-convention` — `validateLaneWorkdir`
   (`internal/api/lane_onboarding.go:189`) accepts a satellite workdir only when the
   directory basename equals the lane name or a hyphen-prefix of it (the
   project-checkout rule). Worktrees therefore live at
   `/home/kara/worktrees/cf-lane/<lane>` (basename == lane name).
2. **code-factory-ops admission_mode.** The row carried `admission_mode=""` (off-law)
   and the PUT gate refused any workdir write (HTTP 400, SCHED-GAP-1696 admission
   law: "every foreman is tasks, every other lane is cooldown"). The validator's own
   named remedy was applied: `admission_mode` set to `cooldown`, the one legal value
   for a non-foreman lane. This is the only field changed besides `workdir`.
3. **Lane count.** The briefed "~19 lanes" was derived by reading the live DB:
   11 lanes share the workdir (9 enabled + foreman/qa disabled). The split covers
   all 11; nothing else in the family or elsewhere was touched.
4. **Mirrors.** `fleet-sync.py --write` mirrors `fleet.toml` only (verified: all 11
   rows in fleet.toml match the DB). `/home/kara/.hermes/scheduler/projects.jsonl`
   is a separate snapshot with **no writer** (stale since Dec 1, 738 rows vs 743 in
   DB); its 11 code-factory rows were updated in place from the verified DB values
   (same key set `id`/`workdir`/`enabled`, order preserved, line count 738 → 738).
   Pre-edit copy: ~/.hermes/cache/scratch/projects.jsonl.bak-cf148

## Scan evidence (scripts/lane_target.py scan)

- `code-factory-cf148-lane-split-before.txt` — full live-file scan (rc=4; 87 shared
  workdir groups fleet-wide incl. the code-factory group of 11), plus the scoped
  11-row code-factory scan: **bad=11, 1 shared group, rc=4**.
- `code-factory-cf148-lane-split-after.txt` — full live-file scan after the split:
  all 11 code-factory rows `ok=true`, code-factory appears in **no** shared group.
  The global scan still returns rc=4 from 678 rows in **other** families' shared
  workdirs (77 groups) — out of scope of this row per the hard rule "do not touch
  any lane outside the code-factory family" and left for their own rows. Plus the
  scoped 11-row code-factory scan: **bad=0, ok=true, rc=0**.

Scope-honest verdict: the CF-148 acceptance (no two code-factory lanes share a
checkout) is demonstrated by the scoped scans (before bad=11 → after bad=0, rc
4 → 0); the global rc is red for reasons this row does not own.

## Not done (deliberately)

- No board write, no row close (per brief).
- Scheduler/gateway untouched (no restarts); token never surfaced anywhere.
