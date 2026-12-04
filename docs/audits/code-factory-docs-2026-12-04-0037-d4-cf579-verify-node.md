# code-factory-docs-2026-12-04-00-37-34 — delivery 4: CF-579 verify-node locators

Tick: `code-factory-docs-2026-12-04-00-37-34` (delivery 4).
Audited base tip: `02e104a62e6754b2e77289f4f23d5085b6b421ce` (published `origin/main` at measurement).
Worktree: detached lane worktree at the audited tip. The canonical checkout was not modified.

## Finding (CF-579) — THREAT-MODEL verify-node citations point at the pre-move blob

`docs/THREAT-MODEL.md` cited `scripts/verify-node.sh:38–58,43–58,73–74,52–58` and
`lines 60–71,60–65`. At the audited tip those spans carry the argument parser and the port
validation ladder, not the auth probes or the artifact digest. The script's own section map
places the cited behaviour elsewhere:

    $ grep -n '^# [0-9]\+\.' scripts/verify-node.sh
    142:# 1. alive
    149:# 2. gateway reachable from the control host, through a NAMED transport (CF-224)
    255:# 3. unauthenticated access must be refused
    283:# 4. optional artifact integrity
    296:# 5. the checkout the node will work (CF-244)
    335:# 6. the seeded prompts and skills are the digests the seed recorded (CF-250)
    404:# 7. the harness the manifest records is the one on the node (CF-006)
    541:# 8. the chat gateway this node carries (specs/M13-chat-gateways.md — CF-531)

Measured source spans used by the corrected prose:

    $ sed -n '223,228p' scripts/verify-node.sh
    case "$code" in
        200)
          ok "gateway_reachable" "$url -> 200 (transport: $TRANSPORT)"
          grep -Eq '"auth_required"[[:space:]]*:[[:space:]]*true[[:space:]]*[,}]' "$status_body" 2>/dev/null \
            && ok "auth_gate" "auth_required:true (a public bind must not be open)" \
            || bad "auth_gate" "/api/status -> $code; auth_required:true not measured — check dashboard.basic_auth"

    $ sed -n '255,281p' scripts/verify-node.sh
    # 3. unauthenticated access must be refused
    260  case "$code" in
    261    401|302|403) ok "unauth_refused" "/api/system/stats -> $code" ;;
    262    200) bad "unauth_refused" "/api/system/stats -> 200 — the node is OPEN (transport: $TRANSPORT)" ;;
    263    000)
    271        401|302|403) warn "unauth_refused" "unverified — $T_WHY; inside the node it answers $in_code" ;;
    272        200)         bad "unauth_refused" "/api/system/stats -> 200 INSIDE the node — the gateway is open" ;;
    275      unverified "unauth_refused: $T_WHY" ;;
    276    *) bad "unauth_refused" "/api/system/stats -> $code — auth refusal not verified" ;;

    $ sed -n '283,294p' scripts/verify-node.sh
    # 4. optional artifact integrity
    285  remote=$(bunker exec --server "$SERVER" "$AGENT" -- bash -lc "sha256sum $(shq "$ARTIFACT") 2>/dev/null | cut -d' ' -f1")
    287  bunker exec --server "$SERVER" "$AGENT" --raw -- cat "$ARTIFACT" > "$tmp" 2>/dev/null
    289  if [ -n "$remote" ] && [ "$remote" = "$local_h" ]; then
    290    ok "artifact_digest" "$(basename "$ARTIFACT") ${local_h:0:12} on both sides"
    292    bad "artifact_digest" "node ${remote:0:12} vs host ${local_h:0:12} — bytes differ or file missing"

The accompanying node-creation span is the verify dispatch, not the argument parser:

    $ sed -n '475,480p' scripts/node-create.sh
    475  "$HERE/verify-node.sh" --agent "$AGENT" --server "$SERVER" --port "$PORT" || verify_rc=$?
    476  case "$verify_rc" in
    477    0) ok "verify" "round trip proven from the control host" ;;
    478    3) warn "verify" "UNVERIFIED — a leg could not be measured from this host (no transport, or an unreadable seed; see the VERIFY line for which) — the node is not marked failed (CF-224/CF-291)" ;;
    479    *) bad "verify" "round trip failed — node remains unverified"; incomplete ;;

and `incomplete()` prints the cited failure line:

    $ sed -n '180,185p' scripts/node-create.sh
    180  incomplete() {
    181    say "NODE INCOMPLETE ($FAILED)"
    182    if [ "$SPAWNED" -eq 1 ]; then
    183      printf 'cleanup required: bunker destroy %q --server %q\n' "$AGENT" "$SERVER"
    184    fi
    185    exit 1
    186  }

## Corrections applied

| Doc line | Old locator | New locator | Behaviour proved |
|---|---|---|---|
| 33 | `scripts/verify-node.sh:43–58` | `:223–228,255–281` | `auth_gate` and `unauth_refused` |
| 47 | `:38–58,73–74`; `node-create.sh:111–116` | `:223–228,255–281`; `node-create.sh:475–480,180–184` | both auth legs, verify dispatch, `NODE INCOMPLETE` |
| 48, 49 | `lines 60–71` | `lines 283–294` | optional artifact digest |
| 63, 64 | `lines 60–71` | `lines 283–294` | digest comparison and path interpolation |
| 65 | `lines 52–58`; `:43–58` | `lines 255–281`; `:223–228,260–262,276` and `:241–244,269–275` | auth legs, `200` FAIL, `000` UNVERIFIED |
| 66 | `node-create.sh:31–39` | `:411–419` | `--agent` reuse after `bunker info`, no project check |
| 80 | `lines 60–71` | `lines 283–294` | partial digest mechanism |
| 81 | `:43–58,73–74`; `node-create.sh:111–116` | `:223–228,255–281`; `node-create.sh:475–480,180–184` | same as line 47 |
| 82 | `lines 60–65` | `lines 283–292` | artifact path through `shq` |
| 94 | "no remaining `warn()` calls in `verify-node.sh`" | 14 measured call sites, catalogued in OPERATIONS §3 | `grep -c 'warn "'` = 14 |

Two adjacent claims in the same document were stale for the same reason and are corrected in
this commit:

- line 61 said `node-create.sh` interpolated `PROJECT/PORT/HARNESS/REPO` with "no input validation or
  safe argv boundary". The tip escapes every data value through `shq` (`scripts/lib.sh:99–102`;
  call sites `scripts/node-create.sh:362,465–466`) and validates `HARNESS` against the shipped and
  declared adapter sets (`:233–260`). It still has no project/repo allowlist and no `PORT`
  numeric/range check (`:287–291`).
- `docs/OPERATIONS.md:94` cited `node-create.sh:111–116` for `NODE INCOMPLETE`; the current span is
  `scripts/node-create.sh:475–480,180–184`.

## Verification

    $ grep -n 'verify-node.sh:38\|verify-node.sh:43\|lines 60–71' docs/THREAT-MODEL.md
    (no output; exit 1)

    $ python3 scripts/master_doc_check.py --repo . --strict
    54-docs-operations-md.md                       VERIFIED   ok
    58-docs-threat-model-md.md                     VERIFIED   ok
    MASTER-DOC: FAIL

The overall `--strict` result still fails on four pre-existing errors outside the touched modules
(units 40–42 RED, unit 57 FACT-11, and 00-INDEX's claim about unit 25); neither touched module
contributes an error.

    $ bash -n scripts/verify-node.sh
    rc=0
    $ bash -n scripts/node-create.sh
    rc=0

The commit-time GitReins guard ran the full suite (240.4 s):
`Tier 1: DEGRADED PASS (skips: lint=no staged files)`; secrets clean; tests full PASS. The three
pre-existing reds at the audited base were repaired in the same commit:
`cf099-drift` and `cf099-snapshot-green` (PRD census 675 → 676 rows), and `publish paths`
(`docs/audits/code-factory-docs-2026-12-04-0037-cf584-locator-fix.md` carried one absolute
host-home path, replaced with `<repo-root>`). Guard log:
`.gitreins/logs/guard-20261204T080746.655200Z.log`.

## Boundaries / unverified

- This is a source-versus-document locator correction, not a live gateway probe. No node was
  allocated this tick; the `auth_gate`/`unauth_refused` behaviour is proved from the script body,
  and the existing selftest sections are cited, not re-attested here as deployment evidence.
- The `000` exception is documented as UNVERIFIED (exit 3); it is not evidence that the gateway
  is closed.
- The canonical checkout, its untracked CF-561 audit, and foreign board rows were not touched.

## Markers

ch:trace row=CF-579 spec=docs/THREAT-MODEL.md#existing-controls-and-proof-status wave=none:serial-tick test=none:doc-audit-no-arm doc=docs/THREAT-MODEL.md prompt=none:ephemeral-brief evidence=docs/audits/code-factory-docs-2026-12-04-0037-d4-cf579-verify-node.md witness=none:doc-audit-no-external-witness verdict=none:tier2-skipped commit=05e80cb64998fde79bf24aa5d0e501a2c9e72b8b memory=/code-factory/tick/docs/2026-12-04-0037
