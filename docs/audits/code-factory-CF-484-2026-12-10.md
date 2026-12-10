# CF-484 — README Quick start step 2 promised a pass its own remedy contradicts

Measured 2026-12-10 in this lane's isolated worktree (`cf-lane/code-factory-readme`) at commit
`1dcb4923`, on the control host the code-factory lane runs on. Everything below is a transcript of
two commands that were run in that worktree, plus the row of the check they exercise. Paths under
the operator's home are rewritten as `~`; the check's own messages are otherwise quoted verbatim.

## 1. The claim that was wrong

README step 2 said, of the interpreter remedy:

> ... the same check with an explicit interpreter passes:
> `HERMES_PYTHON_BIN=python3.12 ./scripts/project-node.sh --check --project myproject`

Measured, both halves are only half true: the remedy does flip the `python` row, and the check does
**not** pass — it exits non-zero and prints two more FAIL rows than the default arm, because an
in-range interpreter lets the adapter reach the `binary` / `version` / `port` gates that a host with
an out-of-range `python3` never reaches.

## 2. Arm A — the documented step 2

```
$ bash ./scripts/project-node.sh --check --project myproject
exit code 1
HERMES: FAIL (1)
NODE: FAIL (7)
```

FAIL rows, in output order:

```
  FAIL  footprint:room — 318450.0 MiB required (316402.0 MiB + 2048 MiB working room) > 214827.1 MiB free — short 103622.9 MiB
  FAIL  footprint:floor — 316402.0 MiB exceeds the 5 GiB floor (6179.7 %) from role-default
  FAIL  crier_url — CRIER_URL unset — the node has nothing to connect to (export CRIER_URL=http://crier.example:8767)
  FAIL  gateway_auth — dashboard.basic_auth in ~/.hermes/config.yaml: empty value (username and password must both be non-empty) — the gateway gate refuses a public bind on that; --apply stages the block (CF-150, CF-395)
  FAIL  python — hermes-agent 0.19.0 requires python >=3.11,<3.14; found 3.14.9 — set HERMES_PYTHON_BIN to an in-range interpreter, e.g. HERMES_PYTHON_BIN=python3.12
  FAIL  crier_identity — absent — stage a bundle and re-run; a node without an identity is invisible
  FAIL  repo — ~/repo absent (pass --repo to clone)
```

## 3. Arm B — the remedy the old sentence named

```
$ HERMES_PYTHON_BIN=python3.12 bash ./scripts/project-node.sh --check --project myproject
exit code 1
HERMES: FAIL (3)
NODE: FAIL (9)
```

Rows that differ from arm A, in output order:

```
  PASS  python — 3.12.13 (hermes-agent 0.19.0 requires >=3.11,<3.14)
  FAIL  binary — host-provided ~/.local/bin/hermes (not installed by this adapter — run --apply)
  FAIL  version — 0.23.5+3.g0cdda10 != pin 0.19.0
  FAIL  port — nothing on :10800
  PASS  inference_key — a provider key is present in ~/.hermes/env (value not read)
```

Rows identical to arm A: `footprint:room`, `footprint:floor`, `crier_url`, `gateway_auth`,
`crier_identity`, `repo`.

## 4. What the two arms establish

1. **One row flips**: `python` goes FAIL → PASS, and it names 3.12.
2. **The check still exits non-zero** in both arms. A reader who applies the documented remedy sees
   nine red rows, not five, and needs to know that is the expected control-host result.
3. **The remedy reaches gates the default arm cannot**: with an in-range interpreter the adapter
   runs its binary/version/port checks, so `binary`, `version` and `port` appear as FAIL. This is
   CF-183's host-provided-binary refusal printing as intended, not a new breakage.
4. **No row total is stable prose.** The board row recorded `NODE: FAIL (5)` / `(7)` on 2026-11-17
   from a host with more free disk and a `dashboard.basic_auth` block present. Re-measured here:
   `(7)` / `(9)`. The difference is host state — the footprint rows move with free disk and the
   gateway row moves with the config — so the README states the consequence, not a total.
5. **Three host-state rows are deliberately not enumerated as a fixed list**: this host also reds
   `footprint:room`, `footprint:floor` and `gateway_auth`, and they move with the machine. The
   README names them as machine-dependent instead of quoting their values.

## 5. Reproducing this

```
bash ./scripts/project-node.sh --check --project myproject
HERMES_PYTHON_BIN=python3.12 bash ./scripts/project-node.sh --check --project myproject
```

Each arm takes about 40 s here. Neither writes the repository; both may create `~/.node` (README
step 2 says so, and that is the directory the node-side form keeps its state in). Host state for
these two runs: `python3` 3.14.9, `python3.12` 3.12.13, no bunker node applied, `CRIER_URL` unset.

## 6. Boundary

This is one control host, one commit. A host with an in-range `python3`, or one where a node has
already been applied, prints a different set of rows; that is exactly why the README asserts the
consequence (`python` flips, the check stays red) and no total. Nothing here measures a real node:
the node-side form is `~/node-scripts/project-node.sh` and no created node has been measured by this
repository.

The claim is bound to a test, not just to this transcript: `tests/selftest.sh` carries the
`CF-484` arms — one requires both scoping phrases in the Quick start, one plants the old sentence in
a fixture and must refuse it.
