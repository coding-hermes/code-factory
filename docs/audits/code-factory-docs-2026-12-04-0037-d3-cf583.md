# Docs audit — CF-583: OPERATIONS.md CF-077 warn-table completeness (docs tick code-factory-docs-2026-12-04-00-37-34, delivery 3)

Row: CF-583 — `docs/OPERATIONS.md` CF-077 warn table claimed to list every verify-node `warn` call site but named 9 of 14; the leg-8/leg-9 gateway rows (`gateway_config` :617, `gateway_tokens` :645, `gateway_token_env` :657) were missing.

Base: origin/main b8c450c39c10c1f7d6bc68c4caf53a9be31be8e7 (2026-12-03 23:51:17 -0500). Work in a detached worktree; the canonical checkout was left untouched.

## Measurement before the fix

`grep -n 'warn "' scripts/verify-node.sh` at the base blob prints 14 call sites:

```
184:  warn "node_ip" ...          185:  warn "transport" ...
241:  warn "gateway_reachable" ... 242: warn "gateway_reachable" ...
251:  warn "gateway_reachable" ...
271:  warn "unauth_refused" ...   273:  warn "unauth_refused" ...  279: warn "unauth_refused" ...
328:  warn "checkout_freshness" ... 393: warn "seed_drift" ...  496: warn "harness_identity" ...
617:  warn "gateway_config" "PyYAML is unavailable to python3 on the node — the gateway leg cannot read ~/.hermes/config.yaml"
645:  warn "gateway_tokens" "unverified — the token scan answered nothing readable (${gw_scan:-empty output}); R2 is unmeasured on this run"
657:  warn "gateway_token_env" "GATEWAY_TOKEN_REF_UNRESOLVED — $gw_unresolved has no value in the node environment (M13 §5: warning, not fatal — ...)"
```

The CF-077 table carried rows for the first 11 sites (with stale line pins — re-pinning owned by CF-195) and no row for `gateway_config`, `gateway_tokens` or `gateway_token_env`, while the preamble claimed "the complete table below includes every `warn` call site in `scripts/verify-node.sh`".

## Measured effects of the three gateway warns (scripts/verify-node.sh, closing tip)

| Site | Verdict string (verbatim from the script) | Effect |
|---|---|---|
| :617 `gateway_config` | `PyYAML is unavailable to python3 on the node — the gateway leg cannot read ~/.hermes/config.yaml` | warn is followed by `unverified()` (:618) → `VERIFY: UNVERIFIED`, exit 3. Absent config / no `platforms` block are `note`s (:615, :622); unparseable config is `bad` FAIL (:620). |
| :645 `gateway_tokens` | `unverified — the token scan answered nothing readable (${gw_scan:-empty output}); R2 is unmeasured on this run` | warn is followed by `unverified()` (:646) → UNVERIFIED exit 3. Readable 0 prints `ok` (:648); positive count prints `bad` naming up to three files, matched bytes never printed (:650). |
| :657 `gateway_token_env` | `GATEWAY_TOKEN_REF_UNRESOLVED — $gw_unresolved has no value in the node environment (… warning, not fatal …)` | warn WITHOUT `unverified()` — exception class like checkout-freshness; gateway stays disabled, lane runs scheduler-only (M13 §5). Resolved refs print `ok` (:660). |

## Corrections landed

1. `docs/OPERATIONS.md` preamble (:98 at the base blob): the unbounded completeness claim is now measured ("14 sites at the closing revision"), the pin drift is disclosed as CF-195's scope, and the unverified/exception classification now names `gateway_config` and `gateway_tokens` among the `unverified()` paths and `gateway_token_env` among the exceptions.
2. Three rows appended to the CF-077 table: `gateway_config` :617, `gateway_tokens` :645, `gateway_token_env` :657, each naming the verdict string and effect above.

Coverage after the fix, by warn name: every one of the 14 call sites maps to a table row (node_ip, transport, gateway_reachable x3 → 2 rows covering the two verdict arms + the no-endpoint arm, unauth_refused x3 → 3 rows, checkout_freshness, seed_drift, harness_identity, gateway_config, gateway_tokens, gateway_token_env).

## Scope boundary

Existing rows' stale line pins (:183/:184, :231–232, :241, :261/:263, :269, :318, :383, :457) are NOT re-pinned here; that is CF-195's row. This row closes only the completeness gap (CF-583 AC1/AC2).

## Verification commands (run in the worktree at the landed tree)

- `grep -c 'warn "' scripts/verify-node.sh` → 14
- `grep -n 'warn "' scripts/verify-node.sh` → sites :184 :185 :241 :242 :251 :271 :273 :279 :328 :393 :496 :617 :645 :657
- per-name coverage: `grep -c '| .*<name>' docs/OPERATIONS.md` ≥ 1 for all ten warn names
- `bash tests/selftest.sh` → SELFTEST: PASS (recorded in the guard log cited by the close)

ch:trace row=CF-583 spec=docs/OPERATIONS.md#remaining-warning-sites-before-readinessadmission-decisions-cf-077 wave=none:serial-tick test=none:doc-audit-no-arm doc=docs/OPERATIONS.md prompt=none:ephemeral-brief evidence=docs/audits/code-factory-docs-2026-12-04-0037-d3-cf583.md witness=none:script-and-doc-measurements-captured-in-evidence-artifact verdict=none:open-finding commit=none:open memory=/code-factory/tick/docs/2026-12-04-0037-d3

STATUS: PASS
TIER: T4 — the shipped script was read line-by-line at the closing tip and every verdict string/effect in the table was measured against it; the doc file was edited and read back from the tree.
EVIDENCE: docs/audits/code-factory-docs-2026-12-04-0037-d3-cf583.md (this artifact); `grep -n 'warn "' scripts/verify-node.sh` rc 0, 14 sites.
