#!/usr/bin/env bash
# CF-300: scripts/bunker-crier-connect.sh must not lose its verdict.
#
# Two defects, both measured at the tip this file was written against:
#   A. lib.sh does `FAILED=${FAILED:-0}`, which is right for a sourced library and wrong for a script
#      that runs as a subprocess: an ambient `FAILED=7` in the caller's environment made an all-PASS
#      run answer `CRIER: NOT CONNECTED (7)` and exit 1.
#   B. the remedy lines under the UNVERIFIED verdict are the only local read of `$HOME`, so an unset
#      HOME aborted the verdict block with `HOME: unbound variable`: no verdict, no remedies, exit 1
#      where the script means 3.
# Every arm drives the REAL script (nothing is stubbed inside it); only `curl` and, where the arm
# wants one, the `bunker` client sit on PATH. The last two arms are falsifiers: they run COPIES of the
# script with one fix removed each and require the arm above to go red, because a fixture that cannot
# go red proves nothing.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="$ROOT/scripts/bunker-crier-connect.sh"
tmpd=$(mktemp -d) || exit 1
trap 'rm -rf "$tmpd"' EXIT
mkdir -p "$tmpd/cbin" "$tmpd/bin" "$tmpd/home" "$tmpd/node/.node" "$tmpd/other/.node" "$tmpd/red"

die() {  # $1 = arm, $2 = why, $3 = captured output
  printf 'CF-300 FAIL: %s — %s\noutput follows\n%s\n' "$1" "$2" "${3:-<none>}"
  exit 1
}

# fixture curl — /health answers 200, every other route answers $FIXTURE_CODE. No host is contacted.
cat > "$tmpd/cbin/curl" <<'FCURL'
#!/usr/bin/env bash
case "$*" in
  */health*) printf '200' ;;
  *) printf '%s' "${FIXTURE_CODE:-200}" ;;
esac
exit 0
FCURL
chmod +x "$tmpd/cbin/curl"

# fixture bunker client — --check only uses `exec`, and a real client runs the remote snippet with the
# NODE's home, which is what this stub does ($FIXTURE_NODE_HOME). Nothing leaves the tmpdir.
cat > "$tmpd/bin/bunker" <<'FBUNKER'
#!/usr/bin/env bash
case "${1:-}" in
  exec)
    while [ $# -gt 0 ] && [ "$1" != "--" ]; do shift; done
    [ $# -gt 0 ] && shift
    HOME="${FIXTURE_NODE_HOME:?}" TMPDIR="${FIXTURE_NODE_HOME}/tmp" "$@"
    exit $? ;;
  *) exit 0 ;;
esac
FBUNKER
chmod +x "$tmpd/bin/bunker"

# two nodes: one whose identity agrees with the route we probe, one that points somewhere else
printf '{"agent":"cf300-node","project":"demo","url":"http://crier.invalid:8767"}\n' > "$tmpd/node/.node/crier.json"
printf '{"agent":"cf300-node","project":"demo","url":"http://elsewhere.invalid:1"}\n' > "$tmpd/other/.node/crier.json"

NODE_HOME="$tmpd/node"
run_check() {  # run_check <script> <client: on|off> <home: set|unset> [extra env assignment]
  local path="$1" client="$2" home="$3" extra="${4:-}" pathdir
  local -a envargs
  if [ "$client" = on ]; then pathdir="$tmpd/bin:$tmpd/cbin"; else pathdir="$tmpd/cbin"; fi
  envargs=(env -i "PATH=$pathdir:/usr/bin:/bin" "FIXTURE_CODE=${FIXTURE_CODE:-200}"
           "FIXTURE_NODE_HOME=$NODE_HOME")
  [ "$home" = set ] && envargs+=("HOME=$tmpd/home")
  [ -n "$extra" ] && envargs+=("$extra")
  out=$("${envargs[@]}" /bin/bash "$path" --check --agent cf300-node \
        --server cf300-server --url http://crier.invalid:8767 2>&1)
  rc=$?
  return 0
}

# presents_once <needle> <output> — the line must appear exactly once (a repeated row is its own bug)
presents_once() {
  [ "$(printf '%s\n' "$2" | grep -Fxc -- "$1")" = 1 ]
}
absent() {  # absent <needle> <output>
  ! printf '%s\n' "$2" | grep -Fq -- "$1"
}

# ---- arm A: a green run is green, and an inherited FAILED cannot flip it --------------------------
# The node identity is measured here (client on PATH, crier.json agrees), so CONNECTED is the
# verdict the run is entitled to: PASS health, PASS inbox, PASS identity.
FIXTURE_CODE=200
run_check "$SCRIPT" on set ""
[ "$rc" -eq 0 ] || die "A baseline" "exit $rc, expected 0" "$out"
presents_once 'CRIER: CONNECTED — cf300-node at http://crier.invalid:8767 (inbox route returned 200)' "$out" \
  || die "A baseline" "no single CONNECTED verdict line" "$out"
presents_once '  PASS  identity — node points at http://crier.invalid:8767 as cf300-node' "$out" \
  || die "A baseline" "the node identity row is absent or repeated" "$out"

run_check "$SCRIPT" on set "FAILED=7"
[ "$rc" -eq 0 ] || die "A inherited FAILED=7" "exit $rc, expected 0 — an ambient counter decided the verdict" "$out"
presents_once 'CRIER: CONNECTED — cf300-node at http://crier.invalid:8767 (inbox route returned 200)' "$out" \
  || die "A inherited FAILED=7" "the passing run no longer prints its CONNECTED verdict" "$out"
absent 'NOT CONNECTED' "$out" || die "A inherited FAILED=7" "an inherited FAILED=7 still produced NOT CONNECTED" "$out"
absent '(7)' "$out" || die "A inherited FAILED=7" "the inherited count leaked into a row" "$out"
printf '  PASS  A inherited FAILED=7 — the all-PASS run still reports CONNECTED, exit 0\n'

# ---- arm B: an unset HOME costs neither the verdict nor the remedies -----------------------------
# No client on PATH, so the run cannot read the node's identity: it must answer UNVERIFIED (3) with
# the two remedy lines, and the remedies must be the NODE's paths (printed as ~) rather than a crash.
run_check "$SCRIPT" off unset
[ "$rc" -eq 3 ] || die "B unset HOME" "exit $rc, expected 3" "$out"
presents_once 'CRIER: UNVERIFIED — cf300-node at http://crier.invalid:8767: the inbox route returned 200, but this host could not read' "$out" \
  || die "B unset HOME" "no single UNVERIFIED verdict line" "$out"
presents_once '        bearer were not exercised. Install ~/.node/agent.key and ~/.node/auth/crier.token' "$out" \
  || die "B unset HOME" "the install remedy line is absent or repeated" "$out"
presents_once '        and stage the bus worker, then re-run --check.' "$out" \
  || die "B unset HOME" "the second remedy line is absent or repeated" "$out"
presents_once "  ..    HOME unset on this host — both paths above are the NODE's, printed as ~ (CF-300)" "$out" \
  || die "B unset HOME" "the HOME fallback was not named as a row" "$out"
absent 'unbound variable' "$out" || die "B unset HOME" "the run still dies on an unset HOME" "$out"
printf '  PASS  B unset HOME — UNVERIFIED, exit 3, both remedies intact and the fallback named\n'

# the fallback is a FALLBACK: with HOME set the same two lines name it absolutely, so the default is
# not silently replacing a value the operator already has.
run_check "$SCRIPT" off set
[ "$rc" -eq 3 ] || die "B HOME set" "exit $rc, expected 3" "$out"
presents_once "        bearer were not exercised. Install $tmpd/home/.node/agent.key and $tmpd/home/.node/auth/crier.token" "$out" \
  || die "B HOME set" "the remedy no longer renders the caller's HOME" "$out"
absent 'HOME unset on this host' "$out" || die "B HOME set" "the unset-HOME rows printed on a HOME-set run" "$out"
printf '  PASS  B HOME set — the same remedies render the caller'"'"'s HOME absolutely\n'

# ---- arm C: a missing client is named as such, and the row is not vacuous -------------------------
presents_once '  WARN  identity — no bunker client on PATH — $HOME/.node/crier.json cannot be read from the node' "$out" \
  || die "C missing client" "the absent client is not named" "$out"
# sensitivity: put a client on PATH whose node identity disagrees. The missing-client row must vanish
# and the leg must report what it actually measured, so arm C cannot pass on an empty output.
NODE_HOME="$tmpd/other"
run_check "$SCRIPT" on set ""
NODE_HOME="$tmpd/node"
absent 'no bunker client on PATH' "$out" || die "C sensitivity" "the missing-client row printed with a client on PATH" "$out"
presents_once '  FAIL  identity — node points elsewhere: {"agent":"cf300-node","project":"demo","url":"http://elsewhere.invalid:1"}' "$out" \
  || die "C sensitivity" "the disagreeing identity was not reported" "$out"
printf '  PASS  C missing client — named as missing, and the row changes when a client is present\n'

# ---- arm D: the falsifiers ----------------------------------------------------------------------
# D1 — remove the FAILED initialisation. The copy falls back to lib.sh's `${FAILED:-0}`, which is the
# pre-fix state; arm A's inherited-FAILED run must now answer NOT CONNECTED (7) and exit non-zero.
cp "$SCRIPT" "$tmpd/red/no-failed-init.sh"
cp "$ROOT/scripts/lib.sh" "$tmpd/red/lib.sh"
chmod +x "$tmpd/red/no-failed-init.sh"
sed 's/^FAILED=0 WARNED=0$/# CF-300 falsifier: the counter initialisation was removed here/' \
  "$tmpd/red/no-failed-init.sh" > "$tmpd/red/no-failed-init.patched"
mv "$tmpd/red/no-failed-init.patched" "$tmpd/red/no-failed-init.sh"
[ "$(grep -c '^FAILED=0 WARNED=0$' "$tmpd/red/no-failed-init.sh")" = 0 ] \
  || die "D1 falsifier" "the sed did not remove the counter initialisation"
[ "$(grep -c 'falsifier: the counter initialisation was removed' "$tmpd/red/no-failed-init.sh")" = 1 ] \
  || die "D1 falsifier" "the mutation marker is absent"
run_check "$tmpd/red/no-failed-init.sh" on set "FAILED=7"
[ "$rc" -ne 0 ] || die "D1 falsifier" "exit $rc — the pre-fix copy still answered the inherited count with success" "$out"
presents_once 'CRIER: NOT CONNECTED (7)' "$out" \
  || die "D1 falsifier" "the pre-fix copy did not flip the verdict to NOT CONNECTED (7)" "$out"
printf '  PASS  D1 falsifier — without the initialisation an inherited FAILED=7 flips the verdict (red)\n'

# D2 — remove the HOME default. `REMEDY_HOME="${HOME}"` is the pre-fix read: under `set -u` an unset
# HOME aborts at that line, so the run loses the verdict and both remedies.
cp "$SCRIPT" "$tmpd/red/no-home-default.sh"
chmod +x "$tmpd/red/no-home-default.sh"
sed 's|REMEDY_HOME="${HOME-}"|REMEDY_HOME="${HOME}"|' "$tmpd/red/no-home-default.sh" > "$tmpd/red/no-home-default.patched"
mv "$tmpd/red/no-home-default.patched" "$tmpd/red/no-home-default.sh"
[ "$(grep -c 'REMEDY_HOME="${HOME}"' "$tmpd/red/no-home-default.sh")" = 1 ] \
  || die "D2 falsifier" "the sed did not replace the default with the bare read"
[ "$(grep -c 'REMEDY_HOME="${HOME-}"' "$tmpd/red/no-home-default.sh")" = 0 ] \
  || die "D2 falsifier" "the default is still present after the mutation"
run_check "$tmpd/red/no-home-default.sh" off unset
[ "$rc" -ne 3 ] || die "D2 falsifier" "exit 3 — the pre-fix copy still reached its verdict with HOME unset" "$out"
absent 'CRIER: UNVERIFIED' "$out" || die "D2 falsifier" "the pre-fix copy still printed a verdict" "$out"
absent 'bearer were not exercised' "$out" || die "D2 falsifier" "the pre-fix copy still printed the remedies" "$out"
printf '%s\n' "$out" | grep -Fq 'HOME' || die "D2 falsifier" "the pre-fix copy failed for an unrelated reason" "$out"
printf '  PASS  D2 falsifier — without the default an unset HOME loses the verdict and the remedies (red)\n'

printf 'CF-300 PASS\n'
