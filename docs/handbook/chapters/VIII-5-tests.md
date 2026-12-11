# VIII.5 — TESTS/

## 1. Identity

| Field | Value |
|---|---|
| Mechanism | The repository's `tests/` delivery and falsification surface |
| Path | `tests/selftest.sh`, `tests/test_*.py`, `tests/harness/` |
| Revision | `812a380dfdfc09214b15148df1ffdf576696e1e8` at the time of the recorded run |
| Language / runtime | Bash and Python 3.14.9, measured by the commands below |
| Owner lane | code-factory |
| Status | **VERIFIED** for the smoke entry point and control-environment contract; **FAILING** for the recorded selftest run (one non-zero arm) |

## 2. Purpose, authority and position

`tests/` is a shipped delivery mechanism, not an informal developer scratch area. It is the
executable evidence layer below the handbook and beside the implementation: `tests/selftest.sh`
is the repository gate, while the Python tests and per-unit control arms make selected contracts
falsifiable. The code and test output are the authority for what ran; this chapter records the
measured shape rather than converting a green-looking subset into a release claim.

If this mechanism is absent, a change can appear correct without the refusal, negative, restart,
or boundary arm that distinguishes it from the defect it claims to fix. If it lies, the main
failure is a false green: a test can print a `FAIL` row as an intentional negative fixture while
the overall command succeeds, or a control arm can silently run the fixed source and prove nothing.
A red suite does not by itself identify a product regression: load-sensitive flakes and inherited
fixture failures must be separated from a failure introduced by the current change.

Since CF-591, the repository gate also grades the FORMATTER, not only the lint lane. Section 51 of
`tests/selftest.sh` runs the guard's tree-wide command (`ruff format --check --force-exclude` over
every tracked `*.py`, as `gitreins/engine/guard_manager.py::_ruff_format_command` builds it) in an
unnumbered arm with both directions: the landed tree must print its `already formatted` census with
exit 0, a mechanically de-formatted scratch copy of a tracked module must exit non-zero naming that
file, and the untouched copy of the same module must stay green on the same command. Before this
arm the formatter existed only in the Tier-1 commit guard, so a formatter-red tree could sit on
main with hosted CI green — measured at `b7c367d5` (drift introduced by `b154d818`), where run
48786286549 stayed green because the suite graded `ruff check` only.

## 3. Submodule inventory

| Unit | Responsibility | Classification | Evidence |
|---|---|---|---|
| `tests/selftest.sh` | Full repository gate and negative-control battery | active | Direct entry point: `bash tests/selftest.sh` |
| `tests/test_*.py` | Python smoke and contract tests | active | `python3 -m unittest discover -s tests -p 'test_*.py'` |
| `tests/harness/` | Harness adapter and conformance checks | active/optional by adapter | `tests/harness-conformance.sh` and adapter-specific tests |
| `CF_BUS_*_PREFIX_CONTROL` arms | Run a pre-fix control source against a fixture | optional, when the relevant falsifier is invoked | `tests/test_bus_dispatch_encoding.py` and `tests/test_bus_result_delivery.py` |

The control arms are deliberately not part of the ordinary bare discover result. They need both
a control selector and a source override so they cannot accidentally certify the current fixed
implementation.

## 4. Dependencies and contracts

### 4a. Runtime dependencies

| Dependency | Version constraint | Where it must exist | How absence is detected |
|---|---|---|---|
| `bash` | repository shell runtime | control host | `bash tests/selftest.sh` exits non-zero |
| `python3` | 3.x; the recorded run used 3.14.9 | control host | unittest discovery or a test compile fails |
| repository scripts and fixtures | current checkout | paths resolved from `tests/` | named test row or import failure |

### 4b. Control-source contract

A falsifier that compares a corrected implementation with its predecessor must resolve both inputs
explicitly. `CF_BUS_WORKER_SOURCE` points the test at the worker source under test. The matching
`CF_BUS_*_PREFIX_CONTROL=1` variable enables the pre-fix assertions. Current examples are:

```text
CF_BUS_WORKER_SOURCE=/tmp/.../node-bus-worker.py
CF_BUS_DISPATCH_PREFIX_CONTROL=1
python3 tests/test_bus_dispatch_encoding.py

CF_BUS_WORKER_SOURCE=/tmp/.../node-bus-worker.py
CF_BUS_RESULT_PREFIX_CONTROL=1
python3 tests/test_bus_result_delivery.py
```

The exact selector is owned by the test: dispatch encoding uses
`CF_BUS_DISPATCH_PREFIX_CONTROL`; result delivery uses `CF_BUS_RESULT_PREFIX_CONTROL`. The
selector without a pre-fix source is not a valid control experiment, and the source override
without its selector is an ordinary test of the current implementation.

### 4c. Fixture isolation and the shared toolchain cache

A fixture home is created by `env -i PATH="$PATH" HOME=<throwaway> …`, which scrubs every other
variable — including `XDG_CACHE_HOME` and `XDG_DATA_HOME`. Harness adapters resolve their JS
toolchain through those two variables, so a scrubbed fixture re-provisioned the toolchain instead
of reading the cache: measured, one `install-claude-code.sh --check` under a throwaway home took
8.11 s / 9.14 s and wrote 234,800 KB into that home, while the same command with both XDG
variables pointed at a warm cache took 0.15 s / 0.09 s and left a 4 KB home.

The contract the three entry scripts now hold (`tests/selftest.sh`, `tests/harness-node-e2e.sh`,
`tests/harness-conformance.sh`): one `CF_TOOLCHAIN_CACHE` (`${TMPDIR:-/tmp}/cf-toolchain-cache`),
with `xdg-cache/` and `xdg-data/` created under it, exported by the parent and passed through at
every `env -i` isolation site. `HOME` isolation is unchanged — each fixture still gets an empty
throwaway home, which is now 4 KB–884 KB instead of up to 229 MiB. A cache root that cannot be
created (read-only `TMPDIR`) leaves the passthrough empty, which the XDG convention reads as
unset, so the gate degrades to per-fixture provisioning instead of aborting.

Measured after the change (this host, sibling fleet lanes live throughout, so every figure carries
its load window): the adapter battery `tests/harness-node-e2e.sh` — the file one gate run executes
six times — took 30.73 s / 22.55 s unpatched and 12.39 s / 12.40 s patched, interleaved, at load
55.7 → 39.8, with 19 PASS rows and `HARNESS-NODE-E2E: PASS` in all four runs. Gate runs at the
same tree were 311.99 / 285.03 / 246.14 / 285.47 s before and 275.46 / 245.68 / 184.79 / 332.95 s
after, at load 11–125; that spread is wider than the effect, one load-matched pair inverted, and
the whole-gate wall/CPU delta is therefore recorded as **unresolved in this window**, not as a
saving. The removable work is bounded by the exec census: six provisioning events per gate run at
~7.45 s each.

### 4d. Fixtures under an in-worktree `TMPDIR`

`tempfile.mkdtemp()` and `mktemp -d` honour `TMPDIR`, so a lane that isolates its scratch inside its
own worktree (`TMPDIR=$PWD/.tmp`) makes every fixture root a subdirectory of a real checkout. Git
then walked out of the fixture: `git rev-parse --show-toplevel` in a plain fixture directory answered
`top level is '<the enclosing checkout>'` instead of `fatal:`, so the "not a git root" arm read a
repository the test never built, and `scripts/repo_freshness.py` measured that same plain directory
as a fresh workdir of the enclosing repo — one silent `WARN` row lost, `SELFTEST: FAIL (4)` at the
2026-11-20 baseline (measured `FAIL (3)`: this arm plus two section-41 counting arms).

The contract: a fixture that turns out to sit inside an enclosing repository puts
`GIT_CEILING_DIRECTORIES` at its **own throwaway root** — never `/tmp` or `$HOME` — and exports it,
because the code under test spawns git itself (`tests/test_lane_target.py` does this in
`fixture_root()`; section 41 of `tests/selftest.sh` exports it for `repo_freshness.py`, saving and
restoring any inherited value). A ceiling stops the ascent at that root and nothing else: real
repositories created *below* it, such as the shared `repo` fixture and the stand-in `$HOME` repo,
still verify as genuine git roots.

What an empty cache does — and does not do — to a fixture environment, measured at one tip with a
cold root that really was provisioned (12 KB → 230 MB mid-run): it costs wall time and changes no
verdict. Same tree, adjacent windows: 265 s cold vs 231 s warm (+14.7 %), with an identical
607-row verdict set and **zero** rows present in only one arm. `HOME` is still throwaway in both
arms; only the two XDG roots are shared, so home-cleanliness assertions see the same empty home.
Fixtures that isolate with `env -i` and do not carry the XDG passthrough — the cf183 block at
`tests/selftest.sh:2215-2306` is one — cannot see the cache at all, so a "cold-cache-only" row is a
row-count artifact until proven otherwise: one failing assertion whose message embeds a child's
output is printed as several rows. Evidence, row-by-row attribution and the NOT PROVEN list:
`docs/audits/cf-PERF-021-cold-cache-attribution.md` (VIII.5.4c).

Section 39 of `tests/selftest.sh` runs `docs/audits/cf099-prd-drift-probe.sh` and
`docs/audits/cf181-verdict-binding-sweep.py` as named arms. The cf181 arm gates only the
measured orphan count; unresolvable pointers are owned by CF-513, and malformed evidence by
CF-514, so both remain visible diagnostics rather than gate failures. The cf198 `arms_tree`
census counts numbered section headings, so add checks for this family inside §39 rather than
adding a new numbered section. The cf181 sweep reads its board from the named git ref, not an
uncommitted filesystem copy; its orphan red fixture therefore uses a scratch git repository.
Since CF-552, the cf099 probe's board-status leg reads its open-blocker id list from the
sentence that follows the milestone block's `open defect(s)` phrase, not from the whole tail of
the block: a dated historical trail sentence inside the block (the `CF-131` close trail) is
history, not current membership, so a completed row named only there no longer fails the probe,
while a completed row named in the blocker sentence itself still does — graded by §39's
`cf099-drift-blocker-red` fixture, which inserts `CF-099` into the sentence of a private PRD
copy through the probe's `CF099_PRD` override.

Since CF-121, the cf099 probe's snapshot leg grades the PRD's live status block against the
board at the published ref (`CF099_REF`, default `origin/main`) instead of the tip the
acceptance plan freezes: the plan's counts and its tip were written together, so that
comparison could not fail while the published board moved ahead. Every input the leg cannot
read fails closed with a named `DRIFT` line — an unresolvable ref, a ref without a board
snapshot, a status block that states no census — and a count mismatch names both numbers
(`DRIFT: PRD status block says N task rows, published ref <ref> carries M`). §39 grades this
with four arms over private PRD copies: `cf099-snapshot-green` (counts matching the ref pass,
and the `measured:` line proves the leg read them), `cf099-snapshot-rows-red` and
`cf099-snapshot-events-red` (each mismatch direction refused naming both numbers), and
`cf099-snapshot-ref-red` (an unreadable ref refused, never skipped); each asserts its fixture
premise first so a PRD reflow cannot vacate it. The PRD's status block therefore goes stale
loudly whenever the published board moves, and re-anchoring it is a measurement pass against
the published ref, not an edit to a historical snapshot.

## 5. Verification

| Check | Command | Expected | Recorded result |
|---|---|---|---|
| Python smoke | `python3 -m unittest discover -s tests -p 'test_*.py'` | `Ran 177 tests` followed by `OK`; skips have named reasons | `Ran 177 tests in 21.195s`; `OK (skipped=5)`; exit 0 |
| Repository gate | `bash tests/selftest.sh` | terminal `SELFTEST: PASS`, exit 0 | `SELFTEST: FAIL (1)`, exit 1 in `docs/audits/CF-397-selftest.txt` |
| Dispatch control | `CF_BUS_WORKER_SOURCE=<pre-fix> CF_BUS_DISPATCH_PREFIX_CONTROL=1 python3 tests/test_bus_dispatch_encoding.py` | the pre-fix defect is reproduced by the control arm | available as the documented control procedure; run only with a pre-fix source |
| Result control | `CF_BUS_WORKER_SOURCE=<pre-fix> CF_BUS_RESULT_PREFIX_CONTROL=1 python3 tests/test_bus_result_delivery.py` | the pre-fix defect is reproduced by the control arm | available as the documented control procedure; run only with a pre-fix source |

The smoke evidence is frozen in `docs/audits/CF-397-unittest-discover.txt`. It records the
measured 177-test run, five skips, exit 0, and the test's own additional measurements. The
selftest evidence is retained separately because its result is red, not silently replaced by the
smoke result.

## 6. CF-050 publication gate and repair path

Section 61 of `tests/selftest.sh` grades the index as publication truth: the staged tree is what
will be published. A host-home path still carried by the index is refused; a path present in HEAD
but absent from the index is a staged repair and is reported as `REPAIR`. The falsifier arms cover a
fresh staged leak, an untouched committed leak (including a clean unrelated staged file), a committed
and removed fixture, and the repair direction where `git rm` is staged but not yet committed. The
repair direction is therefore allowed without opening a publishing hole.

Measured commands and output at this revision:

| Command | Measured output |
|---|---|
| `bash -n tests/selftest.sh` | exit 0 |
| `bash docs/audits/cf050-repair-path.sh` | `REPAIR: allowed`; `LEAK: refused` (fresh staged leak); `LEAK: refused` (untouched committed leak); `EXIT=0` |
| `python3 scripts/handbook_spine.py` | `findings=0`; exit 0 |
| targeted §61 extraction and arms 1–3 | committed leak: `FAIL ... paths: docs/fixture.md`; committed leak + clean staged file: `FAIL ... paths: docs/fixture.md`; removed and committed: `PASS ... baseline 0, current 0`; exit 0 |

The implementation and probe are anchored by `tests/selftest.sh:6966-7050`; the chapter is the
named documentation surface for `tests/selftest.sh::CF050_publish_gate` and
`docs/audits/cf050-repair-path.sh`.

## 7. What a red suite does and does not prove

A red suite proves that at least one asserted arm did not meet its expected result in that run.
It does not, by itself, prove that the current implementation introduced the failure. Before
assigning causality, rerun the named section against the parent revision and record the load
regime. `docs/BOARD.md` records that `tests/selftest.sh` has shown intermittent failures at an
unchanged tip under host load; the relevant distinction is:

1. a failure present at the parent revision is inherited or load-window evidence, not a new
   regression from the candidate;
2. a failure absent at the parent and reproducible at the candidate is a candidate regression;
3. a failure that changes between repeated runs at one unchanged revision is unproven until the
   load/window condition and a deterministic reproduction are recorded.

Intentional negative fixtures print `FAIL` rows while proving that a bad input is refused. The
terminal summary and exit code, not a raw count of the word `FAIL`, decide the suite result. A
skip is legitimate only when the output names the unavailable prerequisite or the control mode;
a skip with no reason is not a green proof.

### 7a. The tally names its arms

A non-zero tally is attributable from its own last lines. `finish()` calls
`selftest_report_failures "$count"` immediately before the tally, so a red run ends:

```
SELFTEST: failing arms (3):
FAIL ARM  section=11  lane target contract
FAIL ARM  section=11  CF-266: hook did not run on commit
FAIL ARM  section=12  counted with no FAIL row (last command: python3 scripts/disk_floor.py resolve --cli 5.9G)
SELFTEST: FAIL (3)
EXIT=1
```

The names come from the same accounting that produces `n`. Every increment of `fails` is a
`selftest_fail()` call, which records the `  FAIL  ` row the arm just printed in this shell —
captured at `say()`, not restated at the ~495 call sites where it could drift from the row. An
increment that printed no row (an abort, or a counted command with no labelled row) is named
anyway, with the live section and the command that failed. A count of `n` therefore always comes
with `n` `FAIL ARM` lines, and a green tally names nothing.

The FAILIF: a run that ends `SELFTEST: FAIL (n)`, `n > 0`, with no line naming those arms is
itself the defect. `tests/selftest.sh` drives the shipped helpers (extracted from the file
itself, so a recorder, reporter or tally that stops naming reds the arm) with three counted
failures — two labelled arms and one unlabelled increment — and asserts three named arms in
sections 11/11/12, zero naming lines on a green tally, and that `finish()` calls the reporter.
Measured 2026-11-20 at `6e51eb04` plus this change: `SELFTEST: PASS`, exit 0, clean `HOME`.

## 7. Failure modes and recovery

| Failure | Indication | Recovery |
|---|---|---|
| Real assertion regression | named arm fails and parent control is green | inspect the cited source/test seam, fix it, rerun the focused arm and the gate |
| Load-window or inherited failure | same arm fails at parent or alternates across unchanged reruns | preserve both outputs, record load and revision, and do not call it a new regression |
| Vacuous control | control selector runs the current source or source path is absent | refuse the evidence; supply a real pre-fix source and rerun |
| Unnamed skip | test omits the prerequisite reason | treat the result as incomplete evidence and make the skip explicit |

## 8. Evidence of record

- `docs/audits/CF-397-unittest-discover.txt` — measured smoke run: 177 tests, five named
  skips, `OK`, exit 0.
- `docs/audits/CF-397-selftest.txt` — measured repository gate, `SELFTEST: FAIL (1)`, exit 1;
  the red arm and its surrounding negative fixtures remain visible.
- `tests/test_bus_dispatch_encoding.py` — dispatch control selector and source contract.
- `tests/test_bus_result_delivery.py` — result-delivery control selector and source contract.

ch:trace row=CF-397 spec=docs/handbook/OUTLINE.md#VIII.5 wave=none:serial-takeover-after-worker-timeout test=tests/test_bus_result_delivery.py::PreFixControlTest doc=docs/handbook/chapters/VIII-5-tests.md evidence=docs/audits/CF-397-unittest-discover.txt witness=none:no-external-witness verdict=none:foreman-runs-gitreins-after-commit commit=none:worker-does-not-know-final-sha memory=none:foreman-writes-after-publication

ch:trace row=PERF-018 spec=docs/handbook/chapters/VIII-5-tests.md#4c-fixture-isolation-and-the-shared-toolchain-cache wave=none:serial-worker test=tests/harness-node-e2e.sh doc=docs/handbook/chapters/VIII-5-tests.md evidence=docs/audits/code-factory-perf-2026-11-17-PERF-018.md witness=none:fixture-only verdict=none:judge-pending commit=a7889243 memory=none:foreman-writes-after-publication
