# docs lane — handbook unit 04 (bunker-crier-connect.sh) corrected to the CF-263 behavior

- Tick: `code-factory-docs-2026-12-11-05-45-42`
- Lane: `code-factory-docs`
- Base tip measured against: `2ce79472` (`origin/main`, fetched at tick start; lane worktree was
  88 commits behind and was fast-forwarded to this ref before any measurement)
- Product files changed: `docs/handbook/appendices/units/04-scripts-bunker-crier-connect-sh.md`,
  `docs/OPERATIONS.md`
- No source file changed. No live bus, bunker host or scheduler was contacted.

## 1. The claim this tick corrects

Commit `2e7d9a9b` (CF-263, 2026-12-04) changed three behaviors of `scripts/bunker-crier-connect.sh`:

1. `apply()` compares the node's existing identity and skips the copy ("Idempotent: rewrites the
   identity file only when a value differs" — the header promise at `:20` — became true);
2. the inbox probe moved from the lease-claiming retrieve route `/inbox?limit=1` to the
   non-leasing `/inbox/stats` (`:48`);
3. a `404` on `/health` and on the inbox route got its own `ANSWERED-BUT-UNKNOWN` wording
   (`:74`, `:93`) instead of being lumped into `(bus not answering)` / "genuinely not registered".

Handbook unit 04 still documented the pre-fix behavior as current, and carried it as a live defect:
§1 defect 1 (two `bunker cp` calls, restamped `connected_at`), §1 defect 3 (every non-200 health
code labelled "bus not answering"), §2c service table (`GET …/inbox?limit=1` … "claims a lease"),
§3 verification table ("existing documented defect; not re-run here"), §5 log examples, §6 failure
rows (lease side effect; re-running `--apply` rewrites), §8 A2 and §8 B ("remains a documented
defect"). `docs/OPERATIONS.md:50` repeated the stale route name.

Two further claims in the same unit are false for the same class of reason (the fix landed, the doc
did not follow): CF-300 (`0a9e5fbc`) resets `FAILED` at startup, so an inherited `FAILED` no longer
vetoes an all-PASS run (`:29-30`), and `HOME` is read once into `REMEDY_HOME` with a `~` fallback
(`:32-35`), so an unset `HOME` no longer aborts the `UNVERIFIED` verdict.

## 2. What the doc says now, and what proves it

| Corrected statement | Code path | Proof |
|---|---|---|
| Repeat `--apply` with the same identity writes nothing and prints `node identity matches; no write needed` | `scripts/bunker-crier-connect.sh:216-227` | `bash tests/test_cf263_crier_connect.sh` -> `PASS: CF-263 idempotence, 404 classification, non-leasing URL and changed identity`, exit 0 |
| A changed identity field still rewrites | `:229-238` | same fixture: a changed `--project` produced a second copy carrying the new value |
| The probe reads `/agents/<agent>/inbox/stats` and never `/inbox?limit=` | `:48` | same fixture asserts `http://bus/agents/demo/inbox/stats` was requested and fails on any `inbox?limit=` |
| `/health` 404 prints `ANSWERED-BUT-UNKNOWN: health route not present`; other non-200 keep `(bus not answering)` | `:74-75` | same fixture, `CF263_HEALTH=404`, requires the new wording and rejects `404 (bus not answering)` |
| Inbox 404 prints `ANSWERED-BUT-UNKNOWN: agent or route unknown on the bus` | `:93` | same fixture, requires the exact row text |
| An inherited `FAILED=7` does not veto an all-PASS run | `:29-30` | stub `curl` (200/200) + stub `bunker` (matching identity, `PASS inbox`) with `FAILED=7` -> `CRIER: CONNECTED`, exit 0 |
| Unset `HOME` does not abort the `UNVERIFIED` verdict; remedies render `~` | `:32-35`, `:61` | stub `curl` (health 200, inbox 401) + stub `bunker` (`PASS inbox`) under `env -u HOME` -> both remedy lines printed, exit 3 |
| `apply()` now requires `python3` on the CONTROL host | `:215` | source read; the refusal row `FAIL identity — python3 required to compare node identity` is unreachable in this repo's fixtures, so it is documented as source-derived, not measured |
| `stage()` still rewrites unconditionally with a fresh `staged_at` | `:195-208` | source read; stated as the one residual asymmetry, not measured on a live node |

Commands (run from the lane worktree at `2ce79472` unless stated):

```
bash tests/test_cf263_crier_connect.sh
python3 scripts/handbook_lint.py
python3 scripts/master_doc_check.py
/usr/bin/python3 -m pytest tests/test_docs_template_boundary.py -q
bash scripts/pre-push-census-check.sh --repo . --ref <this commit>
python3 scripts/boardctl validate
```

## 3. Gates at this change

| Gate | Result |
|---|---|
| `bash tests/test_cf263_crier_connect.sh` | PASS, exit 0 |
| `python3 scripts/handbook_lint.py` | `handbook_lint: clean` |
| `python3 scripts/master_doc_check.py` | `MASTER-DOC: PASS` (63 modules, 54 VERIFIED, 0 errors) |
| `python3 -m pytest tests/test_docs_template_boundary.py -q` | 6 passed, 1 failed — `test_no_unwaived_host_home_paths_in_tracked_docs`, **identical failure at the base commit** in a detached worktree at `2ce79472` (offenders: `docs/audits/code-factory-docs-2026-12-03-m3-install-gitreins.md:86,87,89`, `docs/audits/code-factory-releng-2026-12-08-0437.md:90`, `docs/handbook/appendices/units/19-scripts-install-gitreins-sh.md:149`). This change adds no `/home/<name>/` spelling. |

The pre-existing boundary failure is NOT fixed here and is NOT this row's obligation: it belongs to
the rows that own those audit files. It is recorded so nobody reads this change as having passed a
boundary suite it did not.

## 4. Not verified by this tick

- No live crier bus, bunker host or node was contacted; every measurement above runs the shipped
  script against stub `curl` and stub `bunker` executables. The `T4` boundary (a real bus answering
  the route) is NOT reached.
- `docs/handbook` was not re-rendered to PDF; only the markdown gates above ran.
- The `--apply` write path was exercised against a stub `bunker cp`, not a real node's file system.
- Whether the CF-263 wording is what the *deployed* bus emits is a bus-side question; this lane only
  states what the script prints.

## 5. How a reviewer re-runs this

```
cd <repo at this commit>
bash tests/test_cf263_crier_connect.sh          # expects PASS, exit 0
python3 scripts/handbook_lint.py                # expects "handbook_lint: clean"
python3 scripts/master_doc_check.py             # expects "MASTER-DOC: PASS"
grep -n 'inbox?limit' docs/handbook/appendices/units/04-scripts-bunker-crier-connect-sh.md
```

The last grep should return only the two places where the retired route is named as PRE-CF-263
history (the §3 fixture row's negative assertion and the §6 "fixed defect" column), never as
current behavior.
