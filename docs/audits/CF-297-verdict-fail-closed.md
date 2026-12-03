# CF-297 — repo_freshness: a verdict is a claim

Row: CF-297 (P2). Chapter: III.M3.S1b (track freshness); appendix unit
`docs/handbook/appendices/units/35-scripts-repo-freshness-py.md`.

## What was wrong

`report_text()` printed `FRESHNESS: PASS (0 measured, max lag 0)` whenever no row
was `FAIL`, including a run that measured nothing at all, and `--gate` exited 0 on
every `WARN` row. An unreachable remote with `lag 0` therefore read as fresh.

## What changed

`scripts/repo_freshness.py`: a single `classify()` decides the verdict and the exit
code for both the text and `--json` paths.

| Run | Verdict | Exit (no gate) | Exit (`--gate`) |
|---|---|---|---|
| any `FAIL` row | `FRESHNESS: FAIL (n of N workdirs, max lag L)` | 0 | 1 |
| nothing measured | `FRESHNESS: UNVERIFIED (0 of N workdirs measured; …)` | 0 | 1 |
| fetch-failure `WARN` (lag counted from unrefreshed refs) | `FRESHNESS: UNVERIFIED (… fetch failure(s) …)` | 0 | 1 |
| all measured, none stale | `FRESHNESS: PASS (n measured, max lag L)` | 0 | 0 |

Also: one `unmeasurable (N): <name> [<kind>], …` line names every skipped workdir
with its reason, and `--json` carries `measured`, `verdict_status`, `verdict`.
`tests/selftest.sh` gained the CF-297 arm (five assertions) inside section 41.

## Evidence — fixture transcript, with a red control

Fixture: `~/.hermes/cache/scratch/code-factory-foreman-2026-12-02-23-12-08/fx-297`
(seed repo + bare origin + `fresh` clone + `unreachable` clone whose origin was
moved + a non-git directory). The pre-fix script is `git show <base>:scripts/repo_freshness.py`.

| Case | Pre-fix (red control) | Post-fix |
|---|---|---|
| `--workdir notgit --no-fetch` | `FRESHNESS: PASS (0 measured, max lag 0)`, rc 0 | `FRESHNESS: UNVERIFIED (0 of 1 workdirs measured; 1 unmeasurable …)`, rc 0 |
| same `+ --gate` | `FRESHNESS: PASS`, **rc 0** | `FRESHNESS: UNVERIFIED …`, **rc 1** |
| `--workdir unreachable --gate` (fetch fails, lag 0) | `FRESHNESS: PASS (1 measured, max lag 0)`, **rc 0** | `FRESHNESS: UNVERIFIED (1 measured but 1 fetch failure(s) …)`, **rc 1** |
| `--workdir fresh --gate` | PASS, rc 0 | PASS, rc 0 (no over-refusal) |
| `--workdir notgit --workdir absent --no-fetch` | n/a | `unmeasurable (2): absent [missing], notgit [not-git]` |

## Evidence — the real fleet, the row's gate arm

`python3 scripts/repo_freshness.py --no-fetch` at the fix tip: exit 0, summary line
`repo-freshness: 217 workdirs, 24 measured (19 fresh, 5 failed), 193 unmeasurable, 0 fetch errors (bound 0, fetch off, max lag 116, report)`,
then the aggregate `unmeasurable (193): …` line, then
`FRESHNESS: FAIL (5 of 217 workdirs, max lag 116)`.

Before the fix the same fleet run printed `FRESHNESS: FAIL (5 of 217 workdirs, max lag 116)`
— the right word for the wrong reason: the verdict was computed from the 5 stale trees
alone, and the 193 workdirs that were never measured did not enter it. If those 5 were
brought current, the pre-fix code printed `FRESHNESS: PASS` over 193 unmeasured workdirs
(the same shape measured on 2026-11-05: `PASS (6 measured)` with 47 of 53 unmeasurable,
and on the fixture above as `PASS (0 measured)`). The post-fix run keeps the verdict on
the measurement and publishes the denominator on the line before it.
