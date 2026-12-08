# Board operation contract

The project board is Git-tracked JSONL:

- `.coding-hermes/board/tasks.jsonl` — task rows (one JSON object per line).
- `.coding-hermes/board/events.jsonl` — append-only audit events.

Use the repository entrypoint from the repository root:

```sh
scripts/boardctl validate
scripts/boardctl list --json --all
scripts/boardctl show CF-001 --events
scripts/boardctl create --id CF-009 --title "..." --priority P1 \
  --reasoning "..." --acceptance-criteria "1. ..."
scripts/boardctl update CF-009 --status in_progress
scripts/boardctl event --type audit --task-id CF-009 --actor foreman \
  --detail-text "..."
```

`scripts/boardctl` is a project-owned entrypoint, not a second board engine. It invokes the
coding-hermes `boardctl` executable with this repository as its board root. This keeps the
JSONL parser, schema checks, evidence binding, event format and concurrent-write handling in the
canonical tool rather than implementing a weaker duplicate here. The executable must be installed
and on `PATH`; absence fails closed with exit 127. Its upstream project/release is the source of
truth for installation and updates. Do not copy private fleet binaries or credentials into this
public repo.

## Write rules

1. Validate before and after a batch of board edits: `scripts/boardctl validate`.
2. Use `create` to add a row and `update` to change a row's status. Every write goes through
   `scripts/boardctl`, which takes the exclusive board lock and runs the canonical validator;
   neither JSONL file is rewritten wholesale, and hand edits or ad-hoc scripts are not a
   sanctioned write path (CF-344). The append-only and line-count rules in AGENTS.md (`The board`)
   are the properties this write path enforces on your behalf, not a licence to write the files
   by hand.
3. A `complete` status requires a bound run/evidence artifact accepted by the CLI. A commit message
   is not completion evidence.
4. Record meaningful transitions with `event`; do not include credentials, private endpoints or
   raw sensitive logs in a public board.
5. Keep task IDs unique and acceptance criteria falsifiable. `tests/selftest.sh` checks row parsing;
   the boardctl validator is the schema/consistency gate.
6. Read the board back after any write. A zero exit from `create`, `update` or `event` is the
   tool's claim, not the proof: assert the expected line-count delta on both JSONL files, re-read
   the affected row (`scripts/boardctl show <id>`), and run `scripts/boardctl validate` before the
   write counts as done (CF-344). `scripts/board_write_check.py` checks these obligations for
   each write in a supplied JSONL transcript; it checks recorded steps, not unrecorded writes
   or the truth of self-reported observations. Its docstring defines the transcript format.

## Closure evidence shapes

A `complete` row's `detail.evidence` is accepted in two shapes: a LIST of
`{"run_id": ...}` pointers, each of which must resolve in `events.jsonl` or the
GitReins history store, and a DICT bundle `{commit, commands, artifacts}`, which
resolves when its named commit appears in one of those two stores or one artifact
it lists exists in this tree. A row whose evidence is an empty list, an empty
object, or otherwise yields no pointer at all is `ZERO-EVIDENCE`; a dict bundle in
which no pointer resolves is `UNRESOLVED` naming every pointer it tried.

`python3 scripts/board_evidence_check.py` prints those findings. The same rule is
stated in that script's module docstring (EVIDENCE SHAPE RULE, CF-486) and in the
handbook's M4 §7 (`docs/handbook/chapters/M4-board.md`).

## Board lock adjudication

`.coding-hermes/board/.lock` can exist in a working tree as untracked 0-byte residue. A
present lock file is **not** proof of a held lock: no shipped script opens it, board
commits land straight through it, and lanes that stand down on the file alone lose whole
ticks to a barrier nobody enforces (CF-119). Before treating the path as held, classify it
with the shipped adjudicator:

```sh
python3 scripts/board_lock.py            # default path .coding-hermes/board/.lock
python3 scripts/board_lock.py <path>     # any lock path
```

It prints exactly one verdict line, and the exit code names the outcome. It never creates,
truncates or deletes the lock:

- `ABSENT` — nothing exists at the path.
- `HELD holder=<pid>` — a live process holds an open fd on the path, or a non-blocking
  exclusive `flock` probe failed with `EWOULDBLOCK`. A held lock means wait.
- `RESIDUE consumers=<n> commits_after_mtime=<n|unknown>` — the probe ran and proved no
  holder. Proceed with the board write, and **do not delete the file**: residue is
  recorded, not removed (CF-049 tracks the separate handoff that clears it from the
  registered workdir).
- `ERROR lock=<path> probe=<detail> is not a clean negative — the lock state is UNKNOWN` —
  the adjudicator's own probe could not run (the lock could not be opened, or `flock`
  failed with a non-contention errno), so nothing is proven. This is **not** residue and
  **not** permission to write; it is an unknown observation.

| Verdict | Exit code |
|---|---|
| `ABSENT` | 0 |
| `HELD holder=…` | 0 |
| `RESIDUE consumers=…` | 0 |
| `ERROR lock=…` | 3 |

Exit 0 always means the classification itself is clean; a non-zero exit means the
observation failed. A partial `/proc` fd scan (a process that raced exit, or one this user
cannot inspect) is by design not an error — only the `flock` probe's failure to run is.

`commits_after_mtime` counts board commits whose commit time is after the lock's mtime —
the number that proves the file never excluded a writer (`unknown` when Git cannot
answer). The file is git-ignored (`.gitignore:20`) so a clone never carries it as
untracked noise. `tests/selftest.sh` arm 33 proves three arms on fixtures: an unheld
0-byte lock reports `RESIDUE`, a lock held by a live `flock` reports `HELD` with exit 0,
and a lock the process cannot open reports an `ERROR` line with a non-zero exit and not
`RESIDUE`.

## Publish-drift census

Before editing a checkout's board, run the offline, read-only repository check (local refs
must already be current; the check never fetches):

```sh
python3 scripts/board_drift.py check --workdir <path> --ref origin/main
```

PASS means both board files are readable, byte-identical to the published ref and parse cleanly
(events included), the task census agrees, and the HEAD measured in `--repo` is an ancestor of
that ref. FAIL names the measured mismatch, divergent task IDs, missing files, invalid line
numbers or parse errors; a zero-row task board is always a FAIL. The final verdict is
`RESULT: OK` (exit 0) or `RESULT: DRIFT` with a failure count (exit 1); a usage mistake exits 2.

Both Git legs measure the repository named by `--repo <path>`, which defaults to the workdir
(CF-326 moved the ancestry probe onto the same flag as the published bytes):

- the **published bytes** come from `git -C <repo> show <ref>:<file>`;
- the **HEAD/ancestry leg** — `git rev-parse HEAD`, `git rev-parse --verify <ref>^{commit}` and
  `git merge-base --is-ancestor HEAD <ref>` — also runs with `-C <repo>`.

Before CF-326 the ancestry leg was pinned to the workdir, so a workdir carrying no ref named
`<ref>` failed `HEAD ancestry` even when `--repo` held the ref (measured 2026-11-04, CF-129;
transcript `docs/audits/code-factory-docs-2026-11-04-CF-129.md`); that split is superseded by
the paragraph above. Since CF-326 the tool also parses both board files instead of only hashing
them: a corrupt record on either side is a FAIL naming the parse error (identical corruption on
both sides cannot pass), a task row whose id is missing or unparseable is counted as divergent
with its line and reason named, and a zero-row board gets exactly one `board rows` verdict.
`--published-dir <dir>` reads fixture files instead of Git and implies `--no-head`. Usage
mistakes — an unknown flag, a missing argument, or a `--workdir`, `--repo` or `--published-dir`
path that is not a readable directory — print usage and exit 2; drift exits 1 and a clean board
exits 0.

### Committed-tree mode (CF-476)

In a shared checkout the worktree's board copy is not the change under test: another lane can
hold an uncommitted row at the minute a criterion runs, which is how CF-421's judge FAILed a
correct change. When a criterion is about a COMMITTED change, measure the committed tree:

```sh
python3 scripts/board_drift.py check --workdir <path> --ref origin/main --committed
```

`--committed` compares `HEAD:.coding-hermes/board/<file>` against `<ref>:<file>` for both board
files, so byte parity, the event and task censuses and the divergence rows all describe commits.
The worktree copy is still measured, and a difference from HEAD is printed as a named,
non-failing line — `NOTE  worktree — tasks.jsonl: differs from HEAD — uncommitted ids: <ids>` —
never as drift. A genuinely divergent COMMITTED row still prints `RESULT: DRIFT` and exits 1,
and `--committed` combined with `--published-dir` is a usage error (exit 2).

The row-selection rule this implies: a board-parity criterion must name the commit it measures
and be run where HEAD is that commit — a clean worktree, or `--committed` — never as
`--workdir . --ref origin/main` against a live shared checkout, which grades whichever sibling
lanes happen to be mid-write instead of the change.

Observed on 2026-11-03 before the workdir repair: the registered code-factory workdir
(`~/proj-wt-code-factory-bankai-20261030`) carried 61 tasks rows / 66 events rows against
88 / 124 at `origin/main` `6e8621f`. CF-053, CF-064, CF-065, CF-075 and PERF-014 read
`pending` there while `complete` at `origin/main`. This is a dated observation, not a current
health claim. `scripts/board_drift.py` is the re-runnable tool; `tests/selftest.sh` arm 29
proves its divergent, identical, empty, missing-file and malformed-record fixture paths, and its
committed-mode arms prove a clean tree (`RESULT: OK`), a worktree-only row named by a `NOTE`
while the default mode reds the same tree, a divergent COMMITTED row (`RESULT: DRIFT`, exit 1),
and the `--committed --published-dir` usage refusal (exit 2).

## Current measured state (newest snapshot names the tip it was measured at)

Every count in the NEWEST bullet below is an output value that moves with each folded row, so it is
measured, not quoted from an older snapshot — and since **CF-081** it is also checked:
`python3 scripts/board_snapshot_drift.py` (selftest §85) derives the newest bullet's task-row and
event pair, its status split and the `boardctl validate` warning count from the board at the tip the
bullet itself names (`git show <tip>:.coding-hermes/board/…`), and fails naming both number pairs on
a mismatch. The current tracked board is never consulted — it moves with every append, so comparing
the snapshot to it would re-red the bullet on every board change (the flappy check CF-081 forbids);
the historical-accuracy check against the bullet's own tip is the stable one. The tip label is still
typed by hand, so the checker proves it resolves before trusting the block: the 2026-11-04T23:40Z
revision cited `ac844cb`, which is not an object in this repository — the commit that wrote it
(`6da74d3`) has parent `1124ae0`, and the 180 rows it reported are that parent's board, not a tip of
its own. Older bullets below are dated historical observations and are not graded by the checker.

```sh
python3 scripts/board_snapshot_drift.py
wc -l .coding-hermes/board/tasks.jsonl .coding-hermes/board/events.jsonl
scripts/boardctl validate
bash tests/selftest.sh | grep -E 'rows parse|^SELFTEST'
```

- **Re-measured 2026-11-20T07:47Z at tip `5391a3e8`:** **590 task rows, 930 events**. Status split:
  195 `complete`, 16 `in_progress`, 375 `pending`, 4 `blocked`. The census was read from
  `git show origin/main:...` (the published ref), not from the shared cache, because a sibling
  foreman lane held live worker pid 2454977 in the same checkout. `scripts/board_drift.py check
  --ref origin/main` prints `RESULT: OK` — byte parity, 0 divergent ids. `scripts/boardctl validate`
  against this tip's board prints `RESULT: OK (93 warning(s))` — the count
  `scripts/board_snapshot_drift.py` derives and enforces by validating a copy of the tip's board
  files; it moved from the 91 the 2026-11-20 validator printed because the validator's warning
  surface moved, not the board. `bash tests/selftest.sh` on a detached worktree at this ref prints
  `SELFTEST: PASS` / `EXIT=0`. `scripts/board_evidence_check.py` reports unresolved findings at this
  tip, and `--strict` exits 1 because `new=CF-470,PERF-018` are absent from the still-dated
  2026-11-16 allowlist — the same red arm **CF-475** tracks. Complete rows carrying no commit hash
  at all at this tip: **CF-245**, **P5G-34**, and **CF-473**. `docs/audits/cf198-section-mapping.sh`
  prints no `FAIL`. `docs/audits/cf181-verdict-binding-sweep.py` still dies with `AttributeError:
  'str' object has no attribute 'get'` — the rows storing `detail`/`detail.evidence` as bare strings
  (**CF-200**, pending).
- **Re-measured 2026-11-16T16:31Z at tip `93922d61`:** **536 task rows, 826 events**. Status split:
  168 `complete`, 15 `in_progress`, 351 `pending`, 2 `blocked`. `scripts/boardctl validate` prints
  `RESULT: OK (89 warning(s))`; the only complete rows with no commit hash at all are still **CF-245**
  and **P5G-34**. Rows CF-455..CF-459 were appended to the shared cache by sibling lanes at
  16:14–16:22Z and are published in this commit: `scripts/ownership.py status` reported
  `unowned-changes`, `lock: null`, and no live process, so the cache had stopped moving and its rows
  belonged on `origin/main`. **CF-450 is complete at this tip** — attributed to the handbook review,
  tier-2 verdict `PASS` (see the CI block below).
- **Re-measured 2026-11-16T14:45Z at tip `74c973af`:** **528 task rows, 817 events** (max event id 816).
  `scripts/board_drift.py check --workdir . --ref origin/main` prints `RESULT: OK` — byte parity,
  `528 vs 528 rows; 0 divergent ids`, HEAD == `origin/main`, 0 ahead / 0 behind. `scripts/boardctl
  validate` prints `RESULT: OK (89 warning(s))` and key uniformity `526/528` — the same two rows carry
  `acceptance`/`chapter`/`created`/`model`, so the warning count is still not a function of the board
  bytes (**CF-154**). Status split: 167 `complete`, 15 `in_progress`, 344 `pending`, 2 `blocked`.
  165 of the 167 complete rows bind a commit that is an ancestor of `origin/main`; the 2 with no hash
  are again **CF-245** and **P5G-34**. `scripts/board_evidence_check.py` prints `checked 167 complete
  rows, 57 unresolved` with `expected_unresolved=57` derived from the board, i.e. the store and the
  board agree on the orphan count. The **CI observation in the 2026-11-14 block above is now
  historical**: `.github/workflows/selftest.yml` exists at `origin/main` (added by `e51daff3`,
  "ci: add the hosted self-test gate (CF-435)"), **CF-440 is complete**, and 10 recent runs are
  visible to `gh run list`. It is not green now, and the shape of that is worth stating precisely:
  the 10 most recent runs are 9 `failure` + 1 `success`, but the whole history (**49 runs**,
  `gh run list --limit 200`) says the gate arrived clean and stayed clean for a day — **30 consecutive
  `success` runs** from `e51daff3` (2026-11-15T01:15Z) to `176378c1` (2026-11-15T22:26Z) — then
  **17 consecutive `failure`** plus one `cancelled`, from `228b7896` (2026-11-16T01:34Z) through
  `7d1dac3e` (14:31Z), then `success` at `74c973af` (14:33Z). So CF-450's framing is right and the
  red is bounded on both sides: the last green before it is `176378c1`, which is the very base the
  leaked review note cites. Every red died on the same arm — item **61**, "the published tree does not
  add absolute host-home paths (CF-050)",
  row `publish paths — baseline 0, current 2; paths: docs/handbook/PASS7-PLAN.md
  docs/handbook/conformance/manifest.json`. That is the atomic attribution **CF-450** said the log
  could not produce. It can: the item header *is* in the log, immediately above its FAIL row — it just
  never starts the line, because each Actions line is `<job>\t<step>\t<ISO-8601> <message>`, so an
  anchored `^[0-9]+\. ` grep finds nothing while a bare `FAIL` grep finds 64 negative-control fixtures.
  `docs/audits/cf450-ci-attribution.sh <red-run> <green-run>` now joins the two runs on verdict label:
  against `43886556997` (red) and `43887027423` (green) it prints **574 verdict labels in each run, 562
  of them shared after the inner join, one divergence —
  `ATTRIBUTED publish paths (red=FAIL green=PASS)`** (the 12 one-sided labels embed volatile data such
  as tmp paths and short commit ids, so they are excluded rather than mis-attributed — a genuine
  regression on such a label would be invisible to this instrument; filed as **CF-454**), and against a
  run compared with itself it prints
  `NO DIVERGENCE` and exits 2, so the instrument can fail. The fix is `74c973af` (2 lines, both
  absolute host paths spelled `$HOME`), and `43887027423` at exactly that head is the first green since
  `176378c1`, with both jobs (`secrets (gitleaks)`, `selftest`) `success`. A local `bash
  tests/selftest.sh` at `74c973af` reproduces it: 70 numbered items, 571 `PASS` rows, 64 `FAIL` rows —
  every one of those a negative-control fixture, which is why a bare `FAIL` grep cannot read this log —
  then `SELFTEST: PASS`, `EXIT=0`.
- **Re-measured 2026-11-14T19:00Z at tip `70519fcc`:** **513 task rows, 774 events** at census time
  (max event id 773). `board_drift.py check --ref origin/main` returns `RESULT: OK` — byte parity,
  `513 vs 513 rows; 0 divergent ids`, HEAD == origin/main. `boardctl validate` returns
  `RESULT: OK (89 warning(s))`, key uniformity `511/513` (the 2 drift rows are the same pair that
  carried `acceptance`/`chapter`/`created`/`model` at the previous census). Status split: complete 153,
  in_progress 14, pending 344, blocked 2. All 151 complete rows carrying a `commit_hash` resolve to
  commits that are ancestors of `origin/main`; the 2 with no hash are CF-245 and P5G-34.
  This tick spanned **two commits, and the split matters**: `eb02981a` appended CF-438, CF-439 and
  CF-440 together with the CF-304 fixture repair, taking the task file to **516 rows / 777 events**;
  `ad9ad220` then appended CF-441 and closed CF-439, leaving **517 rows / 779 events** (154 complete,
  347 pending, 14 in_progress, 2 blocked). Those last numbers are the state `ad9ad220` left, not
  `eb02981a`'s — measured with `git show eb02981a:.coding-hermes/board/tasks.jsonl | wc -l` → 516,
  `git show eb02981a:.coding-hermes/board/events.jsonl | wc -l` → 777,
  `git show ad9ad220:.coding-hermes/board/tasks.jsonl | wc -l` → 517 and
  `git show ad9ad220:.coding-hermes/board/events.jsonl | wc -l` → 779 (**CF-442** fixed this
  attribution; the earlier revision named `eb02981a` for the 517-row state, and this revision also
  replaced a one-line brace shorthand that summed both files instead of printing the pair). The counts
  above are the state the first commit measured, not the state the pair left.
  Two findings came out of the measurement instead of a clean bill of health: 4 complete rows carry
  **zero** evidence while `board_evidence_check.py` reports them as resolved (CF-438), and the
  selftest was **red on the published tip** — section 67 died on `cannot read projects table: no such
  column: cooldown_s` because `8d6b303b` extended `read_rows()` without updating the CF-304 fixture
  (CF-439, repaired in the same tick: `SELFTEST: PASS`, rc 0). Nothing reported that red because the
  repo has no CI at all — no `.github` directory at `origin/main`, `gh run list` returns `[]` (CF-440).
- **Re-measured 2026-11-12T21:18Z at tip `fdc74207`:** 498 task rows, 730 events at census time
  (max event id 729; the one legacy event row at line 670 carries no `id` field, which is the
  `boardctl` warning that names it, and the benign duplicate event id 336 at line 337 is **CF-196**).
  This tick then appends one census event — 730 — taking the file to 731 lines with max id 730. The
  census row's own `detail.events` records the pre-append count, so the line count, the detail field
  and this paragraph describe three different moments on purpose; each is labelled.
  Status break: 142 `complete`, 14 `in_progress`, 342 `pending`, no `blocked`, no duplicate task ids.
  Both board files are byte-identical to their `origin/main` copies
  (`python3 scripts/board_drift.py check --workdir . --ref origin/main` prints `RESULT: OK`,
  `board rows — 498 vs 498 rows; 0 divergent ids`, and the HEAD and HEAD-ancestry legs both name
  `fdc74207`). `scripts/boardctl validate` prints `RESULT: OK (89 warning(s))` and
  `key uniformity: 496/498 rows carry only canon keys; drift 2 row(s): acceptance(2), chapter(2),
  created(2), model(2) — 0 fixable by 'boardctl update <id> --normalize'`, so the warning count still
  is not a function of the board bytes (**CF-154**) and two rows carry off-canon keys. Of the 142
  `complete` rows, 140 bind a commit that exists and is an ancestor of `origin/main`; both exceptions
  carry `commit_hash: null` — **CF-245**, whose fix landed in the scheduler repo, and **P5G-34**,
  whose acceptance was a measurement of the judge path rather than a source change (**CF-377** owns
  the shape). Closure evidence is where the tip and the store disagree:
  `python3 scripts/board_evidence_check.py` prints `checked 142 complete rows, 57 unresolved`
  against its LOCAL store (`.gitreins/history`, 94 run dirs), i.e. 85 resolving as the difference of
  two printed numbers; at the published tip **none** of the 142 resolve, because `.gitreins/history`
  is gitignored and `82bdf49` deleted its 937 tracked files, so
  `python3 docs/audits/cf181-verdict-binding-sweep.py` prints `ref=origin/main complete_rows=142
  verdict_artifacts_checked=0 rows_with_resolving_evidence=0 rows_without=142 orphan_count=0
  status=UNRESOLVED` (`unresolvable_pointers=75`, `non_verdict_records=1`) — an unavailable
  population, not proof that no orphaned verdicts exist. **CF-389** owns that instrument and its text
  still quotes the earlier `66 of 106` measurement, so the census above supersedes the numbers, not
  the defect. The `detail` shape class **CF-200** filed has shrunk but not closed: exactly one row
  still stores `detail` as a bare string (**CF-130**, whose own title is about malformed completion
  transitions), and two `complete` rows (**CF-289**, **CF-305**) carry no `detail` key at all — no
  row at this tip stores `detail: null`; every iterating consumer still errors on the string row.
  `bash tests/selftest.sh` prints `SELFTEST: PASS` (rc 0) on a CLEAN DETACHED WORKTREE of this tip —
  `PASS 498/498 rows parse`, 549 two-space-indented `PASS` check lines and 65 `FAIL` lines that all
  sit inside negative fixtures, 742-line log — at loadavg 9.73 (1 min), and
  `python3 scripts/handbook_lint.py` prints `handbook_lint: clean`. The
  newest closure, **P5G-01** (`commit_hash 00ce1825`, evidence run `56130e3d`), was re-probed in that
  census rather than trusted, and nothing folded since touches a handbook part: all of its published
  proofs reproduce there — the IV.1 outer-envelope
  rule via `awk '/^All cards use the outer envelope/,/^$/'` on
  `docs/handbook/parts/IV-contract-register.md`, `grep -n '"message_type":"round-admission"'` printing
  line 386 whose line parses with envelope keys `body, corr_id, created_at, message_type, request_id,
  schema_version, sender`, `corr_id c-17` at both envelope and body and body version
  `round-admission.v1` with zero `wave`/`attempt` tokens, `grep -rhoE 'cf2a[.]v[0-9]+' docs/handbook |
  sort | uniq -c` printing `31 cf2a.v1` and no competing outer literal, and the return half still
  specified at `CT-06`/`CT-06R`. Four sibling rows still own the structural fixes for this block:
  **CF-081** (the hand-typed counts and the hand-typed tip label), **CF-154** (the warning count does
  not follow from the board), **CF-389** (a vacuous verdict-binding instrument) and **CF-196**
  (duplicate event ids).
- **Superseded snapshot, 2026-11-06T10:05Z at tip `2f07051` (historical, not current):** 350 task rows, 489 events (max event id 489;
  one benign duplicate id 336, owned by **CF-196**) — 80 `complete`, 13 `in_progress`, 1 `blocked`,
  256 `pending`, no duplicate task ids. Both board files are byte-identical to their `origin/main`
  copies (`python3 scripts/board_drift.py check --workdir . --ref origin/main` prints `RESULT: OK`,
  350 vs 350 rows, 0 divergent ids). `scripts/boardctl validate` prints `RESULT: OK (7 warning(s))` —
  the six this block listed before plus **CF-371**'s title/priority drift (title says `P1`, the field
  says `P3`) — and `key uniformity: 350/350 rows carry only canon keys (0 drift)`. 79 of the 80
  `complete` rows bind a commit that exists and is an ancestor of `origin/main`; the exception is
  **CF-245**, a verification closeout whose fix landed in the scheduler repo (`572b111f`) and whose
  `commit_hash` is therefore `null` — the board has no field that expresses a close with no commit
  in this repository, only free prose in `worker_summary`, and **CF-377** (filed in this commit) owns
  giving it one. 88 evidence artifact pointers (79 unique paths) resolve at this tip: 86 as bare
  paths, plus CF-034's anchored pointer `tests/selftest.sh::clone-error-classification`, whose file
  part exists and whose anchor occurs once in that file; the 88th was **CF-372**'s bare
  `verdict.json`, which named no path at all — this commit rebinds it to
  `.gitreins/history/2026-11-06/df7b7412/verdict.json` (tracked, `task_id` CF-372, `passed` true),
  so 88/88 resolve at this commit. `tests/selftest.sh` prints `SELFTEST: PASS` (rc 0) on a CLEAN
  WORKTREE of this tip — `PASS 350/350 rows parse`, 358 `PASS` rows and 58 `FAIL` rows that all sit
  inside negative fixtures — at loadavg 7.22 (1 min). The verdict-binding instrument this block
  cites is committed, so it was re-run rather than re-implemented:
  `python3 docs/audits/cf181-verdict-binding-sweep.py` prints
  `ref=origin/main complete_rows=80 verdict_artifacts_checked=51 orphan_count=1`, and the single
  orphan is **CF-077** (run `410022a2`, binding the pre-rewrite copy `1dfb58b8`), owned by pending
  **CF-181** — so CF-181's AC0 reproduces as written (the same instrument measured 42 artifacts
  across 70 complete rows in the snapshot below, 51 across 80 here; the delta is row growth, not a
  changed rule). This commit also files CF-377 and
  repairs CF-372's pointer, which takes the board to 351 rows / 490 events (80 `complete`, 13
  `in_progress`, 1 `blocked`, 257 `pending`, max event id 490): a reader at this commit sees those
  numbers, while the paragraph above is the published tip they were measured at. Three sibling rows
  still own the structural fixes for this block: **CF-081** (the hand-typed counts and the hand-typed
  tip label), **CF-154** (the warning count does not follow from the board) and **CF-196** (duplicate
  event ids).
- **Earlier snapshot, 2026-11-06T00:06Z at tip `4d84d5a` (historical, not current):** 344 task rows, 462 events (max event id 461;
  one benign duplicate id 336, owned by **CF-196**) — 70 `complete`, 14 `in_progress`, 260 `pending`,
  no duplicate task ids. Both board files are byte-identical to their `origin/main` copies
  (`python3 scripts/board_drift.py check --workdir . --ref origin/main` prints `RESULT: OK`,
  344 vs 344 rows, 0 divergent ids). `scripts/boardctl validate` prints `RESULT: OK (6 warning(s))`
  (CF-034's free-form `guard_result`/`ci_result`, CF-150's and CF-192's title/priority drift, the
  duplicate event id 336 and the headerless board) and
  `key uniformity: 344/344 rows carry only canon keys (0 drift)`. 70/70 `complete` rows bind a commit
  that exists and is an ancestor of `origin/main`, and 79 evidence artifact pointers (71 unique
  paths) resolve: 78 as bare paths, plus CF-034's single anchored pointer
  `tests/selftest.sh::clone-error-classification`, whose file part exists and whose anchor occurs
  once in that file — a `test -e` on the whole string reports it as missing and is wrong.
  `tests/selftest.sh` printed `SELFTEST: PASS` (rc 0) on a CLEAN WORKTREE of this tip,
  `PASS 344/344 rows parse`, 342 `PASS` rows and 58 `FAIL` rows that all sit inside negative
  fixtures, at loadavg 25.25 (1 min) — the same suite run against the shared checkout's dirty tree
  printed `SELFTEST: FAIL (18)` because a sibling lane had `scripts/harness/harness-vars.sh`
  untracked while `install-hermes.sh` referenced it (`staged_set` arms); the tip is green, the
  dirty tree was not the tip. The verdict-binding sweep prints
  `complete_rows=70 verdict_artifacts_checked=42 orphan_count=1`: only **CF-077** (owned by pending
  **CF-181**), down from the 2 this block recorded at `bc02e2c`, so CF-181's AC0 — which asserts
  `orphan_count=1` — reproduces again as written. Three sibling rows still own the structural fixes
  for this block: **CF-081** (the hand-typed counts and the hand-typed tip label), **CF-154** (the
  warning count does not follow from the board) and **CF-196** (duplicate event ids).
- **Earlier snapshot, 2026-11-05T10:07Z at tip `bc02e2c` (historical, not current):** 214 task rows, 403 events (max event id 402;
  one benign duplicate id 336, owned by **CF-196**) — 63 `complete`, 11 `in_progress`, 140 `pending`,
  no duplicate task ids. Both board files are byte-identical to their `origin/main` copies
  (`python3 scripts/board_drift.py check --workdir . --ref origin/main` prints `RESULT: OK`,
  214 vs 214 rows, 0 divergent ids). `scripts/boardctl validate` prints `RESULT: OK (4 warning(s))`
  (CF-034's free-form `guard_result`/`ci_result`, the duplicate event id 336 and the headerless board)
  and `key uniformity: 214/214 rows carry only canon keys (0 drift)`. 63/63 `complete` rows bind a
  commit that exists and is an ancestor of `origin/main`, and 71 evidence artifact pointers
  (62 unique paths) resolve in the tree (0 missing). `tests/selftest.sh` printed `SELFTEST: PASS`
  (rc 0) on three consecutive runs, `PASS 214/214 rows parse`, 284 `PASS` rows and 57 `FAIL` rows that
  all sit inside negative fixtures, at loadavg 8.62 / 7.51 / 6.82 (1 min) — deterministic at this tip,
  unlike the intermittent runs recorded against `84dadf3`. The verdict-binding sweep prints
  `complete_rows=63 verdict_artifacts_checked=36 orphan_count=2`: **CF-077** (owned by pending
  **CF-181**) and **CF-206**, whose bundle binds `dc9e0ea`, a commit the ops lane superseded with
  `d227eff` — so CF-181's own AC0, which asserts `orphan_count=1`, no longer reproduces as written.
  Four `complete` rows (**CF-034**, **CF-041**, **CF-182**, **CF-197**) carry no `task_completed`
  event, unchanged and owned by **CF-130**. Three sibling rows still own the structural fixes for this
  block: **CF-081** (the hand-typed counts and the hand-typed tip label), **CF-154** (the warning
  count does not follow from the board) and **CF-196** (duplicate event ids).
- **Earlier snapshot, 2026-11-05T00:41Z at tip `84dadf3` (historical, not current):** 185 task rows, 372 events (max event id 371;
  one benign duplicate id 336, owned by **CF-196**) — 63 `complete`, 9 `in_progress`, 113 `pending`,
  no duplicate task ids. Both board files are byte-identical to their `origin/main` copies
  (`python3 scripts/board_drift.py check --workdir . --ref origin/main` prints `RESULT: OK`,
  185 vs 185 rows, 0 divergent ids). `scripts/boardctl validate` prints `RESULT: OK (4 warning(s))`
  (CF-034's free-form `guard_result`/`ci_result`, the duplicate event id 336 and the headerless board)
  and `key uniformity: 185/185 rows carry only canon keys (0 drift)`. 63/63 `complete` rows bind a
  commit that exists and is an ancestor of `origin/main`, and 85 evidence artifact pointers resolve
  in the tree (0 missing; the two prunable absolute scratch logs on **CF-011**/**CF-013** sit beside
  committed artifacts on the same rows). `tests/selftest.sh` is **intermittent** at this tip: three
  back-to-back runs printed `SELFTEST: PASS` (rc 0), `PASS` (rc 0), then `SELFTEST: FAIL (1)` on the
  §18 arm `node-create missing-marker admitted an unverified node or rejected control` — a
  `printf | grep -q` assertion that answers 141 on SIGPIPE under `set -uo pipefail`, the **CF-168**
  class (which names the same shape in §7b). Read one red run as a candidate false red until it
  repeats. The verdict-binding sweep prints `complete_rows=63 verdict_artifacts_checked=36
  orphan_count=2`: **CF-077** (owned by pending **CF-181**) and **CF-206**, whose bundle binds
  `dc9e0ea`, a commit the ops lane superseded with `d227eff` — so CF-181's own AC0, which asserts
  `orphan_count=1`, no longer reproduces as written. Three sibling rows still own the structural
  fixes for this block: **CF-081** (the hand-typed counts and the hand-typed tip label), **CF-154**
  (the warning count does not follow from the board) and **CF-196** (duplicate event ids).
- **Earlier snapshot, 2026-11-04T23:53Z at tip `3f6115e` (historical, not current):** 181 task rows, 366 events (max event id 365;
  one benign duplicate id 336, owned by **CF-196**) — 62 `complete`, 9 `in_progress`, 110 `pending`,
  no duplicate task ids. Both board files are byte-identical to their `origin/main` copies
  (`python3 scripts/board_drift.py check --workdir . --ref main` prints `RESULT: OK`, 181 vs 181 rows,
  0 divergent ids). `scripts/boardctl validate` prints `RESULT: OK (4 warning(s))` (CF-034's free-form
  `guard_result`/`ci_result`, the duplicate event id 336 and the headerless board) and
  `key uniformity: 181/181 rows carry only canon keys (0 drift)`. `tests/selftest.sh` prints
  `SELFTEST: PASS` (exit 0), `PASS 181/181 rows parse`, 195 `PASS` rows and 50 `FAIL` rows that all sit
  inside negative fixtures (gateway public-bind refusals, the board-gate rejects, `2 of 3 rows parse`,
  the disk-floor empty-PATH arm) over 39 numbered sections plus lettered arms `4b`/`7b`/`31b`
  (42 arms; `bash docs/audits/cf198-section-mapping.sh` prints `arms_plan=42 arms_tree=42`,
  `RESULT: OK`), at loadavg 26.37 (1 min; sibling
  lanes and judges on this host, not a suite property). Three sibling rows still own the structural
  fixes for this block: **CF-081** (the hand-typed counts and the hand-typed tip label), **CF-154**
  (the warning count does not follow from the board) and **CF-196** (duplicate event ids).
- **Earlier snapshot, 2026-11-04T08:52Z at tip `7232954` (historical, not current):** 158 task rows, 300 events — 51 `complete`,
  8 `in_progress`, 99 `pending`, no duplicate task or event ids. `scripts/boardctl validate` prints
  `RESULT: OK (3 warning(s))` (CF-034's free-form `guard_result`/`ci_result` plus the headerless
  board) and `key uniformity: 158/158 rows carry only canon keys (0 drift)`. `tests/selftest.sh`
  prints `SELFTEST: PASS` (exit 0), `PASS 158/158 rows parse`, 119 `PASS` rows and 19
  intentional-fixture `FAIL` rows, 36 numbered sections plus lettered arms `4b`/`7b` (38 arms), at
  loadavg 6.77 (1 min; host load, not a suite property). Three sibling rows own the structural
  fixes for this block: **CF-081** (the hand-typed counts), **CF-154** (the warning count does not
  follow from the board) and **CF-155** (the plan's section count).
- **Earlier snapshot, 2026-11-04T08:42Z at tip `202fb61` (historical, not current):** 156 task rows, 295 events — 50 `complete`,
  8 `in_progress`, 98 `pending`. `scripts/boardctl validate` prints `RESULT: OK (3 warning(s))`
  (CF-034's free-form `guard_result`/`ci_result` plus the headerless board) and
  `key uniformity: 156/156 rows carry only canon keys (0 drift)`. `tests/selftest.sh` prints
  `SELFTEST: PASS`, `PASS 156/156 rows parse`, 119 `PASS` rows and 19 intentional-fixture `FAIL`
  rows, 36 numbered sections plus lettered arms `4b`/`7b` (38 arms), at loadavg 6.79 (1 min; host
  load, not a suite property). Two sibling rows own the structural fix for this block: **CF-154**
  (the warning count does not follow from the board) and **CF-155** (the plan's section count).
- **Earlier snapshot, 2026-11-04T03:01Z at tip `dae4e7a` (historical, not current):** 127 task rows, 193 events — 40 `complete`,
  5 `in_progress`, 82 `pending`. `scripts/boardctl validate` prints `RESULT: OK (3 warning(s))`
  (CF-034's free-form `guard_result`/`ci_result` plus the headerless board); the 44 `probe`-key
  warnings are gone because CF-129 relanded canon keys (`key uniformity: 127/127 rows`).
  `tests/selftest.sh` prints `SELFTEST: PASS`, `PASS 127/127 rows parse`, 92 `PASS` rows, 30
  numbered sections plus lettered arms `4b`/`7b`, at loadavg 15.60.
- At this tree (earlier snapshot, 116 task rows, 168 events): `scripts/boardctl validate` prints
  `RESULT: OK (47 warning(s))` — 44 rows carrying a free-form `probe` key, CF-034's free-form
  `guard_result`/`ci_result` prose, and the headerless board (no `board.jsonl`), so header-counter
  checks are skipped.
- `tests/selftest.sh` prints `PASS 116/116 rows parse` and `SELFTEST: PASS` (exit 0; 29 numbered
  sections plus lettered arms 4b and 7b — 31 arms).
  Nineteen `  FAIL` lines appear *inside* negative fixtures that assert a failure arm; count
  `SELFTEST:` and the per-section verdicts, never a raw `grep -c '^  FAIL'`.
- A `complete` row must bind the commit that carried it, not only an evidence artifact: CF-053
  reached `complete` with `commit_hash: null` and `worker_status: pending`, and now carries
  `80fca8b` (the commit that closed it) with the repoint re-verified by
  `scripts/lane_target.py scan` over the 19 code-factory lanes (`bad: 0`, `ok: true`).
- Two rows (CF-034, CF-041) are `complete` and commit-bound but carry no `task_completed` event;
  event 168 (audit, 2026-11-04) records the gap and CF-130 owns the reconciliation. No completion
  transition was minted for either id, because the log must not record a transition its writer did
  not witness.
- The CI-equivalent gate is not deterministic under load: `tests/selftest.sh` returned
  `SELFTEST: FAIL (1)` once in four runs at one tip on an unchanged tree, on the auth-marker arm.
  CF-142 tracks the reproduction and requires 20 consecutive agreeing runs plus a recorded loadavg.
  Before believing a single red, re-run it; before believing a single green, note the load.
- Completion evidence must live in this repository. Two rows (CF-011, CF-013) once cited an
  absolute scratch log outside the tree; the sync lane rebound them to a committed artifact —
  `docs/audits/code-factory-sync-2026-11-03-evidence-rebind.md` records the re-run commands and
  captured output.
- CF-012 is complete on the published tip with `docs/traceability-doctrine.md` and its committed
  evidence artifact; the row's closeout is bound to the board evidence record and GitReins verdict.
- The project wrapper is a dispatch shim; the authoritative board implementation remains the
  external coding-hermes `boardctl` package.
