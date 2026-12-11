# 12. scripts/github-app-refresh.sh

| Field | Value |
|---|---|
| Path | `~/code-factory/scripts/github-app-refresh.sh` — 229 lines at the copy this unit was re-derived against [scripts/github-app-refresh.sh:1] |
| Repository | `code-factory` [scripts/github-app-refresh.sh:1] |
| Revision | the **CF-320 fix blob** `0b5d83f2b8439269a6348115e7bd016875f1c215` (`git rev-parse 83cf8cc:scripts/github-app-refresh.sh`), 175 lines, sha256 `b1d8f4feab5b4feed5657917c5c773018fa0fbab412a7a82c2965ce4363f1970`. The locators below index the HEAD copy of that file in this worktree (`wt/cf381`, base `9e3d76d3`), sha256 `564276663aedefddf9102c79e0fb95d201b7dbf0b18e80b51ee384282bae7970`, 229 lines: `git diff --numstat 83cf8cc -- scripts/github-app-refresh.sh` = `54 0`, and every hunk lands at or before the fix blob's line 57, so the fix blob's lines 57-175 — the whole credential-write path every fix row below describes — are content-identical to HEAD's 111-229 at a constant `+54` offset (fix-blob `:57` is HEAD `:111`, `:58` is `:112`) |
| Status | **VERIFIED — 144 distinct locators (284 citations) across 9 files, every one resolving on the copy named above; node-side remote body read-from-code (no node touched), stated as such in §6 and §8** |
| Default token file | `$HOME/.config/code-factory/github.token` [scripts/github-app-refresh.sh:112] |
| Default env file | `$GITHUB_APP_ENV_FILE` or `$HOME/.config/code-factory/github-app.env` [scripts/github-app-refresh.sh:28] |
| Exit codes | `0` success, no-op or dry run · `1` a named refusal · `2` usage [scripts/github-app-refresh.sh:111-119] |

## 1. Purpose and why it matters

- **What it is:** the only thing in the tree that re-mints a GitHub App installation token. GitHub issues that token for exactly 3600 s, so "a node provisioned today and pushing tomorrow has a dead credential unless something re-mints it" [scripts/github-app-refresh.sh:17-21]. At this copy `grep -rln 'github-app-refresh'` over `*.sh`, `*.md` and `*.py` returns 19 paths: this script, `scripts/github-app-setup.sh` — which *checks* for a refresh timer and its cadence [scripts/github-app-setup.sh:200-242] — `scripts/bunker-provision.sh` (which runs the mint once, at provisioning), the skill block the header points at [skills/code-factory-bunker/SKILL.md:184], the index row [docs/handbook/appendices/units/00-INDEX.md:25] and the lib-inventory row [docs/handbook/appendices/units/22-scripts-lib-sh.md:67]. Nothing else mints: the minter is invoked from exactly one place in this file [scripts/github-app-refresh.sh:139].
- **Two modes, one rule.** Local mode refreshes this host's own file [scripts/github-app-refresh.sh:158-197]; node mode mints here and installs into a bunker node [scripts/github-app-refresh.sh:199-229]. The rule is that "the App PRIVATE KEY never leaves the control host. The node only ever holds a token that dies within the hour" [scripts/github-app-refresh.sh:13-15]. Credentials are carried as file paths at mode 600, never as argv values [docs/handbook/appendices/units/_facts.md:25] (fact: FACT-05) — and this script obeys that: the token reaches the node by `bunker cp` of a 0600 temp file [scripts/github-app-refresh.sh:207-211], never as an argument.
- **What breaks if it is ABSENT:** a node keeps a credential that expired 3600 s after provisioning. The provisioner measures GitHub auth exactly once, at install time — the remote probe emits `github=$([ -s "$HOME/.node/auth/github.token" ] && echo present || echo absent)` [scripts/bunker-provision.sh:354] and the controller turns that into one verdict row [scripts/bunker-provision.sh:378-379] — and never again. The foreman is meant to run on that bunker node, not on the control host [docs/handbook/appendices/units/_facts.md:21] (fact: FACT-01), and one bunker serves one project's every lane [docs/handbook/appendices/units/_facts.md:22] (fact: FACT-02), so an expired token does not stop *a push*: it stops the whole project's lanes, hours after the provisioning tick that looked green. The symptom is 401s that read like a permissions bug.
- **The timer variant is arming code now, not just advice.** The header tells the operator to run this "from a user systemd timer ... every 20 minutes with `--min-age 2400`" and points at a doc block in `skills/code-factory-bunker/SKILL.md` [scripts/github-app-refresh.sh:17-21]. That block exists and documents both the installer and a cron fallback [skills/code-factory-bunker/SKILL.md:184]; `--install-timer` writes the service and timer under `$HOME/.config/systemd/user` and prints the `systemctl --user enable --now` line it will not run itself [scripts/github-app-refresh.sh:67-99]. What is still true: **no unit file is tracked** (`git ls-files | grep -E '\.(timer|service)$'` → 0 files), so a fresh clone arms nothing until someone runs that subcommand or the cron line, and the setup check only *warns* when it finds no timer for the node [scripts/github-app-setup.sh:238-241]. A host with no timer loses push rights 3600 s after provisioning while every script exits 0.
- **What breaks if it LIES:** the rows an operator reads as proof of freshness are derived from the local file's **mtime**, not from the API's `expires_at`. `life_left` computes `3600 - age` from `os.path.getmtime`, with the age clamped at 0 [scripts/github-app-refresh.sh:126-130], and the minter's skip decision is `age < if_older` on the same mtime [scripts/github-app-token.py:610-618]. The minter *does* print the real `expires_at` [scripts/github-app-token.py:634-642] and **nothing stores or re-reads it** — so no component can cross-check a token's true expiry against the wall clock. Measured direction (§3 T10a): a file whose mtime is one hour in the future is reported as `~3600s left` and is never re-minted.
- **Second lie surface, measured and now CLOSED (§3 T4):** the mode check used to print `FAIL mode` and then continue. At this copy it prints the FAIL row, names the refusal and exits 1 **before** the credential store is touched [scripts/github-app-refresh.sh:180-185], and "refreshed" is decided from a before/after re-read of the file — mtime plus sha256 — never from a sentence the minter printed [scripts/github-app-refresh.sh:146-176]. T4 and T4r in §3 are the same probe run against this copy and against the pre-fix `dad2749` blob: the store keeps its old line in the first and silently receives the token the row just rejected in the second.

## 2. Dependencies and library contracts

### 2a. Runtime dependencies

| Dependency | Version | Where it must exist | Absence detected by |
|---|---|---|---|
| `bash` | 5.3.9 measured here; the script needs nothing newer than `local`, arrays and `${2:-}` [scripts/github-app-refresh.sh:44-61] | Anywhere on `PATH` — the shebang is `#!/usr/bin/env bash` [scripts/github-app-refresh.sh:1] | Not detected by the script: a POSIX `sh` gets as far as the first `local` and then dies when `life_left` runs [scripts/github-app-refresh.sh:127] |
| `python3` | 3.14.9 measured here; only `os`, `sys`, `time` are used in the age line [scripts/github-app-refresh.sh:128] | On `PATH`, resolved once into `$PY` | **Named refusal, exit 1**: `FAIL python3 — python3 is required to sign the App JWT` [scripts/github-app-refresh.sh:113-114] |
| `scripts/github-app-token.py` | The sibling minter, in the same directory as this script | `$HERE/github-app-token.py`, tested with `-r` | **Named refusal, exit 1**: `FAIL minter — ... is missing` [scripts/github-app-refresh.sh:115] |
| A readable App env file | Pointers only, no secret: `GITHUB_APP_ID`, `GITHUB_APP_INSTALLATION_ID`, `GITHUB_APP_PRIVATE_KEY_FILE` [scripts/github-app-token.py:24-27] | `$GITHUB_APP_ENV_FILE` or the default [scripts/github-app-refresh.sh:28], tested with `-f` | **Named refusal, exit 1**, naming the setup script: `run scripts/github-app-setup.sh --apply once` [scripts/github-app-refresh.sh:111] |
| `stat` with `-c` (GNU/coreutils) | coreutils 0.10.0 (uutils) measured here | `PATH`, local mode only | Detected as a refusal, not a shrug: a `stat` that rejects `-c` falls through the `echo '?'` arm [scripts/github-app-refresh.sh:180], `'?'` is not `600`, and the mode row now exits 1 [scripts/github-app-refresh.sh:181-185] (§3 T4) |
| `mktemp` | coreutils | `PATH`; honours `TMPDIR` | Not detected: the command substitution yields an empty name and the later `rm -f ""` is a no-op [scripts/github-app-refresh.sh:189] [scripts/github-app-refresh.sh:207] |
| `bunker` client | not in this tree; `~/.local/bin/bunker` on the control host here | `PATH`, **node mode only** — local mode never looks for it [scripts/github-app-refresh.sh:158] [scripts/github-app-refresh.sh:201] | **Named refusal, exit 1**: `FAIL bunker_cli — the bunker client is not on PATH` [scripts/github-app-refresh.sh:202], measured §3 T18 |
| `systemctl` (user session) | `--install-timer` only; `CF_SYSTEMCTL` is the test-only override [scripts/github-app-refresh.sh:39] | `PATH`, and a *running user manager* | **Named refusal, exit 1, nothing written**: `FAIL install_timer — ... is unavailable; nothing written, timer is unarmed` [scripts/github-app-refresh.sh:88], measured §3 T24b |
| Network to the GitHub API | — | Outbound HTTPS from the **minter**, not from this script: `grep -c curl scripts/github-app-refresh.sh` = 0; the only `--api-base` this file does is pass-through [scripts/github-app-refresh.sh:40] [scripts/github-app-refresh.sh:122] | The minter turns any transport failure into one FAIL row, which this script reports as `FAIL refresh` and exit 1 [scripts/github-app-refresh.sh:162] |

### 2b. Library contracts

| Import / call | Provider | Contract relied on | If it changes |
|---|---|---|---|
| `. "$HERE/lib.sh"` [scripts/github-app-refresh.sh:26] | this repo: `scripts/lib.sh` | Five printers and one probe: `say` / `ok` / `bad` / `warn` / `note` [scripts/lib.sh:5-9] plus `have` [scripts/lib.sh:41-45]. **`bad` prints a FAIL row and increments `FAILED` but never exits** [scripts/lib.sh:7], and `FAILED` is pre-seeded to 0 by the same file so an unset variable cannot abort a caller under `set -u` [scripts/lib.sh:11] | This script never reads `FAILED` — every refusal carries its own `exit`, or a `return` the caller turns into one: **all 22 `bad` call sites in this copy do**, eleven in the credential path [scripts/github-app-refresh.sh:111-225] and eleven in the install-timer path [scripts/github-app-refresh.sh:85-106]. The mode check, which used to be the one that printed FAIL and carried no exit, now exits 1 before the store is touched [scripts/github-app-refresh.sh:182-184] (§3 T4) |
| `"$PY" "$HERE/github-app-token.py" token --env-file F --if-older N --out P [--api-base U]` [scripts/github-app-refresh.sh:139] | sibling minter | Argument names exactly as spelled [scripts/github-app-token.py:744-751]; exit 0 on mint **or** on skip, 1 on a named refusal, 2 on usage [scripts/github-app-token.py:32]; the file appears at mode 600 written atomically by `write_private` [scripts/github-app-token.py:663-680]; and the credential is validated *before* the `--if-older` skip, so a young file cannot hide a broken key [scripts/github-app-token.py:599-608] | The caller does **not** read a status or a sentence: `file_state` (mtime + sha256) is read before and after the mint [scripts/github-app-refresh.sh:146-176], and `GITHUB APP TOKEN: SKIP` is captured only as `MINT_SKIPPED` [scripts/github-app-refresh.sh:141] so the two can be *compared* — a disagreement is named, not decided by either side's prose [scripts/github-app-refresh.sh:166-170]. Measured both directions: a renamed banner over a file that was not written yields the `(no-op)` row plus `minter reported a mint, but ... was not rewritten` (§3 T21b); a `SKIP` banner over a file that *was* written yields `minter reported a skip, but ... was rewritten` and then the refresh row (§3 T21c) |
| `$out` capture and re-print [scripts/github-app-refresh.sh:139-143] | sibling minter | The minter promises never to print the token, the JWT or the key [scripts/github-app-token.py:29-30]; this script re-prints the whole capture with a two-space indent [scripts/github-app-refresh.sh:142] | If the minter ever printed the token, this line would put it on the timer's stdout and into the journal, indented and unredacted — measured clean in §3 T22 |
| `stat -c %Y` + `sha256sum` (the `file_state` pair) [scripts/github-app-refresh.sh:151-155] | coreutils | The file's mtime is the token's birthday, because the minter writes it the moment the token is created [scripts/github-app-refresh.sh:124-125] | Any write path that rewrites the file without re-minting (a `touch`, a restore, a copy) resets the apparent age and pauses refreshing indefinitely — measured in §3 T10a/T10b. A `stat` that fails returns `-` and makes the pair unequal, which reads as "it changed" — the one place where the two reads can disagree in the optimistic direction |

### 2c. Service contracts (both sides must be named)

| Peer | Direction | Transport | Payload | Other side (file:function) |
|---|---|---|---|---|
| GitHub API | control host → api.github.com | HTTPS inside the minter, never in this file | App JWT → installation token + `expires_at`; the token goes straight to the file, never to stdout [scripts/github-app-token.py:663-680] | `mint()` and `cmd_out()` in the minter [scripts/github-app-token.py:364-647]; this side is only the argv at [scripts/github-app-refresh.sh:139] |
| `bunker` client (node mode) | control host → daemon → node | two CLI verbs, `cp` then `exec -- bash -lc '<script>'` [scripts/github-app-refresh.sh:211-222] | a 0600 temp file, then a fixed remote script that installs it and prints one line | **Not in this tree** (external CLI + daemon). Caller side: `scripts/github-app-refresh.sh`. The same node layout is also produced by the provisioner [scripts/bunker-provision.sh:568-587], and the node-side reader is the provisioner's own presence check `[ -s "$HOME/.node/auth/github.token" ]` [scripts/bunker-provision.sh:354] |
| git credential store | script → `~/.git-credentials` | plain file rewrite, then `chmod 600` [scripts/github-app-refresh.sh:188-193] | one line, `https://x-access-token:***@github.com` (the format string is literal at [scripts/github-app-refresh.sh:190]; the value is read from the token file, never echoed) | node's `git` (external). On the **control host** the same file is rewritten **only if it already exists**, and only after the mode check passed [scripts/github-app-refresh.sh:188-193] — the asymmetry with the node path is deliberate and stated at [scripts/github-app-refresh.sh:186-187] |
| The timer that invokes all of this | operator → this script | user systemd unit (or cron) | `--node A --server H --min-age 2400 [--quiet]`, or `--local` [scripts/github-app-refresh.sh:5-8] | `install_timer` writes the pair and prints the enable command [scripts/github-app-refresh.sh:67-99]; the setup check reads the same paths back and grades target + cadence [scripts/github-app-setup.sh:204-235]. **No unit is tracked in git**, so a fresh clone still has none |

## 3. Verification

Every row below was executed on 2026-12-10 from a scratch `HOME` (`~/.hermes/cache/scratch/md32/probe/home`) with `env -i`, a copied tree, and a **stub minter** in place of the real one — except the T4r red control (the pre-fix `dad2749` blob, same probe, same fixtures) and the R rows, which run the real minter: R1/R2 against an env file naming a nonexistent key, R2b against a locally generated 2048-bit key. In R1/R2 the key check is reached before any network call; in R2b the mtime skip is reached before any mint. No GitHub App was contacted, no JWT was signed, no live token was produced, and no node was touched. The probe root is elided to `...` in the quoted transcripts; `run.log` keeps the real paths.

| # | Check | Command | Expected | Last run | Result |
|---|---|---|---|---|---|
| 1 | Syntax and shellcheck | `shellcheck -S style scripts/github-app-refresh.sh` [scripts/github-app-refresh.sh:26] | no error-level finding | 2026-12-10 | **PASS with 4 informational/warning findings** (no error): SC1091 on the `lib.sh` source [scripts/github-app-refresh.sh:26], SC2015 on the unit write [scripts/github-app-refresh.sh:96], SC2034 `MINT_ROWS appears unused` [scripts/github-app-refresh.sh:140], SC2016 on the single-quoted remote script [scripts/github-app-refresh.sh:212]; rc 1 |
| 2 | Absent env file | `bash refresh --local --env-file <absent>` [scripts/github-app-refresh.sh:111] | FAIL `env_file`, exit 1, nothing written | 2026-12-10 | **PASS** (T1) |
| 3 | Fresh local mint | `MOCK=ok bash refresh --local` [scripts/github-app-refresh.sh:158-196] | token file mode 600, credential store rewritten to one line at mode 600, exit 0 | 2026-12-10 | **PASS** (T2): token `600`, `.git-credentials` `600`, `wc -l` = 1, the pre-run store line is gone |
| 4 | Young-token no-op | `MOCK=skip bash refresh --local` [scripts/github-app-refresh.sh:171-176] | `(no-op)` row, exit 0, mtime unchanged | 2026-12-10 | **PASS** (T3): `was not rewritten (mtime and content unchanged)`, mtime identical |
| 5 | **Mode violation stops the write** | `MOCK=mode644 bash refresh --local --token-file <new>` [scripts/github-app-refresh.sh:180-185] | FAIL `mode` **and** no credential-store rewrite | 2026-12-10 | **PASS — FIXED at `83cf8cc`**: `FAIL mode` + `refusing to rewrite ...`, **exit 1**, store keeps its pre-run line (`grep -c OLDCREDS` = 1, rejected-token sentinel hits = 0), store mtime unchanged (T4) |
| 6 | Red control for row 5 | the same probe against the pre-fix copy (`git show dad2749:scripts/github-app-refresh.sh`) | the old behaviour must reproduce, or row 5 grades nothing | 2026-12-10 | **DEFECT REPRODUCED at `dad2749`**: `FAIL mode`, then `refreshed .../.git-credentials` and `PASS refresh`, **exit 0**; store now holds the token the row rejected (`grep -c OLDCREDS` = 0, sentinel hits = 1) (T4r) |
| 7 | Mint failure keeps the old token | `MOCK=fail bash refresh --local` with an existing token file [scripts/github-app-refresh.sh:162] | FAIL `refresh`, exit 1, old bytes and mtime untouched | 2026-12-10 | **PASS** (T5): token sha256 `1d5c57c2…` and mtime identical |
| 8 | Real minter, key absent | `python3 scripts/github-app-token.py token --env-file <fake> --if-older 2400 --out <t>` [scripts/github-app-token.py:328-343] | FAIL `private_key_file`, `nothing written`, exit 1, file absent | 2026-12-10 | **PASS** (R1) |
| 9 | Real minter, young file, key absent | same, token file written 0 s ago [scripts/github-app-token.py:599-608] | the credential is checked **before** the skip, so a young file cannot mask a broken key | 2026-12-10 | **PASS — the order CF-562 fixed**: `FAIL private_key_file`, exit 1, young file not rewritten (R2). Before CF-562 this case answered `SKIP` and exit 0 |
| 10 | Real minter, young file, key valid | same, with a locally generated 2048-bit key at mode 600 [scripts/github-app-token.py:610-618] | `SKIP`, exit 0, **no mint, no network** | 2026-12-10 | **PASS** (R2b): `SKIP token — ... is 0s old (< 2400s)`, file untouched |
| 11 | Aged token file, mint attempted | `touch -d '2 hours ago'` then `MOCK=fail bash refresh --local` [scripts/github-app-token.py:610-618] | age ≥ `--if-older`, so the skip must not fire and the mint path must run | 2026-12-10 | **PASS (the skip correctly does not fire)**: `FAIL private_key_file` relayed, `FAIL refresh`, exit 1, token unchanged (T10c) |
| 12 | `--min-age` not numeric | `bash refresh --min-age abc` [scripts/github-app-refresh.sh:62] | message, exit 2 | 2026-12-10 | **PASS** (T6) |
| 13 | `--node` without `--server` | `bash refresh --node cf-node` with a readable env file [scripts/github-app-refresh.sh:117-119] | FAIL `server`, exit 2 | 2026-12-10 | **PASS** (T7). With the env file *absent* the env-file row fires first, exit 1 — the checks are ordered [scripts/github-app-refresh.sh:111] |
| 14 | Local dry run | `bash refresh --local --dry-run` [scripts/github-app-refresh.sh:160] | `dry run` note, exit 0, no file | 2026-12-10 | **PASS** (T8) |
| 15 | No credential store present | `bash refresh --local` in a `HOME` without `~/.git-credentials` [scripts/github-app-refresh.sh:188] | no new store created | 2026-12-10 | **PASS** (T9) |
| 16 | Clock skew, mtime +1 h | `touch -d '+1 hour'` then a skip run [scripts/github-app-refresh.sh:126-130] | reports the clamp | 2026-12-10 | **PASS (direction is the bad one)**: `~3600s left` for a file GitHub considers long dead (T10a) |
| 17 | Clock skew, mtime −600 s | `touch -d '10 minutes ago'` [scripts/github-app-refresh.sh:128-129] | `3600-age` exactly | 2026-12-10 | **PASS**: `is 600s old`, `~3000s left` (T10b) |
| 18 | Node mode, no bunker | `env -i PATH=/usr/bin:/bin bash refresh --node cf-node --server b-01` [scripts/github-app-refresh.sh:201-202] | FAIL `bunker_cli`, exit 1 | 2026-12-10 | **PASS** (T18) |
| 19 | Node mode, unknown agent | stub `bunker info` → rc 1 [scripts/github-app-refresh.sh:203-205] | FAIL `agent`, exit 1, no mint | 2026-12-10 | **PASS** (T12) |
| 20 | Node mode, `cp` fails | stub `bunker cp` → rc 1 [scripts/github-app-refresh.sh:211-227] | FAIL `refresh ... keeps its remaining life`, exit 1, temp removed | 2026-12-10 | **PASS** (T13) |
| 21 | Node mode, remote `exec` fails | stub `bunker exec` → rc 1 [scripts/github-app-refresh.sh:212-226] | same FAIL row, exit 1, temp removed | 2026-12-10 | **PASS** (T14) |
| 22 | Node mode, happy path | stubs return rc 0 [scripts/github-app-refresh.sh:211-223] | PASS `refresh`, exit 0, `token mode 600` relayed | 2026-12-10 | **PASS** (T15) |
| 23 | Node dry run is not inert | `--node cf-node --server b-01 --dry-run` with `bunker info` failing [scripts/github-app-refresh.sh:203-208] | the dry-run note should survive a probe failure | 2026-12-10 | **DEFECT CONFIRMED (open)**: exits 1 at `FAIL agent` **before** reaching the dry-run note (T21) |
| 24 | No token on any stream | per-write-unique sentinel in the stub token file; both arms' stdout+stderr grepped [scripts/github-app-refresh.sh:142] | zero hits | 2026-12-10 | **PASS**: 0 hits in the local arm, 0 in the node arm, 1 in the token file, which is the destination (T22) |
| 25 | Temp-file hygiene | `ls -A $TMPDIR` after every node-mode run [scripts/github-app-refresh.sh:207] [scripts/github-app-refresh.sh:228] | empty | 2026-12-10 | **PASS**: empty after success and after both failure arms (T23) |
| 26 | `--local` beats `--node` | `bash refresh --local --node cf-node --server b-01` [scripts/github-app-refresh.sh:158] | local arm runs, no bunker call | 2026-12-10 | **PASS** (T17) |
| 27 | Env-declared `GITHUB_APP_TOKEN_FILE` is ignored | env file naming another path, run without `--token-file` [scripts/github-app-refresh.sh:112] | the default path is written, the env-declared one is not | 2026-12-10 | **PASS** (T19) |
| 28 | Skip banner renamed | stub prints `NOTHING-TO-DO` and writes nothing [scripts/github-app-refresh.sh:166-175] | the file decides, not the sentence: `(no-op)` + a named disagreement | 2026-12-10 | **PASS**: `minter reported a mint, but ... was not rewritten`, then the `(no-op)` row, exit 0, mtime unchanged (T21b) |
| 29 | Reverse disagreement | stub prints `SKIP` **after** rewriting the file [scripts/github-app-refresh.sh:166-170] | a skip banner over a real write must be named, not believed | 2026-12-10 | **PASS**: `minter reported a skip, but ... was rewritten`, store then rewritten, exit 0 (T21c) |
| 30 | `--install-timer` dry run | `--install-timer --node cf-node --server b-01 --dry-run` [scripts/github-app-refresh.sh:77-83] | both unit bodies printed, nothing written | 2026-12-10 | **PASS** (T24a): no unit directory created |
| 31 | `--install-timer` on an unarmable host | `CF_SYSTEMCTL=/nonexistent` [scripts/github-app-refresh.sh:88] | refuse **before** writing | 2026-12-10 | **PASS** (T24b): `FAIL install_timer — /nonexistent is unavailable; nothing written, timer is unarmed`, exit 1, no unit dir |
| 32 | `--install-timer` bad interval | `--interval 20fortnights` [scripts/github-app-refresh.sh:106] | FAIL, exit 2 | 2026-12-10 | **PASS** (T24): `invalid interval 20fortnights` |
| 33 | `--install-timer` happy path | `CF_SYSTEMCTL=/bin/true` [scripts/github-app-refresh.sh:91-99] | two units at 644, enable line printed, second run a no-op | 2026-12-10 | **PASS** (T24c): `.service` + `.timer` written at `644 644`, `systemctl --user enable --now ...` printed, re-run prints `... unchanged` |
| 34 | `--install-timer` with the real systemctl, headless | no override, no user session [scripts/github-app-refresh.sh:92-97] | the reload failure is named | 2026-12-10 | **KNOWN-OPEN**: `FAIL install_timer — systemctl --user daemon-reload failed; timer is unarmed`, exit 1. This run took the already-written branch [scripts/github-app-refresh.sh:91-92], so the outcome is "units on disk, timer unarmed"; the fresh-write-then-fail order is read-from-code [scripts/github-app-refresh.sh:96-97], not measured here |

```
$ shellcheck -S style scripts/github-app-refresh.sh
In scripts/github-app-refresh.sh line 26:
. "$HERE/lib.sh"
  ^------------^ SC1091 (info): Not following: ./lib.sh was not specified as input (see shellcheck -x).
In scripts/github-app-refresh.sh line 96:
  ... && chmod 644 "$service" "$timer" || { bad "install_timer" "cannot write units in $unit_dir"; return 1; }
                                          ^-- SC2015 (info): Note that A && B || C is not if-then-else. C may run when A is true.
In scripts/github-app-refresh.sh line 140:
  MINT_ROWS="$out"
  ^-------^ SC2034 (warning): MINT_ROWS appears unused. Verify use (or export if used externally).
In scripts/github-app-refresh.sh line 212:
   "$b" exec --server "$SERVER" "$NODE" -- bash -lc '
                                                    ^-- SC2016 (info): Expressions don't expand in single quotes, use double quotes for that.
shellcheck rc=1

$ MOCK=ok bash refresh --local                                        # T2, fresh mint
github-app-refresh — local: .../home/.config/code-factory/github.token (min-age 2400s)
    PASS  token — written to .../.config/code-factory/github.token, mode 600, expires 2026-12-10T18:00:00Z
  GITHUB APP TOKEN: PASS — minted a 3600s token (value never printed)
  ..    refreshed .../home/.git-credentials (mode 600)
  PASS  refresh — .../home/.config/code-factory/github.token refreshed, ~3600s of life left (a fresh token is valid 3600s)
exit=0
token mode: 600  creds mode: 600  creds lines: 1  creds holds OLDCREDS: 0

$ MOCK=skip bash refresh --local                                      # T3, young token
    SKIP  token — .../.config/code-factory/github.token is 0s old (< 2400s), still valid
  GITHUB APP TOKEN: SKIP — nothing to do
  PASS  refresh — (no-op) .../home/.config/code-factory/github.token was not rewritten (mtime and content unchanged), ~3600s left; nothing rewritten
exit=0   token mtime unchanged by skip: yes

$ MOCK=mode644 bash refresh --local --token-file .../m644.token        # T4, FIXED
    PASS  token — written to .../m644.token, mode 644, expires 2026-12-10T18:00:00Z
  GITHUB APP TOKEN: PASS — minted a 3600s token (value never printed)
  FAIL  mode — .../m644.token is mode 644, expected 600
  ..    refusing to rewrite .../.git-credentials with a token whose file is not private
exit=1
m644 mode: 644   creds still the pre-run line: grep -c OLDCREDS = 1
creds mtime untouched   T4 store holds the rejected token: grep -c sentinel = 0

$ MOCK=mode644 bash pre/github-app-refresh.sh --local --token-file .../m644.token   # T4r, pre-fix dad2749
  FAIL  mode — .../m644.token is mode 644, expected 600
  ..    refreshed .../home/.git-credentials (mode 600)
  PASS  refresh — .../m644.token refreshed, ~3600s of life left (a fresh token is valid 3600s)
exit=0
creds still the pre-run line: grep -c OLDCREDS = 0
T4-red store holds the rejected token: grep -c sentinel = 1

$ MOCK=fail bash refresh --local                                      # T5, mint failure
    FAIL  private_key_file — /nonexistent/github-app.private-key.pem does not exist — move the downloaded .pem there

  GITHUB APP TOKEN: FAIL (1) — nothing written
  FAIL  refresh — could not mint into .../.config/code-factory/github.token — the existing token keeps its remaining life
exit=1   token bytes unchanged   token mtime unchanged

$ python3 scripts/github-app-token.py token --env-file <fake> --if-older 2400 --out <t>   # R1
  FAIL  private_key_file — .../absent.pem does not exist — move the downloaded .pem there

GITHUB APP TOKEN: FAIL (1) — nothing written
exit=1   no token written

$ python3 ... token --if-older 2400 --out <young token>                # R2, key absent
  FAIL  private_key_file — .../absent.pem does not exist — move the downloaded .pem there
GITHUB APP TOKEN: FAIL (1) — nothing written
exit=1   young file not rewritten
$ python3 ... token --if-older 2400 --out <young token>                # R2b, key VALID
  SKIP  token — .../r2.token is 0s old (< 2400s), still valid
GITHUB APP TOKEN: SKIP — nothing to do
exit=0   young file still not rewritten

$ touch -d '+1 hour' token; MOCK=skip bash refresh --local             # T10a
    SKIP  token — .../.config/code-factory/github.token is 0s old (< 2400s), still valid
  PASS  refresh — (no-op) .../home/.config/code-factory/github.token was not rewritten (mtime and content unchanged), ~3600s left; nothing rewritten
$ touch -d '10 minutes ago' token; MOCK=skip bash refresh --local      # T10b
    SKIP  token — .../.config/code-factory/github.token is 600s old (< 2400s), still valid
  PASS  refresh — (no-op) .../home/.config/code-factory/github.token was not rewritten (mtime and content unchanged), ~3000s left; nothing rewritten
$ touch -d '2 hours ago' token; MOCK=fail bash refresh --local         # T10c
  FAIL  private_key_file — /nonexistent/github-app.private-key.pem does not exist — move the downloaded .pem there
  FAIL  refresh — could not mint into .../.config/code-factory/github.token — the existing token keeps its remaining life
exit=1

$ MOCK=banner bash refresh --local                                    # T21b, renamed banner, no write
  GITHUB APP TOKEN: NOTHING-TO-DO — the file is young, no write
  ..    minter reported a mint, but .../home/.config/code-factory/github.token was not rewritten
  PASS  refresh — (no-op) .../home/.config/code-factory/github.token was not rewritten (mtime and content unchanged), ~3000s left; nothing rewritten
exit=0   mtime unchanged

$ MOCK=skipwrite bash refresh --local                                 # T21c, SKIP banner over a real write
    SKIP  token — .../.config/code-factory/github.token is 0s old (< 2400s), still valid
  GITHUB APP TOKEN: SKIP — nothing to do
  ..    minter reported a skip, but .../home/.config/code-factory/github.token was rewritten
  ..    refreshed .../home/.git-credentials (mode 600)
  PASS  refresh — .../home/.config/code-factory/github.token refreshed, ~3600s of life left (a fresh token is valid 3600s)
exit=0

$ MOCK=ok bash refresh --node cf-node --server b-01                    # T15, stubbed client
github-app-refresh — node: cf-node on b-01 (min-age 2400s)
    PASS  token — written to .../tmp/tmp.5s1IKnwYt5, mode 600, expires 2026-12-10T18:00:00Z
  GITHUB APP TOKEN: PASS — minted a 3600s token (value never printed)
  ..    token mode 600
  PASS  refresh — cf-node:~/.hermes/cache/scratch/md32/probe/home/.node/auth/github.token replaced (mode 600), git credential store repointed
exit=0   temp leftovers in TMPDIR: (none)

$ MOCK_BUNKER=execfail MOCK=ok bash refresh --node cf-node --server b-01   # T14
  ..    stub: remote command failed
  FAIL  refresh — could not install the token into cf-node — its current token keeps its remaining life
exit=1   temp leftovers in TMPDIR: (none)

$ MOCK_BUNKER=noinfo bash refresh --node cf-node --server b-01 --dry-run   # T12 / T21
  FAIL  agent — cf-node not found on b-01 (bunker info failed)
exit=1

$ bash refresh --local --min-age abc                                   # T6
--min-age must be a number of seconds
exit=2

$ bash refresh --node cf-node                                          # T7
  FAIL  server — --node needs --server (which bunker host the agent lives on)
exit=2

$ CF_SYSTEMCTL=/nonexistent bash refresh --install-timer --node cf-node --server b-01   # T24b
  FAIL  install_timer — /nonexistent is unavailable; nothing written, timer is unarmed
exit=1

$ bash refresh --install-timer --node cf-node --server b-01 --interval 20fortnights     # T24
  FAIL  install_timer — invalid interval 20fortnights
exit=2

$ CF_SYSTEMCTL=/bin/true bash refresh --install-timer --node cf-node --server b-01       # T24c
  PASS  install_timer — .../systemd/user/cf-github-app-refresh-cf-node.service and .../systemd/user/cf-github-app-refresh-cf-node.timer written
systemctl --user enable --now cf-github-app-refresh-cf-node.timer
exit=0   unit modes: 644 644
re-run: github-app-refresh — .../cf-github-app-refresh-cf-node.service and .../cf-github-app-refresh-cf-node.timer unchanged

$ bash refresh --install-timer --node cf-node --server b-01          # this host, real systemctl, headless
  FAIL  install_timer — systemctl --user daemon-reload failed; timer is unarmed
exit=1   unit dir after that run: cf-github-app-refresh-cf-node.service cf-github-app-refresh-cf-node.timer
```

## 4. Metrics emitted

**NONE — and the reason is structural, not an omission.** The file has one output path: the printers from `lib.sh` write to stdout [scripts/lib.sh:5-9]. There is no counter, no `--json`, no status file, no socket, no timer-heartbeat write, and no `curl` (`grep -c curl scripts/github-app-refresh.sh` = 0). The only numbers on stdout are derived ones — `~${left}s of life left` [scripts/github-app-refresh.sh:174] [scripts/github-app-refresh.sh:195], the remote `token mode %s` [scripts/github-app-refresh.sh:221], and the `OnUnitActiveSec` cadence echoed in the timer body [scripts/github-app-refresh.sh:76] — and none is a metric: `left` is `3600 - mtime_age` computed at print time [scripts/github-app-refresh.sh:126-130], the mode line is a one-shot readback, and the cadence is a constant from `--interval`. The machine-readable surface is therefore just the process exit code, `0` / `1` / `2` [scripts/github-app-refresh.sh:111-119] — and since the CF-320 fix that surface agrees with the printed rows: §3 row 5 is the case that used to disagree (`FAIL mode` with `0`) and now returns `1` before the store is written [scripts/github-app-refresh.sh:180-185]. An operator asking "is refreshing healthy across the fleet?" has nothing to aggregate — only journal lines per host.

## 5. Log lines it can generate

Level is the row the line arrives as; `say` lines carry no prefix, `ok` prints `  PASS  <key> — <text>`, `bad` prints `  FAIL  <key> — <text>`, `note` prints `  ..    <text>` [scripts/lib.sh:5-9]. Lines the minter prints are relayed locally with a two-space indent [scripts/github-app-refresh.sh:142] and remotely with `  ..    ` [scripts/github-app-refresh.sh:222].

| Level | Line (verbatim) | Emitted when | Kind |
|---|---|---|---|
| say | `github-app-refresh — local: %s (min-age %ss)` [scripts/github-app-refresh.sh:159] | local arm starts; suppressed by `--quiet` [scripts/github-app-refresh.sh:65] | descriptive |
| say | `github-app-refresh — node: %s on %s (min-age %ss)` [scripts/github-app-refresh.sh:200] | node arm starts; suppressed by `--quiet` | descriptive |
| PASS | `  PASS  refresh — %s refreshed, ~%ss of life left (a fresh token is valid 3600s)` [scripts/github-app-refresh.sh:195] | the before/after read pair differs and the mode check passed | **evidentiary for the write**: reachable only when `file_state` changed [scripts/github-app-refresh.sh:163-176]; the one way to see it over an unchanged file is a stat failure, which T21b's note names instead |
| PASS | `  PASS  refresh — (no-op) %s was not rewritten (mtime and content unchanged), ~%ss left; nothing rewritten` [scripts/github-app-refresh.sh:174] | before and after are identical | **evidentiary**: it says what was measured, not what the minter claimed — measured with an unchanged mtime under a renamed banner (§3 T3, T21b) |
| PASS | `  PASS  refresh — %s:%s replaced (mode 600), git credential store repointed` [scripts/github-app-refresh.sh:223] | `bunker cp` **and** the remote script both returned 0 | descriptive of intent: the `(mode 600)` is a hard-coded string, not a readback; the readback is the separate `token mode` line |
| PASS | `  PASS  install_timer — %s and %s written` [scripts/github-app-refresh.sh:98] | both unit files were written and `daemon-reload` returned 0 | descriptive; the enable step is printed as advice, not performed [scripts/github-app-refresh.sh:99] |
| say | `github-app-refresh — %s and %s unchanged` [scripts/github-app-refresh.sh:93] | a re-run finds both units byte-identical | evidentiary (measured T24c) |
| say | `systemctl --user enable --now %s` [scripts/github-app-refresh.sh:99] | `--install-timer` wrote something new | descriptive: an instruction, not an action |
| FAIL | `  FAIL  env_file — %s absent — run scripts/github-app-setup.sh --apply once` [scripts/github-app-refresh.sh:111] | env file missing | evidentiary |
| FAIL | `  FAIL  python3 — python3 is required to sign the App JWT` [scripts/github-app-refresh.sh:114] | no `python3` on `PATH` | evidentiary |
| FAIL | `  FAIL  minter — %s is missing` [scripts/github-app-refresh.sh:115] | `github-app-token.py` unreadable beside this script | evidentiary |
| FAIL | `  FAIL  server — --node needs --server (which bunker host the agent lives on)` [scripts/github-app-refresh.sh:118] | `--node` given alone; exit 2 | evidentiary |
| FAIL | `  FAIL  refresh — could not mint into %s — the existing token keeps its remaining life` [scripts/github-app-refresh.sh:162] | local mint returned nonzero | **evidentiary**: the old file's bytes and mtime were measured unchanged (§3 T5) |
| FAIL | `  FAIL  token_file — %s is still absent after a mint that reported success` [scripts/github-app-refresh.sh:172] | both reads are `- -` (the file never appeared) | evidentiary: the absence is the finding, not the minter's sentence |
| FAIL | `  FAIL  mode — %s is mode %s, expected 600` [scripts/github-app-refresh.sh:182] | the written token is not 0600 | **evidentiary, and now fatal**: the run stops and the store is not rewritten [scripts/github-app-refresh.sh:183-184] (§3 T4) |
| FAIL | `  FAIL  bunker_cli — the bunker client is not on PATH` [scripts/github-app-refresh.sh:202] | node mode, no `bunker` | evidentiary |
| FAIL | `  FAIL  agent — %s not found on %s (bunker info failed)` [scripts/github-app-refresh.sh:204] | node mode, `bunker info` nonzero | evidentiary |
| FAIL | `  FAIL  refresh — could not mint — the node keeps its current token` [scripts/github-app-refresh.sh:209] | node mode, mint failed before upload | evidentiary |
| FAIL | `  FAIL  refresh — could not install the token into %s — its current token keeps its remaining life` [scripts/github-app-refresh.sh:225] | `cp` or the remote script failed; exit 1 | evidentiary |
| FAIL | `  FAIL  install_timer — %s is unavailable; nothing written, timer is unarmed` [scripts/github-app-refresh.sh:88] | `--install-timer`, `command -v` cannot resolve `$CF_SYSTEMCTL` | evidentiary: refuses before writing (§3 T24b) |
| FAIL | `  FAIL  install_timer — %s --user daemon-reload failed; timer is unarmed` [scripts/github-app-refresh.sh:92] [scripts/github-app-refresh.sh:97] | the reload failed (no user manager, as on a headless box) | **evidentiary with a caveat**: the units may already be on disk (§3 row 34) |
| FAIL | `  FAIL  install_timer — %s not found on %s (bunker info failed)` [scripts/github-app-refresh.sh:89] | agent unreachable before any write | evidentiary |
| FAIL | `  FAIL  install_timer — --install-timer requires --node and --server together` [scripts/github-app-refresh.sh:103] | one of the two missing; exit 2 | evidentiary |
| FAIL | `  FAIL  install_timer — invalid interval %s` [scripts/github-app-refresh.sh:106] | `--interval` outside `N(s|sec|min|h)`; exit 2 | evidentiary |
| FAIL | `  FAIL  install_timer — cannot write units in %s` [scripts/github-app-refresh.sh:96] | the `printf`/`chmod` chain failed | evidentiary |
| note | `  ..    dry run: no mint, no write` [scripts/github-app-refresh.sh:160] | `--local --dry-run` | descriptive |
| note | `  ..    dry run: would mint and install into %s:%s/.node/auth/github.token` [scripts/github-app-refresh.sh:208] | `--node … --dry-run` **after** the `bunker info` probe passed | descriptive; also the line that proves the dry run is not inert (§3 T23) |
| note | `  ..    minter reported a mint, but %s was not rewritten` [scripts/github-app-refresh.sh:167] | the banner said mint and the file did not change | **evidentiary — the disagreement is named instead of hidden** (§3 T21b) |
| note | `  ..    minter reported a skip, but %s was rewritten` [scripts/github-app-refresh.sh:169] | the banner said skip and the file did change | **evidentiary** (§3 T21c) |
| note | `  ..    refusing to rewrite %s with a token whose file is not private` [scripts/github-app-refresh.sh:183] | the mode row fired | **evidentiary**: names the write that will not happen (§3 T4) |
| note | `  ..    refreshed %s (mode 600)` [scripts/github-app-refresh.sh:192] | a pre-existing `~/.git-credentials` was rewritten | evidentiary |
| note | `  ..    token mode %s` [scripts/github-app-refresh.sh:221] | the node-side script ran `chmod 600` and then measured the file | **evidentiary for the node install**, and the only line that does so |
| say | `--min-age must be a number of seconds` [scripts/github-app-refresh.sh:62] | non-numeric `--min-age`; exit 2, no FAIL row | evidentiary |
| say | `unknown argument: %s` [scripts/github-app-refresh.sh:59] | unrecognised argv; usage follows, exit 2 | evidentiary |
| relay | `  SKIP  token — %s is %ds old (< %ds), still valid` [scripts/github-app-token.py:613-616] | the minter decided the file is younger than `--if-older` — **after** validating the key [scripts/github-app-token.py:599-608] | **informational**: the caller compares it against the file and notes a disagreement [scripts/github-app-refresh.sh:166-170] |
| relay | `  PASS  token — written to %s, mode %s, expires %s` [scripts/github-app-token.py:634-642] | a token was minted and written | evidentiary; the `expires` field is the API's own, and nothing stores it |
| relay | `GITHUB APP TOKEN: SKIP — nothing to do` [scripts/github-app-token.py:617] | the minter skipped | informative only — a re-wording cannot turn a skip into a reported refresh (§3 T21b) |
| relay | `GITHUB APP TOKEN: PASS — minted a %ds token (value never printed)` [scripts/github-app-token.py:643-646] | a token was minted | evidentiary |
| relay | `GITHUB APP TOKEN: FAIL (1) — nothing written` [scripts/github-app-token.py:607] | one of the four FAIL sites in the minter [scripts/github-app-token.py:593] [scripts/github-app-token.py:624] [scripts/github-app-token.py:632]; the refresh turns it into `FAIL refresh` + exit 1 | evidentiary |

## 6. Failure modes

Direction vocabulary: **closed** = refuses, names the cause, exits nonzero and writes nothing; **open** = prints a FAIL or a PASS and still exits 0; **late-open** = the failure is invisible until the credential dies hours later elsewhere.

| Failure | Presents as | Distinguished from | Recovery | Direction |
|---|---|---|---|---|
| Env file absent or unreadable | `FAIL env_file — … absent — run scripts/github-app-setup.sh --apply once`, exit 1, nothing written [scripts/github-app-refresh.sh:111] | an App-level problem: this row appears before any key or network use | `scripts/github-app-setup.sh --apply` once, then re-run the tick | **closed** |
| Private key absent, world-readable, or not RSA | minter's own named rows (`FAIL private_key_file …`) relayed under `FAIL refresh`, exit 1; old token keeps its remaining life [scripts/github-app-refresh.sh:162] [scripts/github-app-token.py:328-361] | a revoked App or a dead network, which reach the same exit code with a different minter row | fix the key path in the env file; nothing to clean up | **closed** |
| App revoked, installation removed, or the API answers 401 | one `FAIL refresh` row and exit 1; the timer retries every 20 minutes forever while the node's token dies at its own hour [scripts/github-app-refresh.sh:162] | nothing inside this script: **every** minter failure collapses into that single row — the differentiating detail exists only in the minter's own stdout line above it | re-install the App, re-run `--local`, then the node tick | **closed, undiagnosed** |
| **Token written at a mode other than 600** | `FAIL mode — … is mode 644, expected 600`, then `refusing to rewrite …` and **exit 1**; the credential store keeps its previous line [scripts/github-app-refresh.sh:181-185] | a mint failure, which fails one step earlier and says `could not mint` | `chmod 600` the file, or fix the writer; the timer now reports the failure instead of a green tick | **closed** (measured §3 T4; red-proved against `dad2749` in T4r) |
| A minter that reports a mint it did not perform | `… minter reported a mint, but … was not rewritten`, then the `(no-op)` row, exit 0 [scripts/github-app-refresh.sh:167] [scripts/github-app-refresh.sh:171-175] | a real refresh, where that note is absent and the PASS row says `refreshed` | nothing to repair — the row already reports the truth; investigate the minter | **closed as a measurement, open as a token problem** (§3 T21b) |
| A minter that reports a skip it did not perform | `… minter reported a skip, but … was rewritten`, then the refresh row [scripts/github-app-refresh.sh:169] | a plain skip: here the note is absent | none — the token is fresh either way, and the note stops the lie from being invisible | **closed as a measurement** (§3 T21c) |
| Clock wrong, running behind (or a restored/touched token file) | the mtime looks younger than the token is; the minter skips while `age < if_older` [scripts/github-app-token.py:610-618], and `life_left` prints `~3600s left` for a future-dated file [scripts/github-app-refresh.sh:126-130]; nothing re-mints | a genuine fresh mint: both print the same row, and only the file's own mtime differs | correct the clock, then `--min-age 1` once to force a mint | **late-open**: the token expires on GitHub's clock, and the first symptom is 401 at the next push |
| Clock wrong, running ahead | every tick sees an over-age file and mints; extra API calls only [scripts/github-app-token.py:610-618] | nothing — this direction is harmless | fix the clock | **closed by accident** |
| Node unreachable, or `bunker cp` / remote script nonzero | `FAIL refresh — could not install the token into <node> — its current token keeps its remaining life`, exit 1, temp file removed [scripts/github-app-refresh.sh:211-227] | a mint failure, which fails *before* any upload and says `could not mint` [scripts/github-app-refresh.sh:209] | re-run the tick; the node keeps working until its current token's hour is out | **closed**, with an hour of grace |
| `--install-timer` on a host with no user systemd session | `FAIL install_timer — systemctl --user daemon-reload failed; timer is unarmed`, exit 1, **with both unit files already on disk** [scripts/github-app-refresh.sh:91-97] | the `CF_SYSTEMCTL`-unavailable case, which refuses before writing anything [scripts/github-app-refresh.sh:88] | run `systemctl --user enable --now cf-github-app-refresh-<node>.timer` once a session exists, or use the cron line the skill doc prints [skills/code-factory-bunker/SKILL.md:186] | **open, loudly**: a half-done state named in the row (§3 row 34) |
| `--install-timer` with no `bunker` client or an unreachable agent | `FAIL install_timer — … not on PATH` / `… not found on … (bunker info failed)`, exit 1, nothing written [scripts/github-app-refresh.sh:85-89] | the systemctl refusal, which happens one step later | fix the client path or the node name | **closed** |
| No refresh timer armed on the host | nothing at all: no row, exit 0, and work stops 3600 s after provisioning with 401s that read as permissions problems | a revoked App, by timing alone (revocation bites at the next tick; this bites exactly one hour after a green provisioning) | run `--install-timer` [scripts/github-app-refresh.sh:67-109]; the setup check warns when neither a unit nor a cron line is found [scripts/github-app-setup.sh:238-241] | **late-open, silent** |
| `--token-file` not passed while the env file names another `GITHUB_APP_TOKEN_FILE` | the default path is written and the env-declared path is not (measured §3 T27); two token files, the refreshed one possibly unused [scripts/github-app-refresh.sh:112] | a skipped refresh: here the mtime moves on the wrong file | pass `--token-file` explicitly, or keep the env file's value equal to the default | **open** (measured) |
| `--node … --dry-run` on a host where the agent is unreachable | exit 1 at `FAIL agent` **before** the dry-run note, so the operator learns nothing about what would have happened [scripts/github-app-refresh.sh:203-208] | a working dry run, which returns 0 and prints the note | run the dry run against a reachable node | **closed but misleading** (measured, §3 T23) |
| Temp file left behind | none observed: every path removes it [scripts/github-app-refresh.sh:226] [scripts/github-app-refresh.sh:228] | — | — | **closed** (measured: `TMPDIR` empty after all node-mode runs) |

Two honesty notes on the table. (1) The `stat` failure arm of `file_state` [scripts/github-app-refresh.sh:151] returns `-` for the mtime, which makes the before/after pair *unequal* and can therefore produce a `refreshed` row over a file it could not read — cosmetic on a host where the token is readable by the timer, but it is the one place the pair can be wrong in the optimistic direction. A negative `~Ns` cannot occur at this copy: the age is clamped at 0 before the subtraction [scripts/github-app-refresh.sh:128]. (2) The **node-side** body — `umask 077`, the 0700 directories, the `chmod 600`, the credential rewrite and `git config --global credential.helper store` [scripts/github-app-refresh.sh:213-220] — was **not executed here**: no node was touched. Its *seam* was measured in both directions (T13/T14 fail, T15 pass), its body is read-from-code, and that is the residual gap in this section.

## 7. Environment and settings it reads

### 7a. Files

| Path | Read / Write | Mode | Where set | Notes |
|---|---|---|---|---|
| `$HERE/lib.sh` | read (sourced) | as shipped | [scripts/github-app-refresh.sh:26] | five printers, `have`, `FAILED` [scripts/lib.sh:5-45] |
| `$HERE/github-app-token.py` | read (executed) | `-r` only | [scripts/github-app-refresh.sh:115] | the only component that talks to GitHub |
| `$GITHUB_APP_ENV_FILE` → `$HOME/.config/code-factory/github-app.env` | read | must exist (`-f`); **this script checks no mode** — the setup script is what requires 600 [scripts/github-app-setup.sh:184-189] | [scripts/github-app-refresh.sh:28] | pointers, no secret [scripts/github-app-token.py:24-27] |
| `$TOKEN_FILE` → `$HOME/.config/code-factory/github.token` | **write** (by the minter) + read for mtime, sha256 and the mode byte | **600**, written atomically and `chmod`ed by `write_private` [scripts/github-app-token.py:663-680]; this script *checks* 600 and **refuses** when it differs [scripts/github-app-refresh.sh:180-185] | [scripts/github-app-refresh.sh:112], overridable with `--token-file` | parent directory is created by the minter if missing [scripts/github-app-token.py:665-667] |
| `$GIT_CREDENTIALS` → `$HOME/.git-credentials` | rewritten **only if it already exists**; read for the token value | temp file created 600 [scripts/github-app-refresh.sh:189], then `mv` + `chmod 600` [scripts/github-app-refresh.sh:191] | [scripts/github-app-refresh.sh:34] [scripts/github-app-refresh.sh:188-193] | one line per refresh; a host that uses no store never gets one created (measured §3 T15) |
| a reserved `mktemp` path under `$TMPDIR` | created, deleted, then rewritten by the minter; deleted again | 600 by `mktemp` and by `chmod` [scripts/github-app-refresh.sh:189] [scripts/github-app-refresh.sh:207] | node mode only | removed on success and on every failure branch [scripts/github-app-refresh.sh:209] [scripts/github-app-refresh.sh:226] [scripts/github-app-refresh.sh:228] |
| `$HOME/.config/systemd/user/cf-github-app-refresh-<node>.service` | **write** (`--install-timer` only) | 644 by `chmod` [scripts/github-app-refresh.sh:96] | [scripts/github-app-refresh.sh:68-76] | `ExecStart` names this script's absolute path with node, server and min-age baked in |
| `$HOME/.config/systemd/user/cf-github-app-refresh-<node>.timer` | **write** (`--install-timer` only) | 644 | [scripts/github-app-refresh.sh:70] [scripts/github-app-refresh.sh:76] | `OnBootSec=5min`, `OnUnitActiveSec=<interval>` (default `20min`) [scripts/github-app-refresh.sh:33] |
| node `$HOME/cf-github.token` → `$HOME/.node/auth/github.token` | write on the node | `umask 077`, then `chmod 600` | remote script [scripts/github-app-refresh.sh:214-217] | read back and printed as `token mode %s` [scripts/github-app-refresh.sh:221] |
| node `$HOME/.node`, `$HOME/.node/auth` | created on the node | 700 | [scripts/github-app-refresh.sh:214] | `|| true` — a failing chmod there does not abort |
| node `$HOME/.git-credentials` | written on the node | 600 | [scripts/github-app-refresh.sh:218-219] | the same format string as the local path |
| node `~/.gitconfig` | written on the node (`git config --global`) | git's own | [scripts/github-app-refresh.sh:220] | points the store helper at the file above |

Nothing else is read or written: the file contains no other redirection, no config parse, and no `.netrc`, `.ssh` or key path of its own — the private key is read only by the minter, from the path the env file names [scripts/github-app-token.py:328-361].

### 7b. Environment variables and flags

| Variable | Default | Effect if unset |
|---|---|---|
| `GITHUB_APP_ENV_FILE` | `$HOME/.config/code-factory/github-app.env` [scripts/github-app-refresh.sh:28] | the default is used; if that is also absent the run refuses with exit 1 [scripts/github-app-refresh.sh:111] |
| `GITHUB_API_BASE` | empty [scripts/github-app-refresh.sh:40] | no `--api-base` is forwarded, so the minter uses github.com [scripts/github-app-refresh.sh:121-122] — the knob for a GitHub Enterprise host |
| `HOME` | required by the shell | both default paths become `/.config/...`; the env-file check fails first and exits 1 [scripts/github-app-refresh.sh:111] |
| `TMPDIR` | system default | `mktemp` chooses where the node-mode upload is staged [scripts/github-app-refresh.sh:207] |
| `PATH` | — | `python3` and `bunker` are resolved through it [scripts/github-app-refresh.sh:113] [scripts/github-app-refresh.sh:201] |
| `CF_SYSTEMCTL` | `systemctl` [scripts/github-app-refresh.sh:39] | the default binary is probed with `command -v`, and a miss is a refused install [scripts/github-app-refresh.sh:88] |
| `GITHUB_APP_TOKEN_FILE` | **not read here** — measured §3 T27: an env-declared token path was ignored and the default was written | the default path always wins unless `--token-file` is passed [scripts/github-app-refresh.sh:112]; note the setup script *does* honour it [scripts/github-app-setup.sh:33] |

| Flag | Default | Meaning | Anchor |
|---|---|---|---|
| `--env-file P` | see above | App env file | [scripts/github-app-refresh.sh:46] |
| `--token-file P` | `$HOME/.config/code-factory/github.token` | local destination | [scripts/github-app-refresh.sh:47] |
| `--node A` / `--server H` | empty | node mode; `--node` alone is exit 2 | [scripts/github-app-refresh.sh:48-49] [scripts/github-app-refresh.sh:117-119] |
| `--min-age N` | `2400` | seconds a token may age before a re-mint; non-numeric is exit 2 | [scripts/github-app-refresh.sh:32] [scripts/github-app-refresh.sh:62] |
| `--interval S` | `20min` | `OnUnitActiveSec` written by `--install-timer`; must match `N(s|sec|min|h)` | [scripts/github-app-refresh.sh:33] [scripts/github-app-refresh.sh:51] [scripts/github-app-refresh.sh:106] |
| `--git-credentials P` | `$HOME/.git-credentials` | the store rewritten when present | [scripts/github-app-refresh.sh:34] [scripts/github-app-refresh.sh:52] |
| `--api-base U` | `$GITHUB_API_BASE` | forwarded to the minter only | [scripts/github-app-refresh.sh:40] [scripts/github-app-refresh.sh:53] [scripts/github-app-refresh.sh:122] |
| `--local` | — | force the local arm; wins over `--node` (measured §3 T26) | [scripts/github-app-refresh.sh:54] [scripts/github-app-refresh.sh:158] |
| `--install-timer` | off | write the user service+timer, never mint; needs `--node` and `--server`, and returns before the env-file check [scripts/github-app-refresh.sh:108] | [scripts/github-app-refresh.sh:55] [scripts/github-app-refresh.sh:102-109] |
| `--dry-run` | off | no mint, no write; **still probes the node first** in node mode | [scripts/github-app-refresh.sh:56] [scripts/github-app-refresh.sh:160] [scripts/github-app-refresh.sh:208] |
| `--quiet` | off | suppress the two `say` banner lines only | [scripts/github-app-refresh.sh:57] [scripts/github-app-refresh.sh:65] |
| `-h` / `--help` | — | prints lines 2-24 of the file itself, minus the `# ` prefix, exit 0 | [scripts/github-app-refresh.sh:42] |
| anything else | — | `unknown argument: …` then usage, exit 2 | [scripts/github-app-refresh.sh:59] |

## 8. Evidence of record

- **Revision under test:** the CF-320 fix blob `0b5d83f2b8439269a6348115e7bd016875f1c215` (`83cf8cc`), 175 lines, sha256 `b1d8f4feab5b4feed5657917c5c773018fa0fbab412a7a82c2965ce4363f1970`. The re-derivation was measured against the HEAD copy in this worktree, sha256 `564276663aedefddf9102c79e0fb95d201b7dbf0b18e80b51ee384282bae7970`, 229 lines, and `git diff --numstat 83cf8cc -- scripts/github-app-refresh.sh` = `54 0` with every hunk at or before fix-blob line 57 — the credential path is byte-identical, offset `+54`. The red control is the pre-fix blob from `dad2749` (`git show dad2749:scripts/github-app-refresh.sh`), sha256 `b4d5d4d4d72c8cca467bbd1e4fa4ad0b102988be6f093a59c3435072a8b3e636`.
- **Method:** the script and `scripts/lib.sh` were copied byte-for-byte into `~/.hermes/cache/scratch/md32/probe/bin/`, with a **stub** `github-app-token.py` (sha256 `46a0891847eefa0d0659e252822416dd79517737cb21da10525ae66472f40bce`) and a **stub** `bunker` (sha256 `59fe4b75930726a2fb1fce6f4d1017884751509e1dac06dc8d6daf831b76e121`) beside it; the pre-fix copy and the same stubs live in `pre/`. Every run used `env -i` with a scratch `HOME` and `TMPDIR` under the probe directory, and `MOCK=` / `MOCK_BUNKER=` select the stub's branch (`ok` / `skip` / `mode644` / `fail` / `banner` / `skipwrite` / `noinfo` / `cpfail` / `execfail`). R1, R2 and R2b are the **only** runs of the real minter: R1/R2 stop at the key check, R2b at the mtime skip — no JWT is signed, no request is made, no token is minted.
- **Probe script and transcripts** (all under `~/.hermes/cache/scratch/md32/probe/`): `run.sh` sha256 `d96cafe22622c760e71c8e081520b3fd9bea56101e3c87ca53078ea70854a4b9` → `run.log` sha256 `01d12de8895461bf2c6bedfbfccf19ee6a7df13266cbbf4fc4159bf6bcdaec31` (every T and R row above, plus the red control), `t22-local.out` sha256 `750493e52fbe5e3c7b66aee22182d14179dd4b7ae1d15c0f11deb993eff3a176` and `t22-node.out` sha256 `b615d101a4a901d91ab1c18ff54be87a098b6c2f9754526e15d492747662d8ef` (the sentinel census). The transcripts quoted in §3 are literal `run.log` lines with the probe root elided to `...`.
- **Environment measured on:** bash 5.3.9, Python 3.14.9, `stat` from uutils coreutils 0.10.0, `shellcheck` 0.11.0, OpenSSL 3.5.5 (used only to generate the R2b throwaway key).
- **What was deliberately NOT touched:** no GitHub App, no network call, no live installation token (the only token-shaped bytes anywhere were the stub's per-write sentinel `«redacted:ghs_stub»-<pid>-<ms>`, which the census found **zero** times on either arm's stdout+stderr and once inside the token file the stub wrote), no bunker node, no real systemd unit (the T24 rows ran under a scratch `HOME` with a `/bin/true` or nonexistent `CF_SYSTEMCTL`), and no file on this host outside the probe directory. The repository worktree was not modified except for this document.
- **Board / fact ledger:** the environment facts this module leans on are `FACT-01` (the foreman runs on the node), `FACT-02` (one bunker serves one project's every lane) and `FACT-05` (credentials travel as file paths at mode 600, never as argv) [docs/handbook/appendices/units/_facts.md:21] [docs/handbook/appendices/units/_facts.md:22] [docs/handbook/appendices/units/_facts.md:25].
- **Coverage boundary:** local mode is verified end-to-end with the stub, including both directions of the mode row (T4/T4r) and both directions of the banner disagreement (T21b/T21c); the node-mode *seam* is verified in both directions (T13/T14/T15), but the node-side script body [scripts/github-app-refresh.sh:213-220] was not executed on a real node — it is read-from-code, and the `(mode 600)` in the outer PASS row is a hard-coded string, whereas the trustworthy readback is the relayed `token mode %s` line [scripts/github-app-refresh.sh:221]. The `--install-timer` rows were measured against a stub `systemctl`, so "the timer fires under a real user manager" is **not** claimed anywhere above.
