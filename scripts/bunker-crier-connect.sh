#!/usr/bin/env bash
# bunker-crier-connect.sh — control host: put ONE bunker agent on the crier bus and prove it.
#
#   bunker-crier-connect.sh --agent cf-node --server bunker-las-03 --url http://<control-host>:8767 \
#                           --project code-factory --check
#   bunker-crier-connect.sh ... --apply
#   bunker-crier-connect.sh ... --stage     (write the identity only; probe deferred)
#
# Separate from provisioning on purpose: connecting is its own failure surface (identity not
# accepted, route missing, guard refusing) and it must be re-runnable without touching the
# clone, the harness or the credentials.
#
# --apply writes $HOME/.node/crier.json inside the agent (names only, mode 600) and then
# PROBES the inbox route. It reports CONNECTED only when the route answers 200 for that
# agent id. Any other answer names the code (403 GUARD_BLOCKED, 404, 000): as a FAIL row
# and NOT CONNECTED — unless the node's own signed read of this bus was ACCEPTED, in which
# case the row is a WARN (the node demonstrably reads its inbox; only the unsigned host
# probe was refused) and the verdict is UNVERIFIED, exit 3 (CF-560).
#
# Idempotent: rewrites the identity file only when a value differs, and never restarts
# anything on the node.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/lib.sh"

# CF-300: the counters are reset HERE because this script runs as a subprocess and its exit status is
# read by its caller (`bunker-provision.sh` greps `CRIER: CONNECTED`; `--apply` turns a non-zero exit
# into a FAIL row). lib.sh does `FAILED=${FAILED:-0}` — right for a sourced library shared by six
# adapters, wrong for a standalone script: an ambient `FAILED=7` in the caller's environment made an
# all-PASS run answer `CRIER: NOT CONNECTED (7)`. Initialise before the first ok/bad row.
FAILED=0 WARNED=0

# CF-300: $HOME is read locally in exactly ONE place — the remedy lines under the UNVERIFIED verdict —
# and those lines name files on the NODE, not on this host. Under `set -u` an unset HOME aborted the
# run with `HOME: unbound variable` inside the verdict block: the caller saw a shell error and neither
# the verdict nor the remedies. The token defaults to `~`, which is what the operator types on the
# node; when HOME is set the same lines render it absolutely, as before. Nothing here is resolved,
# read or created from this value.
REMEDY_HOME="${HOME-}"
[ -n "$REMEDY_HOME" ] || REMEDY_HOME='~'

AGENT="" SERVER="" URL="" PROJECT="" MODE="" TIMEOUT=10

usage() { sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit "${1:-2}"; }

probe() {  # probe -> prints the http code for this agent's inbox
  local code
  code=$(curl -s -o /dev/null -m "$TIMEOUT" -w '%{http_code}' "$URL/agents/$AGENT/inbox/stats" 2>/dev/null || true)
  printf '%s' "${code:-000}"
}

# The remedy block the UNVERIFIED verdict ends with: the two things the operator installs ON THE
# NODE. One definition, so every verdict that uses it renders the same remedy, and so the CF-300
# HOME fallback is used in exactly one place. (CF-560 removed the unsigned-read verdict; the
# install remedy now serves the unmeasured-identity verdict alone.) The trailing note is printed
# only when HOME was absent, and only after both lines, so the sentence the caller started is
# never split by a row.
remedies() {
  say "        bearer were not exercised. Install $REMEDY_HOME/.node/agent.key and $REMEDY_HOME/.node/auth/crier.token"
  say "        and stage the bus worker, then re-run --check."
  [ -n "${HOME-}" ] || note "HOME unset on this host — both paths above are the NODE's, printed as ~ (CF-300)"
}

check() {
  SIGNED_READ=0
say "crier-connect --check — agent=$AGENT url=$URL"
  [ -n "$AGENT" ] || { bad "agent" "AGENT unset"; return 1; }
  [ -n "$URL" ] || { bad "url" "URL unset"; return 1; }

  local health code
  health=$(curl -s -o /dev/null -m "$TIMEOUT" -w '%{http_code}' "$URL/health" 2>/dev/null || true)
  case "${health:-000}" in
    200) ok "bus_health" "$URL/health -> 200" ;;
    404) bad "bus_health" "$URL/health -> 404 (ANSWERED-BUT-UNKNOWN: health route not present)" ;;
    *)   bad "bus_health" "$URL/health -> ${health:-000} (bus not answering)" ;;
  esac

  # The acceptance contract names the exact inbox route. Measure it on every run and require
  # HTTP 200 before a connected verdict; 401/403/404/000 are distinct codes, never one blob.
  # The row is EMITTED below, after the signed read is known (CF-560): a hardened bus checks
  # the signer before it looks the agent up, so this UNSIGNED host probe can only ever answer
  # 401 there — when the node's own signed read was accepted, the refusal is a measured
  # absence (the acceptance 200 was not observed unsigned), not a dead connection, and a FAIL
  # row here would print `PASS  signed_read` beside `CRIER: NOT CONNECTED` while burying both
  # UNVERIFIED verdicts forever (judge run 551a55c8, CF-264).
  local code via_node="" inbox_detail=""
  INBOX_200=0
  code=$(probe)
  case "$code" in
    200) : ;;
    401) inbox_detail="401 (authentication or agent signature refused)" ;;
    403) inbox_detail="403 (owner mismatch or guard refused)" ;;
    404) inbox_detail="404 (ANSWERED-BUT-UNKNOWN: agent or route unknown on the bus)" ;;
    000) inbox_detail="000 (no answer: refused, unresolvable or timed out — the URL or the route to it, not the agent)" ;;
    *)   inbox_detail="$code" ;;
  esac

  # When the node-side worker is staged, also require its signed read. The host route remains the
  # explicit acceptance probe; the signed read proves the node's credentials were exercised.
  if [ -x "$(command -v bunker 2>/dev/null)" ] && [ -n "$SERVER" ]; then
    via_node=$(timeout 45 bunker exec --server "$SERVER" "$AGENT" -- bash -lc \
      'if [ -s "$HOME/.node/agent.key" ] && [ -s "$HOME/.node/auth/crier.token" ] && [ -f "$HOME/node-bus-worker.py" ]; then CRIER_URL='"$URL"' python3 "$HOME/node-bus-worker.py" --check 2>&1 | grep -E "PASS  inbox|FAIL  inbox" | head -1; fi' 2>/dev/null || true)
  fi
  if [ -n "$via_node" ]; then
    case "$via_node" in
      *"PASS  inbox"*)
        ok "signed_read" "node-side signed inbox read accepted: $via_node"; SIGNED_READ=1 ;;
      *)               bad "signed_read" "the node's own signed probe failed: $via_node" ;;
    esac
  fi

  # The inbox row, with its severity decided by the signed read measured above. Without a
  # signed acceptance every non-200 stays a FAIL row naming the code and the run is NOT
  # CONNECTED; with one, the same answer is a WARN and the run reaches the UNVERIFIED verdict
  # below (CF-560). CONNECTED still requires this route to answer 200 (CF-214).
  if [ -z "$inbox_detail" ]; then
    ok "inbox" "$URL/agents/$AGENT/inbox/stats -> 200"; INBOX_200=1
  elif [ "${SIGNED_READ:-0}" -eq 1 ]; then
    warn "inbox" "$URL/agents/$AGENT/inbox/stats -> $inbox_detail; the node's signed read was accepted, so the unsigned host probe is the only refusal measured"
  else
    bad "inbox" "$URL/agents/$AGENT/inbox/stats -> $inbox_detail"
  fi

  if [ "${FAILED:-0}" -gt 0 ]; then
    say ""
    say "CRIER: NOT CONNECTED (${FAILED})"
    return 1
  fi

  # the node-side identity must agree with the host we just probed. A missing client is ONE named row
  # and the run continues to its verdict line: returning from the middle of check() would drop
  # `CRIER:` — the line the caller reads — and every row ordered after it (CF-281). A client that is
  # absent is a measured ABSENCE, so it is counted as a WARN (lib.sh: "A WARN row is a measured
  # absence, so it is counted", and a WARN-only run is UNVERIFIED, exit 3) rather than a FAIL: this run
  # measured nothing about the node, so `NOT CONNECTED` would be a claim about the bus it never made
  # (CF-300). A run that DID read the node and found the file absent or pointing elsewhere is a FAIL.
  local b json
  NODE_MEASURED=0
  if b=$(have bunker); then
    json=$(timeout 45 "$b" exec --server "$SERVER" "$AGENT" -- bash -lc 'cat "$HOME/.node/crier.json" 2>/dev/null || echo absent' 2>/dev/null || echo absent)
    NODE_MEASURED=1
    case "$json" in
      absent) bad "identity" "\$HOME/.node/crier.json absent — run --apply" ;;
      *"$AGENT"*) case "$json" in
                    *"$URL"*) ok "identity" "node points at $URL as $AGENT" ;;
                    *) bad "identity" "node points elsewhere: $json" ;;
                  esac ;;
      *) bad "identity" "node identity names a different agent: $json" ;;
    esac
  else
    warn "identity" "no bunker client on PATH — \$HOME/.node/crier.json cannot be read from the node"
  fi

  say ""
  # CONNECTED is tied to the exact host inbox route required by CF-214 AND to a node identity this run
  # measured. A signed worker response remains diagnostic evidence, but cannot replace that route's
  # measured 200. Every branch below returns explicitly: the verdict line IS the deliverable, and a
  # fall-through that ends on `[ "$FAILED" -eq 0 ]` answered exit 1 for an unverified run (CF-300).
  if [ "$FAILED" -ne 0 ]; then
    say "CRIER: NOT CONNECTED ($FAILED)"
    return 1
  fi
  if [ "${INBOX_200:-0}" -eq 1 ] && [ "${NODE_MEASURED:-0}" -eq 1 ]; then
    say "CRIER: CONNECTED — $AGENT at $URL (inbox route returned 200)"
    return 0
  fi
  if [ "${INBOX_200:-0}" -eq 1 ]; then
    say "CRIER: UNVERIFIED — $AGENT at $URL: the inbox route returned 200, but this host could not read"
    say "        the node's identity, so the node's key and"
    remedies
    return 3
  fi
  if [ "${SIGNED_READ:-0}" -eq 1 ]; then
    # The node's key was exercised and accepted against this bus, but the exact host route the
    # contract requires never answered 200: the connection is real and the acceptance 200 is
    # unconfirmed, so the honest verdict is UNVERIFIED — not CONNECTED, and not NOT CONNECTED,
    # which would be a false claim beside the `PASS  signed_read` row above. Reachable since
    # CF-560; judge run 551a55c8 (CF-264) measured it dead before.
    say "CRIER: UNVERIFIED — $AGENT at $URL: signed read succeeded but the required inbox route was not 200"
    say "        the node's key and bearer were accepted, so installing them again cannot help; either the"
    say "        bus refuses unsigned host probes by design or the route is misconfigured for this host."
    return 3
  fi
  # Unreachable by construction once the arms above are passed: INBOX_200=0 with FAILED=0 only
  # happens through the signed acceptance above (CF-560). Kept fail-closed so check() can never
  # fall off its end answering 0 like a green run. The old unsigned-read UNVERIFIED arm that
  # lived here was removed in the same commit: with INBOX_200=0 it could never fire, and its
  # "answered an UNSIGNED read" message described the state the unmeasured-identity verdict
  # above already owns.
  say "CRIER: NOT CONNECTED (route unconfirmed with no measured cause)"
  return 1
}

stage() {
  local b tmp
  b=$(have bunker)
  [ -n "$b" ] || { bad "bunker_cli" "no bunker client on PATH"; return 1; }
  tmp=$(mktemp); chmod 600 "$tmp"
  printf '{"agent":"%s","project":"%s","url":"%s","staged_at":"%s"}\n' \
    "$AGENT" "${PROJECT:-$AGENT}" "$URL" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$tmp"
  if "$b" cp "$tmp" "$AGENT:.node/crier.json" --server "$SERVER" >/dev/null 2>&1 &&
     "$b" exec --server "$SERVER" "$AGENT" -- bash -lc 'chmod 600 "$HOME/.node/crier.json"' >/dev/null 2>&1; then
    ok "identity" "staged \$HOME/.node/crier.json (agent=$AGENT url=$URL)"
  else
    bad "identity" "could not stage \$HOME/.node/crier.json"; rm -f "$tmp"; return 1
  fi
  rm -f "$tmp"
}

apply() {
  local b tmp existing
  say "crier-connect --apply — agent=$AGENT url=$URL"
  b=$(have bunker)
  [ -n "$b" ] || { bad "bunker_cli" "no bunker client on PATH"; return 1; }
  command -v python3 >/dev/null 2>&1 || { bad "identity" "python3 required to compare node identity"; return 1; }
  if ! existing=$(timeout 45 "$b" exec --server "$SERVER" "$AGENT" -- bash -lc 'if [ -e "$HOME/.node/crier.json" ]; then cat "$HOME/.node/crier.json"; else printf absent; fi' 2>/dev/null); then
    bad "identity" "could not read node identity before writing"; return 1
  fi
  if printf '%s' "$existing" | python3 -c 'import json, sys
try:
    data = json.load(sys.stdin)
    sys.exit(0 if isinstance(data, dict) and all(data.get(k) == v for k, v in zip(("agent", "project", "url"), sys.argv[1:])) else 1)
except (ValueError, TypeError):
    sys.exit(1)' "$AGENT" "${PROJECT:-$AGENT}" "$URL"; then
    ok "identity" "node identity matches; no write needed"
    check
    return $?
  fi
  tmp=$(mktemp); chmod 600 "$tmp"
  printf '{"agent":"%s","project":"%s","url":"%s","connected_at":"%s"}\n' \
    "$AGENT" "${PROJECT:-$AGENT}" "$URL" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$tmp"
  if "$b" cp "$tmp" "$AGENT:.node/crier.json" --server "$SERVER" >/dev/null 2>&1 &&
     "$b" exec --server "$SERVER" "$AGENT" -- bash -lc 'chmod 600 "$HOME/.node/crier.json"' >/dev/null 2>&1; then
    ok "identity" "wrote \$HOME/.node/crier.json (agent=$AGENT)"
  else
    bad "identity" "could not write \$HOME/.node/crier.json"; rm -f "$tmp"; return 1
  fi
  rm -f "$tmp"
  # probing is the only thing that can say CONNECTED
  check
}

while [ $# -gt 0 ]; do
  case "$1" in
    --agent) AGENT="$2"; shift 2 ;;
    --server) SERVER="$2"; shift 2 ;;
    --url|--crier-url) URL="$2"; shift 2 ;;
    --project) PROJECT="$2"; shift 2 ;;
    --timeout) TIMEOUT="$2"; shift 2 ;;
    --check|--apply|--stage) MODE="${1#--}"; shift ;;
    -h|--help) usage 0 ;;
    *) say "unknown argument: $1"; usage 2 ;;
  esac
done

[ -n "$MODE" ] || usage 2
[ -n "$SERVER" ] || { say "--server is required (the agent's bunker host)"; exit 2; }
case "$MODE" in check) check ;; apply) apply ;; stage) stage ;; esac
