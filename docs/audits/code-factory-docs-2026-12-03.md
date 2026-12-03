# code-factory-docs 2026-12-03 — the auth-gate reader no longer refuses ordinary YAML

Tick: `code-factory-docs-2026-12-03-14-37-14` (lane `code-factory-docs`), first delivery for this
tick id (no prior `/code-factory/tick/docs/2026-12-03-*` key, no same-date audit file).
Base tree: `origin/main` = `3b2b088a1a7d6272282e8abf60438f18eb81dae8`.

## The claim the last week's commits made false

Commit `b982803f` (2026-12-03, "fix(harness): accept ordinary YAML in the public-bind auth gate.
Addresses CF-193") rewrote the embedded YAML reader in `check_public_bind_auth`
(`scripts/harness/install-hermes.sh:121-402`). The runbook still described the pre-fix reader.

| File:line | Before (false at tip) | After |
|---|---|---|
| `docs/OPERATIONS.md:84` | "The reader is deliberately narrow … a config whose `dashboard.basic_auth` block is valid but which also carries ordinary YAML the reader does not model (a list item, a flow collection, a block scalar) refuses as `block absent (invalid YAML)` (CF-193)" | The reader accepts a strict subset — block mappings, block sequences (nested or at key indent), flow sequences of scalars, block scalars, plain/quoted scalars; only constructs outside it (alias, anchor, tag, flow mapping, reserved indicator) refuse, as `unsupported construct (<name>) at line N`; only malformed YAML refuses as `block absent (invalid YAML)` |
| `docs/OPERATIONS.md:84` | cites `install-hermes.sh:66–186` and refusal row `:258` | `:121–402` and `:522` (measured: `grep -n 'check_public_bind_auth() {'` → 121; the function's closing brace → 402; `grep -n 'refused: a public bind needs'` → 522) |
| `docs/OPERATIONS.md:84` | refusal-reason list of five | six — adds "a YAML construct outside the reader's subset" |
| `docs/OPERATIONS.md:94` | cite `:66–186` | `:121–402` |
| `docs/THREAT-MODEL.md:46` | cites `:66–186`, refusal row `:258` | `:121–402`, `:522` |
| `docs/THREAT-MODEL.md:65` | cites `:66–186`, refusal row `:258` | `:121–402`, `:522` |
| `docs/THREAT-MODEL.md:81` | cite `:66–186` | `:121–402` |
| `specs/NODE.md:45` | cite `:119–266` | `:121–402` |
| `specs/NODE.md:56` | cites `:119–266`, gate at `:351–369` | `:121–402`, gate at `:503–522` (the `if auth_reason=$(check_public_bind_auth)` branch) |
| `docs/MVP-PLAN.md:42` | "the surviving auth-gate defects are `CF-193` and `CF-194`, both pending, plus the three residual shapes `CF-395` names" | the surviving defect is `CF-194` (pending); `CF-193` is `complete` (fix `b982803f`, closed at `b82de3a5`); `CF-395` is `complete` |

Board state behind the MVP-PLAN correction, read from the published board
(`git show origin/main:.coding-hermes/board/tasks.jsonl | jq 'select(.id==…)'`):
`CF-193` = `complete`, `CF-194` = `pending`, `CF-395` = `complete`.

## The code path that proves the new statement

`scripts/harness/install-hermes.sh` at this tip:

- `:121` `check_public_bind_auth() {` … `:402` closing brace (the whole gate).
- `:136-141` the subset comment: "block mappings, block sequences (nested or at the key's own
  indent), flow sequences of scalars, block scalars (| and > with chomping/indent indicators)
  and plain/quoted scalars. Constructs outside the subset refuse naming the construct and its
  1-based line".
- `:175-190` `split_flow` / `:192-206` `flow_sequence` — flow sequences of scalars parse.
- `:208-209` `BLOCK_SCALAR_HEADER` and `:330-341` — a block scalar's content is consumed, never
  refused ("refusing the header made every config carrying one … report 'block absent (invalid
  YAML)' and never start a gateway (CF-193)").
- `:343-356` — a block sequence at the SAME indent as its key parses (the node's own
  `custom_providers:` shape).
- `:250-253` — alias / anchor / tag / reserved indicator raise `Unsupported`.
- `:268-271` — `key: a: b` raises `Unsupported("flow mapping", …)`.
- `:387` `refuse(f"unsupported construct ({unsupported.construct}) at line {unsupported.line}")`.
- `:389` `refuse("block absent (invalid YAML)")` — now reached only by genuine structural errors.
- `:522` the `gateway_start` refusal row.

## Measured arms (this tick, this tree)

The gate function was extracted verbatim from the script
(`sed -n '/^check_public_bind_auth() {/,/^}/p' scripts/harness/install-hermes.sh`) and run against
fixture `$HOME`s, once from the tip and once from the pre-fix blob
(`git show b982803f^:scripts/harness/install-hermes.sh`). Paths elided to `<scratch>`.

| Fixture (valid `dashboard.basic_auth` plus) | pre-fix `b982803f^` | tip `3b2b088a` |
|---|---|---|
| A: `custom_providers: [alpha, beta]` (flow sequence) | rc=1 `block absent (invalid YAML)` | rc=0 (accepted) |
| B: `notes: |` + two content lines (block scalar) | rc=1 `block absent (invalid YAML)` | rc=0 (accepted) |
| C: `x: &anchor 1` (anchor) | rc=1 `block absent (invalid YAML)` | rc=1 `unsupported construct (anchor) at line 5` |
| D: `x: {a: 1}` (flow mapping) | rc=1 `block absent (invalid YAML)` | rc=1 `unsupported construct (flow mapping) at line 5` |
| E: `custom_providers:` + `- name: cf-proxy` (key-indent list) | rc=0 (accepted) | rc=0 (accepted) |

Arm E is the control that dates the doc's "a list item" clause: the same-indent list was already
accepted before `b982803f` (the code comment at `:343-356` records the 2026-11-05 measurement);
the doc sentence was wrong about it even before this week's fix, and wrong about all three named
constructs after it.

Command shape per arm (run from `<scratch>`, fixture HOMEs `<scratch>/fixA` … `fixE`):

```
HOME=<scratch>/fixA PYTHON_BIN=python3 VENV=/nonexistent \
  bash -c "source <scratch>/fn-new.sh; check_public_bind_auth"; echo rc=$?
```

`fn-new.sh` / `fn-old.sh` are the extracted function at the tip and at `b982803f^` respectively;
`VENV=/nonexistent` forces the `$PYTHON_BIN` branch of the interpreter selection at `:122-123`.

The shipped suite also covers the new behaviour: selftest §10 (`tests/selftest.sh:1025`) carries
the public-bind auth fixture arms, including the named line-numbered unsupported-construct arms
(`tests/selftest.sh:1177-1179`: anchor, list tag, flow mapping) and an always-accept mutation, in
both interpreter modes — see `docs/ACCEPTANCE-PLAN.md:184`.

## Claims I could not verify

- The **live** gateway was not started this tick — no node was provisioned and no `hermes serve`
  ran. The arms above exercise the parser function directly, not the running gateway: effective
  runtime auth remains `not measured` (unchanged from `docs/THREAT-MODEL.md:46`).
- `docs/handbook/appendices/units/17-scripts-harness-install-hermes-sh.md` (pinned at revision
  `b31c232`, 247 locator citations) now carries the same falsified subset claim at its `:48`
  ("Any config syntax outside that subset (aliases, tags, flow collections, multiline scalars) is
  refused as `block absent (invalid YAML)`") and a five-reason vocabulary at `:170` that is now six.
  A pinned locator-dense unit is re-derived, not spot-edited; that re-derivation is filed as its
  own row rather than half-done here.
- Whether `scripts/node_gateway_auth.py` (the producer, a separate parser) accepts the same
  subset was not measured; `docs/contracts/hermes-gateway.md:55-59` describes that script's own
  verdict vocabulary and was not touched by `b982803f`, so it was left alone.
- CF-194 (the authorized block is `$HOME/.hermes/config.yaml` by path, which the launched server
  may not load) is still `pending` and still true; the corrected sentence keeps naming it.

ch:trace row=CF-569 spec=docs/OPERATIONS.md#3-harness-gateway-and-authentication wave=none:serial-tick test=tests/selftest.sh::section-10 doc=docs/OPERATIONS.md prompt=none:ephemeral-brief evidence=docs/audits/code-factory-docs-2026-12-03.md witness=none:docs-only-correction-no-external-witness verdict=none:open-finding commit=none:open memory=none:recorded-at-closeout
STATUS: PASS
TIER: T3 -- the gate function was executed against five fixture configs at the tip and at the pre-fix blob; rc and reason strings quoted above
EVIDENCE: docs/audits/code-factory-docs-2026-12-03.md (this file); arms table above; `bash tests/selftest.sh` section 10 covers the same arms in the canonical suite
