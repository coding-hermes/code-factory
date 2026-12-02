# M6 — DOCUMENTATION

## 1. Identity

| Field | Value |
|---|---|
| Module name | DOCUMENTATION |
| Path | `~/code-factory/scripts/` — `master_doc_skeleton.py`, `master_doc_fill.py`, `master_doc_check.py`, `master_doc_panel.py`, `gen_nasa_handbook.py`, `gen_system_views.py`, `sheet_style.py`, `extract_owner_decisions.py`, `gen_unit_map.py`, `verify-patch.sh`, `panel_loop.py`, `ownership.py`, `handbook_spine.py` |
| Revision | `fbc19cbc807de729e25c358fa7e94207b912f010` (code-factory HEAD; `panel_loop.py` was rewritten for `--groups`/`--parallel` and `panel_supervise.sh`/`reap_orphan_writers.py` were added in `08a2c8a..fbc19cb`; every M6 file:line re-pinned) |
| Language / runtime | Python 3.14.9 (measured) |
| Owner lane | code-factory (control host) |
| Status | **UNVERIFIED** — `master_doc_check.py` (268 lines) read in full and its FAIL reproduced; the rest of the pipeline (`master_doc_fill.py`, `gen_nasa_handbook.py`, `master_doc_panel.py`, `gen_unit_map.py`, …) not read line-by-line; the gate reads `MASTER-DOC: FAIL`. **The legacy fill/render/panel pipeline is UNBUILDABLE against these M-numbered chapters** (B13): `master_doc_check.py:188`, `gen_nasa_handbook.py:253-260` and `master_doc_fill.py:422` all select `[0-9][0-9]-*.md`, which does not match `M0-…-*.md`, so the legacy pipeline cannot select or deliver these chapters. **The chapter-aware gate is `handbook_spine.py` (S9)**, which *does* select `M*.md` and exits 1 on any finding (`python3 scripts/handbook_spine.py` → `chapters=13 canonical contracts=18 findings=0`, exit 0); the legacy fill/render/check pipeline is retired for the M-numbered handbook, the supported render path is the manifest-driven `build_book.py` (§2), and the owner-delivery leg (CT-18) keeps its UNVERIFIED state until a full run's evidence closes it (§6, §7) |

## 2. Purpose, authority and position

The system's description of itself, and the gates that check that description on its way to the
owner.

**The supported build path is the manifest-driven builder (redline correction — this chapter
previously documented only the retired legacy renderer).** `scripts/build_book.py` reads the
`docs/handbook/BOOK.yaml` manifest (document id/issue, parts, chapters, figures, tables), runs the
source lint (`handbook_lint.py`), assembles each sheet, renders the PDF and gates the render: the
fit line (exit 3 on overflow), the furniture check (running head on every page, notice blocks
present), the skill's external checker (page size, monochrome-ink, font census, 300 dpi tiles) and
a font census of the finished artifact. The legacy `gen_nasa_handbook.py` / `master_doc_fill.py` /
`master_doc_check.py` pipeline selects `[0-9][0-9]-*.md` and cannot see these `M*.md` chapters at
all; it is **retired for this book**, and `master_doc_check.py` survives only as the unit-section
gate. `panel_loop.py` is the loop this handbook chapter is a product of, and
`handbook_spine.py` (S9) is the cross-chapter consistency gate that does select `M*.md`.

**What breaks if this module is absent.** The gate that grades the description is gone: a document
can lose its structure, cite lines that no longer exist, or stamp VERIFIED without locators, and
nothing refuses it. Concretely, without `master_doc_check.py` the empty-selection PASS returns — a
root with zero `NN-*.md` modules printing a vacuous `MASTER-DOC: PASS` — which is the exact failure
the gate now names at `:191-209` instead of silently passing.

**What breaks if it lies.** Two distinct failure modes:
- The PASS-over-zero failure (fixed): `DEFAULT_ROOTS` (`master_doc_check.py:52`) falls back to
  `docs/handbook/appendices/units`, and an empty selection is a named failure (`:191-209`).
- **The gate is a structural/citation gate, not a semantic truth verifier (F6-2).**
  `master_doc_check.py:128-138` reads the document's *supplied* status and imposes citation
  requirements (`VERIFIED` needs >=3 locators and at least one cited FACT-nn); `:214-216` retains
  and counts that supplied status. It does **not** verify that cited code supports the prose. The
  live result — `44 module(s): 37 VERIFIED, 50 error(s)`, `MASTER-DOC: FAIL` — shows 37 unit sections
  stamped VERIFIED alongside 50 errors: the stamp is the document's own claim, re-emitted, not a
  re-derivation of truth.

**Required behavior (normative).** Approved target behavior governs; the script audits and dated
measurements in §3–§13 are implementation coverage, not the requirement.

- **Six review stages, distinct and separately owned.** The documentation pipeline separates:
  (1) **generation**, (2) **structural checks**, (3) **semantic/buildability review**,
  (4) **evidence review**, (5) **visual checks**, and (6) **open blockers and owner acceptance**.
  Each stage has its own owner, inputs, result vocabulary and failure paths; no stage's green
  implies another's.
- **A checker exit-zero is not acceptance, and a reviewer budget-stop is not acceptance.**
  `panel_loop.py` exits 0 on a reached cap or a no-new-defect-class clean streak (§5) while
  blocking findings can remain open, and a structural gate's exit 0 says nothing about semantic
  truth (F6-2). Owner acceptance is a recorded human decision bound to the exact artifact
  identity, issued only when the open-blocker list is empty or explicitly waived.
- **Multi-page sections for engineering depth.** Chapters carry complete engineering contracts,
  settings, credentials, required metrics and recovery in multi-page sections, preserving the
  original nasa-handbook standard (clear technical idea, operating sequence, explanatory diagrams,
  purposeful tables and procedure cards, printed page/figure/table numbering, dated running
  furniture, monochrome print quality). Page count alone proves nothing.
- **Inventories after behavior.** Large source-audit and revision inventories are placed **after**
  the required behavior they cover, never before it; they are coverage evidence, not the
  specification.
- **Staged, revisioned output with exact-artifact checks.** Generated artifacts are staged with
  their retained gate reports; a release is published only when its required checks are satisfied;
  every delivery binds the source/dependency/manifest revisions, dirty-state status and the
  artifact's exact identity (hash, page count, issue date).
- **Rendered-page and tile inspection.** Blank Page fields, orphan headings/continuations,
  heading-only figure pages and clipped schemas are caught on the **rendered** pages and 300 dpi
  tiles — labels, arrows and collisions inspected, not inferred from source; fit, fonts and page
  size are enforced gates, not a printed census.
- **Authority.** Approved target behavior governs the specification; source locators and current
  counters show implementation coverage and deviations. A mismatch is recorded as
  implementation/document nonconformance, not adopted as the requirement (BOOK.yaml's "code beats
  this document" phrasing describes as-built evidence priority, not normative authority).

## 3. Submodule inventory

| Submodule | Unit | Classification | Evidence (invoking line) |
|---|---|---|---|
| S1 skeleton + census | `master_doc_skeleton.py` | **active** | `main()` entrypoint; structure-mapped |
| S2 fill | `master_doc_fill.py` | **operator-invoked** | `main()` (`:393`); `--engine api|hermes`, `--workers 2`, `--provider deepseek` (`:394-411`); no in-repo production caller |
| S3 gate | `master_doc_check.py` | **active** | `main()` at `:160`; selects `[0-9][0-9]-*.md` at `:188` |
| S4 panel | `master_doc_panel.py`, `panel_loop.py`, `ownership.py`, `panel_supervise.sh`, `reap_orphan_writers.py` | **active** (panel), **optional** (ownership) | `panel_loop.py` runs this loop; `panel_supervise.sh` supervises it and restarts on crash/cap/provider outage (`panel_supervise.sh:30` `while true`); `reap_orphan_writers.py` kills writer sessions whose parent round died (ppid==1 + the writer-prompt signature, `reap_orphan_writers.py:47-49`); `ownership.py` has no code caller (`grep -rn ownership.py scripts/` → self only) |
| S5 render | `gen_nasa_handbook.py`, `gen_system_views.py`, `sheet_style.py` | **operator-invoked** | `gen_nasa_handbook.py:247` `main()`; no in-repo caller (`grep -rn gen_nasa_handbook scripts/` → only `gen_unit_map.py:31` NOT_CALLERS) |
| S6 corpus | `extract_owner_decisions.py` | **operator-invoked** | no in-repo caller (grep empty) |
| S7 unit-map | `gen_unit_map.py` | **operator-invoked** | `main()`; no in-repo caller |
| S8 patch-chain drift | `verify-patch.sh` | **operator-invoked** | no in-repo caller, no cron/timer; run manually (VERIFY-PATCH: PASS) |
| S9 spine gate | `handbook_spine.py` | **operator-invoked** (run manually) | `python3 scripts/handbook_spine.py` — the cross-chapter consistency gate that *does* select `M*.md` chapters; its corpus root is the repository containing the script (or explicit `--handbook`/`--root`), never `~/code-factory` (the legacy `[0-9][0-9]-*.md` globs in `master_doc_fill.py`/`gen_nasa_handbook.py`/`master_doc_check.py` do not). What it actually enforces (verified against `handbook_spine.py:178-336`): (1) each canonical id CT-01..CT-18 is **cited** — it does **not** reject an unknown CT id (B01: an injected CT-99 passes rc 0); (2) cross-chapter producer/consumer **function-token** and **state-word** agreement for the 5 internal contracts only; (3) setting-default conflicts where `norm_default` yields a comparable value — it strips backticked spans, so defaults cited in different backtick refs compare equal, but a backticked-only default normalizes to '' (B01: `norm_default('`alpha`')` = ''); (4) dangling M/F references; (5) prose count claims (module/chapter/flow/contract — `submodule` is `None` at `:308`, so no submodule count is ever compared) |

A prose classification ("render the handbook", "extracts owner decisions",
"measures who references a unit", "chain-break detection") does not satisfy the classification rule,
which requires the
invoking line; a repo-wide grep finds no invoker for any of S5–S8 (only self-references and
`gen_unit_map.py`'s own `NOT_CALLERS` set at `:31`). They are **operator-invoked (optional)**.

**Finding F6-3.** `scripts/ownership.py` decides who owns the canonical checkout before
a lane blocks on it (`status`/`claim`/`release` over `.coding-hermes/panel.lock`). No script
invokes it; the writer/judge session runs it manually. Classification: **optional**. Its status
contract has four states: `clean` (no tracked or untracked paths), `held-by-live-worker` (a live
lock covers every dirty/untracked path), `residue` (untracked-only inherited residue), and
`unowned-changes` (tracked modifications, or untracked paths not covered by a live lock). The
invariant is: a tree whose `git status --porcelain` is non-empty is never `clean`, including when
the modification is staged. JSON retains `untracked` as the untracked-path count and adds `dirty`
(the tracked-modification count) and `dirty_paths` (the first 10 relative paths); `sample` remains
the first 10 paths for unowned changes. `clean` and `held-by-live-worker` exit 0; `residue` and
`unowned-changes` exit 3. Status expands untracked directories to individual Git-reported paths:
only root `.gitreins/rescued-*` paths qualify as inherited residue. Other untracked paths,
including files elsewhere containing that substring, make the tree `unowned-changes`; tracked
changes remain unowned even alongside rescue files. The `untracked` count is the number of
expanded paths, not collapsed porcelain directory entries. Re-runnable staged-change check:
`python3 scripts/ownership.py status --workdir "$fixture"` after staging `tracked.txt` must emit
`"dirty": 1`, `"dirty_paths": ["tracked.txt"]`, `"state": "unowned-changes"` and exit 3;
after `git restore --staged tracked.txt && git restore tracked.txt`, it must emit
`"dirty": 0` and `"state": "clean"` and exit 0. The board row's `chapter` value
`III.memory.ownership` is invalid—there is no memory module; this material is owned by M6.S4.

## 4. Dependencies

**4a. Runtime dependencies**

| Dependency | Version constraint | Where | How absence is detected |
|---|---|---|---|
| python3 | 3.x | control host | import/compile failure |
| hermes CLI (fill engine) | on the host | `--engine hermes` | `master_doc_fill.py` engine switch |

**4b. Library contracts**

| Import | Provider | Contract relied on | If it changes |
|---|---|---|---|
| `sheet_style.py` | this repo | render language for the sheets | a style change rewrites every sheet |
| `yaml` (PyYAML) | external | `gen_unit_map.py:20` `import yaml` — required to parse `docs/UNIT-MAP.yaml` | an absent PyYAML breaks the unit-map generator, not the gate |
| `/usr/bin/google-chrome` | external binary | `gen_nasa_handbook.py:305` invokes it headless with `--print-to-pdf`, 900 s subprocess timeout (`:315`) | an absent chrome (or a page that exceeds 900 s) fails the PDF render |
| `gen_unit_map.py` | this repo | measures trigger (who references a unit, the line text) | a wrong trigger mis-classifies active vs legacy |

**4c. Service contracts** — see §6.

## 5. Settings register

| Setting | Default | Range | Governs | What breaks if changed |
|---|---|---|---|---|
| `CF_MASTER_DIR` | unset | a directory | overrides root resolution (`master_doc_fill.py:26`, `master_doc_check.py:67`) | pointing it at a nonexistent dir yields a named failure |
| `DEFAULT_ROOTS` | <code>("docs&#47;master", "docs/handbook/appendices/units")</code> (`:52`) | existing dirs | root discovery order | <code>docs&#47;master</code> no longer exists, so the gate resolves to `appendices/units` |
| fill `--engine` | `api` (`master_doc_fill.py:409-412`) | `api` / `hermes` | which seat fills a module | `hermes` runs a real seat; `api` is one completions call |
| fill `--workers` | 2 (`:396`) | positive int | parallel fill workers | **0 or negative raises `ValueError: max_workers must be greater than 0`** — there is no serial fallback; `1` is serial execution (`ThreadPoolExecutor(max_workers=a.workers)` at `:450`) (B14) |
| fill `--provider` | `deepseek` (`:397`) | a `PROVIDERS` key | fill provider | an unknown provider is refused |
| fill `--limit` | 0 (`:395`) | int | cap on modules filled in one run | 0 = no cap; a positive N fills only the first N candidates |
| fill `--force` | false (`:401`) | flag | refill modules already FILLED/VERIFIED | without it, already-complete modules are skipped |
| fill `--only` | `""` (`:404`) | comma prefixes | narrow the candidate set (e.g. `05-,07-`) | a prefix matching none yields an empty run |
| fill `--model` | `""` (`:411`) | a model id | the seat model for `--engine hermes` | empty falls back to `openai/gpt-6.1-sol` (`:454`) |
| fill `--dry-run` | false (`:413`) | flag | list candidates without provider calls or writes | **`--dry-run` suppresses all provider calls and writes** (`:438-440`); `--force` decides *which* documents may be rewritten — the documented five controls omit the switches that decide whether writing or provider execution occurs (B11) |

**Historical spine coverage (S9, B5), not target policy.** The older
`handbook_spine.py` snapshot hardcodes 18 contract IDs and 13 external boundaries.
That implementation cannot certify the current 31-entry register. The target checker
consumes Part IV §IV.2.4, validates endpoints, versions, evidence class and actual
locator bounds, and rejects unknown/duplicate IDs. Its implementation remains
unqualified; the old source-coverage pass is retained below only as dated evidence.

**`panel_loop.py` settings and stop semantics (B14).** The loop that
produces this handbook carries its own controls; a process exit 0 is **not** document acceptance:

| Setting | Default | Range | Governs | What breaks if changed |
|---|---|---|---|---|
| `--rounds` | 6 (`:323`) | int; **0 = no cap** (`:340` maps 0 → `10**9`) | **absolute round ceiling** — the loop condition (`:351` `while st["round"] < rounds`) compares the *stored* round against `--rounds`; it does **not** count iterations from `--start-round` (B12) | a cap is a session budget, not a definition of done |
| `--max-seconds` | 21000 (`:324`) | int; 0 = no cap (`:341` budget) | the wall-clock budget | same |
| `--start-round` | None (`:325`) | int | **inert for the loop body** — `:342` (`rnd = args.start_round or (st["round"] + 1)`) sets only the printed "start round" value, then `:352` (`rnd = st["round"] + 1`) overwrites it from stored state before each writer runs, so the loop always resumes at `st["round"] + 1` (B12) | the flag does not resume at a specific round as its help implies — it is an inert override |
| `--writer-timeout` | 4200 (`:326`) | seconds | writer session deadline | too short kills the writer mid-round |
| `--judge-timeout` | 2700 (`:327`) | seconds | judge session deadline | too short yields MISSING seats |
| `--chapters` | "" (`:328`) | comma list | narrow the chapter set | empty = all chapters |
| `--groups` | "" (`:329`) | `M0,M1;M4,M5` semicolon-separated | explicit section groups (one writer per group, PANEL-LOOP's `--groups`) | overrides `--parallel`; a wrong grouping splits a contract seam across writers |
| `--parallel` | 1 (`:331`) | int | writers per round (0/1 = single writer) | >1 splits chapters by interleaved slice when `--groups` is absent (`:365-366`) |
| `PANEL_WRITER_MODEL` / `PANEL_WRITER_PROVIDER` | `deepseek-v4-pro` / `deepseek` (`:37-38`) | env override | writer seat model/provider | a wrong model runs the writer on an unmeasured seat |
| `FANOUT` / `MANIFEST` | hardcoded `cf-quorum-20261104` scratch paths (`:34-35`) | a path | the external fanout script + seat manifest | a dated scratch dir that no longer exists breaks the loop |

**Stop semantics (distinguish process success from acceptance).** `panel_loop.py:442-457` exits 0
on three conditions: unanimous PASS (`:445`), `clean_streak >= 2` (`:447-451`) — two consecutive
rounds with no *new defect class*, **even while blocking findings remain open** — or the cap
(`:456`). A `STOP: no new defect class` exit is a successful process termination, not proof the
document is aligned; the operator must read back the outstanding findings (the `CORRECTIONS.md`
per round) separately.

## 6. Contracts in and out

Canonical IDs come from the 31-entry Part IV §IV.2.4 registry. Local ids are
retired; each row carries the CT id its peer chapter cites.

| ID | Peer | Direction | Producer `file:function` | Consumer `file:function` | State |
|---|---|---|---|---|---|
| CT-16 | acceptance service | out | `scripts/build_book.py:612` build entry plus target receipt adapter (§16.2) | acceptance service validates BuildReceipt | TARGET-UNIMPLEMENTED — current builder exists; version-bound receipt handoff is not qualified |
| CT-18 | owner | out | artifact/receipt service (§16.3), following build_book.py | authenticated human decision endpoint | TARGET-UNIMPLEMENTED — no decision receipt proves this target boundary; retired renderer is not its producer |

CT-18 is a boundary contract: the consumer is a human owner, so "producer named + consumer
marked external" is the honest terminal state, not a chapter defect.

## 7. Verification

| Check | Command | Expected | Last run | Result |
|---|---|---|---|---|
| python compile | `python3 -m py_compile scripts/[m]aster_doc_*.py scripts/[g]en_*.py scripts/sheet_style.py scripts/extract_owner_decisions.py scripts/panel_loop.py scripts/ownership.py` | exit 0 | 2026-11-06 | PASS |
| shell parse | `bash -n scripts/verify-patch.sh` | exit 0 | 2026-11-06 | PASS |
| patch chain | `bash scripts/verify-patch.sh` | VERIFY-PATCH: PASS | 2026-11-06 | **PASS** — `5 stages, 4 patches, 57432007…` (the `deploy-doc` stage landed in commit `8ae4f82`) |
| doc gate over real modules | `python3 scripts/master_doc_check.py` | exit 1 with named errors | 2026-11-06 | **FAIL** — `44 module(s): 37 VERIFIED, 50 error(s), 0 warning(s), 10 fact(s)`, `MASTER-DOC: FAIL`, exit 1 |
| spine | `python3 scripts/handbook_spine.py` | `findings=0`, exit 0 | 2026-11-06 | **PASS** — `chapters=13  canonical contracts=18  findings=0` (after the CT-06 state reconciliation; the pre-fix run reported `CONTRACT STATE DISAGREEMENT=1` on CT-06) |

## 8. Metrics

**RED — none (absence-proved).** The documentation pipeline emits no counters or gauges.
`grep -nE 'prometheus|Counter|Gauge|Histogram|/metrics' scripts/[m]aster_doc_*.py scripts/[g]en_*.py
scripts/panel_loop.py scripts/ownership.py` → 0 matches. Module count, VERIFIED/FAILING split and
coverage are derived by the census, not emitted.

## 9. Log lines (verbatim)

| Level | Line | Emitted when | Kind |
|---|---|---|---|
| — | `%-46s %-10s %d error(s) %d warning(s)` (`master_doc_check.py:220-223`) | a module has errors/warns | evidentiary |
| — | `MASTER-DOC: FAIL` / `MASTER-DOC: PASS` (`:263`) | the gate completes | evidentiary (PASS is earned only over a non-empty, non-vacuous selection) |

## 10. Failure modes, indications and recovery

| Failure | Presents as | Distinguished from | Recovery |
|---|---|---|---|
| Stale locators | 50 locator errors naming nonexistent <code>docs&#47;master</code> paths | a vacuous PASS (now named, not silent) | **OPEN** — re-point the unit locators to the real root |
| Gate selection (legacy failure superseded) | legacy numeric-module gate does not select M-numbered chapters | supported BOOK.yaml path | run handbook_lint.py and build_book.py as §16.2 specifies; spine exists but its legacy registry coverage remains unqualified, not absent (P5-B-40) |
| File-shaped census | 44 unit sections, 0 of the docs, tests, prompts, skills, and config directories covered | a system-shaped census | **delivered** — CF-360: records 45–63 landed at `7299a127` and the census closed by the commit carrying this row; 63 units now cover 66/533 files (12.4%) and 32,866/146,362 lines (22.5%), remainder named per class in `handbook/appendices/units/00-INDEX.md` |
| Panel selection is stale | `master_doc_panel.py:67-71` globs <code>docs&#47;master</code> (deleted); `panel_loop.py:33-34` depends on a fanout script + seat manifest under a dated scratch dir; `unfinished_chapters` (`:62-70`) searches `III.*` ids, not `M*.md` filenames | a deployable panel loop | **OPEN** — F6-3: the two panel mechanisms use incompatible selection conventions |
| Stale doc drift | unit 12 still records CF-320 as live | current doc | **OPEN** — CF-381 |
| Spine state blind spot (closed) | M9 and M11 both cite CT-06 with different state words and the spine passed | a gate that compares states | **resolved** — the spine now compares the normalized state word for internal contracts, and CT-06 is reconciled to "works (dispatcher leg)" |
| Spine locator blind spot (open) | a chapter cites a line that does not exist, or a line outside the cited file | a gate that verifies locators | **OPEN** — the spine checks the *presence* of a `file:line` pattern, not that the line exists at that number in that file (B6) |

## 11. Limits and margins

- `LOCATOR` regex (`:39-41`) requires a leading lookbehind that allows a dot so
  `.coding-hermes/board/tasks.jsonl:7` is a valid locator — a checker bug that silently dropped
  the dot once failed a correct document.
- A module stamped VERIFIED needs >=3 locators and at least one cited FACT-nn (`:130-138`).
- **The chapter-fill and render stages of the build pipeline do not operate on the delivered chapter set (B15).** `gen_nasa_handbook.py:18` hardcodes <code>MODULES = REPO/"docs&#47;master"</code> (line 17 is
  `REPO = pathlib.Path(__file__).resolve().parent.parent`); `:253-259` selects `[0-9][0-9]-*.md` and
  refuses an empty selection (`no modules found`, exit 1). `master_doc_fill.py:26` defaults `MASTER`
  to <code>docs&#47;master</code> and `:422` globs `[0-9][0-9]-*.md`. Neither selects these `M*.md` chapters, so the
  legacy renderer is **not** the working delivery path for this handbook.

## 12. Cross-references

- This handbook chapter is a product of M6's `panel_loop.py`.
- M4 BOARD rows are the evidence-of-record entries the gate's locators point at.
- M8 SAFETY also touches `verify-patch.sh`; ownership is M6.S8 per OUTLINE (`OUTLINE.md:170`).

## 13. Evidence of record

- Code read: `master_doc_check.py` (268 lines, read in full); `master_doc_fill.py:24-28, 390-422`;
  `gen_nasa_handbook.py:15-20, 247-262`; `master_doc_panel.py:55-80`; `panel_loop.py:33-38, 321-461`
  (main() + config); `panel_supervise.sh` (47 lines); `reap_orphan_writers.py`
  (61 lines); `ownership.py` (222 lines, read in full).
- Commands run: `python3 scripts/master_doc_check.py` (FAIL, 44/37/50); `bash scripts/verify-patch.sh`
  (PASS); `grep -rn gen_nasa_handbook scripts/` (no caller).
- Board rows: CF-360, CF-374 (complete), CF-381.
- **Findings:**
  - **F6-1** (carried) — the gate exits 1 over 44 unit sections / 50 errors; the `[0-9][0-9]-*.md` glob
    does not select these M-numbered chapters.
  - **F6-2** — the gate is structural/citation, not a semantic truth verifier
    (`:128-138`, `:214-216`); the gate reports the supplied status rather than recomputing it.
  - **F6-3** — `ownership.py` classified (optional); `master_doc_panel.py` and `panel_loop.py` use
    incompatible, dated selection paths.
  - **F6-4** (new) — S5–S8 have no in-repo invoker (grep empty); reclassified operator-invoked
    (optional), not "active".
  - **F6-5** (B5) — `handbook_spine.py` is the gate that actually selects these `M*.md`
    chapters and was undocumented in M6; added as S9 with its five checks, the BOUNDARY policy, and
    the state-agreement check (and its residual locator blind spot).
  - **F6-6** (new) — `panel_loop.py` was rewritten for `--groups`/`--parallel` (the
    PANEL-LOOP "sections written together" rule); `panel_supervise.sh` (supervisor) and
    `reap_orphan_writers.py` (orphan reaper) are new S4 units. All M6 `panel_loop.py` locators
    re-pinned to the rewritten file (`main()` at `:321`, config `:33-38`, stop `:442-457`).

## 15. Normative document production and acceptance contract (P3-12)

The supported build path is manifest-driven. `BOOK.yaml` is the declared source set; the builder resolves every part, chapter, figure, table and gap sheet before rendering. Generation, structural lint, semantic/buildability review, evidence review, rendered visual inspection and owner acceptance are separate stages with separate results. A stage may report PASS only for its own inputs and never upgrades a later stage.

The six-stage build pipeline is (1) markdown lint, (2) manifest assembly,
(3) pagination/render/fit/furniture, (4) visual QA, (5) completeness plus
cross-section consistency, and (6) operational conformance. VIII.9.1 maps these to
seven acceptance results: stage 1 → lint; stages 2–3 → build; stage 4 → visual QA;
stage 5 → completeness AND cross-section consistency as separate results; stage 6 →
operational conformance; external owner decision → owner acceptance. The stage-16
receipt must preserve that mapping rather than treating six stages and seven results
as a one-to-one count or inheriting a pass from the previous stage.

The artifact manifest records document id, issue, source commit, manifest digest, dependency revisions, dirty state, page count, figure/table inventory and artifact hash. A missing reference fails the build. The request is `cf.handbook-build.v1` and the result is `cf.handbook-receipt.v1` (§16.2); a budget stop, reviewer cap or empty selection is INCOMPLETE. Owner acceptance binds the exact artifact hash and is withheld while unwaived blockers remain; §16.3 limits waiver authority, severity and expiry.

The rendered gate checks fit, page size, monochrome output, fonts, running furniture, folios, figure references and 300 dpi tiles. The source gate checks backticks, escaped pipes, required identifiers and cross-chapter contract consistency. The legacy `[0-9][0-9]-*.md` pipeline remains retired for M-numbered chapters and is not a competing authority. Historical coverage and current target behavior are labeled separately.

Required metrics cover stage duration, candidate and artifact counts, missing references, lint/build/visual failures, unresolved blockers, reviewer budget stops and acceptance latency. Acceptance cases cover a missing figure, an orphan heading, an undersized label, a stale citation, a clean structural gate with an open semantic finding and a repeated build with the same manifest digest.

<a id="III.M6.S7"></a>
### III.M6.S7 — what a published appendix may say about a node address

Every unit in `docs/handbook/appendices/units/` is published to the owner, so the appendix corpus is graded as publication truth by the gate in `tests/selftest.sh` section 61 (`cf050_publish_gate`). Two leak families are refused, both over the union of the index and `HEAD`, both with baseline 0:

- an absolute host-home path — `/home/<user>/…` — the CF-050 family;
- a private IPv4 literal — `192.168.…`, `10.…` or `172.16.…`–`172.31.…`, all four octets anchored — the CF-470 family. The gate greps it with

      \b((192\.168)|(10\.[0-9]{1,3})|(172\.(1[6-9]|2[0-9]|3[01])))\.[0-9]{1,3}\.[0-9]{1,3}\b

  and its FAIL row names that pattern and every offending `file:line`, not a bare count. The unanchored spelling `\b(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.)` is **not** the criterion: it matches ordinary prose list numbering (`10. **Do not grade your own homework.**`) and can never pass on this corpus.

What an appendix may publish instead is the placeholder spelling this corpus already uses: `<node-ip>` for the address and `<node-ip>:<port>` — or `<port>` on its own — for the gateway. The verdict, the HTTP code and the detail text stay verbatim, because the ladder's output is the evidence; only the addressing is replaced. Not leaks, and no placeholder needed: a loopback address, a hostname, and an address from an RFC 5737 documentation range (`192.0.2.0/24`, `198.51.100.0/24`, `203.0.113.0/24`), which is what an executable fixture must use when it needs an address to parse. `docs/audits/` is excluded from the address family alone, because an audit report's job is to quote the leak it reports. `.coding-hermes/evidence/**` is exempt from BOTH arms — absolute host-home paths and private-address literals — because an evidence transcript's job is to quote the run it records, including the paths and addresses that run touched; redacting it would make the evidence inauthentic. That exemption is the evidence subtree alone: the board keeps its own exclusion and every other path in the tree, `.coding-hermes/` included, is still graded by both arms. A staged removal opens the gate's repair path, so the commit that redacts an address is not refused by the gate it is fixing. The corpus-level consistency gate that selects these chapters is `handbook_spine.py` (S9, §7); this section does not restate its checks.

## 16. P5 reproducible build and decision protocol

This section resolves P5-B-33/34/36/38. It distinguishes the supported source path
(`BOOK.yaml` → `scripts/build_book.py`) from its unqualified target receipt and
acceptance adapters. A clean source lint is not a rendered-book or owner-approval claim.

### 16.1 Manifest, dependencies and geometry

BOOK.yaml is UTF-8 YAML 1.2 with duplicate keys, tags, aliases and merge keys refused.
The current manifest has exactly doc, parts, figures and rules. doc has required
id/title/subtitle/scope/classification (nonempty strings) and issue (quoted YYYY-MM-DD).
parts is an ordered nonempty list of `{id:ID,title:Text,files:relative-path[],prefix:UInt?}`;
only prefix is optional. figures is an ordered list of `{code:decimal-label,
file:relative-path,caption:Text}`; code is parsed from its YAML scalar spelling, not
binary float (3.10 differs from 3.1). New manifests quote these codes. rules is an
ordered nonempty Text array. Paths resolve under docs/handbook, cannot escape through
symlinks, and must exist exactly once. Every parts/chapter Markdown source and every
referenced SVG appears in the manifest; unexpected source files, duplicate ids/codes,
unknown keys and missing/empty parts fail MANIFEST_INVALID before rendering. Migration
of a legacy numeric figure scalar preserves its original spelling or refuses, never
silently rounds it. Array order determines part/page order, not filesystem order.

A build request (`cf.handbook-build.v1`) contains document_id:ID, issue:Text,
source_commit:GitOID, book_digest:SHA, build_lock_ref:EvidenceRef,
source_date_epoch:UInt, allow_dirty:boolean (must be false for acceptance),
output_directory:AbsolutePath, idempotency_key:ID. Book digest hashes JCS of the
normalized manifest; the source inventory binds each raw file SHA, mode and path.
A clean detached source commit is mandatory for accepted artifacts. Draft dirty builds
record every content hash and dirty=true and cannot receive owner acceptance.
source_date_epoch is that commit's committer UTC second; issue is manifest issue,
never current time. Locale C.UTF-8, TZ=UTC, font selection, browser flags, dependency
bytes and page order are pinned. PDF creation/modification dates and document ID are
derived from source_date_epoch and input digest, not wall clock/randomness. Byte-identical
inputs/lock must yield byte-identical PDF; otherwise BUILD_NONDETERMINISTIC blocks
qualification. An incidental dependency or font found on PATH cannot satisfy the lock.

`cf.book-lock.v1` has schema_version, platform, source_commit, artifacts (M1 release
artifact type), python_version, browser_version, font_inventory
`[{family:Text,style:Text,ref:EvidenceRef,digest:SHA,license_ref:EvidenceRef}]`,
template_ref, checker_ref, builder_digest, issue_rules_version, qualification_ref,
issuer_key_id and signature. The artifact set includes Python runtime, PyYAML, PyMuPDF,
Chromium/Chrome, every Python/native dependency, `book_style.py`, renderer/checker and
fonts. A fresh user-space environment installs only those verified archives/wheels
with offline dependency resolution; absent digest refuses BUILD_LOCK_INCOMPLETE.
The external nasa-handbook `scripts` directory's `check.py`, template and fonts are snapshotted
as immutable EvidenceRefs in that lock, not resolved from a mutable home skill directory.

Decision slot B-DOC-LOCK: release owner either qualifies a snapshot of the current
nasa-handbook toolchain or a replacement reproducible toolchain against the rules below.
Default is no approved document release lock and no reproducibility certification.
The current builder's ambient skill paths and mtime-derived issue behavior are
implementation deviations, not normative dependencies an independent builder must guess.
No font/browser digest or live render is fabricated by this spec edit.

The supported Markdown subset is ATX headings, paragraphs, ordered/unordered lists,
blockquotes, emphasis, inline code, escaped pipes, pipe tables with one header row,
fenced code/checklist blocks, and standalone relative SVG images with alt/caption.
Raw HTML, executable directives, remote images, unmatched fences/backticks and
unregistered image extensions refuse SOURCE_SYNTAX_UNSUPPORTED. Heading/contract/figure
refs must resolve exactly once. Tables split only between complete body rows, repeat
the header and a continuation caption, and never leave a lone header. A heading must
share its page with at least two body lines or one complete table row; otherwise it
moves. Code/preformatted lines never clip; unbreakable content fails fit rather than
shrinking below the text floor.

The target sheet is A4 portrait 210×297 mm, tolerance 0.2 mm. Body width is 170 mm
with 20 mm side margins; running header band ends at 22 mm, body starts at 28 mm,
footer band starts at 278 mm. Body/figure content ends no lower than 272 mm; the
existing PDF extraction rounding gate at 276 mm is a secondary hard limit, not
permission to invade the 6 mm footer clearance. Every page carries document id, part,
issue and consecutive folio; tables/figures have resolved unique labels. Body text
minimum is 9 pt, table/code 8 pt, rendered figure label 2.5 mm high. Routed Gothic
and Letter Gothic are required technical faces; exactly one licensed serif chosen in
the lock (Iowan or Georgia) serves prose. All are embedded; substitution is failure.
Figures preserve aspect ratio at min(1,170/width_mm,250/height_mm), with a 200 mm height
ceiling when sharing a flow page. A figure exceeding label floor after fitting moves
to its own sheet or is redesigned, not shrunk further. Page content is black, white
or neutral gray only (RGB channels within 1/255); every page has a 300 dpi raster tile
for inspection. Overlap/clipping, missing glyph, unresolved reference or nonconsecutive
folio is a blocking visual finding. [Geometry basis: build_book.py:61–71,115–128.]

Output directory contains `<document_id>-<issue>.pdf`, same-stem HTML,
`source-inventory.json`, `build-receipt.json`, `fonts/`, `tiles/page-0001.png` onward,
and `gates/<stage>.json`. Each output is written temporarily, fsynced, renamed and
hashed before receipt publication; the receipt is uploaded to M3 evidence custody.
A failed build retains diagnostics, does not replace a prior accepted artifact, and
returns BUILD_FAILED plus the failed stage. No automatic publication follows build.

### 16.2 Gate stages and CT-16 handoff

Stages are `source`, `build`, `semantic`, `evidence`, `visual`, `owner` in that order.
The source stage runs `python3 scripts/handbook_lint.py`, then a registry/type/locator
consistency check against Part IV §IV.2.4 and the pinned source inventory. Existing
`handbook_spine.py` is a source-coverage aid until it consumes that registry; its
hardcoded legacy count cannot certify the target. Build runs
`python3 scripts/build_book.py --out <output_directory>/<document_id>-<issue>.pdf`
in the locked environment and requires fit/furniture/checker output. The command emits
that receipt today: it measures the declared body/table/code floors and the drawing-label
floor on the rendered pages, writes a real PDF outline so every contents entry is a live
destination, and records the seven acceptance results with their own evidence class
(`source-static`, `rendered-artifact`, `rendered-readback`, `cross-contract-closure`,
`runtime-execution`, `owner-decision`) alongside source, model, fixture and build
identities. The external sidecar (`<document_id>.record.json`) is written after final
pagination and names the exact bytes, pages and SHA-256 of the delivered artifact.
Semantic/evidence reviewers independently inspect cross-contract behavior and
source-bound claims. Visual review examines every 300 dpi tile, not a sample.

BuildReceipt is `{schema_version:"cf.handbook-receipt.v1",build_id:ID,
document_id:ID,issue:Text,source_commit:GitOID,source_inventory_digest:SHA,
book_digest:SHA,build_lock_digest:SHA,dirty:boolean,artifact_digest:SHA,
artifact_ref:EvidenceRef,page_count:PosInt,figures:ID[],tables:ID[],
stages:[{name:Enum,status:PASS/FAIL/INCOMPLETE,reviewer_id:ID,
evidence_refs:EvidenceRef[],started_at:Time,finished_at:Time}],
findings:Finding[],created_at:Time}`. It includes source/build/semantic/evidence/visual
results only; owner state is stored in the separate decision, not retroactively
inserted into the hashed receipt. The build service publishes CT-16 to the acceptance
service. A response `{receipt_ref:EvidenceRef,state:ready/blocked}` confirms receipt
custody, not approval. Missing required stages, caps, empty selection and timeouts are
INCOMPLETE. Stage budget defaults are source 120 s, build 1800 s and each review 3600 s;
a cap emits evidence and never closes findings. M0 telemetry records document-stage.

### 16.3 Findings, independence and owner decision (CT-18)

Finding is `{id:ID,fingerprint:SHA,severity:critical/major/minor,stage:Enum,
location:Text,requirement_id:ID,description:Text,state:open/fixed/waived,
evidence_refs:EvidenceRef[],resolution_ref:EvidenceRef|null}`. Fingerprint hashes JCS
`[requirement_id,location,description]`; exact duplicates retain the original id plus
source refs, semantic merges require reviewer rationale and preserve both originals.
Critical/major are blockers. A fixed finding requires changed-source/artifact evidence
and an independent reviewer readback. The author cannot approve their own semantic,
evidence or visual stage; reviewer principal differs from author, regardless of model.
Owner is an authenticated human with project acceptance role, not a renderer agent.

Critical findings and identity/integrity/security/required-evidence failures are never
waivable. Major non-safety presentation findings may be waived only by the owner,
using `{finding_id,artifact_digest,reason,owner_id,issued_at,expires_at}` signed under
the authority identity; maximum validity is 30 days. Minor findings are visible but
nonblocking. Expired waiver or any artifact-byte change requires a new decision.
Thus acceptance is withheld while any unwaived blocker remains; a valid permitted
waiver resolves the blocker for that exact artifact only, never reports it fixed.

CT-18 decision is `{schema_version:"cf.handbook-decision.v1",idempotency_key:ID,
decision_id:ID,document_id:ID,issue:Text,artifact_digest:SHA,build_receipt_ref:EvidenceRef,
owner_id:ID,decision:accept/reject/withhold,waiver_refs:EvidenceRef[],reason:Text,
decided_at:Time,expires_at:Time|null}`. Authenticated owner_id must match sender;
accept requires clean source and all required stages PASS or an explicitly permitted
waived review finding. Expiry is the earliest waiver expiry, otherwise null. The
service persists the immutable decision and artifact retention hold before ACK,
returns its evidence ref, and verifies readback. Repeated decision_id/input replays;
changed input is DECISION_CONFLICT. New owner decisions use new IDs and name the prior
receipt in reason; prior decisions remain historical. Delivery includes the artifact,
complete build receipt and decision reference. The human boundary is qualified by
that observable authenticated action, never an imaginary function inside the owner.

## 17. III.M6 — documentation build reproducibility (P5G-32; P5-B-33)

This is a chapter-level III.M6 contract; the outline assigns no submodule to the
manifest-driven build. Section 16 remains the authority for the complete protocol.
The source baseline `17915cd3` pins the repository's manifest, builder and this
chapter's pre-section-17 specification, not an approved dependency lock or a PDF.

### 17.1 Build inputs and control

Actor: An independent builder executes the build; independent reviewers assess its
semantic, evidence and visual stages; the authenticated owner decides acceptance.
Data shape: The request, signed `cf.book-lock.v1`, source inventory, receipt and owner
decision use the fields and evidence references specified in §16.1–§16.3.
Ordering: Resolve the manifest and verified offline lock; lint; assemble and render;
check fit, furniture and fonts; review semantic, evidence and every visual tile;
record the owner decision against the final artifact digest.
Failure behavior: Missing lock bytes, missing sources, failed gates or nondeterministic
output block qualification; a timeout or empty selection is INCOMPLETE, not PASS.
Recovery rule: Retain diagnostics and the previous accepted artifact; correct the input
or obtain a qualified lock, rebuild from clean pinned inputs, and repeat affected gates
and artifact-bound decisions. No release lock is approved by this section.

The manifest is `docs/handbook/BOOK.yaml`; the supported builder is
`scripts/build_book.py`, and the source lint is `scripts/handbook_lint.py`. Pin their
source with the commit above and pin all runtime, browser, Python and native packages,
checker, template and licensed font bytes in the signed lock as §16.1 requires. A
source commit alone does not pin those external dependencies. The lock decision remains
open; identical accepted output cannot be claimed until a toolchain is qualified.

### 17.2 Deterministic geometry vector

| Input | Expected result | Rule |
|---|---|---|
| A4 width 210 mm, left and right margins 20 mm each | Body width 170 mm | Width minus both margins; tolerance and other vertical and typography rules remain those of §16.1. |

Validate this vector with the single command below. It checks only the arithmetic,
not a PDF, the dependency lock, or acceptance; expected output is `PASS 170 mm` and
exit 0. A mismatch prints `FAIL` and exits 1.

```sh
awk 'BEGIN { w=210; m=20; body=w-2*m; if (body==170) { print "PASS 170 mm"; exit 0 } print "FAIL"; exit 1 }'
```

## RED field count: 2 (Status §1 — own gate reads FAIL, Metrics §8)

## FLIGHT DATA FILE - M6 DOCUMENTATION

```checklist
TITLE: M6 DOCUMENTATION
WHO: DOC PANEL
LINT - python3 scripts/handbook_lint.py
√ SOURCE - handbook_lint: clean; registry and locator validation remain separate
BUILD - python3 scripts/build_book.py --out <pdf>
√ GATES - locked source, fit, furniture, checker, semantic/evidence and every-page visual review
DECIDE - publish CT-16 receipt, then obtain authenticated CT-18 owner decision
√ HASH - decision binds the exact artifact digest; a process exit is not approval
FIGURE FIT - svg_fit scales a sheet by min(1, 170/w_mm, 250/h_mm), aspect kept
√ ONE RULE - the builder's fit rule and gen_handbook_figures.min_label_mm agree
CROSSWALK - spot-check one M-id against its chapter section
√ MATCHES - the crosswalk row and the chapter agree
```
