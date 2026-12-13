# M4 — BOARD

## 1. Identity

| Field | Value |
|---|---|
| Module name | BOARD |
| Path | `~/code-factory/.coding-hermes/board/tasks.jsonl` + `events.jsonl`; tools `~/code-factory/scripts/boardctl`, `board_lock.py`, `board_drift.py` |
| Revision | `fbc19cbc807de729e25c358fa7e94207b912f010` (code-factory HEAD; `scripts/board_read.py` was added and `handbook_spine.py` re-lined in `08a2c8a..fbc19cb`; the board store advanced 519→520 events via an uncommitted CF-150 transition) |
| Language / runtime | bash (boardctl wrapper) + Python 3.14.9 (measured) |
| Owner lane | code-factory (control host) |
| Status | **VERIFIED (store)** — 357 rows / **520** events / 0 fixtures, `boardctl validate` `RESULT: OK (7 warning(s))`; **DRIFT (working copy)** — `board_drift` `RESULT: DRIFT (4 failed)`, 1 divergent id (CF-150: workdir `in_progress` vs published `pending`), HEAD == origin/main == `fbc19cb` — the divergence is an uncommitted working-copy transition (event 520, actor `foreman`, 2026-11-07T06:09:41), not a committed divergence, and `board_read.py` resolves it to `origin/main` by design. The `boardctl` verb surface is the external executable's (`~/.local/bin/boardctl`), not this repo's |

## 2. Purpose, authority and position

The fleet's durable record of what it decided and what it proved. It decides whether a row may
close (a completion REQUIRES `--evidence-run-id` — `boardctl update --help`), whether a re-detected
finding is refused, and whether two board copies have drifted. It may not decide the law itself:
the board's law is written in the repository's pages, not decided in-band — `docs/BOARD.md`
§Write rules and the board-law record in §3 below carry it (CF-344 wrote down the rules that had
existed only as chat; the row's covered-versus-gap tally stays on the board).

**What breaks if this module is absent.** The fleet forgets its decisions and proofs: a row is
the only durable record of a defect, a decision, and the re-runnable command that closes it
(`_facts.md` FACT-10).

**What breaks if it lies.** A row that reports a closeout without the evidence is the mirror of
the "commit message claiming a closeout" defect — a completion without a bound run is refused by
boardctl (`--status complete REQUIRES --evidence-run-id`, `boardctl update --help`).

## 3. Submodule inventory

| Submodule | Unit | Classification | Evidence (invoking line) |
|---|---|---|---|
| S1 write and validate rows | `boardctl` (wrapper), `board_lock.py` | **active** | `scripts/boardctl` is the stable entrypoint (`exec boardctl -C "$ROOT"`); `board_lock.py` adjudicates the lock (`adjudicate`, `:166`) |
| S2 compare board copies | `board_drift.py` | **active** | `python3 scripts/board_drift.py check …` → `RESULT: DRIFT (4 failed)` (see §7) |

**`board_read.py` (new unit, added in `dbf810b`, not in OUTLINE's S1/S2 split — F4-6).** A 125-line
read-only reader (`scripts/board_read.py`) that resolves the board from the **canonical ref
(`origin/main`) first, the working copy only when there is no remote**. It exists because a dirty
workdir previously made a tick refuse to read the board at all (252 pending rows invisible). The
`load()` function returns `(rows, source)` and reports which source it used (`board_read.py:59`, the
canonical-ref loop at `:63-71` tries `origin/main` → `origin/master` → `main` → `HEAD`, falling
back to the worktree only when no ref resolves), so a lane can say "read from origin/main (local copy drifted by N rows)" instead of refusing. It
never refuses: a malformed line is skipped (`parse`, `:46`, the `except json.JSONDecodeError:
continue` at `:54-55`), not a reason to drop the whole
board. Classification: **operator-invoked (optional)** — no cron/scheduler invokes it
(`grep -rn board_read scripts/ tests/` → the unit itself only); a lane reads it on demand.

**`board_lock.py` classifier (B11; re-read in full for CF-259).** `adjudicate`
(`:166-185`) has **four** outcomes, in order:

1. **ABSENT** (`:167-168`) — the lock path does not exist. No lock, no holder, nothing to wait on.
2. **HELD** — a *live* holder is proven by either (a) an open `/proc/<pid>/fd` entry (excluding
   this process) that resolves to the path (`fd_holders`, `:59-80`), or (b) a non-blocking
   exclusive `flock` probe that fails `EWOULDBLOCK`/`EAGAIN` (`flock_probe`, `:83-104`).
3. **ERROR** (`:175-180`) — the `flock` probe could not run: the path could not be opened
   (`probe=open-failed`) or `flock` itself failed with a non-contention errno (`probe=errno-<n>`).
   The line reads `ERROR lock=<path> probe=<detail> is not a clean negative — the lock state is
   UNKNOWN` and `main` (`:188-201`) returns exit **3**. Nothing is proven, so this verdict is
   never permission to write the board.
4. **RESIDUE** (`:181-185`) — the probe ran and proved no holder; the verdict names the two
   hand-derivation counts: `consumers=<n>` (lines matching `flock|fcntl` under `scripts/boardctl*`,
   `consumer_count` `:107-117`) and `commits_after_mtime=<n|unknown>` (board commits after the lock's
   mtime, `git log --since=@<mtime>`, `commits_after_mtime` `:128-156`; `unknown` is never invented).

The classifier never creates, truncates or deletes the lock path (`:28`). **Degraded observation
(B08; repaired by CF-259):** `flock_probe` (`:83-104`) can return an *indeterminate* probe
error (open-failed or a non-contention errno), and before CF-259 `adjudicate` mapped every
non-held probe result to RESIDUE, so a lock this process could not even open printed
`RESIDUE consumers=0 commits_after_mtime=unknown` and exited 0 — a fail-open safety check that
told a lane "no barrier, proceed with the board write". That measurement is now its own outcome:
the probe error is the ERROR verdict at `:175-180` with a non-zero exit (3), and RESIDUE is
reserved for a probe that actually ran and proved the file unheld. The `/proc` scan skipping
inaccessible processes (`:70-71`) stays a clean observation by design and does not by itself
produce ERROR. Operator actions by outcome: ABSENT → proceed (no barrier); HELD → wait (a holder
is live, do not force); ERROR → the lock state is UNKNOWN — stop and diagnose the path
(permissions, filesystem) instead of writing the board on an unproven negative; RESIDUE → the
file is a stale artifact, not a barrier — proceed and file a row to have it removed deliberately.

<a id="III.M4.S1"></a>
### III.M4.S1 — write and validate rows (`boardctl`, `board_lock.py`)

**`scripts/boardctl` write path, validation and read-back (CF-344, AC1).** The write path is the
wrapper plus the external binary, and it is the only sanctioned writer of the two JSONL files.
No unit appendix page exists for `scripts/boardctl` and none is owed: the page census is
generated from `scripts/` files with a `.sh`/`.py` suffix (`master_doc_skeleton.py::modules_for`),
and the entrypoint has no suffix, so the generator's expected set never contains it; the module
home for its behaviour is this chapter (OUTLINE M4.S1 "write and validate rows (`boardctl`,
`board_lock.py`)").

- **Write path.** `scripts/boardctl` pins `-C "$ROOT"` and `exec`s the external binary
  (`scripts/boardctl:21`); with the executable absent it fails closed — `FAIL boardctl:
  coding-hermes boardctl executable not found on PATH`, exit 127 (`scripts/boardctl:15-19`).
  Writes take the exclusive `flock` on `.coding-hermes/board/.lock` (the UNIT-MAP M4.S1
  condition; this repository's own scripts never open the lock — `docs/BOARD.md`
  §Board lock adjudication), append the row/event pair, and refuse a duplicate id or a duplicate
  finding fingerprint (`task id "…" already exists in tasks.jsonl — create aborted`, §9).
- **Validation.** `boardctl validate` is the semantic gate: warnings are distinct from failures,
  `--strict-keys` tightens key uniformity and `--fail-on dangling-dep` promotes a dangling
  dependency to a failure (§4b, §11). The rule is validate before and after a batch of edits
  (`docs/BOARD.md` §Write rules 1).
- **Read-back.** A write is not done when the command exits 0; it is done when the board has
  been read back: assert the expected line-count delta on both files, re-read the affected row
  (`scripts/boardctl show <id>`), and re-run `validate` (`docs/BOARD.md` §Write rules 6, added
  by CF-344). The file-level form of the same rule is older: "Append only. Never rewrite the
  file wholesale; after any write, assert the line count." (AGENTS.md:55, `The board`). The read
  side resolves the canonical ref first (`board_read.py`, above), and `board_drift.py` proves
  the local copy equals the published ref at commit time (§7 drift row). The
  `scripts/board_write_check.py` transcript checker and CF-527 fixture arm in
  `tests/selftest.sh` check the recorded read-back steps; they do not observe unrecorded writes.
  the local copy equals the published ref at commit time (§7 drift row).
- **Snapshot drift (`CF-081`).** `docs/BOARD.md`'s "Current measured state" block states its
  counts by hand, and a hand-typed snapshot drifts silently: the 2026-11-20 bullet reported
  590 task rows / 930 events while the live tree had moved on. The stable repair is a check of
  HISTORICAL ACCURACY, not a comparison to the current tracked board — the board moves with
  every append, so that comparison would re-red the bullet on every board change.
  `scripts/board_snapshot_drift.py` grades the block's NEWEST snapshot bullet against the board
  at the tip the bullet itself names: `git cat-file -e <tip>` first, so a non-resolving label is
  itself a FAIL naming the label (the `ac844cb` precedent the block documents), then the
  task-row/event pair and status split derived from `git show <tip>:.coding-hermes/board/…`,
  and the `boardctl validate` warning count derived by validating a copy of the tip's board
  files in a temporary directory. Invocation: `python3 scripts/board_snapshot_drift.py`
  (exit 0 PASS naming every derived value, 1 stale or refused with
  `DRIFT: docs/BOARD.md measured-state block is stale`, 2 usage); on a host
  without the fleet `boardctl` binary (hosted CI runners) the warning-count
  leg prints a named skip note instead of failing — the tip label, pair and
  split stay enforced everywhere. `tests/selftest.sh` §85
  proves the checker green on the shipped block and red on a corrupted count and on a
  non-resolving tip; both red and green outputs are recorded in
  `docs/audits/cf081-snapshot-drift-evidence.txt`.

**Board law (CF-344, AC3).** The owner's board rules existed only as chat when the mapping seats
counted this slice: 23 distinct requirements, 9 covered, 14 gaps (CF-344 reasoning; filed by
`d1b97a6`, "board: the requirement map — 79 stated requirements, 48 with no document, filed as
CF-344..CF-353"). They are written here, and every quote cites text that exists in this
repository:

1. **Every write goes through `boardctl`, with a read-back.** Written as §Write rules 2 and 6 of
   `docs/BOARD.md` and as the boardctl block above (AC1/AC2). Owner-authored written form:
   "Append only. Never rewrite the file wholesale; after any write, assert the line count."
   (AGENTS.md:55).
2. **A disproved premise is superseded or named — it never stays closed silently.** When a
   measurement disproves a row's premise, the row is updated with the contradiction named, and a
   pass that stops reproducing keeps the row open. Owner-authored written form (AGENTS.md:82–83,
   `Conventions`): "When a measurement contradicts a document, the document is corrected in the
   same commit and the contradiction is named in the message." Demonstrated in this repository's
   history: `d389fb7a` measured a PASS and closed against it, and `c91baf1d` re-opened the row
   when the same documented command stopped reproducing ("the las-02 PASS did not reproduce,
   CF-489 stays open"); `2f085d5f` re-opened CF-049 as "(premise disproved)".
3. **File, then execute.** The durable record — the row, with its falsifiable acceptance
   criteria — is filed before the work it describes is executed, so the work has a written
   premise to be graded against and the board, not chat, is the work queue. This rule's owner
   quote is not findable in this repository's published surfaces; it lives in the board row
   CF-344, and the rule is stated here citing that row's reasoning rather than invented.
4. **An empty board is intake, not an answer.** A lane that reads an empty or unworkable board
   has not been told "nothing to do": it goes and asks the owner, and never mints filler work or
   reports an empty run as a healthy answer. The scheduler-side sibling of the distinction is
   already written: "An unreadable or stale board is `UNKNOWN`/`DEFERRED`, never an empty board"
   (`docs/handbook/chapters/M9-scheduler.md:400`). Like rule 3, the owner quote is not findable
   in-repo; it lives in the board row CF-344.
5. **Completed rows have a delivery target.** A row is not finished when `boardctl update
   --status complete` succeeds; the closeout — the verdict, the evidence pointers and what the
   completion means — is delivered to the owner's channel, so a completion is announced, not
   merely stored. The owner quote is not findable in-repo; it lives in the board row CF-344. The
   closeout chain itself is normative in §15.4: the settlement order ends at a read-back
   receipt, not at the verdict.
6. **Kanban is absent from the written corpus — and stays so.** Measured 2026-11-22:
   `git grep -in kanban HEAD -- specs docs/BOARD.md AGENTS.md docs/UNIT-MAP.yaml
   docs/MASTER-DOC-SCHEMA.md` → 0 hits, and the chapter corpus names it once —
   `Guard.KanbanQueueSize` (`docs/handbook/chapters/M10-crier.md:158`), crier's guard queue
   depth, the `internal/guard/kanban.go` side-effect surface the quorum seats named. No page
   defines a kanban board or board law for one. (The row's census said "zero times in
   docs/master or specs"; `docs/master` is the skeleton's output directory and this tree does
   not carry it, so `specs/` — which alone measures zero — is the live half of that claim.)
   The absence is the finding; kanban is not designed here (CF-344).

## 4. Dependencies

**4a. Runtime dependencies**

| Dependency | Version constraint | Where | How absence is detected |
|---|---|---|---|
| external `boardctl` executable | version reports `dev` | `PATH` (`~/.local/bin/boardctl`, measured) | `scripts/boardctl` exits 127 with "boardctl executable not found on PATH" |
| bash + python3 | any / 3.x | control host | command-not-found |
| jq (append path) | any | control host | jsonl row append via `jq -c . row.json >> file` |

**4b. Library contracts**

| Import | Provider | Contract relied on | If it changes |
|---|---|---|---|
| `boardctl` verbs | external executable (this repo's `scripts/boardctl` is a thin wrapper that `exec boardctl -C "$ROOT"`) | 20 subcommands: `init list show next-id create update event header validate sweep-status normalize-statuses normalize-board doctor version stats render import serve install umbrella` | a verb rename breaks every board script; the wrapper does not implement any verb itself |

**4c. Service contracts** — see §6.

## 5. Settings register

| Setting | Default | Range | Governs | What breaks if changed |
|---|---|---|---|---|
| `-C <repo-or-board-dir>` | none (wrapper forces `-C "$ROOT"`) | a board dir | which board the verb targets | the wrapper pins it to the repo root so a bare `boardctl` cannot hit the wrong board |
| `update --status complete` | — | requires `--evidence-run-id` | row closeout | a completion without a bound run id is **refused** (`boardctl update --help`; TR-251) |
| `create` / `update` (id, fingerprint) | — | unique id; unique finding fingerprint | row identity | a duplicate id is refused (`task id "…" already exists — create aborted`); a duplicate finding fingerprint is refused |
| `validate [--strict-keys] [--fail-on dangling-dep]` | — | flags | semantic validation strictness | `--strict-keys` tightens key uniformity; `--fail-on dangling-dep` promotes a dangling dependency from warning to failure (`boardctl validate --help`) |

## 6. Contracts in and out

Canonical IDs come from the 31-entry Part IV §IV.2.4 registry. The table below retains historical source coverage, not target qualification. Local ids are
retired; each row carries the CT id its peer chapter cites.

| ID | Peer | Direction | Producer `file:function` | Consumer `file:function` | State |
|---|---|---|---|---|---|
| CT-14 | foreman | in | **external** — the foreman lives outside this repo; `grep -rn boardctl scripts/` matches the wrapper itself (`scripts/boardctl:2,9,11,15,16,21`), `board_lock.py:19,108,110` (its own `consumer_count` grep over the wrapper), `handbook_spine.py:58,75,78,79` (comments naming boardctl as a boundary peer), and `gen_unit_map.py:45` (a name list). No in-repo producer invokes `boardctl create` | the JSONL store `.coding-hermes/board/{tasks,events}.jsonl`, appended via the external `boardctl` binary (a file, not a function) | **UNVERIFIED** — the store is measured (357/520) but the foreman→board write wire is not exercised in this repo |
| CT-13 | gitreins | in | **external** — the judge's verdict file (written by the gitreins binary, not in this repo) | `boardctl update --status complete` (the external binary; completion REQUIRES `--evidence-run-id`) | **UNVERIFIED** — an inherited earlier state read "broken (OUTLINE §IV)"; the gitreins-verdict→board-close path was not re-run |
| CT-10 | node | in | **external** — no in-repo producer writes a board row event: `grep -nE 'boardctl|tasks.jsonl|events.jsonl' scripts/node-bus-worker.py` → 0 matches | the JSONL store (the `boardctl` binary, out of scope) | **broken** — OUTLINE Part IV marks `node → board` broken; the node worker does not write board rows |

All three rows carry no in-repo function on either side because every side is an external peer
(the foreman, the gitreins binary, the `boardctl` binary, and the JSONL store). The honest state
is therefore **UNVERIFIED**/**broken** per OUTLINE, not "works" — a "works" verdict attached to an
unnamed side is a rumour with a verdict. CT-10, CT-13 and CT-14 are
boundary contracts.

### Board integrity

The `tests/selftest.sh` board gate requires every non-empty JSONL board to end in a newline.
An unterminated final record is reported as one unterminated row and fails the gate; it is
not counted as a valid record. An empty board remains valid and reports `PASS  0/0 rows parse`.
This describes the selftest gate, not the separate `board_read.py` or external Boardctl behavior.

ch:trace row=CF-048 spec=docs/handbook/chapters/M4-board.md#board-integrity wave=none:serial test=tests/selftest.sh::board-arm-unterminated-tail doc=docs/handbook/chapters/M4-board.md evidence=tests/selftest.sh::board-arm-unterminated-tail witness=none:local-fixture verdict=none:foreman-judge commit=none:worker-commit memory=none:foreman-writes

## 7. Verification

| Check | Command | Expected | Last run | Result |
|---|---|---|---|---|
| store census | `jq -r '.id' .coding-hermes/board/tasks.jsonl | wc -l` | 513 rows | 2026-11-14 | PASS (513) |
| events count | `wc -l .coding-hermes/board/events.jsonl` | 774 lines | 2026-11-14 | PASS (774) |
| drift | `python3 scripts/board_drift.py check --workdir ~/code-factory --ref origin/main` | byte parity, RESULT OK | 2026-11-14 | **PASS** — `RESULT: OK`, byte parity clean, `513 vs 513 rows; 0 divergent ids`, HEAD=origin/main=`70519fcc` |
| semantic validate | `scripts/boardctl validate` | RESULT OK with named warnings | 2026-11-14 | **PASS** — `513 tasks, 774 events, 0 fixtures`, `key uniformity 511/513 (2 drift: acceptance/chapter/created/model)`, `RESULT: OK (89 warning(s))` |
| lock adjudication | `scripts/board_lock.py` on an absent / unheld / unreadable / held lock | ABSENT / HELD / RESIDUE / ERROR named (`board_lock.py:166-185`) | 2026-11-14 | **PASS** — absent → `ABSENT` exit 0; 0-byte → `RESIDUE consumers=0 commits_after_mtime=unknown` exit 0; chmod-000 → `ERROR … probe=open-failed … UNKNOWN` exit 3 (CF-259); HELD arm is `tests/selftest.sh` §33 |
| duplicate id refusal | `boardctl create --id CF-289 --title x` (scratch board root) | refused, board unchanged | 2026-11-14 | **PASS** — `task id "CF-289" already exists … create aborted` exit 1, 513 rows before and after |
| evidence census (report) | `python3 scripts/board_evidence_check.py` | names the store population with run-dir counts, the accepted/derived split and the `new=` ids; a complete row that names no evidence in either accepted shape is named | 2026-11-17 | **REPORT, not a gate** — measured in this checkout: `stores: … history=….gitreins/history (182 run dirs)`, `62 accepted findings of 64 findings, new=CF-470,PERF-018, cleared=0`, `checked 183 complete rows, 64 unresolved`, against `107 unresolved` with an empty `--history-root`. The count is checkout-dependent by construction (see the population rule below), so the CF-398 arm grades the checker's contract on fixtures rather than this census (CF-475). The 4 zero-evidence rows (CF-289, CF-305, P5G-34, CF-422) print as `ZERO-EVIDENCE <id>`; the two `new=` ids are runs absent from this store (CF-470's GitHub run `43936119176`, PERF-018's lane run), i.e. population, not new debt. The dict-bundle shape resolves since CF-486: CF-473's `{commit, commands, artifacts}` bundle is no longer reported, and the 62 accepted rows still fail `--strict`: closing them is board work, not instrument work |
| selftest arms | `bash tests/selftest.sh` | `SELFTEST: PASS` | 2026-11-14 | **RED before this tick, green after** — §67 `tests/test_lane_config_readonly.py` failed `cannot read projects table: no such column: cooldown_s` at `70519fcc`; fixture repaired in this tick (see CF-439) |

**Re-measured 2026-11-14 (sync lane, tip `70519fcc`).** The 2026-11-07 values this table used to
carry are superseded: the store has grown from 357 rows / 520 events to **513 rows / 774 events**, and the
`DRIFT (4 failed)` verdict no longer reproduces — `board_drift.py` returns `RESULT: OK` with byte
parity and 0 divergent ids, because the CF-150 working-copy transition it described was committed.
`boardctl validate` moved from 7 to **89 warnings**; the warning classes are the same
(free-form `guard_result`/`ci_result` values, priority/title disagreements, duplicate event ids
from historical ticks, headerless board), and warnings are still distinct from failures.

Two findings from the same measurement, both filed rather than silently repaired: the evidence census
could not see a complete row whose evidence is empty (CF-438, repaired 2026-11-16 — see the allowlist
policy below), and the CF-304 fixture had been stale
since `8d6b303b` (2026-11-14 11:19) added cooldown columns to `read_rows()`, leaving the selftest red
on the published tip with no gate that noticed (CF-439). The fixture is repaired here so the arm's
evidence runs again.

**Committed-tree drift mode (2026-12-02, CF-476).** The drift row in the table above measures
the WORKING COPY, which in a checkout four lanes share also measures whichever sibling holds an
uncommitted row — the way CF-421's judge FAILed a correct change while the same command was green
at its landing tip. `python3 scripts/board_drift.py check --workdir <path> --ref origin/main
--committed` compares `HEAD:.coding-hermes/board/<file>` against `<ref>:<file>` for both board
files and still measures the worktree copy, printing a difference from HEAD as a named
non-failing `NOTE  worktree — tasks.jsonl: differs from HEAD — uncommitted ids: <ids>` line. A
divergent COMMITTED row still prints `RESULT: DRIFT` and exits 1; `--committed` with
`--published-dir` exits 2 as a usage error. Measured on a detached worktree of `6d0d532e`: clean
tree → `RESULT: OK`; one row (`CF-9999`) appended and left uncommitted → default mode
`RESULT: DRIFT (3 failed)`, committed mode `RESULT: OK` plus the NOTE naming `CF-9999`; the same
row committed → `RESULT: DRIFT (4 failed)`, exit 1. `tests/selftest.sh` arm 29 carries all three
directions plus the usage refusal, asserting the default mode still reds the worktree-only tree
so the arm cannot pass on the pre-fix behaviour. The row-selection rule this implies (criteria
must name the commit they measure, never the live shared worktree) is written in
`docs/BOARD.md` §Committed-tree mode.

**Population rule (2026-11-16, CF-475).** Evidence resolves against two stores with
different lifetimes: the committed `events.jsonl`, and `.gitreins/history`, which
`.gitignore:12` keeps out of git and which is therefore absent from every fresh clone and
from CI. The derived finding count is a property of the **checkout**, not of the committed
tree. Measured on one commit: `checked 176 complete rows, 62 unresolved` here, where the
store holds 173 run dirs, and `checked 176 complete rows, 104 unresolved` with
`--history-root` pointed at an empty directory. The rows behind that difference are not new
debt — their run directories exist only on the machine that ran them — and GitHub runs
`43955312382` (`430ae7a7`) and `43952756581` (`4382a38a`) failed on exactly that
denominator. A gate may not assert a number that moves with the population, so this one
stopped asking for it.

The CF-398 arm of `tests/selftest.sh` grades the checker's **contract** on the fixtures
under `tests/fixtures/board_evidence`, and that holds in any checkout: `resolvable` reports
`checked 1 complete rows, 0 unresolved` and exits 0 in both modes; `unresolvable` and
`empty_evidence` are named (`UNRESOLVED FIXTURE-UNRESOLVED missing-fixture-run`,
`ZERO-EVIDENCE FIXTURE-EMPTY-EVIDENCE`) and exit 1 under `--strict`; and a one-row board
whose id the allowlist accepts exits 0 plain and 1 under `--strict`. Both directions are
red-provable: deleting the `ZERO-EVIDENCE` branch makes the empty-evidence arm fail, and
neutering `--strict` makes the accepted arm fail.

**Evidence-allowlist policy (2026-11-16, CF-438).** The expected count is not derived from
the rows the checker grades — that is what let an empty `detail.evidence` raise the baseline
by being omitted. `scripts/board_evidence_check.py:ACCEPTED_UNRESOLVED` is an explicit list
of row ids dated 2026-11-16: the 58 complete rows naming an evidence run absent from this
store, plus the 4 rows whose evidence pointer is empty (CF-289, CF-305, P5G-34, CF-422) —
62 accepted ids. A complete row with no run id is reported as `ZERO-EVIDENCE <id>`, never
counted as resolved. The census carries the accounting:

```
stores: events=.coding-hermes/board/events.jsonl history=.gitreins/history (173 run dirs)
allowlist: dated 2026-11-16, 62 accepted ids, 62 accepted findings of 62 findings, new=none, cleared=0
expected_unresolved=62 (accepted by the 2026-11-16 allowlist, not derived from the findings)
checked 176 complete rows, 62 unresolved
```

`expected_unresolved` is the number of findings the allowlist names, so a complete row
nobody has accepted appears under `new=` and leaves the expected number below the reported
one. That inequality is asserted on a fixture board, never on the live census (population
rule above). Adding an id is a dated act of acceptance; `cleared=<n>` counts accepted ids
that no longer fail and is the prompt to prune the list.

**Evidence-shape rule (2026-11-17, CF-486).** A `complete` row's `detail.evidence`
is accepted in two shapes: a LIST of `{"run_id": ...}` pointers, each of which must
resolve in `events.jsonl` or the GitReins history store, and a DICT bundle
`{commit, commands, artifacts}`, which resolves when its named commit appears in one
of those two stores or one artifact it lists exists in this tree. A row whose
evidence is an empty list, an empty object, or otherwise yields no pointer at all is
`ZERO-EVIDENCE`; a dict bundle in which no pointer resolves is `UNRESOLVED` naming
every pointer it tried. Reading only the list shape reported the `boardctl` closeout
CF-473 as `ZERO-EVIDENCE`, which is how a legitimate closeout turned the tracked
suite red. `tests/test_board_evidence_check.py` grades all six arms on one fixture
board — list, dict resolved by artifact, dict resolved by commit, a dict in which
nothing resolves, an empty list and an empty object — and prints their verdicts.
`docs/BOARD.md` §"Closure evidence shapes" carries the same rule.


**Drift re-measured.** The CF-270
divergence is reconciled (commit `4dc0ef0` closed CF-270 and is in `origin/main`), but a
**different, newer divergence exists**: `board_drift` at HEAD `fbc19cb` returns
`RESULT: DRIFT (4 failed)` with **1 divergent id — CF-150** (workdir `in_progress` vs published
`pending`). The cause is an **uncommitted working-copy transition**, not a committed divergence:
event 520 (`task_id: CF-150`, `actor: foreman`, `2026-11-07T06:09:41`, `status: in_progress`) was
appended to the working copy but not committed, so `origin/main` still carries CF-150 as `pending`.
`HEAD == origin/main == fbc19cb` (the `HEAD ancestry` check PASSES); only the working copy differs.
This is exactly the state `board_read.py` is designed to resolve — it reads the
canonical `origin/main` board when the working copy disagrees. The divergence is not a board defect
to reconcile in-band; it is the panel loop's own runtime state and is documented, not "fixed".

**Census-vs-validation correction (F4-2).** The `jq -r '.id' … | wc -l` check is a **census**,
not integrity validation. The real validation is `boardctl validate`, which returned
`RESULT: OK (7 warning(s))` — the warnings are free-form `guard_result`/`ci_result` values
(outside the `{PASS,FAIL,SKIP}` vocabulary), a priority/title disagreement (CF-150, CF-192,
CF-371), a duplicate event id (line 337), and a headerless board (header checks skipped). Warnings
are distinct from failures; `--strict-keys` and `--fail-on dangling-dep` tighten the gate.

## 8. Metrics

**RED — none (absence-proved).** The board emits no counters or gauges as a service —
`grep -nE 'prometheus|Counter|Gauge|Histogram|/metrics' scripts/board_lock.py scripts/board_drift.py`
→ 0 matches. Row counts are derived by `jq`/`wc`, not emitted. Churn, close-rate and age are all
derived by hand.

## 9. Log lines (verbatim)

`boardctl` is an external binary (`~/.local/bin/boardctl`, measured — not in
this repo), so these strings carry no in-repo `file:line`; the `validate` and `drift` rows are
quoted from run output (2026-11-07, rev `fbc19cb`); the duplicate-id row is
carried from an earlier capture (N9):

| Level | Line | Emitted when | Kind |
|---|---|---|---|
| — | `boardctl: task id "%s" already exists in tasks.jsonl — create aborted` | duplicate id (captured from `boardctl create --id CF-357`) | evidentiary |
| — | `[warn] tasks.jsonl line %d (task %s): guard_result "%s" is free-form — not in the guard_result vocabulary {PASS,FAIL,SKIP} …` | validate (captured from `boardctl validate`) | evidentiary |
| — | `RESULT: OK` / `RESULT: OK (7 warning(s))` (`board_drift.py` / `boardctl validate`) | drift/validate completes | evidentiary |

## 10. Failure modes, indications and recovery

| Failure | Presents as | Distinguished from | Recovery |
|---|---|---|---|
| Stale lock (RESIDUE, clean scan) | `board_lock.py` → `RESIDUE consumers=<n> commits_after_mtime=<n>` from a clean scan | a held lock (HELD names a live `holder=pid-N`/`flock-eagain`) | the file is not a barrier; proceed and file a row to remove it deliberately — never delete it in-band (CF-119) |
| Probe error (ERROR, degraded observation) | `board_lock.py` reports `ERROR lock=… probe=open-failed …`, exit 3 (CF-259) | a successfully probed RESIDUE | do not write; repair permissions/filesystem and rerun. The older error-discarding RESIDUE behavior is superseded, not the current diagnostic. A partial process scan remains unproven until a complete probe succeeds |
| Live holder (HELD) | `board_lock.py` → `HELD holder=pid-N` or `HELD holder=flock-eagain` | a residue | wait; the holder is live, do not force the lock |
| Duplicate id / fingerprint | refused on append (`already exists … create aborted`) | a valid new row | use a new id or resolve the duplicate finding |
| Rule set only in chat | nine board rules have no module home | a written law | written in tree (CF-344): the board-law record in §3 and `docs/BOARD.md` §Write rules; the row's closure and evidence binding stay with the foreman |
| Rows duplicating a module's defect table | same defect in two places | a single source of truth | **OPEN** — CF-363 |
| Sibling reversion | a staged stale row copy reverts a closeout | a real change | normalize the sibling's stale copy after a supersession |

## 11. Limits and margins

- Rows are addressed by `id` + `status`, never index (a positional offset is not a durable key).
- `--status complete` without `--evidence-run-id` is refused (`boardctl update --help`, TR-251).
- `boardctl validate` distinguishes warnings from failures; a headerless board skips header checks.
- The `flock_probe` is advisory only: it proves *someone* holds an exclusive flock, not *who* or
  *why*; the `/proc/<pid>/fd` scan is subject to permission/race limits (`:60-61` skips
  un-inspectable pids).

## 12. Cross-references

- The board's written law: `docs/BOARD.md` §Write rules (boardctl-only writes, read-back after
  write) and §3's board-law record (CF-344).
- F5 LANDING writes the board row a landing closes (M3).
- **M9 SCHEDULER reads board rows as admission gates** — `internal/scheduler/admission_mode.go:230-242`
  is the board-ownership/workability admission decision. **M10 CRIER does not** (B04): a source
  search across crier's Go files finds no `tasks.jsonl`, `board_ownership`, `boardWorkable` or
  board/admission terminology — the bus operates on inbox messages and leases.
- M6 DOCUMENTATION's gate reads `_facts.md`; board rows are the evidence of record.

## 13. Evidence of record

- Store: `.coding-hermes/board/tasks.jsonl` (357 rows), `events.jsonl` (520 lines).
- `docs/UNIT-MAP.yaml:122-138` (M4 S1–S2).
- Board rows: CF-344, CF-363, CF-119, CF-378 (CF-270 is now `complete` in both copies — reconciled, F4-4).
- **Findings:**
  - **F4-1** (carried) — `scripts/boardctl` is a wrapper (`exec boardctl -C "$ROOT"`, exit 127
    when absent); the external `boardctl --help` lists 20 subcommands, version `dev`.
  - **F4-2** — the `jq` id-count is a census, not integrity validation; `boardctl validate` (with
    `--strict-keys` / `--fail-on dangling-dep`) is the validation.
  - **F4-3** (carried) — CT-14/CT-13 (foreman→board / gitreins→board) states corrected from "works"/"broken" to **UNVERIFIED**: every
    side is an external peer, so no in-repo file:function exists to name.
  - **F4-4** (resolved) — the CF-270 divergence is **reconciled**: commit `4dc0ef0` closed CF-270 and
    is in `origin/main`; the earlier pre-reconciliation DRIFT (CF-270 workdir `pending` vs
    published `complete`) is superseded. A *new*, unrelated divergence (CF-150) is F4-6, not a
    CF-270 regression.
  - **F4-5** (B04) — the board-admission gate belongs to M9 alone; crier has no board admission.
  - **F4-6** (new) — `scripts/board_read.py` (added in `dbf810b`) is a new board READ
    unit not in OUTLINE's S1/S2 split; it resolves the board from `origin/main` first, the dirty
    working copy only when no remote exists. And `board_drift` now returns `RESULT: DRIFT (4
    failed)` with 1 divergent id (CF-150: workdir `in_progress` vs published `pending`) — an
    uncommitted working-copy transition (event 520, actor `foreman`), not a committed divergence;
    HEAD == origin/main == `fbc19cb`. Documented, not reconciled in-band.

## 14. Wave-2 redline — review requirements (target behavior vs implementation coverage)

Per the CF2A-01 review handoff (§1.7, §2): **approved target behavior governs this chapter**; the
store census, drift measurements and grep counts in §§1–13 are implementation coverage evidence,
not authority. Resolved architecture applied throughout: the foreman runs inside its Bunker with
Crier as the launch/return boundary (handoff §1.1); DuckBrain memory is a separate system — the
board is **not** the project memory (§2 stands).

### 14.1 Resolution status of R1–R8

The following map records which review requirements are answered normatively by §15 and which remain open.

| Requirement | Subject | Normative answer | Status | Proof |
|---|---|---|---|---|
| R1 | Per-project placement and Boardctl engine | §15 names the per-project board identity and Boardctl's validation role, but does not specify the pinned supported Boardctl release, installation/compatibility contract, or cross-host copy synchronization. | open | none |
| R2 | Shared eligibility/dependency rule | §15.1 defines one reducer and eligibility oracle for Boardctl, the board reader, Scheduler and foreman, including dependency validation and lifecycle handling. | resolved | none |
| R3 | Authoritative revision and copies | §15 and §§15.1–15.3 make the published ref authoritative, assign the broker as publisher, bind observations to the remote Git OID and freshness, and enforce protected-ref claim CAS and fencing across clones. | resolved | CV-04-A, CV-04-B, CV-04-D, CV-04-E |
| R4 | Empty, unreadable, malformed and stale observations | §15.1 names read statuses, but does not complete the required reader-observation contract for all missing/unreadable/stale/malformed cases, partial observation, and alert/repair behavior. | open | none |
| R5 | Accepted verdict and published closeout proof | §15.4 defines the staged-guard, judgment, publication, closure-CAS and remote-readback order, with validators and failure behavior. | resolved | none |
| R6 | Partial-write recovery | §§15.1 and 15.3 define row/event pairing, staging and CAS failure states, partial-publication detection, operation-journal recovery, corrective publication, restore validation and admission re-enable. | resolved | CV-04-C, CV-04-G |
| R7 | Scheduler-facing reads and ownership | §15 does not draw the scheduler-facing read paths or assign the owners across Scheduler, foreman, claims and published state. | open | none |
| R8 | Required board metrics | §15 does not define the required board metric set with units, dimensions, ownership, denominator policy and acceptance verification. | open | none |

**R1 — Per-project placement with Boardctl as the shared engine (required).** The board lives
**in each project repository** — the store at §1 is this repo's instance of a per-project store,
not one central Code Factory board. Boardctl is the separately maintained shared **engine** acting
on that per-project store (the §3 wrapper/§4 dependency rows are the integration seam). The
chapter must state: per-project board identity/root, the pinned supported upstream Boardctl
release and its installation/compatibility contract (the `dev` executable and the public v0.2.0
release are distinct facts; §13's version finding is the coverage evidence), and how copies of a
project repo and its board **synchronize across hosts** — a boundary/dependency must still be a
specified interface (review notes M4, observations and proposals).

**R2 — ONE eligibility/dependency rule shared by every consumer (required).** Exactly one
canonical eligibility/dependency rule must be written and shared by **Boardctl, the board reader,
the scheduler (M9) and the foreman**. Current coverage shows conflicting definitions: the reader
counts blocked/deferred as satisfied dependencies (§13 F4-6 context; `board_read.py` TERMINAL
vocabulary), while the scheduler scanner requires completed-vocabulary prerequisites and excludes
blocked/deferred — and the Figure 0.2 requirement is that blocked/deferred remain **incomplete**.
The normative rule must decide blocked-vs-deferred representation, deferral reason/review/return
path, cancelled prerequisites, fixtures and missing-dependency/cycle handling, and every consumer
must be aligned to it; eligibility is defined separately from open-row count (review notes M4,
proposal "one lifecycle and workability definition").

**R3 — Authoritative revision and copies (resolved in §15.2).** The chapter defines which board state
— local working copy, node copy, control-host copy, published ref — is **authoritative** for
scheduling, claims and closeout; bind every read to repository/ref/commit and freshness; assign
the publish-vs-refresh owners (refresh before admission, publish/refresh at lane end); explain
how an uncommitted in-progress claim (the measured CF-150 divergence, §7) stays visible when the
published state still says pending; and defines an atomic claim/revision precondition across
dispatchers plus recovery of abandoned claims, so independent clones cannot schedule the same
task. Which actor publishes versus merely refreshes is required content, not optional detail
(review notes M4, proposal "authoritative copies, freshness and claims"). Resolved normatively in §15.2 (and §15.1 for the reducer): the published ref and broker CAS are authoritative for claims, with revision-bound observations, fencing and recovery across clones.

**R4 — Empty vs unreadable/malformed/stale are distinct observations (required).** The reader
contract must return separate, named results for: healthy-empty board, no-workable-items, missing
board, unreadable/stale source, skipped/corrupt rows, and invalid dependencies — and must state
whether partial observation is allowed, what remains visible, what blocks scheduling, and how
alerts/repair work. Current coverage shows the gap: the reader silently skips malformed JSON and
returns success for a missing board (§13 F4-6 context), so an empty list can stand for an
observation failure — that must never satisfy the target contract, and the reader's
skip-vs-error behavior, the scheduler's malformed-work policy and the validation/flight-card
guarantees must be unified (review notes M4, proposal "corrupt or unavailable board semantics").
§7's stale-RESIDUE/ERROR rows are the same distinction applied to locks.

**R5 — Closure bar: accepted verdict + published proof (required).** A row closes only on the
mandatory evidence chain: task/acceptance criteria → run → passing verdict and required checks →
exact tested tree/commit → applicable merged/**published** object and proof → durable artifact
references → authorized completion event — with a named validator for every link, including
non-code tasks and any explicitly permitted exceptions. Mere provenance or the existence of an
evidence directory is **insufficient**; a run id, an optional commit field, or a census of rows
carrying references is not proof of a passing verdict or current-main publication. The upstream
completion gate (provenance + evidence-run requirement, §6 CT-13 row) is a reusable component;
the chapter must assign the checks it does not perform (verdict payload, tree equivalence,
remote-main ancestry) and define malformed/missing/expired/mismatched evidence plus retry/idempotent
closeout behavior (review notes M4, proposal "evidence sufficient for completion").

**R6 — Partial-write recovery (resolved in §15.3).** Row updates and event appends are two file writes; a
lock around them is not a transaction. The engine can persist a task row and then fail its audit
event (upstream write path, review notes M4 source findings) — the chapter defines
recoverable partial-result statuses, operation/event identity, replay/deduplication and repair so
callers neither assume nothing happened nor blindly repeat a completion, plus backup/restore
consistency across rows, events, evidence and the git revision, validated before scheduling
resumes. Resolved normatively in §15.3: staging and publication failures have distinct statuses, operation-journal recovery and corrective row/event settlement, with restore validation before admission resumes.

**R7 — Scheduler-facing reads in the text (required).** M9 reads board rows as its admission
gates — that outgoing contract belongs in this chapter's text and in Figure 3.4 (the figure's
"no outgoing cross-system contract" label is a specification omission to fix, review notes M4
observations). The claim/sync paths between scheduler reads, foreman claims and published state
must be drawn and owned; CT-10/13/14 are direct or mediated paths to be reconciled — a worker
need not mutate the board directly if an explicit foreman contract owns that action (resolved:
the foreman, via Crier, is the return path; the scheduler records).

**R8 — Required board metrics (required).** Task counts by canonical status and by
workable/unmet/unknown eligibility, oldest pending/blocked/deferred ages, claim/transition/closeout
rates, evidence rejections vs independently verified completions, parse/validation failures,
duplicate suppressions, lock wait/contention/unknown outcomes, drift/freshness/publication lag,
conflicts, partial writes and repair/replay results — each with units, bounded dimensions,
emit/collect/readout ownership, empty-denominator policy and acceptance verification (review
notes M4, proposal "required board metrics"). Upstream stats/doctor reports (§4b verb surface)
are reusable components; a grep proving no Prometheus calls is coverage evidence, not the metric
design.

## 15. Normative board authority, claim and closeout contract (P5-B-04/20–23/26)

The project board identity is `{project_id:ID,board_id:ID,repository:Repository,
canonical_ref:GitRef}`. The authority is the configured published ref, not any clone
or local lock. Part I §1.9.6 fixes its compare-old-OID operation and transaction
marker. This section supplies validation, storage and recovery. The broker is the
only principal permitted to update the protected canonical ref; force pushes, deletes,
non-broker writes and writes omitting the validator are denied by server policy.
If the forge cannot enforce that policy, readiness refuses `BOARD_CAS_UNSUPPORTED`.
Boardctl constructs/validates requests; it is not a second claim authority.

### 15.1 Append-only row images, events and reducer

Target board format is `cf.board.v1`. Both JSONL files start with exactly one header
`{schema_version:"cf.board.v1",kind:"header",project_id:ID,board_id:ID}`.
Subsequent lines are RFC 8785 objects plus LF, no blank or unterminated lines.
Tasks are full immutable row images, not in-place updates. Repeated task id is legal
only with consecutive revisions; duplicate `(id,revision)` is corruption even when
bytes agree. Old headerless stores require an explicit migration with preserved
original evidence; readers do not silently infer a new schema.

Canonical storage comprises `initiatives.jsonl`, `tasks.jsonl` and `events.jsonl`.
The first two carry full immutable row images; the third carries every initiative and
task transition in canonical commit order. An Initiative has
`schema_version:"cf.initiative.v1"`, `kind:"initiative"`, `id:ID`, `project_id:ID`,
`revision:PosInt`, `operation_id:ID`, `title:Text`,
`status:proposed/accepted/cancel_requested/cancelled/accepted_delivery`,
`acceptance_criteria:Criterion[1..1024]`, `task_ids:ID[]`, `accepted_by:ID|null`,
`accepted_at:Time|null`, and `input_digest:SHA`. `task_ids` is a unique bytewise-sorted
set. `accepted_by` and `accepted_at` are nonnull in `accepted`,
`cancel_requested`, `cancelled` and `accepted_delivery`, and remain null only in
`proposed`; cancellation preserves the acceptance provenance. The initiative
owner is `accepted_by` or that principal's authenticated delegate. Initiative `edit` may change criteria/task membership before
acceptance and may add tasks afterward; either increments revision and invalidates a
prior delivery acceptance. `accepted_delivery` additionally requires the
project-acceptance record in VII.18, not merely closed tasks.

TaskRow is the sole task type; `task.v1` is a retired name, not a second record. It has
exact fields `schema_version:"cf.board-task.v1"`, `kind:"task"`, `id:ID`,
`initiative_id:ID`, `revision:PosInt`, `operation_id:ID`, `title:Text`,
`status:pending/in_progress/blocked/deferred/cancel_requested/cancelled/complete`,
`complexity:integer[1,10]`, `reasoning:Text`,
`acceptance_criteria:Criterion[1..100]`, `depends_on:ID[]`, `created_seq:UInt`,
`paths:string[1..1024]`, `resources:Resource[]`, `fixture:boolean`,
`created_at:Time`, `updated_at:Time`, `claim:Claim|null`,
`cancel_request:CancelRequest|null`, `deferral:Deferral|null`, and
`completion:Completion|null`. The header supplies project_id; it is not duplicated in
a task. `depends_on`, `paths` and `resources` are unique bytewise-sorted sets. A path
is a normalized repository-relative prefix; `.` declares repository-wide/generated
effects. Resource is `{name:ID,mode:exclusive/shared}` with unique names.
`created_seq` is immutable and unique within an initiative.

Criterion is exactly the canonical closed `cf.criterion.v1` object frozen by
`docs/SYSTEM-MODEL.yaml` and `conformance/schemas/cf2a.criterion.schema.json`:
`{schema_version:"cf.criterion.v1",id:ID,description:Text,argv:string[1..64],
cwd:string,timeout_s:integer[1,1800],expected_exit:integer[0,255],oracle_digest:SHA}`.
This chapter declares no local
criterion field list and adds no serialized alias. `description` is the one human
text field; `text` and `verification` are **legacy projection names** that survive
only as migration evidence and are never executable canonical fields. A legacy
`{id,text,verification}` row is read by the named lossless adapter only when it can
supply executable `argv`, `cwd`, `timeout_s`, `expected_exit` and `oracle_digest`;
otherwise the object remains evidence, the row is `MIGRATION_INCOMPLETE`, and no
consumer may execute it. `argv` executes directly without a shell; `cwd` is a safe
repository-relative path; `oracle_digest` identifies the versioned assertion and
fixture code. Criterion order is meaningful and IDs are unique within the owning
initiative/task. The storage projection is this object; the display projection renders
`description` and never re-serializes a second name. The criterion round-trip is
CV-04-A.
Claim is `{claim_id:ID,claimant_id:ID,claim_generation:PosInt,lease_expires_at:Time,
owner_fence:Fence}`. CancelRequest is `{requested_by:ID,reason:Text,requested_at:Time,
quiescence_evidence_refs:EvidenceRef[]}` and is required for cancel_requested/cancelled
and null otherwise. Deferral is `{reason:Text,owner_id:ID,review_at:Time,
return_condition:Text}`; required for deferred and forbidden otherwise.

Completion is `{run_id:ID,change_id:ID,implementation_commit:GitOID,
integration_commit:GitOID,staged_guard_ref:EvidenceRef,
source_judgment_ref:EvidenceRef,integrated_judgment_ref:EvidenceRef,
publication_ref:EvidenceRef,criteria_evidence:Evidence[],evidence_refs:EvidenceRef[]}`
and is required only for complete. Evidence is
`{criterion_id:ID,run_id:ID,commit:GitOID,tree_digest:SHA,argv_digest:SHA,
exit_code:UInt,stdout_digest:SHA,stderr_digest:SHA,started_at:Time,finished_at:Time,
outcome:pass/fail/unknown}`. There is exactly one Evidence per task criterion in
criterion order; every run_id equals Completion.run_id and every outcome is pass for a
completed task. The referenced implementation/integration is the tested parent,
never the closure commit itself (M3 §17).

Event is `{schema_version:"cf.board-event.v1",event_id:ID,operation_id:ID,
subject_kind:initiative/task,subject_id:ID,expected_revision:UInt,new_revision:PosInt,
actor:ID,type:create/edit/claim/renew/release/block/defer/resume/cancel_request/
cancel/complete/reopen,row_digest:SHA,occurred_at:Time,evidence_refs:EvidenceRef[]}`.
Exactly one event matches each new row image, its row_digest hashes that whole row,
and new_revision is expected_revision+1. Per-subject revisions start at 1; event IDs
are globally unique within board_id. Physical append order is canonical commit order,
then event order within the transaction; timestamps never reorder state. The reducer
validates all headers, rows, unique keys, marker hashes and event pairs before
returning the highest revision for each subject. It never skips malformed rows or
takes a last-writer timestamp.

Legal task transitions are create→pending; edit on pending/blocked/deferred;
pending→in_progress/blocked/deferred/cancel_requested;
in_progress→pending/blocked/deferred/cancel_requested/complete;
blocked/deferred→pending/cancel_requested; cancel_requested→cancelled; and
complete/cancelled→pending only through an authorized reopen carrying evidence and a
new revision. `id`, `initiative_id` and `created_seq` never change. Edit may change
title, complexity, reasoning, criteria, dependencies, paths or resources, increments
revision, and invalidates every prior eligibility/wave plan. An active claim first
requires release and quiescence; content cannot be edited underneath a worker. Renew
preserves in_progress and claim generation; release returns to pending after
quiescence. Defer requires Deferral, resume clears it after the named condition's
evidence, and review_at never auto-completes a dependency. cancel_request blocks new
claims and invokes M2 control; only proven quiescence permits cancel. Completed
publications remain retained. Cancelled prerequisites remain unsatisfied unless an
edit removes/replaces the dependency with owner rationale. Dependency cycles,
self-links or missing targets refuse the whole mutation.

The eligibility oracle excludes fixture=true, all non-pending states, tasks whose
initiative is not accepted, missing/invalid criteria, active/quarantined claims and
any prerequisite not complete at the pinned snapshot. It validates the whole
dependency graph first. It sorts eligible ids by ascending `(created_seq,id)`;
priority is lane configuration only and is not a task field or ordering input.
`GET /factory/v1/boards/<board_id>/eligibility?revision=<algorithm>:<oid>` returns
`{schema_version:"cf.board-read.v1",board_id,board_revision:GitOID,observed_at:Time,
status:EMPTY/NO_WORK/WORK/UNAVAILABLE,eligible:ID[],counts:{tasks:UInt,fixtures:UInt,
eligible:UInt},errors:Error[]}`. EMPTY means zero non-fixture tasks; NO_WORK means
non-fixture tasks exist but none eligible; corruption/stale/unreadable/missing source
means UNAVAILABLE, empty eligible and nonempty errors, never healthy empty. The revision
must match the freshly fetched remote observation at most 30 s old. Scheduler,
foreman and Boardctl use this exact reducer/oracle; no separate terminal vocabulary
is permitted. The endpoint is a required target adapter, not an assertion that the
current source-only board reader implements it.

**Migration and Boardctl projection.** Migration preserves the original headerless
store as a digest-bound evidence object and assigns created_seq by `(created_at,id)`.
It maps `depends_on`, complexity and reasoning unchanged, assigns conservative
`paths:["."]` and `resources:[]`, and drops legacy priority only from scheduling, not
from the preserved evidence. A legacy `{text,verification}` criterion remains in that
evidence until an authorized edit supplies executable argv/cwd/timeout/exit/oracle
fields; migration never invents them. The target reducer and admission refuse
`MIGRATION_INCOMPLETE` until every retained task has the canonical schema and belongs
to an initiative. Boardctl's `acceptance_criteria`, `depends_on` and `verification`
display is a compatibility projection only; its write adapter emits the canonical
criterion and rejects unknown keys. Existing status/event history is replayed into
new row revisions, never discarded.

### 15.2 Concrete claim CAS and server-side enforcement

New claims use the one `cf.board-group-claim.v1` definition. There is exactly one
claim record, one request envelope and one transaction-marker type for it, and no
chapter owns a second copy. The **claim request body** is the machine artifact
`conformance/schemas/cf2a.board-claim.schema.json` and CT-10's field list, which must
agree member for member. The schema, this section, CT-10 and
`docs/SYSTEM-MODEL.yaml` are the authoritative sources; a cited implementation file
is coverage evidence only. This contract is used by **F16 MULTI-NODE FAN-OUT** (the
broker claims one ordered group before any target starts) and by **F5 LANDING**
(closure consumes the remote claim receipt).

The closed request shape is exactly
`{schema_version:"cf.board-group-claim.v1",operation_id:ID,idempotency_key:ID,
project_id:ID,board_id:ID,board_revision:GitOID,owner_fence:Fence,
ordering:literal,claims:ClaimPrecondition[1..256],lease_expires_at:Time,
transition:claim|renew|release,evidence_refs:EvidenceRef[]}`. The broker's
response is a separate typed receipt and adds allocated `claim_id`,
`claim_generation`, `new_revision`, `row_digest` and `event_digest` per member;
those response-only fields are not silently required in the request schema.

The bound is **256**, declared by the schema's `claims.maxItems`; the historical
1000 bound is retired, not a second candidate. A wider group is a different record,
not a larger claim. `board_revision` is the CAS precondition and is a plain 40 or
64-character lowercase object id; it is never an abbreviated or nested object.
`owner_fence` is the request's fence and `claim_generation` is the request's UInt
precondition; the broker allocates the persisted claim generation in its receipt.

`ordering` is one fixed literal and `claims` must be listed in ascending
`(created_seq, task_id)` bytewise order. An out-of-order list is `INVALID_FIELD`
before any candidate is built. The ordering does not include priority. Eligibility —
settled dependencies, expected status and the correction worker rule — is evaluated
before the member list is fixed; it is a cross-field admission condition, not another
ordering vocabulary. `cf.board-claim.v1` and `cf.group-claim.v1` are retired names,
not accepted target versions. Renew and release remain the registered transitions of
this same request body; they do not allocate a new group claim.

This section specifies the target contract, not a claim of deployed conformance.
The current `scripts/board_read.py` reads legacy JSONL rows and skips malformed
lines; it does not implement this marker validation or the fail-closed reducer.
Its behavior is a finding to be reconciled by implementation work, not evidence
that this target protocol is deployed.

The broker is the only actor permitted to claim. No worker, foreman, scheduler,
boardctl invocation or other clone may construct or submit a candidate against the
protected canonical ref: non-broker writes are denied by server policy (§15), and
boardctl only constructs and validates requests against this contract, never a second
claim authority (CV-04-D). A forge that cannot enforce that policy fails readiness with
`BOARD_CAS_UNSUPPORTED`, so a repository without atomic compare-and-swap has no
permitted claimant at all.

Validation is closed and deterministic. The JSON Schema is the shape oracle: every
listed member is required unless marked optional, `additionalProperties:false` applies
to the root, `owner_fence` and each claim member, `evidence_refs` may be empty, and
null is not a legal substitute for an absent value. `board_revision` is a plain
40/64-character lowercase Git object id; `claim_generation` is `UInt` on the request
and the broker allocates the persisted generation; `lease_expires_at` is UTC
`date-time`; `transition` is exactly `claim|renew|release`; and claims are 1..256.
The claims array is unique by `task_id` and sorted by `(created_seq, task_id)` using
bytewise UTF-8 comparison. Unknown keys, duplicate task ids, a reversed order, a
paraphrased ordering literal, wrong enum, malformed time/object id, or any range
violation returns `INVALID_FIELD` before candidate construction and before any CAS or
native start. Cross-field eligibility then checks the pinned reducer: accepted
initiative, expected status, settled dependencies, live fence and no path/resource
conflict. Its actor is the broker; Boardctl is only the validator/adapter; the remote
published board plus its old OID is authoritative.

The response is the typed receipt in request order:
`{operation_id,claim_group_id,board_revision,lease_expires_at,duplicate,members}`,
where each member is `{task_id,claim_id,claim_generation,new_revision,row_digest,event_digest}`.
The broker must persist the complete row/event/marker candidate, protected old-OID CAS,
and remote readback before returning it or permitting F16 targets to start. A same
operation and canonical input replays the original receipt with `duplicate:true` and
no second append; the same idempotency key with different canonical input returns
`IDEMPOTENCY_KEY_REUSED`; stale revision/fence returns `CLAIM_CONFLICT` or
`STALE_OWNER`; lease setup returns `LEASE_SETUP_FAILED`. A lost push acknowledgement
is recovered by marker lookup, never by submitting a new claim. A failed private
candidate leaves the canonical board unchanged (`STAGING_FAILED`/`CLAIM_CONFLICT`);
a malformed published board is `PARTIAL_WRITE`, exposes `UNAVAILABLE`, and the
manager board adapter preserves evidence, repairs from the last verified parent,
revalidates the full reducer and only then re-enables admission. No partial group
launch is permitted.

The broker serializes project effects against epoch advance (Part I §1.9.3a), then:

1. Fetches the protected ref into an isolated worktree and verifies it equals the
   requested board_revision. It validates the full reducer, every task revision/status,
   accepted initiative, dependencies, live owner fence and claimant project scope.
2. Revalidates eligibility for the entire ordered group, including path/resource
   conflicts inside the group and against live claims and cancel_requested states.
   It uses the broker monotonic clock for a 120 s lease, renewed every 40 s, bounds
   requested expiry accordingly, and allocates one claim_id/generation per task.
3. Constructs one candidate Git commit with sole parent equal to the old remote OID.
   It appends exactly one TaskRow/Event pair per claimed task and adds the Part I
   §1.9.6 marker at `.coding-hermes/board/transactions/<operation_id>.json`. Marker
   membership is closed: `schema_version: board-transaction.v1`, `operation_id`,
   `project_id`, `board_id`, `transition`, `claim_group_id`, the `group_claim` array
   (one member even for a single-task claim), ordered by the request, containing `task_id`,
   `claim_id`, `claim_generation`, `new_revision`, `row_digest`, `event_digest`, and
   `wave_plan_digest`, plus the two whole-file digests `tasks_digest` and
   `events_digest` over the complete resulting bytes. `wave_plan_digest` is present
   exactly for `transition:"claim"` and is absent for `renew`/`release`; its covered
   fields are the ordered task ids with `created_seq`, the union of `paths` and
   `resources`, the prior board revision and the admission epoch. The marker contains
   no self digest and no signature (LCR-1 rule 3) and no candidate OID: the candidate
   OID is recorded in the effect journal. No worker starts yet.
4. Submits receive-pack old-OID→candidate-OID update to the protected ref. A required
   server-side pre-receive validator, or an equivalent broker-only protected repository
   service, verifies exact parent, all append-only prefixes, marker/group hashes,
   authorized fields, every revision/status/claim transition and unexpired broker
   effect authorization. The ref lock compares old OID atomically; only one candidate
   can win. A forge exposing only an unchecked merge API does not satisfy this contract.
5. Fetches the exact remote marker/rows/events and verifies every accepted claim before
   returning Result `{operation_id,claim_group_id,board_revision:GitOID,
   lease_expires_at:Time,duplicate:boolean,members:[{task_id,claim_id,claim_generation,
   new_revision,row_digest,event_digest}]}` in request order and waking Scheduler.
   Every fenced lease is valid before the first process starts. A lost push
   acknowledgement is resolved by marker lookup; identical operation/input replays
   the original receipt with duplicate=true, never appends again. A repeated
   idempotency_key with different canonical input returns IDEMPOTENCY_KEY_REUSED.
   A duplicate task_id inside one request is INVALID_FIELD and rejects the entire
   group before candidate construction rather than deduplicating members.

A stale ref/revision or ineligible member returns `CLAIM_CONFLICT` (HTTP 409) (CV-04-B), stale
project fence returns `STALE_OWNER`, and lease setup failure returns
`LEASE_SETUP_FAILED`; none grants any member permission to execute. The losing clone
fetches, reruns eligibility and submits a new whole-group CAS at most five times,
then defers with `CLAIM_BUSY`. It never merges stale claims. No process in a losing
candidate starts, including its first member (CV-04-E). If any launch fails after publication,
the launcher fences/releases the entire group and proves quiescence before another
wave reuses its paths/resources. Native-start permission requires the complete remote
group receipt plus current owner fence, not a local file/flock. Reclaim requires
quiescence evidence or fenced-old-host proof from M2, not lease age alone. Restart of
the lease authority expires claims and blocks starts until owner/run reconciliation.
Release requires control ACK for the claimed task, hashes its complete pair,
increments revision and clears claim; a late worker response never revives a lease.

A correction keeps the same task id and initiative. It creates a new attempt under
the current claim after fencing the failed attempt; it never inserts a dependency on
its own correction or queues the row behind itself. If the old lease must be released,
release first proves quiescence and returns that row to pending with its revision
intact. A sibling settlement is accepted only when `(task_id,revision,claim_id,
claim_generation,attempt_id,tree_digest,evidence_run)` equals the active row and claim.
A stale sibling result returns CLAIM_CONFLICT and cannot close/reopen the row.

### 15.3 Partial writes, fencing and restore

Unpublished staging failure is visible only in the broker operation journal; it returns
`STAGING_FAILED` and leaves the canonical ref unchanged. Other clones may continue to
read the last valid revision. They cannot observe or be required to stop for an
unpublished file in another clone. Broker startup repairs/removes its incomplete
candidate from the durable intent; no remote operation ran before the complete candidate.
A failed CAS likewise leaves canonical state unchanged. Two failures that both mention
the board are different objects and are never interchanged:

| Object | Failure | Observable result | Reader effect |
|---|---|---|---|
| private candidate | staging or CAS failure inside the broker's own clone | `STAGING_FAILED` / `CLAIM_CONFLICT`; canonical ref unchanged; operation journal only | none — other clones read the last valid revision |
| published canonical ref | malformed marker/pair already in the protected ref | `PARTIAL_WRITE`; `REPAIR_REQUIRED` recorded | UNAVAILABLE |

A private failed candidate never makes the board unavailable, and a published
malformed ref is never reported as a private staging failure. `PARTIAL_WRITE` is
reserved for the published case: a malformed marker/pair from an unmanaged writer,
storage corruption or a violated server validation, where readers expose UNAVAILABLE
and the broker records REPAIR_REQUIRED (CV-04-C). Part VI §35.2 states the same
distinction from the failure side.
The recovery owner is the manager's board adapter. It preserves the bad commit as
incident evidence, appends a corrective commit derived from the last verified parent,
validates complete row/event correspondence and only then re-enables admission (CV-04-G).
It never resets shared history or guesses a missing completion verdict.

Every Git publication, canonical memory sync and board transition enters the single
broker's begin-effect/finish-effect transaction. Epoch advance waits for all admitted
in-flight effects to be read back or remotely revoked with denial proof. Crier result
acceptance atomically validates live generation with its receipt write; stale results
enter a quarantine evidence stream and cannot settle. Native forge write keys never
reach Bunkers; otherwise a pre-push fence check leaves an exploitable race. A disconnected
Bunker may append local memory drafts only, marked pending authorization. These rules
make resource-side enforcement, not voluntary caller checks, the safety boundary.
[Part I §§1.9.3/1.9.3a; M3 §17; M7 §17–17.1 resource oracle.] The target
protocol is UNIMPLEMENTED and runtime UNVERIFIED.

Backup manifest binds board OID, task/event digests, transaction marker set, authority
sequence, claim generations and M3 evidence-object inventory. Restore validates each
hash and evidence receipt and advances the authority epoch before permitting claims;
old credentials never reactivate. Unknown evidence or unresolved native activity leaves
UNAVAILABLE. Required conformance includes competing clones, lost push acknowledgement,
partial local staging, published marker corruption, delayed fenced push, revoked return,
fixture exclusion and deferred/cancelled prerequisites. M0 §16.1 supplies telemetry.

### 15.4 Post-judge settlement and correction ownership

Board closeout is the last transition of the publication chain, not a synonym for a
judge verdict or a successful `git push`. The Change binds task_id, claim_generation,
run_id, base, head and tree_digest. The staged-guard execution binds that same Change;
a missing/different run, claim generation or staged tree returns
`STAGED_IDENTITY_MISMATCH`. For the active `(task_id,revision,claim_id,
claim_generation)` the foreman evaluates these artifacts in order:

1. `staged-guard.v1` records the mechanical checks on the staged tree. `pass` permits
   **integration only** — candidate construction, revalidation and the integrated
   gates; it does not authorize publication. `fail` leaves completion null and starts
   a correction or records the task blocked with the failed evidence. `unknown` never
   becomes pass.
2. `source-judgment.v1`, using the shared `cf.verdict.v1` core, grades the exact source
   tree independently of those checks. `overall=needs_work` requests correction under
   the same task and claim; `uncertain` leaves the judgment unsettled while the foreman
   reconciles the judge. Neither outcome stops candidate construction, and neither
   authorizes publication: under the M3 §17.2.1 decision table a required judgment that
   is unavailable, `needs_work` or `uncertain` denies the protected publication effect.
   Unknown evidence is never rewritten as pass.
3. `integrated-judgment.v1`, using the same verdict core, targets the integrated Change
   and criterion Evidence are rebound to the same integrated tree after every merge/CAS
   refresh. A failed integrated gate or `needs_work` judgment requests correction; an
   unavailable model or harness produces `uncertain`, leaves completion null, and does
   not suppress the independent mechanical artifacts or an already proven remote
   publication. A proven publication is evidence of that object; it does not authorize
   a new protected write.
4. `publication.v1` must be `applied`, with expected_oid equal to observed_oid (or its
   proven remote descendant), the accepted object's local_tree_digest equal to
   remote_tree_digest, and every required postcheck pass. `failed` starts the declared
   CAS/correction path. `unknown` leaves the row unsettled and invokes remote
   marker/ancestor readback; neither a push exit status nor an uncertain model judgment
   can override it.
5. CT-13 validates the active claim, every task criterion Evidence, the applied parent
   publication and `closure-validator.v1`, then performs the same protected old-OID
   CAS as §15.2. It appends the complete row/event pair and reads the remote marker
   back before reporting complete. Only that remote closure receipt wakes dependents.
   A failed or unknown closure CAS never emits completion or a success event.

A fail, unverified or unknown artifact therefore cannot settle a task complete, and
an applied push cannot repair a failed criterion or uncertain required judgment. The
single authorization rule is M3 §17.2.1's decision table: M4 states no second
permission rule, and no reordering of these artifacts creates a path from unavailable
evidence to a protected write. The
correction rules in §15.2 retain the same task id and initiative and charge a new
attempt to the same worker; they never add a dependency from the task to its own
correction. A late sibling result is quarantined unless its full identity matches the
active revision/claim/attempt and tested tree. In particular, a stale pass cannot
close the row early, and a stale fail cannot reopen a later valid closure. Releasing
or blocking an abandoned attempt preserves all earlier evidence and requires the M2
quiescence proof; it does not erase the correction lineage.

The atomic claim operations are: validate the group against the pinned remote board;
write all row/event pairs and the transaction marker in one candidate; CAS the protected
old OID; fetch and verify the remote group receipt; then permit native starts. No member
starts on a local claim file, and no staged guard, verdict or board closeout precedes
the remote claim receipt. The settlement operations are staged guard, source verdict,
integration/revalidation, integrated verdict, remote publication/readback, postchecks,
closure CAS and remote closure readback, in that order.

Conformance covers an accepted guard+verdict+publication, guard fail, needs_work,
uncertain judgment, publication unknown, remote digest mismatch, stale claim generation,
staged-tree mismatch and repeated settlement. CV-12-A pins the independent
mechanical/model/publication cases. Each arm asserts the exact completion/null, side
effect and correction lineage; an unavailable arm never emits success.

### 15.5 Board engine decision

The measured `dev` executable is not a qualified release. The proposed engine target
is Boardctl v0.2.0; compatibility with this append-row/CAS profile is UNVERIFIED.
Decision slot B-BOARD offers qualification of that release with a broker adapter or
qualification of a newer pinned release. Default is no production activation until
M1's signed release lock and the complete negative/positive board battery pass.
A successful legacy boardctl command cannot waive the target transaction contract.

## RED field count: 2 (Metrics §8 — absence-proved; CT-14/CT-13 states UNVERIFIED — every side is an external peer)

## FLIGHT DATA FILE - M4 BOARD

```checklist
TITLE: M4 BOARD
WHO: CONTROL HOST
READ - read the board store; rows and events counted separately
√ PARSE - every line parses; a duplicate id is named, never silently dropped
APPEND - boardctl update with --evidence-run-id on a closed row
√ EVENT - events grow by exactly one row; the store prints the new count
RECONCILE - audit a claimed-done row against its evidence
√ MATCH - the row closes only on evidence tied to the exact tree
```

ch:trace row=P5G-10 spec=docs/handbook/chapters/M4-board.md#15 wave=none:serial-worker test=docs/handbook/contract-vectors.json::CV-04-A..G doc=docs/handbook/chapters/M4-board.md prompt=none:worker-brief evidence=docs/handbook/contract-vectors.json witness=docs/handbook/contract-vectors.json verdict=none:foreman-runs-gitreins commit=none memory=none:foreman-writes
