#!/usr/bin/env bash
# selftest.sh — prove the checks in this repo can FAIL. A green that cannot go red is decoration.
set -uo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
. "$HERE/scripts/lib.sh"

# PERF-018: the fixtures below isolate with `env -i`, which also scrubs XDG_CACHE_HOME and
# XDG_DATA_HOME — so a throwaway HOME re-provisions the ~230 MB JS toolchain (8-11 s per fixture)
# instead of reading a cache. Let the toolchain CACHE cross the isolation boundary; HOME stays a
# throwaway dir, so a home-cleanliness assertion sees a stricter fixture, not a looser one. A
# cache root that cannot be created (a read-only TMPDIR) leaves the passthrough empty, which the
# XDG convention reads as unset, so the gate degrades to today's per-fixture provision rather than
# aborting.
CF_TOOLCHAIN_CACHE="${CF_TOOLCHAIN_CACHE:-${TMPDIR:-/tmp}/cf-toolchain-cache}"
if mkdir -p "$CF_TOOLCHAIN_CACHE/xdg-cache" "$CF_TOOLCHAIN_CACHE/xdg-data" 2>/dev/null; then
  export CF_TOOLCHAIN_CACHE
else
  CF_TOOLCHAIN_CACHE=""
fi

fails=0
finished=0
selftest_section="startup"
selftest_last_command="initialization"
finish() {
  local rc="${1:-1}"
  local count="${fails:-0}"
  [ "$finished" -eq 1 ] && return
  finished=1
  trap - EXIT
  if [ "$rc" -eq 0 ]; then
    say "SELFTEST: PASS"
    say "EXIT=0"
    exit 0
  fi
  # An unexpected abort is itself one attributable failure, even when no named
  # row had a chance to run. This keeps AGENTS.md rule 2 visible to pollers.
  [ "$count" -gt 0 ] || count=1
  # CF-510: name every arm the count is made of, immediately before the tally, so a red is
  # attributable from the LAST lines of the log instead of a diff of the whole run.
  selftest_report_failures "$count"
  say "SELFTEST: FAIL ($count)"
  say "EXIT=1"
  exit 1
}
# Record the command before it runs. The section headings are ordinary `say`
# calls, so the DEBUG trap can keep the section state in one place without
# requiring every future section to remember a second bookkeeping call.
selftest_debug_trap() {
  local command="$BASH_COMMAND"
  selftest_last_command="$command"
  if [[ "$command" == say\ \"[0-9]* ]]; then
    selftest_section="${command#say \"}"
    selftest_section="${selftest_section%\"}"
  fi
}
trap selftest_debug_trap DEBUG
# Keep an unexpected top-level abort observable to pollers too. Subshells run
# fixture commands and must not append a suite sentinel to captured output.
selftest_exit_trap() {
  local rc=$?
  [ "${BASH_SUBSHELL:-0}" -eq 0 ] || return
  if [ "$finished" -eq 0 ]; then
    say "SELFTEST: ABORT section=${selftest_section:-<none>} command=${selftest_last_command:-<none>} rc=$rc"
    [ "${fails:-0}" -gt 0 ] || fails=1
    finish 1
  fi
  return "$rc"
}
trap selftest_exit_trap EXIT
t() { if eval "$2" >/dev/null 2>&1; then say "  PASS  $1"; else say "  FAIL  $1"; selftest_fail; fi; }

# CF-510: the tally must NAME the arms that make up n. `fails` and the names are ONE
# accounting — every increment is a selftest_fail() call, and it records the `  FAIL  ` row the
# arm just printed in THIS shell (a fixture's captured output cannot pose as an arm). An
# increment that printed no row is still recorded, with the live section and the command that
# failed, because a red nobody can attribute is the defect. Run A of this row ended
# `SELFTEST: FAIL (2)` and the two arms were only findable by diffing a 950-line log.
selftest_fail_arms=()
selftest_pending_fail=""
# The name rides on the row the arm prints, so it is captured where it is printed instead of
# restated at 495 call sites that could drift from it. `say` in scripts/lib.sh is exactly one
# printf; this keeps that byte-identical output and adds no other effect.
say() {
  local line="$*"
  case "$line" in
    "  FAIL  "*) selftest_pending_fail="${line#  FAIL  }" ;;
    "  PASS  "*|"  WARN  "*|"  ..    "*) selftest_pending_fail="" ;;
  esac
  printf '%s\n' "$line"
}
selftest_fail() {
  local name="${selftest_pending_fail}"
  selftest_pending_fail=""
  [ -n "$name" ] || name="counted with no FAIL row (last command: ${selftest_last_command:-<none>})"
  selftest_fail_arms+=("${selftest_section:-<none>}|${name}")
  fails=$(( fails + 1 ))
}
# "<n>. heading" -> "<n>"; an unnumbered heading is carried whole, so a row never names a
# section it was not in.
selftest_section_label() {
  case "${1:-<none>}" in
    [0-9]*) printf '%s' "${1%%.*}" ;;
    *) printf '%s' "${1:-<none>}" ;;
  esac
}
# One line per counted failure, printed before the tally: `section=<n>  <arm label>`. The
# gap rows keep the invariant exact — a count of n always comes with n naming lines, including
# the abort path that bumps an empty tally to 1.
selftest_report_failures() {
  local count="${1:-0}" gap arm
  local recorded="${#selftest_fail_arms[@]}"
  [ "$count" -gt 0 ] || return 0   # a green tally names nothing, even if names were recorded earlier
  say "SELFTEST: failing arms ($count):"
  for arm in "${selftest_fail_arms[@]}"; do
    say "FAIL ARM  section=$(selftest_section_label "${arm%%|*}")  ${arm#*|}"
  done
  gap=$((count - recorded))
  while [ "$gap" -gt 0 ]; do
    say "FAIL ARM  section=$(selftest_section_label "${selftest_section:-<none>}")  counted with no FAIL row (last command: ${selftest_last_command:-<none>})"
    gap=$((gap - 1))
  done
}

# CF-503: a fixture root must be a REAL, absolute directory. `mktemp -d` returns an EMPTY string
# when TMPDIR is unusable (the lane case: `TMPDIR=$PWD/.tmp` with no `.tmp`, so mktemp prints
# "failed to create directory ... No such file or directory" and nothing else), and a fixture that
# then derives its paths from that empty string addresses the CURRENT directory — the checkout
# root. That is exactly how `published/ red/ zero/` (plus the other CF-114 arms and `expected`)
# were found sitting untracked in this repository: `Path("")` is `.`, so `fixture / "red"` became
# `./red`. Print nothing when the root is unusable and let the caller fail closed, so an unusable
# TMPDIR costs one named row instead of a fixture tree inside the repository.
# A root BELOW the checkout is legitimate — that is what `TMPDIR=$PWD/.tmp` produces and what the
# CF-501 ceiling fixtures rely on — so only the checkout root itself is refused.
fixture_root() {
  local dir real
  dir=$(mktemp -d 2>/dev/null) || return 1
  [ -n "$dir" ] && [ -d "$dir" ] || return 1
  case "$dir" in /*) ;; *) return 1 ;; esac
  real=$(cd "$dir" && pwd -P) || return 1
  [ "$real" = "$HERE" ] && return 1
  printf '%s\n' "$dir"
}

# BEGIN cf162-bus-verification
cf162_section() {
say "81. verifier certifies the node's bus from the node (CF-162)"
  local d source out rc arm
  d=$(fixture_root) || { say "  FAIL  CF-162 fixture root"; selftest_fail; return; }
  mkdir -p "$d/bin" "$d/home/.node" "$d/scripts"
  cp -R "$HERE/scripts/." "$d/scripts/"
  source="${CF162_VERIFY_SOURCE:-$HERE/scripts/verify-node.sh}"
  cp "$source" "$d/scripts/verify-node.sh"
  chmod +x "$d/scripts/verify-node.sh"
  printf '%s\n' '#!/usr/bin/env bash' \
    'case "$1" in' '  info|cp) exit 0 ;;' '  exec)' \
    '    case "$*" in *NODE_PROJECT=*|*node-scripts*|*node-bus-worker.py*) exit 0 ;; esac' \
    '    args=("$@"); i=0; while [ "$i" -lt "${#args[@]}" ]; do case "${args[$i]}" in bash|sh) break ;; esac; i=$((i+1)); done' \
    '    [ "$i" -lt "${#args[@]}" ] || exit 98' \
    '    body="${args[$((i+2))]:-}"; rest=("${args[@]:$((i+3))}")' \
    '    case "$body" in "hostname -I") printf "192.0.2.10\n" ;; *) HOME="$CF162_HOME" exec /bin/bash -c "$body" "${rest[@]}" ;; esac ;;' \
    '  *) exit 99 ;;' 'esac' > "$d/bin/bunker"
  printf '%s\n' '#!/usr/bin/env bash' \
    'out=; url=; while [ "$#" -gt 0 ]; do case "$1" in -o) out="$2"; shift 2 ;; *) url="$1"; shift ;; esac; done' \
    'case "$url" in http://127.0.0.1:8767/health|http://crier.example:8767/health) code="$CF162_CODE"; printf "%s\n" "$url" >> "$CF162_CALLS" ;; */api/status) code=200 ;; */api/system/stats) code=401 ;; *) code=000 ;; esac' \
    '[ -z "$out" ] || [ "$out" = /dev/null ] || printf "%s" "{\"auth_required\":true}" > "$out"' \
    'printf "%s" "$code"; [ "$code" != 000 ]' > "$d/bin/curl"
  chmod +x "$d/bin/bunker" "$d/bin/curl"
  # The unrelated freshness and seed legs are isolated; the actual verifier and consumer run unchanged.
  printf '%s\n' 'import sys' 'print("  PASS  freshness — fixture", file=sys.stderr)' > "$d/scripts/node_freshness.py"
  printf '%s\n' 'import sys' 'print("  PASS  seed_drift — fixture", file=sys.stderr)' > "$d/scripts/node_seed_drift.py"
  printf '%s\n' '#!/bin/sh' 'echo fixture-1' > "$d/bin/fixture-harness"
  chmod +x "$d/bin/fixture-harness"
  printf '{"bus":{"base":"http://crier.example:8767"},"harness":{"name":"fixture-harness","version":"fixture-1","binary":"%s"}}\n' "$d/bin/fixture-harness" > "$d/home/.node/node.json"
  cf162_run() {
    env -i PATH="$d/bin:$PATH" HOME="$d/home" \
      CF162_HOME="$d/home" CF162_CODE="$1" CF162_CALLS="$d/calls" \
      BUNKER_SERVER=fixture CRIER_URL=http://crier.example:8767 \
      /bin/bash "${@:2}" 2>&1
  }
  # Immutable original verifier: use the same fixture, not a simulation of the bug.
  if git -C "$HERE" show c70c3cf9:scripts/verify-node.sh > "$d/scripts/cf162-before.sh"; then
    : > "$d/calls"
    out=$(cf162_run 000 "$d/scripts/cf162-before.sh" --agent fixture); rc=$?
    if [ "$rc" -eq 0 ] && [[ "$out" == *'VERIFY: PASS'* ]] \
      && [[ "$out" != *bus* ]] && [[ "$out" != *crier* ]] && [ ! -s "$d/calls" ]; then
      say "  PASS  CF-162 pre-fix: exit 0, VERIFY: PASS, no bus/criteria measurement"
      printf '%s\n' "$out"
    else
      say "  FAIL  CF-162 pre-fix control did not reproduce false certification (exit $rc)"; selftest_fail
      printf '%s\n' "$out"
    fi
  else
    say "  FAIL  CF-162 pre-fix source unavailable"; selftest_fail
  fi
  : > "$d/calls"
  out=$(cf162_run 000 "$d/scripts/verify-node.sh" --agent fixture); rc=$?
  if [ "$rc" -eq 1 ] && [[ "$out" == *'  FAIL  bus_unreachable'*000* ]] \
    && [[ "$out" == *'VERIFY: FAIL'* ]] && [ -s "$d/calls" ]; then
    say "  PASS  CF-162 unreachable bus: named FAIL with 000, exit $rc"
    printf '%s\n' "$out"
  else
    say "  FAIL  CF-162 unreachable bus was certified or not measured (exit $rc)"; selftest_fail
    printf '%s\n' "$out"
  fi
  printf '{"bus":{"base":"http://127.0.0.1:8767"},"harness":{"name":"fixture-harness","version":"fixture-1","binary":"%s"}}\n' "$d/bin/fixture-harness" > "$d/home/.node/node.json"
  : > "$d/calls"
  out=$(cf162_run 200 "$d/scripts/verify-node.sh" --agent fixture); rc=$?
  if [ "$rc" -eq 0 ] && [[ "$out" == *'  PASS  bus_reachable'*200* ]] \
    && [[ "$out" == *'VERIFY: PASS'* ]] && [ -s "$d/calls" ]; then
    say "  PASS  CF-162 reachable bus: measured 200, VERIFY: PASS, exit $rc"
    printf '%s\n' "$out"
  else
    say "  FAIL  CF-162 reachable bus did not verify (exit $rc)"; selftest_fail
    printf '%s\n' "$out"
  fi
  mv "$d/home/.node/node.json" "$d/manifest"
  out=$(cf162_run 200 "$d/scripts/verify-node.sh" --agent fixture); rc=$?
  if [ "$rc" -ne 0 ] && [[ "$out" == *'  FAIL  bus_manifest'* ]] && [[ "$out" != *'VERIFY: PASS'* ]]; then
    say "  PASS  CF-162 absent manifest fails closed"
  else
    say "  FAIL  CF-162 absent manifest was not refused (exit $rc)"; selftest_fail
    printf '%s\n' "$out"
  fi
  mv "$d/manifest" "$d/home/.node/node.json"
  out=$(cf162_run 000 "$d/scripts/node-create.sh" --project fixture --agent fixture --harness hermes); rc=$?
  if [ "$rc" -eq 1 ] && [[ "$out" == *'  FAIL  bus_unreachable'*000* ]] \
    && [[ "$out" == *'NODE INCOMPLETE'* ]] && [[ "$out" != *'NODE CREATED:'* ]]; then
    say "  PASS  CF-162 node-create refuses red bus verification, exit $rc"
    printf '%s\n' "$out"
  else
    say "  FAIL  CF-162 node-create admitted red bus verification (exit $rc)"; selftest_fail
    printf '%s\n' "$out"
  fi
  unset -f cf162_run
  rm -rf "$d"
}
# A focused mode allows the hermetic section to run without unrelated networked suite legs.
if [ "${CF162_ONLY:-0}" = 1 ]; then cf162_section; [ "$fails" -eq 0 ] && finish 0 || finish 1; fi
# END cf162-bus-verification

# ch:trace row=CF-443 spec=docs/handbook/OUTLINE.md#M4-board wave=none:serial test=docs/audits/cf443-selftest-abort-proof.sh doc=docs/audits/cf443-selftest-abort-proof.md evidence=docs/audits/cf443-selftest-abort-proof.md witness=none:local-hermetic-fixture verdict=none:foreman-runs-and-judges commit=none:worker-commit memory=none:foreman-closeout

say "1. every script parses"
for f in "$HERE"/scripts/*.sh "$HERE"/scripts/harness/*.sh "$HERE"/tests/*.sh; do
  bash -n "$f" && say "  PASS  bash -n $(basename "$f")" || { say "  FAIL  bash -n $f"; selftest_fail; }
done

say "2. the node checker FAILS on an empty PATH"
if bash "$HERE/tests/test_cf298_missing_lib.sh"; then
  say "  PASS  CF-298 missing library fails closed"
else
  say "  FAIL  CF-298 missing library fixture"; selftest_fail
fi
if bash "$HERE/tests/test_cf261_missing_lib.sh"; then
  say "  PASS  CF-261 missing library fails closed"
else
  say "  FAIL  CF-261 missing library fixture"; selftest_fail
fi
if bash "$HERE/tests/test_cf366_destroy_revocation.sh"; then
  say "  PASS  CF-366 destroy revocation + residue fixture"
else
  say "  FAIL  CF-366 destroy revocation fixture"; selftest_fail
fi
# CF-262: every path-valued CLI flag expands a leading ~/ before the value is used. The two that
# did not (--config, --node-env-file) handed the literal string to load_config and to the inputs /
# env_profile rows, so a "~/" profile read as an unreadable file. The fixture prints nothing on
# success but its own PASS lines, so the detail is held for the failing case.
if cf262_out=$(bash "$HERE/tests/test_cf262_tilde_paths.sh" 2>&1); then
  say "  PASS  CF-262 tilde path flags expand ($(printf '%s\n' "$cf262_out" | grep -c '^  PASS  ') arm(s))"
else
  say "  FAIL  CF-262 tilde path flags fixture"; printf '%s\n' "$cf262_out"; selftest_fail
fi
out=$(env -i PATH=/nonexistent HOME="$HOME" NODE_PROJECT=t /bin/bash "$HERE/scripts/project-node.sh" --check 2>&1); rc=$?
[ "$rc" -ne 0 ] && say "  PASS  empty PATH -> exit $rc" || { say "  FAIL  empty PATH reported success"; selftest_fail; }
# The rows must be REAL named checks, not a bootstrap crash that happens to contain
# the substring FAIL (CF-005 AC2: "FAILED: unbound variable" is not a FAIL row).
if printf '%s' "$out" | grep -q 'unbound variable'; then
  say "  FAIL  report is a bootstrap crash, not named FAIL rows"; selftest_fail
elif printf '%s' "$out" | grep -Eq '^  FAIL  tool:'; then
  say "  PASS  report contains named FAIL rows"
else
  say "  FAIL  no FAIL rows"; selftest_fail
fi

say "3. unreachable Crier reports one HTTP status code"
tmpd=$(mktemp -d)
cat > "$tmpd/curl" <<'EOF'
#!/usr/bin/env bash
printf '000'
exit 7
EOF
chmod +x "$tmpd/curl"
# The row under test is layer 00's `reach:` FAIL — one row per unreachable URL, not two.
# PERF-013: a full run (base/harness/bus/repo) costs several times the CPU of the row it
# proves here, so the fixture runs only that layer.
out=$(env PATH="$tmpd:$PATH" HOME="$tmpd/fakeroot" NODE_PROJECT=demo CRIER_URL=http://closed.test:8767 \
  /bin/bash "$HERE/scripts/project-node.sh" --check --project demo --layers 00 2>&1); rc=$?
expected='  FAIL  reach:http://closed.test:8767/health — -> 000'
if [ "$rc" -ne 0 ] && [ "$(printf '%s\n' "$out" | grep -Fxc -- "$expected")" = 1 ]; then
  say "  PASS  unreachable URL -> one 000 status"
else
  say "  FAIL  unreachable URL status was duplicated or missing"; selftest_fail
fi
rm -rf "$tmpd"

# ch:trace row=CF-034 spec=README.md#status wave=none:serial test=tests/selftest.sh::clone-error-classification doc=README.md prompt=prompts/readme.md evidence=tests/selftest.sh::clone-error-classification witness=none:local-fixture verdict=none:open-finding commit=none:self-referential-hash memory=none:unresolved-namespace
say "4. clone errors distinguish missing refs from repository access"
# Both arms assert the classification of a layer-40 `repo_clone` row; no other layer can
# change that verdict, so each runs only layer 40 (PERF-013).
tmpd=$(mktemp -d)
git init -q -b trunk "$tmpd/work"
git -C "$tmpd/work" config user.email fixture@example.invalid
git -C "$tmpd/work" config user.name fixture
echo fixture > "$tmpd/work/README"
git -C "$tmpd/work" add README
git -C "$tmpd/work" commit -qm fixture
git clone -q --bare "$tmpd/work" "$tmpd/origin.git"
missing_ref=$(env HOME="$tmpd/missing-home" NODE_PROJECT=demo \
  /bin/bash "$HERE/scripts/project-node.sh" --apply --project demo --harness fixture \
  --repo "file://$tmpd/origin.git" --layers 40 2>&1); rc=$?
expected="  FAIL  repo_clone — ref 'main' was not found; pass --ref <branch-or-tag>"
if [ "$rc" -ne 0 ] && [ "$(printf '%s\n' "$missing_ref" | grep -Fxc -- "$expected")" = 1 ] \
  && ! printf '%s\n' "$missing_ref" | grep -Fq 'private repos need a deploy key'; then
  say "  PASS  missing ref names main and --ref without a private-repo hint"
else
  say "  FAIL  missing ref was not distinguished from repository access"; selftest_fail
fi
mkdir "$tmpd/bin"
cat > "$tmpd/bin/git" <<'EOF'
#!/usr/bin/env bash
case "$1" in
  clone|ls-remote)
    echo 'fatal: Authentication required for fixture' >&2
    exit 128
    ;;
  *) exec "${REAL_GIT:?}" "$@" ;;
esac
EOF
chmod +x "$tmpd/bin/git"
private_repo=$(env PATH="$tmpd/bin:$PATH" REAL_GIT="$(command -v git)" HOME="$tmpd/private-home" NODE_PROJECT=demo \
  /bin/bash "$HERE/scripts/project-node.sh" --apply --project demo --harness fixture \
  --repo https://private.fixture.invalid/repo.git --layers 40 2>&1); rc=$?
if [ "$rc" -ne 0 ] && printf '%s\n' "$private_repo" | grep -Fq 'private repos need a deploy key'; then
  say "  PASS  repository access failure retains deploy-key hint"
else
  say "  FAIL  repository access failure lost deploy-key hint"; selftest_fail
fi
rm -rf "$tmpd"

# CF-039 resolved-ref-clone-failure: exercise the real node script with local git only.
# BEGIN resolved-ref-clone-failure
say "4b. clone failure after successful ref resolution is not an access failure"
tmpd=$(mktemp -d)
mkdir "$tmpd/bin"
cat > "$tmpd/bin/git" <<'EOF'
#!/usr/bin/env bash
case "$1" in
  clone)
    [ "$#" -eq 7 ] && [ "$2" = --depth ] && [ "$3" = 1 ] \
      && [ "$4" = --branch ] && [ "$5" = main ] && [ "$6" = "${FIXTURE_REPO:?}" ] || exit 99
    "${REAL_GIT:?}" ls-remote --exit-code "$6" refs/heads/main refs/tags/main >/dev/null || exit 99
    printf '%s\n' 'clone: refs/heads/main resolved; refusing clone' >> "${FIXTURE_LOG:?}"
    echo 'fatal: fixture checkout write failed' >&2
    exit 128
    ;;
  ls-remote)
    [ "$#" -eq 5 ] && [ "$2" = --exit-code ] && [ "$3" = "${FIXTURE_REPO:?}" ] \
      && [ "$4" = refs/heads/main ] && [ "$5" = refs/tags/main ] || exit 99
    "${REAL_GIT:?}" "$@" || exit 99
    printf '%s\n' 'ls-remote: refs/heads/main refs/tags/main resolved' >> "${FIXTURE_LOG:?}"
    ;;
  *) exec "${REAL_GIT:?}" "$@" ;;
esac
EOF
chmod +x "$tmpd/bin/git"
git init -q -b main "$tmpd/work"
git -C "$tmpd/work" config user.email fixture@example.invalid
git -C "$tmpd/work" config user.name fixture
echo fixture > "$tmpd/work/README"
git -C "$tmpd/work" add README
git -C "$tmpd/work" commit -qm fixture
resolved_ref=$(env PATH="$tmpd/bin:$PATH" REAL_GIT="$(command -v git)" \
  FIXTURE_REPO="file://$tmpd/work" FIXTURE_LOG="$tmpd/git.log" \
  HOME="$tmpd/resolved-home" NODE_PROJECT=demo CRIER_URL= \
  /bin/bash "$HERE/scripts/project-node.sh" --apply --project demo --harness fixture \
  --repo "file://$tmpd/work" --ref main --layers 40 2>&1); rc=$?
expected="  FAIL  repo_clone — fatal: fixture checkout write failed (clone failed after ref 'main' resolved)"
expected_calls=$(printf '%s\n' 'clone: refs/heads/main resolved; refusing clone' \
  'ls-remote: refs/heads/main refs/tags/main resolved')
if [ "$rc" -ne 0 ] && [ "$(printf '%s\n' "$resolved_ref" | grep -Fxc -- "$expected")" = 1 ] \
  && [ "$(cat "$tmpd/git.log" 2>/dev/null)" = "$expected_calls" ] \
  && ! printf '%s\n' "$resolved_ref" | grep -Fq "ref 'main' was not found" \
  && ! printf '%s\n' "$resolved_ref" | grep -Fq 'private repos need a deploy key'; then
  say "  PASS  resolved main clone failure names the ref without missing-ref or private-repo hints"
else
  say "  FAIL  resolved-ref clone failure was misclassified"; selftest_fail
  printf '%s\n' "$resolved_ref" | grep -F 'repo_clone'
fi
rm -rf "$tmpd"
# END resolved-ref-clone-failure

say "5. fetch_verified refuses a wrong digest"
tmpd=$(mktemp -d); echo hello > "$tmpd/src"
want=$(sha256sum "$tmpd/src" | cut -d' ' -f1)
fetch_verified "file://$tmpd/src" "$tmpd/out" "$want" && say "  PASS  correct digest accepted" || { say "  FAIL  correct digest refused"; selftest_fail; }
fetch_verified "file://$tmpd/src" "$tmpd/out2" "0000000000000000000000000000000000000000000000000000000000000000" \
  && { say "  FAIL  wrong digest accepted"; selftest_fail; } || say "  PASS  wrong digest refused"
# CF-280 red-proof: revert fetch_verified to the pre-fix body (an unchecked `mkdir -p`/`mv` followed
# by `chmod ... || true`) and BOTH arms below go RED — the positive arm sees exit 0 (the chmod's
# status) and the caller arm prints no `go:download` FAIL row. They are regression arms, not
# decoration. The destination's parent is a regular FILE, so `mkdir -p` fails with ENOTDIR for root
# and non-root alike (0555 permissions are not used here: root ignores them).
: > "$tmpd/blocker"
fetch_rc=0
fetch_verified "file://$tmpd/src" "$tmpd/blocker/bin" "$want" >/dev/null 2>&1 || fetch_rc=$?
if [ "$fetch_rc" -ne 0 ] && [ ! -e "$tmpd/blocker/bin" ]; then
  say "  PASS  uncreatable destination -> fetch_verified exit $fetch_rc, no artifact installed"
else
  say "  FAIL  uncreatable destination was reported as a verified install (exit $fetch_rc)"; selftest_fail
fi
# The caller arm proves the failure is SURFACED, not silent: it mirrors the install-go.sh branch
# (`fetch_verified ... || bad "go:download" ...`) and asserts the ROW, not the substring FAIL — a
# shell death also prints FAIL and would fake a pass. `bad` returns the status of its own printf, so
# the fixture states `exit 1` rather than inheriting that 0.
cat > "$tmpd/caller.sh" <<'EOF'
#!/usr/bin/env bash
set -uo pipefail
. "$1"
fetch_verified "$2" "$3" "$4" || { bad "go:download" "verified download did not install to $3"; exit 1; }
EOF
caller_out=$(bash "$tmpd/caller.sh" "$HERE/scripts/lib.sh" "file://$tmpd/src" "$tmpd/blocker/bin" "$want" 2>&1)
caller_rc=$?
caller_rows=$(printf '%s\n' "$caller_out" | grep -Ec '^  FAIL  go:download' || true)
if [ "$caller_rc" -ne 0 ] && [ "$caller_rows" = 1 ]; then
  say "  PASS  caller surfaced the failed install: 1 '^  FAIL  go:download' row, fixture exit $caller_rc"
else
  say "  FAIL  caller did not surface the failed install (exit $caller_rc, $caller_rows go:download row(s))"; selftest_fail
fi

# BEGIN cf282-preflight
# Exercise the real mode dispatch with a controlled check/apply: no host is touched. The
# subshell probe separately pins bad's status (a parent cannot inherit its variable changes).
cf282="$tmpd/cf282"
mkdir -p "$cf282"
{
  printf '%s\n' '#!/usr/bin/env bash' 'set -u' '. "$1"' 'MODE=apply' \
    'check() { bad preflight "fixture failure"; [ "$FAILED" -eq 0 ]; }' \
    'apply() { verdict "BUNKER INCOMPLETE" action; }'
  awk '/^case "\$MODE" in$/ { copy=1 } copy { print }' "$HERE/scripts/bunker-provision.sh"
} > "$cf282/dispatch.sh"
cf282_out=$(bash "$cf282/dispatch.sh" "$HERE/scripts/lib.sh" 2>&1); cf282_rc=$?
cf282_rows=$(printf '%s\n' "$cf282_out" | grep -c '^  FAIL  preflight — fixture failure$' || true)
cf282_subshell_out=$(bash -c '. "$1"; ( bad preflight "subshell fixture" )' _ "$HERE/scripts/lib.sh" 2>&1); cf282_subshell_rc=$?
cf282_subshell_rows=$(printf '%s\n' "$cf282_subshell_out" | grep -c '^  FAIL  preflight — subshell fixture$' || true)
if [ "$cf282_rc" -ne 0 ] && [ "$cf282_rows" -eq 1 ] \
  && printf '%s\n' "$cf282_out" | grep -Fq 'BUNKER INCOMPLETE: FAIL (1)' \
  && [ "$cf282_subshell_rc" -ne 0 ] && [ "$cf282_subshell_rows" -eq 1 ]; then
  say "  PASS  CF-282 preflight failure counted once and subshell bad returns non-zero"
else
  say "  FAIL  CF-282 preflight failure/count or subshell bad status (dispatch=$cf282_rc rows=$cf282_rows subshell=$cf282_subshell_rc rows=$cf282_subshell_rows)"; selftest_fail
fi
# END cf282-preflight

# BEGIN cf281-have-absence
# CF-281: have() could not report absence. Its body ended in `|| true`, so the exit status was
# `true`'s whether the tool existed or not: `b=$(have bunker) || { … }` could never fire, a bare
# `have timeout && tmo=timeout` was always true, and the empty substitution reached `"$b" spawn`
# as `: command not found` reported under someone else's row.
# The contract this arm owns: present -> exit 0 and the resolved path on stdout; absent -> non-zero
# and NOTHING on stdout (a message there would be executed as a path by `"$b" cp …`).
# Every library is sourced inside its own subshell, so the pre-fix copy below cannot redefine
# `have` for the rest of this suite.
have_absence_arm() {  # $1 = lib.sh path -> 0 when THAT library reports absence correctly
  local lib="$1" aout arc pout prc
  aout=$(. "$lib"; have cf281-no-such-tool-xyzzy); arc=$?
  pout=$(. "$lib"; have bash); prc=$?
  printf 'have() reports absence — absent: rc=%s stdout=%sB; present(bash): rc=%s stdout=%s\n' \
    "$arc" "${#aout}" "$prc" "${pout:-<empty>}"
  [ "$arc" -ne 0 ] && [ -z "$aout" ] && [ "$prc" -eq 0 ] && [ -n "$pout" ]
}
if have_out=$(have_absence_arm "$HERE/scripts/lib.sh"); then
  say "  PASS  $have_out"
else
  say "  FAIL  $have_out"; selftest_fail
fi
# The repaired caller, end to end: node-create.sh with the client off PATH prints ONE named FAIL row
# and no shell diagnostic. The fixture PATH is asserted to resolve no client — a host that had one
# in /usr/bin would make this arm vacuous.
nc_path="/usr/bin:/bin"
if PATH="$nc_path" command -v bunker >/dev/null 2>&1; then
  say "  FAIL  have() reports absence — caller: fixture PATH $nc_path still resolves bunker; the arm would prove nothing"; selftest_fail
else
  nc_out=$(env -i PATH="$nc_path" HOME="$tmpd/nc-home" CRIER_URL=http://crier.example:8767 BUNKER_SERVER=srv.example \
    /bin/bash "$HERE/scripts/node-create.sh" --project demo --repo git@git.example:demo/repo.git --harness hermes 2>&1); nc_rc=$?
  nc_rows=$(printf '%s\n' "$nc_out" | grep -Ec '^  FAIL  bunker_cli — ' || true)
  if [ "$nc_rc" -eq 1 ] && [ "${nc_rows:-0}" = 1 ] \
    && ! printf '%s\n' "$nc_out" | grep -Fq 'command not found' \
    && ! printf '%s\n' "$nc_out" | grep -Fq '  FAIL  spawn'; then
    say "  PASS  have() reports absence — caller: node-create.sh with the client off PATH -> 1 'FAIL bunker_cli' row, exit $nc_rc, no shell diagnostic"
  else
    say "  FAIL  have() reports absence — caller: node-create.sh with the client off PATH -> $nc_rows bunker_cli row(s), exit $nc_rc"; selftest_fail
    printf '%s\n' "$nc_out" | sed 's/^/    | /'
  fi
fi
# Red control: the SAME script against the pre-fix library must reproduce the misattribution, or this
# arm cannot discriminate. Taken from the base commit, so a revert of have() turns both arms red.
if git -C "$HERE" show 06adfa6:scripts/lib.sh > "$tmpd/pre-fix-lib.sh" 2>/dev/null; then
  pre_out=$(have_absence_arm "$tmpd/pre-fix-lib.sh"); pre_rc=$?
  if [ "$pre_rc" -ne 0 ] && printf '%s\n' "$pre_out" | grep -Fq 'absent: rc=0 stdout=0B'; then
    say "  PASS  have() reports absence — pre-fix control: 06adfa6:scripts/lib.sh answers rc=0 for an absent tool; the arm is falsifiable"
  else
    say "  FAIL  have() reports absence — pre-fix control did not reproduce the defect (exit $pre_rc): $pre_out"; selftest_fail
  fi
  cp -a "$HERE/scripts" "$tmpd/pre-fix-scripts"
  cp "$tmpd/pre-fix-lib.sh" "$tmpd/pre-fix-scripts/lib.sh"
  cf_out=$(env -i PATH="$nc_path" HOME="$tmpd/nc-home" CRIER_URL=http://crier.example:8767 BUNKER_SERVER=srv.example \
    /bin/bash "$tmpd/pre-fix-scripts/node-create.sh" --project demo --repo git@git.example:demo/repo.git --harness hermes 2>&1); cf_rc=$?
  if [ "$cf_rc" -eq 1 ] && printf '%s\n' "$cf_out" | grep -Fq '  FAIL  spawn' \
    && printf '%s\n' "$cf_out" | grep -Fq 'command not found' \
    && ! printf '%s\n' "$cf_out" | grep -Fq '  FAIL  bunker_cli'; then
    say "  PASS  have() reports absence — caller control: the pre-fix library reports the absent client as 'FAIL spawn — …: command not found', exit $cf_rc"
  else
    say "  FAIL  have() reports absence — caller control did not reproduce the pre-fix misreport (exit $cf_rc)"; selftest_fail
    printf '%s\n' "$cf_out" | sed 's/^/    | /'
  fi
else
  say "  FAIL  have() reports absence — pre-fix source unavailable (git show 06adfa6:scripts/lib.sh)"; selftest_fail
fi
# END cf281-have-absence
rm -rf "$tmpd"

say "6. no literal credential assignments"
if grep -rnE '^[A-Z_]*(API_KEY|TOKEN|SECRET)=[^$"[:space:]]' "$HERE"/scripts "$HERE"/specs "$HERE"/docs 2>/dev/null | grep -v 'example' | head -3 | grep -q .; then
  say "  FAIL  a literal credential assignment is in the tree"; selftest_fail
else
  say "  PASS  none found"
fi

# BEGIN tailnet-address-gate
# CF-378: this repository is PUBLIC, so a CGNAT/tailnet literal in a tracked file hands anyone who
# clones it a map of the fleet's control-plane topology. The gate grades every tracked file except
# two surfaces that are not this row's to rewrite:
#   .coding-hermes/board — append-only, foreman-owned;
#   .gitreins           — CF-050 owns stopping the publication of .gitreins/history/*/commit.patch
#                         and worktree.patch; those bundles republish whole patches, so they
#                         re-carry every literal any commit ever held (17 at HEAD b2d187f).
# It sits inside section 6 (the repo-wide literal scan, above) instead of a new numbered section,
# so arms_tree stays 55 and docs/ACCEPTANCE-PLAN.md needs no mapping row — the CF-374 precedent.
tailnet_re='100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.[0-9]+\.[0-9]+'
# $1 = repository root -> one <path>:<line>:<content> line per hit, board and .gitreins excluded.
tailnet_scan() {
  local root="$1" f
  while IFS= read -r -d '' f; do
    # -H is load-bearing: the loop grades one file per grep, and grep drops the filename prefix
    # when a single file is named — the FAIL row would then name a line number, not the file.
    grep -nHIE -e "$tailnet_re" -- "$root/$f" 2>/dev/null | sed -e "s|^$root/||"
  done < <(git -C "$root" ls-files -z -- . ':(exclude).coding-hermes/board' ':(exclude).gitreins')
  return 0
}
# $1 = root, $2 = label. One PASS row, or one FAIL row naming path:line. It never quotes the
# address itself: a gate that prints what it forbids republishes the class in every log it reds.
# A run that graded nothing is a FAIL, not a green (a gate whose empty case passes is decoration).
tailnet_verdict() {
  local root="$1" label="$2" hits files graded n
  graded=$(git -C "$root" ls-files -- . ':(exclude).coding-hermes/board' ':(exclude).gitreins' 2>/dev/null | grep -c . || true)
  hits=$(tailnet_scan "$root")
  if [ -z "$hits" ] && [ "${graded:-0}" -gt 0 ]; then
    say "  PASS  $label — 0 tailnet-address hits in $graded tracked file(s) outside .coding-hermes/board and .gitreins"
    return 0
  fi
  if [ -z "$hits" ]; then
    say "  FAIL  $label — 0 tracked file(s) graded at $root; the gate proved nothing"
    return 1
  fi
  n=$(printf '%s\n' "$hits" | cut -d: -f1 | sort -u | grep -c . || true)
  files=$(printf '%s\n' "$hits" | cut -d: -f1,2 | sort -u | tr '\n' ' ')
  say "  FAIL  $label — $n tracked file(s) publish a tailnet address at ${files% }; replace the literal with a <host> placeholder whose real value lives in the operator's own config"
  return 1
}
say "  section 6 tailnet-address (CF-378): no tracked file outside the board publishes a tailnet address"
tailnet_verdict "$HERE" 'tailnet-address' && : || selftest_fail
# Red proof: a seeded repository, so the gate grades the fixture the way it grades the tree (a
# fixture directory that is not a git index would grade 0 files and prove nothing). The literal is
# assembled from octet variables because this file is itself graded — writing the address here would
# put the class straight back. The second line is a subnet OUTSIDE the CGNAT range, so the arm shows
# the boundary and not just a hit.
tmpd=$(mktemp -d)
git init -q -b trunk "$tmpd/seed"
mkdir -p "$tmpd/seed/docs"
o1=100 o2=97 o3=236 o4=14 o5=63
printf '%s\n' '# seeded fixture — not part of the tree' '' \
  "crier bus: http://$o1.$o2.$o3.$o4:8767/inbox" \
  "near miss: http://$o1.$o5.7.7:8767 — outside the CGNAT range, must stay green" \
  > "$tmpd/seed/docs/seeded.md"
git -C "$tmpd/seed" add docs/seeded.md
out=$(tailnet_verdict "$tmpd/seed" 'tailnet-address' 2>&1); rc=$?
expected="  FAIL  tailnet-address — 1 tracked file(s) publish a tailnet address at docs/seeded.md:3; replace the literal with a <host> placeholder whose real value lives in the operator's own config"
if [ "$rc" -ne 0 ] && [ "$(printf '%s\n' "$out" | grep -Fxc -- "$expected")" = 1 ]; then
  say "  PASS  seeded fixture -> FAIL names docs/seeded.md:3; the out-of-range subnet stays green"
else
  say "  FAIL  seeded tailnet literal escaped the gate (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi
rm -rf "$tmpd"
# END tailnet-address-gate

# BEGIN github-app-refresh-gate
# CF-320: this script used to print a FAIL mode row and then rewrite the git credential store
# with that insecure token anyway, exit 0, and call the run "refreshed" on the strength of a
# substring in the minter's stdout. The arms below run the REAL script against a stub minter,
# each in its own mktemp -d: the script sources lib.sh from its own directory and execs
# $HERE/github-app-token.py, so the stub replaces the copied minter beside it. No network, no
# bunker, no real credential. Every arm asserts NAMED rows — a bootstrap crash that prints
# "unbound variable", or a bare FAIL, satisfies none of them.
gar_fixture() {  # gar_fixture <dir> — repo scripts tree plus a stub minter at <dir>/scripts
  mkdir -p "$1/scripts"
  cp -R "$HERE/scripts/." "$1/scripts/"
  cat > "$1/scripts/github-app-token.py" <<'PY'
import os, sys
mode = os.environ.get("CF_STUB_MODE", "mint")
if mode == "skip":
    print("  SKIP  token — fixture token is young, still valid")
    print("GITHUB APP TOKEN: SKIP — nothing to do")
    sys.exit(0)
dest = sys.argv[sys.argv.index("--out") + 1]
with open(dest, "w", encoding="utf-8") as fh:
    fh.write(os.environ.get("CF_STUB_TOKEN", "fixture-token") + "\n")
os.chmod(dest, 0o644 if mode == "bad-mode" else 0o600)
print("  PASS  token — written at mode %s (fixture minter)" % oct(os.stat(dest).st_mode & 0o777)[2:])
print("GITHUB APP TOKEN: PASS — minted a 3600s fixture token")
PY
  printf 'GITHUB_APP_ID=1\nGITHUB_APP_INSTALLATION_ID=1\n' > "$1/github-app.env"
  printf 'https://x-access-token:fixture-old\n' > "$1/git-credentials"
  chmod 600 "$1/git-credentials"
}
# (a) An insecure mint must be a verdict, not a remark: non-zero exit, one named `FAIL mode` row,
# no `PASS refresh` row, and the credential store left byte-identical.
gar=$(mktemp -d)
gar_fixture "$gar"
cp -p "$gar/git-credentials" "$gar/git-credentials.pre"
gar_out=$(env HOME="$gar" CF_STUB_MODE=bad-mode CF_STUB_TOKEN=insecure-fixture-token \
  bash "$gar/scripts/github-app-refresh.sh" --env-file "$gar/github-app.env" \
  --token-file "$gar/github.token" --git-credentials "$gar/git-credentials" 2>&1); gar_rc=$?
gar_mode_rows=$(printf '%s\n' "$gar_out" | grep -Ec '^  FAIL  mode' || true)
gar_refresh_rows=$(printf '%s\n' "$gar_out" | grep -Ec '^  PASS  refresh' || true)
if [ "$gar_rc" -ne 0 ] && [ "$gar_mode_rows" = 1 ] && [ "$gar_refresh_rows" = 0 ] \
  && cmp -s "$gar/git-credentials.pre" "$gar/git-credentials"; then
  say "  PASS  insecure mint (mode 644) -> exit $gar_rc, one '^  FAIL  mode' row, no '^  PASS  refresh' row, credential store byte-identical"
else
  say "  FAIL  insecure mint still rewrote the credential store (exit $gar_rc, $gar_mode_rows mode row(s), $gar_refresh_rows refresh row(s))"; selftest_fail
fi
rm -rf "$gar"
# (b) The clock-behind case: a token two hours old must be re-minted, and the re-mint must be
# read off the FILE — mtime advanced and content digest changed — not off the minter's sentence.
gar=$(mktemp -d)
gar_fixture "$gar"
printf 'stale-fixture-token\n' > "$gar/github.token"
chmod 600 "$gar/github.token"
touch -d '2 hours ago' "$gar/github.token"
gar_pre_mtime=$(stat -c %Y "$gar/github.token")
gar_pre_digest=$(sha256sum "$gar/github.token" | cut -d' ' -f1)
gar_out=$(env HOME="$gar" CF_STUB_MODE=mint CF_STUB_TOKEN=fresh-fixture-token \
  bash "$gar/scripts/github-app-refresh.sh" --env-file "$gar/github-app.env" \
  --token-file "$gar/github.token" --git-credentials "$gar/git-credentials" 2>&1); gar_rc=$?
gar_post_mtime=$(stat -c %Y "$gar/github.token")
gar_post_digest=$(sha256sum "$gar/github.token" | cut -d' ' -f1)
gar_refresh_rows=$(printf '%s\n' "$gar_out" | grep -Ec '^  PASS  refresh' || true)
if [ "$gar_rc" -eq 0 ] && [ "$gar_post_mtime" -gt "$gar_pre_mtime" ] \
  && [ "$gar_post_digest" != "$gar_pre_digest" ] && [ "$gar_refresh_rows" = 1 ]; then
  say "  PASS  token mtime 2h old -> re-minted: mtime $gar_pre_mtime -> $gar_post_mtime, digest changed, one '^  PASS  refresh' row"
else
  say "  FAIL  a 2h-old token was not re-minted from a re-read (exit $gar_rc, mtime $gar_pre_mtime -> $gar_post_mtime, digest changed: $([ "$gar_post_digest" != "$gar_pre_digest" ] && echo yes || echo no))"; selftest_fail
fi
rm -rf "$gar"
# (c) A fresh token whose minter reports a skip is a no-op: exit 0, neither file rewritten, and
# the row says so. The file is re-read here too, so "no-op" is a measurement, not a quote.
gar=$(mktemp -d)
gar_fixture "$gar"
printf 'still-valid-fixture-token\n' > "$gar/github.token"
chmod 600 "$gar/github.token"
cp -p "$gar/github.token" "$gar/github.token.pre"
cp -p "$gar/git-credentials" "$gar/git-credentials.pre"
gar_out=$(env HOME="$gar" CF_STUB_MODE=skip \
  bash "$gar/scripts/github-app-refresh.sh" --env-file "$gar/github-app.env" \
  --token-file "$gar/github.token" --git-credentials "$gar/git-credentials" 2>&1); gar_rc=$?
gar_says_noop=no
printf '%s\n' "$gar_out" | grep -Fq 'no-op' && gar_says_noop=yes
if [ "$gar_rc" -eq 0 ] && cmp -s "$gar/github.token.pre" "$gar/github.token" \
  && cmp -s "$gar/git-credentials.pre" "$gar/git-credentials" && [ "$gar_says_noop" = yes ]; then
  say "  PASS  fresh token + minter skip -> exit 0, token and credential store byte-identical, the row says 'no-op'"
else
  say "  FAIL  a fresh token was not reported as a no-op (exit $gar_rc, no-op row: $gar_says_noop)"; selftest_fail
fi
rm -rf "$gar"
# END github-app-refresh-gate

# BEGIN github-app-mint-cli-gate (CF-325)
# Run the real CLI parser and commands with only the key and remote API stubbed.
# The log records the actual API reads; neither fixture nor control uses the network.
say "  section github-app mint CLI (CF-325)"
gac=$(mktemp -d)
cp "$HERE/scripts/github-app-token.py" "$gac/minter.py"
printf 'GITHUB_APP_ID=1\nGITHUB_APP_INSTALLATION_ID=1\nGITHUB_APP_PRIVATE_KEY_FILE=fixture\n' > "$gac/app.env"
printf 'young token\n' > "$gac/token"
cat > "$gac/driver.py" <<'PY'
import importlib.util, json, os, sys
spec = importlib.util.spec_from_file_location('minter', sys.argv[1])
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
m.load_rsa_key = lambda path: (65537,)
if os.environ.get('GAC_REAL_KEY_CHECK') != '1':
    m.check_key_file = lambda vals: (None, (65537,))
m.mint = lambda vals, key, base: (201, {'token': 'fixture', 'permissions': {'contents': 'write', 'pull_requests': 'write', 'metadata': 'read'}}, None)
def api(method, url, token=None):
    with open(os.environ['GAC_LOG'], 'a', encoding='utf-8') as f:
        f.write(method + ' ' + url + '\n')
    if '/installation/repositories' in url:
        return 200, {'repositories': [{'full_name': 'owner/repo'}]}
    if '/repos/owner/repo' in url:
        return 200, {}
    raise AssertionError('unexpected network call: ' + url)
m.api = api
sys.exit(m.main(sys.argv[2:]))
PY
gac_run() { GAC_LOG="$gac/reads" python3 "$gac/driver.py" "$gac/minter.py" "$@"; }
# CF-562: the real check_key_file runs (load_rsa_key stays stubbed, so no key material and no
# openssl are needed); this is the ordering the --if-older arm below measures.
gac_run_real() { GAC_LOG="$gac/reads" GAC_REAL_KEY_CHECK=1 python3 "$gac/driver.py" "$gac/minter.py" "$@"; }
gac_check() {
  : > "$gac/reads"
  gac_out=$(gac_run --check --env-file "$gac/app.env" --repo owner/repo 2>&1); gac_rc=$?
  [ "$gac_rc" = 0 ] && printf '%s\n' "$gac_out" | grep -Fq 'GITHUB APP: PASS — every piece measured, a fresh token reads owner/repo -> 200' && \
    grep -Fxq 'GET https://api.github.com/repos/owner/repo' "$gac/reads" && \
    grep -Fxq 'GET https://api.github.com/installation/repositories?per_page=100' "$gac/reads"
}
if gac_check; then say '  PASS  github-app 1 --check parses and reads the named repository and installation';
else say "  FAIL  github-app 1 --check/read (exit $gac_rc): $gac_out"; selftest_fail; fi
gac_out=$(gac_run --manifest --name fixture-app 2>&1); gac_rc=$?
if [ "$gac_rc" = 0 ] && printf '%s\n' "$gac_out" | python3 -c 'import json,sys; x=json.load(sys.stdin); assert x["name"] == "fixture-app" and x["default_permissions"]["contents"] == "write"'; then
  say '  PASS  github-app 2 --manifest parses and emits the requested manifest'
else say "  FAIL  github-app 2 --manifest (exit $gac_rc): $gac_out"; selftest_fail; fi
gac_out=$(gac_run --out "$gac/token" --if-older junk --env-file "$gac/app.env" 2>&1); gac_rc=$?
if [ "$gac_rc" = 2 ] && printf '%s\n' "$gac_out" | grep -Fq 'invalid int value' && ! printf '%s\n' "$gac_out" | grep -Fq 'SKIP'; then
  say '  PASS  github-app 3 --if-older rejects junk before a young file can skip'
else say "  FAIL  github-app 3 invalid --if-older (exit $gac_rc): $gac_out"; selftest_fail; fi
# A regular file as parent fails regardless of whether the test runs as root.
printf 'block' > "$gac/block"
gac_out=$(gac_run --out "$gac/block/token" --env-file "$gac/app.env" 2>&1); gac_rc=$?
if [ "$gac_rc" = 1 ] && printf '%s\n' "$gac_out" | grep -Fq 'FAIL  token' && ! printf '%s\n' "$gac_out" | grep -Fq 'Traceback'; then
  say '  PASS  github-app 4 unwritable destination gives a FAIL row without traceback'
else say "  FAIL  github-app 4 destination (exit $gac_rc): $gac_out"; selftest_fail; fi
# Reinstate the original compatibility defect in a disposable copy: same assertion must fail.
python3 - "$gac/minter.py" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding='utf-8').read()
s = s.replace('argv = ["check"] + [a for a in argv if a != "--check"]', 'argv = ["check"] + argv')
open(p, 'w', encoding='utf-8').write(s)
PY
if gac_check; then say '  FAIL  github-app 5 red control passed with --check shim defect reinstated'; selftest_fail
else say "  PASS  github-app 5 red control -> FAIL --check assertion (exit $gac_rc): $gac_out"; fi
# CF-562: --if-older may not skip before the credential is validated. Each case drives the REAL
# check_key_file against a young destination file, so the only way to a FAIL row is the ordering.
printf 'young token\n' > "$gac/token"
printf 'not a real key\n' > "$gac/key-0644.pem"
chmod 644 "$gac/key-0644.pem"
printf 'GITHUB_APP_ID=1\nGITHUB_APP_INSTALLATION_ID=1\nGITHUB_APP_PRIVATE_KEY_FILE=%s\n' "$gac/key-0644.pem" > "$gac/key0644.env"
gac_out=$(gac_run_real --out "$gac/token" --if-older 3600 --env-file "$gac/key0644.env" 2>&1); gac_rc=$?
if [ "$gac_rc" -ne 0 ] && printf '%s\n' "$gac_out" | grep -Fq 'FAIL  private_key_file' && ! printf '%s\n' "$gac_out" | grep -Fq 'SKIP'; then
  say '  PASS  github-app 6 --if-older validates a 0644 key before a young file can skip'
else say "  FAIL  github-app 6 --if-older skipped before validating a 0644 key (exit $gac_rc): $gac_out"; selftest_fail; fi
printf 'GITHUB_APP_ID=1\nGITHUB_APP_INSTALLATION_ID=1\nGITHUB_APP_PRIVATE_KEY_FILE=%s\n' "$gac/absent.pem" > "$gac/key-absent.env"
gac_out=$(gac_run_real --out "$gac/token" --if-older 3600 --env-file "$gac/key-absent.env" 2>&1); gac_rc=$?
if [ "$gac_rc" -ne 0 ] && printf '%s\n' "$gac_out" | grep -Fq 'FAIL  private_key_file' && ! printf '%s\n' "$gac_out" | grep -Fq 'SKIP'; then
  say '  PASS  github-app 7 --if-older validates an absent key path before a young file can skip'
else say "  FAIL  github-app 7 --if-older skipped with an absent key (exit $gac_rc): $gac_out"; selftest_fail; fi
printf 'stub key\n' > "$gac/key-0600.pem"
chmod 600 "$gac/key-0600.pem"
printf 'GITHUB_APP_ID=1\nGITHUB_APP_INSTALLATION_ID=1\nGITHUB_APP_PRIVATE_KEY_FILE=%s\n' "$gac/key-0600.pem" > "$gac/key0600.env"
gac_out=$(gac_run_real --out "$gac/token" --if-older 3600 --env-file "$gac/key0600.env" 2>&1); gac_rc=$?
if [ "$gac_rc" -eq 0 ] && printf '%s\n' "$gac_out" | grep -Fq 'SKIP — nothing to do'; then
  say '  PASS  github-app 8 green control: a 0600 key and a young file still SKIP'
else say "  FAIL  github-app 8 green control skipped on a valid key (exit $gac_rc): $gac_out"; selftest_fail; fi
rm -rf "$gac"
# END github-app-mint-cli-gate

# BEGIN board-arm
# CF-088: share the actual gate with fixtures, without requiring boardctl.
board_arm() {
  local b="$1"
  if [ ! -f "$b" ]; then
    say "  FAIL  board missing"
    return 1
  fi
  if ! command -v python3 >/dev/null 2>&1; then
    say "  FAIL  board parser: python3 missing"
    return 1
  fi
  # One parser process for the whole board (PERF-012), not python3 per row.
  # Empty is 0/0; a non-empty board must not hide an unterminated final row.
  python3 - "$b" <<'PY'
import json, sys
try:
    data = open(sys.argv[1], "rb").read()
except OSError as exc:
    print(f"  FAIL  board unreadable: {exc}")
    sys.exit(1)
unterminated = bool(data) and not data.endswith(b"\n")
rows = data.split(b"\n")
if rows and rows[-1] == b"":
    rows.pop()
if unterminated:
    legacy_rows = data.split(b"\n")[:-1]
    print(f"  FAIL  board: 1 unterminated row (line {len(rows)})")
    print(f"  note  pre-fix parser control would accept {len(legacy_rows)} of {len(rows)} rows")
    sys.exit(1)
statuses = ("pending", "in_progress", "blocked", "complete")
seen = {}
good = 0
for line, row in enumerate(rows, 1):
    try:
        record = json.loads(row.decode("utf-8"))
    except (ValueError, UnicodeError) as exc:
        print(f"  FAIL  board line {line}: invalid JSON: {exc}")
        continue
    if not isinstance(record, dict):
        print(f"  FAIL  board line {line}: expected JSON object, got {json.dumps(record)}")
        continue
    valid = True
    if "id" not in record:
        print(f"  FAIL  board line {line}: missing id")
        valid = False
    elif not isinstance(record["id"], str) or not record["id"]:
        print(f"  FAIL  board line {line}: invalid id {json.dumps(record['id'])}")
        valid = False
    elif record["id"] in seen:
        print(f"  FAIL  board duplicate id {record['id']!r}: lines {seen[record['id']]} and {line}")
        valid = False
    else:
        seen[record["id"]] = line
    if "status" not in record:
        print(f"  FAIL  board line {line}: missing status")
        valid = False
    elif record["status"] not in statuses:
        print(f"  FAIL  board line {line}: invalid status {json.dumps(record['status'])}")
        valid = False
    good += valid
if good != len(rows):
    print(f"  FAIL  {good} of {len(rows)} rows parse")
    sys.exit(1)
print(f"  PASS  {good}/{len(rows)} rows parse")
PY
}
# END board-arm

# CF-482: decide a malformed-board fixture through ONE helper.
# The three conditions used to be re-derived inline as `printf '%s\n' "$out" | grep -q …`.
# Under `set -o pipefail` an early-exiting `grep -q` closes the pipe, the producer takes
# SIGPIPE (141) and a MATCHING payload becomes a FAILED pipeline — so the same bytes could
# report PASS in one run and FAIL in the next, and the negated form could certify a fixture
# that leaked a PASS row. `case` globs spawn no producer at all, so the verdict here is a
# pure function of (rc, out). Both directions of the old hazard are reproducible and are
# recorded in docs/audits/cf482-board-gate-arm-flake-evidence.md.
board_fixture_verdict() {  # $1=out $2=rc $3=expected -> prints its decision AND the values it decided on
  local out="$1" rc="$2" expected="$3" ok=1 why="" nl=$'\n'
  [ "$rc" -eq 1 ] || { ok=0; why="exit $rc, expected 1"; }
  case "$nl$out" in
    *"$nl  FAIL  $expected"*) ;;
    *) ok=0; why="${why:+$why; }named FAIL row (  FAIL  $expected) absent" ;;
  esac
  case "$nl$out" in
    *"$nl  FAIL  2 of 3 rows parse"*) ;;
    *) ok=0; why="${why:+$why; }(  FAIL  2 of 3 rows parse) absent" ;;
  esac
  case "$nl$out" in
    *"$nl  PASS"*) ok=0; why="${why:+$why; }board_arm leaked a PASS row" ;;
  esac
  if [ "$ok" -eq 1 ]; then
    printf 'rc=%s; named FAIL row present; 2-of-3 row present; no PASS row leaked' "$rc"
    return 0
  fi
  printf 'rc=%s; %s' "$rc" "$why"
  return 1
}

say "7. the board is valid JSONL"
b="$HERE/.coding-hermes/board/tasks.jsonl"
board_arm "$b" || selftest_fail

# CF-527: grade a recorded write, and prove each obligation can turn this arm red.
say "  ..    CF-527 board write read-back transcript"
cf527_dir=$(fixture_root)
if [ -z "$cf527_dir" ]; then
  say "  FAIL  CF-527 fixture root"; selftest_fail
else
  for cf527_arm in compliant no-line-count-delta no-show-reread no-validate wrong-id bad-delta prewrite second-write; do
    mkdir -p "$cf527_dir/$cf527_arm"
    cf527_file="$cf527_dir/$cf527_arm/sequence.jsonl"
    cf527_write='{"step":"write","id":"FIXTURE-1","exit_code":0}'
    cf527_counts='{"step":"counts","files":{"tasks.jsonl":{"before":4,"after":5,"expected_delta":1},"events.jsonl":{"before":8,"after":9,"expected_delta":1}}}'
    cf527_show='{"step":"show","command":"scripts/boardctl show","id":"FIXTURE-1","exit_code":0}'
    cf527_validate='{"step":"validate","command":"scripts/boardctl validate","exit_code":0}'
    [ "$cf527_arm" != prewrite ] || printf '%s\n' "$cf527_counts" "$cf527_show" "$cf527_validate" >> "$cf527_file"
    printf '%s\n' "$cf527_write" >> "$cf527_file"
    case "$cf527_arm" in
      no-line-count-delta|prewrite) ;;
      bad-delta) printf '%s\n' '{"step":"counts","files":{"tasks.jsonl":{"before":4,"after":5,"expected_delta":1},"events.jsonl":{"before":8,"after":8,"expected_delta":1}}}' >> "$cf527_file" ;;
      *) printf '%s\n' "$cf527_counts" >> "$cf527_file" ;;
    esac
    case "$cf527_arm" in
      no-show-reread|prewrite) ;;
      wrong-id) printf '%s\n' '{"step":"show","command":"scripts/boardctl show","id":"FIXTURE-2","exit_code":0}' >> "$cf527_file" ;;
      *) printf '%s\n' "$cf527_show" >> "$cf527_file" ;;
    esac
    case "$cf527_arm" in no-validate|prewrite) ;; *) printf '%s\n' "$cf527_validate" >> "$cf527_file" ;; esac
    [ "$cf527_arm" != second-write ] || printf '%s\n' '{"step":"write","id":"FIXTURE-2","exit_code":0}' >> "$cf527_file"
    cf527_out=$(python3 -B "$HERE/scripts/board_write_check.py" --fixture "$cf527_dir/$cf527_arm" 2>&1); cf527_rc=$?
    case "$cf527_arm" in
      compliant) cf527_expected='READBACK: PASS'; cf527_want=0 ;;
      no-line-count-delta|bad-delta|prewrite|second-write) cf527_expected='READBACK-MISSING no-line-count-delta'; cf527_want=1 ;;
      no-show-reread|wrong-id) cf527_expected='READBACK-MISSING no-show-reread'; cf527_want=1 ;;
      no-validate) cf527_expected='READBACK-MISSING no-validate'; cf527_want=1 ;;
    esac
    if [ "$cf527_rc" -eq "$cf527_want" ] && [[ "$cf527_out" == *"$cf527_expected"* ]]; then
      say "  PASS  CF-527 $cf527_arm exit=$cf527_rc $cf527_expected"
    else
      say "  FAIL  CF-527 $cf527_arm exit=$cf527_rc expected=$cf527_want $cf527_expected: $cf527_out"; selftest_fail
    fi
  done
  rm -rf "$cf527_dir"
fi

# Part of section 7: no new numbered section or census change.
tmpd=$(mktemp -d)
git init -q -b main "$tmpd/repo"
mkdir -p "$tmpd/repo/docs/audits/fixtures"
cp "$HERE/docs/audits/cf181-verdict-binding-sweep.py" "$tmpd/repo/docs/audits/"
cp "$HERE/docs/audits/fixtures/cf181-board-string-evidence.jsonl" "$HERE/docs/audits/fixtures/cf181-verdict-on-ref.json" "$tmpd/repo/docs/audits/fixtures/"
printf '%s\n' '{"id":"CF-container-string","status":"complete","detail":{"evidence":"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789OVERFLOW"}}' '{"id":"CF-container-dict","status":"complete","detail":{"evidence":{}}}' '{"id":"CF-container-number","status":"complete","detail":{"evidence":42}}' > "$tmpd/repo/docs/audits/fixtures/containers.jsonl"
git -C "$tmpd/repo" add docs/audits
git -C "$tmpd/repo" -c user.name=selftest -c user.email=selftest@example.invalid commit -q -m fixture
out=$(python3 "$tmpd/repo/docs/audits/cf181-verdict-binding-sweep.py" "$tmpd/repo" docs/audits/fixtures/cf181-board-string-evidence.jsonl HEAD 2>&1); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -Fxq '=== MALFORMED EVIDENCE ENTRIES ===' && printf '%s\n' "$out" | grep -Fxq 'CF-514 evidence[0] type=str' && printf '%s\n' "$out" | grep -Fxq 'malformed_evidence_entries=1' && printf '%s\n' "$out" | grep -Fxq 'status=UNRESOLVED' && printf '%s\n' "$out" | grep -Fxq 'verdict_artifacts_checked=1'; then
  say "  PASS  CF-514 mixed evidence is named and verdict still checked"
else
  say "  FAIL  CF-514 mixed evidence (pre-fix exits 1 with AttributeError): rc=$rc $out"; selftest_fail
fi
out=$(python3 "$tmpd/repo/docs/audits/cf181-verdict-binding-sweep.py" "$tmpd/repo" docs/audits/fixtures/containers.jsonl HEAD 2>&1); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -Fq 'CF-container-string evidence type=str' && printf '%s\n' "$out" | grep -Fxq 'CF-container-dict evidence type=dict' && printf '%s\n' "$out" | grep -Fxq 'CF-container-number evidence type=int' && printf '%s\n' "$out" | grep -Fxq 'malformed_evidence_entries=3' && printf '%s\n' "$out" | grep -Fxq 'status=UNRESOLVED' && ! printf '%s\n' "$out" | grep -Fq OVERFLOW; then
  say "  PASS  CF-514 malformed evidence containers are bounded and unresolved"
else
  say "  FAIL  CF-514 malformed evidence containers: rc=$rc $out"; selftest_fail
fi
rm -rf "$tmpd"

say "7b. board gate rejects invalid records with line-numbered FAIL rows (CF-088)"
tmpd=$(mktemp -d)
# Every fixture has the same valid first/last rows; only the middle record changes.
for arm in null array string number missing-id duplicate-id bad-status missing-status invalid-json; do
  case "$arm" in
    null) middle='null'; expected='board line 2: expected JSON object, got null' ;;
    array) middle='[]'; expected='board line 2: expected JSON object, got []' ;;
    string) middle='"fixture"'; expected='board line 2: expected JSON object, got "fixture"' ;;
    number) middle='42'; expected='board line 2: expected JSON object, got 42' ;;
    missing-id) middle='{"status":"pending"}'; expected='board line 2: missing id' ;;
    duplicate-id) middle='{"id":"CF-001","status":"pending"}'; expected="board duplicate id 'CF-001': lines 1 and 2" ;;
    bad-status) middle='{"id":"CF-002","status":"done"}'; expected='board line 2: invalid status "done"' ;;
    missing-status) middle='{"id":"CF-002"}'; expected='board line 2: missing status' ;;
    invalid-json) middle='{'; expected='board line 2: invalid JSON:' ;;
  esac
  printf '%s\n' '{"id":"CF-001","status":"pending"}' "$middle" \
    '{"id":"CF-003","status":"complete"}' > "$tmpd/$arm.jsonl"
  out=$(board_arm "$tmpd/$arm.jsonl" 2>&1); rc=$?
  if verdict=$(board_fixture_verdict "$out" "$rc" "$expected"); then
    say "  PASS  $arm fixture rejected: $verdict"
    printf '%s\n' "$out"
  else
    say "  FAIL  $arm fixture escaped the board gate: $verdict"; selftest_fail
    printf '%s\n' "$out"
  fi
done
# CF-482: the fixture that returned opposite verdicts on byte-identical output, run five
# times on unchanged inputs with each iteration's verdict printed beside the output it judged.
say "  ..    CF-482 duplicate-id fixture, five consecutive verdicts"
for iter in 1 2 3 4 5; do
  printf '%s\n' '{"id":"CF-001","status":"pending"}' \
    '{"id":"CF-001","status":"pending"}' \
    '{"id":"CF-003","status":"complete"}' > "$tmpd/dup-$iter.jsonl"
  out=$(board_arm "$tmpd/dup-$iter.jsonl" 2>&1); rc=$?
  if verdict=$(board_fixture_verdict "$out" "$rc" "board duplicate id 'CF-001': lines 1 and 2"); then
    say "  PASS  CF-482 iteration $iter -> $verdict"
  else
    say "  FAIL  CF-482 iteration $iter -> $verdict"; selftest_fail
  fi
  printf '%s\n' "$out" | sed 's/^/          | /'
done
# A single run must report every bad record, not stop at the first one.
printf '%s\n' null '[]' '"fixture"' 42 > "$tmpd/multiple.jsonl"
out=$(board_arm "$tmpd/multiple.jsonl" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && [ "$(printf '%s\n' "$out" | grep -c '^  FAIL  board line [1-4]: expected JSON object,')" = 4 ]; then
  say "  PASS  all four offending line numbers reported in one board run"
else
  say "  FAIL  board gate skipped offending records (exit $rc)"; selftest_fail
fi
out=$(PATH=/nonexistent board_arm "$b" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && [ "$out" = '  FAIL  board parser: python3 missing' ]; then
  say "  PASS  missing python3 -> named FAIL, exit $rc"
else
  say "  FAIL  missing python3 escaped the board gate (exit $rc)"; selftest_fail
fi
# board-arm-unterminated-tail: the same valid records must pass intact and fail without
# the last newline. The empty board intentionally remains PASS 0/0.
printf '%s\n' '{"id":"CF-001","status":"pending"}' '{"id":"CF-002","status":"complete"}' > "$tmpd/intact.jsonl"
printf '%s\n%s' '{"id":"CF-001","status":"pending"}' '{"id":"CF-002","status":"complete"}' > "$tmpd/tail.jsonl"
touch "$tmpd/empty.jsonl"
for arm in intact tail empty; do
  out=$(board_arm "$tmpd/$arm.jsonl" 2>&1); rc=$?
  case "$arm:$rc" in
    intact:0)
      if [ "$out" = '  PASS  2/2 rows parse' ]; then
        say "  PASS  board-arm-unterminated-tail intact: $out"
      else
        say "  FAIL  board-arm-unterminated-tail intact: $out"; selftest_fail
      fi ;;
    tail:1)
      if printf '%s\n' "$out" | grep -Fxq '  FAIL  board: 1 unterminated row (line 2)' \
        && printf '%s\n' "$out" | grep -Fxq '  note  pre-fix parser control would accept 1 of 2 rows'; then
        say "  PASS  board-arm-unterminated-tail tail: $out"
      else
        say "  FAIL  board-arm-unterminated-tail tail (exit $rc): $out"; selftest_fail
      fi ;;
    empty:0)
      if [ "$out" = '  PASS  0/0 rows parse' ]; then
        say "  PASS  board-arm-unterminated-tail empty: $out"
      else
        say "  FAIL  board-arm-unterminated-tail empty: $out"; selftest_fail
      fi ;;
    *) say "  FAIL  board-arm-unterminated-tail $arm (exit $rc): $out"; selftest_fail ;;
  esac
done
rm -rf "$tmpd"

say "8. project board entrypoint is real and fails closed without dependency"
bash -n "$HERE/scripts/boardctl" && say "  PASS  bash -n scripts/boardctl" || { say "  FAIL  bash syntax"; selftest_fail; }
"$HERE/scripts/boardctl" --help >/dev/null 2>&1 && say "  PASS  local help" || { say "  FAIL  help"; selftest_fail; }
missing=$(env -i PATH=/usr/bin:/bin HOME="$HOME" /bin/bash "$HERE/scripts/boardctl" list 2>&1); rc=$?
if [ "$rc" -eq 127 ] && printf '%s' "$missing" | grep -q 'FAIL boardctl'; then
  say "  PASS  missing boardctl -> explicit FAIL, exit 127"
else
  say "  FAIL  missing dependency was not surfaced"; selftest_fail
fi

# ch:trace row=CF-555 spec=docs/handbook/chapters/M4-board.md#iiim4s1 wave=none:sync-lane-inline test=tests/test_board_read_deferral.py doc=docs/handbook/chapters/M4-board.md evidence=tests/test_board_read_deferral.py::TestActiveDeferralExclusion::test_only_unexpired_deferrals_are_excluded witness=none:deterministic-fixtures-no-live-board verdict=none:foreman-will-run-gitreins commit=none:worker-commit memory=none:foreman-close
# CF-555: the board reader must hold active deferrals out of the dispatch pool.
# Handbook III.M4.S1: deferred is an INCOMPLETE state. The fixtures are
# deterministic (fixed `today`), so the arm does not depend on the live board;
# the future-deferred fixture is the CF-132 shape measured at 4ec99c85 —
# removing the deferral filter from scripts/board_read.py turns this arm red.
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_board_read_deferral.py" >/dev/null 2>&1; then
  say "  PASS  CF-555 board reader holds active deferrals out of the dispatch pool (tests/test_board_read_deferral.py)"
else
  say "  FAIL  CF-555 deferred rows leaked into board_read.workable()"; selftest_fail
fi

say "9. every prompt file the README relies on exists"
# The README's lane section names prompts/<name>.md files and the loaders copy them into the
# scheduler. A rename that misses one side leaves a lane loading a prompt that is not shipped.
prompt_refs_missing() {  # $1=README $2=repo root -> prints each absent prompt, returns 1 if any
  local readme="$1" root="$2" rc=0 p
  for p in $(grep -oE 'prompts/[a-z0-9-]+\.md' "$readme" | sort -u); do
    [ -f "$root/$p" ] || { echo "absent: $p"; rc=1; }
  done
  return $rc
}
if prompt_refs_missing "$HERE/README.md" "$HERE" >/dev/null; then
  say "  PASS  every prompts/*.md named by README.md exists"
else
  say "  FAIL  README names a prompt file that is not shipped: $(prompt_refs_missing "$HERE/README.md" "$HERE" | tr '\n' ' ')"
  selftest_fail
fi
# negative fixture: a README that names a prompt nobody ships must be refused
tmpd=$(mktemp -d)
sed 's#prompts/qa\.md#prompts/ghost-lane.md#' "$HERE/README.md" > "$tmpd/README.md"
if prompt_refs_missing "$tmpd/README.md" "$HERE" >/dev/null; then
  say "  FAIL  a README naming an absent prompt was accepted"; selftest_fail
else
  say "  PASS  absent prompt refused ($(prompt_refs_missing "$tmpd/README.md" "$HERE" | head -1))"
fi
rm -rf "$tmpd"

# CF-520: OUTLINE Part VIII.1 states the shipped prompt count as prose ("N files") beside the
# command that measures it (`ls prompts/*.md | wc -l`). A prompts/ add or rename that misses the
# bullet leaves the handbook citing a count the tree no longer answers to — the README-vs-prompts
# rename shape this section already guards, on the outline side. Unnumbered on purpose: the
# CF-198 arm census counts numbered headers only, so arms_tree and docs/ACCEPTANCE-PLAN.md stay
# unchanged (the CF-374 precedent).
say "  ..    CF-520: OUTLINE VIII.1 states the count prompts/ ships"
outline_prompt_count() {  # $1 = repo root -> prints the count the VIII.1 `prompts/` bullet states
  grep -m1 '\*\*VIII\.1 `prompts/`\*\*' "$1/docs/handbook/OUTLINE.md" 2>/dev/null \
    | sed -n 's/^.* — \([0-9][0-9]*\) files.*/\1/p'
}
outline_prompt_verdict() {  # $1 = repo root -> 0 with one row naming BOTH counts, 1 on drift
  local root="$1" stated shipped
  stated=$(outline_prompt_count "$root")
  shipped=$(cd "$root" 2>/dev/null && ls prompts/*.md 2>/dev/null | wc -l | tr -d ' ')
  if [ -z "$stated" ] || [ -z "$shipped" ] || [ "$stated" -eq 0 ] || [ "$shipped" -eq 0 ]; then
    say "  FAIL  outline-prompt-count — VIII.1 states '${stated:-nothing}' and prompts/ ships '${shipped:-0}'; the gate proved nothing"
    return 1
  fi
  if [ "$stated" -eq "$shipped" ]; then
    say "  PASS  outline-prompt-count — OUTLINE VIII.1 states $stated files and prompts/ ships $shipped (ls prompts/*.md | wc -l)"
  else
    say "  FAIL  outline-prompt-count — OUTLINE VIII.1 states $stated files but prompts/ ships $shipped (ls prompts/*.md | wc -l); restate the count or ship the file"
    return 1
  fi
}
outline_prompt_verdict "$HERE" && : || selftest_fail
# Red control: the SAME verdict against a scratch tree whose outline states 13 — the arm must
# refuse it naming BOTH numbers, or a green above proves nothing. The fixture carries only the
# two relevant files (docs/handbook/OUTLINE.md, prompts/*.md): that is all the verdict reads.
tmpd=$(mktemp -d)
mkdir -p "$tmpd/docs/handbook" "$tmpd/prompts"
sed '/\*\*VIII\.1 `prompts\/`\*\* — /s/[0-9][0-9]* files/13 files/' \
  "$HERE/docs/handbook/OUTLINE.md" > "$tmpd/docs/handbook/OUTLINE.md"
cp "$HERE"/prompts/*.md "$tmpd/prompts/"
cf520_out=$(outline_prompt_verdict "$tmpd"); cf520_rc=$?
cf520_shipped=$(cd "$HERE" && ls prompts/*.md | wc -l | tr -d ' ')
if [ "$cf520_rc" -ne 0 ] \
  && printf '%s\n' "$cf520_out" | grep -Fq "OUTLINE VIII.1 states 13 files but prompts/ ships $cf520_shipped"; then
  say "  PASS  CF-520 red control: an altered outline count is refused naming both numbers"
  printf '%s\n' "$cf520_out"
else
  say "  FAIL  CF-520 red control did not refuse the altered count (exit $cf520_rc)"; selftest_fail
  printf '%s\n' "$cf520_out"
fi
rm -rf "$tmpd"

say "10. Hermes refuses an unsupported Python without pip or network"
tmpd=$(mktemp -d)
cat > "$tmpd/python-3.14" <<'EOF'
#!/usr/bin/env bash
if [ "$1" = "--version" ]; then
  printf '%s\n' 'Python 3.14.9'
  exit 0
fi
printf 'unexpected interpreter invocation: %s\n' "$*" >&2
exit 1
EOF
chmod +x "$tmpd/python-3.14"
out=$(env HOME="$tmpd/fakeroot" HERMES_PYTHON_BIN="$tmpd/python-3.14" \
  /bin/bash "$HERE/scripts/harness/install-hermes.sh" --apply 2>&1); rc=$?
if [ "$rc" -ne 0 ] \
  && printf '%s\n' "$out" | grep -Fq 'hermes-agent 0.19.0 requires python >=3.11,<3.14; found 3.14.9' \
  && ! printf '%s\n' "$out" | grep -Fq 'pip failed'; then
  say "  PASS  Python 3.14 refusal names the supported range without pip"
else
  say "  FAIL  unsupported Python refusal was missing or reached pip"; selftest_fail
fi
rm -rf "$tmpd"

# ch:trace row=CF-071 spec=specs/HARNESS.md wave=none:serial test=tests/selftest.sh::public-bind-auth doc=none:no-doc-change prompt=none:worker-brief evidence=tests/selftest.sh::public-bind-auth witness=none:local-fixture verdict=none:foreman-verifies commit=none:self-referential-hash memory=none:foreman-owns
# BEGIN public-bind-auth
# Part of section 10: no new numbered section or census change.
tmpd=$(mktemp -d)
auth_python=$(command -v python3)
if "$auth_python" - "$tmpd" "$HERE" <<'PY'
import os
from pathlib import Path
import sys

# Fixture generation must work on the same stdlib-only hosts as the gate.
root = Path(sys.argv[1])
(root / "bin").mkdir()
# Named after the shell side's $tmpd/fakeroot: the fixture home must not read as an
# absolute host home path to the §61 publish gate.
home = root / "fakeroot"
(home / ".hermes").mkdir(parents=True)
(home / "hermes-venv/bin").mkdir(parents=True)
# Random throwaway values stay in the private fixture, never in output or argv.
username, password = (os.urandom(16).hex() for _ in range(2))
auth = f"    username: '{username}'\n    password: '{password}'\n"
configs = {
    "commented": "# dashboard:\n#   basic_auth:\n#     username: ignored\n#     password: ignored\n",
    "empty-value": "dashboard:\n  basic_auth:\n",
    "real-value": "dashboard:\n  basic_auth:\n" + auth,
    "block-absent": "dashboard: {}\n",
    "wrong-key": "other:\n  basic_auth:\n" + auth,
    "empty-username": f'dashboard:\n  basic_auth:\n    username: ""\n    password: \'{password}\'\n',
    "empty-password": f'dashboard:\n  basic_auth:\n    username: \'{username}\'\n    password: ""\n',
    "missing-password": f"dashboard:\n  basic_auth:\n    username: '{username}'\n",
    "missing-username": f"dashboard:\n  basic_auth:\n    password: '{password}'\n",
    "wrong-indent": "dashboard:\nother:\n  basic_auth:\n" + auth,
    "invalid-yaml": "dashboard: [\n",
    "invalid-scalar": f"dashboard:\n  basic_auth:\n    username: - invalid\n    password: '{password}'\n",
    "duplicate-key": "dashboard:\n  basic_auth:\n" + auth + '    username: ""\n',
    "bad-indent": "dashboard:\n  basic_auth:\n" + auth + "   extra: invalid\n",
    "tab-indent": "dashboard:\n\tbasic_auth:\n" + auth,
    "non-string": f"dashboard:\n  basic_auth:\n    username: true\n    password: '{password}'\n",
    "trailing-comments": "dashboard: # comment\n  basic_auth: # comment\n" + auth.replace("\n", " # comment\n"),
    "quoted-hash": f'dashboard:\n  basic_auth:\n    username: "{username} # literal" # comment\n    password: \'{password} # literal\' # comment\n',
    "plain-value": f"dashboard:\n  basic_auth:\n    username: u{username}\n    password: p{password}\n",
    "block-sequence": "providers:\n  - name: alpha\n" + "dashboard:\n  basic_auth:\n" + auth,
    "flow-sequence": "tools: [read_file, terminal]\n" + "dashboard:\n  basic_auth:\n" + auth,
    "block-scalar": "prompt: |\n  hello world\n" + "dashboard:\n  basic_auth:\n" + auth,
    "list-no-auth": "providers:\n  - name: alpha\ndashboard: {}\n",
    "unsupported-anchor": "providers: &defaults alpha\n" + "dashboard:\n  basic_auth:\n" + auth,
    "unsupported-list-tag": "providers:\n  - !custom alpha\n" + "dashboard:\n  basic_auth:\n" + auth,
    "unsupported-flow-map": "tools: [{name: alpha}]\n" + "dashboard:\n  basic_auth:\n" + auth,
    "block-scalar-content": "prompt: |\n  # literal comment\n  don't truncate\n" + "dashboard:\n  basic_auth:\n" + auth,
}
for name, text in configs.items():
    (root / name).write_text(text)
(root / "credentials").write_text(username + "\n" + password + "\n")
python = home / "hermes-venv/bin/python"
python.write_text('''#!/usr/bin/env bash
if [ "${AUTH_ISOLATED:-0}" = 1 ]; then exec "${AUTH_PYTHON:?}" -I -S "$@"; fi
exec "${AUTH_PYTHON:?}" "$@"
''')
python.chmod(0o755)
stubs = {
    "python": '''#!/usr/bin/env bash
if [ "$1" = --version ]; then echo 'Python 3.12.3'; exit 0; fi
exec "${AUTH_PYTHON:?}" "$@"
''',
    "hermes": '''#!/usr/bin/env bash
if [ "$1" = --version ]; then echo 'hermes 0.19.0'; exit 0; fi
[ "$*" = 'serve --host 0.0.0.0 --port 10800 --skip-build' ] || exit 99
printf '%s\\n' 'serve launch reached' > "${AUTH_FIXTURE:?}/launch"
''',
    "ss": "#!/usr/bin/env bash\nexit 1\n",
    "nohup": '#!/usr/bin/env bash\nexec "$@"\n',
    "sleep": '''#!/usr/bin/env bash
for ((i=0; i<100; i++)); do
  [ ! -f "${AUTH_FIXTURE:?}/launch" ] || exit 0
  /bin/sleep 0.01
done
exit 1
''',
    "curl": '#!/usr/bin/env bash\nprintf "%s" "${AUTH_HTTP_CODE:?}"\n',
}
for name, text in stubs.items():
    path = root / "bin" / name
    path.write_text(text)
    path.chmod(0o755)
(home / "hermes-venv/bin/hermes").symlink_to(root / "bin/hermes")
# Exercise the historical bypass and an always-refuse mutation through the same oracle.
repo = Path(sys.argv[2])
source = (repo / "scripts/harness/install-hermes.sh").read_text()
start = source.index("check_public_bind_auth() {")
end = source.index('\nsay "harness:', start)
for name, body in {
    "grep-bypass": '''check_public_bind_auth() {
  grep -q 'basic_auth:' "$HOME/.hermes/config.yaml"
}
''',
    "always-accept": '''check_public_bind_auth() {
  return 0
}
''',
    "always-refuse": '''check_public_bind_auth() {
  echo 'block absent'
  return 1
}
''',
}.items():
    scripts = root / name / "scripts"
    (scripts / "harness").mkdir(parents=True)
    (scripts / "harness/install-hermes.sh").write_text(source[:start] + body + source[end:])
    (scripts / "lib.sh").write_text((repo / "scripts/lib.sh").read_text())
    # The §5 contract library (CF-229): without it the mutated copy dies on its own include and
    # every "rejected mutation" arm below would pass for the wrong reason.
    (scripts / "harness/harness-vars.sh").write_text(
        (repo / "scripts/harness/harness-vars.sh").read_text())
PY
then
  auth_fixture_run() {
    cp "$tmpd/$1" "$tmpd/fakeroot/.hermes/config.yaml"
    rm -f "$tmpd/launch"
    env PATH="$tmpd/bin:$PATH" HOME="$tmpd/fakeroot" HERMES_PYTHON_BIN="$tmpd/bin/python" \
      HERMES_PIN=0.19.0 NODE_GATEWAY_PORT=10800 FAILED=0 AUTH_FIXTURE="$tmpd" \
      AUTH_PYTHON="$auth_python" AUTH_ISOLATED="$auth_isolated" AUTH_HTTP_CODE="${2:-200}" \
      /bin/bash "${3:-$HERE/scripts/harness/install-hermes.sh}" --apply
  }
  auth_fixture_check() {
    local arm="$1" out rc reason expected launch_expected expected_rc launch_observed
    out=$(auth_fixture_run "$arm" 200 "${2:-$HERE/scripts/harness/install-hermes.sh}" 2>&1); rc=$?
    case "$arm" in
      commented) reason=commented ;;
      block-absent|wrong-key|wrong-indent|list-no-auth) reason='block absent' ;;
      unsupported-anchor) reason='unsupported construct (anchor) at line 1' ;;
      unsupported-list-tag) reason='unsupported construct (tag) at line 2' ;;
      unsupported-flow-map) reason='unsupported construct (flow mapping) at line 1' ;;
      invalid-yaml|invalid-scalar|duplicate-key|bad-indent|tab-indent) reason='block absent (invalid YAML)' ;;
      *) reason='empty value (username and password must both be non-empty)' ;;
    esac
    case "$arm" in
      real-value|trailing-comments|quoted-hash|plain-value|block-sequence|flow-sequence|block-scalar|block-scalar-content)
        expected='  PASS  gateway_start — /api/status -> 200'
        launch_expected='serve launch reached' ;;
      *)
        expected="  FAIL  gateway_start — refused: a public bind needs dashboard.basic_auth in ~/.hermes/config.yaml — $reason"
        launch_expected='' ;;
    esac
    # Every arm exits 1: the fixture home carries no provider key, so `inference_key` fails
    # whether or not the gateway starts. Grade gateway_start and launch separately.
    expected_rc=1
    launch_observed=$(cat "$tmpd/launch" 2>/dev/null || true)
    if [ "$rc" -eq "$expected_rc" ] \
      && [ "$(printf '%s\n' "$out" | grep -Fxc -- "$expected")" = 1 ] \
      && [ "$launch_observed" = "$launch_expected" ] \
      && ! printf '%s\n' "$out" | grep -Fqf "$tmpd/credentials"; then
      say "  PASS  CF-071 $auth_mode $arm: exit $rc, launch=${launch_observed:-not reached}"
      printf '%s\n' "$expected"
    else
      say "  FAIL  CF-071 $auth_mode $arm: exit $rc, launch=${launch_observed:-not reached}, expected gateway_start row missing or credentials exposed"
      printf '%s\n' "$out" | grep -E "PASS|FAIL" | tail -4 | sed 's/^/          got: /' 
      return 1
    fi
  }
  auth_default_python="$auth_python"
  for auth_mode in no-PyYAML installed; do
    auth_python="$auth_default_python"
    auth_isolated=0
    if [ "$auth_mode" = no-PyYAML ]; then
      # Prefer the stock supported interpreter; -I -S makes this deterministic on all hosts.
      auth_python=$(command -v python3.12 || printf '%s' "$auth_default_python")
      auth_isolated=1
    fi
    for arm in commented empty-value real-value block-absent wrong-key empty-username empty-password \
      missing-password missing-username wrong-indent invalid-yaml invalid-scalar duplicate-key bad-indent tab-indent \
      non-string trailing-comments quoted-hash plain-value block-sequence flow-sequence block-scalar \
      block-scalar-content list-no-auth unsupported-anchor unsupported-list-tag unsupported-flow-map; do
      auth_fixture_check "$arm" || selftest_fail
    done
    for mutation in grep-bypass always-refuse always-accept; do
      arm=commented
      [ "$mutation" != always-refuse ] || arm=real-value
      [ "$mutation" != always-accept ] || arm=list-no-auth
      if auth_fixture_check "$arm" "$tmpd/$mutation/scripts/harness/install-hermes.sh" >/dev/null; then
        say "  FAIL  CF-071 $auth_mode accepted $mutation mutation"; selftest_fail
      else
        say "  PASS  CF-071 $auth_mode rejected $mutation mutation"
      fi
    done
  done
  # The same valid config must produce a red measured gateway_start when HTTP is 503.
  out=$(auth_fixture_run real-value 503 2>&1); rc=$?
  expected='  FAIL  gateway_start — -> 503 (see ~/.node-serve-10800.log)'
  if [ "$rc" -eq 1 ] && [ "$(cat "$tmpd/launch" 2>/dev/null)" = 'serve launch reached' ] \
    && [ "$(printf '%s\n' "$out" | grep -Fxc -- "$expected")" = 1 ]; then
    say "  PASS  CF-071 real-value red control: exit $rc, launch reached, HTTP 503"
    printf '%s\n' "$expected"
  else
    say "  FAIL  CF-071 real-value red control did not fail on HTTP 503 (exit $rc)"; selftest_fail
  fi
  unset -f auth_fixture_run auth_fixture_check
else
  say "  FAIL  CF-071 public-bind-auth fixture setup (stdlib Python required)"; selftest_fail
fi
rm -rf "$tmpd"
# END public-bind-auth

say "11. lane workdir targets: local paths AND remote user@host/scheme targets"
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_lane_target.py" >/dev/null 2>&1; then
  say "  PASS  lane target parse/validate, home-repo rejection, remote structural-only"
else
  say "  FAIL  lane target contract"; selftest_fail
fi
# CF-148: scan must refuse two lane rows that resolve to ONE workdir. The arms below
# exercise the new leg BOTH ways: two rows on one checkout print a named FAIL (rc
# non-zero, both lane names and the shared path in the JSON), two distinct workdirs
# PASS (rc 0, empty shared_workdirs). The red control runs the pre-fix script (the
# revision CF-148 was raised on, cc332291), which certifies the shared fixture ok —
# so a revert turns the first arm red and the control green.
say "  ..    CF-148: scan refuses lanes sharing one workdir"
tmpd=$(mktemp -d)
git init -q -b main "$tmpd/repo-a"
git -C "$tmpd/repo-a" -c user.email=fixture@example.invalid -c user.name=fixture \
  commit -qm fixture --allow-empty
git -C "$tmpd/repo-a" remote add origin https://example.invalid/o/r.git
git init -q -b main "$tmpd/repo-b"
git -C "$tmpd/repo-b" -c user.email=fixture@example.invalid -c user.name=fixture \
  commit -qm fixture --allow-empty
git -C "$tmpd/repo-b" remote add origin https://example.invalid/o/r.git
ln -s "$tmpd/repo-a" "$tmpd/repo-alias"
printf '%s\n' "{\"name\":\"cf148-a\",\"workdir\":\"$tmpd/repo-a\"}" \
  "{\"name\":\"cf148-b\",\"workdir\":\"$tmpd/repo-alias\"}" > "$tmpd/shared.jsonl"
printf '%s\n' "{\"name\":\"cf148-a\",\"workdir\":\"$tmpd/repo-a\"}" \
  "{\"name\":\"cf148-b\",\"workdir\":\"$tmpd/repo-b\"}" > "$tmpd/distinct.jsonl"
shared_out=$(python3 -B "$HERE/scripts/lane_target.py" scan "$tmpd/shared.jsonl" 2>&1); shared_rc=$?
distinct_out=$(python3 -B "$HERE/scripts/lane_target.py" scan "$tmpd/distinct.jsonl" 2>&1); distinct_rc=$?
if [ "$shared_rc" -ne 0 ] \
  && printf '%s\n' "$shared_out" | grep -Fq 'shared workdir' \
  && printf '%s\n' "$shared_out" | grep -Fq "'cf148-a', 'cf148-b'" \
  && printf '%s\n' "$shared_out" | grep -Fq "$tmpd/repo-a" \
  && [ "$distinct_rc" -eq 0 ] \
  && printf '%s\n' "$distinct_out" | grep -Fq '"ok": true' \
  && printf '%s\n' "$distinct_out" | grep -Fq '"shared_workdirs": []'; then
  say "  PASS  CF-148 scan sharing leg: shared workdir -> exit $shared_rc naming both lanes and the path; distinct workdirs -> exit $distinct_rc ok"
else
  say "  FAIL  CF-148 scan sharing leg (shared exit $shared_rc, distinct exit $distinct_rc)"; selftest_fail
  printf '%s\n' "$shared_out" "$distinct_out" | sed 's/^/    | /'
fi
if git -C "$HERE" show cc332291:scripts/lane_target.py > "$tmpd/lane_target_prefix.py" 2>/dev/null; then
  prefix_out=$(python3 -B "$tmpd/lane_target_prefix.py" scan "$tmpd/shared.jsonl" 2>&1); prefix_rc=$?
  if [ "$prefix_rc" -eq 0 ] \
    && printf '%s\n' "$prefix_out" | grep -Fq '"ok": true' \
    && ! printf '%s\n' "$prefix_out" | grep -Fq 'shared workdir'; then
    say "  PASS  CF-148 red control: pre-fix cc332291 scan certifies the shared fixture ok (exit $prefix_rc) — the arm is falsifiable"
  else
    say "  FAIL  CF-148 red control did not reproduce the pre-fix ok (exit $prefix_rc)"; selftest_fail
    printf '%s\n' "$prefix_out" | sed 's/^/    | /'
  fi
else
  say "  FAIL  CF-148 pre-fix source unavailable (git show cc332291:scripts/lane_target.py)"; selftest_fail
fi
rm -rf "$tmpd"
say "12. node disk floor resolves from CLI/env/config with fail-closed values"
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_disk_floor.py" >/dev/null 2>&1; then
  say "  PASS  floor precedence, role defaults, malformed values refused"
else
  say "  FAIL  disk floor contract"; selftest_fail
fi
# CF-082: a decimal floor is preserved, never truncated down (5.9G used to resolve to
# 5, so admission enforced a lower number than the operator wrote). Two layers are
# graded here — the resolver's JSON and bare print, then the admission ROW from the
# real lib.sh require_disk against a df shim reporting exactly 5.5 GB free. The pre-fix
# resolver is re-run from git, so these arms are falsifiable in the suite itself and not
# only in the unit file. Part of section 12: no new numbered section and no census change
# (arms_tree stays 58), the CF-230 precedent.
cf082=$(mktemp -d)
mkdir -p "$cf082/bin"
cat > "$cf082/bin/df" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' 'Filesystem 1024-blocks Used Available Capacity Mounted on' 'fixture 20971520 15204352 5767168 74% /'
EOF
chmod +x "$cf082/bin/df"
cf082_explain() { python3 "$HERE/scripts/disk_floor.py" resolve --cli "$1" --explain; }
cf082_bare() { python3 "$HERE/scripts/disk_floor.py" resolve --cli "$1"; }
cf082_bad=""
for pair in '5.9G:5.9' '5.5G:5.5' '5.1G:5.1' '5G:5' '5:5' '1.5G:1.5'; do
  value=${pair%%:*}
  want=${pair##*:}
  want_json="{\"role\": \"worker\", \"floor_gib\": $want, \"source\": \"cli\"}"
  if [ "$(cf082_explain "$value")" != "$want_json" ] || [ "$(cf082_bare "$value")" != "$want" ]; then
    cf082_bad="$cf082_bad ${value}->$(cf082_bare "$value" 2>&1)"
  fi
done
if [ -z "$cf082_bad" ]; then
  say "  PASS  CF-082 decimals preserved: 5.9G -> 5.9, 5.5G -> 5.5, 5.1G -> 5.1, 1.5G -> 1.5; integral 5G -> 5 in JSON and bare print"
else
  say "  FAIL  CF-082 a decimal floor did not survive resolution:$cf082_bad"; selftest_fail
fi
# One admission arm per pole: 5.1 PASSes and 5.9 FAILs, both against a host whose only
# free space is 5.5 GB. The literal rows are asserted, not a substring: the printed floor
# is the operator's own number, which is what used to hide the truncation.
cf082_pass=$( (PATH="$cf082/bin:$PATH"; require_disk "$HOME" "$(cf082_bare 5.1G)") 2>&1 ); cf082_pass_rc=$?
cf082_fail=$( (PATH="$cf082/bin:$PATH"; require_disk "$HOME" "$(cf082_bare 5.9G)") 2>&1 ); cf082_fail_rc=$?
cf082_pass_want='  PASS  disk — 5.5 GB free (floor 5.1 GB)'
cf082_fail_want="  FAIL  disk — 5.5 GB free < floor 5.9 GB at $HOME"
if [ "$cf082_pass_rc" -eq 0 ] && [ "$cf082_pass" = "$cf082_pass_want" ] \
  && [ "$cf082_fail_rc" -eq 1 ] && [ "$cf082_fail" = "$cf082_fail_want" ]; then
  say "  PASS  CF-082 admission on 5.5 GB free: floor 5.1 GB admitted, floor 5.9 GB refused, both rows name the written floor"
  printf '%s\n' "$cf082_pass" "$cf082_fail"
else
  say "  FAIL  CF-082 admission did not split 5.1G from 5.9G (pass rc $cf082_pass_rc: $cf082_pass / fail rc $cf082_fail_rc: $cf082_fail)"; selftest_fail
fi
# The control: the resolver as shipped at deafbc3 truncates the same value. Without this
# row a green here could be a resolver that never had the defect, or an arm that never ran.
if git -C "$HERE" show deafbc3:scripts/disk_floor.py > "$cf082/pre-fix.py" 2>/dev/null; then
  pre_out=$(python3 "$cf082/pre-fix.py" resolve --cli 5.9G --explain 2>&1); pre_rc=$?
  pre_want='{"role": "worker", "floor_gib": 5, "source": "cli"}'
  if [ "$pre_rc" -eq 0 ] && [ "$pre_out" = "$pre_want" ]; then
    say "  PASS  CF-082 pre-fix control: the deafbc3 resolver truncates 5.9G to $pre_want"
  else
    say "  FAIL  CF-082 pre-fix control did not reproduce the truncation (exit $pre_rc): $pre_out"; selftest_fail
  fi
else
  say "  FAIL  CF-082 pre-fix control: deafbc3:scripts/disk_floor.py is unavailable"; selftest_fail
fi
rm -rf "$cf082"
# CF-357: a lane may not be cloned onto itself. `--from X --to X` used to rewrite the source
# row as the destination and disable a LIVE lane. The arm proves the refusal lands before any
# database is opened: exit 2, stderr naming --to/--from and the lane, the source row unchanged,
# and a genuine clone still succeeding so the guard is not a blanket break. Part of section 12:
# no new numbered section and no census change (arms_tree stays 55), like the CF-230 block below.
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_clone_lane.py" >/dev/null 2>&1; then
  say "  PASS  CF-357 clone_lane same-lane clone refused before the DB open, source row intact, genuine clone still lands"
else
  say "  FAIL  CF-357 clone_lane same-lane refusal contract"; selftest_fail
fi
# CF-230: harness selection resolves in one place (specs/HARNESS-MATRIX.md §4). Part of
# section 12: no new numbered section and no census change (arms_tree stays 55). The test
# drives the real CLI and reads the shipped matrix, so a hardcoded table or a silent
# fallback goes red here.
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_harness_resolve.py" >/dev/null 2>&1; then
  say "  PASS  CF-230 harness resolution: directive > lane > matrix > hermes, every reason recorded"
else
  say "  FAIL  CF-230 harness resolution contract (refusals, order, spec sync)"; selftest_fail
fi

# BEGIN ownership-staged
# CF-406: a staged tracked modification is dirty ownership state, not a clean tree. Part of
# section 12: no new numbered section or census change. The source override makes this arm's
# negative control runnable against the pre-fix classifier without touching the live checkout.
ownership_staged_py="${OWNERSHIP_PY:-$HERE/scripts/ownership.py}"
ownership_staged_tmp=$(mktemp -d)
git init -q "$ownership_staged_tmp/repo"
git -C "$ownership_staged_tmp/repo" config user.email fixture@example.invalid
git -C "$ownership_staged_tmp/repo" config user.name fixture
printf 'base\n' > "$ownership_staged_tmp/repo/tracked.txt"
git -C "$ownership_staged_tmp/repo" add tracked.txt
git -C "$ownership_staged_tmp/repo" commit -qm fixture
echo two >> "$ownership_staged_tmp/repo/tracked.txt"
git -C "$ownership_staged_tmp/repo" add tracked.txt
ownership_staged_json=$(python3 "$ownership_staged_py" status --workdir "$ownership_staged_tmp/repo" 2>/dev/null); ownership_staged_rc=$?
ownership_staged_stage_ok=0
if [ "$ownership_staged_rc" -ne 0 ] \
  && ! printf '%s\n' "$ownership_staged_json" | grep -Fq '"state": "clean"' \
  && printf '%s\n' "$ownership_staged_json" | grep -Fq '"tracked.txt"'; then
  ownership_staged_stage_ok=1
fi
git -C "$ownership_staged_tmp/repo" restore --staged tracked.txt
git -C "$ownership_staged_tmp/repo" restore tracked.txt
ownership_staged_clean_json=$(python3 "$ownership_staged_py" status --workdir "$ownership_staged_tmp/repo" 2>/dev/null); ownership_staged_clean_rc=$?
if [ "$ownership_staged_stage_ok" -eq 1 ] \
  && [ "$ownership_staged_clean_rc" -eq 0 ] \
  && printf '%s\n' "$ownership_staged_clean_json" | grep -Fq '"state": "clean"'; then
  say "  PASS  CF-406 ownership status distinguishes staged tracked changes and clean state"
else
  say "  FAIL  CF-406 ownership status staged/clean distinction (staged rc=$ownership_staged_rc, clean rc=$ownership_staged_clean_rc)"; selftest_fail
fi
rm -rf "$ownership_staged_tmp"
# END ownership-staged

if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_ownership_residue.py"; then
  say "  PASS  CF-412 ownership residue leaf classification"
else
  say "  FAIL  CF-412 ownership residue leaf classification"; selftest_fail
fi

say "13. node provisioning names its resolved floor and refuses below it"
tmpd=$(mktemp -d)
out=$(env HOME="$tmpd/fakeroot" NODE_DISK_FLOOR=999999 /bin/bash "$HERE/scripts/project-node.sh" --check --project fixture 2>&1); rc=$?
if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -Fq 'FAIL disk-floor'; then
  say "  PASS  malformed floor refused before any install"
else
  say "  FAIL  malformed floor was accepted or not named"; selftest_fail
fi
rm -rf "$tmpd"

say "14. harness-adapter FAIL rows are counted in the node summary (CF-055)"
# The adapter runs as a child process, so the FAILED counter it increments
# (lib.sh) never reached the parent: a run could print k FAIL rows and
# summarise a smaller number — or even NODE: PASS. The fixture copies the real
# scripts into a temp tree (so project-node.sh resolves its own $HERE) and
# points them at a fixture adapter that fails through the real lib.sh bad()
# path; the counted rows are the real failure path, not a mock of the counter.
tmpd=$(mktemp -d)
mkdir -p "$tmpd/scripts/harness" "$tmpd/fakeroot/.node" "$tmpd/fakeroot/repo" "$tmpd/bin"
cp "$HERE/scripts/project-node.sh" "$HERE/scripts/lib.sh" "$HERE/scripts/disk_floor.py" "$tmpd/scripts/"
# green node inputs: bus identity, a local repo, and a fake curl answering 200. Layers
# 00/10/30/40 are out of scope (PERF-013: only layer 20 rows are asserted here), but the
# inputs stay staged so this fixture still works as written if it is ever unscoped.
printf '{"agent":"fixture"}' > "$tmpd/fakeroot/.node/crier.json"; chmod 600 "$tmpd/fakeroot/.node/crier.json"
git -C "$tmpd/fakeroot/repo" init -q -b main
git -C "$tmpd/fakeroot/repo" -c user.email=fixture@example.invalid -c user.name=fixture commit -qm fixture --allow-empty
cat > "$tmpd/bin/curl" <<'EOF'
#!/usr/bin/env bash
printf '200'
EOF
chmod +x "$tmpd/bin/curl"
cat > "$tmpd/scripts/harness/install-fixture.sh" <<'EOF'
#!/usr/bin/env bash
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/../lib.sh"
say "harness: fixture (cf-055)"
bad "harness:fixture/a" "simulated adapter failure one"
bad "harness:fixture/b" "simulated adapter failure two"
exit 1
EOF
chmod +x "$tmpd/scripts/harness/install-fixture.sh"
out=$(env PATH="$tmpd/bin:$PATH" HOME="$tmpd/fakeroot" NODE_PROJECT=fixture \
  NODE_HARNESS=fixture CRIER_URL=http://fixture.invalid:8767 NODE_DISK_FLOOR=1 \
  /bin/bash "$tmpd/scripts/project-node.sh" --check --layers 20 2>&1); rc=$?
fail_rows=$(printf '%s\n' "$out" | grep -c '^  FAIL')
summary=$(printf '%s\n' "$out" | grep -oE '^NODE: FAIL \([0-9]+\)$' | grep -oE '[0-9]+')
if [ "$rc" -ne 0 ] && [ -n "$summary" ] && [ "$summary" = "$fail_rows" ] && [ "$fail_rows" -ge 2 ] \
  && printf '%s\n' "$out" | grep -Fq '  FAIL  harness:fixture/a — simulated adapter failure one'; then
  say "  PASS  AC2 no double counting: $fail_rows printed FAIL rows -> NODE: FAIL ($summary)"
else
  say "  FAIL  AC2 summary said $summary but the run printed $fail_rows FAIL rows"; selftest_fail
fi
# A silent nonzero adapter must create one parent-side FAIL row and no manifest. This is the
# CF-066 control for an adapter crash, missing binary or set -e abort without its own row.
cat > "$tmpd/scripts/harness/install-fixture.sh" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
chmod +x "$tmpd/scripts/harness/install-fixture.sh"
out=$(env PATH="$tmpd/bin:$PATH" HOME="$tmpd/fakeroot" NODE_PROJECT=fixture \
  NODE_HARNESS=fixture CRIER_URL=http://fixture.invalid:8767 NODE_DISK_FLOOR=1 \
  /bin/bash "$tmpd/scripts/project-node.sh" --check --layers 20 2>&1); rc=$?
silent_summary=$(printf '%s\n' "$out" | grep -oE '^NODE: FAIL \([0-9]+\)$' | grep -oE '[0-9]+')
silent_manifest=0
[ -e "$tmpd/fakeroot/.node/node.json" ] && silent_manifest=1
if [ "$rc" -ne 0 ] && [ "$silent_summary" = 1 ] && [ "$silent_manifest" -eq 0 ] \
  && printf '%s\n' "$out" | grep -Fq '  FAIL  harness:fixture — installer exited 1'; then
  say "  PASS  AC1 silent adapter fails closed: parent row names exit 1, NODE: FAIL (1), no manifest"
else
  say "  FAIL  AC1 silent adapter did not fail closed (rc $rc, summary $silent_summary, manifest $silent_manifest)"; selftest_fail
fi
# the same fixture goes green: a passing adapter must keep NODE: PASS and exit 0
cat > "$tmpd/scripts/harness/install-fixture.sh" <<'EOF'
#!/usr/bin/env bash
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/../lib.sh"
say "harness: fixture (cf-066)"
exit 0
EOF
chmod +x "$tmpd/scripts/harness/install-fixture.sh"
out=$(env PATH="$tmpd/bin:$PATH" HOME="$tmpd/fakeroot" NODE_PROJECT=fixture \
  NODE_HARNESS=fixture CRIER_URL=http://fixture.invalid:8767 NODE_DISK_FLOOR=1 \
  /bin/bash "$tmpd/scripts/project-node.sh" --check --layers 20 2>&1); rc=$?
if [ "$rc" -eq 0 ] && [ "$(printf '%s\n' "$out" | grep -c '^  FAIL')" = 0 ] \
  && printf '%s\n' "$out" | grep -Fq 'NODE: PASS'; then
  say "  PASS  AC3 passing adapter with no FAIL rows keeps NODE: PASS and exit 0"
else
  say "  FAIL  AC3 passing adapter produced FAIL rows or a nonzero exit"; selftest_fail
fi
rm -rf "$tmpd"

# ch:trace row=CF-054 spec=README.md#status wave=none:serial test=tests/selftest.sh::readme-rerun-line-carries-status doc=README.md prompt=prompts/readme.md evidence=tests/selftest.sh::readme-rerun-line-carries-status witness=none:local-fixture verdict=none:open-finding commit=none:self-referential-hash memory=none:unresolved-namespace
say "15. the README status re-run line carries the node check's exit status (CF-054)"
# The documented re-run used to end in `; git -C "$home/repo" rev-parse HEAD`, so a run that
# printed NODE: FAIL still exited 0 — the read-back's status became the line's status. This
# probe binds the documented command span and then proves the masking on a local fixture:
# the clone succeeds (so the read-back would succeed) while the bus layer fails.
doc_cmd=$(tr '`' '\n' < "$HERE/README.md" | grep -F 'project-node.sh --apply --project myproject' | head -1)
if [ -n "$doc_cmd" ] && printf '%s' "$doc_cmd" | grep -Fq 'CRIER_URL=' \
  && ! printf '%s' "$doc_cmd" | grep -Fq 'rev-parse'; then
  say "  PASS  documented line carries CRIER_URL= and no trailing read-back"
else
  say "  FAIL  documented line still relies on an export it does not carry, or ends in a read-back"; selftest_fail
fi
tmpd=$(mktemp -d)
mkdir -p "$tmpd/scripts/harness" "$tmpd/bin"
cp "$HERE/scripts/project-node.sh" "$HERE/scripts/lib.sh" "$HERE/scripts/disk_floor.py" "$tmpd/scripts/"
cat > "$tmpd/bin/curl" <<'EOF'
#!/usr/bin/env bash
printf '200'
EOF
cat > "$tmpd/scripts/harness/install-fixture.sh" <<'EOF'
#!/usr/bin/env bash
. "$(dirname "$0")/../lib.sh"
say "harness: fixture (cf-054)"
ok "harness:fixture" "simulated passing adapter"
exit 0
EOF
chmod +x "$tmpd/bin/curl" "$tmpd/scripts/harness/install-fixture.sh"
git init -q -b main "$tmpd/work"
git -C "$tmpd/work" -c user.email=fixture@example.invalid -c user.name=fixture commit -qm fixture --allow-empty
git clone -q --bare "$tmpd/work" "$tmpd/origin.git"
# $1 = line shape, $2 = HOME, $3 = green (stage a 600 crier bundle) | red
cf054_run() {
  [ "$3" = green ] && { mkdir -p "$2/.node"; printf '{"agent":"fixture"}' > "$2/.node/crier.json"; chmod 600 "$2/.node/crier.json"; }
  env -i HOME="$2" PATH="$tmpd/bin:/usr/local/bin:/usr/bin:/bin" NODE_DISK_FLOOR=1 \
    NODE_PROJECT=myproject NODE_HARNESS=fixture CRIER_URL=http://fixture.invalid:8767 \
    /bin/bash -c "$1" >"$2/out.log" 2>&1
  echo $?
}
node_call="bash '$tmpd/scripts/project-node.sh' --apply --project myproject --repo file://$tmpd/origin.git --ref main"
# The masking arm proves the trailing read-back's status wins over a NODE: FAIL. It needs
# the clone to succeed (layer 40) and the bus to fail (layer 30); 00/10/20 cannot change
# either outcome, so that arm runs 30,40 only (PERF-013). The two documented-shape arms
# below run the documented command as written and stay unscoped on purpose.
node_call_masking="$node_call --layers 30,40"
h=$(mktemp -d); rc=$(cf054_run "$node_call_masking; git -C '$h/repo' rev-parse HEAD" "$h" red)
old_summary=$(grep -E '^NODE: ' "$h/out.log" | tail -1)
if [ "$rc" = 0 ] && printf '%s' "$old_summary" | grep -Fq 'NODE: FAIL' \
  && git -C "$h/repo" rev-parse HEAD >/dev/null 2>&1; then
  say "  PASS  old shape exits 0 on a failed check ($old_summary) — the defect is real"
else
  say "  FAIL  old shape no longer masks a failed check; re-measure CF-054"; selftest_fail
fi
h=$(mktemp -d); rc=$(cf054_run "$node_call" "$h" red)
red_summary=$(grep -E '^NODE: ' "$h/out.log" | tail -1)
if [ "$rc" = 1 ] && printf '%s' "$red_summary" | grep -Fq 'NODE: FAIL'; then
  say "  PASS  documented shape exits $rc on a failed check ($red_summary)"
else
  say "  FAIL  documented shape exited $rc on a failed check"; selftest_fail
fi
h=$(mktemp -d); rc=$(cf054_run "$node_call" "$h" green)
green_summary=$(grep -E '^NODE: ' "$h/out.log" | tail -1)
if [ "$rc" = 0 ] && printf '%s' "$green_summary" | grep -Fq 'NODE: PASS'; then
  say "  PASS  documented shape exits 0 on a passing fixture ($green_summary)"
else
  say "  FAIL  documented shape exited $rc on a passing fixture ($green_summary)"; selftest_fail
fi
rm -rf "$tmpd"

# CF-276 node-create-staged-set: the bus worker is a required sidecar at the exact path
# bunker-crier-connect.sh probes. The negative control removes it from the manifest and must red.
say "  .. CF-276: node-create stages node-bus-worker.py at the crier probe path"
tmpd=$(mktemp -d)
mkdir -p "$tmpd/scripts/harness" "$tmpd/fakeroot"
staged=$(bash "$HERE/scripts/node-create.sh" --staged-files); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$staged" | grep -Fxq 'node-bus-worker.py' \
  && [ "$(printf '%s\n' "$staged" | grep -Fc 'node-bus-worker.py')" = 1 ]; then
  while IFS= read -r file; do
    mkdir -p "$tmpd/scripts/$(dirname "$file")"
    cp "$HERE/scripts/$file" "$tmpd/scripts/$file" || selftest_fail
  done <<< "$staged"
  mkdir -p "$tmpd/fakeroot/harness"
  cp "$tmpd/scripts/node-bus-worker.py" "$tmpd/fakeroot/node-bus-worker.py"
  cp "$tmpd/scripts/harness/harness_memory.py" "$tmpd/fakeroot/harness/harness_memory.py"
  chmod +x "$tmpd/fakeroot/node-bus-worker.py"
  if [ -x "$tmpd/fakeroot/node-bus-worker.py" ] && python3 -B "$tmpd/fakeroot/node-bus-worker.py" --help >/dev/null 2>&1; then
    say "  PASS  staged node-bus-worker.py is executable at $HOME/node-bus-worker.py and accepts --help"
  else
    say "  FAIL  staged node-bus-worker.py is not usable at the crier probe path"; selftest_fail
  fi
else
  say "  FAIL  staged node-bus-worker.py missing or duplicated (exit $rc)"; selftest_fail
fi
cp "$HERE/scripts/node-create.sh" "$tmpd/scripts/node-create.sh"
sed -i 's/ deploy_key.py node-bus-worker.py/ deploy_key.py/' "$tmpd/scripts/node-create.sh"
negative=$(bash "$tmpd/scripts/node-create.sh" --staged-files 2>&1); negative_rc=$?
if [ "$negative_rc" -ne 0 ] && printf '%s\n' "$negative" | grep -Fq 'staged_set' \
  && printf '%s\n' "$negative" | grep -Fq 'node-bus-worker.py'; then
  say "  PASS  omitted node-bus-worker.py is rejected by the staged-set validator"
else
  say "  FAIL  staged-set negative control accepted an omitted node-bus-worker.py (exit $negative_rc)"; selftest_fail
fi
rm -rf "$tmpd"
# ch:trace row=CF-276 spec=docs/handbook/chapters/M1-provisioning.md#M1-S2 test=bash tests/selftest.sh evidence=tests/selftest.sh:15b verdict=pending

# CF-075 node-create-staged-set: real entry point and adapter, no network or installs.
say "16. node-create staged set covers the disk floor and names missing dependencies"
tmpd=$(mktemp -d)
mkdir -p "$tmpd/scripts/harness" "$tmpd/bin"
staged=$(bash "$HERE/scripts/node-create.sh" --staged-files); rc=$?
if [ "$rc" -eq 0 ]; then
  while IFS= read -r file; do
    cp "$HERE/scripts/$file" "$tmpd/scripts/$file" || selftest_fail
  done <<< "$staged"
else
  say "  FAIL  staging manifest validation exited $rc"; selftest_fail
fi
# Layer 00 resolves the real floor, but an impossible admission floor prevents installs.
# Both runs use fresh HOME and a deterministic df, regardless of host free space.
cat > "$tmpd/bin/df" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' 'Filesystem 1024-blocks Used Available Capacity Mounted on' 'fixture 1048576 0 1048576 0% /'
EOF
chmod +x "$tmpd/bin/df"
out=$(env -i HOME="$tmpd/fakeroot" PATH="$tmpd/bin:$PATH" NODE_DISK_FLOOR=4096 \
  /bin/bash "$tmpd/scripts/project-node.sh" --apply --project fixture --harness hermes 2>&1); rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -Fq '  PASS  disk_floor — 4096 GiB from env' \
  && printf '%s\n' "$out" | grep -Fq 'NODE: FAIL (disk admission)' \
  && ! printf '%s\n' "$out" | grep -Fq "can't open file"; then
  say "  PASS  staged disk floor resolves: 4096 GiB from env; admission refuses before installs"
else
  say "  FAIL  staged disk floor missing or not named (exit $rc)"; selftest_fail
fi
rm "$tmpd/scripts/disk_floor.py"
out=$(env -i HOME="$tmpd/missing-home" PATH="$tmpd/bin:$PATH" \
  /bin/bash "$tmpd/scripts/project-node.sh" --apply --project fixture --harness hermes 2>&1); rc=$?
if [ "$rc" -eq 1 ] && [ "$(printf '%s\n' "$out" | grep -c '^  FAIL  disk_floor — resolver missing or unreadable:')" = 1 ] \
  && printf '%s\n' "$out" | grep -Fxq 'NODE: FAIL (1)' \
  && ! printf '%s\n' "$out" | grep -Fq "can't open file"; then
  say "  PASS  missing disk floor -> one countable FAIL row, NODE: FAIL (1), exit $rc"
  printf '%s\n' "$out"
else
  say "  FAIL  missing disk floor crashed or escaped counting (exit $rc)"; selftest_fail
fi
# Mutation: keep the dependency on disk, remove it ONLY from a scratch manifest.
cp "$HERE/scripts/disk_floor.py" "$tmpd/scripts/"
sed 's/lib.sh disk_floor.py/lib.sh/' "$HERE/scripts/node-create.sh" > "$tmpd/scripts/node-create.sh"
out=$(bash "$tmpd/scripts/node-create.sh" --staged-files 2>&1); rc=$?
if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -Fq 'references unstaged disk_floor.py'; then
  say "  PASS  disk floor omitted from scratch manifest -> validation exit $rc"
else
  say "  FAIL  incomplete staging manifest accepted (exit $rc)"; selftest_fail
fi
# Stub only the bunker transport and control-host verifier. Provisioning fails, while
# staging succeeds (or cp fails explicitly); cleanup must identify only owned agents.
cp "$HERE/scripts/node-create.sh" "$tmpd/scripts/"
printf '#!/usr/bin/env bash\nexit 0\n' > "$tmpd/scripts/verify-node.sh"
chmod +x "$tmpd/scripts/verify-node.sh"
cat > "$tmpd/bin/bunker" <<'EOF'
#!/usr/bin/env bash
if [ -n "${FIXTURE_LOG:-}" ]; then
  printf '%s\0' "$@" >> "$FIXTURE_LOG"
  printf '\n' >> "$FIXTURE_LOG"
fi
case "$1" in
  # CF-051: a supplied --agent is proved to exist before any success row; this fixture's
  # agent exists, so the reuse path still runs as it did.
  info) exit 0 ;;
  spawn)
    # CF-490: the host-capability arm emits the verbatim bunkerd diagnostic it is given; the
    # default stays CF-056's quota refusal so that fixture keeps measuring what it did.
    if [ -n "${FIXTURE_SPAWN_DIAG:-}" ]; then
      printf '%s\n' "$FIXTURE_SPAWN_DIAG" >&2
      exit 1
    fi
    if [ "${FIXTURE_SPAWN_FAIL:-0}" = 1 ]; then
      printf '%s\n' 'fixture spawn refused: quota exhausted' >&2
      exit 1
    fi
    printf '%s\n' "$2" > "$FIXTURE_AGENT" ;;
  cp) [ "${FIXTURE_CP_FAIL:-0}" = 0 ] || { echo 'fixture copy refused' >&2; exit 1; } ;;
  exec) case "$*" in *NODE_PROJECT=*)
    if [ -n "${FIXTURE_SCRIPTS:-}" ]; then
      cmd="${!#}"
      cmd="${cmd/\~\/node-scripts\/project-node.sh/\'$FIXTURE_SCRIPTS\/project-node.sh\'}"
      # Model a separate node environment: the control host's export cannot leak in.
      env -u CRIER_URL HOME="$FIXTURE_NODE_HOME" /bin/bash -c \
        "$cmd --check --layers 00 --disk-floor 1"
      exit $?
    fi
    exit 1 ;;
  esac ;;
  *) echo 'unexpected bunker command' >&2; exit 99 ;;
esac
EOF
chmod +x "$tmpd/bin/bunker"
for arm in owned reused copy-failure; do
  agent_args=()
  cp_fail=0
  [ "$arm" = reused ] && agent_args=(--agent fixture-existing)
  [ "$arm" = copy-failure ] && cp_fail=1
  out=$(env -i HOME="$tmpd/control-home" PATH="$tmpd/bin:$PATH" BUNKER_SERVER=fixture-server \
    FIXTURE_AGENT="$tmpd/agent" FIXTURE_CP_FAIL="$cp_fail" CRIER_URL=http://fixture.invalid:8767 \
    /bin/bash "$tmpd/scripts/node-create.sh" --project fixture "${agent_args[@]}" 2>&1); rc=$?
  if [ "$arm" = reused ]; then
    if [ "$rc" -eq 1 ] && ! printf '%s\n' "$out" | grep -Fq 'bunker destroy'; then
      say "  PASS  reused agent failure does not request destruction"
    else
      say "  FAIL  reused agent cleanup ownership (exit $rc)"; selftest_fail
    fi
  elif [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -Fxq "cleanup required: bunker destroy $(cat "$tmpd/agent") --server fixture-server" \
    && { [ "$arm" != copy-failure ] || { printf '%s\n' "$out" | grep -Fq '  FAIL  staged — copy failed:' \
      && ! printf '%s\n' "$out" | grep -Fq '  PASS  provision'; }; }; then
    say "  PASS  $arm failure names spawned agent and explicit-server destroy command"
  else
    say "  FAIL  $arm failure lost cleanup command or staging error (exit $rc)"; selftest_fail
  fi
done

# CF-056: spawn diagnostics use a unique runtime log and a failed staging/spawn run cannot
# print a later provision PASS. The fixture keeps the bunker dependency local and deterministic.
mkdir -p "$tmpd/runtime"
spawn_out=$(env -i HOME="$tmpd/control-home" PATH="$tmpd/bin:$PATH" BUNKER_SERVER=fixture-server \
  CF_RUNTIME_DIR="$tmpd/runtime" FIXTURE_AGENT="$tmpd/agent" FIXTURE_SPAWN_FAIL=1 \
  CRIER_URL=http://fixture.invalid:8767 \
  /bin/bash "$tmpd/scripts/node-create.sh" --project fixture 2>&1); spawn_rc=$?
spawn_log=$(printf '%s\n' "$spawn_out" | sed -n 's/.*log=\([^;]*\); final diagnostic:.*$/\1/p')
if [ "$spawn_rc" -eq 1 ] \
  && [ "$(printf '%s\n' "$spawn_out" | grep -Ec '^  FAIL  spawn — ' || true)" = 1 ] \
  && [ -n "$spawn_log" ] && [ -f "$spawn_log" ] \
  && printf '%s\n' "$spawn_log" | grep -Fq 'node-fixture-' \
  && printf '%s\n' "$spawn_out" | grep -Fq 'final diagnostic: fixture spawn refused: quota exhausted' \
  && ! printf '%s\n' "$spawn_out" | grep -Fq '  PASS  spawn' \
  && ! printf '%s\n' "$spawn_out" | grep -Fq '  PASS  provision'; then
  say "  PASS  CF-056 spawn/staging failure names unique log $spawn_log and emits no provision PASS"
else
  say "  FAIL  CF-056 spawn/staging failure lost unique log, diagnostic, or PASS suppression (exit $spawn_rc)"; selftest_fail
  printf '%s\n' "$spawn_out" | sed 's/^/    | /'
fi

# ch:trace row=CF-056 spec=docs/handbook/chapters/M1-provisioning.md#S2-staged-set wave=none:serial test=tests/selftest.sh::cf056-spawn-staging-failure doc=docs/handbook/chapters/M1-provisioning.md evidence=tests/selftest.sh::cf056-spawn-staging-failure witness=none:local-fixture verdict=none:foreman-judges-at-accepted-tip commit=none:worker-commit memory=none:foreman-writes
# END CF-056

# CF-490: a spawn-stage refusal whose diagnostic names bunkerd's container slice is a
# HOST-CAPABILITY class, not the factory's own failure. Measured twice on 2026-11-17 — "within 40
# reads" and "within 5 reads" for the same unsatisfiable state — so the budget in bunkerd's text
# is not a flake counter and a retry cannot help. The arm asserts: one `FAIL host` row naming the
# server and the stage, exactly ONE remedy line carrying the host setting AND the preflight, the
# per-run log and the final diagnostic kept verbatim (CF-056), no `FAIL spawn` row for this class,
# and no later PASS row. Both arms run through the same stub bunker; the RED control re-runs the
# same fixture against the REAL pre-fix tree (70d02621, the base commit of this row), because a
# weakened assertion is not a control.
cf490_diag='bunker: spawn agent: internal: spawn node-fixture-000000 failed at stage slice-limits: containment landing did not converge within 40 reads: containment landing: memory.swap.max = "max", want "0" (bar swap)'
mkdir -p "$tmpd/runtime"
cf490_out=$(env -i HOME="$tmpd/control-home" PATH="$tmpd/bin:$PATH" BUNKER_SERVER=fixture-server \
  CF_RUNTIME_DIR="$tmpd/runtime" FIXTURE_AGENT="$tmpd/agent" FIXTURE_SPAWN_DIAG="$cf490_diag" \
  CRIER_URL=http://fixture.invalid:8767 \
  /bin/bash "$tmpd/scripts/node-create.sh" --project fixture 2>&1); cf490_rc=$?
cf490_log=$(printf '%s\n' "$cf490_out" | sed -n 's/.*log=\([^;]*\); final diagnostic:.*$/\1/p')
cf490_host_rows=$(printf '%s\n' "$cf490_out" | grep -c '^  FAIL  host — ' || true)
cf490_spawn_rows=$(printf '%s\n' "$cf490_out" | grep -c '^  FAIL  spawn — ' || true)
cf490_remedy_rows=$(printf '%s\n' "$cf490_out" | grep -c 'remedy: ' || true)
if [ "$cf490_rc" -eq 1 ] \
  && [ "$cf490_host_rows" = 1 ] \
  && printf '%s\n' "$cf490_out" | grep -Fq '  FAIL  host — fixture-server cannot spawn an agent: slice-limits; log=' \
  && [ "$cf490_spawn_rows" = 0 ] \
  && [ "$cf490_remedy_rows" = 1 ] \
  && [ -n "$cf490_log" ] && [ -f "$cf490_log" ] \
  && printf '%s\n' "$cf490_out" | grep -Fq 'cgroup v2 swap accounting' \
  && printf '%s\n' "$cf490_out" | grep -Fq 'memory.swap.max' \
  && printf '%s\n' "$cf490_out" | grep -Fq 'bunker status --server fixture-server' \
  && printf '%s\n' "$cf490_out" | grep -Fq "final diagnostic: $cf490_diag" \
  && ! printf '%s\n' "$cf490_out" | grep -Fq '  PASS  spawn' \
  && ! printf '%s\n' "$cf490_out" | grep -Fq '  PASS  provision'; then
  say "  PASS  CF-490 host spawn refusal -> one FAIL host row (fixture-server, stage slice-limits) + one remedy line, log $cf490_log and the diagnostic kept verbatim"
else
  say "  FAIL  CF-490 host spawn refusal not classified (exit $cf490_rc, host rows ${cf490_host_rows:-?}, spawn rows ${cf490_spawn_rows:-?}, remedy lines ${cf490_remedy_rows:-?})"
  printf '%s\n' "$cf490_out" | sed 's/^/    | /'
  selftest_fail
fi
# RED CONTROL: the pre-fix script at this row's base commit, paired with the project-node.sh of the
# SAME revision so the staged-set validator cannot fail the control for the wrong reason.
mkdir -p "$tmpd/cf490-before"
cp -a "$tmpd/scripts/." "$tmpd/cf490-before/"
cf490_srcs_ok=1
for f in node-create.sh project-node.sh; do
  git -C "$HERE" show "70d02621:scripts/$f" > "$tmpd/cf490-before/$f" 2>/dev/null || cf490_srcs_ok=0
done
if [ "$cf490_srcs_ok" -eq 1 ] \
  && ! grep -Fq 'FAIL  host' "$tmpd/cf490-before/node-create.sh"; then
  cf490_before_out=$(env -i HOME="$tmpd/control-home" PATH="$tmpd/bin:$PATH" BUNKER_SERVER=fixture-server \
    CF_RUNTIME_DIR="$tmpd/runtime" FIXTURE_AGENT="$tmpd/agent" FIXTURE_SPAWN_DIAG="$cf490_diag" \
    CRIER_URL=http://fixture.invalid:8767 \
    /bin/bash "$tmpd/cf490-before/node-create.sh" --project fixture 2>&1); cf490_before_rc=$?
  cf490_before_host=$(printf '%s\n' "$cf490_before_out" | grep -c '^  FAIL  host — ' || true)
  cf490_before_spawn=$(printf '%s\n' "$cf490_before_out" | grep -c '^  FAIL  spawn — ' || true)
  cf490_before_remedy=$(printf '%s\n' "$cf490_before_out" | grep -c 'remedy: ' || true)
  if [ "$cf490_before_rc" -eq 1 ] \
    && [ "$cf490_before_host" = 0 ] \
    && [ "$cf490_before_spawn" = 1 ] \
    && [ "$cf490_before_remedy" = 0 ] \
    && printf '%s\n' "$cf490_before_out" | grep -Fq "final diagnostic: $cf490_diag"; then
    say "  PASS  CF-490 red control: the pre-fix script prints only the bare FAIL spawn row (0 host rows, 0 remedy lines) — this fixture can fail"
  else
    say "  FAIL  CF-490 red control did not reproduce the unclassified refusal (exit $cf490_before_rc, host rows ${cf490_before_host:-?}, spawn rows ${cf490_before_spawn:-?}, remedy lines ${cf490_before_remedy:-?})"
    printf '%s\n' "$cf490_before_out" | sed 's/^/    | /'
    selftest_fail
  fi
else
  say "  FAIL  CF-490 pre-fix source unavailable or already classified (git show 70d02621:scripts/node-create.sh)"
  selftest_fail
fi

# ch:trace row=CF-490 spec=docs/handbook/chapters/M1-provisioning.md#III.M1.S2 wave=none:serial test=tests/selftest.sh::cf490-host-spawn-class doc=docs/OPERATIONS.md evidence=tests/selftest.sh::cf490-host-spawn-class witness=none:local-fixture verdict=none:foreman-judges-at-accepted-tip commit=none:worker-commit memory=none:foreman-writes
# END CF-490

# CF-126 ARM A: the same transport fixture executes the real, staged layer 00.
# No install or network access: only the scoped checker runs, with curl stubbed.
cat > "$tmpd/bin/curl" <<'EOF'
#!/usr/bin/env bash
printf '200'
EOF
chmod +x "$tmpd/bin/curl"
handoff_ok=1
for crier_value in 'http://fixture.invalid:8767' \
  "http://fixture.invalid:8767/a'b?x=\$(touch '$tmpd/injected')&y=one;two"; do
  : > "$tmpd/bunker-handoff.log"
  out=$(env -i HOME="$tmpd/control-home" PATH="$tmpd/bin:$PATH" BUNKER_SERVER=fixture-server \
    CRIER_URL="$crier_value" FIXTURE_LOG="$tmpd/bunker-handoff.log" FIXTURE_AGENT="$tmpd/agent" \
    FIXTURE_SCRIPTS="$tmpd/scripts" FIXTURE_NODE_HOME="$tmpd/node-home" \
    /bin/bash "$tmpd/scripts/node-create.sh" --project fixture 2>&1); rc=$?
  if [ "$rc" -eq 0 ] \
    && grep -aFq "CRIER_URL=" "$tmpd/bunker-handoff.log" \
    && { [ "$crier_value" != http://fixture.invalid:8767 ] \
      || grep -aFq "CRIER_URL='$crier_value'" "$tmpd/bunker-handoff.log"; } \
    && printf '%s\n' "$out" | grep -Eq '^  PASS  crier_url — ' \
    && printf '%s\n' "$out" | grep -Fxq "  PASS  crier_url — $crier_value" \
    && printf '%s\n' "$out" | grep -Eq '^NODE CREATED: node-fixture-' \
    && [ ! -e "$tmpd/injected" ]; then
    :
  else
    handoff_ok=0
    printf '%s\n' "$out"
  fi
done
if [ "$handoff_ok" -eq 1 ]; then
  say "  PASS  crier_url handoff preserves exported URL and shell metacharacters"
else
  say "  FAIL  crier_url handoff missing assignment or named node PASS"; selftest_fail
fi

# CF-126 ARM B: neither an unset nor an empty bus may cost a bunker invocation.
refusal_ok=1
for bus_state in unset empty; do
  bus_args=()
  [ "$bus_state" = empty ] && bus_args=(CRIER_URL=)
  : > "$tmpd/bunker-refusal.log"
  out=$(env -i HOME="$tmpd/control-home" PATH="$tmpd/bin:$PATH" BUNKER_SERVER=fixture-server \
    FIXTURE_LOG="$tmpd/bunker-refusal.log" FIXTURE_AGENT="$tmpd/agent" "${bus_args[@]}" \
    /bin/bash "$tmpd/scripts/node-create.sh" --project fixture 2>&1); rc=$?
  if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -Eq '^  FAIL  crier_url — CRIER_URL (unset|empty)' \
    && [ ! -s "$tmpd/bunker-refusal.log" ] \
    && ! grep -aEq '^(spawn|create|exec)' "$tmpd/bunker-refusal.log"; then
    :
  else
    refusal_ok=0
    printf '%s\n' "$out"
  fi
done
if [ "$refusal_ok" -eq 1 ]; then
  say "  PASS  crier_url refusal rejects unset and empty bus before bunker invocation"
else
  say "  FAIL  crier_url refusal missing named FAIL or invoked bunker"; selftest_fail
fi
# CF-087: the staged-set validator reads every spelling of a HERE reference in every staged
# member, and the set it prints is the closure it derived — not a second list nobody checks.
# tests/node-create-staged-set.sh mutates its own temporary copy of scripts/ (never this tree)
# and prints one row per arm, each naming the staged_set row it measured; those rows are the
# rows below, so one arm cannot go green by asserting nothing. CF-437 added the `nested` group
# (a .py member off scripts/ root resolves its imports against its own directory first, then the
# harness/ root), so the per-arm row counts are asserted exactly here — a group that loses a row
# is a named FAIL, not a shorter green run.
for staged_arm in spellings members derive nested; do
  staged_out=$(bash "$HERE/tests/node-create-staged-set.sh" "$staged_arm" 2>&1); staged_rc=$?
  case "$staged_arm" in
    spellings) staged_expected=4 ;;
    members)   staged_expected=3 ;;
    derive)    staged_expected=4 ;;
    nested)    staged_expected=2 ;;
    *)         staged_expected=0 ;;
  esac
  staged_rows=0
  while IFS= read -r staged_row; do
    [ -n "$staged_row" ] || continue
    case "$staged_row" in
      "  PASS  "*staged_set*)
        say "$staged_row"
        staged_rows=$((staged_rows+1)) ;;
      *)
        say "  FAIL  staged_set:$staged_arm — probe row did not name its staged_set evidence: $staged_row"
        selftest_fail ;;
    esac
  done <<< "$staged_out"
  if [ "$staged_rc" -ne 0 ] || [ "$staged_rows" -ne "$staged_expected" ]; then
    say "  FAIL  staged_set:$staged_arm — probe exited $staged_rc with $staged_rows asserted rows, expected $staged_expected"
    selftest_fail
  fi
done
rm -rf "$tmpd"

# CF-077: stub transport only; exercise the real verifier and node-create admission.
say "17. auth verification fails closed, with a pre-fix detector control"
tmpd=$(mktemp -d)
mkdir -p "$tmpd/bin" "$tmpd/before"
cp "$HERE/scripts/lib.sh" "$tmpd/before/"
# CF-291: step 6 folds the node's seed record into the verdict, so this fixture carries a
# measurable seed — a node home with a real record and its files. Without it the seed leg is a
# WARN, which now means UNVERIFIED, and these arms would measure the fixture instead of the auth
# legs they name. The seed probe is the ONE bunker exec below whose command runs for real.
mkdir -p "$tmpd/fakeroot/.hermes" "$tmpd/seed-src/prompts"
printf 'prompts/foreman.md\n' > "$tmpd/seed.manifest"
printf 'the foreman procedure\n' > "$tmpd/seed-src/prompts/foreman.md"
python3 -B "$HERE/scripts/node_seed.py" build --manifest "$tmpd/seed.manifest" \
  --repo-root "$tmpd/seed-src" --out "$tmpd/seed.tar" >/dev/null 2>&1
python3 -B "$HERE/scripts/node_seed.py" apply --tar "$tmpd/seed.tar" \
  --record "$tmpd/seed.tar.json" --home "$tmpd/fakeroot" >/dev/null 2>&1
cat > "$tmpd/bin/bunker" <<'EOF'
#!/usr/bin/env bash
# CF-224: the node reports a ROUTABLE address (TEST-NET-1, never actually routed — the stub curl
# answers for it). A loopback address is refused by the verifier now, so a fixture that echoed
# 127.0.0.1 would measure that refusal instead of the auth legs these arms name.
for a in "$@"; do
  case "$a" in *seed-applied.json*) exec bash -c "${!#}" ;; esac
  case "$a" in *node.json*) printf 'PRESENT\n%s\n' '{"bus":{"base":"http://fixture.invalid:8767"},"harness":{"name":"fixture","version":"fixture-1"}}'; exit 0 ;; esac
  case "$a" in *'p="${1:-}"'*) printf '/fixture\tfixture-1\n'; exit 0 ;; esac
  case "$a" in *hostname\ -I*) echo 192.0.2.10; exit 0 ;; esac
done
echo ALIVE fixture
EOF
cat > "$tmpd/bin/curl" <<'EOF'
#!/usr/bin/env bash
o="" u=""
while [ $# -gt 0 ]; do
  case "$1" in
    -o) o="$2"; shift 2 ;;
    -*) shift ;;
    *) u="$1"; shift ;;
  esac
done
case "$u" in */api/system/stats) c="${STATS_CODE:-404}" ;; *) c=200 ;; esac
if [ -n "$o" ] && [ "$o" != /dev/null ]; then
  printf '%s' "${STATUS_BODY:?}" > "$o"
fi
printf '%s' "$c"
EOF
chmod +x "$tmpd/bin/bunker" "$tmpd/bin/curl"
cf077_run() {
  env PATH="$tmpd/bin:$PATH" BUNKER_SERVER=fixture CRIER_URL=http://fixture.invalid:8767 \
    HOME="$tmpd/fakeroot" STATS_CODE="$1" STATUS_BODY="$2" \
    /bin/bash "$3" "${@:4}" 2>&1
}
body='{"status":"ok","auth_required":true}'
# Immutable pre-fix source, not a mock of the failure or the current implementation.
if git -C "$HERE" show bbb0719:scripts/verify-node.sh > "$tmpd/before/verify-node.sh"; then
  out=$(cf077_run 404 "$body" "$tmpd/before/verify-node.sh" --agent f); rc=$?
  if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -Fxq 'VERIFY: PASS' \
    && printf '%s\n' "$out" | grep -Eq '^  WARN  unauth_refused — /api/system/stats -> 404$'; then
    say "  PASS  pre-fix 404 incorrectly passes: fixture detects CF-077"
  else
    say "  FAIL  pre-fix 404 detector control (exit $rc)"; selftest_fail
  fi
else
  say "  FAIL  pre-fix source unavailable"; selftest_fail
fi
# 000 is its own verdict now: an unreachable port with the gateway answering inside the node is
# UNVERIFIED (exit 3), not FAIL — a transport gap is not a broken node, and calling it a failure is
# what trained operators to ignore the last line (CF-224).
out=$(cf077_run 000 "$body" "$HERE/scripts/verify-node.sh" --agent f); rc=$?
if [ "$rc" -eq 3 ] \
  && printf '%s\n' "$out" | grep -Eq '^  WARN  unauth_refused — unverified' \
  && printf '%s\n' "$out" | grep -Eq '^VERIFY: UNVERIFIED' \
  && printf '%s\n' "$out" | grep -Eq '^  PASS  agent_alive'; then
  say "  PASS  auth stats 000 -> WARN gateway_reachable, exit $rc (UNVERIFIED, not FAIL)"
else
  say "  FAIL  auth stats 000 was not reported as UNVERIFIED (exit $rc): $(printf '%s\n' "$out" | grep -E '^  (PASS|FAIL|WARN)|^VERIFY' | head -4 | tr '\n' ' ')"
  selftest_fail
fi

for c in 401 302 403 404 500 200; do
  out=$(cf077_run "$c" "$body" "$HERE/scripts/verify-node.sh" --agent f); rc=$?
  case "$c" in 401|302|403) want=0; row=PASS; summary='VERIFY: PASS' ;; *) want=1; row=FAIL; summary='VERIFY: FAIL (1)' ;; esac
  if [ "$rc" -eq "$want" ] && printf '%s\n' "$out" | grep -Fxq "$summary" \
    && printf '%s\n' "$out" | grep -Eq "^  $row  unauth_refused — /api/system/stats -> $c( |$)" \
    && printf '%s\n' "$out" | grep -Eq '^  PASS  auth_gate'; then
    say "  PASS  auth stats $c -> $row, exit $rc"
  else
    say "  FAIL  auth stats $c did not produce named $row (exit $rc)"; selftest_fail
  fi
done
for body in '{"status":"ok"}' '{"auth_required":false}' '{"auth_required":trueish}'; do
  out=$(cf077_run 401 "$body" "$HERE/scripts/verify-node.sh" --agent f); rc=$?
  if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -Eq '^  FAIL  auth_gate — /api/status -> 200;' \
    && printf '%s\n' "$out" | grep -Fxq 'VERIFY: FAIL (1)' \
    && printf '%s\n' "$out" | grep -Eq '^  PASS  unauth_refused'; then
    say "  PASS  auth marker $body -> named auth_gate FAIL, exit $rc"
  else
    say "  FAIL  auth marker $body was not refused (exit $rc)"; selftest_fail
  fi
done
say "18. node creation requires both auth legs, not just successful provisioning"
for arm in refused missing-marker closed; do
  c=401; body='{"auth_required":true}'; want=0; summary='NODE CREATED: f'
  [ "$arm" = refused ] && c=404
  [ "$arm" = missing-marker ] && body='{"status":"ok"}'
  [ "$arm" != closed ] && { want=1; summary='NODE INCOMPLETE (1)'; }
  out=$(cf077_run "$c" "$body" "$HERE/scripts/node-create.sh" --project f \
    --repo git@example.invalid:x/y.git --harness hermes --agent f); rc=$?
  row=unauth_refused; [ "$arm" = missing-marker ] && row=auth_gate
  if [ "$rc" -eq "$want" ] && printf '%s\n' "$out" | grep -Fxq "$summary" \
    && { [ "$want" -eq 0 ] || { printf '%s\n' "$out" | grep -Eq "^  FAIL  $row" \
      && ! printf '%s\n' "$out" | grep -q '^NODE CREATED:'; }; }; then
    say "  PASS  node-create $arm -> $summary, exit $rc"
  else
    say "  FAIL  node-create $arm admitted an unverified node or rejected control (exit $rc)"; selftest_fail
  fi
done
rm -rf "$tmpd"

say "19. project repo_url must name a real git root (CF-085)"
tmpd=$(mktemp -d)
git init -q -b main "$tmpd/repo"
git -C "$tmpd/repo" -c user.email=fixture@example.invalid -c user.name=fixture \
  commit -qm fixture --allow-empty
accepted=$(python3 -B "$HERE/scripts/lane_target.py" repo-url "local:$tmpd/repo" 2>&1); accepted_rc=$?
rejected=$(python3 -B "$HERE/scripts/lane_target.py" repo-url "local:$tmpd/phantom" 2>&1); rejected_rc=$?
head=$(git -C "$tmpd/repo" rev-parse HEAD)
if [ "$accepted_rc" -eq 0 ] && [ "$rejected_rc" -eq 4 ] \
  && printf '%s\n' "$accepted" | grep -Fxq "PASS repo_url 'local:$tmpd/repo' — root '$tmpd/repo' HEAD $head" \
  && printf '%s\n' "$accepted" | grep -Fxq 'repo_url: 0 rejected, 1 accepted' \
  && printf '%s\n' "$rejected" | grep -Fxq "FAIL repo_url 'local:$tmpd/phantom' — path does not exist or is not a directory" \
  && printf '%s\n' "$rejected" | grep -Fxq 'repo_url: 1 rejected, 0 accepted'; then
  say "  PASS  repo_url guard rejects a phantom local: root (1 rejected, 1 accepted)"
else
  say "  FAIL  repo_url guard fixture (accepted exit $accepted_rc, rejected exit $rejected_rc)"
  selftest_fail
fi
# CF-097: `repo-url` and `verify` probe the same kind of root, so a path whose git
# top level IS $HOME must be refused by repo-url with the reason verify already gives
# (`not_home_repo`, exit 4) instead of being reported as a valid root. HOME is set to
# the fixture, so this measures the same directory both arms resolve and never the
# host's real home.
home_root="$tmpd/fakeroot"
mkdir -p "$home_root"
git init -q -b main "$home_root"
git -C "$home_root" -c user.email=fixture@example.invalid -c user.name=fixture \
  commit -qm fixture --allow-empty
home_real=$(cd "$home_root" && pwd -P)
home_head=$(git -C "$home_real" rev-parse HEAD)
home_verify=$(env HOME="$home_real" python3 -B "$HERE/scripts/lane_target.py" verify "$home_real" 2>&1); home_verify_rc=$?
home_refused=$(env HOME="$home_real" python3 -B "$HERE/scripts/lane_target.py" repo-url "$home_real" 2>&1); home_refused_rc=$?
if [ "$home_verify_rc" -eq 4 ] && [ "$home_refused_rc" -eq 4 ] \
  && printf '%s\n' "$home_verify" | grep -A1 -F '"check": "not_home_repo"' | grep -Fq '"ok": false' \
  && printf '%s\n' "$home_refused" | grep -Fxq "FAIL repo_url '$home_real' — not_home_repo: git top level is the home directory '$home_real'" \
  && printf '%s\n' "$home_refused" | grep -Fxq 'repo_url: 1 rejected, 0 accepted'; then
  say "  PASS  repo-url refuses the home-rooted repo verify refuses (exit 4, not_home_repo)"
else
  say "  FAIL  repo-url accepted a home-rooted repo — missing not_home_repo check (verify exit $home_verify_rc, repo-url exit $home_refused_rc)"
  selftest_fail
fi
# ARM (red control): the same fixture against the revision this row was raised on
# (a32f234), which carries no home check on the repo-url arm. It must report the home
# root as an accepted root — pointed at the fixed script the control fails, so the arm
# above discriminates rather than merely passing.
if git -C "$HERE" show a32f234:scripts/lane_target.py > "$tmpd/lane_target_prefix.py" 2>/dev/null; then
  prefix_out=$(env HOME="$home_real" python3 -B "$tmpd/lane_target_prefix.py" repo-url "$home_real" 2>&1); prefix_rc=$?
  if [ "$prefix_rc" -eq 0 ] \
    && printf '%s\n' "$prefix_out" | grep -Fxq "PASS repo_url '$home_real' — root '$home_real' HEAD $home_head" \
    && ! printf '%s\n' "$prefix_out" | grep -q 'not_home_repo'; then
    say "  PASS  pre-fix a32f234 accepts the home-rooted repo — the repo-url arm is falsifiable"
  else
    say "  FAIL  the pre-fix control did not reproduce the missing not_home_repo check (exit $prefix_rc)"
    selftest_fail
  fi
else
  say "  FAIL  pre-fix source unavailable (git show a32f234:scripts/lane_target.py)"; selftest_fail
fi
rm -rf "$tmpd"

# CF-007 AC3: reclaim-before-refusal, using the shipped scripts in a local HOME.
say "20. reclaim runs before disk refusal, while check never reaps"
tmpd=$(mktemp -d)
mkdir -p "$tmpd/scripts" "$tmpd/bin" "$tmpd/fakeroot/.cache/pip"
cp "$HERE/scripts/project-node.sh" "$HERE/scripts/lib.sh" "$HERE/scripts/disk_floor.py" \
  "$HERE/scripts/reclaim_disk.py" "$tmpd/scripts/"
dd if=/dev/zero of="$tmpd/fakeroot/.cache/pip/payload" bs=4096 count=2 2>/dev/null
# CF-290: build caches are TTL-gated by the NEWEST mtime in the subtree, so this fixture
# must be genuinely stale — writing the payload moved the cache dir's own mtime to now.
touch -d '48 hours ago' "$tmpd/fakeroot/.cache/pip/payload" "$tmpd/fakeroot/.cache/pip"
cat > "$tmpd/bin/curl" <<'EOF'
#!/usr/bin/env bash
printf '200'
EOF
chmod +x "$tmpd/bin/curl"
out=$(env -i PATH="$tmpd/bin:$PATH" HOME="$tmpd/fakeroot" NODE_DISK_FLOOR=4096 \
  CRIER_URL=http://fixture.invalid /bin/bash "$tmpd/scripts/project-node.sh" \
  --apply --project fixture --layers 00 2>&1); rc=$?
reap_line=$(printf '%s\n' "$out" | awk '/^  reap  .cache\/pip —/{print NR; exit}')
fail_line=$(printf '%s\n' "$out" | awk '/^  FAIL  disk —/{print NR; exit}')
if [ "$rc" -ne 0 ] && [ -n "$reap_line" ] && [ -n "$fail_line" ] \
  && [ "$reap_line" -lt "$fail_line" ] && [ ! -e "$tmpd/fakeroot/.cache/pip" ] \
  && [ "$(printf '%s\n' "$out" | grep -c '^  FAIL  disk —')" = 1 ] \
  && printf '%s\n' "$out" | grep -Fxq 'NODE: FAIL (disk admission)'; then
  say "  PASS  pip cache reaped before one final disk FAIL; admission still refuses"
else
  say "  FAIL  reclaim-before-refusal ordering or deletion (exit $rc)"; selftest_fail
  printf '%s\n' "$out"
fi
mkdir -p "$tmpd/fakeroot/.cache/pip"
dd if=/dev/zero of="$tmpd/fakeroot/.cache/pip/payload" bs=4096 count=2 2>/dev/null
out=$(env -i PATH="$tmpd/bin:$PATH" HOME="$tmpd/fakeroot" NODE_DISK_FLOOR=4096 \
  CRIER_URL=http://fixture.invalid /bin/bash "$tmpd/scripts/project-node.sh" \
  --check --project fixture --layers 00 2>&1); rc=$?
if [ "$rc" -ne 0 ] && [ -f "$tmpd/fakeroot/.cache/pip/payload" ] \
  && [ "$(wc -c < "$tmpd/fakeroot/.cache/pip/payload")" = 8192 ] \
  && printf '%s\n' "$out" | grep -Fq 'check mode never mutates' \
  && printf '%s\n' "$out" | grep -Fxq 'NODE: FAIL (1)' \
  && printf '%s\n' "$out" | grep -Fq '  PASS  reach:https://pypi.org/simple/'; then
  say "  PASS  check preserves pip bytes, counts one disk failure and continues preflight"
else
  say "  FAIL  check mutated the cache or stopped measuring (exit $rc)"; selftest_fail
fi
# Positive control: df becomes green only after the real reclaimer removes pip.
# CF-290: age the cache the check arm just wrote — a fresh cache is now kept, so a
# non-stale fixture would leave df red and prove nothing about the reclaimer.
touch -d '48 hours ago' "$tmpd/fakeroot/.cache/pip/payload" "$tmpd/fakeroot/.cache/pip"
cat > "$tmpd/bin/df" <<'EOF'
#!/usr/bin/env bash
blocks=0
[ ! -e "$HOME/.cache/pip" ] && blocks=2097152
printf '%s\n' 'Filesystem 1024-blocks Used Available Capacity Mounted on' "fixture 2097152 0 $blocks 0% /"
EOF
chmod +x "$tmpd/bin/df"
out=$(env -i PATH="$tmpd/bin:$PATH" HOME="$tmpd/fakeroot" NODE_DISK_FLOOR=1 \
  CRIER_URL=http://fixture.invalid /bin/bash "$tmpd/scripts/project-node.sh" \
  --apply --project fixture --layers 00 2>&1); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -Fq '2.0 GB free after reclaim (freed ' \
  && printf '%s\n' "$out" | grep -Fxq 'NODE: PASS' \
  && ! printf '%s\n' "$out" | grep -q '^  FAIL'; then
  say "  PASS  re-measure admits a recovered node without a stale FAIL row"
else
  say "  FAIL  recovered node was not admitted (exit $rc)"; selftest_fail
fi
rm "$tmpd/scripts/reclaim_disk.py"
out=$(env -i PATH="$tmpd/bin:$PATH" HOME="$tmpd/fakeroot" NODE_DISK_FLOOR=4096 \
  /bin/bash "$tmpd/scripts/project-node.sh" --apply --project fixture --layers 00 2>&1); rc=$?
if [ "$rc" -eq 1 ] && [ "$(printf '%s\n' "$out" | grep -c '^  FAIL  disk_floor — reclaimer missing or unreadable:')" = 1 ] \
  && printf '%s\n' "$out" | grep -Fxq 'NODE: FAIL (1)'; then
  say "  PASS  missing reclaimer fails closed with one counted row"
else
  say "  FAIL  missing reclaimer escaped counting (exit $rc)"; selftest_fail
fi
rm -rf "$tmpd"
# CF-290: two behaviours this reclaimer did not have — a build cache is age-gated by the
# NEWEST mtime in its subtree, and an outside-root path is answered instead of spinning
# forever (at `/`, `Path("/").parent == Path("/")`, so the pre-fix walk never returned).
# Each arm is paired with the pre-fix source from c32b53c, so a revert turns it red.
cf290=$(mktemp -d)
mkdir -p "$cf290/home/.cache/pip/fresh" "$cf290/home/.cache/uv/old" "$cf290/outside"
dd if=/dev/zero of="$cf290/home/.cache/pip/fresh/blob" bs=4096 count=1 2>/dev/null
dd if=/dev/zero of="$cf290/home/.cache/uv/old/blob" bs=4096 count=1 2>/dev/null
touch -d '48 hours ago' "$cf290/home/.cache/uv/old/blob" "$cf290/home/.cache/uv/old" "$cf290/home/.cache/uv"
cf290_out=$(python3 -B "$HERE/scripts/reclaim_disk.py" run --root "$cf290/home" --json 2>&1); cf290_rc=$?
if [ "$cf290_rc" -eq 0 ] \
  && [ -f "$cf290/home/.cache/pip/fresh/blob" ] \
  && [ ! -e "$cf290/home/.cache/uv" ] \
  && printf '%s\n' "$cf290_out" | grep -Fq 'keep  .cache/pip — fresh (' \
  && printf '%s\n' "$cf290_out" | grep -Fq 'reap  .cache/uv — '; then
  say "  PASS  fresh build cache kept by the newest-subtree-mtime age gate, aged sibling reaped"
else
  say "  FAIL  build-cache age gate (exit $cf290_rc)"; selftest_fail; printf '%s\n' "$cf290_out"
fi
cat > "$cf290/probe.py" <<'EOF'
import importlib.util as util
import sys
from pathlib import Path

spec = util.spec_from_file_location("probe", sys.argv[1])
module = util.module_from_spec(spec)
spec.loader.exec_module(module)
print(module.safety_reason(Path(sys.argv[2]), Path(sys.argv[3])))
EOF
if git -C "$HERE" show c32b53c:scripts/reclaim_disk.py > "$cf290/prefix.py" 2>/dev/null; then
  mkdir -p "$cf290/pre/.cache/pip"
  dd if=/dev/zero of="$cf290/pre/.cache/pip/blob" bs=4096 count=1 2>/dev/null
  python3 -B "$cf290/prefix.py" run --root "$cf290/pre" >/dev/null 2>&1
  if [ ! -e "$cf290/pre/.cache/pip/blob" ]; then
    say "  PASS  pre-fix c32b53c reaps a fresh build cache — the age-gate arm is falsifiable"
  else
    say "  FAIL  the pre-fix control kept a fresh cache; the age-gate arm cannot discriminate"
    selftest_fail
  fi
  timeout 5s python3 -B "$cf290/probe.py" "$cf290/prefix.py" "$cf290/home" "$cf290/outside" >/dev/null 2>&1
  prefix_rc=$?
  if [ "$prefix_rc" -eq 124 ]; then
    say "  PASS  pre-fix c32b53c never returns on an outside-root path (timeout 5s -> exit 124)"
  else
    say "  FAIL  the pre-fix control returned on an outside-root path (exit $prefix_rc); the arm cannot discriminate"
    selftest_fail
  fi
else
  say "  FAIL  pre-fix source unavailable (git show c32b53c:scripts/reclaim_disk.py)"
  selftest_fail
fi
probe_out=$(timeout 20s python3 -B "$cf290/probe.py" "$HERE/scripts/reclaim_disk.py" "$cf290/home" "$cf290/outside" 2>&1); probe_rc=$?
if [ "$probe_rc" -eq 0 ] && [ "$probe_out" = "skipped:outside-root" ]; then
  say "  PASS  outside-root path returns skipped:outside-root under a bounded containment walk"
else
  say "  FAIL  outside-root containment (exit $probe_rc, output '$probe_out')"; selftest_fail
fi
rm -rf "$cf290"
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_reclaim.py" >/dev/null 2>&1; then
  say "  PASS  reclaim targets, cache+job TTL, symlink safety, protected files, dry-run and idempotence"
else
  say "  FAIL  reclaim contract"; selftest_fail
fi
# CF-323: prove legacy overwrite/renumber/write and safe regeneration.
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_master_doc_skeleton.py"; then
  say "  PASS  CF-323 master skeleton refusal, pinned mapping, dry-run and idempotence"
else
  say "  FAIL  CF-323 master skeleton contract"; selftest_fail
fi
# CF-307: the scan-scope gate must never print a green it did not measure. Its
# surface resolution is exercised arm-by-arm (unreadable dir, dangling symlink,
# root one level off, readable-but-empty, unscoped, scoped) in a python unit leg
# so a regression to the old glob/exists resolution turns the suite red.
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_scan_scope.py" >/dev/null 2>&1; then
  say "  PASS  scan scope names every surface outcome (unreadable != empty)"
else
  say "  FAIL  scan-scope surface resolution (CF-307)"; selftest_fail
fi
# CF-091 intra-family repo_url agreement: satellites of one family must carry the
# primary's repo_url, not just any valid git root (two different-but-valid roots
# both PASS per row, which is the defect this arm pins).
say "21. project repo_url satellites must agree with their primary (CF-091)"
tmpd=$(mktemp -d)
git init -q -b main "$tmpd/repo-a"
git -C "$tmpd/repo-a" -c user.email=fixture@example.invalid -c user.name=fixture \
  commit -qm fixture --allow-empty
git init -q -b main "$tmpd/repo-b"
git -C "$tmpd/repo-b" -c user.email=fixture@example.invalid -c user.name=fixture \
  commit -qm fixture --allow-empty
printf '[{"name":"fixture-primary","repo_url":"local:%s"},{"name":"fixture-primary-qa","repo_url":"local:%s"}]' \
  "$tmpd/repo-a" "$tmpd/repo-b" > "$tmpd/diverged.json"
printf '[{"name":"fixture-primary","repo_url":"local:%s"},{"name":"fixture-primary-qa","repo_url":"local:%s"}]' \
  "$tmpd/repo-a" "$tmpd/repo-a" > "$tmpd/aligned.json"
diverged=$(python3 -B "$HERE/scripts/lane_target.py" repo-url --row "$tmpd/diverged.json" 2>&1); diverged_rc=$?
aligned=$(python3 -B "$HERE/scripts/lane_target.py" repo-url --row "$tmpd/aligned.json" 2>&1); aligned_rc=$?
if [ "$diverged_rc" -ne 0 ] \
  && printf '%s\n' "$diverged" | grep -Fq "repo_url diverges from primary 'fixture-primary'" \
  && printf '%s\n' "$diverged" | grep -Fq '[fixture-primary]' \
  && printf '%s\n' "$diverged" | grep -Fq '[fixture-primary-qa]' \
  && [ "$aligned_rc" -eq 0 ] \
  && printf '%s\n' "$aligned" | grep -Fq 'repo_url: 0 rejected, 2 accepted'; then
  say "  PASS  repo_url family agreement: diverged fixture rejected naming both lanes, aligned accepted"
else
  say "  FAIL  repo_url family agreement (diverged exit $diverged_rc, aligned exit $aligned_rc)"
  selftest_fail
fi
rm -rf "$tmpd"

# BEGIN census-fail-closed
# CF-089: exercise the mirrored README recipe through real curl/jq, not stubs.
# Each invocation owns a timeout-bounded server and its cleanup.
# CF-117: the fixture binds an EPHEMERAL port and publishes it via --port-file, so two
# gate instances running in the same scheduler slot cannot bind, or answer, each other's port.
cf089_run() {
  local mode="$1" fixture ready=0 attempt port=
  local tmpd
  tmpd=$(mktemp -d)
  timeout 20s python3 -B "$HERE/docs/audits/cf089-census-standin.py" \
    --mode "$mode" --port 0 --port-file "$tmpd/port" >"$tmpd/server.log" 2>&1 &
  fixture=$!
  for attempt in {1..50}; do
    port=$(head -n 1 "$tmpd/port" 2>/dev/null || :)
    if [ -n "$port" ] \
      && curl -fsS --max-time 1 "http://127.0.0.1:$port/api/v1/projects?limit=1" >/dev/null 2>&1; then
      ready=1; break
    fi
    kill -0 "$fixture" 2>/dev/null || break
    sleep 0.05
  done
  if [ "$ready" -eq 1 ] && kill -0 "$fixture" 2>/dev/null; then
    BASE="http://127.0.0.1:$port" timeout 10s bash "$HERE/docs/audits/cf089-census-recipe.sh" \
      >"$tmpd/stdout" 2>"$tmpd/stderr"; rc=$?
    census_stdout=$(cat "$tmpd/stdout")
    out=$(cat "$tmpd/stderr")
  else
    rc=99; census_stdout=
    out="fixture did not start on port ${port:-unknown}: $(cat "$tmpd/server.log")"
  fi
  kill "$fixture" 2>/dev/null || :
  wait "$fixture" 2>/dev/null || :
  rm -rf "$tmpd"
}

say "22. census refuses a failed fetch at a later offset"
cf089_run fetch
if [ "$rc" -eq 1 ] && [ -z "$census_stdout" ] \
  && printf '%s\n' "$out" | grep -Fxq 'census: fetch failed at offset=500'; then
  say "  PASS  census fetch failure -> offset=500, exit $rc, no census printed"
else
  say "  FAIL  census fetch guard (exit $rc): $out"; selftest_fail
fi

say "23. census refuses a non-2xx page"
cf089_run broken
if [ "$rc" -eq 1 ] && [ -z "$census_stdout" ] \
  && [ "$out" = 'census: HTTP 502 at offset=500; refusing to count' ]; then
  say "  PASS  census HTTP 502 -> offset=500, exit $rc, no census printed"
else
  say "  FAIL  census HTTP guard (exit $rc): $out"; selftest_fail
fi

say "24. census requires a projects array even on HTTP 200"
for mode in missing-projects wrong-projects nonjson; do
  cf089_run "$mode"
  if [ "$rc" -eq 1 ] && [ -z "$census_stdout" ] \
    && [ "$out" = 'census: missing or invalid .projects array at offset=500' ]; then
    say "  PASS  census $mode -> named .projects refusal, exit $rc, no census printed"
  else
    say "  FAIL  census .projects guard ($mode, exit $rc): $out"; selftest_fail
  fi
done

say "25. census compares all received rows with the first reported total"
cf089_run short
if [ "$rc" -eq 1 ] && [ -z "$census_stdout" ] \
  && [ "$out" = 'census: rows received=865 != total reported=866; refusing to count' ]; then
  say "  PASS  census short page -> rows received=865, total reported=866, exit $rc, no census printed"
else
  say "  FAIL  census row-total guard (exit $rc): $out"; selftest_fail
fi

say "26. healthy census counts matching rows on both sides of the page boundary"
cf089_run healthy
expected=$(printf '%s\n' 2 'code-factory enabled=true admission=cooldown parent=x' \
  'code-factory enabled=true admission=cooldown parent=x')
if [ "$rc" -eq 0 ] && [ -z "$out" ] && [ "$census_stdout" = "$expected" ]; then
  say "  PASS  census healthy -> 2 matching rows, exact row format, exit $rc"
else
  say "  FAIL  census healthy path (exit $rc): $out / $census_stdout"; selftest_fail
fi

say "27. census still refuses a missing total"
cf089_run nototal
if [ "$rc" -eq 1 ] && [ -z "$census_stdout" ] \
  && [ "$out" = 'census: the scheduler answered without a total; refusing to count' ]; then
  say "  PASS  census missing total -> named refusal, exit $rc, no census printed"
else
  say "  FAIL  census missing-total guard (exit $rc): $out"; selftest_fail
fi

say "28. README census and executable mirror agree except for BASE"
if python3 - "$HERE" <<'PY'
from pathlib import Path
import sys

root = Path(sys.argv[1])
lanes = (root / "README.md").read_text().split("## The lanes\n", 1)[1]
block = lanes.split("```bash\n", 1)[1].split("\n```", 1)[0]
mirror = (root / "docs/audits/cf089-census-recipe.sh").read_text().splitlines()
assert mirror[0] == "#!/usr/bin/env bash"
assert mirror[1].startswith('# Verbatim README.md "The lanes" census recipe')
assert block.splitlines()[1] == "BASE=http://127.0.0.1:9090"
assert mirror[3] == 'BASE="${BASE:-http://127.0.0.1:9090}"'
mirror[3] = "BASE=http://127.0.0.1:9090"
assert "\n".join(mirror[2:]) == block, "README census differs from executable mirror"
PY
then
  say "  PASS  census README/mirror byte parity (BASE parameterisation only)"
else
  say "  FAIL  census README/mirror drift"; selftest_fail
fi
# END census-fail-closed

say "29. a workdir board that is not the published board is named as drift (CF-114)"
tmpd=$(fixture_root) || tmpd=
if [ -n "$tmpd" ] && python3 - "$HERE" "$tmpd" <<'PY'
from pathlib import Path
import json
import shutil
import sys

root, fixture = map(Path, sys.argv[1:])
# CF-503: an empty/relative root would put every arm in the current directory (the checkout).
if not fixture.is_absolute() or fixture.resolve() == root.resolve():
    raise SystemExit(f"refusing to build the board-drift fixture at '{fixture}': not a throwaway root")
board = Path(".coding-hermes/board")
published = fixture / "published"
published.mkdir()
for name in ("tasks.jsonl", "events.jsonl"):
    shutil.copyfile(root / board / name, published / name)
lines = (published / "tasks.jsonl").read_bytes().splitlines(keepends=True)
records = [json.loads(line) for line in lines]
flipped = next(i for i, row in enumerate(records) if row["status"] == "complete")
deleted = next(i for i in reversed(range(len(records))) if i != flipped)
(fixture / "expected").write_text(
    f"{records[flipped]['id']} {records[deleted]['id']} {len(lines) - 1} {len(lines)}\n"
)
for arm in ("red", "green", "zero", "missing", "malformed", "nonobject", "event-drift"):
    target = fixture / arm / board
    target.mkdir(parents=True)
    for name in ("tasks.jsonl", "events.jsonl"):
        shutil.copyfile(published / name, target / name)
    if arm == "red":
        mutated = lines.copy()
        row = dict(records[flipped], status="pending")
        mutated[flipped] = (json.dumps(row) + "\n").encode()
        del mutated[deleted]
        (target / "tasks.jsonl").write_bytes(b"".join(mutated))
    elif arm == "zero":
        (target / "tasks.jsonl").write_bytes(b"")
    elif arm == "missing":
        (target / "events.jsonl").unlink()
    elif arm in ("malformed", "nonobject"):
        mutated = lines.copy()
        mutated[1] = b"{\n" if arm == "malformed" else b"null\n"
        (target / "tasks.jsonl").write_bytes(b"".join(mutated))
    elif arm == "event-drift":
        with (target / "events.jsonl").open("ab") as stream:
            stream.write(b"\n")
# CF-326 arms: corrupt-identical events, a row with an unparseable id, and a
# doubly-empty board. published-corrupt / published-empty are separate published
# copies so the shared published board stays clean for the other arms.
corrupt = fixture / "published-corrupt"
shutil.copytree(published, corrupt)
(corrupt / "events.jsonl").write_bytes(b'{"event_type": "created"\n')
empty_published = fixture / "published-empty"
shutil.copytree(published, empty_published)
(empty_published / "tasks.jsonl").write_bytes(b"")
for arm, source in (
    ("corrupt-events", corrupt),
    ("bad-id", published),
    ("empty-both", empty_published),
):
    target = fixture / arm / board
    target.mkdir(parents=True)
    for name in ("tasks.jsonl", "events.jsonl"):
        shutil.copyfile(source / name, target / name)
    if arm == "bad-id":
        mutated = lines.copy()
        row = dict(records[1])
        del row["id"]
        mutated[1] = (json.dumps(row) + "\n").encode()
        (target / "tasks.jsonl").write_bytes(b"".join(mutated))
PY
then
  read -r flipped deleted red_count published_count < "$tmpd/expected"
  # CF-326 adds four arms: corrupt-identical events on both sides (parse, not
  # hash), a task row whose id is unparseable (counted as divergent, reason
  # named), a doubly-empty board (exactly one verdict), and usage errors (exit 2
  # with usage, distinct from drift). corrupt-events / empty-both carry their own
  # published copy; usage arms name no workdir at all.
  for arm in red green zero missing malformed nonobject event-drift \
    corrupt-events bad-id empty-both usage-flag usage-path; do
    expected_rc=1
    expected_result='RESULT: DRIFT ('
    pubdir="$tmpd/published"
    case "$arm" in
      red) expected="FAIL  board rows — $red_count vs $published_count rows; 2 divergent ids: " ;;
      green) expected_rc=0; expected_result='RESULT: OK'; expected="PASS  board rows — $published_count vs $published_count rows; 0 divergent ids: none" ;;
      zero) expected='FAIL  board rows — tasks.jsonl has 0 rows on workdir' ;;
      missing) expected='FAIL  workdir files — events.jsonl:' ;;
      malformed) expected='FAIL  workdir tasks.jsonl line 2 — invalid JSON:' ;;
      nonobject) expected='FAIL  workdir tasks.jsonl line 2 — expected JSON object' ;;
      event-drift) expected='FAIL  byte parity events.jsonl — bytes differ' ;;
      corrupt-events) pubdir="$tmpd/published-corrupt"; expected='FAIL  workdir events.jsonl line 1 — invalid JSON:' ;;
      bad-id) expected='FAIL  workdir tasks.jsonl line 2 — missing or invalid id' ;;
      empty-both) pubdir="$tmpd/published-empty"; expected='FAIL  board rows — tasks.jsonl has 0 rows on workdir and published' ;;
      usage-flag) expected_rc=2; expected='usage:'; expected_result='' ;;
      usage-path) expected_rc=2; expected='not a readable directory'; expected_result='' ;;
    esac
    case "$arm" in
      usage-flag)
        out=$(python3 -B "$HERE/scripts/board_drift.py" check --bogus-flag 2>&1); rc=$? ;;
      usage-path)
        out=$(python3 -B "$HERE/scripts/board_drift.py" check --workdir "$tmpd/no-such-dir" 2>&1); rc=$? ;;
      *)
        out=$(python3 -B "$HERE/scripts/board_drift.py" check --workdir "$tmpd/$arm" \
          --published-dir "$pubdir" 2>&1); rc=$? ;;
    esac
    if [ "$rc" -eq "$expected_rc" ] \
      && printf '%s\n' "$out" | grep -Fq "$expected" \
      && { [ -z "$expected_result" ] || printf '%s\n' "$out" | grep -Fq "$expected_result"; } \
      && ! printf '%s\n' "$out" | grep -Fq 'Traceback (most recent call last)'; then
      extra=0
      case "$arm" in
        red)
          if { ! printf '%s\n' "$out" | grep -Fq "$flipped: workdir=pending published=complete" \
            || ! printf '%s\n' "$out" | grep -Fxq "FAIL  board missing ids — $deleted" \
            || ! printf '%s\n' "$out" | grep -E "^FAIL  board rows —" | grep -Fq "$flipped" \
            || ! printf '%s\n' "$out" | grep -E "^FAIL  board rows —" | grep -Fq "$deleted"; }; then
            extra=1
          fi ;;
        corrupt-events)
          # Identical corruption must fail on BOTH parsed sides, not only parity.
          printf '%s\n' "$out" | grep -Fq 'FAIL  published events.jsonl line 1 — invalid JSON:' || extra=1 ;;
        bad-id)
          # The unparseable id is counted as divergent with its reason named.
          printf '%s\n' "$out" | grep -E "^FAIL  board rows —" | grep -Fq 'workdir:line 2 missing or invalid id' || extra=1 ;;
        empty-both)
          # Exactly one verdict for the doubly-empty board — no FAIL/PASS pair.
          [ "$(printf '%s\n' "$out" | grep -Fc 'board rows')" -eq 1 ] || extra=1
          printf '%s\n' "$out" | grep -Fq 'PASS  board rows' && extra=1 ;;
        usage-flag)
          printf '%s\n' "$out" | grep -Fq 'board_drift.py' || extra=1 ;;
        usage-path)
          printf '%s\n' "$out" | grep -Fq 'usage:' || extra=1 ;;
      esac
      if [ "$extra" -eq 1 ]; then
        case "$arm" in
          red) say "  FAIL  publish-drift red fixture omitted a divergent id" ;;
          *) say "  FAIL  publish-drift $arm fixture: named sub-assertion failed" ;;
        esac
        selftest_fail
        printf '%s\n' "$out"
      else
        say "  PASS  publish-drift $arm fixture, exit $rc"
      fi
    else
      say "  FAIL  publish-drift $arm fixture (exit $rc)"; selftest_fail
      printf '%s\n' "$out"
    fi
  done
else
  say "  FAIL  publish-drift fixture setup (fixture root '${tmpd}' — empty means mktemp -d could not build a throwaway directory, so the arms would land in the checkout)"; selftest_fail
fi
# ch:trace row=CF-128 spec=AGENTS.md#rules wave=none:serial test=tests/selftest.sh::drift-head-ancestry doc=none:board-row prompt=none:foreman-brief evidence=tests/selftest.sh::drift-head-ancestry witness=none:local-fixture verdict=none:foreman-judges commit=none:self-referential-hash memory=none:foreman-writes
# CF-128: every arm above passes --published-dir, and that flag suppresses the HEAD-ancestry leg
# outright (`if not args.no_head and not args.published_dir`). The documented Git form — a real
# --ref and no published dir — therefore had no arm at all: the whole block could be deleted and
# this suite still printed SELFTEST: PASS. These two arms drive that form in both directions on a
# scratch repository whose board matches its own ref, so the ancestry row alone decides the verdict.
drift_fixture_git() {  # $1=repo, rest=git args — hermetic identity, no host hooks or global config
  local repo="$1"; shift
  env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null \
    git -C "$repo" -c user.email=fixture@example.invalid -c user.name=fixture \
      -c commit.gpgsign=false -c core.hooksPath=/dev/null "$@"
}
drift_git_form() {  # $1=repo $2=ref -> prints the tool report, returns the tool's exit status
  env -u GIT_DIR -u GIT_WORK_TREE GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null \
    python3 -B "$HERE/scripts/board_drift.py" check --workdir "$1" --ref "$2" 2>&1
}
drift_git_form_committed() {  # $1=repo $2=ref -> committed-tree mode report (CF-476)
  env -u GIT_DIR -u GIT_WORK_TREE GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null \
    python3 -B "$HERE/scripts/board_drift.py" check --workdir "$1" --ref "$2" --committed 2>&1
}
drift_repo="$tmpd/head-ancestry"
mkdir -p "$drift_repo/.coding-hermes/board"
printf '%s\n' '{"id":"CF-001","title":"fixture","status":"pending"}' \
  > "$drift_repo/.coding-hermes/board/tasks.jsonl"
printf '%s\n' '{"event_type":"created","target_id":"CF-001"}' \
  > "$drift_repo/.coding-hermes/board/events.jsonl"
drift_fixture_git "$drift_repo" init -q -b main \
  && drift_fixture_git "$drift_repo" add -A \
  && drift_fixture_git "$drift_repo" commit -qm 'board fixture' \
  && drift_fixture_git "$drift_repo" commit -qm 'ref tip' --allow-empty
drift_base=$(drift_fixture_git "$drift_repo" rev-parse HEAD~1 2>/dev/null)
drift_tip=$(drift_fixture_git "$drift_repo" rev-parse HEAD 2>/dev/null)
if [ -n "$drift_base" ] && [ -n "$drift_tip" ]; then
  # Green direction: HEAD is the first commit and --ref names the second -> PASS row, RESULT: OK.
  drift_fixture_git "$drift_repo" checkout -q --detach "$drift_base"
  drift_out=$(drift_git_form "$drift_repo" main); drift_rc=$?
  if [ "$drift_rc" -eq 0 ] \
    && printf '%s\n' "$drift_out" | grep -Fq 'PASS  HEAD ancestry' \
    && printf '%s\n' "$drift_out" | grep -Fxq 'RESULT: OK' \
    && ! printf '%s\n' "$drift_out" | grep -Fq 'Traceback (most recent call last)'; then
    say "  PASS  git-form ancestry present (HEAD=$drift_base ancestor of main=$drift_tip) -> RESULT: OK"
  else
    say "  FAIL  git-form ancestry present (exit $drift_rc)"; selftest_fail
    printf '%s\n' "$drift_out"
  fi
  # Red direction: a sibling commit off the same base is NOT an ancestor of --ref -> FAIL + DRIFT.
  # `1 failed` is asserted exactly: every other row of this fixture is green, so a widening gap
  # elsewhere in the tool cannot make this arm pass for the wrong reason.
  drift_fixture_git "$drift_repo" checkout -q --detach "$drift_base" \
    && drift_fixture_git "$drift_repo" commit -qm 'sibling' --allow-empty
  drift_sibling=$(drift_fixture_git "$drift_repo" rev-parse HEAD 2>/dev/null)
  drift_out=$(drift_git_form "$drift_repo" main); drift_rc=$?
  if [ "$drift_rc" -eq 1 ] \
    && printf '%s\n' "$drift_out" | grep -Fq "FAIL  HEAD ancestry — HEAD=$drift_sibling main=$drift_tip; " \
    && printf '%s\n' "$drift_out" | grep -Fxq 'RESULT: DRIFT (1 failed)' \
    && ! printf '%s\n' "$drift_out" | grep -Fq 'Traceback (most recent call last)'; then
    say "  PASS  git-form ancestry absent (HEAD=$drift_sibling not an ancestor of main=$drift_tip) -> RESULT: DRIFT"
  else
    say "  FAIL  git-form ancestry absent (exit $drift_rc)"; selftest_fail
    printf '%s\n' "$drift_out"
  fi
  # CF-476: --committed measures HEAD's committed board against the ref and NAMES an
  # uncommitted worktree delta instead of grading it. Three directions on the same
  # fixture repo: clean -> OK; worktree-only row -> OK plus a NOTE naming the id while
  # the default mode still reds the same tree (the pre-fix behaviour); a genuinely
  # divergent COMMITTED row -> DRIFT, exit 1.
  drift_fixture_git "$drift_repo" checkout -q --detach "$drift_base" \
    && drift_fixture_git "$drift_repo" reset -q --hard
  drift_out=$(drift_git_form_committed "$drift_repo" main); drift_rc=$?
  if [ "$drift_rc" -eq 0 ] \
    && printf '%s\n' "$drift_out" | grep -Fxq 'RESULT: OK' \
    && printf '%s\n' "$drift_out" | grep -Fq 'NOTE  worktree — tasks.jsonl: identical to HEAD' \
    && ! printf '%s\n' "$drift_out" | grep -Fq 'Traceback (most recent call last)'; then
    say "  PASS  committed mode on a clean tree -> RESULT: OK"
  else
    say "  FAIL  committed mode on a clean tree (exit $drift_rc)"; selftest_fail
    printf '%s\n' "$drift_out"
  fi
  drift_marker=CF-976-worktree-only
  printf '%s\n' "{\"id\":\"$drift_marker\",\"title\":\"worktree-only\",\"status\":\"pending\"}" \
    >> "$drift_repo/.coding-hermes/board/tasks.jsonl"
  drift_out=$(drift_git_form_committed "$drift_repo" main); drift_rc=$?
  drift_old=$(drift_git_form "$drift_repo" main); drift_old_rc=$?
  if [ "$drift_rc" -eq 0 ] \
    && printf '%s\n' "$drift_out" | grep -Fxq 'RESULT: OK' \
    && printf '%s\n' "$drift_out" | grep -Fq "NOTE  worktree — tasks.jsonl: differs from HEAD — uncommitted ids: $drift_marker" \
    && ! printf '%s\n' "$drift_out" | grep -Fq 'FAIL  '; then
    if [ "$drift_old_rc" -ne 0 ] && printf '%s\n' "$drift_old" | grep -Fq 'RESULT: DRIFT' \
      && printf '%s\n' "$drift_old" | grep -Fq "FAIL  board extra ids — $drift_marker"; then
      say "  PASS  committed mode names the worktree-only row ($drift_marker) and stays OK; default mode still reds that tree"
    else
      say "  FAIL  default mode did not red the worktree-only row (exit $drift_old_rc); the committed arm proves nothing on its own"; selftest_fail
      printf '%s\n' "$drift_old"
    fi
  else
    say "  FAIL  committed mode on a worktree-only row (exit $drift_rc)"; selftest_fail
    printf '%s\n' "$drift_out"
  fi
  drift_fixture_git "$drift_repo" add -A \
    && drift_fixture_git "$drift_repo" commit -qm 'fixture: divergent committed row'
  drift_out=$(drift_git_form_committed "$drift_repo" main); drift_rc=$?
  if [ "$drift_rc" -eq 1 ] \
    && printf '%s\n' "$drift_out" | grep -Fq 'RESULT: DRIFT (' \
    && printf '%s\n' "$drift_out" | grep -Fq "FAIL  board extra ids — $drift_marker"; then
    say "  PASS  committed mode reds a genuinely divergent COMMITTED row"
  else
    say "  FAIL  committed mode on a committed divergence (exit $drift_rc)"; selftest_fail
    printf '%s\n' "$drift_out"
  fi
  drift_out=$(env -u GIT_DIR -u GIT_WORK_TREE GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null \
    python3 -B "$HERE/scripts/board_drift.py" check --workdir "$drift_repo" --ref main \
    --committed --published-dir "$tmpd" 2>&1); drift_rc=$?
  if [ "$drift_rc" -eq 2 ] \
    && printf '%s\n' "$drift_out" | grep -Fq 'cannot be combined with --published-dir'; then
    say "  PASS  committed mode refuses --published-dir as a usage error (exit 2)"
  else
    say "  FAIL  committed mode + --published-dir was not a usage error (exit $drift_rc)"; selftest_fail
    printf '%s\n' "$drift_out"
  fi
else
  say "  FAIL  git-form ancestry fixture setup"; selftest_fail
fi
rm -rf "$tmpd"

say "30. README Status rows 1 and 3 cite the interpreter-qualified --check"
# Status rows "Hermes in a bunker + HTTP gateway over tailnet" and "Node inference credential"
# bind to `HERMES_PYTHON_BIN=python3.12 scripts/harness/install-hermes.sh --check`: on this
# host's default python3 (3.14) the unqualified command stops at `FAIL python` and never
# reaches the `inference_key` row they are cited for. A row's prose may also mention the bare
# variable — only the qualified command binds the row, so that is what this arm requires.
# A renamed row must be re-bound, not silently dropped (CF-093).
status_rows_missing_qualifier() {  # $1=README $2=repo root -> prints one line per offending Status row, returns 1 if any
  local readme="$1" rc=0 label row
  for label in 'Hermes in a bunker + HTTP gateway over tailnet' 'Node inference credential'; do
    row=$(grep '^|' "$readme" | grep -F "$label" | head -1)
    if [ -z "$row" ]; then
      echo "absent-row: $label"; rc=1
    elif ! printf '%s' "$row" | grep -Fq 'HERMES_PYTHON_BIN=python3.12 scripts/harness/install-hermes.sh --check'; then
      echo "missing-qualifier: $label"; rc=1
    fi
  done
  return $rc
}
if status_rows_missing_qualifier "$HERE/README.md" "$HERE" >/dev/null; then
  say "  PASS  README Status rows 1 and 3 cite the interpreter-qualified --check"
else
  say "  FAIL  README Status row lost its interpreter-qualified --check: $(status_rows_missing_qualifier "$HERE/README.md" "$HERE" | tr '\n' ' ')"
  selftest_fail
fi
# negative fixture: a README whose Status rows lost the qualified command must be refused
tmpd=$(mktemp -d)
sed 's/HERMES_PYTHON_BIN=python3\.12 //g' "$HERE/README.md" > "$tmpd/README.md"
if status_rows_missing_qualifier "$tmpd/README.md" "$HERE" >/dev/null; then
  say "  FAIL  a README whose Status rows lost the qualified command was accepted"; selftest_fail
else
  say "  PASS  unqualified Status rows refused ($(status_rows_missing_qualifier "$tmpd/README.md" "$HERE" | tr '\n' ' '))"
fi
rm -rf "$tmpd"
# ch:trace row=CF-127 spec=specs/HARNESS.md wave=none:serial test=tests/selftest.sh::pip-log-path doc=docs/audits/code-factory-CF-127-fix-2026-11-03.md prompt=none:foreman-brief evidence=docs/audits/code-factory-CF-127-fix-2026-11-03.md witness=tests/selftest.sh::pip-log-path verdict=none:foreman-judges commit=none:self-referential-hash memory=none:foreman-writes
# BEGIN pip-log-path
say "31. Hermes pip logs are private per run and distinguish filesystem failures (CF-127)"
tmpd=$(fixture_root) || tmpd=
# Use a private equivalent of /tmp/hermes-install.log here: the suite must not
# modify a host's existing log. The audit captures the literal /tmp reproduction.
if [ -n "$tmpd" ] && python3 - "$HERE" "$tmpd" <<'PY'
from pathlib import Path
import shutil
import sys

root, fixture = map(Path, sys.argv[1:])
# CF-503: an empty/relative root would put bin/, home/ and scripts/ in the current directory.
if not fixture.is_absolute() or fixture.resolve() == root.resolve():
    raise SystemExit(f"refusing to build the pip-log fixture at '{fixture}': not a throwaway root")
(fixture / "bin").mkdir()
(fixture / "home").mkdir()
(fixture / "scripts" / "harness").mkdir(parents=True)
shutil.copyfile(root / "scripts/lib.sh", fixture / "scripts/lib.sh")
# harness-vars.sh is the §5 contract every adapter sources (CF-229): a spliced copy of an adapter
# is only meaningful with the library beside it.
shutil.copyfile(root / "scripts/harness/harness-vars.sh", fixture / "scripts/harness/harness-vars.sh")
source = (root / "scripts/harness/install-hermes.sh").read_text()
start = source.index('    "$PYTHON_BIN" -m venv')
end = source.index('\n  else\n    note "already installed:', start)
legacy = '''    "$PYTHON_BIN" -m venv "$VENV" || { bad "venv" "creation failed"; exit 1; }
    "$VENV/bin/python" -m pip install --no-cache-dir "hermes-agent==$PIN" >"$PIP_FIXTURE/hermes-install.log" 2>&1 \\
      && ok "install" "$("$VENV/bin/hermes" --version 2>/dev/null | head -1)" \\
      || { bad "install" "pip failed — /tmp/hermes-install.log"; exit 1; }'''
(fixture / "scripts/harness/old.sh").write_text(source[:start] + legacy + source[end:])
fixed = fixture / "hermes-install.log"
fixed.touch(mode=0o600)
fixed.chmod(0o444)
stubs = {
    "python3": '''#!/usr/bin/env bash
set -uo pipefail
case "$*" in
  --version) echo 'Python 3.12.3' ;;
  '-m venv '*)
    mkdir -p "$3/bin"
    cp "$PIP_FIXTURE/bin/python3" "$3/bin/python"
    ;;
  '-m pip install --no-cache-dir hermes-agent==0.19.0')
    echo 'pip invoked' >> "$PIP_FIXTURE/pip.calls"
    echo 'fixture pip output'
    if [ "${FIXTURE_PIP_RC:-23}" -eq 0 ]; then
      cp "$PIP_FIXTURE/bin/hermes.stub" "$HOME/hermes-venv/bin/hermes"
    fi
    exit "${FIXTURE_PIP_RC:-23}"
    ;;
  *) exit 99 ;;
esac
''',
    "hermes.stub": "#!/usr/bin/env bash\necho 'hermes fixture 0.19.0'\n",
    "ss": "#!/usr/bin/env bash\nexit 1\n",
    "mktemp": '''#!/usr/bin/env bash
if [ "${FIXTURE_LOG_DENY:-0}" = 1 ]; then
  echo "fixture: $1: Permission denied" >&2
  exit 1
fi
exec /usr/bin/mktemp "$@"
''',
}
for name, text in stubs.items():
    path = fixture / "bin" / name
    path.write_text(text)
    path.chmod(0o755)
PY
then
  pip_fixture_run() {
    env LC_ALL=C PATH="$tmpd/bin:/usr/bin:/bin" HOME="$tmpd/fakeroot" \
      PIP_FIXTURE="$tmpd" HERMES_PYTHON_BIN=python3 HERMES_PIN=0.19.0 \
      NODE_GATEWAY_PORT=10800 FAILED=0 FIXTURE_PIP_RC="${pip_fixture_rc:-23}" \
      FIXTURE_LOG_DENY="${pip_fixture_deny:-0}" /bin/bash "$@"
  }
  old_out=$(pip_fixture_run "$tmpd/scripts/harness/old.sh" --apply 2>&1); rc=$?
  expected="$(grep -nF '>"$PIP_FIXTURE/hermes-install.log"' "$tmpd/scripts/harness/old.sh" | cut -d: -f1)"
  expected="$tmpd/scripts/harness/old.sh: line $expected: $tmpd/hermes-install.log: Permission denied"
  if [ "$rc" -eq 1 ] && [ ! -e "$tmpd/pip.calls" ] \
    && [ "$(printf '%s\n' "$old_out" | grep -Fxc -- "$expected")" = 1 ] \
    && [ "$(printf '%s\n' "$old_out" | grep -Fxc '  FAIL  install — pip failed — /tmp/hermes-install.log')" = 1 ]; then
    say "  PASS  pip-log old shape: permission denied, exact misleading row, pip not invoked"
  else
    say "  FAIL  pip-log old shape did not reproduce the red fixture"; selftest_fail
  fi
  before_check=$(pip_fixture_run "$HERE/scripts/harness/install-hermes.sh" --check 2>&1); rc=$?
  shopt -s nullglob
  logs=("$tmpd/fakeroot"/.hermes-install-*.log)
  expected='  FAIL  binary — absent — run --apply'
  if [ "$rc" -eq 1 ] && [ "${#logs[@]}" -eq 0 ] && [ ! -e "$tmpd/pip.calls" ] \
    && [ "$(printf '%s\n' "$before_check" | grep -Fxc -- "$expected")" = 1 ] \
    && [ "$(printf '%s\n' "$before_check" | grep -Fxc 'HERMES: FAIL (3)')" = 1 ]; then
    say "  PASS  pip-log --check: unchanged absent-binary rows, no log or pip invocation"
  else
    say "  FAIL  pip-log --check wrote a log or changed check behaviour"; selftest_fail
  fi
  for run in 1 2; do
    out=$(pip_fixture_run "$HERE/scripts/harness/install-hermes.sh" --apply 2>&1); rc=$?
    logs=("$tmpd/fakeroot"/.hermes-install-*.log)
    pip_log=$(printf '%s\n' "$out" | sed -n 's/^  FAIL  install — pip exited 23 — log: //p')
    expected="  FAIL  install — pip exited 23 — log: $pip_log"
    if [ "$rc" -eq 1 ] && [ "${#logs[@]}" -eq "$run" ] \
      && [ "$(printf '%s\n' "$out" | grep -Fxc -- "$expected")" = 1 ] \
      && [[ "$pip_log" == "$tmpd/fakeroot/.hermes-install-10800."*.log ]] \
      && [ "$(stat -c %a "$pip_log" 2>/dev/null)" = 600 ] \
      && [ "$(grep -Fxc 'fixture pip output' "$pip_log" 2>/dev/null)" = 1 ] \
      && [ "$(grep -Fxc 'pip invoked' "$tmpd/pip.calls" 2>/dev/null)" -eq "$run" ] \
      && [ "$(stat -c %a "$tmpd/hermes-install.log")" = 444 ]; then
      say "  PASS  pip-log new shape run $run: pip rc 23, distinct HOME log mode 600, fixed file untouched"
    else
      say "  FAIL  pip-log new shape run $run did not distinguish pip's failure"; selftest_fail
    fi
  done
  pip_fixture_deny=1
  out=$(pip_fixture_run "$HERE/scripts/harness/install-hermes.sh" --apply 2>&1); rc=$?
  template="$tmpd/fakeroot/.hermes-install-10800.XXXXXXXX.log"
  expected="  FAIL  install_log — cannot create $template — fixture: $template: Permission denied"
  if [ "$rc" -eq 1 ] && [ "$(printf '%s\n' "$out" | grep -Fxc -- "$expected")" = 1 ] \
    && [ "$(grep -Fxc 'pip invoked' "$tmpd/pip.calls")" = 2 ]; then
    say "  PASS  pip-log creation failure: exact filesystem row, pip not invoked"
  else
    say "  FAIL  pip-log creation failure was misreported"; selftest_fail
  fi
  pip_fixture_deny=0
  pip_fixture_rc=0
  out=$(pip_fixture_run "$HERE/scripts/harness/install-hermes.sh" --apply 2>&1); rc=$?
  expected='  PASS  install — hermes fixture 0.19.0'
  logs=("$tmpd/fakeroot"/.hermes-install-*.log)
  if [ "$rc" -eq 1 ] && [ "$(printf '%s\n' "$out" | grep -Fxc -- "$expected")" = 1 ] \
    && [ "${#logs[@]}" -eq 3 ] && [ "$(grep -Fxc 'pip invoked' "$tmpd/pip.calls")" = 3 ]; then
    say "  PASS  pip-log successful install proceeds despite the unwritable fixed file"
  else
    say "  FAIL  pip-log successful install did not proceed"; selftest_fail
  fi
  after_check=$(pip_fixture_run "$HERE/scripts/harness/install-hermes.sh" --check 2>&1); rc=$?
  logs=("$tmpd/fakeroot"/.hermes-install-*.log)
  expected="  PASS  binary — $tmpd/fakeroot/hermes-venv/bin/hermes"
  if [ "$rc" -eq 1 ] && [ "${#logs[@]}" -eq 3 ] \
    && [ "$(grep -Fxc 'pip invoked' "$tmpd/pip.calls")" = 3 ] \
    && [ "$(printf '%s\n' "$after_check" | grep -Fxc -- "$expected")" = 1 ] \
    && [ "$(printf '%s\n' "$after_check" | grep -Fxc 'HERMES: FAIL (2)')" = 1 ]; then
    say "  PASS  pip-log installed --check: unchanged binary rows, no new log or pip invocation"
  else
    say "  FAIL  pip-log installed --check changed behaviour"; selftest_fail
  fi
  shopt -u nullglob
  unset -f pip_fixture_run
  unset pip_fixture_rc pip_fixture_deny
else
  say "  FAIL  pip-log fixture setup (fixture root '${tmpd}' — empty means mktemp -d could not build a throwaway directory)"; selftest_fail
fi
rm -rf "$tmpd"
# END pip-log-path

# BEGIN cf183-pinned-harness
say "31b. Hermes certifies the pinned venv binary, not a host-provided command (CF-183)"
tmpd=$(mktemp -d)
mkdir -p "$tmpd/bin"
cat > "$tmpd/bin/hermes" <<'EOF'
#!/bin/sh
echo 'Hermes Agent v9.9.9-not-the-pin'
EOF
cat > "$tmpd/bin/hermes.pin" <<'EOF'
#!/bin/sh
echo 'hermes fixture 0.19.0'
EOF
cat > "$tmpd/bin/python" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  --version) echo 'Python 3.12.3' ;;
  '-m venv '*)
    echo venv >> "$CF183_FIXTURE/calls"
    mkdir -p "$3/bin"
    cp "$CF183_FIXTURE/bin/python" "$3/bin/python"
    ;;
  '-m pip install --no-cache-dir hermes-agent==0.19.0')
    echo 'pip hermes-agent==0.19.0' >> "$CF183_FIXTURE/calls"
    cp "$CF183_FIXTURE/bin/hermes.pin" "$HOME/hermes-venv/bin/hermes"
    ;;
  *) exit 99 ;;
esac
EOF
printf '#!/bin/sh\nexit 1\n' > "$tmpd/bin/ss"
chmod +x "$tmpd/bin/"*
cf183_run() {
  env -i PATH="$tmpd/bin:/usr/bin:/bin" HOME="$cf183_home" TMPDIR="$tmpd" \
    HERMES_PYTHON_BIN="$tmpd/bin/python" HERMES_PIN=0.19.0 \
    NODE_GATEWAY_PORT=10800 CF183_FIXTURE="$tmpd" \
    /bin/bash "$HERE/scripts/harness/install-hermes.sh" "$@"
}
for arm in host-mismatch host-pin venv-mismatch venv-pin host-banner venv-banner; do
  cf183_home="$tmpd/$arm"
  mkdir -p "$cf183_home"
  : > "$tmpd/calls"
  cp "$tmpd/bin/hermes.pin" "$tmpd/bin/hermes"
  if [[ "$arm" = *mismatch ]]; then
    printf '#!/bin/sh\necho "Hermes Agent v9.9.9-not-the-pin"\n' > "$tmpd/bin/hermes"
  elif [[ "$arm" = *banner ]]; then
    printf '#!/bin/sh\necho "Hermes Agent v0.19.0 (2026.7.20) · upstream c419cf7c · local 770a952c (+1 carried commit)"\n' > "$tmpd/bin/hermes"
  fi
  if [[ "$arm" = venv-* ]]; then
    mkdir -p "$cf183_home/hermes-venv/bin"
    cp "$tmpd/bin/hermes" "$cf183_home/hermes-venv/bin/hermes"
    expected="  PASS  binary — $cf183_home/hermes-venv/bin/hermes"
  else
    expected="  FAIL  binary — host-provided $tmpd/bin/hermes (not installed by this adapter — run --apply)"
  fi
  out=$(cf183_run --check 2>&1); rc=$?
  if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -Fxq "$expected" \
    && { if [[ "$arm" = *mismatch ]]; then
      printf '%s\n' "$out" | grep -Fxq '  FAIL  version — 9.9.9-not-the-pin != pin 0.19.0' \
        && ! printf '%s\n' "$out" | grep -q '^  PASS  version'
    else
      printf '%s\n' "$out" | grep -Fxq '  PASS  version — 0.19.0 (pin 0.19.0)'
    fi; }; then
    say "  PASS  cf183 $arm --check: ownership and measured version vs pin"
  else
    say "  FAIL  cf183 $arm --check (exit $rc): $out"; selftest_fail
  fi
  out=$(cf183_run --apply 2>&1); rc=$?
  if [ "$rc" -eq 1 ] && [ -x "$cf183_home/hermes-venv/bin/hermes" ] \
    && { if [ "$arm" = venv-pin ] || [ "$arm" = venv-banner ]; then
      [ ! -s "$tmpd/calls" ] && printf '%s\n' "$out" | grep -Fq 'already installed:'
    else
      [ "$(grep -Fxc venv "$tmpd/calls")" = 1 ] \
        && [ "$(grep -Fxc 'pip hermes-agent==0.19.0' "$tmpd/calls")" = 1 ] \
        && ! printf '%s\n' "$out" | grep -Fq 'already installed:' \
        && { [ "$arm" != venv-mismatch ] \
          || printf '%s\n' "$out" | grep -Fq 'venv version 9.9.9-not-the-pin != pin 0.19.0 — installing pin'; }
    fi; }; then
    say "  PASS  cf183 $arm --apply: pinned venv installed or matching venv retained"
  else
    say "  FAIL  cf183 $arm --apply (exit $rc): $out"; selftest_fail
  fi
  out=$(cf183_run --check 2>&1); rc=$?
  if [ "$rc" -eq 1 ] \
    && printf '%s\n' "$out" | grep -Fxq "  PASS  binary — $cf183_home/hermes-venv/bin/hermes" \
    && printf '%s\n' "$out" | grep -Fxq '  PASS  version — 0.19.0 (pin 0.19.0)' \
    && printf '%s\n' "$out" | grep -Fxq 'HERMES: FAIL (2)'; then
    say "  PASS  cf183 $arm installed --check: owned pin passes, missing port/key still fail"
  else
    say "  FAIL  cf183 $arm installed --check (exit $rc): $out"; selftest_fail
  fi
done
unset -f cf183_run
unset cf183_home
rm -rf "$tmpd"
# END cf183-pinned-harness

# ch:trace row=CF-145 spec=README.md#quick-start test=tests/selftest.sh::quick-start-names-bunker-server doc=README.md prompt=prompts/readme.md evidence=tests/selftest.sh §32 witness=none:local-fixture verdict=none:open-until-judged commit=none:self-referential-hash memory=none:no-lane-role-token
say "32. the Quick start control-host commands name BUNKER_SERVER in a check row (CF-145)"
# README's fresh-host promise: with no bunker server, no Crier and no repo, all three Quick
# start commands reach their checkers and fail with the missing value named. The first and
# third used to die in ${BUNKER_SERVER:?} expansion before any checker ran — the value was
# named, but as a bash abort ("line N:") that no PASS/FAIL parser can see. The fixture pins
# PATH and HOME so the arm measures the script, not the host's tools (section 2's pattern).
tmpd=$(mktemp -d)
for arm in bunker-server-install node-create; do
  extra=()
  case "$arm" in
    bunker-server-install) args=(--check); closing='RESULT: FAIL (' ;;
    # node-create refuses an unset CRIER_URL before it reaches the server gate (CF-126),
    # so pin the bus to isolate the value this arm measures.
    node-create) args=(--project myrepo --repo https://github.com/you/myrepo --harness hermes);
                 closing='NODE INCOMPLETE ('; extra=(CRIER_URL=http://crier.example:8767) ;;
  esac
  out=$(env -i PATH=/usr/local/bin:/usr/bin:/bin HOME="$tmpd/fakeroot" "${extra[@]}" \
    /bin/bash "$HERE/scripts/$arm.sh" "${args[@]}" 2>&1); rc=$?
  if [ "$rc" -ne 0 ] \
    && printf '%s\n' "$out" | grep -Eq '^  FAIL  .*BUNKER_SERVER' \
    && printf '%s\n' "$out" | grep -Fq "$closing" \
    && ! printf '%s\n' "$out" | grep -Eq 'line [0-9]+:' \
    && ! printf '%s\n' "$out" | grep -Fq 'unbound variable'; then
    say "  PASS  $arm without BUNKER_SERVER -> named FAIL row, exit $rc"
  else
    say "  FAIL  $arm aborted or did not name BUNKER_SERVER (exit $rc)"; selftest_fail
    printf '%s\n' "$out"
  fi
done
rm -rf "$tmpd"

say "33. the board lock adjudicator proves a holder before calling a lock held (CF-119)"
# `.coding-hermes/board/.lock` is 0-byte residue with no shipped consumer and, before
# CF-119, no ignore rule, yet lanes stood down on its presence. scripts/board_lock.py
# must classify an unheld file as RESIDUE, call a lock HELD only when a live process
# proves it, never mutate the file (a classifier that deletes would be a second
# defect), and refuse to answer RESIDUE when its own probe could not run (CF-259).
# Verdict token is asserted, not the counts: the fixture lock lives outside a
# git repository, so commits_after_mtime is honestly `unknown` there.
tmpd=$(mktemp -d)
mkdir -p "$tmpd/board"
: > "$tmpd/board/.lock"
size_before=$(stat -c %s "$tmpd/board/.lock")
out=$(python3 -B "$HERE/scripts/board_lock.py" "$tmpd/board/.lock" 2>&1); rc=$?
if [ "$rc" -eq 0 ] \
  && [ "$(printf '%s\n' "$out" | wc -l)" -eq 1 ] \
  && printf '%s\n' "$out" | grep -Eq '^RESIDUE consumers=[0-9]+ commits_after_mtime=' \
  && [ "$(stat -c %s "$tmpd/board/.lock")" = "$size_before" ]; then
  say "  PASS  unheld 0-byte lock -> RESIDUE, file untouched ($out)"
else
  say "  FAIL  unheld 0-byte lock not classified RESIDUE (rc=$rc): $out"; selftest_fail
fi
# HELD arm: a live process takes an exclusive flock and stays alive until reaped; the
# adjudicator must prove the holder (fd scan or EWOULDBLOCK), not the file's presence.
ready="$tmpd/ready"
python3 -B - "$tmpd/board/.lock" "$ready" <<'PY' &
import fcntl
import os
import sys
import time

lock, ready = sys.argv[1], sys.argv[2]
fd = os.open(lock, os.O_RDONLY)
fcntl.flock(fd, fcntl.LOCK_EX)
with open(ready, "w") as stream:
    stream.write("held\n")
deadline = time.time() + 10
while os.path.exists(ready) and time.time() < deadline:
    time.sleep(0.05)
PY
holder=$!
holder_ready=no
for _ in $(seq 1 30); do [ -f "$ready" ] && { holder_ready=yes; break; }; sleep 0.1; done
out=$(python3 -B "$HERE/scripts/board_lock.py" "$tmpd/board/.lock" 2>&1); rc=$?
rm -f "$ready"
kill "$holder" 2>/dev/null
wait "$holder" 2>/dev/null
if [ "$holder_ready" = yes ] \
  && [ "$rc" -eq 0 ] \
  && [ "$(printf '%s\n' "$out" | wc -l)" -eq 1 ] \
  && printf '%s\n' "$out" | grep -Eq '^HELD holder='; then
  say "  PASS  flock-held lock -> HELD ($out)"
else
  say "  FAIL  flock-held lock not classified HELD (holder_ready=$holder_ready rc=$rc): $out"
  selftest_fail
fi
# CF-259: a lock the process cannot open is an UNKNOWN observation, not a clean negative.
# Before the fix `adjudicate` mapped every non-held probe result to RESIDUE, so an
# unreadable lock printed "RESIDUE consumers=0 commits_after_mtime=unknown" with exit 0 —
# "no barrier, proceed with the board write", i.e. the safety check failed OPEN. The
# verdict must now be an ERROR line with a non-zero exit; RESIDUE is reserved for a probe
# that actually ran and proved the file unheld.
noread="$tmpd/board/noread.lock"
: > "$noread"
chmod 000 "$noread"
if python3 -B -c 'import sys; open(sys.argv[1], "rb").close()' "$noread" 2>/dev/null; then
  say "  SKIP  CF-259 unreadable lock — this user (uid $(id -u)) can read mode-000 files, so the ERROR path cannot be provoked"
else
  out=$(python3 -B "$HERE/scripts/board_lock.py" "$noread" 2>&1); rc=$?
  if [ "$rc" -ne 0 ] \
    && ! printf '%s\n' "$out" | grep -Eq '^RESIDUE' \
    && printf '%s\n' "$out" | grep -Eq '^(ERROR|UNKNOWN) '; then
    say "  PASS  unreadable lock -> not RESIDUE, exit $rc ($out)"
  else
    say "  FAIL  an unreadable lock was folded into a clean negative (rc=$rc): $out"
    selftest_fail
  fi
fi
chmod 600 "$noread"
rm -f "$noread"
rm -rf "$tmpd"

# CF-163 AC3: a secret-scan claim must name its scope. The public repo also publishes
# an unrelated `master` lineage (547 gitleaks findings on 64 commits, none an ancestor
# of main), so a green with no recorded --log-opts is not a posture claim. Arm 1
# measures the real tree; arms 2 and 3 red/green one fixture line.
say "34. a posture doc's gitleaks claim names its scan scope (CF-163 AC3)"
out=$(python3 -B "$HERE/scripts/check_scan_scope.py" "$HERE" 2>&1); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -Fxq 'RESULT: OK'; then
  say "  PASS  posture docs name their scan scope"
else
  say "  FAIL  posture docs scan-scope checker not green (exit $rc)"; selftest_fail
  printf '%s\n' "$out"
fi
tmpd=$(mktemp -d)
mkdir -p "$tmpd/docs/audits"
printf '%s\n' '| Secrets | `gitleaks detect -c .gitleaks.toml --redact` | clean |' \
  > "$tmpd/docs/audits/code-factory-releng-fixture.md"
out=$(python3 -B "$HERE/scripts/check_scan_scope.py" "$tmpd" 2>&1); rc=$?
if [ "$rc" -eq 1 ] \
  && printf '%s\n' "$out" | grep -Eq '^  FAIL  audit-scope: .*:1 gitleaks claim names no --log-opts'; then
  say "  PASS  unscoped claim -> FAIL audit-scope"
else
  say "  FAIL  unscoped claim escaped the scan-scope gate (exit $rc)"; selftest_fail
  printf '%s\n' "$out"
fi
sed 's/--redact`/ --log-opts="--all"`/' "$tmpd/docs/audits/code-factory-releng-fixture.md" \
  > "$tmpd/docs/audits/code-factory-releng-fixture.md.new"
mv "$tmpd/docs/audits/code-factory-releng-fixture.md.new" \
  "$tmpd/docs/audits/code-factory-releng-fixture.md"
out=$(python3 -B "$HERE/scripts/check_scan_scope.py" "$tmpd" 2>&1); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -Fxq 'RESULT: OK'; then
  say "  PASS  scoped claim -> OK"
else
  say "  FAIL  scoped claim not accepted (exit $rc)"; selftest_fail
  printf '%s\n' "$out"
fi
rm -rf "$tmpd"

# --- CF-383: tier-1 secrets grades the WORKING TREE, so gitignored bytecode became a secret ----
# `gitleaks detect --no-git` — the tier-1 "secrets" step — reads files git can never commit. The
# synthetic PEM fixture tests/test_node_provisioning.py writes, to prove a 0644 deploy key is
# refused, lands in tests/__pycache__/*.pyc, and tier-1 graded it as `private-key`
# (tests/__pycache__/test_node_provisioning.cpython-314.pyc:35, entropy 4.74, 2026-11-07) while the
# commit guard — staged files only — reported clean on the same tree: verdict c46e82aa failed
# CF-003 with lint, tests and tier-2 all PASS. `.gitleaks.toml` now allowlists generated bytecode.
# Three arms over one scratch tree: GREEN (a PEM inside __pycache__ yields no finding), CONTROL
# (the same PEM outside __pycache__ is still REPORTED, so the exclusion is scoped, not a mute) and
# LOAD-BEARING (with the entry removed the same bytecode IS reported, so deleting it reds this).
# It sits inside section 34 rather than a new numbered section, so arms_tree and the
# docs/ACCEPTANCE-PLAN.md mapping stay as they are — the CF-374/CF-378 precedent.
say "  section 34 bytecode allowlist (CF-383): tier-1 grades the working tree, bytecode is gitignored"
if ! command -v gitleaks >/dev/null 2>&1; then
  say "  SKIP  bytecode-allowlist — gitleaks absent from PATH, tier-1 secrets not measurable here"
else
  cf383=$(mktemp -d)
  mkdir -p "$cf383/tree/tests/__pycache__"
  cp "$HERE/.gitleaks.toml" "$cf383/tree/.gitleaks.toml"
  # Assembled from parts on purpose: this file is graded by the very ruleset it exercises, so a
  # literal BEGIN/END block written here would make tests/selftest.sh itself the finding.
  cf383_b='-----BE'; cf383_b2='GIN '; cf383_k='OPENSSH PRIVATE KEY-----'
  cf383_e='-----E'; cf383_e2='ND '
  cf383_begin="$cf383_b$cf383_b2$cf383_k"
  cf383_end="$cf383_e$cf383_e2$cf383_k"
  cf383_pem() { printf '%s\n%s\n%s\n' "$cf383_begin" 'FIXTUREKEYMATERIALnobody-should-print-this' "$cf383_end"; }
  # A scannable anchor, so a clean run cannot be a scan that read nothing (CF-378 doctrine: a gate
  # whose empty case passes is decoration). The bytecode is the only PEM in the tree for arm 1.
  printf "anchor = 'graded'\n" > "$cf383/tree/tests/anchor.py"

  # ARM 1 — GREEN: the bytecode carries the synthetic PEM and is not graded.
  cf383_pem > "$cf383/tree/tests/__pycache__/fixture.cpython-314.pyc"
  out=$(cd "$cf383/tree" && gitleaks detect --no-git --no-banner --redact \
    --report-format json --report-path "$cf383/green.json" 2>&1); rc=$?
  graded=$(printf '%s\n' "$out" | sed -n 's/.*scanned ~\([0-9][0-9]*\) bytes.*/\1/p' | head -1)
  if [ "$rc" -eq 0 ] && [ -f "$cf383/green.json" ] \
     && ! grep -qF 'tests/__pycache__/fixture.cpython-314.pyc' "$cf383/green.json" \
     && [ "${graded:-0}" -gt 0 ]; then
    say "  PASS  bytecode-allowlist — a PEM in tests/__pycache__/*.pyc yields no finding ($graded bytes graded)"
  else
    say "  FAIL  bytecode-allowlist — a PEM in tests/__pycache__/*.pyc was graded as a secret (exit $rc, ${graded:-0} bytes graded)"
    selftest_fail
    printf '%s\n' "$out" | sed 's/^/    | /'
  fi

  # ARM 2 — CONTROL: the same bytes outside __pycache__ are still a finding. Every entry in
  # `[allowlist].paths` applies to the whole tree, so an entry wide enough to hide a key here
  # would be a mute rather than a scoped exclusion.
  cf383_pem > "$cf383/tree/tests/plain.py"
  out=$(cd "$cf383/tree" && gitleaks detect --no-git --no-banner --redact \
    --report-format json --report-path "$cf383/control.json" 2>&1); rc=$?
  if [ "$rc" -ne 0 ] && [ -f "$cf383/control.json" ] \
     && grep -qF 'tests/plain.py' "$cf383/control.json"; then
    say "  PASS  bytecode-allowlist-control — the same PEM outside __pycache__ is still reported"
  else
    say "  FAIL  bytecode-allowlist-control — a PEM outside __pycache__ escaped the scan, so the exclusion is a mute (exit $rc)"
    selftest_fail
    printf '%s\n' "$out" | sed 's/^/    | /'
  fi

  # ARM 3 — LOAD-BEARING: derive a copy of the config without the two bytecode entries and scan
  # the same bytecode alone. The derivation is asserted first: a reformatted config must red this
  # arm loudly instead of leaving it green while it proves nothing.
  rm -f "$cf383/tree/tests/plain.py"
  grep -vxF "  '''__pycache__/'''," "$HERE/.gitleaks.toml" \
    | grep -vxF "  '''\\.pyc\$'''," > "$cf383/tree/.gitleaks.toml"
  if grep -qF "'''__pycache__/'''" "$cf383/tree/.gitleaks.toml" \
     || grep -qF "'''\\.pyc" "$cf383/tree/.gitleaks.toml" \
     || ! grep -qF "'''docs/'''" "$cf383/tree/.gitleaks.toml"; then
    say "  FAIL  bytecode-allowlist-loadbearing — could not derive a config without the bytecode entry; the arm proves nothing"
    selftest_fail
  else
    out=$(cd "$cf383/tree" && gitleaks detect --no-git --no-banner --redact \
      --report-format json --report-path "$cf383/loadbearing.json" 2>&1); rc=$?
    if [ "$rc" -ne 0 ] && [ -f "$cf383/loadbearing.json" ] \
       && grep -qF 'tests/__pycache__/fixture.cpython-314.pyc' "$cf383/loadbearing.json"; then
      say "  PASS  bytecode-allowlist-loadbearing — entry removed, the same .pyc is reported"
    else
      say "  FAIL  bytecode-allowlist-loadbearing — the .pyc stayed clean without the entry, so the arm cannot go red (exit $rc)"
      selftest_fail
      printf '%s\n' "$out" | sed 's/^/    | /'
    fi
  fi
  rm -rf "$cf383"
fi

# --- CF-511: the tier-1 secrets scope is DERIVED from git, not a hand-listed allowlist -----------
# CF-383 allowlisted ONE artifact root by hand, and that is the defect: on HEAD cfe075c9 tier-1
# `secrets` still reported 38 findings, 100% under the gitignored `.tmp/` and `.node/` and 0 under
# any tracked path, so every verdict graded red while lint, tests and tier-2 all passed.
# `scripts/gitleaks_scope.py` now derives the ignored roots from `git status --ignored` and rewrites
# only the marked block of `.gitleaks.toml`; `--check` is the drift gate. Three arms over one
# scratch repo: DRIFT (a root this script has never seen is MISSING before the rewrite, and its
# canary is really REPORTED then — so the gate and the canary are both load-bearing), GREEN (after
# `--write` every ignored canary is ungraded, with bytes > 0 and a byte-identical second write),
# CONTROL (the same PEM at a path no ignored root covers is still REPORTED — a scope, not a mute).
say "  section 34 secrets scope (CF-511): tier-1 grades committable content, the ignored roots are derived"
if ! command -v gitleaks >/dev/null 2>&1; then
  say "  SKIP  secrets-scope — gitleaks absent from PATH, tier-1 secrets not measurable here"
else
  cf511=$(mktemp -d)
  mkdir -p "$cf511/tree/tests"
  cp "$HERE/.gitleaks.toml" "$cf511/tree/.gitleaks.toml"
  printf '%s\n' '.tmp/' '.node/' 'node_modules/' '.artifact-canary/' '__pycache__/' '*.pyc' \
    > "$cf511/tree/.gitignore"
  cf511_git() { git -C "$cf511/tree" -c user.name=selftest -c user.email=selftest@example.invalid \
    -c commit.gpgsign=false -c core.hooksPath=/dev/null "$@"; }
  cf511_git init -q
  cf511_git add .gitignore
  cf511_git commit -q -m fixture
  # Assembled from parts: this file is graded by the very ruleset it exercises (CF-383 precedent).
  cf511_b='-----BE'; cf511_b2='GIN '; cf511_k='OPENSSH PRIVATE KEY-----'
  cf511_e='-----E'; cf511_e2='ND '
  cf511_pem() { printf '%s\n%s\n%s\n' "$cf511_b$cf511_b2$cf511_k" 'FIXTUREKEYMATERIALnobody-should-print-this' "$cf511_e$cf511_e2$cf511_k"; }
  # A scannable anchor, so a clean run cannot be a scan that read nothing (CF-378 doctrine).
  printf "anchor = 'graded'\n" > "$cf511/tree/tests/anchor.py"

  # The copied block describes THIS repo's artifact roots, so the scratch repo is out of sync by
  # construction. Rewrite it once over an artifact-free tree: the derived set is then empty, which
  # is the clean starting point the drift arm measures against.
  out=$(python3 -B "$HERE/scripts/gitleaks_scope.py" --write \
    --repo "$cf511/tree" --config "$cf511/tree/.gitleaks.toml" 2>&1); rc=$?
  out2=$(python3 -B "$HERE/scripts/gitleaks_scope.py" --check \
    --repo "$cf511/tree" --config "$cf511/tree/.gitleaks.toml" 2>&1); rc2=$?
  if [ "$rc" -ne 0 ] || [ "$rc2" -ne 0 ]; then
    say "  FAIL  secrets-scope-setup — the scratch repo cannot reach a clean derived state (write $rc, check $rc2)"
    selftest_fail
    printf '%s\n' "$out" "$out2" | sed 's/^/    | /'
  else

    # ARM 1 — DRIFT: every ignored root is new here, and none of them may be covered yet.
    for cf511_d in .tmp .node node_modules .artifact-canary __pycache__; do
      mkdir -p "$cf511/tree/$cf511_d"
      case "$cf511_d" in
        __pycache__) cf511_pem > "$cf511/tree/$cf511_d/canary.cpython-314.pyc" ;;
        *)           cf511_pem > "$cf511/tree/$cf511_d/canary.pem" ;;
      esac
    done
    out=$(python3 -B "$HERE/scripts/gitleaks_scope.py" --check \
      --repo "$cf511/tree" --config "$cf511/tree/.gitleaks.toml" 2>&1); rc=$?
    # Compare on the DE-ESCAPED text: the entry for `.tmp` is written `.tmp/` in the config but
    # `\.tmp/` in the report, and the assertion is about the root being named, not about regex
    # spelling. (`__pycache__/` is deliberately absent from the loop: a static allowlist entry
    # already covers it, so the derivation must NOT spend a generated line on it.)
    flat=$(printf '%s\n' "$out" | grep -F 'MISSING' | tr -d '\\')
    missing=0
    for cf511_d in .tmp .node node_modules .artifact-canary; do
      printf '%s\n' "$flat" | grep -Fq "'''$cf511_d/'''" || missing=$((missing + 1))
    done
    out_scan=$(cd "$cf511/tree" && gitleaks detect --no-git --no-banner --redact \
      --report-format json --report-path "$cf511/drift.json" 2>&1); scan_rc=$?
    if [ "$rc" -ne 0 ] && [ "$missing" -eq 0 ] && [ "$scan_rc" -ne 0 ] \
       && grep -qF '.artifact-canary/canary.pem' "$cf511/drift.json"; then
      say "  PASS  secrets-scope-drift — --check names every uncovered root and the canary is really reported"
    else
      say "  FAIL  secrets-scope-drift — an uncovered ignored root passed --check or its canary was invisible (check $rc, $missing unnamed, scan $scan_rc)"
      selftest_fail
      printf '%s\n' "$out" "$out_scan" | sed 's/^/    | /'
    fi

    # ARM 2 — GREEN: after --write the same canaries are not graded, the scan still read bytes,
    # and a second --write is a byte-identical no-op.
    out=$(python3 -B "$HERE/scripts/gitleaks_scope.py" --write \
      --repo "$cf511/tree" --config "$cf511/tree/.gitleaks.toml" 2>&1); rc=$?
    cp "$cf511/tree/.gitleaks.toml" "$cf511/after1.toml"
    python3 -B "$HERE/scripts/gitleaks_scope.py" --write \
      --repo "$cf511/tree" --config "$cf511/tree/.gitleaks.toml" >/dev/null 2>&1
    out2=$(python3 -B "$HERE/scripts/gitleaks_scope.py" --check \
      --repo "$cf511/tree" --config "$cf511/tree/.gitleaks.toml" 2>&1); rc2=$?
    out_scan=$(cd "$cf511/tree" && gitleaks detect --no-git --no-banner --redact \
      --report-format json --report-path "$cf511/green.json" 2>&1); scan_rc=$?
    graded=$(printf '%s\n' "$out_scan" | sed -n 's/.*scanned ~\([0-9][0-9]*\) bytes.*/\1/p' | head -1)
    # The rewrite must have RECORDED the derived roots — a no-op write that leaves the block empty
    # would otherwise pass this arm on the strength of `--check`, which re-derives its own answer.
    missing_cfg=0
    for cf511_d in .tmp .node node_modules .artifact-canary; do
      tr -d '\\' < "$cf511/tree/.gitleaks.toml" | grep -Fq "'''$cf511_d/'''" \
        || missing_cfg=$((missing_cfg + 1))
    done
    leaked=0
    for cf511_p in .tmp/canary.pem .node/canary.pem node_modules/canary.pem \
      .artifact-canary/canary.pem __pycache__/canary.cpython-314.pyc; do
      grep -qF "$cf511_p" "$cf511/green.json" 2>/dev/null && leaked=$((leaked + 1))
    done
    if [ "$rc" -eq 0 ] && [ "$rc2" -eq 0 ] && [ "$scan_rc" -eq 0 ] && [ "$leaked" -eq 0 ] \
       && cmp -s "$cf511/after1.toml" "$cf511/tree/.gitleaks.toml" \
       && [ "$missing_cfg" -eq 0 ] \
       && [ "${graded:-0}" -gt 0 ]; then
      say "  PASS  secrets-scope — ignored canaries (incl. a root the script never saw) graded clean ($graded bytes read)"
    else
      say "  FAIL  secrets-scope — an ignored canary still failed tier-1 (write $rc, check $rc2, scan $scan_rc, $leaked leaked, ${graded:-0} bytes read)"
      selftest_fail
      printf '%s\n' "$out" "$out2" "$out_scan" | sed 's/^/    | /'
    fi

    # ARM 3 — CONTROL: the same PEM at a path no ignored root covers is still a finding.
    cf511_pem > "$cf511/tree/tests/plain.py"
    out_scan=$(cd "$cf511/tree" && gitleaks detect --no-git --no-banner --redact \
      --report-format json --report-path "$cf511/control.json" 2>&1); scan_rc=$?
    if [ "$scan_rc" -ne 0 ] && grep -qF 'tests/plain.py' "$cf511/control.json"; then
      say "  PASS  secrets-scope-control — a PEM outside every ignored root is still reported"
    else
      say "  FAIL  secrets-scope-control — a tracked-path PEM escaped the scan, so the scope is a mute (exit $scan_rc)"
      selftest_fail
      printf '%s\n' "$out_scan" | sed 's/^/    | /'
    fi
  fi
  rm -rf "$cf511"
fi


# CF-153: the node-side checker tells the operator to "pass --ref <branch-or-tag>", so the
# documented control-host create command must accept that exact flag and carry it across the
# transport. Pre-fix, node-create.sh printed `unknown arg: --ref` and exited 2, so arm (a) below
# was red on that tree; the remedy its own error printed could not be followed.
say "35. node-create accepts and forwards --ref (CF-153)"
tmpd=$(mktemp -d)
mkdir -p "$tmpd/scripts/harness" "$tmpd/bin"
no_ref=$(bash "$HERE/scripts/node-create.sh" --staged-files 2>&1); no_rc=$?
with_ref=$(bash "$HERE/scripts/node-create.sh" --staged-files --ref master 2>&1); ref_rc=$?
if [ "$no_rc" -eq 0 ] && [ "$ref_rc" -eq 0 ] && [ "$with_ref" = "$no_ref" ] \
  && [ "$(printf '%s\n' "$with_ref" | grep -c .)" -eq 14 ] \
  && ! printf '%s\n' "$with_ref" | grep -Fq 'unknown arg:'; then
  say "  PASS  --staged-files --ref master -> exit 0, same fourteen-file staged set"
else
  say "  FAIL  --ref rejected or changed the staged set (exit $no_rc/$ref_rc)"; selftest_fail
fi
# Stub transport only: the same node-create.sh the operator runs, a bunker that records argv
# and keeps the payload it was handed. No network, no agent, no installation.
while IFS= read -r file; do
  cp "$HERE/scripts/$file" "$tmpd/scripts/$file" || selftest_fail
done <<< "$no_ref"
cp "$HERE/scripts/node-create.sh" "$tmpd/scripts/" || selftest_fail
printf '#!/usr/bin/env bash\nexit 0\n' > "$tmpd/scripts/verify-node.sh"
chmod +x "$tmpd/scripts/verify-node.sh"
cat > "$tmpd/bin/bunker" <<'EOF'
#!/usr/bin/env bash
if [ -n "${FIXTURE_LOG:-}" ]; then
  printf '%s\n' "$*" >> "$FIXTURE_LOG"
fi
case "$1" in
  spawn) printf '%s\n' "$2" > "$FIXTURE_AGENT" ;;
  cp) exit 0 ;;
  exec) case "${!#}" in *NODE_PROJECT=*) printf '%s\n' "${!#}" > "$FIXTURE_PAYLOAD" ;; esac ;;
  *) echo 'unexpected bunker command' >&2; exit 99 ;;
esac
EOF
chmod +x "$tmpd/bin/bunker"
for ref_value in master "re'lease"; do
  # A plain assertion on the recorded bytes: the expected quoting is written literally, so
  # this never executes anything the fixture supplied.
  case "$ref_value" in
    master) want_ref="--ref 'master'" ;;
    *) want_ref="--ref 're'\''lease'" ;;
  esac
  : > "$tmpd/payload"
  out=$(env -i HOME="$tmpd/control-home" PATH="$tmpd/bin:$PATH" BUNKER_SERVER=fixture-server \
    CRIER_URL=http://fixture.invalid:8767 FIXTURE_LOG="$tmpd/bunker.log" \
    FIXTURE_AGENT="$tmpd/agent" FIXTURE_PAYLOAD="$tmpd/payload" \
    /bin/bash "$tmpd/scripts/node-create.sh" --project fixture \
    --repo https://github.com/git/git --harness hermes --ref "$ref_value" 2>&1); rc=$?
  if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -Eq '^NODE CREATED: node-fixture-' \
    && grep -aFq -- "--repo 'https://github.com/git/git' $want_ref" "$tmpd/payload"; then
    say "  PASS  ref '$ref_value' crosses the transport as $want_ref"
  else
    say "  FAIL  ref '$ref_value' was dropped or unquoted in the payload (exit $rc)"; selftest_fail
    printf '%s\n' "$out"
  fi
done
rm -rf "$tmpd"

# BEGIN cf159-escaping
say "36. remote shell payloads preserve data without executing it (CF-159)"
# The foreman's retained RED at 1fea92d printed INJECTION_EXECUTED=yes.
# Capture transport text, then execute it only against disposable node-side stubs.
if python3 -B - "$HERE" <<'PY'
import hashlib
import os
from pathlib import Path
import shlex
import shutil
import subprocess
import sys
import tempfile

root = Path(sys.argv[1])


def run(argv, env, cwd):
    return subprocess.run(argv, env=env, cwd=cwd, text=True, capture_output=True)


with tempfile.TemporaryDirectory(prefix="cf159-") as directory:
    fixture = Path(directory)
    home = fixture / "home"
    scripts = fixture / "scripts"
    binary = fixture / "bin"
    for path in (home / "node-scripts", scripts / "harness", binary):
        path.mkdir(parents=True)

    def executable(path, text):
        path.write_text(text)
        path.chmod(0o755)

    for name in ("node-create.sh", "lib.sh", "project-node.sh", "install-go.sh", "disk_floor.py",
                 "reclaim_disk.py", "node_gateway_auth.py", "install-node.sh", "node_hygiene.py",
                 "gomodcache.py", "deploy_key.py", "node-bus-worker.py"):
        shutil.copyfile(root / "scripts" / name, scripts / name)
    shutil.copyfile(root / "scripts/harness/harness_memory.py", scripts / "harness/harness_memory.py")
    shutil.copyfile(root / "scripts/harness/install-hermes.sh", scripts / "harness/install-hermes.sh")
    # The adapter sources this (CF-229); the fixture's staging tree must be a complete node.
    shutil.copyfile(root / "scripts/harness/harness-vars.sh", scripts / "harness/harness-vars.sh")
    executable(scripts / "verify-node.sh", "#!/bin/bash\nexit 0\n")
    executable(binary / "bunker", '''#!/bin/bash
case "$1" in
  info) exit 0 ;;   # CF-051: the reused agent exists, so the payload arms still reach staging
  cp) exit 0 ;;
  exec)
    case "${!#}" in
      *NODE_PROJECT=*|sha256sum*) printf '%s' "${!#}" > "$FIXTURE_PAYLOAD" ;;
      'echo ALIVE '*) printf 'ALIVE fixture\\n' ;;
      'hostname -I') printf '127.0.0.1\\n' ;;
    esac ;;
  *) exit 99 ;;
esac
''')
    executable(binary / "curl", "#!/bin/bash\nprintf 000\n")
    executable(home / "node-scripts/project-node.sh", '''#!/bin/bash
printf '%s\\0' "$NODE_PROJECT" "$NODE_GATEWAY_PORT" "$CRIER_URL" "$@" > "$FIXTURE_VALUES"
''')
    executable(home / "node-bus-worker.py", '''#!/usr/bin/env python3
print("fixture bus worker")
''')
    env = dict(os.environ, HOME=str(home), PATH=f"{binary}:/usr/bin:/bin",
               BUNKER_SERVER="fixture-server", CRIER_URL="http://fixture.invalid:8767",
               FIXTURE_PAYLOAD=str(fixture / "payload"), FIXTURE_VALUES=str(fixture / "values"))
    malicious = "p'; touch $HOME/PWNED; echo '"
    # CF-125: the harness name must also name an adapter file this tree ships, and the fixture adapter
    # is a file whose basename IS that name — a '/' in the payload splits it into a directory
    # component, so no install-*.sh could ever carry the name and the create path would refuse it as
    # an unknown adapter instead of exercising the quoting. Same shell-hostile shape without a slash,
    # and it gets its own injection marker to assert below.
    malicious_harness = "x'; touch HARNESS_PWNED; echo '"
    normal = dict(project="fixture", port="10800", harness="hermes",
                  repo="https://fixture.invalid/repo.git", ref="main", crier=env["CRIER_URL"])
    # Include every data field, not just the reported project exploit. A harmless
    # adapter fixture lets an unusual harness name pass the staging precondition.
    for field, value in [("project", malicious), ("project", "my proj's")] + [
        (field, malicious_harness if field == "harness" else malicious)
        for field in ("port", "harness", "repo", "ref", "crier")
    ]:
        values = dict(normal, **{field: value})
        adapter = scripts / f"harness/install-{values['harness']}.sh"
        if not adapter.exists():
            adapter.parent.mkdir(parents=True, exist_ok=True)
            adapter.write_text("# fixture adapter: no provisioning\n")
        env["CRIER_URL"] = values["crier"]
        payload_path = fixture / "payload"
        payload_path.unlink(missing_ok=True)
        args = ["bash", str(scripts / "node-create.sh"), "--agent", "fixture-agent"]
        for flag in ("project", "port", "harness", "repo", "ref"):
            args.extend([f"--{flag}", values[flag]])
        created = run(args, env, fixture)
        assert created.returncode == 0, created.stdout + created.stderr
        payload = payload_path.read_text()
        # Independent token oracle: no quote may expose an extra shell command.
        assert shlex.split(payload) == [
            f"NODE_PROJECT={values['project']}", f"NODE_GATEWAY_PORT={values['port']}",
            f"CRIER_URL={values['crier']}", "~/node-scripts/project-node.sh", "--apply",
            "--project", values["project"], "--harness", values["harness"],
            "--repo", values["repo"], "--ref", values["ref"],
        ], payload
        executed = run(["bash", "-lc", payload], env, fixture)
        assert executed.returncode == 0, executed.stderr
        assert not (home / "PWNED").exists(), "node-create injection executed"
        assert not (fixture / "HARNESS_PWNED").exists(), "node-create harness injection executed"
        expected = [values["project"], values["port"], values["crier"], "--apply",
                    "--project", values["project"], "--harness", values["harness"],
                    "--repo", values["repo"], "--ref", values["ref"]]
        arrived = (fixture / "values").read_bytes().split(b"\0")[:-1]
        assert arrived == [item.encode() for item in expected], arrived
        if field == "project" and value != malicious:
            print(f"  PASS  cf159 positive control NODE_PROJECT={arrived[0].decode()} --project={arrived[5].decode()}")
        else:
            print(f"  PASS  cf159 node-create {field} payload is data, not code")

    # Exercise the real optional-artifact branch with transport and HTTP stubbed.
    artifact = "artifact'; touch $HOME/PWNED; echo '"
    artifact_path = fixture / artifact
    artifact_path.parent.mkdir(parents=True, exist_ok=True)
    artifact_path.write_text("fixture artifact\n")
    verified = run(["bash", str(root / "scripts/verify-node.sh"), "--agent", "fixture-agent",
                    "--artifact", artifact], env, fixture)
    assert verified.returncode == 1 and "gateway_reachable" in verified.stdout, verified
    payload = (fixture / "payload").read_text()
    assert shlex.split(payload) == ["sha256sum", artifact, "2>/dev/null", "|", "cut", "-d ", "-f1"], payload
    executed = run(["bash", "-lc", payload], env, fixture)
    assert executed.returncode == 0 and executed.stdout.strip() == hashlib.sha256(b"fixture artifact\n").hexdigest(), executed
    assert not (home / "PWNED").exists(), "artifact injection executed"
    print("  PASS  cf159 verify-node artifact payload is data, not code; digest intact")

    # bunker_exec deliberately accepts shell text: compose values with shq while
    # retaining pipelines and literal commands. Also pin empty/multiline values.
    helper = r'''. "$1"
bunker_exec fixture-server fixture-agent "printf '%s' $(shq "$2") | cat"
'''
    executable(binary / "bunker", '#!/bin/bash\nprintf "%s" "${!#}" > "$FIXTURE_PAYLOAD"\n')
    for value in (malicious, "my proj's", "", "line\n'\\$();\n"):
        captured = run(["bash", "-c", helper, "cf159", str(root / "scripts/lib.sh"), value], env, fixture)
        assert captured.returncode == 0, captured.stderr
        executed = run(["bash", "-lc", (fixture / "payload").read_text()], env, fixture)
        assert executed.returncode == 0 and executed.stdout == value, executed
        assert not (home / "PWNED").exists(), "bunker_exec injection executed"
    print("  PASS  cf159 bunker_exec trusted command text preserves quoted values and literal pipelines")
PY
then
  say "  PASS  cf159-escaping all remote-command sites"
else
  say "  FAIL  cf159-escaping remote-command fixture"; selftest_fail
fi
# END cf159-escaping

# BEGIN cf151-node-credential-scope
say "37. the node credential row scopes its contradiction to the node (CF-151)"
# The Status row "Node inference credential" asserts a NODE state. The inference_key gate
# (scripts/harness/install-hermes.sh) reads $HOME/.hermes/.env of whichever environment runs
# it, so the same command witnesses the node's key when run inside the node and the control
# host's own key when run here. The pre-fix row (baseline 276b0b0) cited the bare control-host
# `FAIL inference_key` as the contradiction; on a keyed control host that command prints PASS
# and contradicts the row's own **missing** state. RED proof at authoring time: this arm run
# against the pre-fix README failed all three assertions (worker transcript, not committed
# as code).
cf151_row_scope() {  # $1=README -> prints one line per offense, returns 1 if any
  local readme="$1" rc=0 row
  row=$(grep '^|' "$readme" | grep -F '| Node inference credential |' | head -1)
  if [ -z "$row" ]; then
    echo "absent-row: Node inference credential"; return 1
  fi
  if printf '%s' "$row" | grep -Fq -- '-> `FAIL inference_key`' \
    && ! printf '%s' "$row" | grep -Fqi "this host's own key"; then
    echo "unlabelled-control-host-fail: Node inference credential"; rc=1
  fi
  if ! printf '%s' "$row" | grep -Fqi "this host's own key"; then
    echo "missing-control-host-label: Node inference credential"; rc=1
  fi
  if ! printf '%s' "$row" | grep -Fq 'node-scripts/project-node.sh --check' \
    && ! printf '%s' "$row" | grep -Fq 'not measurable from the control host'; then
    echo "missing-node-scoped-measurement: Node inference credential"; rc=1
  fi
  return $rc
}
if cf151_row_scope "$HERE/README.md" >/dev/null; then
  say "  PASS  node credential row labels control-host evidence and names the node measurement"
else
  say "  FAIL  node credential row mis-scoped: $(cf151_row_scope "$HERE/README.md" | tr '\n' ' ')"
  selftest_fail
fi
# negative fixture: the pre-fix row bytes, verbatim, must be refused
tmpd=$(mktemp -d)
cat > "$tmpd/prefix-row" <<'EOF'
| Node inference credential | **missing** — a turn dies at `No inference provider configured`; the node needs its own key, never an operator key | `scripts/harness/install-hermes.sh --check` -> `FAIL inference_key`. That row prints only on an interpreter inside the pin's range; the default `python3` here is 3.14 and stops at `FAIL python` first, so name one explicitly: `HERMES_PYTHON_BIN=python3.12 scripts/harness/install-hermes.sh --check` -> `FAIL inference_key`. Both arms are transcripted in `docs/audits/code-factory-CF-064.probe.txt` (CF-064). |
EOF
if cf151_row_scope "$tmpd/prefix-row" >/dev/null; then
  say "  FAIL  the pre-fix node credential row was accepted"; selftest_fail
else
  say "  PASS  pre-fix node credential row refused ($(cf151_row_scope "$tmpd/prefix-row" | tr '\n' ' '))"
fi
rm -rf "$tmpd"
# END cf151-node-credential-scope

say "38. the milestone blocker list resolves every cited id in one namespace (CF-182)"
# docs/audits/prd-blocker-resolution.sh decides each CF-nnn cited between the
# milestone-blockers markers as `row=<status>` (board) or `requirement-only` (the PRD's
# requirements table), and exits 1 on an unresolved id, a cited row that is already
# complete, or a requirement-only row with no `Verified by` cell. Three arms, each able to
# fail on its own: an absent script or an unconditional exit 0 reds (b) and (c), while a
# checker that never looks at the requirements table reds the real arm on CF-110/CF-112.
out=$(bash "$HERE/docs/audits/prd-blocker-resolution.sh" 2>&1); rc=$?
summary=$(printf '%s\n' "$out" | sed -n 's/^RESULT: OK (\([0-9][0-9]*\) ids: \([0-9][0-9]*\) rows, \([0-9][0-9]*\) requirement-only)$/\1 cited ids, \2 rows, \3 requirement-only/p')
if [ "$rc" -eq 0 ] && [ -n "$summary" ]; then
  say "  PASS  prd-blocker — $summary, exit $rc"
else
  say "  FAIL  prd-blocker — exit $rc: $(printf '%s\n' "$out" | tail -3 | tr '\n' ' ')"
  selftest_fail
fi
tmpd=$(mktemp -d)
# (b) an id in neither namespace, cited inside its own marker pair on a copy of the real PRD
cp "$HERE/docs/PRD-code-factory.md" "$tmpd/prd-unresolved"
printf '<!-- milestone-blockers:begin -->\n%s\n<!-- milestone-blockers:end -->\n' '`CF-999`' >> "$tmpd/prd-unresolved"
out=$(bash "$HERE/docs/audits/prd-blocker-resolution.sh" "$tmpd/prd-unresolved" \
  "$HERE/.coding-hermes/board/tasks.jsonl" 2>&1); rc=$?
if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -q '^FAIL prd-blocker: CF-999 '; then
  say "  PASS  prd-blocker-red — CF-999 unresolved, exit $rc"
else
  say "  FAIL  prd-blocker-red — CF-999 accepted or not named (exit $rc): $(printf '%s\n' "$out" | tail -2 | tr '\n' ' ')"
  selftest_fail
fi
# (c) a region that cites a row the board already closed — a stale citation, not a blocker
closed=$(jq -r 'select(.status=="complete")|.id' "$HERE/.coding-hermes/board/tasks.jsonl" 2>/dev/null | head -1)
if [ -z "$closed" ]; then
  say "  FAIL  prd-blocker-closed — the board carries no complete row to cite"
  selftest_fail
else
  awk -v id="$closed" '
    /^<!-- milestone-blockers:begin -->$/ { print; print "`" id "`"; inb=1; next }
    /^<!-- milestone-blockers:end -->$/   { inb=0; print; next }
    !inb { print }
  ' "$HERE/docs/PRD-code-factory.md" > "$tmpd/prd-closed"
  out=$(bash "$HERE/docs/audits/prd-blocker-resolution.sh" "$tmpd/prd-closed" \
    "$HERE/.coding-hermes/board/tasks.jsonl" 2>&1); rc=$?
  if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -q "^FAIL prd-blocker: $closed "; then
    say "  PASS  prd-blocker-closed — $closed complete, exit $rc"
  else
    say "  FAIL  prd-blocker-closed — $closed accepted as a blocker (exit $rc): $(printf '%s\n' "$out" | tail -2 | tr '\n' ' ')"
    selftest_fail
  fi
fi
rm -rf "$tmpd"
# END cf182-milestone-blockers

say "39. acceptance-plan section mapping covers the tree (CF-198)"
out=$(bash "$HERE/docs/audits/cf198-section-mapping.sh" 2>&1); rc=$?
counts=$(printf '%s\n' "$out" | sed -n 's/^arms_plan=\([0-9][0-9]*\) arms_tree=\([0-9][0-9]*\)$/\1 \2/p')
ap=${counts%% *}
at=${counts##* }
# Compare the two DERIVED counts against each other, never against a frozen literal:
# a hard-coded total turns every legitimate section addition (mapping row + prose both
# updated, checker green) into a red arm and pushes the next agent to edit the number.
if [ "$rc" -eq 0 ] && [ -n "$counts" ] && [ "${ap:-0}" -gt 0 ] && [ "$ap" = "$at" ] \
  && printf '%s\n' "$out" | grep -qx 'RESULT: OK'; then
  say "  PASS  section-mapping-real — green verdict, arms_plan=$ap arms_tree=$at"
else
  say "  FAIL  section-mapping-real — expected RESULT: OK with arms_plan == arms_tree (exit $rc): $(printf '%s\n' "$out" | tail -3 | tr '\n' ' ')"
  selftest_fail
fi
tmpd=$(mktemp -d)
awk '!/^\| §38 /' "$HERE/docs/ACCEPTANCE-PLAN.md" > "$tmpd/plan-missing-row"
out=$(bash "$HERE/docs/audits/cf198-section-mapping.sh" --plan "$tmpd/plan-missing-row" 2>&1); rc=$?
if [ "$rc" -ne 0 ] && ! printf '%s\n' "$out" | grep -qi 'unbound variable' \
  && printf '%s\n' "$out" | grep -Eq '^  FAIL  section-mapping.*§38.*plan'; then
  say "  PASS  section-mapping-red — missing §38 names plan side, exit $rc"
else
  say "  FAIL  section-mapping-red — missing §38 was not named as plan-side drift (exit $rc): $(printf '%s\n' "$out" | tail -3 | tr '\n' ' ')"
  selftest_fail
fi
rm -rf "$tmpd"

# ch:trace row=CF-515 spec=docs/handbook/chapters/VIII-5-tests.md wave=none:serial test=tests/selftest.sh::cf099-drift doc=docs/handbook/chapters/VIII-5-tests.md evidence=tests/selftest.sh::cf099-drift witness=none:local-hermetic-fixture verdict=none:foreman-runs-gitreins commit=none:worker-commit memory=none:foreman-writes-after-publication
cf099_grade() {
  local output="$1" rc="$2"
  [ "$rc" -eq 0 ] && printf '%s\n' "$output" | grep -q '^OK:'
}
cf181_grade() {
  local output="$1" rc="$2" count
  [ "$rc" -eq 0 ] || return 1
  count=$(printf '%s\n' "$output" | sed -n 's/^orphan_count=//p')
  [[ "$count" =~ ^0+$ ]]
}
cf099_out=$(cd "$HERE" && bash "$HERE/docs/audits/cf099-prd-drift-probe.sh" 2>&1); cf099_rc=$?
if cf099_grade "$cf099_out" "$cf099_rc"; then
  say "  PASS  cf099-drift — $(printf '%s\n' "$cf099_out" | grep '^OK:' | tail -1)"
else
  say "  FAIL  cf099-drift — exit $cf099_rc: $(printf '%s\n' "$cf099_out" | tail -3 | tr '\n' ' ')"; selftest_fail cf099-drift
fi
cf181_out=$(cd "$HERE" && python3 docs/audits/cf181-verdict-binding-sweep.py . .coding-hermes/board/tasks.jsonl origin/main 2>&1); cf181_rc=$?
say "  ..    cf181 diagnostics — $(printf '%s\n' "$cf181_out" | grep -E '^(unresolvable_pointers|non_verdict_records|malformed_evidence_entries)=' | tr '\n' ' ')"
if cf181_grade "$cf181_out" "$cf181_rc"; then
  say "  PASS  cf181-orphans — orphan_count=0 (exit $cf181_rc; other diagnostics are non-gating)"
else
  cf181_detail=$(printf '%s\n' "$cf181_out" | sed -n '/^=== ORPHANED ===/,$p')
  [ -n "$cf181_detail" ] || cf181_detail=$(printf '%s\n' "$cf181_out" | tail -4)
  say "  FAIL  cf181-orphans — exit $cf181_rc: $(printf '%s\n' "$cf181_detail" | tr '\n' ' ')"
  selftest_fail cf181-orphans
fi

# Exercise the same graders with real probe output, not just assertions about their source.
tmpd=$(mktemp -d)
section_count=$(grep -cE '^say "[0-9]+\.' "$HERE/tests/selftest.sh")
drift_count=$((section_count + 1))
sed "s/$section_count numbered sections/$drift_count numbered sections/" "$HERE/docs/ACCEPTANCE-PLAN.md" > "$tmpd/plan"
red=$(cd "$HERE" && CF099_PLAN="$tmpd/plan" bash "$HERE/docs/audits/cf099-prd-drift-probe.sh" 2>&1); red_rc=$?
if ! cf099_grade "$red" "$red_rc" && printf '%s\n' "$red" | grep -q "^DRIFT: plan says $drift_count sections"; then
  say "  PASS  cf099-drift-red — section drift refused (exit $red_rc)"
else
  say "  FAIL  cf099-drift-red — section drift was not refused (exit $red_rc)"; selftest_fail cf099-drift-red
fi
# The sweep reads git objects, not a filesystem board. Create a private git fixture with
# an actually orphaned verdict; malformed evidence alone is deliberately non-gating (CF-514).
mkdir -p "$tmpd/repo"
git init -q "$tmpd/repo"
printf '%s\n' '{"id":"CF-FIXTURE","status":"complete","detail":{"evidence":[{"run_id":"fixture","artifacts":["verdict.json"]}]}}' > "$tmpd/repo/board.jsonl"
printf '%s\n' '{"commit":"0000000000000000000000000000000000000000","passed":true}' > "$tmpd/repo/verdict.json"
git -C "$tmpd/repo" add board.jsonl verdict.json
fixture_tree=$(git -C "$tmpd/repo" write-tree)
fixture_commit=$(printf 'fixture\n' | GIT_AUTHOR_NAME=Fixture GIT_AUTHOR_EMAIL=fixture@example.invalid GIT_COMMITTER_NAME=Fixture GIT_COMMITTER_EMAIL=fixture@example.invalid git -C "$tmpd/repo" commit-tree "$fixture_tree")
git -C "$tmpd/repo" update-ref refs/heads/fixture "$fixture_commit"
red=$(python3 "$HERE/docs/audits/cf181-verdict-binding-sweep.py" "$tmpd/repo" board.jsonl refs/heads/fixture 2>&1); red_rc=$?
if ! cf181_grade "$red" "$red_rc" && printf '%s\n' "$red" | grep -q '^CF-FIXTURE run=fixture ' \
  && ! cf181_grade 'status=CLEAN' 0 && ! cf181_grade 'orphan_count=invalid' 0 \
  && ! cf181_grade 'orphan_count=0' 2; then
  say "  PASS  cf181-orphans-red — orphan CF-FIXTURE, missing/invalid count and probe error refused"
else
  say "  FAIL  cf181-orphans-red — orphan or invalid reading was accepted: $(printf '%s\n' "$red" | tail -4 | tr '\n' ' ')"; selftest_fail cf181-orphans-red
fi
rm -rf "$tmpd"

# CF-552 negative fixture: a completed row named inside the open-defect sentence must fail the
# probe's board-status leg. CF-099 is `complete`; the fixture inserts it into the eleven-defect
# sentence of a private PRD copy (CF099_PRD), so the insertion — not the live PRD — is what the
# probe grades. The premise is asserted, so a PRD rewording cannot silently vacate the arm.
tmpd=$(mktemp -d)
sed -E 's/(eleven open defects read unchanged( at `[^`]*`)?: )`CF-001`/\1`CF-099`, `CF-001`/' \
  "$HERE/docs/PRD-code-factory.md" > "$tmpd/prd"
if grep -q '`: `CF-099`, `CF-001`' "$tmpd/prd"; then
  # CF-476 tick: the premise must hold on the FIRST status block, because the probe reads only that
  # block while sed rewrites every match. A newer block worded without " read unchanged at `<sha>`: "
  # left the insertion in a lower block, the probe saw no contradiction, and this arm passed for the
  # wrong reason (hosted run 46976569865, 41ac944d: exit 0 accepted).
  if [ -z "$(grep -m1 '^\*\*Status 20' "$tmpd/prd" | grep -F '`: `CF-099`, `CF-001`')" ]; then
    say "  FAIL  cf099-drift-blocker-red — fixture premise lost: the insertion landed below the first status block, which the probe is the only one reading"; selftest_fail
  else
  red=$(cd "$HERE" && CF099_PRD="$tmpd/prd" bash "$HERE/docs/audits/cf099-prd-drift-probe.sh" 2>&1); red_rc=$?
  if ! cf099_grade "$red" "$red_rc" \
    && printf '%s\n' "$red" | grep -q '^DRIFT: milestone lists CF-099 as an open blocker, board says complete'; then
    say "  PASS  cf099-drift-blocker-red — complete row CF-099 named in the open-defect sentence refused (exit $red_rc)"
  else
    say "  FAIL  cf099-drift-blocker-red — a complete row in the open-defect sentence was accepted (exit $red_rc): $(printf '%s\n' "$red" | tail -3 | tr '\n' ' ')"; selftest_fail
  fi
  fi
else
  say "  FAIL  cf099-drift-blocker-red — fixture premise lost: the open-defect sentence no longer matches the insertion anchor"; selftest_fail
fi
rm -rf "$tmpd"

# CF-121: the snapshot leg grades the PRD status block's row/event counts against the board at
# the PUBLISHED ref (CF099_REF, default origin/main), not against the tip the acceptance plan
# freezes — that comparison could not fail. Four arms over private PRD copies: the green
# direction (counts matching the ref pass), the rows and events mismatch directions (each
# refused naming both numbers), and the fail-closed direction (an unreadable ref is refused,
# never skipped). Each red arm asserts its fixture premise first, so a PRD reflow that moves the
# census phrase cannot silently vacate the arm.
# ch:trace row=CF-121 spec=docs/handbook/chapters/VIII-5-tests.md wave=none:serial test=tests/selftest.sh::cf099-snapshot-rows-red doc=docs/handbook/chapters/VIII-5-tests.md evidence=tests/selftest.sh::cf099-snapshot-rows-red witness=none:local-hermetic-fixture verdict=none:foreman-runs-gitreins commit=none:worker-commit memory=none:foreman-writes-after-publication
tmpd=$(mktemp -d)
snap_ref=origin/main
snap_rows=$(git -C "$HERE" show "$snap_ref:.coding-hermes/board/tasks.jsonl" | wc -l)
snap_events=$(git -C "$HERE" show "$snap_ref:.coding-hermes/board/events.jsonl" | wc -l)
cp "$HERE/docs/PRD-code-factory.md" "$tmpd/prd-match"
if grep -qF "$snap_rows task rows" "$tmpd/prd-match" && grep -qF "$snap_events events" "$tmpd/prd-match"; then
  green=$(cd "$HERE" && CF099_PRD="$tmpd/prd-match" bash "$HERE/docs/audits/cf099-prd-drift-probe.sh" 2>&1); green_rc=$?
  if cf099_grade "$green" "$green_rc" \
    && printf '%s\n' "$green" | grep -q "prd_rows=$snap_rows prd_events=$snap_events"; then
    say "  PASS  cf099-snapshot-green — PRD copy matching the published ref passes and the leg read the counts (exit $green_rc)"
  else
    say "  FAIL  cf099-snapshot-green — a matching PRD copy did not pass, or the snapshot leg did not read the counts (exit $green_rc): $(printf '%s\n' "$green" | tail -3 | tr '\n' ' ')"; selftest_fail
  fi
else
  say "  FAIL  cf099-snapshot-green — fixture premise lost: the PRD status block no longer states the published ref's counts ($snap_rows rows / $snap_events events)"; selftest_fail
fi
stale_rows=$((snap_rows - 1))
awk -v old="$snap_rows task rows" -v new="$stale_rows task rows" \
  '{ if (!done && (i = index($0, old))) { $0 = substr($0, 1, i - 1) new substr($0, i + length(old)); done = 1 } print }' \
  "$tmpd/prd-match" > "$tmpd/prd-stale-rows"
if grep -qF "$stale_rows task rows" "$tmpd/prd-stale-rows"; then
  red=$(cd "$HERE" && CF099_PRD="$tmpd/prd-stale-rows" bash "$HERE/docs/audits/cf099-prd-drift-probe.sh" 2>&1); red_rc=$?
  if ! cf099_grade "$red" "$red_rc" \
    && printf '%s\n' "$red" | grep -q "^DRIFT: PRD status block says $stale_rows task rows, published ref $snap_ref carries $snap_rows"; then
    say "  PASS  cf099-snapshot-rows-red — $stale_rows-vs-$snap_rows row drift refused naming both numbers (exit $red_rc)"
  else
    say "  FAIL  cf099-snapshot-rows-red — row drift was not refused naming both numbers (exit $red_rc): $(printf '%s\n' "$red" | tail -3 | tr '\n' ' ')"; selftest_fail
  fi
else
  say "  FAIL  cf099-snapshot-rows-red — fixture premise lost: the census substitution did not land"; selftest_fail
fi
stale_events=$((snap_events + 1))
awk -v old="$snap_events events" -v new="$stale_events events" \
  '{ if (!done && (i = index($0, old))) { $0 = substr($0, 1, i - 1) new substr($0, i + length(old)); done = 1 } print }' \
  "$tmpd/prd-match" > "$tmpd/prd-stale-events"
if grep -qF "$stale_events events" "$tmpd/prd-stale-events"; then
  red=$(cd "$HERE" && CF099_PRD="$tmpd/prd-stale-events" bash "$HERE/docs/audits/cf099-prd-drift-probe.sh" 2>&1); red_rc=$?
  if ! cf099_grade "$red" "$red_rc" \
    && printf '%s\n' "$red" | grep -q "^DRIFT: PRD status block says $stale_events events, published ref $snap_ref carries $snap_events"; then
    say "  PASS  cf099-snapshot-events-red — $stale_events-vs-$snap_events event drift refused naming both numbers (exit $red_rc)"
  else
    say "  FAIL  cf099-snapshot-events-red — event drift was not refused naming both numbers (exit $red_rc): $(printf '%s\n' "$red" | tail -3 | tr '\n' ' ')"; selftest_fail
  fi
else
  say "  FAIL  cf099-snapshot-events-red — fixture premise lost: the census substitution did not land"; selftest_fail
fi
red=$(cd "$HERE" && CF099_REF=refs/heads/cf099-no-such-ref bash "$HERE/docs/audits/cf099-prd-drift-probe.sh" 2>&1); red_rc=$?
if ! cf099_grade "$red" "$red_rc" \
  && printf '%s\n' "$red" | grep -q "^DRIFT: published ref refs/heads/cf099-no-such-ref is not resolvable"; then
  say "  PASS  cf099-snapshot-ref-red — unreadable published ref refused fail-closed (exit $red_rc)"
else
  say "  FAIL  cf099-snapshot-ref-red — an unreadable published ref did not fail closed (exit $red_rc): $(printf '%s\n' "$red" | tail -3 | tr '\n' ' ')"; selftest_fail
fi
rm -rf "$tmpd"

say "40. the bunker provisioner fails closed, and its config file is data not code (CF-214)"
bash -n "$HERE/scripts/bunker-provision.sh" && say "  PASS  bash -n scripts/bunker-provision.sh" || { say "  FAIL  provision syntax"; selftest_fail; }
bash -n "$HERE/scripts/bunker-crier-connect.sh" && say "  PASS  bash -n scripts/bunker-crier-connect.sh" || { say "  FAIL  crier-connect syntax"; selftest_fail; }

out=$(/bin/bash "$HERE/scripts/bunker-provision.sh" --config /nonexistent.conf --check 2>&1); rc=$?
if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -q 'FAIL  config — cannot read'; then
  say "  PASS  absent config -> named FAIL, exit $rc"
else
  say "  FAIL  absent config was not refused (exit $rc)"; selftest_fail
fi

tmpd=$(mktemp -d)
printf 'PROJECT=demo\nrm -rf /tmp/should-never-run\n' > "$tmpd/shell.conf"
out=$(/bin/bash "$HERE/scripts/bunker-provision.sh" --config "$tmpd/shell.conf" --check 2>&1); rc=$?
if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -q 'is not KEY=VALUE'; then
  say "  PASS  a shell line in the config is refused, never executed, exit $rc"
else
  say "  FAIL  config parser accepted a shell line (exit $rc)"; selftest_fail
fi
[ -e /tmp/should-never-run ] && { say "  FAIL  the config file was EXECUTED"; selftest_fail; rm -rf /tmp/should-never-run; }

out=$(env -i PATH=/usr/bin:/bin HOME="$HOME" /bin/bash "$HERE/scripts/bunker-provision.sh" --check --project demo 2>&1); rc=$?
if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -q 'FAIL  bunker_cli'; then
  say "  PASS  no bunker client -> named FAIL, exit $rc (a vacuous PASS would be the bug)"
else
  say "  FAIL  missing bunker client did not surface (exit $rc)"; selftest_fail
fi

# CF-507: the agent row must measure the client's OUTPUT, not its exit status. The pytest
# file pins the stub arms; this row is what keeps that file reachable from the repo gate.
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_bunker_provision_agent_row.py" >/dev/null 2>&1; then
  say "  PASS  agent row measures the client output: a silent rc-0 client FAILs and quotes 0 bytes (CF-507)"
else
  say "  FAIL  agent row accepted a silent rc-0 client (CF-507)"; selftest_fail
fi

# ch:trace row=CF-247 spec=docs/handbook/chapters/M1-provisioning.md#a-bunker-exec-budget-is-capped-at-300-s test=tests/test_bunker_exec_ceiling.py doc=docs/handbook/chapters/M1-provisioning.md evidence=tests/test_bunker_exec_ceiling.py::test_over_ceiling_is_refused_before_any_bunker_call witness=none:refusal-stub-marker-never-written verdict=none:foreman-will-run-gitreins commit=none:worker-commit memory=none:foreman-close
# CF-247: a bunker exec budget above the 300 s client stream ceiling is refused BEFORE any
# network call, in both probe CLIs. The pytest file pins the refusal, the at-ceiling and
# default permissive arms, local mode, the help text, and the single definition of the
# number; this row is what keeps that file reachable from the repo gate.
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_bunker_exec_ceiling.py" >/dev/null 2>&1; then
  say "  PASS  bunker exec budget above the 300s ceiling is refused before any bunker call (CF-247)"
else
  say "  FAIL  a bunker exec budget above the 300s ceiling reached the network (CF-247)"; selftest_fail
fi

# ch:trace row=P5G-21 spec=docs/handbook/chapters/M1-provisioning.md#iiim1s7 wave=none:sync-lane-inline test=tests/test_p5g21_network_contract.py doc=docs/handbook/chapters/M1-provisioning.md evidence=tests/test_p5g21_network_contract.py::ContractTest::test_positive_and_negative_vectors witness=none:offline-deterministic-vector-no-live-node verdict=none:foreman-will-run-gitreins commit=none:worker-commit memory=none:foreman-close
# P5G-21: the S7 bootstrap-network table is the row's deterministic artifact. This arm keeps
# its validator (one positive vector, two negative vectors, scoped to the S7 section) reachable
# from the repository gate, so the contract table cannot regress while the suite stays green.
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_p5g21_network_contract.py" >/dev/null 2>&1; then
  say "  PASS  bootstrap network contract table validates with discriminating negative vectors (P5G-21)"
else
  say "  FAIL  bootstrap network contract table no longer validates (P5G-21)"; selftest_fail
fi

# ch:trace row=CF-553 spec=docs/handbook/chapters/M1-provisioning.md#iiim1s6 wave=none:sync-lane-inline test=tests/test_p5g20_provisioning_lifecycle.py doc=docs/handbook/chapters/M1-provisioning.md evidence=tests/test_p5g20_provisioning_lifecycle.py::TestP5G20Section::test_five_labelled_lines_present_exactly_once witness=none:offline-deterministic-vector-no-live-node verdict=none:foreman-will-run-gitreins commit=none:worker-commit memory=none:foreman-close
# CF-553: the S6 provisioning-lifecycle acceptance arms must parse exactly the III.M1.S6
# span, bounded at the next sibling '### ' heading — not the next '## ' chapter section,
# which leaked S7/S8 into the span and double-counted every facet label. This arm keeps
# the boundary (and the five-labels-exactly-once check) reachable from the repo gate.
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_p5g20_provisioning_lifecycle.py" >/dev/null 2>&1; then
  say "  PASS  provisioning lifecycle checks bind to the exact III.M1.S6 span (CF-553)"
else
  say "  FAIL  provisioning lifecycle checks leak sibling sections into III.M1.S6 (CF-553)"; selftest_fail
fi

# ch:trace row=CF-253 spec=docs/handbook/chapters/M2-dispatch.md#iiim2s3--result-attribution-cf-133 test=tests/cf253_stall_witness.py doc=docs/handbook/chapters/M2-dispatch.md evidence=tests/cf253_stall_witness.py:arm_silent_socket witness=none:local-fixture verdict=none:foreman-will-run-gitreins commit=none:worker-commit memory=none:foreman-close
# CF-253: this gate is pytest-free (CI installs go and ruff only), so the arm runs the
# plain-python witness. tests/test_cf253_harness_stall_bound.py pins the same behaviour
# with pytest for the local guard lane.
cf253_out=$(PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/cf253_stall_witness.py" 2>&1)
if [ $? -eq 0 ]; then
  say "  PASS  silent harness stall bound and CPU progress (CF-253)"
else
  say "  FAIL  silent harness stall bound and CPU progress (CF-253)"
  printf '%s\n' "$cf253_out" | sed 's/^/        /'
  selftest_fail
fi

# BEGIN cf057-apply-refusal
# CF-057: bunker-server-install.sh has no measured generic install path. Its --apply
# spelling must therefore be a deliberate refusal, not an ignored argument that runs
# the read-only check and can print RESULT: PASS. The fixture supplies a server, config,
# and an isolated HOME so the arm remains detached from the live host.
say "32a. bunker-server-install --apply refuses instead of false-green checking (CF-057)"
# The usage banner and parser must advertise and accept exactly the same option set. This
# source-level parity arm catches a future header-only promise or a parser-only flag.
cf057_header_flags=$(sed -n '4,9p' "$HERE/scripts/bunker-server-install.sh" \
  | grep -oE -- '--[a-z-]+' | sort -u | tr '\n' ' ')
cf057_parser_flags=$(sed -n '/^while \[ "\$#" -gt 0 \]/,/^done/p' "$HERE/scripts/bunker-server-install.sh" \
  | grep -oE -- '--[a-z-]+' | sort -u | tr '\n' ' ')
if [ "$cf057_header_flags" = "--apply --check --json --reap-orphans " ] \
  && [ "$cf057_parser_flags" = "$cf057_header_flags" ]; then
  say "  PASS  CF-057 usage lists exactly parser flags: ${cf057_header_flags% }"
else
  say "  FAIL  CF-057 usage/parser flag mismatch (usage='$cf057_header_flags' parser='$cf057_parser_flags')"
  selftest_fail
fi
cf057_tmp=$(mktemp -d)
mkdir -p "$cf057_tmp/bin" "$cf057_tmp/home"
printf '%s\n' 'server: fixture-server' > "$cf057_tmp/config.yaml"
printf '%s\n' '#!/usr/bin/env bash' 'printf called > "$CF057_CALL_MARKER"' > "$cf057_tmp/bin/bunker"
chmod +x "$cf057_tmp/bin/bunker"
out=$(env -i PATH="$cf057_tmp/bin:/usr/bin:/bin" HOME="$cf057_tmp/home" \
  BUNKER_SERVER=fixture-server BUNKER_CONFIG="$cf057_tmp/config.yaml" \
  CF057_CALL_MARKER="$cf057_tmp/bunker-called" \
  /bin/bash "$HERE/scripts/bunker-server-install.sh" --apply 2>&1); rc=$?
if [ "$rc" -eq 2 ] \
  && printf '%s\n' "$out" | grep -Fq 'FAIL  apply — unsupported:' \
  && printf '%s\n' "$out" | grep -Fq 'RESULT: FAIL (apply unsupported)' \
  && ! printf '%s\n' "$out" | grep -Eq '(^|[[:space:]])(PASS|OK)([[:space:]]|$)' \
  && ! printf '%s\n' "$out" | grep -Fq 'RESULT: PASS' \
  && [ ! -e "$cf057_tmp/bunker-called" ] \
  && [ -z "$(find "$cf057_tmp/home" -mindepth 1 -print -quit)" ]; then
  say "  PASS  CF-057 --apply -> named unsupported refusal, exit $rc, no fixture command or HOME mutation"
else
  say "  FAIL  CF-057 --apply was not fail-closed (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

# The ordinary check path remains available, and --reap-orphans does not consume an
# unrelated positional argument as if it were another flag.
out=$(env -i PATH="$cf057_tmp/bin:/usr/bin:/bin" HOME="$cf057_tmp/home" \
  BUNKER_SERVER=fixture-server BUNKER_CONFIG="$cf057_tmp/config.yaml" \
  CF057_CALL_MARKER="$cf057_tmp/bunker-called" \
  /bin/bash "$HERE/scripts/bunker-server-install.sh" --check 2>&1); rc=$?
if [ "$rc" -eq 0 ] \
  && printf '%s\n' "$out" | grep -Fq 'bunker server: fixture-server' \
  && printf '%s\n' "$out" | grep -Fq 'RESULT: PASS' \
  && [ -e "$cf057_tmp/bunker-called" ]; then
  say "  PASS  CF-057 --check remains a measured check path, exit $rc"
else
  say "  FAIL  CF-057 --check no longer reaches the check path (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

out=$(env -i PATH="$cf057_tmp/bin:/usr/bin:/bin" HOME="$cf057_tmp/home" \
  BUNKER_SERVER=fixture-server BUNKER_CONFIG="$cf057_tmp/config.yaml" \
  CF057_CALL_MARKER="$cf057_tmp/bunker-called" \
  /bin/bash "$HERE/scripts/bunker-server-install.sh" --reap-orphans unexpected 2>&1); rc=$?
if [ "$rc" -eq 2 ] \
  && printf '%s\n' "$out" | grep -Fq 'FAIL  usage — unsupported option unexpected' \
  && ! printf '%s\n' "$out" | grep -Fq 'RESULT: PASS'; then
  say "  PASS  CF-057 --reap-orphans rejects an extra argument, exit $rc"
else
  say "  FAIL  CF-057 --reap-orphans accepted an extra argument (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi
rm -rf "$cf057_tmp"

# CF-483: classify the bunker status residue by its measured counts, not the label
# "orphan". The red control reproduces the old grep predicate against the clean fixture.
say "32b. bunker-server-install classifies server-reported residue counts (CF-483)"
cf483_tmp=$(mktemp -d)
mkdir -p "$cf483_tmp/bin" "$cf483_tmp/home"
printf 'server: fixture-server\n' > "$cf483_tmp/config.yaml"
printf '%s\n' \
  '#!/usr/bin/env bash' \
  'case "$1" in' \
  '  --version) printf "fixture\\n" ;;' \
  '  list) exit 0 ;;' \
  '  status) printf "Server: fixture-server\\n  Residue:  %s\\n" "$CF483_RESIDUE" ;;' \
  '  *) exit 2 ;;' \
  'esac' > "$cf483_tmp/bin/bunker"
chmod +x "$cf483_tmp/bin/bunker"
cf483_zero='0 orphan users, 0 orphan homes, 0 orphan keys, 0 stale linger entries'
cf483_leaky='0 orphan users, 3 orphan homes, 2 orphan keys, 1 stale linger entry'
cf483_zero_out=$(env -i PATH="$cf483_tmp/bin:/usr/bin:/bin" HOME="$cf483_tmp/home" \
  BUNKER_SERVER=fixture-server BUNKER_CONFIG="$cf483_tmp/config.yaml" \
  CF483_RESIDUE="$cf483_zero" /bin/bash "$HERE/scripts/bunker-server-install.sh" --check 2>&1)
cf483_zero_rc=$?
cf483_leaky_out=$(env -i PATH="$cf483_tmp/bin:/usr/bin:/bin" HOME="$cf483_tmp/home" \
  BUNKER_SERVER=fixture-server BUNKER_CONFIG="$cf483_tmp/config.yaml" \
  CF483_RESIDUE="$cf483_leaky" /bin/bash "$HERE/scripts/bunker-server-install.sh" --check 2>&1)
cf483_leaky_rc=$?
cf483_bad_out=$(env -i PATH="$cf483_tmp/bin:/usr/bin:/bin" HOME="$cf483_tmp/home" \
  BUNKER_SERVER=fixture-server BUNKER_CONFIG="$cf483_tmp/config.yaml" \
  CF483_RESIDUE='Residue unavailable' /bin/bash "$HERE/scripts/bunker-server-install.sh" --check 2>&1)
cf483_bad_rc=$?
# CF-495: a leaking host is a counted FAIL, not a warning — the exit status is the contract
# automation reads. The last line must be `RESULT: FAIL (N)` with N >= 1, and the counts row
# must still carry the measured values.
cf483_leaky_last=$(printf '%s\n' "$cf483_leaky_out" | tail -1)
cf483_leaky_n=$(printf '%s\n' "$cf483_leaky_last" | sed -n 's/^RESULT: FAIL (\([0-9][0-9]*\))$/\1/p')
if [ "$cf483_zero_rc" -eq 0 ] \
  && ! printf '%s\n' "$cf483_zero_out" | grep -Fq '  WARN  residue' \
  && printf '%s\n' "$cf483_zero_out" | grep -Fq 'PASS  residue — 0 orphan users, 0 orphan homes, 0 orphan keys, 0 stale linger entries (server-reported)' \
  && printf '%s\n' "$cf483_zero_out" | grep -Fq 'RESULT: PASS' \
  && [ "$cf483_leaky_rc" -ne 0 ] \
  && [ -n "$cf483_leaky_n" ] && [ "$cf483_leaky_n" -ge 1 ] \
  && printf '%s\n' "$cf483_leaky_out" | grep -E '^  FAIL  residue — .*3 orphan homes.*2 orphan keys' >/dev/null \
  && printf '%s\n' "$cf483_leaky_out" | grep -Fq 'node_hygiene.py reap (CF-003)' \
  && [ "$cf483_bad_rc" -eq 0 ] \
  && printf '%s\n' "$cf483_bad_out" | grep -Fq 'WARN  residue — server-reported counts could not be parsed'; then
  say "  PASS  CF-483/CF-495 clean counts pass; 3 homes/2 keys FAIL with values and exit $cf483_leaky_rc (RESULT: FAIL ($cf483_leaky_n)); unparseable counts stay an unmeasured warning"
else
  say "  FAIL  CF-483/CF-495 residue count fixtures (zero exit $cf483_zero_rc, leaky exit $cf483_leaky_rc last line '${cf483_leaky_last}', unparseable exit $cf483_bad_rc)"
  printf '%s\n' "$cf483_zero_out" "$cf483_leaky_out" "$cf483_bad_out" | sed 's/^/    | /'
  selftest_fail
fi
# CF-495 red control: the PRE-FIX script classified the same leaking fixture as a warning and
# exited 0. The pre-fix revision is resolved by CONTENT, never by position: once this fix is
# committed HEAD carries the fixed script, so `git show HEAD:...` would silently hand the test a
# copy of the code under test and the control would pass for the wrong reason.
cf483_prefix_rev=""
while IFS= read -r cf483_rev; do
  if git -C "$HERE" show "$cf483_rev:scripts/bunker-server-install.sh" 2>/dev/null \
    | grep -Fq 'warn "residue" "$residue_report'; then
    cf483_prefix_rev="$cf483_rev"
    break
  fi
done < <(git -C "$HERE" log --format=%H -n 40 -- scripts/bunker-server-install.sh 2>/dev/null)
# The pre-fix copy sources lib.sh from its own directory, so it runs from a sibling
# `scripts/` directory that carries the real lib.sh — not from $cf483_tmp, where the
# missing library would abort it before any check ran (and prove nothing).
mkdir -p "$cf483_tmp/prefix/scripts"
ln -sf "$HERE/scripts/lib.sh" "$cf483_tmp/prefix/scripts/lib.sh"
if [ -n "$cf483_prefix_rev" ] \
  && git -C "$HERE" show "$cf483_prefix_rev:scripts/bunker-server-install.sh" > "$cf483_tmp/prefix/scripts/bunker-server-install.sh" 2>/dev/null \
  && grep -Fq 'warn "residue" "$residue_report' "$cf483_tmp/prefix/scripts/bunker-server-install.sh"; then
  cf483_prefix_out=$(env -i PATH="$cf483_tmp/bin:/usr/bin:/bin" HOME="$cf483_tmp/home" \
    BUNKER_SERVER=fixture-server BUNKER_CONFIG="$cf483_tmp/config.yaml" \
    CF483_RESIDUE="$cf483_leaky" /bin/bash "$cf483_tmp/prefix/scripts/bunker-server-install.sh" --check 2>&1)
  cf483_prefix_rc=$?
  if [ "$cf483_prefix_rc" -eq 0 ] \
    && [ "$(printf '%s\n' "$cf483_prefix_out" | tail -1)" = 'RESULT: PASS' ] \
    && printf '%s\n' "$cf483_prefix_out" | grep -Fq '  WARN  residue'; then
    # The control compares the pre-fix revision against the file UNDER TEST, whose exit status is
    # $cf483_leaky_rc — printed so a reverted tree reads as an obvious contradiction, not a pass.
    say "  PASS  CF-495 red control: pre-fix ${cf483_prefix_rev:0:8} passes the leaking host (exit $cf483_prefix_rc, RESULT: PASS) while scripts/bunker-server-install.sh under test exits $cf483_leaky_rc (last line '$cf483_leaky_last')"
  else
    say "  FAIL  CF-495 red control: pre-fix ${cf483_prefix_rev:0:8} did not reproduce the old pass (exit $cf483_prefix_rc, last line '$(printf '%s\n' "$cf483_prefix_out" | tail -1)') against the script under test's exit $cf483_leaky_rc"
    printf '%s\n' "$cf483_prefix_out" | sed 's/^/    | /'
    selftest_fail
  fi
else
  say "  FAIL  CF-495 red control: no pre-fix revision of scripts/bunker-server-install.sh found in this checkout — the control cannot prove the arm can fail"
  selftest_fail
fi
# Before the fix, grep -qi orphan classified this exact clean status block as residue.
if printf '%s\n' "$cf483_zero" | grep -qi 'orphan' \
  && ! printf '%s\n' "$cf483_zero_out" | grep -Fq '  WARN  residue'; then
  say "  PASS  CF-483 red control: pre-fix orphan-label predicate warns on the clean fixture; measured-count check does not"
else
  say "  FAIL  CF-483 red control did not distinguish the pre-fix clean-host false warning"
  selftest_fail
fi
rm -rf "$cf483_tmp"

# ch:trace row=CF-057 spec=docs/handbook/chapters/M1-provisioning.md#3-submodule-inventory wave=none:serial-test-gap test=tests/selftest.sh::cf057-apply-refusal doc=docs/handbook/chapters/M1-provisioning.md evidence=tests/selftest.sh::cf057-apply-refusal witness=none:local-test-only verdict=none:foreman-judges-after-push commit=none:foreman-fills-after-commit memory=none:foreman-resolves
# STATUS: partial
# TIER: T1
# EVIDENCE: CF-057 fixture passes; bash -n scripts/bunker-server-install.sh passes; full bash tests/selftest.sh reaches SELFTEST: FAIL (3) on pre-existing unrelated fixtures

# a flag handler may only assign CLI_* variables: anything else is overwritten by load_config and the
# documented flag silently does nothing (four of them did, including --github-token-file)
direct=$(awk '/^while \[ \$# -gt 0 \]/,/^done/' "$HERE/scripts/bunker-provision.sh" \
  | grep -E '^\s+--[a-z-]+\)' | grep -vE 'CLI_|usage|YES=|CONFIG=|MODE=' | head -3)
if [ -z "$direct" ]; then
  say "  PASS  every flag handler assigns only CLI_* (so the command line survives load_config)"
else
  say "  FAIL  a flag assigns a variable the config will overwrite: $(printf '%s' "$direct" | tr '\n' ' ')"
  selftest_fail
fi

# the preflight must validate the credential FILES it will read, before it touches a host, and its
# passing row must NAME them: "every file is readable" without a path proves nothing was measured
if grep -q 'ok "inputs" "readable: ' "$HERE/scripts/bunker-provision.sh"; then
  say "  PASS  the preflight names every credential file it read"
else
  say "  FAIL  the preflight reports readability without naming a file"; selftest_fail
fi

# every documented config key must parse: a key that exists in the variables but not in the
# parser's allowlist is a control that silently cannot be set (it happened twice)
tmpd=$(mktemp -d)
cat > "$tmpd/all.conf" <<'CONF'
PROJECT=demo
AGENT=demo-node
SERVER=demo-server
REPO=https://example.invalid/x.git
REF=main
HARNESS=hermes
NAMESPACE=demo
NAMESPACES=demo,extra
TTL=1d
GIT_AUTHOR_NAME=A
GIT_AUTHOR_EMAIL=a@example.invalid
GIT_CO_AUTHOR=B <b@example.invalid>
GITHUB_TOKEN_FILE=/dev/null
DUCKBRAIN_TOKEN_FILE=/dev/null
S3_ENV_FILE=/dev/null
NODE_ENV_FILE=/dev/null
CRIER_AGENT_KEY_FILE=/dev/null
CRIER_AUTH_TOKEN_FILE=/dev/null
CRIER_URL=http://example.invalid:8767
DUCKBRAIN_URL=http://example.invalid:3000
CONFIG_SET_MODEL_PROVIDER=custom:x
CONFIG_SET_MODEL_NAME=m
CONFIG_SET_GATEWAY_BIND=0.0.0.0
CONFIG_SET_GATEWAY_PORT=10800
CONFIG_SET_AGENT_MAX_ITERATIONS=40
CONF
out=$(/bin/bash "$HERE/scripts/bunker-provision.sh" --config "$tmpd/all.conf" --check 2>&1)
if printf '%s\n' "$out" | grep -q '  PASS  config' && ! printf '%s\n' "$out" | grep -q 'unknown key'; then
  say "  PASS  every documented config key parses ($(grep -c '=' "$tmpd/all.conf") keys, no unknown-key row)"
else
  say "  FAIL  a documented config key is not accepted: $(printf '%s\n' "$out" | grep 'unknown key' | head -2 | tr '\n' ' ')"
  selftest_fail
fi
rm -rf "$tmpd"

# the node-side gate refuses to install without an identity to commit under
bash -n "$HERE/scripts/install-gitreins.sh" || { say "  FAIL  install-gitreins syntax"; selftest_fail; }
out=$(/bin/bash "$HERE/scripts/install-gitreins.sh" --apply --repo "$HERE" --author-name "" --author-email "" 2>&1); rc=$?
if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -q "identity — --author-name and --author-email are required"; then
  say "  PASS  gitreins installer refuses an anonymous node, exit $rc"
else
  say "  FAIL  gitreins installer accepted an empty identity (exit $rc)"; selftest_fail
fi

# CF-266: `--check` used to certify a hook it could never run. installed() fell back to whatever
# `gitreins` was on PATH and reported both sources identically, so apply() answered "already at
# pin (no install)", created no venv, then wrote a hook pinned to $VENV/bin/gitreins — the first
# commit in that repo died with "No such file or directory". Three offline arms: the check must
# name the interpreter it cannot run; --apply with only a PATH binary must create the venv or
# refuse, never write a dead hook; and once the venv carries the pin the hook it writes must
# really execute, measured by the stub's own marker on a real commit.
cf266_tmp=$(mktemp -d)
cf266_home="$cf266_tmp/home"
mkdir -p "$cf266_home" "$cf266_tmp/bin"
cf266_pin=$(grep -m1 '^PIN=' "$HERE/scripts/install-gitreins.sh" | sed 's/[^0-9.]//g')
cat > "$cf266_tmp/bin/gitreins" <<STUB
#!/usr/bin/env bash
[ "\${1:-}" = --version ] && { echo "gitreins $cf266_pin"; exit 0; }
exit 0
STUB
chmod +x "$cf266_tmp/bin/gitreins"
# Every git call reads the fixture home only: an ambient global core.hooksPath would bypass the
# hook under test and make the commit arm vacuous.
cf266_git() { env -u GIT_CONFIG_GLOBAL -u GIT_CONFIG_SYSTEM HOME="$cf266_home" XDG_CONFIG_HOME="$cf266_home/.config" git "$@"; }
cf266_git config --global user.name fixture
cf266_git config --global user.email fixture@example.invalid
cf266_run() {  # cf266_run <repo> <mode...> — the installer exactly as a node would run it, no network
  local repo="$1"; shift
  env -u GIT_CO_AUTHOR HOME="$cf266_home" XDG_CONFIG_HOME="$cf266_home/.config" \
    PATH="$cf266_tmp/bin:$PATH" PIP_NO_INDEX=1 GITREINS_VENV="$cf266_tmp/venv" NODE_REPO="$repo" \
    /bin/bash "$HERE/scripts/install-gitreins.sh" "$@"
}
# a repo whose hook names an interpreter that is not there — the shape apply() used to write
cf266_seed() {  # cf266_seed <repo> <hook:yes|no>
  local repo="$1" hook="$1/.git/hooks/pre-commit"
  git init -q -b main "$repo"
  mkdir -p "$repo/.gitreins"; printf 'guards: []\n' > "$repo/.gitreins/config.yaml"
  [ "$2" = yes ] || return 0
  cat > "$hook" <<HOOK
#!/usr/bin/env bash
# (DF-011): a bare \`gitreins\` resolves via PATH
REPO_ROOT="\$(git rev-parse --show-toplevel)"
if [ ! -f "\$REPO_ROOT/.gitreins/config.yaml" ]; then
    exit 0
fi
cd "\$REPO_ROOT"
$cf266_tmp/venv/bin/gitreins guard --quality-async
exit \$?
HOOK
  chmod +x "$hook"
}
cf266_hookbin() { [ -r "$1/.git/hooks/pre-commit" ] && sed -n 's/^\(.*\/gitreins\) guard.*/\1/p' "$1/.git/hooks/pre-commit" | head -1; }

cf266_seed "$cf266_tmp/repo-broken" yes
out=$(cf266_run "$cf266_tmp/repo-broken" --check 2>&1); rc=$?
if [ "$rc" -ne 0 ] \
  && printf '%s\n' "$out" | grep -Fq "  FAIL  hook" \
  && printf '%s\n' "$out" | grep -Fq "calls $cf266_tmp/venv/bin/gitreins which does not exist" \
  && ! printf '%s\n' "$out" | grep -q 'GITREINS: PASS'; then
  say "  PASS  CF-266: --check names the hook interpreter that is absent and never says GITREINS: PASS"
else
  say "  FAIL  CF-266: --check certified a hook whose interpreter is absent (exit $rc): $(printf '%s\n' "$out" | grep -Ei 'hook|GITREINS' | head -3 | tr '\n' ' ')"
  selftest_fail
fi

cf266_seed "$cf266_tmp/repo-apply" no
out=$(cf266_run "$cf266_tmp/repo-apply" --apply --author-name fixture --author-email fixture@example.invalid 2>&1); rc=$?
cf266_bin=$(cf266_hookbin "$cf266_tmp/repo-apply")
if [ "$rc" -eq 0 ] && [ -n "$cf266_bin" ] && [ -x "$cf266_bin" ]; then
  say "  PASS  CF-266: --apply provisioned the venv and pinned its hook to an executable ($cf266_bin)"
elif [ "$rc" -ne 0 ] && [ ! -e "$cf266_tmp/repo-apply/.git/hooks/pre-commit" ] \
  && printf '%s\n' "$out" | grep -Eq '  FAIL  (venv|install|hook) — '; then
  say "  PASS  CF-266: --apply refused with a named row instead of writing a hook it cannot run (exit $rc)"
else
  say "  FAIL  CF-266: --apply reported exit $rc and left hook=${cf266_bin:-none} behind"; selftest_fail
fi

mkdir -p "$cf266_tmp/venv/bin"
cat > "$cf266_tmp/venv/bin/gitreins" <<STUB
#!/usr/bin/env bash
[ "\${1:-}" = --version ] && { echo "gitreins $cf266_pin"; exit 0; }
[ "\${1:-}" = guard ] && { : > "$cf266_tmp/guard-ran"; exit 0; }
exit 0
STUB
chmod +x "$cf266_tmp/venv/bin/gitreins"
out=$(cf266_run "$cf266_tmp/repo-apply" --apply --author-name fixture --author-email fixture@example.invalid 2>&1); rc=$?
cf266_git -C "$cf266_tmp/repo-apply" commit -q --allow-empty -m t; crc=$?
cf266_bin=$(cf266_hookbin "$cf266_tmp/repo-apply")
if [ "$rc" -eq 0 ] && [ "$crc" -eq 0 ] && [ -n "$cf266_bin" ] && [ -x "$cf266_bin" ] && [ -f "$cf266_tmp/guard-ran" ]; then
  say "  PASS  CF-266: the hook apply wrote executes on a real commit ($cf266_bin guard ran)"
else
  say "  FAIL  CF-266: hook did not run on commit (apply=$rc commit=$crc hook=${cf266_bin:-none} marker=$([ -f "$cf266_tmp/guard-ran" ] && echo yes || echo no))"
  selftest_fail
fi
rm -rf "$cf266_tmp"

# a namespace declaration is validated before any host is touched
out=$(/bin/bash "$HERE/scripts/bunker-provision.sh" --check --project demo --agent a --server s --namespaces 'bad slug!' 2>&1); rc=$?
if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -q "FAIL  namespaces — .* not a namespace slug"; then
  say "  PASS  a bad namespace slug is refused before the host is touched, exit $rc"
else
  say "  FAIL  a bad namespace slug was accepted (exit $rc)"; selftest_fail
fi

# several namespaces are probed separately, and the merge writes them as a list
tmpd=$(mktemp -d)
printf '{"node_id":"h1","project":"demo"}\n' > "$tmpd/node.json"
out=$(python3 "$HERE/scripts/node_identity.py" "$tmpd/node.json" 'duckbrain.namespaces[]=demo,coder' 2>&1); rc=$?
listed=$(python3 -c 'import json,sys;print(",".join(json.load(open(sys.argv[1]))["duckbrain"]["namespaces"]))' "$tmpd/node.json" 2>/dev/null)
out2=$(python3 "$HERE/scripts/node_identity.py" "$tmpd/node.json" 'duckbrain.namespaces[]=demo,coder' 2>&1); rc2=$?
if [ "$rc" -eq 0 ] && [ "$listed" = "demo,coder" ] && [ "$rc2" -eq 0 ] && printf '%s\n' "$out2" | grep -q "already carries every value"; then
  say "  PASS  node identity carries several namespaces as a list, idempotently ($listed)"
else
  say "  FAIL  multi-namespace identity merge ($listed, rc=$rc/$rc2)"; selftest_fail
fi
out=$(python3 "$HERE/scripts/node_identity.py" "$tmpd/node.json" 'duckbrain.namespaces[]=' 2>&1); rc=$?
if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -q "declared empty"; then
  say "  PASS  an empty namespace list is refused, exit $rc"
else
  say "  FAIL  an empty namespace list was accepted (exit $rc)"; selftest_fail
fi
rm -rf "$tmpd"

out=$(/bin/bash "$HERE/scripts/bunker-provision.sh" --destroy --project demo --agent a --server s 2>&1); rc=$?
if [ "$rc" -eq 2 ] && printf '%s\n' "$out" | grep -q 'refusing to destroy without --yes' \
   && printf '%s\n' "$out" | grep -q 'would remove agent a on s'; then
  say "  PASS  destroy without --yes is refused, exit $rc, naming the exact agent and server it would remove"
else
  say "  FAIL  destroy ran without confirmation, or did not name agent a on s (exit $rc)"; selftest_fail
fi
rm -rf "$tmpd"

# --- CF-214 (continued): the config is data, the command line wins over it, and the credentials
# move as FILES. The fixture is a bunker client whose `exec` really runs the staged command against
# a fixture HOME, so a staged file really lands and a staged install really executes — a stub that
# only echoed would let every hygiene row pass without measuring anything.
cf214=$(mktemp -d)
mkdir -p "$cf214/bin" "$cf214/fakeroot/tmp"
: > "$cf214/argv.log"; : > "$cf214/argv.log.modes"
cat > "$cf214/bin/bunker" <<'FBUNKER'
#!/usr/bin/env bash
# fixture bunker client — $BUNKER_FAKE_HOME plays the node. Every argv is appended to the log, so a
# secret that reached a command line is visible to the assertion that greps for it.
set -uo pipefail
printf '%s\n' "$*" >> "${BUNKER_FAKE_LOG:?BUNKER_FAKE_LOG unset}"
cmd="${1:-}"; [ $# -gt 0 ] && shift
case "$cmd" in
  list) printf '%s\n' "${BUNKER_FAKE_SERVER:-demo-server}" ;;
  # CF-507: a real client's `info` names the agent it looked up, and the --check row now MEASURES
  # that name. A fixture that answers rc 0 with no output models the hollow client this row
  # refuses, not a provisioned node.
  info) printf 'agent %s 6h\n' "${1:-}" ;;
  spawn) : > "${BUNKER_FAKE_LOG}.spawn" ;;
  cp)
    src="${1:-}"; dst="${2:-}"; dst="${dst#*:}"
    case "$dst" in /*) ;; *) dst="$BUNKER_FAKE_HOME/$dst" ;; esac
    mkdir -p "$(dirname "$dst")"
    printf '%s %s\n' "$(stat -c '%a' "$src")" "$(basename "$dst")" >> "${BUNKER_FAKE_LOG}.modes"
    cp "$src" "$dst" ;;
  exec)
    while [ $# -gt 0 ] && [ "$1" != "--" ]; do shift; done
    [ $# -gt 0 ] && shift
    case "${BUNKER_FAKE_FAIL:-}" in
      '') ;;
      *) case "$*" in *"$BUNKER_FAKE_FAIL"*) exit 1 ;; esac ;;
    esac
    case "$*" in
      *node-bus-worker.py*)
        if [ "${BUNKER_FAKE_CRIER_SIGNED:-0}" = 1 ]; then
          printf '%s\n' '  PASS  inbox — GET /agents/demo-node/inbox/stats -> 200 (signed read accepted; queue_depth 0, leased_count 0)'
        fi
        exit 0 ;;
    esac
    HOME="$BUNKER_FAKE_HOME" TMPDIR="$BUNKER_FAKE_HOME/tmp" "$@"; exit $? ;;
  destroy) exit 0 ;;
esac
exit 0
FBUNKER
chmod +x "$cf214/bin/bunker"
cf214_run() {  # cf214_run <provisioner args...>; CF214_EXTRA_PATH prefixes the fixture PATH
  local cf214_provisioner="${CF214_PROVISIONER_OVERRIDE:-$HERE/scripts/bunker-provision.sh}"
  env -i PATH="${CF214_EXTRA_PATH:-}$cf214/cbin:$cf214/bin:/usr/bin:/bin" HOME="$cf214/fakeroot" TMPDIR="$cf214/fakeroot/tmp" \
    BUNKER_FAKE_LOG="$cf214/argv.log" BUNKER_FAKE_HOME="$cf214/fakeroot" \
    BUNKER_FAKE_FAIL="${BUNKER_FAKE_FAIL:-}" BUNKER_FAKE_CRIER_SIGNED="${BUNKER_FAKE_CRIER_SIGNED:-0}" \
    FIXTURE_CODE="${CF214_FIXTURE_CODE:-}" \
    HERE="${CF214_SCRIPT_ROOT:-$HERE/scripts}" \
    /bin/bash "$cf214_provisioner" "$@"
}

# (a) --check is READ-ONLY. The probe has to travel as a file (bunker's exec does not forward
# stdin), so the run must remove it again: before CF-214 every check left cf-probe.sh in the
# node's home for good, which made "read-only" a claim about intent rather than a measurement.
out=$(cf214_run --check --project demo --agent demo-node --server demo-server 2>&1); rc=$?
cf214_left=$(find "$cf214/fakeroot" -type f | wc -l)
if printf '%s\n' "$out" | grep -q 'PASS  agent — demo-node exists' \
   && grep -q 'cf-probe' "$cf214/argv.log" && [ "$cf214_left" -eq 0 ] && [ "$rc" -ne 0 ]; then
  say "  PASS  CF-214: --check probed the node, left no file behind, and an unmeasured node is a FAIL (exit $rc)"
else
  say "  FAIL  CF-214: --check left $cf214_left file(s) on the node or never probed (exit $rc)"
  selftest_fail
fi

# (b) --apply reuses an existing agent, and the credential leg is files-only: one mode-600 bundle
# in, installed at 600, deleted on both sides, and the value never on stdout or on any argv.
cf214_tok="SYNTHETIC-CF214-CREDENTIAL-NOT-A-SECRET"
printf '%s\n' "$cf214_tok" > "$cf214/gh.token"; chmod 600 "$cf214/gh.token"
out=$(cf214_run --apply --project demo --repo https://example.invalid/x.git --agent demo-node \
      --server demo-server --harness none --github-token-file "$cf214/gh.token" 2>&1); rc=$?
cf214_inst="$cf214/fakeroot/.node/auth/github.token"
cf214_mode=$(stat -c %a "$cf214_inst" 2>/dev/null || echo absent)
cf214_val=$(cat "$cf214_inst" 2>/dev/null || true)
cf214_out_leak=$(printf '%s\n' "$out" | grep -c "$cf214_tok")
cf214_arg_leak=$(grep -c "$cf214_tok" "$cf214/argv.log")
# the bundle's own mode at the moment it was copied in — not the mode of some later artefact
cf214_bundle_mode=$(awk '$2 == "cf-auth.bundle" {print $1}' "$cf214/argv.log.modes" | tail -1)
cf214_bundle=$([ -e "$cf214/fakeroot/cf-auth.bundle" ] && echo left || echo gone)
cf214_tmpfiles=$(find "$cf214/fakeroot/tmp" -type f | wc -l)
cf214_cred=$(stat -c %a "$cf214/fakeroot/.git-credentials" 2>/dev/null || echo absent)
if [ "$cf214_mode" = 600 ] && [ "$cf214_val" = "$cf214_tok" ] && [ "$cf214_out_leak" -eq 0 ] \
   && [ "$cf214_arg_leak" -eq 0 ] && [ "$cf214_bundle_mode" = 600 ] && [ "$cf214_bundle" = gone ] \
   && [ "$cf214_tmpfiles" -eq 0 ] && [ "$cf214_cred" = 600 ] && [ ! -e "$cf214/argv.log.spawn" ] \
   && printf '%s\n' "$out" | grep -q 'PASS  agent — demo-node reused (no second agent)'; then
  say "  PASS  CF-214: one 600 bundle in, installed at 600, gone from both sides, no secret in stdout or argv, existing agent reused (no second agent)"
else
  say "  FAIL  CF-214 credential leg: mode=$cf214_mode value=$([ "$cf214_val" = "$cf214_tok" ] && echo match || echo mismatch) stdout-leak=$cf214_out_leak argv-leak=$cf214_arg_leak bundle-cp-mode=${cf214_bundle_mode:-none} bundle=$cf214_bundle local-tmp=$cf214_tmpfiles git-credentials=$cf214_cred spawn=$([ -e "$cf214/argv.log.spawn" ] && echo yes || echo no)"
  selftest_fail
fi

# (c) the credential rows are MEASURED, not asserted. Two reds, both of which passed silently
# before CF-214: a node reporting a non-600 mode, and a bundle the node could not delete.
# (c1) the fixture shims `stat` so the snippet's own mode line says 644; the row must follow it.
mkdir -p "$cf214/sbin"
cat > "$cf214/sbin/stat" <<'FSTAT'
#!/usr/bin/env bash
# fixture stat — every file under .node/auth reports mode 644
case "$*" in
  *".node/auth/"*) printf '644\n' ;;
  *) exec /usr/bin/stat "$@" ;;
esac
FSTAT
chmod +x "$cf214/sbin/stat"
CF214_EXTRA_PATH="$cf214/sbin:"
out=$(cf214_run --apply --project demo --repo https://example.invalid/x.git --agent demo-node \
      --server demo-server --harness none --github-token-file "$cf214/gh.token" 2>&1)
CF214_EXTRA_PATH=""
if printf '%s\n' "$out" | grep -q 'FAIL  auth — installed but not mode 600: github.token=644' \
   && ! printf '%s\n' "$out" | grep -q 'PASS  auth — installed under'; then
  say "  PASS  CF-214: the auth row follows the mode the node reported (644 -> FAIL), it does not assert 'mode 600'"
else
  say "  FAIL  CF-214: the auth row certified mode 600 while the node reported 644"
  selftest_fail
fi
# (c2) a bundle the node cannot remove is a credential leak: it must be a named row, not `|| true`
BUNKER_FAKE_FAIL=cf-auth.bundle
out=$(cf214_run --apply --project demo --repo https://example.invalid/x.git --agent demo-node \
      --server demo-server --harness none --github-token-file "$cf214/gh.token" 2>&1); rc=$?
unset BUNKER_FAKE_FAIL
if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -q 'FAIL  auth_bundle — could not delete' \
   && printf '%s\n' "$out" | grep -q 'FAIL  auth — the bundle install failed on the node'; then
  say "  PASS  CF-214: an install that fails and a bundle the node cannot delete are both named FAIL rows (exit $rc)"
else
  say "  FAIL  CF-214: a failed install or an undeletable bundle was not named (exit $rc)"
  selftest_fail
fi

# (d) the command line wins over the file for every key the requirement names: agent, server, repo,
# ref, harness, namespace, crier URL, duckbrain URL and the token-file paths.
cat > "$cf214/cli.conf" <<'CONF'
PROJECT=conf-project
AGENT=conf-agent
SERVER=conf-server
REPO=https://conf.invalid/r.git
REF=conf-ref
HARNESS=conf-harness
NAMESPACE=conf-ns
CRIER_URL=http://conf.invalid:1
DUCKBRAIN_URL=http://conf.invalid:3000
GITHUB_TOKEN_FILE=/dev/null
CONF
out=$(cf214_run --config "$cf214/cli.conf" --check --project cli-project --agent cli-agent \
      --server cli-server --repo https://cli.invalid/r.git --ref cli-ref --harness cli-harness \
      --namespace cli-ns --crier-url http://cli.invalid:2 --duckbrain-url http://cli.invalid:3001 \
      --github-token-file /nonexistent/cf214.token 2>&1)
cf214_win=yes
for cf214_need in 'project=cli-project agent=cli-agent server=cli-server' \
                   'repo=https://cli.invalid/r.git' 'ref=cli-ref' 'harness=cli-harness' \
                   'namespaces=cli-ns' 'crier=http://cli.invalid:2' \
                   'duckbrain=http://cli.invalid:3001' \
                   'not readable: GITHUB_TOKEN_FILE(/nonexistent/cf214.token)'; do
  printf '%s\n' "$out" | grep -qF -- "$cf214_need" || cf214_win="no:$cf214_need"
done
for cf214_lost in 'conf-agent' 'conf-server' 'conf.invalid'; do
  printf '%s\n' "$out" | grep -qF -- "$cf214_lost" && cf214_win="file-won:$cf214_lost"
done
# and a passing inputs row names the file it read, so "readable" is a measurement and a --flag that
# silently lost is visible as a path change rather than as nothing at all
cf214_conf_out=$(cf214_run --config "$cf214/cli.conf" --check --agent demo-node --server demo-server 2>&1)
printf '%s\n' "$cf214_conf_out" | grep -qF 'PASS  inputs — readable: GITHUB_TOKEN_FILE=/dev/null' \
  || cf214_win="no:inputs-row-names-the-file"
if [ "$cf214_win" = yes ]; then
  say "  PASS  CF-214: the command line won over the config for agent/server/repo/ref/harness/namespace/crier/duckbrain/token-file"
else
  say "  FAIL  CF-214: config precedence — $cf214_win"
  selftest_fail
fi

# (e) crier connect: CONNECTED is a claim about a 200, and 401/403/404/000 are named distinctly.
mkdir -p "$cf214/cbin"
cat > "$cf214/cbin/curl" <<'FCURL'
#!/usr/bin/env bash
# fixture curl — /health answers 200, every other route answers $FIXTURE_CODE
case "$*" in
  */health*) printf '200' ;;
  *) printf '%s' "${FIXTURE_CODE:-200}" ;;
esac
exit 0
FCURL
chmod +x "$cf214/cbin/curl"
printf '{"agent":"demo-node","project":"demo","url":"http://crier.invalid:8767"}\n' > "$cf214/fakeroot/.node/crier.json"
cf214_crier() {  # cf214_crier <inbox code>
  env -i PATH="$cf214/cbin:$cf214/bin:/usr/bin:/bin" HOME="$cf214/fakeroot" FIXTURE_CODE="$1" \
    BUNKER_FAKE_LOG="$cf214/argv.log" BUNKER_FAKE_HOME="$cf214/fakeroot" \
    /bin/bash "$HERE/scripts/bunker-crier-connect.sh" --check --agent demo-node \
    --server demo-server --url http://crier.invalid:8767 2>&1
}
cf214_codes=yes
for cf214_arm in '401|FAIL  inbox — .*-> 401 \(authentication or agent signature refused\)' \
                  '403|FAIL  inbox — .*-> 403 \(owner mismatch or guard refused\)' \
                  '404|FAIL  inbox — .*-> 404 \(ANSWERED-BUT-UNKNOWN: agent or route unknown on the bus\)' \
                  '000|FAIL  inbox — .*-> 000 \(no answer: refused, unresolvable or timed out'; do
  cf214_code="${cf214_arm%%|*}"; cf214_want="${cf214_arm#*|}"
  cf214_cout=$(cf214_crier "$cf214_code")
  printf '%s\n' "$cf214_cout" | grep -qE -- "  $cf214_want" || cf214_codes="no:$cf214_code"
  printf '%s\n' "$cf214_cout" | grep -q 'CRIER: CONNECTED' && cf214_codes="connected-on-$cf214_code"
done
cf214_cout=$(cf214_crier 200); cf214_rc=$?
printf '%s\n' "$cf214_cout" | grep -q 'CRIER: CONNECTED' || cf214_codes="no:200-connected"
printf '%s\n' "$cf214_cout" | grep -q 'CRIER: UNVERIFIED' && cf214_codes="unsigned-200-unverified"
[ "$cf214_rc" -eq 0 ] || cf214_codes="inbox-200-exit-$cf214_rc"
if [ "$cf214_codes" = yes ]; then
  say "  PASS  CF-214: crier connect names 401/403/404/000 distinctly and reports CONNECTED only when the inbox route returns 200"
else
  say "  FAIL  CF-214: crier code naming — $cf214_codes: $(printf '%s\n' "$cf214_cout" | grep -E 'FAIL|WARN|CRIER' | head -4 | tr '\n' ' ')"
  selftest_fail
fi
# (f) the provisioner must describe the measurement that made crier CONNECTED. With no node-side
# signed probe, the host's unsigned 200 is a WARN; a real signed_read row is quoted as such.
cf214_provisioner_out=$(cf214_run --check --project demo --agent demo-node --server demo-server \
  --crier-url http://crier.invalid:8767 2>&1)
cf214_provisioner_row=yes
printf '%s\n' "$cf214_provisioner_out" | grep -q 'WARN  crier — host inbox route answered 200, unsigned; signed read was not measured' \
  || cf214_provisioner_row="no:unsigned-200-warning"
printf '%s\n' "$cf214_provisioner_out" | grep -q 'signed read accepted' \
  && cf214_provisioner_row="claims-unmeasured-signed-read"
BUNKER_FAKE_CRIER_SIGNED=1
cf214_signed_out=$(cf214_run --check --project demo --agent demo-node --server demo-server \
  --crier-url http://crier.invalid:8767 2>&1)
unset BUNKER_FAKE_CRIER_SIGNED
printf '%s\n' "$cf214_signed_out" | grep -q 'PASS  crier — signed read accepted: PASS  signed_read — node-side signed inbox read accepted' \
  || cf214_provisioner_row="no:signed-row-quote"
cf214_mutated="$cf214/scripts/bunker-provision.sh"
mkdir -p "$cf214/scripts"
cp "$HERE/scripts/bunker-provision.sh" "$cf214_mutated"
cp "$HERE/scripts/bunker-crier-connect.sh" "$cf214/scripts/bunker-crier-connect.sh"
cp "$HERE/scripts/lib.sh" "$cf214/scripts/lib.sh"
python3 -B - "$cf214_mutated" <<'PY'
from pathlib import Path
import sys
path = Path(sys.argv[1])
text = path.read_text()
old = '''        local signed_row
        signed_row=$(printf '%s' "$crier_out" | grep -E '^  PASS  signed_read —' | head -1 | sed 's/^ *//')
        if [ -n "$signed_row" ]; then
          ok "crier" "signed read accepted: $signed_row"
        else
          warn "crier" "host inbox route answered 200, unsigned; signed read was not measured (node-side probe skipped)"
        fi ;;'''
new = '''        ok "crier" "signed read accepted: $(printf '%s' "$crier_out" | grep -E 'PASS  inbox' | head -1 | sed 's/^ *//')" ;;'''
if old not in text:
    raise SystemExit("CF-214 mutation target not found")
path.write_text(text.replace(old, new, 1))
PY
CF214_PROVISIONER_OVERRIDE="$cf214_mutated"
cf214_old_out=$(cf214_run --check --project demo --agent demo-node --server demo-server \
  --crier-url http://crier.invalid:8767 2>&1)
CF214_PROVISIONER_OVERRIDE=""
printf '%s\n' "$cf214_old_out" | grep -q 'signed read accepted' \
  && printf '%s\n' "$cf214_old_out" | grep -q 'PASS  inbox' \
  || cf214_provisioner_row="mutation-did-not-red"
if [ "$cf214_provisioner_row" = yes ]; then
  say "  PASS  CF-214: provisioner crier row distinguishes unsigned 200 from signed_read and the old PASS inbox certification reds"
else
  say "  FAIL  CF-214: provisioner crier evidence row — $cf214_provisioner_row"
  selftest_fail
fi
# CF-560: the UNVERIFIED exit-3 verdicts of bunker-crier-connect.sh were dead code — every
# non-200 inbox incremented FAILED, so the FAILED gate returned NOT CONNECTED before either
# arm could run (judge run 551a55c8, CF-264). The fix makes the signed-read arm reachable by
# deciding the inbox row's severity only after the signed read is measured: a signed read
# ACCEPTED beside a refused UNSIGNED host probe is a WARN (a hardened bus checks the signer
# before it looks the agent up, so the unsigned probe answers 401 while the node demonstrably
# reads its inbox), and the never-reachable unsigned-read arm is removed.
say "  .. CF-560: crier-connect UNVERIFIED arms are reachable and the CF-214 FAIL gate survives"
mkdir -p "$cf214/prefix-scripts"
cf560_prefix=""
if git -C "$HERE" show da309d1f:scripts/bunker-crier-connect.sh > "$cf214/prefix-scripts/bunker-crier-connect.sh" \
   && git -C "$HERE" show da309d1f:scripts/lib.sh > "$cf214/prefix-scripts/lib.sh"; then
  chmod +x "$cf214/prefix-scripts/bunker-crier-connect.sh"
  cf560_prefix="$cf214/prefix-scripts/bunker-crier-connect.sh"
fi
cf560_run() {  # cf560_run <script> <inbox code> <signed 0|1> [nobunker]
  local c5_path="$cf214/cbin:$cf214/bin:/usr/bin:/bin"
  [ "${4:-}" != nobunker ] || c5_path="$cf214/cbin:/usr/bin:/bin"
  env -i PATH="$c5_path" HOME="$cf214/fakeroot" FIXTURE_CODE="$2" \
    BUNKER_FAKE_LOG="$cf214/argv.log" BUNKER_FAKE_HOME="$cf214/fakeroot" \
    BUNKER_FAKE_CRIER_SIGNED="$3" \
    /bin/bash "$1" --check --agent demo-node --server demo-server \
    --url http://crier.invalid:8767 2>&1
}
cf560_state=unmeasured
if [ -n "$cf560_prefix" ]; then
  # RED control: the pre-fix script reproduces the measured CF-264 behavior — PASS signed_read
  # beside FAIL inbox, NOT CONNECTED, exit 1.
  cf560_red=$(cf560_run "$cf560_prefix" 401 1); cf560_red_rc=$?
  if printf '%s\n' "$cf560_red" | grep -Fq '  FAIL  inbox — http://crier.invalid:8767/agents/demo-node/inbox -> 401 (authentication or agent signature refused)' \
     && printf '%s\n' "$cf560_red" | grep -Fq '  PASS  signed_read — node-side signed inbox read accepted' \
     && printf '%s\n' "$cf560_red" | grep -Fq 'CRIER: NOT CONNECTED (1)' \
     && [ "$cf560_red_rc" -eq 1 ]; then
    cf560_state=red-ok
  else
    cf560_state="no:red-control(exit=$cf560_red_rc)"
  fi
else
  cf560_state="no:prefix-source(git show da309d1f:scripts/bunker-crier-connect.sh)"
fi
cf560_green=$(cf560_run "$HERE/scripts/bunker-crier-connect.sh" 401 1); cf560_green_rc=$?
if printf '%s\n' "$cf560_green" | grep -Fq '  WARN  inbox — http://crier.invalid:8767/agents/demo-node/inbox/stats -> 401' \
   && printf '%s\n' "$cf560_green" | grep -Fq '  PASS  signed_read — node-side signed inbox read accepted' \
   && printf '%s\n' "$cf560_green" | grep -Fq 'CRIER: UNVERIFIED — demo-node at http://crier.invalid:8767: signed read succeeded but the required inbox route was not 200' \
   && [ "$cf560_green_rc" -eq 3 ]; then
  :
else
  cf560_state="no:signed-arm-unverified(exit=$cf560_green_rc)"
fi
cf560_unsigned=$(cf560_run "$HERE/scripts/bunker-crier-connect.sh" 200 0 nobunker); cf560_unsigned_rc=$?
if printf '%s\n' "$cf560_unsigned" | grep -Fq 'CRIER: UNVERIFIED — demo-node at http://crier.invalid:8767: the inbox route returned 200, but this host could not read' \
   && printf '%s\n' "$cf560_unsigned" | grep -Fq '        bearer were not exercised. Install ' \
   && [ "$cf560_unsigned_rc" -eq 3 ]; then
  :
else
  cf560_state="no:unsigned-read-unverified(exit=$cf560_unsigned_rc)"
fi
cf560_gate=$(cf560_run "$HERE/scripts/bunker-crier-connect.sh" 401 0); cf560_gate_rc=$?
if printf '%s\n' "$cf560_gate" | grep -Fq '  FAIL  inbox — http://crier.invalid:8767/agents/demo-node/inbox/stats -> 401 (authentication or agent signature refused)' \
   && printf '%s\n' "$cf560_gate" | grep -Fq 'CRIER: NOT CONNECTED (1)' \
   && [ "$cf560_gate_rc" -eq 1 ]; then
  :
else
  cf560_state="no:cf214-gate(exit=$cf560_gate_rc)"
fi
BUNKER_FAKE_CRIER_SIGNED=1
CF214_FIXTURE_CODE=401
cf560_prov=$(cf214_run --check --project demo --agent demo-node --server demo-server \
  --crier-url http://crier.invalid:8767 2>&1)
unset BUNKER_FAKE_CRIER_SIGNED CF214_FIXTURE_CODE
printf '%s\n' "$cf560_prov" | grep -Fq 'WARN  crier — bunker-crier-connect.sh UNVERIFIED: WARN  inbox — http://crier.invalid:8767/agents/demo-node/inbox/stats -> 401' \
  || cf560_state="no:provisioner-unverified-row"
if [ "$cf560_state" = red-ok ]; then
  say "  PASS  CF-560: signed-read-accepted + route-not-200 reaches 'CRIER: UNVERIFIED — … signed read succeeded but the required inbox route was not 200' (exit 3), the unsigned-read case fires UNVERIFIED with remedies, the provisioner quotes the WARN row, the CF-214 FAIL gate survives, and the pre-fix da309d1f script still reproduces 'CRIER: NOT CONNECTED (1)' exit 1 (red control)"
else
  say "  FAIL  CF-560: crier-connect UNVERIFIED reachability — $cf560_state"
  selftest_fail
fi
# (g) the skill ships with the scripts it documents. A skill that names a script nobody ships — or a
# mode the script refuses — is drift the operator only discovers at the command line.
cf214_skill="$HERE/skills/code-factory-bunker/SKILL.md"
cf214_missing=""
for cf214_cmd in 'bunker-provision.sh' 'bunker-crier-connect.sh' '--check' '--apply' '--destroy' '--yes'; do
  grep -qF -- "$cf214_cmd" "$cf214_skill" 2>/dev/null || cf214_missing="$cf214_missing $cf214_cmd"
done
if [ -z "$cf214_missing" ]; then
  say "  PASS  CF-214: skills/code-factory-bunker/SKILL.md ships in the repo and names both scripts and check/apply/destroy(--yes)"
else
  say "  FAIL  CF-214: the repo skill does not name:$cf214_missing"; selftest_fail
fi
# The fleet copy lives outside this repo and does not exist on a clean box: absent is a NOTE, while a
# present copy that disagrees on the scripts is a FAIL (its owning lane reconciles it, not this test).
cf214_fleet="${CF214_FLEET_SKILL:-$HOME/.hermes/skills/coding-hermes/code-factory-bunker/SKILL.md}"
if [ -r "$cf214_fleet" ]; then
  cf214_split=""
  for cf214_cmd in 'bunker-provision.sh' 'bunker-crier-connect.sh'; do
    grep -qF -- "$cf214_cmd" "$cf214_fleet" || cf214_split="$cf214_split $cf214_cmd"
  done
  if [ -z "$cf214_split" ]; then
    say "  PASS  CF-214: the fleet skill copy names the same two scripts as the repo copy"
  else
    say "  FAIL  CF-214: the fleet skill copy does not name:$cf214_split"; selftest_fail
  fi
else
  say "  NOTE  CF-214: no fleet skill copy at $cf214_fleet — repo copy only (not a failure on a clean host)"
fi
rm -rf "$cf214"

# CF-212: the control host dispatches into local workdirs that nothing refreshes, so a
# lane can work a stale tree. The probe enumerates workdirs from the scheduler DB,
# measures the lag, and refuses beyond a bound. Fixture: a trunk-default remote, one
# clone 2 commits behind, one fresh, and every tolerated defect (detached HEAD, no
# remote, non-git dir, missing path, a plain file, a disabled project sharing a workdir).
say "41. repo freshness probe measures lag per workdir and refuses beyond the bound (CF-212)"
FRESH="$HERE/scripts/repo_freshness.py"
if python3 -B -c 'import ast,sys; ast.parse(open(sys.argv[1],encoding="utf-8").read())' "$FRESH"; then
  say "  PASS  scripts/repo_freshness.py parses (python3 -B, stdlib only)"
else
  say "  FAIL  scripts/repo_freshness.py does not parse"; selftest_fail
fi
tmpd=$(mktemp -d)
# CF-501: `mktemp` honours TMPDIR, so when a lane isolates scratch inside its own
# worktree this fixture root sits inside this checkout and git ascends into it — the
# plain `notgit` directory was then measured as a fresh workdir of the enclosing repo
# instead of "not a git workdir", costing the 6th WARN row and the --strict count.
# Ceiling every git invocation (repo_freshness copies the environment) at the fixture's
# own root; the real repositories created below it still resolve. Restored afterwards.
_fresh_ceiling_saved=${GIT_CEILING_DIRECTORIES-}
export GIT_CEILING_DIRECTORIES="$tmpd"
git init -q -b trunk "$tmpd/seed"
git -C "$tmpd/seed" -c user.email=fixture@example.invalid -c user.name=fixture commit -qm one --allow-empty
git init -q --bare "$tmpd/origin.git"
git -C "$tmpd/origin.git" symbolic-ref HEAD refs/heads/trunk
git -C "$tmpd/seed" push -q "$tmpd/origin.git" trunk
git clone -q "$tmpd/origin.git" "$tmpd/stale"
git -C "$tmpd/seed" -c user.email=fixture@example.invalid -c user.name=fixture commit -qm two --allow-empty
git -C "$tmpd/seed" -c user.email=fixture@example.invalid -c user.name=fixture commit -qm three --allow-empty
git -C "$tmpd/seed" push -q "$tmpd/origin.git" trunk
git clone -q "$tmpd/origin.git" "$tmpd/fresh"
git clone -q "$tmpd/origin.git" "$tmpd/det"
git -C "$tmpd/det" checkout -q --detach HEAD
git init -q -b main "$tmpd/lonely"
git -C "$tmpd/lonely" -c user.email=fixture@example.invalid -c user.name=fixture commit -qm x --allow-empty
mkdir -p "$tmpd/notgit"
printf 'a workdir must be a directory\n' > "$tmpd/afile"
git init -q --bare "$tmpd/bare.git"
python3 -B - "$tmpd" <<'PY'
import os, sqlite3, sys
tmpd = sys.argv[1]
con = sqlite3.connect(os.path.join(tmpd, "sched.db"))
con.execute("create table projects (name text, workdir text, enabled integer)")
rows = [
    ("cf-stale", os.path.join(tmpd, "stale"), 1),
    ("cf-fresh", os.path.join(tmpd, "fresh"), 1),
    ("cf-fresh-qa", os.path.join(tmpd, "fresh"), 1),
    ("cf-det", os.path.join(tmpd, "det"), 1),
    ("cf-lonely", os.path.join(tmpd, "lonely"), 1),
    ("cf-notgit", os.path.join(tmpd, "notgit"), 1),
    ("cf-missing", os.path.join(tmpd, "absent"), 1),
    ("cf-file", os.path.join(tmpd, "afile"), 1),
    ("cf-bare", os.path.join(tmpd, "bare.git"), 1),
    ("cf-disabled", os.path.join(tmpd, "stale"), 0),
]
con.executemany("insert into projects values (?,?,?)", rows)
con.commit()
PY

out=$(python3 -B "$FRESH" --db "$tmpd/sched.db" --gate --jobs 2 2>&1); rc=$?
fail_rows=$(printf '%s\n' "$out" | grep -c '^  FAIL  ')
if [ "$rc" -eq 1 ] && [ "$fail_rows" = 1 ] \
  && [ "$(printf '%s\n' "$out" | grep -Fc '  FAIL  cf-stale — lag 2 > bound 0 (trunk vs origin/trunk)')" = 1 ]; then
  say "  PASS  workdir behind 2 commits -> one FAIL naming lag 2, --gate exit $rc"
else
  say "  FAIL  stale workdir was not refused with a lag row (exit $rc, $fail_rows FAIL rows)"; selftest_fail
fi
if printf '%s\n' "$out" | grep -Fq '  PASS  cf-fresh — lag 0, ahead 0, trunk vs origin/trunk'; then
  say "  PASS  a non-main default branch (trunk) is measured against origin/trunk"
else
  say "  FAIL  non-main default branch was not measured"; selftest_fail
fi
warn_n=$(printf '%s\n' "$out" | grep -c '^  WARN  ')
warn_missing=0
for want in cf-det cf-lonely cf-notgit cf-missing cf-file cf-bare; do
  printf '%s\n' "$out" | grep -Fq "  WARN  $want — " || warn_missing=$((warn_missing+1))
done
if [ "$warn_n" = 6 ] && [ "$warn_missing" = 0 ] \
  && printf '%s\n' "$out" | grep -Fq '  WARN  cf-bare — bare repository at'; then
  say "  PASS  detached HEAD, no remote, non-git, bare, missing and non-directory workdirs -> 6 named WARN rows, no crash"
else
  say "  FAIL  tolerated-defect rows were missing or duplicated ($warn_n WARN rows, $warn_missing unnamed)"; selftest_fail
fi
if printf '%s\n' "$out" | grep -Fq ', 9 enabled projects, 8 unique workdirs,' \
  && printf '%s\n' "$out" | grep -Fq '[2 lanes: cf-fresh, cf-fresh-qa]' \
  && ! printf '%s\n' "$out" | grep -Fq 'cf-disabled'; then
  say "  PASS  workdirs enumerated from the DB: 9 enabled projects, 8 unique workdirs, disabled project skipped"
else
  say "  FAIL  DB enumeration/dedupe/enabled filter is wrong"; selftest_fail
fi
out=$(python3 -B "$FRESH" --db "$tmpd/sched.db" --no-fetch --gate --bound 5 2>&1); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -Fq '  PASS  cf-stale — lag 2, ahead 0'; then
  say "  PASS  the same workdir clears --bound 5 (bound is policy, not a constant), exit $rc"
else
  say "  FAIL  --bound 5 still refused the workdir (exit $rc)"; selftest_fail
fi
out=$(python3 -B "$FRESH" --workdir "$tmpd/stale" --no-fetch --gate 2>&1); rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -Fq '  FAIL  stale — lag 2 > bound 0'; then
  say "  PASS  one workdir probes on its own (--workdir) and refuses, exit $rc"
else
  say "  FAIL  --workdir mode did not measure $tmpd/stale (exit $rc)"; selftest_fail
fi
# --no-fetch must not touch the remote: move it away and the lag must still be counted.
mv "$tmpd/origin.git" "$tmpd/origin.away"
out=$(python3 -B "$FRESH" --db "$tmpd/sched.db" --no-fetch --jobs 2 2>&1); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -Fq '  FAIL  cf-stale — lag 2 > bound 0' \
  && ! printf '%s\n' "$out" | grep -Fq 'fetch failed:'; then
  say "  PASS  --no-fetch measured lag 2 with the remote absent: no network call, exit $rc without --gate"
else
  say "  FAIL  --no-fetch reached for the absent remote (exit $rc)"; selftest_fail
fi
out=$(python3 -B "$FRESH" --workdir "$tmpd/stale" --jobs 1 2>&1); rc=$?
if printf '%s\n' "$out" | grep -Fq 'fetch failed:'; then
  say "  PASS  with the remote absent a fetch names the failure instead of inventing freshness"
else
  say "  FAIL  a failed fetch did not surface a named reason (exit $rc)"; selftest_fail
fi
mv "$tmpd/origin.away" "$tmpd/origin.git"
out=$(python3 -B "$FRESH" --db "$tmpd/sched.db" --no-fetch --gate --strict --jobs 2 2>&1); rc=$?
fail_rows=$(printf '%s\n' "$out" | grep -c '^  FAIL  ')
if [ "$rc" -eq 1 ] && [ "$fail_rows" = 7 ]; then
  say "  PASS  --strict escalates the 6 unmeasurable rows: $fail_rows FAIL, exit $rc"
else
  say "  FAIL  --strict did not refuse the unmeasurable workdirs ($fail_rows FAIL, exit $rc)"; selftest_fail
fi
if [ "$(python3 -B - "$tmpd" "$FRESH" <<'PY'
import json, subprocess, sys
tmpd, script = sys.argv[1], sys.argv[2]
def run():
    proc = subprocess.run([sys.executable, "-B", script, "--db", tmpd + "/sched.db",
                           "--no-fetch", "--json"], capture_output=True, text=True, check=False)
    data = json.loads(proc.stdout)
    return [(w["name"], w["status"], w["lag"], w["fetch_ts"]) for w in data["workdirs"]], data
first, payload = run()
second, _ = run()
print("ok" if first == second and len(first) == 8 and payload["failed"] == 1 else "diff")
PY
)" = ok ]; then
  say "  PASS  --json is parseable, lists 8 workdirs, and two runs agree (idempotent)"
else
  say "  FAIL  --json output is unparseable, incomplete or not idempotent"; selftest_fail
fi
out=$(python3 -B "$FRESH" --db "$tmpd/absent.db" 2>&1); rc=$?
if [ "$rc" -eq 2 ] && printf '%s\n' "$out" | grep -Fq '  FAIL  scheduler-db — scheduler database not found'; then
  say "  PASS  an absent scheduler DB is a named FAIL, exit $rc"
else
  say "  FAIL  absent scheduler DB did not fail closed (exit $rc)"; selftest_fail
fi
# CF-297: the verdict is a claim, so an unproven measurement must never print PASS,
# and --gate must refuse it. Two shapes: a run that measured nothing at all, and a
# measurement whose comparison refs were never refreshed (fetch failed, lag 0).
out=$(python3 -B "$FRESH" --workdir "$tmpd/notgit" --no-fetch 2>&1); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -Fq 'FRESHNESS: UNVERIFIED (0 of 1 workdirs measured' \
  && ! printf '%s\n' "$out" | grep -Fq 'FRESHNESS: PASS'; then
  say "  PASS  CF-297: a run that measured nothing prints UNVERIFIED, never PASS (exit $rc)"
else
  say "  FAIL  CF-297: a zero-measurement run still claimed a verdict (exit $rc)"; selftest_fail
fi
out=$(python3 -B "$FRESH" --workdir "$tmpd/notgit" --no-fetch --gate 2>&1); rc=$?
if [ "$rc" -eq 1 ]; then
  say "  PASS  CF-297: the same zero-measurement run refuses --gate, exit $rc"
else
  say "  FAIL  CF-297: --gate exited $rc on a run that measured nothing"; selftest_fail
fi
git clone -q "$tmpd/origin.git" "$tmpd/unrefreshed" 2>/dev/null
git -C "$tmpd/unrefreshed" remote set-url origin "$tmpd/gone-remote.git"
out=$(python3 -B "$FRESH" --workdir "$tmpd/unrefreshed" --gate --jobs 1 2>&1); rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -Fq 'FRESHNESS: UNVERIFIED' \
  && ! printf '%s\n' "$out" | grep -Fq 'FRESHNESS: PASS'; then
  say "  PASS  CF-297: --gate refuses a fetch failure even at lag 0 (verdict not PASS, exit $rc)"
else
  say "  FAIL  CF-297: a fetch failure under --gate exited $rc"; selftest_fail
fi
out=$(python3 -B "$FRESH" --workdir "$tmpd/unrefreshed" --jobs 1 2>&1); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -Fq 'fetch failed:'; then
  say "  PASS  CF-297: without --gate it still names the fetch failure instead of inventing freshness (exit $rc)"
else
  say "  FAIL  CF-297: the unrefreshed measurement did not surface its reason (exit $rc)"; selftest_fail
fi
out=$(python3 -B "$FRESH" --workdir "$tmpd/notgit" --workdir "$tmpd/afile" --no-fetch 2>&1)
if printf '%s\n' "$out" | grep -Fq 'unmeasurable (2): '; then
  say "  PASS  CF-297: every unmeasurable workdir is listed with its skip reason"
else
  say "  FAIL  CF-297: the unmeasurable workdirs were not named"; selftest_fail
fi
rm -rf "$tmpd"
if [ -n "${_fresh_ceiling_saved}" ]; then
  export GIT_CEILING_DIRECTORIES="$_fresh_ceiling_saved"
else
  unset GIT_CEILING_DIRECTORIES
fi
unset _fresh_ceiling_saved
# BEGIN cf213-land-node-branch
say "42. a node branch lands on main with real gates, or refuses naming the reason (CF-213)"
# Nothing in this repo merged a result envelope's branch+commit, so a finished node task had no
# path into origin/main. The arm builds a real local origin and drives the real script: every
# refusal leg asserts the measured reason, and the success leg re-clones the remote to prove the
# push, not the merge, is what the PASS row reports.
bash -n "$HERE/scripts/land-node-branch.sh" \
  && say "  PASS  bash -n scripts/land-node-branch.sh" \
  || { say "  FAIL  land-node-branch syntax"; selftest_fail; }
tmpd=$(mktemp -d)
export GIT_AUTHOR_NAME=fixture GIT_AUTHOR_EMAIL=fixture@example.invalid
export GIT_COMMITTER_NAME=fixture GIT_COMMITTER_EMAIL=fixture@example.invalid
# CF-315: the lander now reads an expected run id from $CF_RUN_ID when --run-id is absent. A node
# harness exports it, so an inherited value would make every leg in this arm assert attribution it
# never asked for and fail for the wrong reason. Unset it so the arm measures what it declares; the
# legs that need one set it on the command line.
unset CF_RUN_ID
cf213() {  # cf213 <label> <expect-rc> <needle> [args...]
  local label="$1" want="$2" needle="$3"; shift 3
  out=$(/bin/bash "$HERE/scripts/land-node-branch.sh" "$@" 2>&1); rc=$?
  if [ "$rc" -eq "$want" ] && printf '%s\n' "$out" | grep -Fq -- "$needle"; then
    say "  PASS  $label -> exit $rc"
    printf '%s\n' "$out" | grep -F -- "$needle"
  else
    say "  FAIL  $label -> exit $rc, expected '$needle'"; selftest_fail
    printf '%s\n' "$out" | sed 's/^/    | /'
  fi
}
git init -q -b main "$tmpd/src"
printf 'base\n' > "$tmpd/src/README"
git -C "$tmpd/src" add README && git -C "$tmpd/src" commit -qm base
git clone -q --bare "$tmpd/src" "$tmpd/origin.git"
git clone -q "$tmpd/origin.git" "$tmpd/wd"
git -C "$tmpd/src" remote add origin "$tmpd/origin.git"
base=$(git -C "$tmpd/wd" rev-parse HEAD)
# the node's branch, pushed the way a node pushes it
git -C "$tmpd/wd" checkout -q -b node/crier/fixture
printf 'node work\n' > "$tmpd/wd/node.txt"
git -C "$tmpd/wd" add node.txt && git -C "$tmpd/wd" commit -qm "node: land this"
node1=$(git -C "$tmpd/wd" rev-parse HEAD)
git -C "$tmpd/wd" push -q origin node/crier/fixture:refs/heads/node/crier/fixture
git -C "$tmpd/wd" checkout -q -b elsewhere main
printf 'elsewhere\n' > "$tmpd/wd/elsewhere.txt"
git -C "$tmpd/wd" add elsewhere.txt && git -C "$tmpd/wd" commit -qm elsewhere
other=$(git -C "$tmpd/wd" rev-parse HEAD)
git -C "$tmpd/wd" checkout -q main

# a0. usage is not a landing
cf213 "usage" 2 "usage: $HERE/scripts/land-node-branch.sh --workdir DIR" --branch node/crier/fixture

# a. a dirty workdir is refused before anything is measured against the remote
printf 'scratch\n' > "$tmpd/wd/untracked.txt"
cf213 "dirty workdir" 1 "  FAIL  workdir_clean — 1 uncommitted path(s) in $tmpd/wd (first: ?? untracked.txt) — commit or stash them first" \
  --workdir "$tmpd/wd" --branch node/crier/fixture --commit "$node1"
rm -f "$tmpd/wd/untracked.txt"

# b. the envelope's commit must be on the envelope's branch
cf213 "commit off the branch" 1 "  FAIL  commit_on_branch — $other is not reachable from refs/remotes/origin/node/crier/fixture (tip ${node1:0:12})" \
  --workdir "$tmpd/wd" --branch node/crier/fixture --commit "$other"
# c. a commit this clone has never seen cannot be landed, and the row says so
cf213 "unfetched commit" 1 "  FAIL  commit — 0123456789abcdef0123456789abcdef01234567 is not a commit in $tmpd/wd" \
  --workdir "$tmpd/wd" --branch node/crier/fixture --commit 0123456789abcdef0123456789abcdef01234567

# d. --ff-only is the default: local main ahead of the remote is not fast-forwardable
printf 'local\n' > "$tmpd/wd/local.txt"
git -C "$tmpd/wd" add local.txt && git -C "$tmpd/wd" commit -qm local
local_sha=$(git -C "$tmpd/wd" rev-parse HEAD)
cf213 "ff-only refused" 1 "  FAIL  ff_only — main at ${local_sha:0:12} is not an ancestor of $node1 (1 local commit(s) on main are not in the branch) — not fast-forwardable" \
  --workdir "$tmpd/wd" --branch node/crier/fixture --commit "$node1"
git -C "$tmpd/wd" reset -q --hard "$base"

# e. a branch that has not seen a newer main is refused, and the remedy is named
printf 'sibling\n' > "$tmpd/src/sibling.txt"
git -C "$tmpd/src" add sibling.txt && git -C "$tmpd/src" commit -qm sibling
git -C "$tmpd/src" push -q origin main
sibling=$(git -C "$tmpd/src" rev-parse HEAD)
cf213 "stale branch" 1 "  FAIL  descendant — refs/remotes/origin/node/crier/fixture ${node1:0:12} is not a descendant of origin/main ${sibling:0:12} — 1 commit(s) on origin/main are not in the branch" \
  --workdir "$tmpd/wd" --branch node/crier/fixture --commit "$node1"

# the refusal's own remedy, run for real
git -C "$tmpd/wd" fetch -q origin
git -C "$tmpd/wd" checkout -q node/crier/fixture
git -C "$tmpd/wd" rebase -q origin/main
node2=$(git -C "$tmpd/wd" rev-parse HEAD)
git -C "$tmpd/wd" push -q --force-with-lease origin node/crier/fixture:refs/heads/node/crier/fixture
git -C "$tmpd/wd" checkout -q main

# f. a red gate lands nothing: neither ref moves
cf213 "red gate" 1 "  FAIL  gate — 'echo fixture gate refused; exit 7' exited 7 at ${node2:0:12} — fixture gate refused" \
  --workdir "$tmpd/wd" --branch node/crier/fixture --commit "$node2" --gate-cmd 'echo fixture gate refused; exit 7'
if [ "$(git -C "$tmpd/wd" rev-parse HEAD)" = "$base" ] \
  && [ "$(git -C "$tmpd/origin.git" rev-parse refs/heads/main)" = "$sibling" ]; then
  say "  PASS  red gate moved no ref — main ${base:0:12}, origin/main ${sibling:0:12}"
else
  say "  FAIL  red gate moved a ref"; selftest_fail
fi

# g. --dry-run predicts the exact commands and changes nothing
wt_before=$(git -C "$tmpd/wd" worktree list | wc -l)
cf213 "dry run" 0 "LAND: DRY-RUN — 0 commands run, nothing merged or pushed, no ref moved" \
  --workdir "$tmpd/wd" --branch node/crier/fixture --commit "$node2" --gate-cmd 'test -f node.txt' --dry-run
if printf '%s\n' "$out" | grep -Fq "  git -C $tmpd/wd merge --ff-only $node2" \
  && printf '%s\n' "$out" | grep -Fq "  git -C $tmpd/wd push origin $node2:refs/heads/main" \
  && [ "$(git -C "$tmpd/wd" rev-parse HEAD)" = "$base" ] \
  && [ "$(git -C "$tmpd/origin.git" rev-parse refs/heads/main)" = "$sibling" ] \
  && [ "$(git -C "$tmpd/wd" worktree list | wc -l)" = "$wt_before" ]; then
  say "  PASS  dry run named the merge and the push; no ref or worktree moved"
else
  say "  FAIL  dry run mutated the tree or did not name its commands"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

# h. the landing: the gate runs on the NODE's tree (node.txt exists on neither ref here)
cf213 "landing" 0 "  PASS  landed — $node2 is an ancestor of origin/main" \
  --workdir "$tmpd/wd" --branch node/crier/fixture --commit "$node2" \
  --gate-cmd 'test -f node.txt && grep -q "node work" node.txt'
if printf '%s\n' "$out" | grep -Fq "  PASS  gate — 'test -f node.txt" \
  && printf '%s\n' "$out" | grep -Fq "LANDED: node/crier/fixture @ $node2 in origin/main" \
  && printf '%s\n' "$out" | grep -Fq "  PASS  push — origin refs/heads/main accepted $node2 (this run's merge tip)"; then
  say "  PASS  the gate row and the LANDED line name the node commit, and the push row names the sha it pushed"
else
  say "  FAIL  the landing did not report its gate row or its LANDED line"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi
git clone -q "$tmpd/origin.git" "$tmpd/verify" 2>/dev/null
if git -C "$tmpd/verify" merge-base --is-ancestor "$node2" HEAD 2>/dev/null \
  && [ -f "$tmpd/verify/node.txt" ] && [ -f "$tmpd/verify/sibling.txt" ]; then
  say "  PASS  a fresh clone of the remote contains $node2 and the node's file"
else
  say "  FAIL  the remote does not contain the landed commit"; selftest_fail
fi

# i. the same command twice changes nothing — and the gate still runs on the already-landed
# path, because ancestry is not evidence that the node's own tree is green. i1 asserts a red
# gate is a refusal there (the pre-fix script printed LANDED (already) and exited 0 without ever
# running --gate-cmd); i2 asserts idempotence survives: exit 0, the gate row printed, no ref moved.
head_before=$(git -C "$tmpd/wd" rev-parse HEAD)
origin_before=$(git -C "$tmpd/origin.git" rev-parse refs/heads/main)
cf213 "already-landed red gate" 1 "  FAIL  gate — 'echo fixture gate refused; exit 99' exited 99 at ${node2:0:12}" \
  --workdir "$tmpd/wd" --branch node/crier/fixture --commit "$node2" --gate-cmd 'echo fixture gate refused; exit 99'
if ! printf '%s\n' "$out" | grep -Fq "LANDED (already)" \
  && [ "$(git -C "$tmpd/wd" rev-parse HEAD)" = "$head_before" ]; then
  say "  PASS  a red gate on an already-landed commit refused and moved no ref (main ${head_before:0:12})"
else
  say "  FAIL  a red gate on an already-landed commit printed LANDED or moved a ref"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi
cf213 "idempotent re-run" 0 "  PASS  gate — 'test -f node.txt' exited 0 at ${node2:0:12} (detached worktree)" \
  --workdir "$tmpd/wd" --branch node/crier/fixture --commit "$node2" --gate-cmd 'test -f node.txt'
if printf '%s\n' "$out" | grep -Fq "LANDED (already)" \
  && printf '%s\n' "$out" | grep -Fq "  PASS  gate —" \
  && [ "$(git -C "$tmpd/wd" rev-parse HEAD)" = "$head_before" ] \
  && [ "$(git -C "$tmpd/origin.git" rev-parse refs/heads/main)" = "$origin_before" ]; then
  say "  PASS  second run exited $rc, ran the gate, and moved no ref — main ${head_before:0:12}, origin/main ${origin_before:0:12}"
else
  say "  FAIL  second run changed the tree or did not run the gate"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

# j. a push the remote refuses must not print a success row: the merge is local, the landing not
git -C "$tmpd/wd" checkout -q node/crier/fixture
printf 'third\n' > "$tmpd/wd/third.txt"
git -C "$tmpd/wd" add third.txt && git -C "$tmpd/wd" commit -qm "node: third"
node3=$(git -C "$tmpd/wd" rev-parse HEAD)
git -C "$tmpd/wd" push -q origin node/crier/fixture:refs/heads/node/crier/fixture
git -C "$tmpd/wd" checkout -q main
printf '#!/bin/sh\necho "rejected by fixture hook" >&2\nexit 1\n' > "$tmpd/origin.git/hooks/pre-receive"
chmod +x "$tmpd/origin.git/hooks/pre-receive"
cf213 "refused push" 1 "  FAIL  push — git push origin ${node3}:refs/heads/main failed — remote: rejected by fixture hook" \
  --workdir "$tmpd/wd" --branch node/crier/fixture --commit "$node3"
if printf '%s\n' "$out" | grep -Fq "merged locally, NOT landed" \
  && ! printf '%s\n' "$out" | grep -q '^  PASS  landed' \
  && ! printf '%s\n' "$out" | grep -q '^LANDED'; then
  say "  PASS  refused push printed no landed row and no LANDED line"
else
  say "  FAIL  a failed push printed a success row"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi
rm -f "$tmpd/origin.git/hooks/pre-receive"

# k/l/m (CF-302). The push used to be `HEAD:refs/heads/<main>`, and under --no-ff HEAD is a merge
# commit whose first parent is the control clone's main — so any commit sitting on local main but
# not on origin/main rode into remote history. The guard is the only thing stopping that; these legs
# prove it refuses, that the refusal is a real refusal (nothing merged, nothing pushed, a fresh clone
# of the remote does not have the stray), and that a clean --no-ff lands by naming an explicit sha.
n_src="$tmpd/noff-src"; n_origin="$tmpd/noff-origin.git"; n_wd="$tmpd/noff-wd"
git init -q -b main "$n_src"
printf 'base\n' > "$n_src/README"
git -C "$n_src" add README && git -C "$n_src" commit -qm base
git clone -q --bare "$n_src" "$n_origin"
git clone -q "$n_origin" "$n_wd"
n_base=$(git -C "$n_wd" rev-parse HEAD)
git -C "$n_wd" checkout -q -b node/crier/noff
printf 'no-ff work\n' > "$n_wd/noff.txt"
git -C "$n_wd" add noff.txt && git -C "$n_wd" commit -qm "node: no-ff work"
n_node=$(git -C "$n_wd" rev-parse HEAD)
git -C "$n_wd" push -q origin node/crier/noff:refs/heads/node/crier/noff

# k. --no-ff with a commit that exists nowhere but local main refuses before it merges anything
git -C "$n_wd" checkout -q main
printf 'stray\n' > "$n_wd/stray.txt"
git -C "$n_wd" add stray.txt && git -C "$n_wd" commit -qm "control: stray"
stray=$(git -C "$n_wd" rev-parse HEAD)
cf213 "no-ff over a local-only main" 1 "  FAIL  no_ff_local — main at ${stray:0:12} is ahead of origin/main ${n_base:0:12} — 1 local commit(s) on main are not on origin/main (${stray:0:12}) and a --no-ff merge would publish them on its push; push or reset main, or land those commits first" \
  --workdir "$n_wd" --branch node/crier/noff --commit "$n_node" --no-ff
if [ "$(git -C "$n_origin" rev-parse refs/heads/main)" = "$n_base" ] \
  && [ "$(git -C "$n_wd" rev-parse HEAD)" = "$stray" ] \
  && [ ! -e "$n_wd/.git/MERGE_HEAD" ]; then
  say "  PASS  no_ff_local merged nothing and moved no ref — origin/main ${n_base:0:12}, local main ${stray:0:12}"
else
  say "  FAIL  no_ff_local merged or pushed before refusing"; selftest_fail
fi
git clone -q "$n_origin" "$tmpd/noff-stray-clone"
if git -C "$tmpd/noff-stray-clone" cat-file -e "$stray^{commit}" 2>/dev/null; then
  say "  FAIL  a fresh clone of the remote contains the stray commit ${stray:0:12}"; selftest_fail
else
  say "  PASS  a fresh clone of the remote does not contain the stray commit ${stray:0:12}"
fi

# l. the same landing with local main == origin/main: --no-ff lands, and every claim names the sha
# it pushed. The remedy the refusal names (reset main onto the remote) is run for real, as in leg e.
git -C "$n_wd" reset -q --hard origin/main
cf213 "dry run --no-ff" 0 "LAND: DRY-RUN — 0 commands run, nothing merged or pushed, no ref moved" \
  --workdir "$n_wd" --branch node/crier/noff --commit "$n_node" --no-ff --dry-run
if printf '%s\n' "$out" | grep -Fq "  merge_sha=\$(git -C $n_wd rev-parse --verify HEAD)" \
  && printf '%s\n' "$out" | grep -Fq "  git -C $n_wd push origin \$merge_sha:refs/heads/main" \
  && [ "$(git -C "$n_wd" rev-parse HEAD)" = "$n_base" ] \
  && [ "$(git -C "$n_origin" rev-parse refs/heads/main)" = "$n_base" ]; then
  say "  PASS  the --no-ff dry run named the capture and the explicit-sha push; no ref moved"
else
  say "  FAIL  the --no-ff dry run did not name the explicit-sha push or moved a ref"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi
cf213 "no-ff landing" 0 "  PASS  landed — $n_node is an ancestor of origin/main" \
  --workdir "$n_wd" --branch node/crier/noff --commit "$n_node" --no-ff
n_merge=$(git -C "$n_wd" rev-parse HEAD)
if printf '%s\n' "$out" | grep -Fq "  PASS  push — origin refs/heads/main accepted $n_merge (this run's merge tip)" \
  && printf '%s\n' "$out" | grep -Fq "LANDED: node/crier/noff @ $n_node in origin/main (pushed $n_merge, tip $n_merge)" \
  && [ "$(git -C "$n_wd" rev-parse HEAD^2)" = "$n_node" ] \
  && [ "$(git -C "$n_origin" rev-parse refs/heads/main)" = "$n_merge" ]; then
  say "  PASS  the push row and the LANDED line named ${n_merge:0:12}, and that is the remote's tip"
else
  say "  FAIL  the --no-ff landing did not name the sha it pushed, or pushed another object"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi
git clone -q "$n_origin" "$tmpd/noff-verify"
if git -C "$tmpd/noff-verify" cat-file -e "$n_merge^{commit}" 2>/dev/null \
  && git -C "$tmpd/noff-verify" merge-base --is-ancestor "$n_node" HEAD \
  && [ -f "$tmpd/noff-verify/noff.txt" ]; then
  say "  PASS  a fresh clone of the remote contains the merge commit ${n_merge:0:12} and the node's file"
else
  say "  FAIL  the remote does not contain the --no-ff merge commit"; selftest_fail
fi

# m. the negative direction: the stray commit is in no remote ref at all. Remove the guard and this
# arm goes red — with `HEAD:refs/heads/main` the stray was in origin's history at the landed tip.
n_all=$(git -C "$n_origin" rev-list --all)
# `case`, not `printf | grep -q`: under `set -o pipefail` an early-exiting grep can turn a match
# into a failed pipeline, which would make this arm report a false PASS.
stray_on_remote=0
case "$n_all" in *"$stray"*) stray_on_remote=1 ;; esac
if [ "$stray_on_remote" -eq 1 ]; then
  say "  FAIL  the stray commit ${stray:0:12} is in the remote's history — the guard did not hold"; selftest_fail
elif git -C "$tmpd/noff-verify" merge-base --is-ancestor "$stray" HEAD 2>/dev/null; then
  say "  FAIL  the stray commit ${stray:0:12} is an ancestor of the landed tip"; selftest_fail
else
  say "  PASS  no ref in the remote ($(printf '%s\n' "$n_all" | wc -l | tr -d ' ') commits reachable from --all) carries ${stray:0:12}"
fi

# n. CF-315 — the node -> git hop names its run (specs/TRACE.md:64; §6 statement 4 is the proof:
# `git log --grep` finds the trailer). scripts/node-commit.sh writes it at commit time and the
# lander refuses a commit whose trailer is absent or names a different run. A fresh fixture origin
# keeps the two refusal legs able to prove origin/main did not move: both run BEFORE the success
# leg, so "not advanced" is measured against the base, not against an already-landed tip.
bash -n "$HERE/scripts/node-commit.sh" \
  && say "  PASS  bash -n scripts/node-commit.sh" \
  || { say "  FAIL  node-commit syntax"; selftest_fail; }
c_src="$tmpd/run-src"; c_origin="$tmpd/run-origin.git"; c_wd="$tmpd/run-wd"
git init -q -b main "$c_src"
printf 'base\n' > "$c_src/README"
git -C "$c_src" add README && git -C "$c_src" commit -qm base
git clone -q --bare "$c_src" "$c_origin"
git clone -q "$c_origin" "$c_wd"
c_base=$(git -C "$c_wd" rev-parse HEAD)
git -C "$c_wd" checkout -q -b node/crier/run
printf 'traced work\n' > "$c_wd/traced.txt"
git -C "$c_wd" add traced.txt
c_out=$(CF_RUN_ID=run-fixture-1 /bin/bash "$HERE/scripts/node-commit.sh" --workdir "$c_wd" --message 'node: traced work' 2>&1); c_rc=$?
c_node=$(git -C "$c_wd" rev-parse HEAD)
c_trailer=$(git -C "$c_wd" log -1 --format=%B "$c_node" | grep -E '^Run-Id:' | tail -1)
c_grep=$(git -C "$c_wd" log --format=%H --grep 'Run-Id: run-fixture-1')
if [ "$c_rc" -eq 0 ] \
  && printf '%s\n' "$c_out" | grep -Fq "  PASS  run_trailer — Run-Id: run-fixture-1 written on $c_node" \
  && [ "$c_trailer" = "Run-Id: run-fixture-1" ] \
  && [ "$c_node" != "$c_base" ] \
  && [ "$c_grep" = "$c_node" ]; then
  say "  PASS  node-commit.sh wrote 'Run-Id: run-fixture-1' on ${c_node:0:12} and git log --grep returned exactly that sha"
else
  say "  FAIL  node-commit.sh did not produce a grep-findable Run-Id trailer (exit $c_rc, trailer '${c_trailer:-none}', grep '${c_grep:-none}')"; selftest_fail
  printf '%s\n' "$c_out" | sed 's/^/    | /'
fi

# n2. no run id at all is a refusal, never an untrailed commit — and the refusal must not move HEAD.
c_out=$(env -u CF_RUN_ID /bin/bash "$HERE/scripts/node-commit.sh" --workdir "$c_wd" --message 'node: no attribution' 2>&1); c_rc=$?
if [ "$c_rc" -ne 0 ] \
  && printf '%s\n' "$c_out" | grep -Fq "  FAIL  run_id — the run id is required" \
  && [ "$(git -C "$c_wd" rev-parse HEAD)" = "$c_node" ]; then
  say "  PASS  an absent run id was refused with the run_id row and HEAD stayed at ${c_node:0:12}"
else
  say "  FAIL  an absent run id did not refuse, or the refusal moved HEAD (exit $c_rc)"; selftest_fail
  printf '%s\n' "$c_out" | sed 's/^/    | /'
fi

# a second node branch whose commit carries NO trailer, for the absent case
git -C "$c_wd" checkout -q -b node/crier/untraced "$c_node"
printf 'untraced work\n' > "$c_wd/untraced.txt"
git -C "$c_wd" add untraced.txt
git -C "$c_wd" commit -qm "node: untraced work"
c_untraced=$(git -C "$c_wd" rev-parse HEAD)
git -C "$c_wd" checkout -q main
git -C "$c_wd" push -q origin node/crier/run:refs/heads/node/crier/run node/crier/untraced:refs/heads/node/crier/untraced

# n3. an asserted run id against a commit that carries none refuses, naming the remedy
cf213 "run trailer missing" 1 "  FAIL  run_trailer — ${c_untraced:0:12} carries no 'Run-Id:' trailer — this landing is attributed to Run-Id: run-fixture-1, so the commit must name it; commit on the node through scripts/node-commit.sh --run-id run-fixture-1" \
  --workdir "$c_wd" --branch node/crier/untraced --commit "$c_untraced" --run-id run-fixture-1

# n4. a trailer naming a DIFFERENT run refuses and prints both values
cf213 "run trailer mismatch" 1 "  FAIL  run_trailer — ${c_node:0:12} carries Run-Id: run-fixture-1, but this landing is attributed to Run-Id: other-run — expected and found must agree; commit on the node through scripts/node-commit.sh --run-id other-run" \
  --workdir "$c_wd" --branch node/crier/run --commit "$c_node" --run-id other-run
if [ "$(git -C "$c_origin" rev-parse refs/heads/main)" = "$c_base" ] \
  && [ "$(git -C "$c_wd" rev-parse HEAD)" = "$c_base" ]; then
  say "  PASS  both attribution refusals left origin/main and local main at ${c_base:0:12}"
else
  say "  FAIL  an attribution refusal merged or pushed: origin/main $(git -C "$c_origin" rev-parse --short refs/heads/main), local $(git -C "$c_wd" rev-parse --short HEAD)"; selftest_fail
fi

# n5. the same commit lands once the asserted id matches the trailer on it
cf213 "run attribution landing" 0 "  PASS  landed — $c_node is an ancestor of origin/main" \
  --workdir "$c_wd" --branch node/crier/run --commit "$c_node" --run-id run-fixture-1
if printf '%s\n' "$out" | grep -Fq "  PASS  run_trailer — ${c_node:0:12} carries Run-Id: run-fixture-1" \
  && [ "$(git -C "$c_origin" rev-parse refs/heads/main)" = "$c_node" ]; then
  say "  PASS  the attributed landing asserted the trailer and advanced origin/main to ${c_node:0:12}"
else
  say "  FAIL  the attributed landing did not assert the trailer, or did not advance origin/main"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

# n6. no run id supplied means "not asserted": a NOTE, and every leg that existed before this
# check behaves exactly as it did (this landing carries no trailer at all and still lands).
cf213 "no run id supplied" 0 "  ..    run_trailer not asserted — no run id supplied (the landed commit carries Run-Id: none)" \
  --workdir "$c_wd" --branch node/crier/untraced --commit "$c_untraced"
if [ "$(git -C "$c_origin" rev-parse refs/heads/main)" = "$c_untraced" ]; then
  say "  PASS  an unasserted landing still landed and reached origin/main at ${c_untraced:0:12}"
else
  say "  FAIL  an unasserted landing did not reach origin/main"; selftest_fail
fi

# n7. a body that already carries the SAME trailer is not given a second one
git -C "$c_wd" checkout -q -b trace-dup
printf 'dup work\n' > "$c_wd/dup.txt"
git -C "$c_wd" add dup.txt
printf 'node: dup work\n\nRun-Id: run-fixture-1\n' > "$tmpd/run-dup-msg.txt"
c_out=$(CF_RUN_ID=run-fixture-1 /bin/bash "$HERE/scripts/node-commit.sh" --workdir "$c_wd" --message-file "$tmpd/run-dup-msg.txt" 2>&1); c_rc=$?
c_dup=$(git -C "$c_wd" rev-parse HEAD)
c_dup_count=$(git -C "$c_wd" log -1 --format=%B "$c_dup" | grep -c '^Run-Id:' || true)
if [ "$c_rc" -eq 0 ] \
  && printf '%s\n' "$c_out" | grep -Fq "  ..    run_trailer the body already carries Run-Id: run-fixture-1 — not duplicated" \
  && [ "$c_dup_count" = "1" ]; then
  say "  PASS  an identical trailer in the body was not duplicated (1 'Run-Id:' line on ${c_dup:0:12})"
else
  say "  FAIL  an identical trailer was duplicated or the commit failed (exit $c_rc, count '$c_dup_count')"; selftest_fail
  printf '%s\n' "$c_out" | sed 's/^/    | /'
fi

unset GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL
unset -f cf213
rm -rf "$tmpd"
# END cf213-land-node-branch

# CF-390: only disposable registries; the mutation must really delete a live fixture.
cf390_out=$(cd "$HERE" && python3 -m unittest tests.test_worktree_census 2>&1); cf390_rc=$?
if [ "$cf390_rc" -eq 0 ]; then
  say "  PASS  CF-390/CF-523 worktree census/reaper — fixture suite; quiescence assertion required and echoed, scan-to-remove writer detected, dirty/live/unmerged/main preserved, live-guard deletion makes the same live-writer test FAIL"
else
  say "  FAIL  CF-390 worktree census/reaper — fixture suite exit $cf390_rc"
  printf '%s\n' "$cf390_out" | sed 's/^/    | /'
  selftest_fail
fi

# A node's environment is declared data — the applier must refuse what cannot be
# declared, diff what drifted, write nothing on --check, and be a no-op on the second run.
say "43. the node environment profile applies idempotently and refuses what cannot be declared"
bash -n "$HERE/scripts/bunker-provision.sh" && say "  PASS  bash -n scripts/bunker-provision.sh" || { say "  FAIL  provision syntax"; selftest_fail; }
python3 -c 'import sys; compile(open(sys.argv[1], encoding="utf-8").read(), sys.argv[1], "exec")' "$HERE/scripts/node_env.py" \
  && say "  PASS  scripts/node_env.py compiles" || { say "  FAIL  node_env.py does not compile"; selftest_fail; }

envtmp=$(mktemp -d)
mkdir -p "$envtmp/node"
printf 'cf-selftest-secret-0001\n' > "$envtmp/secret"; chmod 600 "$envtmp/secret"
printf 'ENV_CF_PROXY_API_KEY=@%s\nENV_MODEL_NAME=selftest-model\n' "$envtmp/secret" > "$envtmp/node.env"
envrun() { env -i HOME="$envtmp/node" PATH="$PATH" python3 "$HERE/scripts/node_env.py" "$@"; }

out=$(envrun --env-file "$envtmp/absent.env" --check 2>&1); rc=$?
if [ "$rc" -eq 2 ] && printf '%s\n' "$out" | grep -q 'FAIL  env — cannot read the profile'; then
  say "  PASS  absent profile -> named FAIL, exit $rc"
else
  say "  FAIL  absent profile was not refused by name (exit $rc): $(printf '%s' "$out" | tail -1)"; selftest_fail
fi

printf 'ENV_CF_PROXY_API_KEY=cf-selftest-inline-0001\n' > "$envtmp/inline.env"
out=$(envrun --env-file "$envtmp/inline.env" --check 2>&1); rc=$?
if [ "$rc" -eq 2 ] && printf '%s\n' "$out" | grep -q 'looks secret and carries a literal value' \
  && printf '%s\n' "$out" | grep -q 'ENV_CF_PROXY_API_KEY' \
  && ! printf '%s\n' "$out" | grep -q 'cf-selftest-inline-0001'; then
  say "  PASS  a secret declared inline is refused by name, and the value is never echoed, exit $rc"
else
  say "  FAIL  an inline secret was accepted or echoed (exit $rc): $(printf '%s' "$out" | tail -1)"; selftest_fail
fi

mkdir -p "$envtmp/node/.hermes"
cat > "$envtmp/node/.hermes/config.yaml" <<'YAML'
gateway: inline-value
YAML
out=$(envrun --config-set gateway.port=10800 --check 2>&1); rc=$?
if [ "$rc" -eq 2 ] && printf '%s\n' "$out" | grep -q 'FAIL  config — gateway: at line 1 carries an inline value' \
  && ! printf '%s\n' "$out" | grep -q 'Traceback'; then
  say "  PASS  an inline config section is refused by named row and line, exit $rc"
else
  say "  FAIL  an inline config section escaped its named refusal (exit $rc): $(printf '%s' "$out" | tail -1)"; selftest_fail
fi

cat > "$envtmp/node/.hermes/config.yaml" <<'YAML'
gateway:
  port: 9000
gateway:
  bind: 127.0.0.1
YAML
out=$(envrun --config-set gateway.port=10800 --check 2>&1); rc=$?
if [ "$rc" -eq 2 ] && printf '%s\n' "$out" | grep -q 'FAIL  config — gateway: appears twice (lines 1 and 3)' \
  && ! printf '%s\n' "$out" | grep -q 'Traceback'; then
  say "  PASS  a duplicated config section is refused by named row and lines, exit $rc"
else
  say "  FAIL  a duplicated config section escaped its named refusal (exit $rc): $(printf '%s' "$out" | tail -1)"; selftest_fail
fi
rm -rf "$envtmp/node/.hermes"

out=$(envrun --config-set logging.level=debug --check 2>&1); rc=$?
if [ "$rc" -eq 2 ] && printf '%s\n' "$out" | grep -q "unknown config path 'logging.level'" \
  && printf '%s\n' "$out" | grep -q 'model.provider'; then
  say "  PASS  an unknown CONFIG_SET path is refused and the allowed set is named, exit $rc"
else
  say "  FAIL  an unknown config path was invented or accepted (exit $rc): $(printf '%s' "$out" | tail -1)"; selftest_fail
fi

# --check: drift measured, nothing written, and the secret only ever appears as ***
out=$(envrun --env-file "$envtmp/node.env" --config-set model.provider=cf-proxy --config-set gateway.port=10800 --check 2>&1); rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -q 'DIFF  env:CF_PROXY_API_KEY' \
  && printf '%s\n' "$out" | grep -q 'DIFF  config:gateway.port' \
  && printf '%s\n' "$out" | grep -q 'ENV: DRIFT' \
  && ! printf '%s\n' "$out" | grep -q 'cf-selftest-secret-0001' \
  && [ ! -e "$envtmp/node/.hermes/.env" ] && [ ! -e "$envtmp/node/.hermes/config.yaml" ] && [ ! -d "$envtmp/node/.hermes" ]; then
  say "  PASS  --check prints the diff (secret masked as ***), exits 1, and writes nothing"
else
  say "  FAIL  --check was not read-only or not diagnostic (exit $rc): $(printf '%s' "$out" | tail -1)"; selftest_fail
fi

# a pre-existing config the profile only partly owns: the unrelated keys must survive
mkdir -p "$envtmp/node/.hermes"
printf '# operator notes\nLEFTOVER_VAR=carry-forward\n' > "$envtmp/node/.hermes/.env"
cat > "$envtmp/node/.hermes/config.yaml" <<'YAML'
agent:
  max_iterations: 40
custom_providers:
- name: cf-proxy
  base_url: http://proxy.invalid:4000/v1
model:
  provider: openrouter
  name: old-model
YAML
out=$(envrun --env-file "$envtmp/node.env" --config-set model.provider=cf-proxy --config-set gateway.port=10800 --config-set gateway.bind=0.0.0.0 --apply 2>&1); rc=$?
first=$(sha256sum "$envtmp/node/.hermes/.env" "$envtmp/node/.hermes/config.yaml" 2>/dev/null | awk '{print $1}' | tr '\n' ' ')
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q 'ENV: APPLIED' \
  && grep -q '^CF_PROXY_API_KEY=cf-selftest-secret-0001$' "$envtmp/node/.hermes/.env" \
  && grep -q '^# operator notes$' "$envtmp/node/.hermes/.env" \
  && grep -q '^LEFTOVER_VAR=carry-forward$' "$envtmp/node/.hermes/.env" \
  && grep -q '^  base_url: http://proxy.invalid:4000/v1$' "$envtmp/node/.hermes/config.yaml" \
  && grep -q '^  name: old-model$' "$envtmp/node/.hermes/config.yaml" \
  && grep -q '^  provider: cf-proxy$' "$envtmp/node/.hermes/config.yaml" \
  && [ "$(stat -c %a "$envtmp/node/.hermes/.env")" = 600 ] \
  && [ "$(stat -c %a "$envtmp/node/.hermes/config.yaml")" = 600 ]; then
  say "  PASS  --apply writes both files at mode 600 and keeps every line it does not own"
else
  say "  FAIL  --apply rewrote or lost state it does not own (exit $rc)"; selftest_fail
fi

# the second run must change nothing, exit 0, and still report the unmanaged var as a WARN
out=$(envrun --env-file "$envtmp/node.env" --config-set model.provider=cf-proxy --config-set gateway.port=10800 --config-set gateway.bind=0.0.0.0 --apply 2>&1); rc=$?
second=$(sha256sum "$envtmp/node/.hermes/.env" "$envtmp/node/.hermes/config.yaml" 2>/dev/null | awk '{print $1}' | tr '\n' ' ')
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q 'ENV: PASS — already matches (no change)' \
  && [ "$first" = "$second" ] && [ -n "$first" ] \
  && printf '%s\n' "$out" | grep -q 'WARN  unmanaged:LEFTOVER_VAR'; then
  say "  PASS  a second --apply changes nothing (sha256 unchanged), exits 0, and names the unmanaged var"
else
  say "  FAIL  the second --apply was not a no-op or dropped the unmanaged report (exit $rc)"; selftest_fail
fi

out=$(envrun --env-file "$envtmp/node.env" --config-set model.provider=cf-proxy --config-set gateway.port=10800 --config-set gateway.bind=0.0.0.0 --check 2>&1); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q 'ENV: PASS — declared environment matches'; then
  say "  PASS  --check is green after --apply, and unmanaged vars alone are not drift (exit $rc)"
else
  say "  FAIL  --check after --apply was not green (exit $rc): $(printf '%s' "$out" | tail -1)"; selftest_fail
fi

# the provisioner must reach the same refusal locally, before it touches a host
mkdir -p "$envtmp/bin"
cat > "$envtmp/bin/bunker" <<'STUB'
#!/usr/bin/env bash
case "$1" in
  list) echo "bunker-selftest-01" ;;
  info) echo "agent selftest 6h" ;;
  exec) exit 0 ;;
  *) exit 1 ;;
esac
STUB
chmod +x "$envtmp/bin/bunker"
cat > "$envtmp/provision.conf" <<CONF
PROJECT=demo
AGENT=selftest
SERVER=bunker-selftest-01
REPO=git@example.invalid:org/repo.git
CRIER_URL=http://crier.invalid:8767
NODE_ENV_FILE=$envtmp/inline.env
CONF
out=$(env PATH="$envtmp/bin:$PATH" /bin/bash "$HERE/scripts/bunker-provision.sh" --config "$envtmp/provision.conf" --check 2>&1)
if printf '%s\n' "$out" | grep -q 'FAIL  env_profile — ' \
  && printf '%s\n' "$out" | grep -q 'looks secret and carries a literal value'; then
  say "  PASS  NODE_ENV_FILE with an inline secret -> named env_profile FAIL from --check"
else
  say "  FAIL  the provisioner did not refuse an inline secret in NODE_ENV_FILE"; selftest_fail
fi
rm -rf "$envtmp"

say "44. the node bus worker names the refusal it cannot proceed past (CF-215)"
python3 -c 'import sys; compile(open(sys.argv[1], encoding="utf-8").read(), sys.argv[1], "exec")' "$HERE/scripts/node-bus-worker.py" \
  && say "  PASS  scripts/node-bus-worker.py compiles" || { say "  FAIL  node-bus-worker.py does not compile"; selftest_fail; }

# CF-229 AC4: the RECEIVING side of the §5 contract. The installers are held to it by the
# conformance battery; the bus worker is held to it here — the directive's set reaches the harness
# child, and the run records WHICH values it passed (name -> {set,len}) without recording them.
# The two refusal arms are the failure path, so this arm can go red. Part of section 44 rather than
# a new section: the drift probe compares the plan's section count against this file's.
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_section5_receipt.py" >/dev/null 2>&1; then
  say "  PASS  §5 set accepted from the directive, receipt records name/set/len only, ambient CF_* scrubbed"
else
  say "  FAIL  the §5 contract on the receiving side (tests/test_section5_receipt.py)"; selftest_fail
fi

buswtmp=$(mktemp -d)
worker="$HERE/scripts/node-bus-worker.py"
# one throwaway PKCS#8 ed25519 key, generated here and nowhere committed: the worker never
# invents key material, so a leg that needs a key has to supply one.
busk() {
  python3 - "$1" <<'PROBE'
import base64, os, sys
seed = os.urandom(32)
der = bytes.fromhex("302e020100300506032b657004220420") + seed
body = base64.b64encode(der).decode()
open(sys.argv[1], "w").write("-----BEGIN PRIVATE KEY-----\n" + body + "\n-----END PRIVATE KEY-----\n")
PROBE
  chmod 600 "$1"
}
busfix() {  # busfix <home> <node-project> <bus-project> <url> [key|nokey]
  rm -rf "$1"; mkdir -p "$1/.node/auth"
  printf '{"node_id":"fixture","project":"%s","repo":{"path":"%s/repo"},"harness":{"name":"fixture"}}\n' "$2" "$1" > "$1/.node/node.json"
  printf '{"agent":"fixture-node","project":"%s","url":"%s"}\n' "$3" "$4" > "$1/.node/crier.json"
  chmod 600 "$1/.node/node.json" "$1/.node/crier.json"
  printf 'fixture-token\n' > "$1/.node/auth/crier.token"; chmod 600 "$1/.node/auth/crier.token"
  mkdir -p "$1/repo"
  [ "${5:-nokey}" = key ] && busk "$1/.node/agent.key"
}
busrun() { env -i HOME="$1" PATH="$PATH" python3 "$worker" "${@:2}" 2>&1; }

# (1) the two identity files disagree about the project
busfix "$buswtmp/a" demo-a demo-b http://127.0.0.1:1
out=$(busrun "$buswtmp/a" --once); rc=$?
if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -q '^  FAIL  project — ' \
  && ! printf '%s\n' "$out" | grep -q '^  PASS  bus_health'; then
  say "  PASS  project mismatch -> named FAIL, exit $rc, no bus contact"
else
  say "  FAIL  project mismatch was not refused before the network (exit $rc)"; selftest_fail
fi

# (2) an unreadable identity file
busfix "$buswtmp/b" demo demo http://127.0.0.1:1 key
printf 'not json at all\n' > "$buswtmp/b/.node/node.json"
out=$(busrun "$buswtmp/b" --check); rc=$?
if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -q '^  FAIL  identity — .*not readable JSON'; then
  say "  PASS  unreadable identity -> named FAIL, exit $rc"
else
  say "  FAIL  an unreadable identity was not refused by name (exit $rc)"; selftest_fail
fi

# (3) no key material on the node — the failure the bus makes unavoidable
busfix "$buswtmp/c" demo demo http://127.0.0.1:1 nokey
out=$(busrun "$buswtmp/c" --once); rc=$?
if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -q '^  FAIL  signing_key — .*agent.key absent' \
  && ! printf '%s\n' "$out" | grep -q '^  PASS  bus_health' \
  && ! printf '%s\n' "$out" | grep -q 'BEGIN PRIVATE KEY'; then
  say "  PASS  absent key -> named FAIL naming the file, exit $rc, nothing invented, no bus contact"
else
  say "  FAIL  an absent key was not refused before the network (exit $rc)"; selftest_fail
fi

# (4) a bus that does not answer from this node
busfix "$buswtmp/d" demo demo http://127.0.0.1:1 key
out=$(busrun "$buswtmp/d" --once --timeout 2); rc=$?
if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -q '^  FAIL  bus_health — .*-> 000' \
  && ! printf '%s\n' "$out" | grep -q '^  PASS  inbox'; then
  say "  PASS  unreachable bus -> named FAIL with 000, exit $rc, no inbox read attempted"
else
  say "  FAIL  an unreachable bus was not refused by name (exit $rc)"; selftest_fail
fi
rm -rf "$buswtmp"
# ch:trace row=CF-006 spec=specs/HARNESS.md#the-contract-every-adapter test=tests/selftest.sh::harness-conformance-battery doc=docs/HARNESS-CONFORMANCE.md prompt=none:fixture evidence=tests/harness-conformance.sh witness=none:local-fixture verdict=none:self-referential-hash commit=none:self-referential-hash memory=none:unresolved-namespace
say "45. the harness conformance battery can go red (fixture mode)"
# CF-231: the hermetic I3 writer and the battery's unsupported runtime rows are falsifiable.
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_harness_memory.py"; then
  say "  PASS  shared memory fixture and missing/wrong namespace refusals (CF-231)"
else
  say "  FAIL  shared memory fixture or namespace refusal (CF-231)"; selftest_fail
fi
# ch:trace row=CF-329 spec=specs/HARNESS-MEMORY.md#32-codex--stamped-through-a-free-form-field test=tests/test_harness_memory_codex_retention.py doc=docs/handbook/appendices/units/16-scripts-harness-install-codex-sh.md evidence=tests/test_harness_memory_codex_retention.py::test_rollout_and_index_survive_while_turn_credentials_are_removed witness=none:local-fixture verdict=none:foreman-will-run-gitreins commit=none:worker-commit memory=none:foreman-close
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_harness_memory_codex_retention.py"; then
  say "  PASS  Codex evidence retention fixture preserves rollout/index and removes credentials (CF-329)"
else
  say "  FAIL  Codex evidence retention fixture (CF-329)"; selftest_fail
fi
# ch:trace row=CF-446 spec=specs/HARNESS-MEMORY.md#32-codex--stamped-through-a-free-form-field test=tests/test_codex_turn_cache_retention.py doc=docs/handbook/chapters/M5-harness.md evidence=tests/test_codex_turn_cache_retention.py::test_expired_removed_fresh_kept_and_foreign_untouched witness=none:local-fixture verdict=none:foreman-will-run-gitreins commit=none:worker-commit memory=none:foreman-close
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_codex_turn_cache_retention.py"; then
  say "  PASS  Codex turn cache retention window prunes expired turns and keeps live/foreign ones (CF-446)"
else
  say "  FAIL  Codex turn cache retention fixture (CF-446)"; selftest_fail
fi
# The battery is a checker; a checker that cannot print FAIL is decoration (AGENTS.md rule 2).
# Every leg below runs it against a fixture adapter dir and a fixture HOME: no credential, no
# network, no install. A green matrix is only worth the fixtures that can turn it red.
tmpd=$(mktemp -d)
mkdir -p "$tmpd/adapters" "$tmpd/empty" "$tmpd/fakeroot" "$tmpd/bin"
# The fixture harness binary exists so the smoke leg gets past "binary absent" and reaches the
# credential probe — that is the row under test in the first arm.
cat > "$tmpd/bin/claude" <<'STUB'
#!/usr/bin/env bash
printf '9.9.9-fixture\n'
STUB
chmod +x "$tmpd/bin/claude"
# A fixture adapter that measures something, so the same battery can also go GREEN.
cat > "$tmpd/adapters/install-claude-code.sh" <<'FIX'
#!/usr/bin/env bash
case "${1:---check}" in
  --check)
    printf 'harness: claude-code (fixture)\n'
    printf '  PASS  binary — %s/bin/claude\n' "$FIXTURE_BIN"
    printf '  PASS  version — 9.9.9-fixture\n'
    printf '\nCLAUDE-CODE: PASS\n' ;;
  *) printf '  FAIL  apply — fixture adapter has no ladder\n'; exit 1 ;;
esac
FIX
runb() {  # runb <adapter-dir> <only> [extra args...]
  local dir="$1" only="$2"; shift 2
  env -i PATH="$tmpd/bin:/usr/bin:/bin" HOME="$tmpd/fakeroot" FIXTURE_BIN="$tmpd" \
    /bin/bash "$HERE/tests/harness-conformance.sh" --only "$only" --adapter-dir "$dir" "$@" 2>&1
}
out=$(runb "$tmpd/adapters" claude-code --write-doc --doc "$tmpd/doc.md")
# (a) a credential that is absent is a SKIP naming it, never a PASS, and the fixture can go green.
if printf '%s\n' "$out" | grep -q '^  PASS  claude-code:check — adapter exit 0 — version — 9.9.9-fixture$' \
  && printf '%s\n' "$out" | grep -qE '^  SKIP  claude-code:smoke — ANTHROPIC_API_KEY or ~/\.claude/\.credentials\.json$' \
  && ! printf '%s\n' "$out" | grep -q 'claude-code:smoke — .*PASS'; then
  say "  PASS  absent credential -> SKIP naming it, while the same adapter's check leg goes green"
else
  say "  FAIL  an absent credential did not produce a named SKIP (or the fixture could not go green): $(printf '%s\n' "$out" | grep 'claude-code:' | tr '\n' ' ')"
  selftest_fail
fi
# --write-doc must carry the matrix and the SKIP, not a claim of support.
if [ -f "$tmpd/doc.md" ] && grep -q '^| harness | check | apply | smoke |$' "$tmpd/doc.md" \
  && grep -qF 'ANTHROPIC_API_KEY or ~/.claude/.credentials.json' "$tmpd/doc.md"; then
  say "  PASS  --write-doc wrote a matrix carrying the measured SKIP"
else
  say "  FAIL  --write-doc did not write a matrix carrying the SKIP"; selftest_fail
fi
# (b) a harness with no adapter is a FAIL, not a silent skip.
out=$(runb "$tmpd/adapters" deepseek); rc=$?
if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -q '^  FAIL  deepseek:check — no adapter at ' \
  && ! printf '%s\n' "$out" | grep -q '^  SKIP  deepseek:check'; then
  say "  PASS  missing adapter -> FAIL 'no adapter at', exit $rc"
else
  say "  FAIL  a missing adapter was not a named FAIL (exit $rc)"; selftest_fail
fi
# (c) an adapter that prints PASS with an empty value is caught, not quoted.
cat > "$tmpd/empty/install-hermes.sh" <<'FIX'
#!/usr/bin/env bash
printf 'harness: hermes (fixture)\n'
printf '  PASS  version — \n'
printf '\nHERMES: PASS\n'
exit 0
FIX
out=$(runb "$tmpd/empty" hermes); rc=$?
if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -q '^  FAIL  hermes:check — adapter printed PASS with no measured value: version (empty)$'; then
  say "  PASS  empty adapter value -> FAIL from the empty-value guard, exit $rc"
else
  say "  FAIL  a PASS with an empty value survived (exit $rc): $(printf '%s\n' "$out" | grep 'hermes:' | tr '\n' ' ')"; selftest_fail
fi

# (d) CF-225: a binary the adapter measured OUTSIDE PATH is still smokeable. The claude-code
# adapter installs under $HOME/.local/harness/npm/bin, which is not on PATH, so a smoke leg that
# re-resolves with `command -v` alone refused to test a harness our own installer installed and
# blamed PATH instead. The stub below sits off PATH and records its own argv[0], and a synthetic
# credential (never a real one) lets the turn run, so the row proves the resolved path was the
# binary that EXECUTED -- not merely a string that was printed.
mkdir -p "$tmpd/offpath-bin" "$tmpd/offpath" "$tmpd/nobin" "$tmpd/prefix/tests"
cat > "$tmpd/offpath-bin/claude" <<'STUB'
#!/usr/bin/env bash
printf 'stub-binary: %s\n' "$0"
printf '%s\n' "$*" > smoke.txt
STUB
chmod +x "$tmpd/offpath-bin/claude"
cat > "$tmpd/offpath/install-claude-code.sh" <<'FIX'
#!/usr/bin/env bash
. "${FIXTURE_LIB:?}"
case "${1:---check}" in
  --check)
    say "harness: claude-code (fixture, binary off PATH)"
    ok binary "$FIXTURE_BIN/offpath-bin/claude (installed by this adapter)"
    ok version "9.9.9-fixture"
    say ""
    say "CLAUDE-CODE: PASS" ;;
  *) bad apply "fixture adapter has no ladder"; exit 1 ;;
esac
FIX
# (e) an adapter that names no binary, with the binary genuinely absent: still a SKIP naming the
# absence -- the resolution above must not turn "nothing to measure" into a green row.
cat > "$tmpd/nobin/install-codex.sh" <<'FIX'
#!/usr/bin/env bash
. "${FIXTURE_LIB:?}"
case "${1:---check}" in
  --check)
    say "harness: codex (fixture, names no binary)"
    ok version "9.9.9-fixture"
    say ""
    say "CODEX: PASS" ;;
  *) bad apply "fixture adapter has no ladder"; exit 1 ;;
esac
FIX
synthetic_key="synthetic-$(printf '%s' fixture-key)"
runb_nopath() {  # runb_nopath <adapter-dir> <only> [script] -- PATH holds no harness binary
  local dir="$1" only="$2" script="${3:-$HERE/tests/harness-conformance.sh}"
  env -i PATH="/usr/bin:/bin" HOME="$tmpd/fakeroot" FIXTURE_BIN="$tmpd" FIXTURE_LIB="$HERE/scripts/lib.sh" \
    ANTHROPIC_API_KEY="$synthetic_key" \
    /bin/bash "$script" --only "$only" --adapter-dir "$dir" 2>&1
}
out=$(runb_nopath "$tmpd/offpath" claude-code)
smoke_row=$(printf '%s\n' "$out" | grep '^  PASS  claude-code:smoke' | head -1)
if [ -n "$smoke_row" ] \
  && printf '%s' "$smoke_row" | grep -qF "binary $tmpd/offpath-bin/claude" \
  && grep -rqF 'stub-binary: ' "$tmpd/fakeroot/.harness-conformance" 2>/dev/null \
  && ! printf '%s\n' "$out" | grep -q 'claude-code:smoke .*absent'; then
  say "  PASS  a binary measured off PATH is resolved from the adapter's own row and that path runs the turn"
else
  say "  FAIL  an off-PATH measured binary did not smoke (or the row does not quote the path): $(printf '%s\n' "$out" | grep 'claude-code:smoke' | tr '\n' ' ')"
  selftest_fail
fi
out=$(runb_nopath "$tmpd/nobin" codex)
if printf '%s\n' "$out" | grep -qF '  SKIP  codex:smoke' \
  && printf '%s\n' "$out" | grep -qF 'binary `codex` absent' \
  && printf '%s\n' "$out" | grep -qF 'no `codex` is on PATH' \
  && ! printf '%s\n' "$out" | grep -q '^  PASS  codex:smoke'; then
  say "  PASS  no binary row and no binary anywhere -> SKIP naming the absence"
else
  say "  FAIL  an absent binary was not a named SKIP: $(printf '%s\n' "$out" | grep 'codex:smoke' | tr '\n' ' ')"
  selftest_fail
fi
# (f) the arm above can fail. The frozen body below is the leg_smoke that shipped before CF-225
# (git show 2f4df2f:tests/harness-conformance.sh): it resolves the smoke binary with `command -v`
# alone. Its em dashes and ellipses are rendered as -- and ... so this diff stays ASCII; nothing
# else differs. The shipped script is copied with only that one function replaced, so the
# comparison isolates the resolution rule -- and on the same fixture it prints the wrong verdict,
# which is what makes the green above evidence.
ln -sfn "$HERE/scripts" "$tmpd/prefix/scripts"
ln -sfn "$HERE/specs" "$tmpd/prefix/specs"
cat > "$tmpd/prefix-leg-smoke.sh" <<'PREFIX'
leg_smoke() {  # <id> <binary> <generation> <measured>
  local id="$1" bin="$2" gen="$3" measured="$4" dir cred rc token out sum want prompt attempt
  local path
  path="$(command -v "$bin" 2>/dev/null || true)"
  if [ -z "$path" ]; then
    emit "$id" smoke SKIP "binary \`$bin\` absent from PATH"
    return 0
  fi
  if [ "$gen" != "0" ]; then
    local ver major
    ver="$(ver_of "$bin")"; major="${ver%%.*}"
    if [ "${major:-}" != "$gen" ]; then
      emit "$id" smoke SKIP "no $bin $gen.x binary on PATH (measured $ver is v${major:-unknown}); a v1 binary cannot smoke a v2 harness"
      return 0
    fi
  fi
  if [ "$measured" != "1" ]; then
    emit "$id" smoke SKIP "$bin is present but this repo has measured no non-interactive surface for it (specs/HARNESS.md): refusing to invent a turn"
    return 0
  fi
  cred=""; cred_rc=0
  case "$id" in
    hermes) cred="$(cred_hermes)" || cred_rc=$? ;;
    claude-code) cred="$(cred_claude)" || cred_rc=$? ;;
    codex) cred="$(cred_codex)" || cred_rc=$? ;;
    opencode|opencode-v2) cred="$(cred_opencode)" || cred_rc=$? ;;
    deepseek) cred="$(cred_deepseek)" || cred_rc=$? ;;
    pi-agent) cred="$(cred_pi)" || cred_rc=$? ;;
  esac
  if [ "$cred_rc" -ne 0 ]; then
    emit "$id" smoke SKIP "$cred"
    return 0
  fi

  dir="$WORK/smoke/$id"
  rm -rf "$dir"; mkdir -p "$dir"
  token="CF-CONF-${id//[^a-zA-Z0-9]/}-$(od -An -N3 -tx1 /dev/urandom | tr -d ' \n')"
  prompt="Create a file named smoke.txt in the current working directory whose entire contents are exactly: $token. Do not do anything else."
  attempt=1
  while : ; do
    out="$(smoke_turn "$id" "$dir" "$prompt" 2>&1)"; rc=$?
    printf '%s\n' "$out" > "$WORK/$id.smoke-$attempt.log"
    [ -f "$dir/smoke.txt" ] && break
    [ "$rc" -eq 0 ] && break
    [ "$attempt" -ge 2 ] && break
    [ "$rc" -eq 124 ] && break   # a hang is not transient; a second window proves nothing
    note_row "$id: smoke attempt $attempt exited $rc with no artifact -- retried once"
    attempt=$((attempt+1)); sleep 2
  done
  if [ "$rc" -ne 0 ] && [ ! -f "$dir/smoke.txt" ]; then
    emit "$id" smoke FAIL "turn exited $rc and wrote no smoke.txt after $attempt attempt(s) -- $(printf '%s\n' "$out" | grep -v '^[[:space:]]*$' | tail -1)"
    return 0
  fi
  if [ ! -f "$dir/smoke.txt" ]; then
    emit "$id" smoke FAIL "turn exited $rc but left no smoke.txt in $dir"
    return 0
  fi
  if ! grep -qF -- "$token" "$dir/smoke.txt"; then
    emit "$id" smoke FAIL "smoke.txt does not contain the token it was asked for ($(wc -c < "$dir/smoke.txt") B, sha256 $(sha256sum "$dir/smoke.txt" | cut -c1-12)..., exit $rc)"
    return 0
  fi
  sum="$(sha256sum "$dir/smoke.txt" | cut -c1-12)"
  want="$(printf '%s' "$token" | sha256sum | cut -c1-12)"
  emit "$id" smoke PASS "smoke.txt contains $token ($(wc -c < "$dir/smoke.txt") B, sha256 $sum..., exit $rc; token sha256 $want...)"
  return 0
}
PREFIX
awk -v body="$tmpd/prefix-leg-smoke.sh" '
  /^leg_smoke\(\) \{/ { while ((getline line < body) > 0) print line; close(body); skip=1; next }
  skip && /^\}$/ { skip=0; next }
  !skip { print }
' "$HERE/tests/harness-conformance.sh" > "$tmpd/prefix/tests/harness-conformance.sh"
prefix_defs=$(grep -c '^leg_smoke() {' "$tmpd/prefix/tests/harness-conformance.sh" 2>/dev/null || true)
if bash -n "$tmpd/prefix/tests/harness-conformance.sh" 2>/dev/null && [ "$prefix_defs" = 1 ] \
  && ! grep -qF "the path its --check measured" "$tmpd/prefix/tests/harness-conformance.sh"; then
  out=$(runb_nopath "$tmpd/offpath" claude-code "$tmpd/prefix/tests/harness-conformance.sh")
  if printf '%s\n' "$out" | grep -qF '  SKIP  claude-code:smoke' \
    && printf '%s\n' "$out" | grep -qF 'binary `claude` absent from PATH' \
    && ! printf '%s\n' "$out" | grep -q '^  PASS  claude-code:smoke'; then
    say "  PASS  the pre-CF-225 PATH-only leg prints SKIP 'absent from PATH' on the same fixture -> the new arm can fail"
  else
    say "  FAIL  the pre-CF-225 leg did not print the wrong verdict: $(printf '%s\n' "$out" | grep 'claude-code:smoke' | tr '\n' ' ')"
    selftest_fail
  fi
else
  say "  FAIL  could not splice the pre-CF-225 leg_smoke into a scratch copy (defs=$prefix_defs)"; selftest_fail
fi

# (g) CF-227: the codex smoke turn must pin its provider AND its model on argv. `codex exec`
# with neither inherits `model_provider`/`model` from the ambient ~/.codex/config.toml, and this
# host's file pins claude-code-router at a port nothing listens on -- so the `codex:smoke` cell
# measured that router, not codex. The stub below records its own argv and never writes the
# artifact: no network, no credential value and no model token is involved (the auth.json is
# synthetic and only satisfies cred_codex's shape probe). The control case is the same battery
# with the pre-CF-227 codex arm spliced back in, which must record an argv WITHOUT the pin --
# that is what keeps the arm above falsifiable.
mkdir -p "$tmpd/codexpin/bin" "$tmpd/codexpin/adapters" "$tmpd/codexpin/home/.codex" "$tmpd/nopin/tests"
printf '{"auth_mode":"fixture","tokens":{"synthetic":true}}\n' > "$tmpd/codexpin/home/.codex/auth.json"
cat > "$tmpd/codexpin/bin/codex" <<'STUB'
#!/usr/bin/env bash
# A codex that records the argv it was handed and exits as told. It never writes an artifact,
# because the point of the arm is that the artifact -- not the exit code -- is the evidence.
case "${1:-}" in
  --version) printf 'codex-cli 9.9.9-fixture\n'; exit 0 ;;
esac
printf '%s\n' "$*" >> "${FAKE_CODEX_ARGV:?}"
[ "${FAKE_CODEX_EXIT:-1}" = 0 ] && exit 0
exit "${FAKE_CODEX_EXIT:-1}"
STUB
chmod +x "$tmpd/codexpin/bin/codex"
cat > "$tmpd/codexpin/adapters/install-codex.sh" <<'FIX'
#!/usr/bin/env bash
. "${FIXTURE_LIB:?}"
case "${1:---check}" in
  --check)
    say "harness: codex (fixture, names no binary)"
    ok version "9.9.9-fixture"
    say ""
    say "CODEX: PASS" ;;
  *) bad apply "fixture adapter has no ladder"; exit 1 ;;
esac
FIX
runb_codex() {  # runb_codex <script> <argv-file> <stub exit code>
  env -i PATH="$tmpd/codexpin/bin:/usr/bin:/bin" HOME="$tmpd/codexpin/home" \
    FIXTURE_LIB="$HERE/scripts/lib.sh" HC_CODEX_MODEL=fixture-codex-model \
    FAKE_CODEX_ARGV="$2" FAKE_CODEX_EXIT="$3" \
    /bin/bash "$1" --only codex --adapter-dir "$tmpd/codexpin/adapters" 2>&1
}
out=$(runb_codex "$HERE/tests/harness-conformance.sh" "$tmpd/codexpin/pinned.argv" 1)
smoke_row=$(printf '%s\n' "$out" | grep '^  FAIL  codex:smoke' | head -1)
if grep -qF -- '-c model_provider="openai"' "$tmpd/codexpin/pinned.argv" 2>/dev/null \
  && grep -qF -- '-m fixture-codex-model' "$tmpd/codexpin/pinned.argv" \
  && grep -qE 'Create a file named smoke.txt .*CF-CONF-codex-' "$tmpd/codexpin/pinned.argv" \
  && [ -n "$smoke_row" ] \
  && printf '%s' "$smoke_row" | grep -qF 'provider openai' \
  && printf '%s' "$smoke_row" | grep -qF 'base_url codex built-in OpenAI endpoint' \
  && ! printf '%s\n' "$out" | grep -q '^  PASS  codex:smoke'; then
  say "  PASS  codex smoke argv carries -c model_provider=\"openai\" -m fixture-codex-model and the needle; the FAIL names the provider and its base_url"
else
  say "  FAIL  the codex smoke turn did not pin its binding: $(printf '%s\n' "$out" | grep 'codex:smoke' | tr '\n' ' ')"
  selftest_fail
fi
# exit 0 is not evidence: the same stub exiting 0 must still FAIL, by that exact name.
out=$(runb_codex "$HERE/tests/harness-conformance.sh" "$tmpd/codexpin/zero.argv" 0)
if printf '%s\n' "$out" | grep -qxF '  FAIL  codex:smoke — exited 0 without writing smoke.txt' \
  && ! printf '%s\n' "$out" | grep -q '^  PASS  codex:smoke'; then
  say "  PASS  codex exiting 0 with no artifact -> FAIL 'exited 0 without writing smoke.txt'"
else
  say "  FAIL  exit 0 without an artifact was not refused by that name: $(printf '%s\n' "$out" | grep 'codex:smoke' | tr '\n' ' ')"
  selftest_fail
fi
# the control: the same battery with the pre-CF-227 codex arm (git show 2f4df2f:tests/harness-conformance.sh)
ln -sfn "$HERE/scripts" "$tmpd/nopin/scripts"
ln -sfn "$HERE/specs" "$tmpd/nopin/specs"
printf '%s\n' '    codex)      ( cd "$dir" && timeout "$TIMEOUT" codex exec --skip-git-repo-check -s workspace-write "$prompt" </dev/null ) ;;' > "$tmpd/nopin-arm.txt"
# Replace the whole codex smoke arm -- both of its lines -- and leave the `codex) cred_...`
# arm of the credential probe alone: the anchor is `codex)      ( cd`, which only smoke_turn has.
awk -v arm="$tmpd/nopin-arm.txt" '
  skip { if ($0 ~ /;;[[:space:]]*$/) skip=0; next }
  /^    codex\)      \( cd / { while ((getline l < arm) > 0) print l; close(arm); skip=1; next }
  { print }
' "$HERE/tests/harness-conformance.sh" > "$tmpd/nopin/tests/harness-conformance.sh"
if bash -n "$tmpd/nopin/tests/harness-conformance.sh" 2>/dev/null \
  && grep -qF 'codex exec --skip-git-repo-check -s workspace-write "$prompt"' "$tmpd/nopin/tests/harness-conformance.sh" \
  && ! grep -qF 'model_provider=\"$CODEX_PROVIDER\"' "$tmpd/nopin/tests/harness-conformance.sh"; then
  out=$(runb_codex "$tmpd/nopin/tests/harness-conformance.sh" "$tmpd/codexpin/nopin.argv" 1)
  if [ -s "$tmpd/codexpin/nopin.argv" ] \
    && ! grep -qF 'model_provider' "$tmpd/codexpin/nopin.argv" \
    && ! grep -qF -- '-m fixture-codex-model' "$tmpd/codexpin/nopin.argv"; then
    say "  PASS  the pin-removed control records an argv with no model_provider -> the arm above can fail"
  else
    say "  FAIL  the pin-removed control still recorded a pinned argv: $(tr '\n' ' ' < "$tmpd/codexpin/nopin.argv" 2>/dev/null)"
    selftest_fail
  fi
else
  say "  FAIL  could not splice the pre-CF-227 codex arm into a scratch copy"; selftest_fail
fi

# One provisioning config per project, derived from the registry. Hand-written
# configs drift (a typo in a repo URL, one agent name on two projects, a
# namespace the registry no longer agrees with), so the configs are generated
# from the sqlite `projects` table instead. Every leg below can red on its own:
# the phantom repo, the duplicate agent, the ambiguous group, the idempotent
# re-run, the mutated file and the --check row that has to name the drifted key.
say "46. one provisioning config per project is generated from the registry, or refused"
GEN="$HERE/scripts/bunker_config_gen.py"
if python3 -B -c 'import ast,sys; ast.parse(open(sys.argv[1],encoding="utf-8").read())' "$GEN"; then
  say "  PASS  scripts/bunker_config_gen.py parses (python3 -B, stdlib only)"
else
  say "  FAIL  scripts/bunker_config_gen.py does not parse"; selftest_fail
fi

tmpd=$(mktemp -d)
mkdir -p "$tmpd/repo" "$tmpd/demoB" "$tmpd/demoC" "$tmpd/demoD" "$tmpd/demoE"
python3 -B - "$tmpd" <<'PY'
import os, sqlite3, sys
tmpd = sys.argv[1]
schema = (
    "create table projects (name text primary key, repo_url text not null, "
    "workdir text not null, enabled integer not null default 1, "
    "namespace_id text, parent text not null default '')"
)
repo = "local:" + os.path.join(tmpd, "repo")
fixtures = {
    # a healthy family: a primary and two satellites sharing one clone
    "ok.db": [
        ("demo", repo, os.path.join(tmpd, "repo"), 1, "demo", ""),
        ("demo-qa", repo, os.path.join(tmpd, "repo"), 1, "demo", "demo"),
        ("demo-docs", repo, os.path.join(tmpd, "repo"), 0, "demo", "demo"),
    ],
    # one lane whose repo_url names a path that does not exist
    "phantom.db": [
        ("demo", repo, os.path.join(tmpd, "repo"), 1, "demo", ""),
        ("ghost", "local:" + os.path.join(tmpd, "gone"), tmpd, 1, "ghost", ""),
    ],
    # two projects whose names normalize to the same agent id
    "dup.db": [
        ("demo--alpha", "local:" + os.path.join(tmpd, "demoB"), tmpd, 1, "a", ""),
        ("demo-alpha", "local:" + os.path.join(tmpd, "demoC"), tmpd, 1, "b", ""),
    ],
    # two lanes in one clone with no name that is a prefix of the other
    "amb.db": [
        ("beta-one", "local:" + os.path.join(tmpd, "demoD"), tmpd, 1, "beta", ""),
        ("gamma-two", "local:" + os.path.join(tmpd, "demoD"), tmpd, 1, "gamma", ""),
    ],
    # CF-327 AC2: the full family disagrees on namespace_id, but a scoped
    # satellite agrees with itself. Before the fix `--project demo-qa` wrote
    # NAMESPACE=other while the full project wrote the project name demo.
    "scope.db": [
        ("demo", repo, os.path.join(tmpd, "repo"), 1, "demo", ""),
        ("demo-qa", repo, os.path.join(tmpd, "repo"), 1, "other", "demo"),
        ("demo-docs", repo, os.path.join(tmpd, "repo"), 0, "demo", "demo"),
        ("other", "local:" + os.path.join(tmpd, "demoE"), tmpd, 1, "other", ""),
    ],
}
for leaf, rows in fixtures.items():
    con = sqlite3.connect(os.path.join(tmpd, leaf))
    # throwaway fixture: no journal, no fsync — a bulk-mounted TMPDIR makes four
    # default-durability databases cost ~5 s each, and nothing here survives the arm
    con.execute("pragma journal_mode=off")
    con.execute("pragma synchronous=off")
    con.execute(schema)
    con.executemany("insert into projects values (?,?,?,?,?,?)", rows)
    con.commit()
    con.close()
PY

gen() {
  local db="$1" out="$2"; shift 2
  python3 -B "$GEN" --db "$db" --server bunker-01 --projects "$out" "$@"
}

# a dry run prints the config and creates nothing
out=$(gen "$tmpd/ok.db" "$tmpd/out-dry" --dry-run 2>/dev/null); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -qx 'PROJECT=demo' \
  && printf '%s\n' "$out" | grep -qx "REPO=$tmpd/repo" && [ ! -e "$tmpd/out-dry" ]; then
  say "  PASS  --dry-run prints the config on stdout and creates no directory, exit $rc"
else
  say "  FAIL  --dry-run wrote something or printed no config (exit $rc)"; selftest_fail
fi

out=$(gen "$tmpd/ok.db" "$tmpd/out" 2>&1); rc=$?
keys=$(grep -c '^[A-Z_][A-Z0-9_]*=' "$tmpd/out/demo.conf" 2>/dev/null || true)
if [ "$rc" -eq 0 ] && [ -f "$tmpd/out/demo.conf" ] && [ "$keys" = 11 ] \
  && grep -qx 'AGENT=cf-demo' "$tmpd/out/demo.conf" \
  && grep -qx 'NAMESPACE=demo' "$tmpd/out/demo.conf" \
  && grep -qx 'REF=main' "$tmpd/out/demo.conf" && grep -qx 'TTL=6h' "$tmpd/out/demo.conf" \
  && grep -qx 'GITHUB_TOKEN_FILE=~/.config/code-factory/demo/github.token' "$tmpd/out/demo.conf" \
  && [ "$(grep '^[A-Z_][A-Z0-9_]*=' "$tmpd/out/demo.conf" | LC_ALL=C sort -c 2>&1)" = "" ]; then
  say "  PASS  one family -> demo.conf with 11 sorted keys, AGENT=cf-demo, token keys as paths"
else
  say "  FAIL  the generated config was wrong or absent (exit $rc, $keys keys)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

# A clean snapshot, before any arm mutates the working config: the line-ending
# arms below compare against these bytes, not against a file healed by an
# earlier fixture.
cp "$tmpd/out/demo.conf" "$tmpd/clean.conf"

# the real provisioner must parse it: KEY=VALUE only, no unknown key
mkdir -p "$tmpd/bin"
printf '#!/usr/bin/env bash\ncase "$1" in list) echo bunker-01 ;; info) echo "agent b 6h" ;; exec) exit 0 ;; *) exit 1 ;; esac\n' > "$tmpd/bin/bunker"
chmod +x "$tmpd/bin/bunker"
out=$(env PATH="$tmpd/bin:$PATH" HOME="$tmpd/fakeroot" /bin/bash "$HERE/scripts/bunker-provision.sh" \
  --config "$tmpd/out/demo.conf" --check 2>&1)
if printf '%s\n' "$out" | grep -q '  PASS  config — demo.conf — ' \
  && ! printf '%s\n' "$out" | grep -q 'FAIL  config'; then
  say "  PASS  bunker-provision.sh parses the generated config with no unknown key"
else
  say "  FAIL  the provisioner refused the generated config"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

out=$(gen "$tmpd/phantom.db" "$tmpd/out-phantom" 2>&1); rc=$?
if [ "$rc" -eq 2 ] && printf '%s\n' "$out" | grep -q '  FAIL  ghost — PHANTOM — repo_url names local:.*/gone' \
  && [ ! -e "$tmpd/out-phantom" ]; then
  say "  PASS  a PHANTOM repo_url is refused by name, exit $rc, nothing written"
else
  say "  FAIL  the phantom lane was not refused or something was written (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

out=$(gen "$tmpd/dup.db" "$tmpd/out-dup" 2>&1); rc=$?
if [ "$rc" -eq 2 ] && printf '%s\n' "$out" | grep -q "'cf-demo-alpha' derived by demo--alpha and demo-alpha" \
  && [ ! -e "$tmpd/out-dup" ]; then
  say "  PASS  two projects deriving one AGENT are refused by name, exit $rc, nothing written"
else
  say "  FAIL  the AGENT collision was not refused (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

out=$(gen "$tmpd/amb.db" "$tmpd/out-amb" 2>&1); rc=$?
if [ "$rc" -eq 2 ] && printf '%s\n' "$out" | grep -q 'AMBIGUOUS — no lane name or family key is a prefix' \
  && [ ! -e "$tmpd/out-amb" ]; then
  say "  PASS  a group with no common name prefix is refused as AMBIGUOUS, exit $rc"
else
  say "  FAIL  an ambiguous group was guessed instead of refused (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

before=$(sha256sum "$tmpd/out/demo.conf" | awk '{print $1}')
out=$(gen "$tmpd/ok.db" "$tmpd/out" 2>&1); rc=$?
after=$(sha256sum "$tmpd/out/demo.conf" | awk '{print $1}')
if [ "$rc" -eq 0 ] && [ "$before" = "$after" ] \
  && printf '%s\n' "$out" | grep -q '  PASS  unchanged — .*/demo.conf — byte-identical' \
  && ! printf '%s\n' "$out" | grep -q 'PASS  wrote'; then
  say "  PASS  a second run is byte-identical and reports unchanged, exit $rc"
else
  say "  FAIL  the second run rewrote the config or reported a write (exit $rc)"; selftest_fail
fi

sed -i 's/^SERVER=.*/SERVER=other-host/' "$tmpd/out/demo.conf"
mutated=$(sha256sum "$tmpd/out/demo.conf" | awk '{print $1}')
out=$(python3 -B "$GEN" --db "$tmpd/ok.db" --server bunker-01 --projects "$tmpd/out" --check 2>&1); rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -q "  FAIL  drift — .*/demo.conf — SERVER: file 'other-host' ≠ registry 'bunker-01'" \
  && [ "$(sha256sum "$tmpd/out/demo.conf" | awk '{print $1}')" = "$mutated" ]; then
  say "  PASS  --check names the drifted key, exits $rc and writes nothing"
else
  say "  FAIL  --check did not name the drifted SERVER key (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

out=$(gen "$tmpd/ok.db" "$tmpd/out" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -q 'pass --force to rewrite' \
  && grep -qx 'SERVER=other-host' "$tmpd/out/demo.conf"; then
  say "  PASS  a differing config is not rewritten without --force, exit $rc"
else
  say "  FAIL  a differing config was rewritten without --force (exit $rc)"; selftest_fail
fi

out=$(gen "$tmpd/ok.db" "$tmpd/out" --force 2>&1); rc=$?
out2=$(python3 -B "$GEN" --db "$tmpd/ok.db" --server bunker-01 --projects "$tmpd/out" --check 2>&1); rc2=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q '  PASS  rewrote — ' \
  && [ "$rc2" -eq 0 ] && printf '%s\n' "$out2" | grep -q 'BUNKER-CONFIG: PASS — 1 config checked, no drift'; then
  say "  PASS  --force rewrites the file and --check is green afterwards (exit $rc2)"
else
  say "  FAIL  --force did not restore the file (rewrite exit $rc, check exit $rc2)"; selftest_fail
  printf '%s\n' "$out2" | sed 's/^/    | /'
fi
# CF-327: `NAMESPACES` is a key the PROVISIONER honours and prefers over `NAMESPACE`, so a
# hand-added list changes which DuckBrain namespaces the node gets. The generator emitted no
# such key, so it called a hand-added one `obsolete key NAMESPACES` and `--force` deleted it.
# Each arm below drives the real tool against a hand-edited file. The first can red on the old
# behaviour (exit 1 + `obsolete key NAMESPACES`), the second is the required `cmp` proof that
# `--force` deleted nothing, the third exercises the write path for real with a drifted SERVER
# and proves the hand-added keys and a `.rej` sibling survive, and the fourth keeps the
# exemption honest: a key NEITHER side honours is still obsolete.
cp "$tmpd/out/demo.conf" "$tmpd/gen.conf"
printf 'NAMESPACES=demo,coder\nCRIER_URL=https://bus.example.invalid:8767\n' >> "$tmpd/out/demo.conf"
cp "$tmpd/out/demo.conf" "$tmpd/hand-added.conf"
out=$(gen "$tmpd/ok.db" "$tmpd/out" --check 2>&1); rc=$?
if [ "$rc" -eq 0 ] \
  && printf '%s\n' "$out" | grep -q '  SKIP  preserved — .*/demo.conf — NAMESPACES=demo,coder — hand-added' \
  && printf '%s\n' "$out" | grep -q '  SKIP  preserved — .*/demo.conf — CRIER_URL=https://bus.example.invalid:8767 — hand-added' \
  && ! printf '%s\n' "$out" | grep -q 'obsolete key NAMESPACES' \
  && ! printf '%s\n' "$out" | grep -q '  FAIL' \
  && printf '%s\n' "$out" | grep -q 'BUNKER-CONFIG: PASS — 1 config checked, no drift'; then
  say "  PASS  a hand-added NAMESPACES is SKIPPED as preserved, never 'obsolete', exit $rc"
else
  say "  FAIL  --check called a hand-added NAMESPACES obsolete or drifted (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

out=$(gen "$tmpd/ok.db" "$tmpd/out" --force 2>&1); rc=$?
if [ "$rc" -eq 0 ] && cmp -s "$tmpd/hand-added.conf" "$tmpd/out/demo.conf" \
  && printf '%s\n' "$out" | grep -q '2 hand-added keys carried, no rewrite needed'; then
  say "  PASS  --force on a hand-edited config rewrites nothing: cmp proves the bytes survived, exit $rc"
else
  say "  FAIL  --force rewrote a config carrying a hand-added NAMESPACES (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

grep -E '^(NAMESPACES|CRIER_URL)=' "$tmpd/out/demo.conf" | LC_ALL=C sort > "$tmpd/carried.before"
sed -i 's/^SERVER=.*/SERVER=other-host/' "$tmpd/out/demo.conf"
printf 'patch residue\n' > "$tmpd/out/demo.conf.rej"
out=$(gen "$tmpd/ok.db" "$tmpd/out" --force 2>&1); rc=$?
grep -E '^(NAMESPACES|CRIER_URL)=' "$tmpd/out/demo.conf" | LC_ALL=C sort > "$tmpd/carried.after"
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q '  PASS  rewrote — .*/demo.conf — 11 keys' \
  && grep -qx 'SERVER=bunker-01' "$tmpd/out/demo.conf" \
  && [ "$(wc -l < "$tmpd/carried.after")" -eq 2 ] \
  && cmp -s "$tmpd/carried.before" "$tmpd/carried.after" \
  && [ -f "$tmpd/out/demo.conf.rej" ] && grep -qx 'patch residue' "$tmpd/out/demo.conf.rej"; then
  say "  PASS  a --force rewrite for a drifted SERVER keeps NAMESPACES + CRIER_URL verbatim and leaves the .rej"
else
  say "  FAIL  --force lost the hand-added keys or deleted a sibling .rej (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
  cat "$tmpd/out/demo.conf" | sed 's/^/    | /'
fi

printf 'NOT_A_CONFIG_KEY=1\n' >> "$tmpd/out/demo.conf"
out=$(gen "$tmpd/ok.db" "$tmpd/out" --check 2>&1); rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -q 'obsolete key NOT_A_CONFIG_KEY' \
  && ! printf '%s\n' "$out" | grep -q 'obsolete key NAMESPACES'; then
  say "  PASS  a key neither side honours is still 'obsolete' — the exemption is a list, not a blanket"
else
  say "  FAIL  the preserved-key exemption swallowed an unknown key (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi
# CF-327 AC2: a selector chooses WHICH configs to emit, never which lanes define
# a project's namespace. scope.db's family disagrees on namespace_id (demo twice,
# other once), so the full project falls back to the project name while a scoped
# satellite used to agree with itself and leak NAMESPACE=other. Every equivalent
# selector below must therefore emit byte-identical demo.conf bytes.
gen "$tmpd/scope.db" "$tmpd/scope-project" --project demo >"$tmpd/ac2-project.log" 2>&1; rc_p=$?
gen "$tmpd/scope.db" "$tmpd/scope-prefix" --prefix demo >"$tmpd/ac2-prefix.log" 2>&1; rc_x=$?
gen "$tmpd/scope.db" "$tmpd/scope-sat-project" --project demo-qa >"$tmpd/ac2-sat-project.log" 2>&1; rc_sp=$?
gen "$tmpd/scope.db" "$tmpd/scope-sat-prefix" --prefix demo-qa >"$tmpd/ac2-sat-prefix.log" 2>&1; rc_sx=$?
if [ "$rc_p" -eq 0 ] && [ "$rc_x" -eq 0 ] && [ "$rc_sp" -eq 0 ] && [ "$rc_sx" -eq 0 ] \
  && cmp -s "$tmpd/scope-project/demo.conf" "$tmpd/scope-prefix/demo.conf" \
  && cmp -s "$tmpd/scope-project/demo.conf" "$tmpd/scope-sat-project/demo.conf" \
  && cmp -s "$tmpd/scope-project/demo.conf" "$tmpd/scope-sat-prefix/demo.conf" \
  && grep -qx 'NAMESPACE=demo' "$tmpd/scope-project/demo.conf" \
  && grep -qx 'NAMESPACE=demo' "$tmpd/scope-sat-project/demo.conf"; then
  say "  PASS  project, prefix and scoped-satellite selectors emit byte-identical NAMESPACE=demo configs"
else
  say "  FAIL  equivalent selectors emitted different configs (exits $rc_p/$rc_x/$rc_sp/$rc_sx)"; selftest_fail
  for f in "$tmpd"/ac2-*.log; do sed 's/^/    | /' "$f"; done
  [ -f "$tmpd/scope-project/demo.conf" ] && sed 's/^/    | /' "$tmpd/scope-project/demo.conf"
  [ -f "$tmpd/scope-sat-project/demo.conf" ] && sed 's/^/    | /' "$tmpd/scope-sat-project/demo.conf"
fi

# Negative control for the arm above: if every project became byte-identical the
# comparison would be vacuous. `other` is a different clone with a different
# namespace, so its config must DIFFER from demo's.
gen "$tmpd/scope.db" "$tmpd/scope-other" --project other >"$tmpd/ac2-other.log" 2>&1; rc=$?
if [ "$rc" -eq 0 ] && [ -f "$tmpd/scope-other/other.conf" ] \
  && ! cmp -s "$tmpd/scope-project/demo.conf" "$tmpd/scope-other/other.conf" \
  && grep -qx 'NAMESPACE=other' "$tmpd/scope-other/other.conf"; then
  say "  PASS  a different project still emits a different config (negative control, exit $rc)"
else
  say "  FAIL  the selector-equivalence arm cannot distinguish two projects (exit $rc)"; selftest_fail
  sed 's/^/    | /' "$tmpd/ac2-other.log"
fi

# CF-327 AC3: --check must not call a CRLF file clean. The same config with LF
# is the negative control: the CRLF row may only fire on CRLF bytes.
mkdir -p "$tmpd/out-lf" "$tmpd/out-crlf" "$tmpd/out-crlf-drift"
cp "$tmpd/clean.conf" "$tmpd/out-lf/demo.conf"
out=$(gen "$tmpd/ok.db" "$tmpd/out-lf" --check 2>&1); rc=$?
if [ "$rc" -eq 0 ] && ! printf '%s\n' "$out" | grep -q 'CRLF line endings' \
  && printf '%s\n' "$out" | grep -q 'BUNKER-CONFIG: PASS — 1 config checked, no drift'; then
  say "  PASS  an LF config is not reported as CRLF (negative control, exit $rc)"
else
  say "  FAIL  a clean LF config was reported as CRLF (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

cp "$tmpd/clean.conf" "$tmpd/out-crlf/demo.conf"
echo 'NAMESPACES=demo,coder' >> "$tmpd/out-crlf/demo.conf"
cp "$tmpd/out-crlf/demo.conf" "$tmpd/crlf.expected"
python3 -B - "$tmpd/out-crlf/demo.conf" <<'PY'
from pathlib import Path
import sys
path = Path(sys.argv[1])
path.write_bytes(path.read_bytes().replace(bytes((10,)), bytes((13, 10))))
PY
out=$(gen "$tmpd/ok.db" "$tmpd/out-crlf" --check 2>&1); rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -Fq 'CRLF line endings — expected LF' \
  && printf '%s\n' "$out" | grep -q 'SKIP  preserved — .*/demo.conf — NAMESPACES=demo,coder' \
  && ! printf '%s\n' "$out" | grep -q 'obsolete key NAMESPACES' \
  && ! printf '%s\n' "$out" | grep -q 'PASS  match'; then
  say "  PASS  --check FAILs CRLF with the reason and still preserves NAMESPACES, exit $rc"
else
  say "  FAIL  a CRLF config was not refused with the CRLF reason (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

out=$(gen "$tmpd/ok.db" "$tmpd/out-crlf" 2>&1); rc=$?
if [ "$rc" -eq 0 ] \
  && printf '%s\n' "$out" | grep -q '  PASS  normalised — .*/demo.conf — LF line endings, 11 keys, 1 hand-added key carried' \
  && cmp -s "$tmpd/crlf.expected" "$tmpd/out-crlf/demo.conf"; then
  say "  PASS  a write normalises CRLF to LF, preserves the hand-added line and reports normalised, exit $rc"
else
  say "  FAIL  the write path did not normalise CRLF or lost a carried key (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
  sed 's/^/    | /' "$tmpd/crlf.expected"
fi

out=$(gen "$tmpd/ok.db" "$tmpd/out-crlf" --check 2>&1); rc=$?
if [ "$rc" -eq 0 ] && ! printf '%s\n' "$out" | grep -q 'CRLF line endings' \
  && printf '%s\n' "$out" | grep -q 'BUNKER-CONFIG: PASS — 1 config checked, no drift'; then
  say "  PASS  the normalised file is clean under --check (exit $rc)"
else
  say "  FAIL  the normalised file still reports drift or CRLF (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

# CRLF must not become a free pass for real drift: a file carrying BOTH must name
# both reasons, and the run must stay red without --force.
cp "$tmpd/clean.conf" "$tmpd/out-crlf-drift/demo.conf"
sed -i 's/^SERVER=.*/SERVER=other-host/' "$tmpd/out-crlf-drift/demo.conf"
python3 -B - "$tmpd/out-crlf-drift/demo.conf" <<'PY'
from pathlib import Path
import sys
path = Path(sys.argv[1])
path.write_bytes(path.read_bytes().replace(bytes((10,)), bytes((13, 10))))
PY
out=$(gen "$tmpd/ok.db" "$tmpd/out-crlf-drift" --check 2>&1); rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -Fq 'CRLF line endings — expected LF' \
  && printf '%s\n' "$out" | grep -Fq "SERVER: file 'other-host'" \
  && ! printf '%s\n' "$out" | grep -q 'PASS  match'; then
  say "  PASS  a CRLF file with key drift is refused and names both reasons, exit $rc"
else
  say "  FAIL  CRLF masked key drift or the row named only one reason (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

rm -rf "$tmpd"
# BEGIN cf244-node-freshness
say "47. a node checkout freshness check can go RED: drift and a local edit are named (CF-244)"
# The failure this closes: a node's clone sat one commit behind origin/main while every layer
# printed PASS, because nothing measured the checkout's git state. Each arm builds a real local
# origin and drives the real scripts. The first arm is the fixture's own green proof — a clone in
# sync with its origin — so a red arm below is the check refusing real drift, not a broken fixture.
NF="$HERE/scripts/node_freshness.py"
if python3 -B -c 'import ast,sys; ast.parse(open(sys.argv[1],encoding="utf-8").read())' "$NF"; then
  say "  PASS  scripts/node_freshness.py parses (python3 -B, stdlib only)"
else
  say "  FAIL  scripts/node_freshness.py does not parse"; selftest_fail
fi
tmpd=$(mktemp -d)
export GIT_AUTHOR_NAME=fixture GIT_AUTHOR_EMAIL=fixture@example.invalid
export GIT_COMMITTER_NAME=fixture GIT_COMMITTER_EMAIL=fixture@example.invalid
git init -q -b main "$tmpd/seed"
printf 'one\n' > "$tmpd/seed/a.txt"
git -C "$tmpd/seed" add a.txt
git -C "$tmpd/seed" commit -qm one
git init -q --bare "$tmpd/origin.git"
git -C "$tmpd/origin.git" symbolic-ref HEAD refs/heads/main
git -C "$tmpd/seed" push -q "$tmpd/origin.git" main
# cloned BEFORE origin advances: this is the node that stayed behind
git clone -q "$tmpd/origin.git" "$tmpd/behind"
printf 'two\n' > "$tmpd/seed/b.txt"
git -C "$tmpd/seed" add b.txt
git -C "$tmpd/seed" commit -qm two
git -C "$tmpd/seed" push -q "$tmpd/origin.git" main
# cloned AFTER the last push: in sync, the fixture's proof that it can go green
git clone -q "$tmpd/origin.git" "$tmpd/pass"
git clone -q "$tmpd/origin.git" "$tmpd/dirty"
git clone -q "$tmpd/origin.git" "$tmpd/det"
git clone -q "$tmpd/origin.git" "$tmpd/noorigin"
git -C "$tmpd/noorigin" remote remove origin
git -C "$tmpd/det" checkout -q --detach HEAD
printf 'a local edit\n' >> "$tmpd/dirty/a.txt"
# Provisioning fixtures, cloned now so their clones do NOT carry scripts/node_freshness.py:
# they exercise the node-side fallback (rung 2 of layer 40), not the clone's own copy.
mkdir -p "$tmpd/pn-dirty" "$tmpd/pn-drift"
git clone -q "$tmpd/origin.git" "$tmpd/pn-dirty/repo"
git clone -q "$tmpd/origin.git" "$tmpd/pn-drift/repo"
printf 'a local edit\n' >> "$tmpd/pn-dirty/repo/a.txt"

out=$(python3 -B "$NF" --workdir "$tmpd/pass" 2>&1); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -Fxq 'RESULT: PASS' \
  && printf '%s\n' "$out" | grep -Fq 'branch=main' \
  && printf '%s\n' "$out" | grep -Fq 'ancestor=true behind=0'; then
  say "  PASS  a clone in sync with its origin -> RESULT: PASS, exit $rc (the fixture can go green)"
else
  say "  FAIL  a clean clone did not pass (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

out=$(python3 -B "$NF" --workdir "$tmpd/behind" 2>&1); rc=$?
if [ "$rc" -eq 1 ] \
  && printf '%s\n' "$out" | grep -Eq '^RESULT: FAIL \(behind 1 commit' \
  && printf '%s\n' "$out" | grep -Fq 'behind=1' \
  && printf '%s\n' "$out" | grep -Fq 'differing path(s) — b.txt'; then
  say "  PASS  origin advances -> exit $rc, RESULT names the lag and the differing file b.txt"
else
  say "  FAIL  drift was not refused with the lag and the file named (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

out=$(python3 -B "$NF" --workdir "$tmpd/dirty" 2>&1); rc=$?
if [ "$rc" -eq 1 ] \
  && printf '%s\n' "$out" | grep -Eq '^RESULT: FAIL \(1 uncommitted path' \
  && printf '%s\n' "$out" | grep -Fq 'uncommitted path(s): a.txt' \
  && printf '%s\n' "$out" | grep -Fq 'the fix belongs upstream'; then
  say "  PASS  an uncommitted edit -> exit $rc, the path is named and called upstream's problem"
else
  say "  FAIL  a local edit was not reported as a finding (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

out=$(python3 -B "$NF" --workdir "$tmpd/det" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -Fq 'detached HEAD at'; then
  say "  PASS  a detached HEAD -> exit $rc, the branch state is named"
else
  say "  FAIL  a detached HEAD was not named (exit $rc)"; selftest_fail
fi

out=$(python3 -B "$NF" --workdir "$tmpd/noorigin" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -Fq "no 'origin' remote"; then
  say "  PASS  a checkout with no origin -> exit $rc, the reason is named (no crash)"
else
  say "  FAIL  a missing origin crashed or was not refused (exit $rc)"; selftest_fail
fi

# Bunker mode: one exec round trip, home resolved from the agent, rows parsed on this host.
mkdir -p "$tmpd/bin" "$tmpd/node/pass"
git clone -q "$tmpd/origin.git" "$tmpd/node/pass/repo"
cat > "$tmpd/bin/bunker" <<'EOF'
#!/usr/bin/env bash
printf 'exec\n' >> "${FIXTURE_LOG:?}"
exec bash -c "${!#}"
EOF
chmod +x "$tmpd/bin/bunker"
out=$(env PATH="$tmpd/bin:$PATH" FIXTURE_LOG="$tmpd/bunker.log" HOME="$tmpd/node/pass" \
  python3 -B "$NF" --agent cf-fixture --server fixture 2>&1); rc=$?
execs=$(wc -l < "$tmpd/bunker.log")
if [ "$rc" -eq 0 ] && [ "$execs" = 1 ] && printf '%s\n' "$out" | grep -Fxq 'RESULT: PASS' \
  && printf '%s\n' "$out" | grep -Fq 'agent cf-fixture via fixture' \
  && printf '%s\n' "$out" | grep -Fq "checkout $tmpd/node/pass/repo"; then
  say "  PASS  bunker mode: one exec round trip, home resolved from the agent, RESULT: PASS"
else
  say "  FAIL  bunker mode did not measure the agent's checkout ($execs execs, exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi
out=$(env PATH="$tmpd/bin:$PATH" FIXTURE_LOG="$tmpd/bunker.log" HOME="$tmpd/node/pass" \
  python3 -B "$NF" --agent cf-fixture --server fixture --path "$tmpd/behind" --json 2>/dev/null); rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" \
  | python3 -B -c 'import json,sys; d=json.load(sys.stdin); sys.exit(0 if d["status"]=="FAIL" and d["behind"]==1 and d["differing_files"]==["b.txt"] and d["branch"]=="main" else 1)'; then
  say "  PASS  bunker mode --json: status FAIL, behind 1, differing_files [b.txt] (provisioning stores this)"
else
  say "  FAIL  bunker mode --json did not carry the measurement (exit $rc)"; selftest_fail
fi

# Provisioning: layer 40 measures the checkout after the clone. DIRTY is a WARN (the node may be
# mid-task); DRIFT is a FAIL (the node would work a tree that no longer matches origin/main).
pn40() {  # $1 home -> project-node.sh --check --layers 40 output+rc
  env HOME="$1" NODE_PROJECT=demo NODE_DISK_FLOOR=1 CRIER_URL=http://fixture.invalid:8767 \
    /bin/bash "$HERE/scripts/project-node.sh" --check --project demo --layers 40 2>&1
}
# rung 1: the clone carries the probe (a code-factory node). Its own seed and origin, because
# the probe commit must not advance the origin rungs 2 and 3 measure against: a fixture ordering
# that advances a shared origin turns the dirty arm into drift and grades the fixture, not the code.
git init -q -b main "$tmpd/seed2"
printf 'one\n' > "$tmpd/seed2/a.txt"
git -C "$tmpd/seed2" add a.txt
git -C "$tmpd/seed2" commit -qm one
mkdir -p "$tmpd/seed2/scripts"
# CF-247: the probe and the exec-ceiling module ship as a PAIR — the ceiling and its
# refusal sentence are defined once, in bunker_exec.py, and both probes import it. A
# clone of this repo carries both, so the fixture that stands in for such a clone does
# too; copying only node_freshness.py would grade a layout no checkout has.
cp "$NF" "$tmpd/seed2/scripts/node_freshness.py"
cp "$HERE/scripts/bunker_exec.py" "$tmpd/seed2/scripts/bunker_exec.py"
git -C "$tmpd/seed2" add scripts/node_freshness.py scripts/bunker_exec.py
git -C "$tmpd/seed2" commit -qm "carry the probe"
git init -q --bare "$tmpd/origin2.git"
git -C "$tmpd/origin2.git" symbolic-ref HEAD refs/heads/main
git -C "$tmpd/seed2" push -q "$tmpd/origin2.git" main
mkdir -p "$tmpd/pn-probe"
git clone -q "$tmpd/origin2.git" "$tmpd/pn-probe/repo"
out=$(pn40 "$tmpd/pn-probe"); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -Fq '  PASS  freshness — branch=main' \
  && printf '%s\n' "$out" | grep -Fq 'behind=0 ancestor=true' \
  && printf '%s\n' "$out" | grep -Fxq 'NODE: PASS'; then
  say "  PASS  provisioning runs the clone's own probe after the clone -> PASS freshness, NODE: PASS"
else
  say "  FAIL  layer 40 did not measure the clone with the probe it carries (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi
# rung 2: a clone of another project carries no probe -> the node-side fallback measures it
out=$(pn40 "$tmpd/pn-dirty"); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -Fq '  WARN  freshness — ' \
  && printf '%s\n' "$out" | grep -Fq 'dirty=a.txt' \
  && [ "$(printf '%s\n' "$out" | grep -c '^  FAIL')" = 0 ] \
  && printf '%s\n' "$out" | grep -Fxq 'NODE: PASS'; then
  say "  PASS  a dirty checkout at provision time -> WARN naming a.txt, no FAIL row, NODE: PASS"
else
  say "  FAIL  a dirty checkout was not a named WARN (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi
# advance origin AFTER the clone, so the node's tree is behind its own remote
git -C "$tmpd/seed" commit -qm three --allow-empty
git -C "$tmpd/seed" push -q "$tmpd/origin.git" main
out=$(pn40 "$tmpd/pn-drift"); rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -Fq '  FAIL  freshness — ' \
  && printf '%s\n' "$out" | grep -Fq 'behind=1' \
  && printf '%s\n' "$out" | grep -Fxq 'NODE: FAIL (1)'; then
  say "  PASS  a drifted checkout at provision time -> FAIL naming behind=1, NODE: FAIL (1), exit $rc"
else
  say "  FAIL  drift was not a FAIL row in layer 40 (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

# The manifest records the measurement (CF-244 AC3): node.json carries `freshness`.
mkdir -p "$tmpd/pn-scripts/harness" "$tmpd/mf/.node"
cp "$HERE/scripts/project-node.sh" "$HERE/scripts/lib.sh" "$HERE/scripts/disk_floor.py" "$tmpd/pn-scripts/"
cat > "$tmpd/pn-scripts/harness/install-fixture.sh" <<'EOF'
#!/usr/bin/env bash
. "$(dirname "$0")/../lib.sh"
say "harness: fixture (CF-244)"
ok "harness:fixture" "simulated passing adapter"
exit 0
EOF
chmod +x "$tmpd/pn-scripts/harness/install-fixture.sh"
cat > "$tmpd/bin/curl" <<'EOF'
#!/usr/bin/env bash
o=""
while [ $# -gt 0 ]; do
  case "$1" in -o) o="$2"; shift 2 ;; -*) shift ;; *) shift ;; esac
done
[ -n "$o" ] && [ "$o" != /dev/null ] && printf '%s' '{"status":"ok","auth_required":true}' > "$o"
printf '200'
EOF
chmod +x "$tmpd/bin/curl"
printf '{"agent":"fixture"}' > "$tmpd/mf/.node/crier.json"
chmod 600 "$tmpd/mf/.node/crier.json"
git clone -q "$tmpd/origin.git" "$tmpd/mf/repo"
full_apply() {  # $1 home
  env PATH="$tmpd/bin:$PATH" HOME="$1" NODE_PROJECT=demo NODE_HARNESS=fixture \
    CRIER_URL=http://fixture.invalid:8767 NODE_DISK_FLOOR=1 \
    /bin/bash "$tmpd/pn-scripts/project-node.sh" --apply --project demo --harness fixture 2>&1
}
out=$(full_apply "$tmpd/mf"); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -Fxq 'NODE: PASS' \
  && python3 -B - "$tmpd/mf/.node/node.json" <<'PY'
import json, sys
fresh = json.load(open(sys.argv[1]))["freshness"]
assert fresh["status"] == "PASS", fresh
assert fresh["ladder"] == "PASS", fresh
assert fresh["branch"] == "main", fresh
assert fresh["behind"] == 0, fresh
assert fresh["dirty_files"] == [], fresh
assert fresh["differing_files"] == [], fresh
PY
then
  say "  PASS  --apply records freshness{status:PASS, ladder:PASS, behind:0} in node.json, exit $rc"
else
  say "  FAIL  node.json did not carry the measured freshness (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi
printf 'a local edit\n' >> "$tmpd/mf/repo/a.txt"
out=$(full_apply "$tmpd/mf"); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -Fq '  WARN  freshness — ' \
  && python3 -B - "$tmpd/mf/.node/node.json" <<'PY'
import json, sys
fresh = json.load(open(sys.argv[1]))["freshness"]
assert fresh["status"] == "FAIL", fresh
assert fresh["ladder"] == "WARN", fresh
assert fresh["dirty_files"] == ["a.txt"], fresh
PY
then
  say "  PASS  a dirty checkout is recorded (status FAIL, ladder WARN, dirty_files [a.txt]) and the ladder still passes, exit $rc"
else
  say "  FAIL  a dirty checkout was not recorded as a finding (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi
# ch:trace row=CF-289 spec=docs/handbook/OUTLINE.md#M1-PROVISIONING wave=none:serial-worker test=tests/selftest.sh::CF-289-node-json-union doc=docs/handbook/chapters/M1-provisioning.md evidence=tests/selftest.sh witness=none:local-fixture verdict=none:foreman-will-run-gitreins commit=none:worker-commit memory=none:foreman-closeout
# CF-289: ~/.node/node.json has two writers. node_identity.py merges identity keys; layer 90 of
# project-node.sh used to REPLACE the document with its own schema, so a later --apply deleted
# `agent`, `namespace`, `duckbrain` and `provisioned_by` and still exited 0 (the node then had no
# agent for the bus: node-bus-worker.py reads node.json.agent). The arm below is the union after
# identity-then-apply; the second arm replays the SAME fixture against the pre-fix script and
# requires the loss, so the pair discriminates instead of asserting a shape both revisions print.
cf289_scripts() {  # $1 dest dir, $2 project-node.sh source
  mkdir -p "$1/harness"
  cp "$HERE/scripts/lib.sh" "$HERE/scripts/disk_floor.py" "$1/"
  cp "$2" "$1/project-node.sh"
  cp "$tmpd/pn-scripts/harness/install-fixture.sh" "$1/harness/install-fixture.sh"
}
cf289_identity() {  # $1 home -> node_identity.py merges the identity keys an operator's step writes
  mkdir -p "$1/.node"
  printf '{"agent":"fixture"}\n' > "$1/.node/crier.json"
  chmod 600 "$1/.node/crier.json"
  python3 "$HERE/scripts/node_identity.py" "$1/.node/node.json" \
    agent=cf-289-fixture namespace=demo 'duckbrain.namespaces[]=demo,coder' \
    'bus.channel=fleet-ops' provisioned_by=bunker-provision \
    provisioned_at=2026-11-09T00:00:00Z >/dev/null 2>&1
}
cf289_apply() {  # $1 scripts dir, $2 fresh home -> project-node.sh --apply output+rc
  git clone -q "$tmpd/origin.git" "$2/repo"
  cf289_identity "$2"
  env PATH="$tmpd/bin:$PATH" HOME="$2" NODE_PROJECT=demo NODE_HARNESS=fixture \
    CRIER_URL=http://fixture.invalid:8767 NODE_DISK_FLOOR=1 \
    /bin/bash "$1/project-node.sh" --apply --project demo --harness fixture 2>&1
}
cf289_scripts "$tmpd/pn-union" "$HERE/scripts/project-node.sh"
out=$(cf289_apply "$tmpd/pn-union" "$tmpd/union"); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -Fxq 'NODE: PASS' \
  && [ "$(stat -c '%a' "$tmpd/union/.node/node.json")" = 600 ] \
  && python3 -B - "$tmpd/union/.node/node.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
# every key the identity writer merged survives the ladder's own write
for key, value in (("agent", "cf-289-fixture"), ("namespace", "demo"),
                   ("provisioned_by", "bunker-provision"),
                   ("provisioned_at", "2026-11-09T00:00:00Z")):
    assert d.get(key) == value, (key, d.get(key))
assert d["duckbrain"]["namespaces"] == ["demo", "coder"], d.get("duckbrain")
assert d["bus"]["channel"] == "fleet-ops", d.get("bus")
assert d["bus"]["base"] == "http://fixture.invalid:8767", d.get("bus")
# and every key the ladder owns is still written
for key in ("node_id", "project", "repo", "harness", "freshness", "created_by", "created_at"):
    assert key in d, "ladder key missing: %s" % key
assert d["project"] == "demo"
assert d["harness"]["name"] == "fixture"
assert d["freshness"]["status"] == "PASS", d.get("freshness")
PY
then
  say "  PASS  CF-289-node-json-union — identity-then-apply leaves agent/namespace/duckbrain/provisioned_by AND the ladder's keys (mode 600, exit $rc)"
else
  say "  FAIL  CF-289-node-json-union — the union was not preserved after --apply (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
  [ -r "$tmpd/union/.node/node.json" ] && python3 -B -c 'import json,sys;print("keys:",sorted(json.load(open(sys.argv[1])).keys()))' "$tmpd/union/.node/node.json" | sed 's/^/    | /'
fi
# The red control: the SAME fixture against the script this row was raised on. It must exit 0
# (the loss was silent) and must NOT carry the identity keys — otherwise the arm proves nothing.
if git -C "$HERE" show 23114f4:scripts/project-node.sh > "$tmpd/pn-prefix-src.sh" 2>/dev/null; then
  cf289_scripts "$tmpd/pn-prefix" "$tmpd/pn-prefix-src.sh"
  rout=$(cf289_apply "$tmpd/pn-prefix" "$tmpd/prefix"); rrc=$?
  if [ "$rrc" -eq 0 ] && printf '%s\n' "$rout" | grep -Fxq 'NODE: PASS' \
    && python3 -B - "$tmpd/prefix/.node/node.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
lost = [k for k in ("agent", "namespace", "duckbrain", "provisioned_by") if k not in d]
assert lost == ["agent", "namespace", "duckbrain", "provisioned_by"], lost
assert "node_id" in d and "harness" in d, sorted(d)
PY
  then
    say "  PASS  pre-fix 23114f4 exits 0 while deleting agent/namespace/duckbrain/provisioned_by — this arm discriminates"
  else
    say "  FAIL  pre-fix 23114f4 did not lose the identity keys (exit $rrc) — the union arm proves nothing"; selftest_fail
    printf '%s\n' "$rout" | sed 's/^/    | /'
  fi
else
  say "  FAIL  pre-fix source unavailable (git show 23114f4:scripts/project-node.sh)"; selftest_fail
fi
rm -rf "$tmpd"
# END cf244-node-freshness

# --- node_seed.py: the seed contract (CF-220) ------------------------------------------------
# A seed that cannot refuse is a copy. Each arm below fails for a different
# reason: a missing file in the record, a tampered file on disk, a budget
# breach, and a backup artefact declared as seedable.

say ""
say "node_seed — the declared seed, its digests, and what it refuses"

SEED="$(cd "$(dirname "$0")/.." && pwd)/scripts/node_seed.py"
SEED_MANIFEST="$(cd "$(dirname "$0")/.." && pwd)/config/node-seed.txt"
seed_tmp=$(mktemp -d); seed_home=$(mktemp -d)

out=$(python3 -B "$SEED" build --manifest "$SEED_MANIFEST" --repo-root "$(cd "$(dirname "$0")/.." && pwd)" --out "$seed_tmp/seed.tar" 2>&1); rc=$?
if [ "$rc" -eq 0 ] && [ -f "$seed_tmp/seed.tar.json" ] \
  && python3 - "$seed_tmp/seed.tar.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d["files"], "record has no files"
assert all(len(f["sha256"]) == 64 for f in d["files"]), "a digest is not sha256"
assert any(f["path"].startswith("prompts/") for f in d["files"]), "no prompts declared"
assert any(f["path"].startswith("skills/") for f in d["files"]), "no skills declared"
PY
then
  say "  PASS  build writes a record with a sha256 per declared file, exit $rc"
else
  say "  FAIL  build did not produce a digest record (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

out=$(python3 -B "$SEED" apply --tar "$seed_tmp/seed.tar" --record "$seed_tmp/seed.tar.json" --home "$seed_home" 2>&1); rc=$?
out2=$(python3 -B "$SEED" check --record "$seed_tmp/seed.tar.json" --home "$seed_home" 2>&1); rc2=$?
if [ "$rc" -eq 0 ] && [ "$rc2" -eq 0 ] && [ -f "$seed_home/.hermes/prompts/foreman.md" ] \
  && [ -f "$seed_home/.hermes/seed-applied.json" ]; then
  say "  PASS  apply installs prompts and skills and a green check follows (exit $rc, $rc2)"
else
  say "  FAIL  apply/check did not land a usable seed (exit $rc, $rc2)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

printf 'tampered\n' >> "$seed_home/.hermes/prompts/foreman.md"
out=$(python3 -B "$SEED" check --record "$seed_tmp/seed.tar.json" --home "$seed_home" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -q 'prompts/foreman.md drifted'; then
  say "  PASS  a tampered file fails the check and is named (exit $rc)"
else
  say "  FAIL  a tampered file did not fail the check (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

# A record whose digest does not match the archive must install NOTHING.
python3 - "$seed_tmp" <<'PY'
import json, sys
p = sys.argv[1] + "/seed.tar.json"
d = json.load(open(p))
d["files"][0]["sha256"] = "0" * 64
json.dump(d, open(sys.argv[1] + "/bad.json", "w"))
PY
seed_home2=$(mktemp -d)
out=$(python3 -B "$SEED" apply --tar "$seed_tmp/seed.tar" --record "$seed_tmp/bad.json" --home "$seed_home2" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && [ ! -d "$seed_home2/.hermes/prompts" ]; then
  say "  PASS  a digest mismatch refuses the whole seed and installs nothing (exit $rc)"
else
  say "  FAIL  a digest mismatch was not refused, or files were installed anyway (exit $rc)"
  selftest_fail; printf '%s\n' "$out" | sed 's/^/    | /'
fi

out=$(python3 -B "$SEED" build --manifest "$SEED_MANIFEST" --repo-root "$(cd "$(dirname "$0")/.." && pwd)" --out "$seed_tmp/small.tar" --budget 100 2>&1); rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -q 'exceeds the declared ceiling'; then
  say "  PASS  a seed over the size budget is refused (exit $rc)"
else
  say "  FAIL  the size budget did not refuse (exit $rc)"; selftest_fail
fi

printf 'backups/board.tar.gz\n' > "$seed_tmp/bad.manifest"
out=$(python3 -B "$SEED" build --manifest "$seed_tmp/bad.manifest" --out "$seed_tmp/b.tar" 2>&1); rc=$?
if [ "$rc" -ne 0 ]; then
  say "  PASS  a backup artefact declared as seedable is refused (exit $rc)"
else
  say "  FAIL  a backup artefact was accepted as seed input (exit $rc)"; selftest_fail
fi

rm -rf "$seed_tmp" "$seed_home" "$seed_home2"

# --- node_seed.py: apply preserves local edits unless --force (CF-288) -------------------------
# The failure this closes: apply_seed() used to rmtree prompts/ and skills/
# before copying, so a hand-written or hand-edited file on the node was
# deleted or overwritten with no per-path report. Without --force the node
# must keep every file it would lose or mutate, and name each one, by path.

say ""
say "node_seed - apply is non-destructive unless --force (CF-288)"

seed_nt=$(mktemp -d); seed_home288=$(mktemp -d)
SEED_REPO="$(cd "$(dirname "$0")/.." && pwd)"
out=$(python3 -B "$SEED" build --manifest "$SEED_MANIFEST" --repo-root "$SEED_REPO" --out "$seed_nt/seed.tar" 2>&1); rc=$?
if [ "$rc" -eq 0 ] && [ -f "$seed_nt/seed.tar.json" ]; then
  say "  PASS  CF-288 fixture seed built (exit $rc)"
else
  say "  FAIL  CF-288 fixture seed did not build (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

# (a): a fresh apply into an empty home lands the seed.
out=$(python3 -B "$SEED" apply --tar "$seed_nt/seed.tar" --record "$seed_nt/seed.tar.json" --home "$seed_home288" 2>&1); rc=$?
if [ "$rc" -eq 0 ] && [ -f "$seed_home288/.hermes/prompts/foreman.md" ]; then
  say "  PASS  CF-288 fixture fresh apply landed a seed (exit $rc)"
else
  say "  FAIL  CF-288 fixture fresh apply did not land a seed (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

# (b): a local edit to a seeded prompt, plus a note the seed never shipped.
printf '\n# local edit CF-288\n' >> "$seed_home288/.hermes/prompts/foreman.md"
printf '# a note nobody seeded\n' > "$seed_home288/.hermes/prompts/local-notes.md"

# (c): re-apply WITHOUT --force keeps both local files and names each one.
out=$(python3 -B "$SEED" apply --tar "$seed_nt/seed.tar" --record "$seed_nt/seed.tar.json" --home "$seed_home288" 2>&1); rc=$?
if [ "$rc" -eq 0 ] \
  && grep -q 'local edit CF-288' "$seed_home288/.hermes/prompts/foreman.md" \
  && [ -f "$seed_home288/.hermes/prompts/local-notes.md" ] \
  && printf '%s\n' "$out" | grep -Fq 'preserved prompts/foreman.md' \
  && printf '%s\n' "$out" | grep -Fq 'preserved prompts/local-notes.md'; then
  say "  PASS  re-apply without --force preserves a changed prompt and a local note, naming both (exit $rc)"
else
  say "  FAIL  re-apply without --force did not preserve local edits or name them (exit $rc)"
  selftest_fail; printf '%s\n' "$out" | sed 's/^/    | /'
fi

# (d): re-apply WITH --force replaces the prompt wholesale and names it.
out=$(python3 -B "$SEED" apply --tar "$seed_nt/seed.tar" --record "$seed_nt/seed.tar.json" --home "$seed_home288" --force 2>&1); rc=$?
if [ "$rc" -eq 0 ] \
  && ! grep -q 'local edit CF-288' "$seed_home288/.hermes/prompts/foreman.md" \
  && printf '%s\n' "$out" | grep -Fq 'changed prompts/foreman.md'; then
  say "  PASS  re-apply with --force overwrites the changed prompt and names it (exit $rc)"
else
  say "  FAIL  re-apply with --force did not overwrite the local edit or name it (exit $rc)"
  selftest_fail; printf '%s\n' "$out" | sed 's/^/    | /'
fi

rm -rf "$seed_nt" "$seed_home288"

# BEGIN cf250-seed-drift
say "48. verify-node.sh folds the seed record: a node's seeded prompts and skills are the digests the seed named (CF-250)"
# The failure this closes: node_seed.py check can refuse a drifted seed (CF-220) but nothing on
# the control host ran it — provisioning deletes the node-side copy of the seeder after it
# applies. verify-node.sh grew a seed_drift leg that stages the seeder and reads its verdict.
# Each arm below builds the fixture with the REAL seeder (build + apply) and drives the REAL
# wrapper offline; the bunker arm proves the one-round-trip staging against a stub node.
NSD="$HERE/scripts/node_seed_drift.py"
if python3 -B -c 'import ast,sys; ast.parse(open(sys.argv[1],encoding="utf-8").read())' "$NSD"; then
  say "  PASS  scripts/node_seed_drift.py parses (python3 -B, stdlib only)"
else
  say "  FAIL  scripts/node_seed_drift.py does not parse"; selftest_fail
fi
tmpd=$(mktemp -d)
mkdir -p "$tmpd/src/prompts" "$tmpd/src/skills"
printf 'prompts/foreman.md\nskills/fake-skill.md\n' > "$tmpd/fixture.manifest"
# The fixture's own green proof: the bytes the record will pin, applied by the real seeder.
printf 'the foreman procedure\n' > "$tmpd/src/prompts/foreman.md"
printf 'a declared skill\n' > "$tmpd/src/skills/fake-skill.md"
out=$(python3 -B "$SEED" build --manifest "$tmpd/fixture.manifest" --repo-root "$tmpd/src" --out "$tmpd/seed.tar" 2>&1)
if [ $? -eq 0 ] && [ -f "$tmpd/seed.tar.json" ]; then
  say "  PASS  the fixture seed record built (2 files, sha256 each)"
else
  say "  FAIL  the fixture seed record did not build"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi
out=$(python3 -B "$SEED" apply --tar "$tmpd/seed.tar" --record "$tmpd/seed.tar.json" --home "$tmpd/node-home" 2>&1)
if [ $? -eq 0 ] && [ -f "$tmpd/node-home/.hermes/seed-applied.json" ]; then
  say "  PASS  the fixture node home carries the applied record at .hermes/seed-applied.json"
else
  say "  FAIL  the seeder did not apply to the fixture node home"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

# green: record and files agree — PASS and the row names the file count.
out=$(python3 -B "$NSD" --home "$tmpd/node-home" 2>&1); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -Fxq 'RESULT: PASS' \
  && printf '%s\n' "$out" | grep -Fq '  PASS  seed_drift — ' \
  && printf '%s\n' "$out" | grep -Fq '2 seeded files present and matching'; then
  say "  PASS  a seed whose files match its record -> exit $rc, RESULT: PASS, the row names the count"
else
  say "  FAIL  a matching seed did not pass with the file count named (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

# red: one file tampered by hand — the drifted path and both digest prefixes are named.
printf 'tampered by hand\n' >> "$tmpd/node-home/.hermes/prompts/foreman.md"
out=$(python3 -B "$NSD" --home "$tmpd/node-home" 2>&1); rc=$?
if [ "$rc" -eq 1 ] \
  && printf '%s\n' "$out" | grep -Fq 'prompts/foreman.md drifted (expected ' \
  && printf '%s\n' "$out" | grep -Eq '\(expected [0-9a-f]{12}, measured [0-9a-f]{12}\)' \
  && printf '%s\n' "$out" | grep -Fxq 'RESULT: FAIL (1 seeded path(s) differ from the record)'; then
  say "  PASS  a tampered file -> exit $rc, the path and both digest prefixes are named"
else
  say "  FAIL  a tampered seed did not fail with the path and prefixes named (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi
printf 'the foreman procedure\n' > "$tmpd/node-home/.hermes/prompts/foreman.md"
out=$(python3 -B "$NSD" --home "$tmpd/node-home" 2>&1); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -Fxq 'RESULT: PASS'; then
  say "  PASS  the file restored -> exit $rc, RESULT: PASS again (the red arm can go green)"
else
  say "  FAIL  the restored file did not pass again (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

# absent: no seed record — WARN naming the record's path; --strict-seed turns the SAME fixture into FAIL.
rec="$tmpd/node-home/.hermes/seed-applied.json"
mv "$rec" "$tmpd/record.bak"
out=$(python3 -B "$NSD" --home "$tmpd/node-home" 2>&1); rc=$?
if [ "$rc" -eq 3 ] \
  && printf '%s\n' "$out" | grep -Fq '  WARN  seed_drift — no seed record at ' \
  && printf '%s\n' "$out" | grep -Fq "$rec"; then
  say "  PASS  a node with no seed record -> exit $rc, the absent record's path is named"
else
  say "  FAIL  an absent record was not a WARN naming its path (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi
out=$(python3 -B "$NSD" --home "$tmpd/node-home" --strict-seed 2>&1); rs=$?
if [ "$rs" -eq 1 ] \
  && printf '%s\n' "$out" | grep -Fq '  FAIL  seed_drift — no seed record at ' \
  && printf '%s\n' "$out" | grep -Fq 'an unknown seed is not a pass'; then
  say "  PASS  the SAME fixture under --strict-seed -> exit $rs, FAIL (unknown is not a pass)"
else
  say "  FAIL  --strict-seed did not refuse the absent record (exit $rs)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi
mv "$tmpd/record.bak" "$rec"
out=$(python3 -B "$NSD" --home "$tmpd/node-home" 2>&1); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -Fxq 'RESULT: PASS'; then
  say "  PASS  the record restored -> exit $rc, RESULT: PASS again (the absent arm can go green)"
else
  say "  FAIL  the restored record did not pass again (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

# Bunker mode offline: the wrapper must stage the seeder to the "node", run its check, and clean
# the staged file up — in ONE bunker exec round trip, exactly like the freshness arm's stub.
mkdir -p "$tmpd/bin"
cat > "$tmpd/bin/bunker" <<'EOF'
#!/usr/bin/env bash
printf 'exec\n' >> "${FIXTURE_LOG:?}"
exec bash -c "${!#}"
EOF
chmod +x "$tmpd/bin/bunker"
out=$(env PATH="$tmpd/bin:$PATH" FIXTURE_LOG="$tmpd/bunker.log" HOME="$tmpd/node-home" \
  python3 -B "$NSD" --agent cf-fixture --server fixture 2>&1); rc=$?
execs=$(wc -l < "$tmpd/bunker.log")
if [ "$rc" -eq 0 ] && [ "$execs" = 1 ] \
  && printf '%s\n' "$out" | grep -Fxq 'RESULT: PASS' \
  && printf '%s\n' "$out" | grep -Fq 'agent cf-fixture via fixture' \
  && printf '%s\n' "$out" | grep -Fq '2 seeded files present and matching'; then
  say "  PASS  bunker mode offline: ONE exec round trip stages the seeder, checks the node home, RESULT: PASS"
else
  say "  FAIL  bunker mode did not measure the seeded home in one round trip ($execs execs, exit $rc)"
  selftest_fail; printf '%s\n' "$out" | sed 's/^/    | /'
fi
out=$(env PATH="$tmpd/bin:$PATH" FIXTURE_LOG="$tmpd/bunker.log" HOME="$tmpd/node-home" \
  python3 -B "$NSD" --agent cf-fixture --server fixture --json 2>/dev/null); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" \
  | python3 -B -c 'import json,sys; d=json.load(sys.stdin); sys.exit(0 if d["status"]=="PASS" and d["record_present"] is True and d["file_count"]==2 and d["home"]!="" else 1)'; then
  say "  PASS  bunker mode --json: status PASS, record_present true, file_count 2"
else
  say "  FAIL  bunker mode --json did not carry the measurement (exit $rc)"; selftest_fail
fi

# CF-291: step 6 could not move the verdict. A seed the leg could not measure printed a WARN row
# and then fell through to `VERIFY: PASS` (exit 0) at the bottom of scripts/verify-node.sh, so a
# node carrying a 0-byte seed-applied.json — or no record at all — was certified by the gate, and
# the same fixture passed under --strict-seed only because that flag takes a different branch.
# These arms drive the REAL verifier over a fixture node: stub bunker runs the "remote" command
# locally, stub curl answers the two gateway reads, and the fixture home carries the applied
# record AND a real checkout level with its origin — so steps 1-5 are green and the seed leg is
# the only thing any arm below can move.
vn=$(mktemp -d)
mkdir -p "$vn/bin" "$vn/tree" "$vn/before" "$vn/home/.hermes"
cp -r "$HERE/scripts" "$vn/tree/scripts"
rm -rf "$vn/tree/scripts/__pycache__"
cp -r "$vn/tree/scripts" "$vn/before/scripts"
# The control is the immutable source at 436def5 — the verifier as it stood before this row — not a
# stub of the defect: its siblings are byte-identical to the tree under test, so the ONLY difference
# between the two runs is the verdict the gate reaches on the same unmeasurable seed.
git -C "$HERE" show 436def5:scripts/verify-node.sh > "$vn/before/scripts/verify-node.sh"
prefix_rc=$?
cat > "$vn/bin/bunker" <<'EOF'
#!/usr/bin/env bash
printf 'exec\n' >> "${FIXTURE_LOG:?}"
args=("$@"); i=0
while [ "$i" -lt "${#args[@]}" ]; do
  case "${args[$i]}" in bash|sh) break ;; esac
  i=$((i+1))
done
exec "${args[$i]}" -c "${args[$((i+2))]}" "${args[@]:$((i+3))}"
EOF
cat > "$vn/bin/curl" <<'EOF'
#!/usr/bin/env bash
o="" u=""
while [ $# -gt 0 ]; do
  case "$1" in
    -o) o="$2"; shift 2 ;;
    -*) shift ;;
    *) u="$1"; shift ;;
  esac
done
case "$u" in */api/system/stats) c=401 ;; *) c=200 ;; esac
if [ -n "$o" ] && [ "$o" != /dev/null ]; then
  printf '%s' '{"status":"ok","auth_required":true}' > "$o"
fi
printf '%s' "$c"
EOF
chmod +x "$vn/bin/bunker" "$vn/bin/curl"
# The node home: the fixture seed applied by the REAL seeder (same tar the arms above built), and a
# clean checkout level with origin so step 5 PASSes instead of warning.
python3 -B "$SEED" apply --tar "$tmpd/seed.tar" --record "$tmpd/seed.tar.json" --home "$vn/home" >/dev/null 2>&1
mkdir -p "$vn/home/.node"
printf '%s\n' '{"bus":{"base":"http://fixture.invalid:8767"},"harness":{"name":"true","version":"true","binary":"/usr/bin/true"}}' > "$vn/home/.node/node.json"
git init -q -b main --bare "$vn/origin.git"
git clone -q "$vn/origin.git" "$vn/home/repo" 2>/dev/null
git -C "$vn/home/repo" -c user.email=fixture@example.invalid -c user.name=fixture \
  commit -qm fixture --allow-empty
git -C "$vn/home/repo" push -q -u origin main
git -C "$vn/home/repo" fetch -q origin
vn_run() {  # vn_run <tree-with-scripts> [verify-node args...]: the fixture home is the "node"
  local tree="$1"; shift
  env PATH="$vn/bin:$PATH" FIXTURE_LOG="$vn/bunker.log" HOME="$vn/home" \
    /bin/bash "$tree/scripts/verify-node.sh" --agent cf-fixture --server fixture "$@" 2>&1
}
vn_rec="$vn/home/.hermes/seed-applied.json"
# A pristine copy of the record: the corrupt arm overwrites the live one, so the absent arm's
# `mv` backup would restore a corrupt record and the green control could never go green.
cp "$vn_rec" "$vn/good-record.json"

# green: the fixture node is verifiable, so every arm below has something to move.
out=$(vn_run "$vn/tree"); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -Fxq 'VERIFY: PASS' \
  && printf '%s\n' "$out" | grep -Fq '  PASS  seed_drift — ' \
  && printf '%s\n' "$out" | grep -Fq '2 seeded files present and matching' \
  && printf '%s\n' "$out" | grep -Eq '^  PASS  checkout_freshness'; then
  say "  PASS  a node whose seed matches its record -> VERIFY: PASS, exit $rc (the fixture can go green)"
else
  say "  FAIL  the fixture node did not verify (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

# empty record (AC 2): 0 bytes is not a passed seed, it is an unmeasured one.
: > "$vn_rec"
out=$(vn_run "$vn/tree"); rc=$?
if [ "$rc" -eq 3 ] \
  && printf '%s\n' "$out" | grep -Fq '  WARN  seed_drift — the seed record at ' \
  && printf '%s\n' "$out" | grep -Eq '^VERIFY: UNVERIFIED — seed_drift: the seed record at ' \
  && printf '%s\n' "$out" | grep -Fq "$vn_rec" \
  && printf '%s\n' "$out" | grep -Fq 'does not parse' \
  && ! printf '%s\n' "$out" | grep -Fxq 'VERIFY: PASS'; then
  say "  PASS  a 0-byte seed record -> exit $rc, VERIFY: UNVERIFIED naming seed_drift (not a PASS)"
else
  say "  FAIL  an empty seed record did not end UNVERIFIED (exit $rc): $(printf '%s\n' "$out" | grep -E '^VERIFY|seed_drift' | head -3 | tr '\n' ' ')"
  selftest_fail; printf '%s\n' "$out" | sed 's/^/    | /'
fi

# pre-fix control: the SAME fixture through 436def5 must pass, or these arms prove nothing.
if [ "$prefix_rc" -eq 0 ]; then
  out=$(vn_run "$vn/before"); rc=$?
  if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -Fxq 'VERIFY: PASS' \
    && printf '%s\n' "$out" | grep -Fq '  WARN  seed_drift — '; then
    say "  PASS  pre-fix 436def5 certifies the same unmeasured seed: VERIFY: PASS, exit $rc (the fixture detects CF-291)"
  else
    say "  FAIL  pre-fix 436def5 control did not pass the unmeasured seed (exit $rc)"; selftest_fail
    printf '%s\n' "$out" | sed 's/^/    | /'
  fi
else
  say "  FAIL  pre-fix source 436def5:scripts/verify-node.sh unavailable"; selftest_fail
fi

# corrupt record: not JSON at all — same verdict, and the reason names the record.
printf 'this is not a seed record\n' > "$vn_rec"
out=$(vn_run "$vn/tree"); rc=$?
if [ "$rc" -eq 3 ] \
  && printf '%s\n' "$out" | grep -Eq '^VERIFY: UNVERIFIED — seed_drift: the seed record at ' \
  && printf '%s\n' "$out" | grep -Fq "$vn_rec" \
  && printf '%s\n' "$out" | grep -Fq 'does not parse' \
  && ! printf '%s\n' "$out" | grep -Fxq 'VERIFY: PASS'; then
  say "  PASS  an unparseable seed record -> exit $rc, VERIFY: UNVERIFIED naming seed_drift and the path"
else
  say "  FAIL  a corrupt seed record did not end UNVERIFIED (exit $rc): $(printf '%s\n' "$out" | grep -E '^VERIFY|seed_drift' | head -3 | tr '\n' ' ')"
  selftest_fail; printf '%s\n' "$out" | sed 's/^/    | /'
fi

# CF-379: a record that PARSES but declares no files. node_seed.py check prints `0 files present
# and matching` and exits 0 for it, so the wrapper's PASS branch — "the seeder exited 0 with a
# parseable count" — certified a node whose seed applied nothing. The record is not UNMEASURABLE:
# it was read and it is conclusively empty, so the verdict is a named FAIL on the empty collection.
printf '{"files": []}' > "$vn_rec"
out=$(vn_run "$vn/tree"); rc=$?
if [ "$rc" -eq 1 ] \
  && printf '%s\n' "$out" | grep -Fxq 'VERIFY: FAIL (1)' \
  && printf '%s\n' "$out" | grep -Fq '  FAIL  seed_drift — ' \
  && printf '%s\n' "$out" | grep -Fq 'the record declares no files' \
  && printf '%s\n' "$out" | grep -Fq 'the files collection is empty' \
  && ! printf '%s\n' "$out" | grep -Fxq 'VERIFY: PASS'; then
  say "  PASS  a seed record that declares no files -> exit $rc, VERIFY: FAIL naming the empty collection (not a PASS)"
else
  say "  FAIL  an empty seed record was not a named FAIL (exit $rc): $(printf '%s\n' "$out" | grep -E '^VERIFY|seed_drift' | head -3 | tr '\n' ' ')"
  selftest_fail; printf '%s\n' "$out" | sed 's/^/    | /'
fi

# The CF-379 control: the SAME empty record through the checker at 226bae2 — the row's measured
# premise commit — inside the SAME verifier must still reach VERIFY: PASS and print `0 seeded files
# present and matching`. Without it the arm above could be green on a fixture that refuses every
# seed. Spliced from the pre-fix revision, not hand-written: `declared_files()` does not exist there,
# so there is no refusal to weaken and the control cannot drift into a stub of the fix.
vn_pfx="$vn/prefix-cf379/scripts"
mkdir -p "$vn_pfx"
cp -r "$vn/tree/scripts/." "$vn_pfx/"
if git -C "$HERE" show 226bae2:scripts/node_seed_drift.py > "$vn_pfx/node_seed_drift.py" 2>/dev/null; then
  if cmp -s "$vn_pfx/node_seed_drift.py" "$vn/tree/scripts/node_seed_drift.py"; then
    say "  FAIL  the CF-379 control is not a pre-fix checker — byte-identical to the tree under test"; selftest_fail
  else
    out=$(vn_run "$vn/prefix-cf379"); rc=$?
    if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -Fxq 'VERIFY: PASS' \
      && printf '%s\n' "$out" | grep -Fq '0 seeded files present and matching'; then
      say "  PASS  pre-fix 226bae2 certifies the same empty record: VERIFY: PASS, exit $rc (the fixture detects CF-379)"
    else
      say "  FAIL  pre-fix 226bae2 control did not pass the empty record (exit $rc)"; selftest_fail
      printf '%s\n' "$out" | sed 's/^/    | /'
    fi
  fi
else
  say "  FAIL  pre-fix source 226bae2:scripts/node_seed_drift.py unavailable"; selftest_fail
fi

# Green control for the two arms above: the record restored — its two seeded files still match —
# must reach VERIFY: PASS again, naming a count greater than zero. A red that cannot go green
# proves nothing, and this is the count a pass is supposed to look like.
cp "$vn/good-record.json" "$vn_rec"
out=$(vn_run "$vn/tree"); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -Fxq 'VERIFY: PASS' \
  && printf '%s\n' "$out" | grep -Fq '2 seeded files present and matching'; then
  say "  PASS  the record restored with its 2 seeded files -> VERIFY: PASS, exit $rc (a pass names a count above zero)"
else
  say "  FAIL  the restored two-file record did not verify (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

# absent record: no seed was ever applied — unmeasured, so the gate refuses to call it verified.
mv "$vn_rec" "$vn/record.bak"
out=$(vn_run "$vn/tree"); rc=$?
if [ "$rc" -eq 3 ] \
  && printf '%s\n' "$out" | grep -Eq '^VERIFY: UNVERIFIED — seed_drift: no seed record at ' \
  && printf '%s\n' "$out" | grep -Fq "$vn_rec" \
  && ! printf '%s\n' "$out" | grep -Fxq 'VERIFY: PASS'; then
  say "  PASS  an absent seed record -> exit $rc, VERIFY: UNVERIFIED naming seed_drift and the path"
else
  say "  FAIL  an absent seed record did not end UNVERIFIED (exit $rc): $(printf '%s\n' "$out" | grep -E '^VERIFY|seed_drift' | head -3 | tr '\n' ' ')"
  selftest_fail; printf '%s\n' "$out" | sed 's/^/    | /'
fi

# the strict path keeps its wording: an unknown seed is a FAIL, never an UNVERIFIED.
out=$(vn_run "$vn/tree" --strict-seed); rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -Fxq 'VERIFY: FAIL (1)' \
  && printf '%s\n' "$out" | grep -Fq '  FAIL  seed_drift — no seed record at ' \
  && printf '%s\n' "$out" | grep -Fq 'an unknown seed is not a pass'; then
  say "  PASS  an absent record under --strict-seed is still a FAIL, exit $rc (wording preserved)"
else
  say "  FAIL  --strict-seed no longer refuses the absent record as a FAIL (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

# one owning source (QA-CODE-FACTORY-2): the sentence may live in the checker, never again in the
# verifier — a second copy is what drifted. Count the tracked scripts, not the fixtures.
owners=$(grep -rlF --include='*.py' --include='*.sh' 'an unknown seed is not a pass' "$HERE/scripts" 2>/dev/null \
  | sed -e "s|^$HERE/scripts/||" | paste -sd ',' -)
if [ "$owners" = "node_seed_drift.py" ]; then
  say "  PASS  the strict-seed sentence has one owning source: scripts/$owners"
else
  say "  FAIL  the strict-seed sentence is not owned by exactly one file (found in: ${owners:-nowhere})"
  selftest_fail
fi

# the OTHER strict branch of the seed leg: an ABSENT record reaches the checker's own exit 1, so the
# verifier quotes the checker's row and the wording is the checker's by construction (arm above). A
# record that does not parse (here: 0 bytes) is EXIT_UNMEASURABLE = 3 whatever --strict-seed says, so
# the verifier writes that FAIL row ITSELF — and the sentence re-typed there had lost the word `seed`
# (`unknown is not a pass`), which made this suite's phrase arm depend on WHICH branch the seed leg
# happened to take. `does not parse` only appears in the checker's WARN detail, so asserting it also
# proves the run took exit 3 and not exit 1: this arm drives the divergent branch on purpose.
: > "$vn_rec"
out=$(vn_run "$vn/tree" --strict-seed); rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -Fxq 'VERIFY: FAIL (1)' \
  && printf '%s\n' "$out" | grep -Fq '  FAIL  seed_drift — ' \
  && printf '%s\n' "$out" | grep -Fq 'does not parse' \
  && printf '%s\n' "$out" | grep -Fq 'an unknown seed is not a pass'; then
  say "  PASS  a 0-byte record under --strict-seed -> exit $rc, FAIL via the verifier's exit-3 branch with the checker's sentence"
else
  say "  FAIL  the exit-3 strict branch lost the checker's sentence (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

# seeded negative for the arm above: mutate the ONE owning sentence in a scratch copy of the tree and
# the same run must lose the phrase. Without it the arm could be greening on a sentence that came
# from somewhere else and nobody would know the instrument was blind.
vn_mut="$vn/mutant"
mkdir -p "$vn_mut"
cp -r "$vn/tree/scripts" "$vn_mut/scripts"
sed -e 's/an unknown seed is not a pass/an unknown is not a pass/' \
  "$vn/tree/scripts/node_seed_drift.py" > "$vn_mut/scripts/node_seed_drift.py"
if cmp -s "$vn/tree/scripts/node_seed_drift.py" "$vn_mut/scripts/node_seed_drift.py"; then
  say "  FAIL  the seeded negative mutated nothing — the arm above would prove nothing"; selftest_fail
else
  : > "$vn_rec"
  out=$(vn_run "$vn_mut" --strict-seed); rc=$?
  if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -Fxq 'VERIFY: FAIL (1)' \
    && printf '%s\n' "$out" | grep -Fq '  FAIL  seed_drift — ' \
    && ! printf '%s\n' "$out" | grep -Fq 'an unknown seed is not a pass'; then
    say "  PASS  a scratch tree whose single source lost the phrase -> the arm above goes red (exit $rc, phrase absent)"
  else
    say "  FAIL  the phrase arm cannot fail: a mutated source still greened it (exit $rc)"; selftest_fail
    printf '%s\n' "$out" | sed 's/^/    | /'
  fi
fi
# the record is restored here because the arms below (missing seeder, then the green re-run) expect a
# readable one; the sibling arms above restore the same way, from the pristine copy.
cp "$vn/good-record.json" "$vn_rec"

# the seeder itself gone: nothing could stage a check, and that is a named FAIL, not a warning.
mv "$vn/tree/scripts/node_seed_drift.py" "$vn/node_seed_drift.py.bak"
out=$(vn_run "$vn/tree"); rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -Fxq 'VERIFY: FAIL (1)' \
  && printf '%s\n' "$out" | grep -Fq '  FAIL  seed_drift — ' \
  && printf '%s\n' "$out" | grep -Fq 'node_seed_drift.py missing'; then
  say "  PASS  a missing seeder -> exit $rc, VERIFY: FAIL naming the unmeasured seed"
else
  say "  FAIL  a missing seeder did not fail the gate (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

# green again: restore the seeder and the record — the arms can go green, not only red.
mv "$vn/node_seed_drift.py.bak" "$vn/tree/scripts/node_seed_drift.py"
cp "$vn/good-record.json" "$vn_rec"
out=$(vn_run "$vn/tree"); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -Fxq 'VERIFY: PASS' \
  && printf '%s\n' "$out" | grep -Fq '2 seeded files present and matching'; then
  say "  PASS  seeder and record restored -> VERIFY: PASS, exit $rc again (the arms can go green)"
else
  say "  FAIL  the restored fixture did not verify (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi
# CF-270 — the port reached the remote shell. `--port` was taken verbatim into PORT and then
# expanded LOCALLY inside a double-quoted string that was handed to a REMOTE `bash -lc`, so
#   --port "10800'; touch <path>; echo '"
# ran code on the node (measured: the remote command became
#   ... 'http://127.0.0.1:10800'; touch /tmp/cf270-canary; echo '/api/status').
# The stub below RECORDS the argv it is handed and never executes it: what matters is the command
# the remote shell would have received, not what it would have done. Three arms plus the pre-fix
# red control, so a green here can go red. Part of section 48, where the verifier fixture lives:
# no new numbered section and no census change (arms_tree stays 57), the CF-230 precedent.
say "  ..  CF-270: --port is a port or a usage error, and it reaches the node as an argument"
cf270=$(mktemp -d)
mkdir -p "$cf270/bin" "$cf270/tree" "$cf270/home"
cp -r "$HERE/scripts" "$cf270/tree/scripts"
rm -rf "$cf270/tree/scripts/__pycache__"
canary="$cf270/cf270-canary"
cat > "$cf270/bin/bunker" <<'EOF'
#!/usr/bin/env bash
# CF-270: record the argv, never run it.
printf '%s\n' "$*" >> "${FIXTURE_LOG:?}"
case "$*" in
  *node.json*) printf 'PRESENT\n%s\n' '{"bus":{"base":"http://fixture.invalid:8767"},"harness":{"name":"fixture","version":"fixture-1"}}' ;;
  *'p="${1:-}"'*) printf '/fixture\tfixture-1\n' ;;
  *) printf 'ALIVE fixture-node\n' ;;
esac
EOF
cat > "$cf270/bin/curl" <<'EOF'
#!/usr/bin/env bash
case "$*" in *http://fixture.invalid:8767/health*) printf '200' ;; *) printf '000' ;; esac
EOF
chmod +x "$cf270/bin/bunker" "$cf270/bin/curl"
cf270_run() {  # cf270_run <port>: a fresh record per run, the REAL verifier, stub transport
  : > "$cf270/remote.log"
  env PATH="$cf270/bin:$PATH" FIXTURE_LOG="$cf270/remote.log" HOME="$cf270/home" \
    /bin/bash "$cf270/tree/scripts/verify-node.sh" --agent cf-fixture --server fixture \
    --port "$1" 2>&1
}

# AC2 (a): a non-numeric port is a usage error, refused before the first remote invocation.
out=$(cf270_run not-a-port); rc=$?
if [ "$rc" -eq 2 ] && [ ! -s "$cf270/remote.log" ] && [ ! -e "$canary" ] \
  && [ "$(printf '%s\n' "$out" | grep -cF -- 'verify-node: --port must be digits 1-65535 (got: not-a-port)')" = 1 ] \
  && ! printf '%s\n' "$out" | grep -q 'VERIFY:'; then
  say "  PASS  CF-270 --port not-a-port -> exit $rc, stderr names --port, 0 recorded remote invocations"
else
  say "  FAIL  CF-270 a non-numeric --port was not refused before the first remote call (exit $rc, $(grep -ac . "$cf270/remote.log") recorded)"
  selftest_fail; printf '%s\n' "$out" | sed 's/^/    | /'
fi

# AC2 (b): the boundary. 1..65535 is the whole legal range, so 0, 65536, an empty value and a
# padded value are refused by the same rule, and none of them reaches the transport.
cf270_bad=""
for cf270_port in 0 65536 "" " 10800"; do
  out=$(cf270_run "$cf270_port"); rc=$?
  if [ "$rc" -eq 2 ] && [ ! -s "$cf270/remote.log" ] \
    && printf '%s\n' "$out" | grep -qF -- 'verify-node: --port must be digits 1-65535 (got: '; then :; else
    cf270_bad="${cf270_bad:+$cf270_bad, }'$cf270_port' (exit $rc, $(grep -ac . "$cf270/remote.log") recorded)"
  fi
done
if [ -z "$cf270_bad" ]; then
  say "  PASS  CF-270 --port 0 / 65536 / empty / ' 10800' -> exit 2 each, 0 recorded remote invocations"
else
  say "  FAIL  CF-270 out-of-range --port accepted: $cf270_bad"
  selftest_fail
fi

# AC2 (c): the measured exploit. Pre-fix this value closed the single quotes of the remote curl
# URL and `touch` ran on the node; now it never leaves this host.
inject="10800'; touch $canary; echo '"
out=$(cf270_run "$inject"); rc=$?
if [ "$rc" -eq 2 ] && [ ! -s "$cf270/remote.log" ] && [ ! -e "$canary" ] \
  && printf '%s\n' "$out" | grep -qF -- 'verify-node: --port must be digits 1-65535 (got: ' \
  && ! printf '%s\n' "$out" | grep -q 'VERIFY:'; then
  say "  PASS  CF-270 injection --port -> exit $rc, refused before the first remote call, canary never created"
else
  say "  FAIL  CF-270 the injection --port was not refused (exit $rc, $(grep -ac . "$cf270/remote.log") recorded, canary $([ -e "$canary" ] && echo CREATED || echo absent))"
  selftest_fail; printf '%s\n' "$out" | sed 's/^/    | /'
fi

# Control: a real port still runs the legs, and it reaches the remote shell as POSITIONAL DATA —
# the recorded body is the FIXED single-quoted script plus `_ 10800 <path>`, never a locally
# expanded URL — so this is a hardening, not a blanket refusal.
out=$(cf270_run 10800); rc=$?
inside_recs=$(grep -acF -- '"http://127.0.0.1:$1$2" _ 10800 /' "$cf270/remote.log")
if [ "$rc" -eq 3 ] && [ "$inside_recs" -eq 2 ] \
  && grep -aFq -- '_ 10800 /api/status' "$cf270/remote.log" \
  && grep -aFq -- '_ 10800 /api/system/stats' "$cf270/remote.log" \
  && ! grep -aFq 'cf270-canary' "$cf270/remote.log" \
  && ! grep -aFq "127.0.0.1:10800'" "$cf270/remote.log" \
  && printf '%s\n' "$out" | grep -Eq '^  PASS  agent_alive' \
  && printf '%s\n' "$out" | grep -Eq '^VERIFY: UNVERIFIED — '; then
  say "  PASS  CF-270 --port 10800 -> both inside legs run, port and path travel as arguments, no canary in any command"
else
  say "  FAIL  CF-270 a valid --port no longer runs the legs as positional data (exit $rc, $inside_recs inside call(s))"
  selftest_fail; printf '%s\n' "$out" | sed 's/^/    | /'
  sed 's/^/    rec| /' "$cf270/remote.log"
fi

# Pre-fix red control: the same value through the pre-fix body must put the canary INSIDE the
# recorded remote command, or the arms above prove nothing. The body is a copy of the `inside()`
# the verifier carried at 2f070b0 — unchanged except that PORT and the path are its arguments.
cat > "$cf270/prefix-inside.sh" <<'EOF'
#!/usr/bin/env bash
inside() { bunker exec --server "${SERVER:-fixture}" "${AGENT:-cf-fixture}" -- bash -lc "curl -s -o /dev/null -w '%{http_code}' --max-time 5 'http://127.0.0.1:$PORT$1'" 2>/dev/null; }
PORT="$1"
inside "$2"
EOF
: > "$cf270/remote.log"
env PATH="$cf270/bin:$PATH" FIXTURE_LOG="$cf270/remote.log" \
  bash "$cf270/prefix-inside.sh" "$inject" /api/status >/dev/null 2>&1
if [ -s "$cf270/remote.log" ] && [ ! -e "$canary" ] \
  && grep -aFq -- "; touch $canary; echo '/api/status'" "$cf270/remote.log" \
  && ! grep -aFq -- ' _ 10800' "$cf270/remote.log"; then
  say "  PASS  CF-270 pre-fix inside() interpolates the port: the canary IS in the recorded remote command (the fixture detects the defect)"
else
  say "  FAIL  CF-270 the pre-fix body did not reproduce the interpolation — these arms would pass vacuously"
  selftest_fail; sed 's/^/    | /' "$cf270/remote.log"
fi
rm -rf "$cf270"

rm -rf "$vn"
rm -rf "$tmpd"
# END cf250-seed-drift

# BEGIN cf218-kinds
# CF-218: layer 10 graded a fixed list (python3+venv, git, curl, tar, sha256sum) and
# warned on node, so a node with no Go toolchain printed PASS while unable to build the
# fleet's largest repo class (61 distinct repo origins: go 27, node 22, python 16,
# rust 5). This section proves the derived set can go RED and GREEN on the SAME tree,
# that a refused module proxy is a named FAIL, and that the generic fallback names
# itself instead of silently grading the old fixed list.
say "49. layer 10 grades the toolchain the repository kind needs, Go included (CF-218)"
tmpd=$(mktemp -d)
# Layer 10 reads $HOME/repo for kind evidence, because it runs BEFORE layer 40 clones.
# A fresh node has no clone, so the fixture only seeds the marker file.
mkdir -p "$tmpd/fakeroot/repo"
printf 'module fixture.example/demo\n\ngo 1.21\n' > "$tmpd/fakeroot/repo/go.mod"
mkdir -p "$tmpd/bin" "$tmpd/empty"

# A PATH with a named tool removed entirely, built by dropping every directory that
# carries it: a fixture that hardcoded /usr/bin would assert nothing on a host where
# the tool lives in ~/.local/bin or /usr/local/go/bin, and would lie on the other.
path_without() {
  local skip="$1" out="" d
  IFS=: read -ra path_dirs <<< "$PATH"
  for d in "${path_dirs[@]}"; do
    [ -n "$d" ] || continue
    [ -x "$d/$skip" ] && continue
    out="${out:+$out:}$d"
  done
  printf '%s' "$out"
}
nogo_path=$(path_without go)
if env PATH="$nogo_path" bash -c 'command -v go' >/dev/null 2>&1; then
  say "  FAIL  fixture could not build a go-free PATH (go still resolvable)"; selftest_fail
else
  say "  PASS  fixture PATH carries no go"
fi

# --- arm RED: a go.mod workspace and no Go binary.
out=$(env PATH="$nogo_path" HOME="$tmpd/fakeroot" NODE_PROJECT=demo \
  /bin/bash "$HERE/scripts/project-node.sh" --check --project demo --layers 10 2>&1); rc=$?
if [ "$rc" -ne 0 ] \
  && [ "$(printf '%s\n' "$out" | grep -c '^  FAIL  tool:go — ')" = 1 ] \
  && printf '%s\n' "$out" | grep -Fq '  PASS  kinds — go (derived from workspace ' \
  && printf '%s\n' "$out" | grep -Fq 'markers: go.mod' \
  && ! printf '%s\n' "$out" | grep -q '^  WARN  tool:go'; then
  say "  PASS  go.mod workspace without go -> exit $rc and ONE FAIL tool:go row (not a WARN)"
else
  say "  FAIL  a go.mod workspace without go did not FAIL the layer by name (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

# --- arm GREEN: the same tree, with a stub go that answers version and the proxy probe.
cat > "$tmpd/bin/go" <<'EOF'
#!/usr/bin/env bash
case "$1" in
  version) printf 'go version go1.99.0 fixture/amd64\n' ;;
  env) case "$2" in GOPROXY) printf 'https://proxy.fixture.invalid,direct\n' ;; *) printf '\n' ;; esac ;;
  mod) case "$2" in init) : ;; download) printf '{"Path":"rsc.io/quote","Version":"v1.5.2"}\n' ;; esac ;;
esac
exit 0
EOF
chmod +x "$tmpd/bin/go"
out=$(env PATH="$tmpd/bin:$PATH" HOME="$tmpd/fakeroot" NODE_PROJECT=demo \
  /bin/bash "$HERE/scripts/project-node.sh" --check --project demo --layers 10 2>&1); rc=$?
if [ "$rc" -eq 0 ] \
  && printf '%s\n' "$out" | grep -Fq '  PASS  tool:go — ' \
  && printf '%s\n' "$out" | grep -Fq 'go1.99.0 fixture/amd64' \
  && printf '%s\n' "$out" | grep -Fxq '  PASS  go:proxy — rsc.io/quote@v1.5.2 resolved via https://proxy.fixture.invalid,direct' \
  && ! printf '%s\n' "$out" | grep -q '^  FAIL  '; then
  say "  PASS  the same tree with a go that resolves the pinned module -> go rows PASS, exit 0"
else
  say "  FAIL  the go-present arm did not go green (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

# --- arm PROXY-RED: go present, the module proxy refuses -> named FAIL naming both.
cat > "$tmpd/bin/go" <<'EOF'
#!/usr/bin/env bash
case "$1" in
  version) printf 'go version go1.99.0 fixture/amd64\n' ;;
  env) printf 'https://proxy.fixture.invalid,direct\n' ;;
  mod) case "$2" in
         init) : ;;
         download) printf 'go: rsc.io/quote@v1.5.2: dial tcp: connection refused\n' >&2; exit 1 ;;
       esac ;;
esac
exit 0
EOF
chmod +x "$tmpd/bin/go"
out=$(env PATH="$tmpd/bin:$PATH" HOME="$tmpd/fakeroot" NODE_PROJECT=demo \
  /bin/bash "$HERE/scripts/project-node.sh" --check --project demo --layers 10 2>&1); rc=$?
if [ "$rc" -ne 0 ] \
  && printf '%s\n' "$out" | grep -Fq '  PASS  tool:go — ' \
  && printf '%s\n' "$out" | grep -Fq '  FAIL  go:proxy — rsc.io/quote@v1.5.2 via https://proxy.fixture.invalid,direct: go: rsc.io/quote@v1.5.2: dial tcp: connection refused'; then
  say "  PASS  a proxy that refuses -> FAIL go:proxy naming the proxy and the error"
else
  say "  FAIL  an unresolvable module proxy was not a named FAIL (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

# --- arm DECLARED: --kinds drives the set on a tree with NO marker at all, and the
# set is not a fixed list: rust and node are graded, go is not.
cat > "$tmpd/bin/cargo" <<'EOF'
#!/usr/bin/env bash
printf 'cargo 1.99.0 (fixture 2026-11-05)\n'
EOF
cat > "$tmpd/bin/node" <<'EOF'
#!/usr/bin/env bash
printf 'v99.0.0\n'
EOF
chmod +x "$tmpd/bin/cargo" "$tmpd/bin/node"
out=$(env PATH="$tmpd/bin:$PATH" HOME="$tmpd/empty" NODE_PROJECT=demo \
  /bin/bash "$HERE/scripts/project-node.sh" --check --project demo --layers 10 --kinds rust,node 2>&1); rc=$?
if [ "$rc" -eq 0 ] \
  && printf '%s\n' "$out" | grep -Fxq '  PASS  kinds — rust,node (declared via --kinds/NODE_KINDS)' \
  && printf '%s\n' "$out" | grep -Fq '  PASS  tool:cargo — ' \
  && printf '%s\n' "$out" | grep -Fq '  PASS  tool:node — ' \
  && ! printf '%s\n' "$out" | grep -q 'tool:go'; then
  say "  PASS  --kinds rust,node on a marker-less tree grades cargo and node, not go"
else
  say "  FAIL  --kinds did not drive the graded set (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

# --- arm NODE-RED: node is the kind and there is no node -> FAIL, not the old WARN.
nonode_path=$(path_without node)
out=$(env PATH="$nonode_path" HOME="$tmpd/empty" NODE_PROJECT=demo \
  /bin/bash "$HERE/scripts/project-node.sh" --check --project demo --layers 10 --kinds node 2>&1); rc=$?
if [ "$rc" -ne 0 ] \
  && printf '%s\n' "$out" | grep -Fq '  FAIL  tool:node — missing' \
  && ! printf '%s\n' "$out" | grep -q '^  WARN  tool:node'; then
  say "  PASS  a declared node kind with no node -> FAIL tool:node (the WARN shape is gone)"
else
  say "  FAIL  a declared node kind still warned instead of failing (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

# --- arm GENERIC: no declaration and no marker => the fallback SAYS it is the fallback.
out=$(env PATH="$nogo_path" HOME="$tmpd/empty" NODE_PROJECT=demo \
  /bin/bash "$HERE/scripts/project-node.sh" --check --project demo --layers 10 2>&1); rc=$?
if printf '%s\n' "$out" | grep -Fq '  WARN  kinds — generic fallback — no --kinds/NODE_KINDS and no kind marker in ' \
  && ! printf '%s\n' "$out" | grep -q 'tool:go'; then
  say "  PASS  no evidence -> generic fallback is named on the row, and nothing else is graded"
else
  say "  FAIL  the generic fallback was silent (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

# --- arm UNKNOWN: a typo in the kind list is refused by name before any layer runs.
out=$(env PATH="$tmpd/bin:$PATH" HOME="$tmpd/empty" NODE_PROJECT=demo \
  /bin/bash "$HERE/scripts/project-node.sh" --check --project demo --layers 10 --kinds go,cobol 2>&1); rc=$?
if [ "$rc" -ne 0 ] \
  && printf '%s\n' "$out" | grep -Fq "  FAIL  kinds — unknown kind 'cobol'" \
  && ! printf '%s\n' "$out" | grep -q '\[10\] base'; then
  say "  PASS  an unknown kind is a named FAIL before any layer runs (never a silent pass)"
else
  say "  FAIL  an unknown kind was not refused by name (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

rm -rf "$tmpd"
# END cf218-kinds

# ch:trace row=CF-219 spec=specs/NODE.md#layer-10 test=tests/selftest.sh::install-go doc=specs/NODE.md evidence=tests/selftest.sh::install-go witness=none:fixture verdict=none:open-finding commit=none:self-referential-hash memory=none:unresolved-namespace
# BEGIN install-go
say "50. install-go.sh can go red, and its pin is a digest (CF-219)"
tmpd=$(mktemp -d)
go_pin=$(sed -n 's/^GO_PIN="\([^"]*\)"$/\1/p' "$HERE/scripts/install-go.sh")

# NEGATIVE: a clean environment with no Go must produce one named FAIL row.
negative_home="$tmpd/negative-home"
out=$(env -i PATH=/usr/bin:/bin HOME="$negative_home" \
  /bin/bash "$HERE/scripts/install-go.sh" --check 2>&1); rc=$?
expected="  FAIL  go — missing: pinned $go_pin not found under $negative_home/go-toolchain"
if [ "$rc" -eq 1 ] && [ "$(printf '%s\n' "$out" | grep -Fxc -- "$expected")" = 1 ]; then
  say "  PASS  install-go negative: no Go -> named FAIL, exit $rc"
else
  say "  FAIL  install-go negative did not name the absent pin (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

# DIGEST: the shared verifier must reject wrong bytes without publishing a destination;
# the same local fixture with its measured digest is the green control.
printf 'cf219 fixture archive bytes\n' > "$tmpd/archive"
wrong=0000000000000000000000000000000000000000000000000000000000000000
if fetch_verified "file://$tmpd/archive" "$tmpd/wrong-dest" "$wrong" >/dev/null 2>&1 \
  || [ -e "$tmpd/wrong-dest" ]; then
  say "  FAIL  install-go digest: wrong sha256 accepted or destination published"; selftest_fail
else
  say "  PASS  install-go digest: wrong sha256 refused and destination absent"
fi
right=$(sha256sum "$tmpd/archive" | cut -d' ' -f1)
if fetch_verified "file://$tmpd/archive" "$tmpd/right-dest" "$right" >/dev/null 2>&1 \
  && [ "$(sha256sum "$tmpd/right-dest" | cut -d' ' -f1)" = "$right" ]; then
  say "  PASS  install-go digest control: measured sha256 accepted"
else
  say "  FAIL  install-go digest control: correct sha256 refused"; selftest_fail
fi

# POSITIVE: this control host carries the same applied pin used by node provisioning.
host_go=$(command -v go || true)
if [ -n "$host_go" ]; then
  host_path="${host_go%/*}:/usr/bin:/bin"
  out=$(env -i PATH="$host_path" HOME="$tmpd/positive-home" \
    /bin/bash "$HERE/scripts/install-go.sh" --check 2>&1); rc=$?
else
  out="host go missing"; rc=127
fi
if [ "$rc" -eq 0 ] \
  && printf '%s\n' "$out" | grep -Eq "^  PASS  go — go version $go_pin [^[:space:]]+/[^[:space:]]+$"; then
  say "  PASS  install-go positive: applied host pin read back ($out)"
else
  say "  FAIL  install-go positive: host toolchain did not read back $go_pin (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi
rm -rf "$tmpd"
# END install-go

# ch:trace row=CF-221 spec=AGENTS.md#rules wave=none:serial test=tests/selftest.sh::install-omp doc=none:board-row prompt=none:foreman-brief evidence=tests/selftest.sh::install-omp witness=none:local-hermetic-fixture verdict=none:foreman-judges commit=none:self-referential-hash memory=none:foreman-writes
# BEGIN install-omp
say "50b. install-omp.sh gates every install on bun >= 1.4.4 and a satisfied pin re-applies to nothing (CF-221)"
# @oh-my-pi/pi-coding-agent declares engines.bun >= 1.4.4, so npm can unpack it where the binary
# can never run: the bun gate must decide BEFORE any package-manager call, and a satisfied pin
# must re-apply to zero package-manager calls and zero changed bytes (AGENTS.md rules 5 and 7).
# All fixtures are stub scripts under a mktemp root with PATH pinned to them plus /usr/bin:/bin
# (section 32's fakeroot pattern), so the arm measures the script, never the host's tools; the
# loud npm stub records any invocation in CF221_NPM_MARKER, which is the defect itself on the
# red probes. No network: nothing here reaches a registry.
cf221_tmpd=$(mktemp -d)
cf221_npm_marker="$cf221_tmpd/npm-ran"
cf221_stub_npm() {
  mkdir -p "$1"
  printf '#!/usr/bin/env bash\nprintf x >> "$CF221_NPM_MARKER"\nexit 99\n' > "$1/npm"
  chmod +x "$1/npm"
}

# RED 1 (--check): a bun BELOW the floor is refused by name, and omp is never measured. A floor
# bumped away in the script makes the bun row disappear, so the assertion cannot pass vacuously.
mkdir -p "$cf221_tmpd/oldbun"
printf '#!/usr/bin/env bash\necho 1.4.3\n' > "$cf221_tmpd/oldbun/bun"
chmod +x "$cf221_tmpd/oldbun/bun"
out=$(env -i PATH="$cf221_tmpd/oldbun:/usr/bin:/bin" CF221_NPM_MARKER="$cf221_npm_marker" \
  HOME="$cf221_tmpd/home" /bin/bash "$HERE/scripts/install-omp.sh" --check 2>&1); rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -Eq '^  FAIL  bun .*1\.4\.4' \
  && ! printf '%s\n' "$out" | grep -Eq '^  (PASS|FAIL)  omp'; then
  say "  PASS  install-omp bun floor: bun 1.4.3 -> named FAIL, exit $rc, omp never measured"
else
  say "  FAIL  install-omp bun floor: bun 1.4.3 was not refused by name (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

# RED 2 (--apply): a PATH with ONLY the core utilities the script itself bootstraps with
# (dirname/head/sort) and NO bun and NO package manager must be refused by name before anything
# is staged; the loud npm stub is not on this PATH at all, so its absent marker proves no hidden
# package-manager call happened.
mkdir -p "$cf221_tmpd/coreutils"
for cf221_tool in dirname head sort; do
  ln -s "$(command -v "$cf221_tool")" "$cf221_tmpd/coreutils/$cf221_tool"
done
out=$(env -i PATH="$cf221_tmpd/coreutils" CF221_NPM_MARKER="$cf221_npm_marker" \
  HOME="$cf221_tmpd/home2" /bin/bash "$HERE/scripts/install-omp.sh" --apply 2>&1); rc=$?
if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -Eq '^  FAIL  bun .*1\.4\.4' \
  && [ ! -e "$cf221_npm_marker" ]; then
  say "  PASS  install-omp apply gate: no bun -> named FAIL, exit $rc, package manager never ran"
else
  say "  FAIL  install-omp apply gate: applied without a floor bun or misnamed the gate (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi
rm -f "$cf221_npm_marker"

# GREEN (idempotence, AGENTS.md rule 5): a seeded pinned install satisfies --apply with the npm
# stub silent and the binary digest unchanged — run TWICE, so the second apply is the one proven.
cf221_stub_npm "$cf221_tmpd/greenbin"
printf '#!/usr/bin/env bash\necho 1.4.5\n' > "$cf221_tmpd/greenbin/bun"
chmod +x "$cf221_tmpd/greenbin/bun"
cf221_omp_dir="$cf221_tmpd/home3/omp-toolchain/node_modules/.bin"
mkdir -p "$cf221_omp_dir"
printf '#!/usr/bin/env bash\necho 18.16.0\n' > "$cf221_omp_dir/omp"
chmod +x "$cf221_omp_dir/omp"
cf221_digest_before=$(sha256sum "$cf221_omp_dir/omp" | cut -d' ' -f1)
for cf221_run in 1 2; do
  out=$(env -i PATH="$cf221_tmpd/greenbin:/usr/bin:/bin" CF221_NPM_MARKER="$cf221_npm_marker" \
    HOME="$cf221_tmpd/home3" /bin/bash "$HERE/scripts/install-omp.sh" --apply 2>&1); rc=$?
  cf221_digest_after=$(sha256sum "$cf221_omp_dir/omp" | cut -d' ' -f1)
  if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -Fq '(unchanged)' \
    && [ ! -e "$cf221_npm_marker" ] && [ "$cf221_digest_after" = "$cf221_digest_before" ]; then
    say "  PASS  install-omp idempotent apply #$cf221_run: rc 0, (unchanged), no package manager, digest ${cf221_digest_after:0:12}…"
  else
    say "  FAIL  install-omp idempotent apply #$cf221_run re-installed or changed bytes (exit $rc)"; selftest_fail
    printf '%s\n' "$out" | sed 's/^/    | /'
  fi
done
rm -rf "$cf221_tmpd"
# END install-omp

say ""
say "51. the python lint lane can go red on one unused import, and green once it is removed (CF-254)"
# CF-254: the Tier-1 lint lane takes its scope from staged file EXTENSIONS and grades
# only *.py (.gitreins/config.yaml:9-16, naming engine/guard_manager.py:2823). This arm
# pins both states of the checker that lane runs, so the finding cannot be hand-edited
# away: the red that reached the branch is verdict
# .gitreins/history/2026-11-05/0e9f844d (F401 at scripts/master_doc_fill.py:16,18,19
# and scripts/master_doc_skeleton.py:10).
#
# CF-487: every `ruff` above used to be a BARE name, so WHICH checker graded the tracked
# surface was decided by the launching shell's PATH. ruff 0.17.5 widened its DEFAULT rule
# set — I001 lands on docs/audits/cf089-census-standin.py:7:1, UP031 beside it — while
# 0.15.22 prints "All checks passed!" on the same tree, so `SELFTEST: PASS` was unreachable
# from a cron-spawned shell and a FAIL row could not be attributed to a tool. Two
# independent levers fix that: the BINARY is resolved to an absolute path and its
# `--version` must equal $ruff_pin, and the RULE SET is named explicitly so a checker whose
# defaults widen cannot move the verdict. Every row below names the version it graded, so a
# FAIL is attributable to a tool; `RUFF_BIN` overrides the binary but is refused, never
# silently swapped, when it is not the pin. Measurements and quoted output:
# docs/audits/cf487-ruff-version-pin.md
ruff_pin="0.15.22"
ruff_rules="E4,E7,E9,F"
ruff_bin=""
ruff_version=""
ruff_tried=""
ruff_candidates=()
if [ -n "${RUFF_BIN:-}" ]; then
  # An explicit override is honoured or refused — never quietly replaced by the host pin.
  ruff_candidates=("$RUFF_BIN")
else
  ruff_candidates=("${HOME:-/nonexistent}/.local/bin/ruff")
  ruff_path_hit=$(have ruff || true)
  [ -n "$ruff_path_hit" ] && ruff_candidates+=("$ruff_path_hit")
fi
for candidate in "${ruff_candidates[@]}"; do
  [ -n "$candidate" ] || continue
  if [ ! -x "$candidate" ]; then
    ruff_tried="$ruff_tried $candidate(absent-or-not-executable)"
    continue
  fi
  measured=$("$candidate" --version 2>/dev/null | head -1) || measured=""
  case "$measured" in
    "ruff $ruff_pin"*) ruff_bin=$candidate; ruff_version=$measured; break ;;
    *) ruff_tried="$ruff_tried $candidate(${measured:-no-version-output})" ;;
  esac
done
if [ -z "$ruff_bin" ]; then
  say "  FAIL  no checker at the pinned ruff $ruff_pin to grade with, so the lint lane cannot be attributed to a tool; tried:${ruff_tried:- (nothing found)}"; selftest_fail
else
  say "  PASS  pinned checker: $ruff_version at $ruff_bin (pin $ruff_pin, rules $ruff_rules)"
  tmpd=$(mktemp -d)
  # RED: an unused import is a finding the lane fails on, and it is named F401.
  printf 'import os\nprint("x")\n' > "$tmpd/one_unused.py"
  out=$("$ruff_bin" check --select "$ruff_rules" "$tmpd/one_unused.py" 2>&1); rc=$?
  if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -q 'F401'; then
    say "  PASS  one unused import -> exit $rc naming F401 ($ruff_version, rules $ruff_rules)"
  else
    say "  FAIL  one unused import did not red under $ruff_version at $ruff_bin (exit $rc)"; selftest_fail
    printf '%s\n' "$out" | sed 's/^/    | /'
  fi
  # GREEN: the same file, same checker, one line removed.
  printf 'print("x")\n' > "$tmpd/one_unused.py"
  if out=$("$ruff_bin" check --select "$ruff_rules" "$tmpd/one_unused.py" 2>&1); then
    say "  PASS  same file once the import is removed -> exit 0 ($ruff_version, rules $ruff_rules)"
  else
    say "  FAIL  the clean file still reds under $ruff_version at $ruff_bin, so the arm cannot go green"; selftest_fail
    printf '%s\n' "$out" | sed 's/^/    | /'
  fi
  # RED CONTROL (CF-487): the isort family is the class the version race actually moved, and
  # the pinned defaults do not grade it, so this control ASKS for I001 — a pin is not proof
  # the checker can still fail, only the quote below is.
  printf 'from urllib.parse import urlparse, parse_qs\nimport json\nimport os\n\nprint(json.dumps({"a": os.getcwd(), "u": str(urlparse("x")), "q": parse_qs("y")}))\n' \
    > "$tmpd/unsorted.py"
  out=$("$ruff_bin" check --select I001 --output-format=concise "$tmpd/unsorted.py" 2>&1); rc=$?
  quoted=$(printf '%s\n' "$out" | grep -m1 'I001' | sed 's/^[^ ]*:[0-9]*:[0-9]*: //' || true)
  if [ "$rc" -ne 0 ] && [ -n "$quoted" ]; then
    say "  PASS  unsorted import block -> exit $rc; quoted: $quoted ($ruff_version, --select I001)"
  else
    say "  FAIL  the unsorted-import control did not red under $ruff_version at $ruff_bin (exit $rc)"; selftest_fail
    printf '%s\n' "$out" | sed 's/^/    | /'
  fi
  # The tracked surface the lane grades must itself be clean. Concise output so a FAIL can
  # NAME the offending file:line instead of only dumping a block nobody can attribute.
  tracked=$(git -C "$HERE" ls-files '*.py')
  n_tracked=$(printf '%s\n' "$tracked" | grep -c . || true)
  out=$("$ruff_bin" check --select "$ruff_rules" --output-format=concise $tracked 2>&1); rc=$?
  if [ "$rc" -eq 0 ]; then
    say "  PASS  tracked python surface clean: $n_tracked files graded ($ruff_version, rules $ruff_rules)"
  else
    n_find=$(printf '%s\n' "$out" | grep -cE '^[^ ]+:[0-9]+:[0-9]+: ' || true)
    first=$(printf '%s\n' "$out" | grep -m1 -E '^[^ ]+:[0-9]+:[0-9]+: ' || true)
    say "  FAIL  tracked python surface is red under $ruff_version at $ruff_bin: $n_find finding(s), first ${first:-unattributed}"; selftest_fail
    printf '%s\n' "$out" | sed 's/^/    | /'
  fi
  # CF-591: the FORMATTER gate used to exist only in the Tier-1 commit guard, so a tree could
  # sit formatter-red on main (b7c367d5, drift introduced by b154d818) for a whole window
  # while hosted CI stayed green — the section graded `ruff check` only. This unnumbered arm
  # (invisible to the cf198 arms_tree census by design) runs the SAME tree-wide command the
  # guard runs (gitreins guard_manager.py::_ruff_format_command: `ruff format --check
  # --force-exclude` over the tracked *.py list), with BOTH directions: the landed tree must
  # print its "already formatted" census with exit 0, and a scratch copy of a tracked module,
  # mechanically de-formatted, must exit non-zero naming that file.
  fmt_tracked=$(git -C "$HERE" ls-files '*.py')
  n_fmt=$(printf '%s\n' "$fmt_tracked" | grep -c . || true)
  out=$("$ruff_bin" format --check --force-exclude $fmt_tracked 2>&1); rc=$?
  if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q 'already formatted'; then
    say "  PASS  tracked python surface formatter-clean: $n_fmt files already formatted ($ruff_version)"
  else
    offender=$(printf '%s\n' "$out" | grep -m1 -E 'Would reformat|unformatted' || echo unattributed)
    say "  FAIL  tracked python surface is formatter-red under $ruff_version (exit $rc), first offender: $offender"; selftest_fail
    printf '%s\n' "$out" | sed 's/^/    | /'
  fi
  # RED CONTROL: `git show` the tracked, formatted claim-vector module into the fixture dir
  # and de-format it mechanically (widen the spaces around '='), so the red is the exact
  # class the formatter exists to catch — not a hand-written bad file. The drifted copy must
  # red naming itself; the untouched copy must stay green on the same command.
  git -C "$HERE" show HEAD:tests/test_p5g37_claim_vectors.py > "$tmpd/cf591_clean.py"
  sed 's/ = /   =   /g' "$tmpd/cf591_clean.py" > "$tmpd/cf591_drifted.py"
  out=$("$ruff_bin" format --check --force-exclude "$tmpd/cf591_clean.py" 2>&1); rc=$?
  if [ "$rc" -eq 0 ]; then
    say "  PASS  untouched tracked copy stays formatter-clean -> exit 0 ($ruff_version)"
  else
    say "  FAIL  the untouched tracked copy reds under the formatter, so the arm cannot go green (exit $rc)"; selftest_fail
    printf '%s\n' "$out" | sed 's/^/    | /'
  fi
  out=$("$ruff_bin" format --check --force-exclude "$tmpd/cf591_drifted.py" 2>&1); rc=$?
  if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -qF 'cf591_drifted.py'; then
    named=$(printf '%s\n' "$out" | grep -m1 -E 'Would reformat|unformatted')
    say "  PASS  de-formatted tracked copy -> exit $rc naming it: $named ($ruff_version)"
  else
    say "  FAIL  the de-formatted control did not red naming the file under $ruff_version (exit $rc)"; selftest_fail
    printf '%s\n' "$out" | sed 's/^/    | /'
  fi
  rm -rf "$tmpd"
fi
# END python-lint

# BEGIN master-doc-selection
say "52. master-doc fills converge on runner-owned status without network (CF-257)"
tmpd=$(mktemp -d)
if python3 - "$HERE/scripts/master_doc_fill.py" "$tmpd" <<'PY'
import importlib.util
import re
import subprocess
import sys
from pathlib import Path
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("master_doc_fill", sys.argv[1])
runner = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runner)
root = Path(sys.argv[2])
master = root / "master"
master.mkdir()
source = root / "fixture.py"
source.write_text("# local fixture source\n")
runner.STATE = root / "state.jsonl"
runner.REPO_ROOT = root
text = (
    "# Fixture module\n\n"
    f"| Path | `{source}` |\n"
    "| Status | **RED — no verification recorded** |\n\n"
    "## Source\n"
    "The source is at fixture.py:1.\n"
    + "Local fixture evidence stays unchanged.\n" * 12
    + "\n## Unverified work\nRED — no verification recorded\n"
)
first = master / "01-first.md"
second = master / "02-second.md"
first.write_text(text)
second.write_text(text)
# Give the index a Path row too: its name must still exclude it, even with --force.
(master / "00-INDEX.md").write_text(text)
(master / "03-not-a-module.md").write_text("# Notes\n| Status | **RED** |\n")
# CF-257: every module filled before 2026-11-05 carries a `VERIFIED — ` Status row from the
# earlier accepted-output writer (37 of them on the real tree), and one module carries the bare
# `**VERIFIED**` form. The template's RED string stays in their bodies, exactly as a real fill
# leaves it — so a selector that tests the body re-fills documents it already completed.
for name, row in (
    ("04-verified.md", "**VERIFIED — 2 sections, 1 locator, fixture-api, 2026-11-05 UTC**"),
    ("05-bare-verified.md", "**VERIFIED**"),
):
    (master / name).write_text(
        text.replace("| Status | **RED — no verification recorded** |", f"| Status | {row} |")
    )

# Exercise BOTH accepted-output writers using only local stubs, never provider calls.
with patch.object(runner, "call", return_value=(text, 0.0)):
    assert runner.fill_one(first, "fixture-api")[1] == "filled"
with patch("subprocess.run", return_value=subprocess.CompletedProcess([], 0)):
    assert runner.fill_one_hermes(second, "fixture-hermes", "fixture-model")[1] == "filled"
for md, provider in ((first, "fixture-api"), (second, "fixture-hermes")):
    filled = md.read_text()
    counts = runner.census(filled)
    assert counts["h2"] == 2 and counts["locators"] == 1
    status = runner.STATUS_ROW.findall(filled)
    assert len(status) == 1
    assert status[0].startswith(
        f"**{runner.FILLED_MARKER}{counts['h2']} sections, "
        f"{counts['locators']} locators, {provider}, "
    )
    assert re.search(r", \d{4}-\d{2}-\d{2} UTC\*\*$", status[0])
    assert "RED — no verification recorded" in filled  # unresolved body stays RED

# A missing status row must be refused, not silently recorded as a successful fill.
bad = text.replace("| Status | **RED — no verification recorded** |\n", "")
with patch.object(runner, "call", return_value=(bad, 0.0)):
    assert runner.fill_one(first, "fixture-api")[1] == "rejected"
assert runner.STATUS_ROW.findall(first.read_text())[0].startswith("**" + runner.FILLED_MARKER)
with patch("subprocess.run", side_effect=lambda *a, **k: (
    second.write_text(bad), subprocess.CompletedProcess([], 0)
)[1]):
    before = second.read_bytes()
    assert runner.fill_one_hermes(second, "fixture-hermes", "fixture-model")[1] == "rejected"
    assert second.read_bytes() == before

(root / "filled-first.md").write_bytes(first.read_bytes())
first.write_text(text)  # selection starts with exactly one unfinished module
print("  PASS  both fill writers stamp census/provider/UTC; missing status is rejected")
PY
then
  say "  PASS  local writer fixtures completed without provider calls"
else
  say "  FAIL  runner-owned status writer fixture"; selftest_fail
fi
out=$(CF_MASTER_DIR="$tmpd/master" python3 "$HERE/scripts/master_doc_fill.py" --dry-run 2>&1); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q '^todo=1 ' \
  && [ "$(printf '%s\n' "$out" | grep -c '^candidate ')" = 1 ] \
  && printf '%s\n' "$out" | grep -Fxq 'candidate 01-first.md' \
  && printf '%s\n' "$out" | grep -Fxq 'skip 00-INDEX.md index' \
  && printf '%s\n' "$out" | grep -Fxq 'skip 03-not-a-module.md no path field'; then
  say "  PASS  RED module selected, index and missing-Path document skipped"
  printf '%s\n' "$out"
else
  say "  FAIL  RED/index/Path selection (exit $rc)"; selftest_fail
  printf '%s\n' "$out"
fi
# CF-257 regression: a module whose single Status row starts with `**VERIFIED — ` — or with the
# bare `**VERIFIED**` — is complete. On the pre-fix selector both were candidates, so every run
# re-filled the 37 modules the older writer had already verified and the program never converged.
marker_leaks=
for name in 04-verified.md 05-bare-verified.md; do
  printf '%s\n' "$out" | grep -Fxq "candidate $name" && marker_leaks="$marker_leaks $name"
done
if [ -z "$marker_leaks" ]; then
  say "  PASS  VERIFIED and bare VERIFIED Status rows are complete, never candidates"
else
  say "  FAIL  a completed module is still selected:$marker_leaks"; selftest_fail
fi
cp "$tmpd/filled-first.md" "$tmpd/master/01-first.md"
# Negative control: the old body-string selector would select BOTH filled modules.
if [ "$(grep -l 'RED — no verification recorded' "$tmpd/master"/0[12]-*.md | wc -l)" -eq 2 ]; then
  say "  PASS  old selector would wrongly refill both completed modules"
else
  say "  FAIL  negative control no longer distinguishes the old selector"; selftest_fail
fi
before=$(sha256sum "$tmpd/master/"*.md)
for pass in 1 2; do
  out=$(CF_MASTER_DIR="$tmpd/master" python3 "$HERE/scripts/master_doc_fill.py" --dry-run 2>&1); rc=$?
  after=$(sha256sum "$tmpd/master/"*.md)
  if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q '^todo=0 ' \
    && ! printf '%s\n' "$out" | grep -q '^candidate ' && [ "$before" = "$after" ]; then
    say "  PASS  filled run $pass: todo=0 exit=0 sha256sum unchanged"
    printf '%s\n' "$out" | grep '^todo='
  else
    say "  FAIL  filled run $pass did not converge or changed fixture bytes (exit $rc)"; selftest_fail
    printf '%s\n' "$out"
  fi
done
out=$(CF_MASTER_DIR="$tmpd/master" python3 "$HERE/scripts/master_doc_fill.py" --dry-run --force 2>&1); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q '^todo=4 ' \
  && [ "$(printf '%s\n' "$out" | grep -c '^candidate ')" = 4 ] \
  && printf '%s\n' "$out" | grep -Fxq 'candidate 01-first.md' \
  && printf '%s\n' "$out" | grep -Fxq 'candidate 02-second.md' \
  && printf '%s\n' "$out" | grep -Fxq 'candidate 04-verified.md' \
  && printf '%s\n' "$out" | grep -Fxq 'candidate 05-bare-verified.md' \
  && ! printf '%s\n' "$out" | grep -Fxq 'candidate 00-INDEX.md' \
  && ! printf '%s\n' "$out" | grep -Fxq 'candidate 03-not-a-module.md'; then
  say "  PASS  --force selects all four modules, VERIFIED ones included, never the non-modules"
else
  say "  FAIL  --force selection (exit $rc)"; selftest_fail
  printf '%s\n' "$out"
fi
rm -rf "$tmpd"
# CF-374: the checker's default root was the literal "docs/master", which the Apollo re-arrange
# removed from the tree, so its glob matched nothing and one run printed "0 module(s): 0 VERIFIED,
# 0 error(s)" together with "MASTER-DOC: PASS". A gate whose empty case is green cannot catch the
# locator/FACT drift it exists for. The three arms below pin the fixed behaviour, each of them a
# that-command-succeeds assertion so this block can go red rather than print a shape.
# Part of section 52: no new numbered section and no census change (arms_tree stays 55), like the
# CF-230 block in section 12. A numbered section would force a docs/ACCEPTANCE-PLAN.md mapping row
# and the prose arm count with it (docs/audits/cf198-section-mapping.sh), and this row may not
# touch docs/.
# BEGIN master-doc-reachability
say "  section 52 reachability (CF-374): the checker resolves its root and refuses a zero-module pass"
tmpd=$(mktemp -d)
# arm 1: no candidate root exists -> one named FAIL per candidate tried, non-zero, never PASS.
mkdir -p "$tmpd/bare"
out=$(env -u CF_MASTER_DIR python3 "$HERE/scripts/master_doc_check.py" --repo "$tmpd/bare" 2>&1); rc=$?
if [ "$rc" -ne 0 ] \
  && printf '%s\n' "$out" | grep -q '^   FAIL  no master doc root at .*docs/master$' \
  && printf '%s\n' "$out" | grep -q '^   FAIL  no master doc root at .*docs/handbook/appendices/units$' \
  && ! printf '%s\n' "$out" | grep -q 'MASTER-DOC: PASS'; then
  say "  PASS  absent root -> exit $rc, both candidate roots named, no PASS"
else
  say "  FAIL  absent root was not a named refusal (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi
# arm 2: a root that really holds one module still counts it, and can still pass. The module is
# built from the shipped shape: the eight required headings, the `| Status | **VERIFIED ...**` row,
# three locators that resolve inside the fixture repository, and one ledger fact it may cite.
fixture="$tmpd/one/docs/handbook/appendices/units"
mkdir -p "$fixture"
printf '# fixture source line one\n# fixture source line two\n# fixture source line three\n' \
  > "$tmpd/one/fixture_source.py"
cat > "$fixture/01-fixture.md" <<'MD'
# 01. fixture_source.py

| Field | Value |
|---|---|
| Path | `fixture_source.py` |
| Status | **VERIFIED - three locators and one ledger fact, measured on the fixture repo** |

## 1. Purpose and why it matters

The fixture module exists so the gate can be shown counting one real module rather than none.
It cites `fixture_source.py:1`, `fixture_source.py:2` and `fixture_source.py:3`.

## 2. Dependencies and library contracts

Standard library only; the fixture source is a three-line file the checker reads back.

## 3. Verification

The fixture was checked with the gate under test and cites `fact: FACT-01` from its ledger.

## 4. Metrics emitted

No metric is emitted; the only output is the gate summary line and its verdict.

## 5. Log lines it can generate

No levelled log line is generated; the module surface is the checker summary itself.

## 6. Failure modes

A missing section, a locator past the end of the fixture source, or an absent ledger fact reds.

## 7. Environment and settings it reads

No environment variable is read; the root is resolved from the repository argument.

## 8. Evidence of record

Every claim above comes from re-running the gate on this fixture directory, not a commit message.
MD
printf '| id | claim | how measured | measured at | confidence |\n|---|---|---|---|---|\n| FACT-01 | The fixture ledger carries exactly one fact | this file | 2026-11-06 | measured |\n' \
  > "$fixture/_facts.md"
out=$(env -u CF_MASTER_DIR python3 "$HERE/scripts/master_doc_check.py" --repo "$tmpd/one" 2>&1); rc=$?
if [ "$rc" -eq 0 ] \
  && printf '%s\n' "$out" | grep -q '^1 module(s): 1 VERIFIED' \
  && ! printf '%s\n' "$out" | grep -q '0 module(s)' \
  && printf '%s\n' "$out" | grep -q 'MASTER-DOC: PASS'; then
  say "  PASS  one-module root -> exit 0, summary reads 1 module(s)"
else
  say "  FAIL  one-module root did not count one module (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi
# arm 3: the red-proof for the vacuous case. The root exists, so resolution succeeds, but it holds
# no NN-*.md module: that must be a named FAIL against the resolved root, not a clean PASS.
mkdir -p "$tmpd/empty"
out=$(python3 "$HERE/scripts/master_doc_check.py" "$tmpd/empty" 2>&1); rc=$?
if [ "$rc" -ne 0 ] \
  && printf '%s\n' "$out" | grep -q '^   FAIL  no module files (NN-\*.md) in the resolved root:' \
  && printf '%s\n' "$out" | grep -Fq "$tmpd/empty" \
  && printf '%s\n' "$out" | grep -q '^0 module(s):' \
  && ! printf '%s\n' "$out" | grep -q 'MASTER-DOC: PASS'; then
  say "  PASS  zero-module root -> exit $rc, FAIL names the root, 0 module(s), no PASS"
else
  say "  FAIL  zero-module root still reported itself healthy (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi
rm -rf "$tmpd"
# END master-doc-reachability
# CF-585: grade the actual checkout, not just the fixtures above. Keep the red control
# on a scratch copy of the same ledger; the source repository remains the locator base.
# This is part of section 52, so the numbered-section and arm census does not change.
master_doc_live_check() {
  (cd "$HERE" && env -u CF_MASTER_DIR python3 "$HERE/scripts/master_doc_check.py" "$@")
}
say "  section 52 live ledger (CF-585): real checkout and broken-locator control"
tmpd=$(mktemp -d)
master_doc_live_check > "$tmpd/live.out" 2>&1; rc=$?
if [ "$rc" -eq 0 ] && grep -Eq '^[1-9][0-9]* module\(s\): .* 0 error\(s\)' "$tmpd/live.out" \
  && grep -Fxq 'MASTER-DOC: PASS' "$tmpd/live.out"; then
  say "  PASS  live document ledger — nonempty, zero errors (exit $rc)"
else
  say "  FAIL  live document ledger (exit $rc)"; selftest_fail cf585-live-ledger
  sed 's/^/    | /' "$tmpd/live.out"
fi
mkdir -p "$tmpd/units"
cp "$HERE"/docs/handbook/appendices/units/*.md "$tmpd/units/"
printf '\nCF-585 seeded missing locator: `cf585-nonexistent-locator.py:1`\n' >> "$tmpd/units/08-scripts-check-scan-scope-py.md"
master_doc_live_check "$tmpd/units" > "$tmpd/red.out" 2>&1; rc=$?
if [ "$rc" -ne 0 ] \
  && grep -Fq 'FAIL  locator names no file: cf585-nonexistent-locator.py:1' "$tmpd/red.out" \
  && grep -Fxq 'MASTER-DOC: FAIL' "$tmpd/red.out"; then
  say "  PASS  live-ledger scratch copy refuses seeded broken locator (exit $rc)"
else
  say "  FAIL  live-ledger broken-locator control (exit $rc)"; selftest_fail cf585-broken-locator
  sed 's/^/    | /' "$tmpd/red.out"
fi
rm -rf "$tmpd"
# END master-doc-selection

# CF-311: existence was never correspondence. The gate asked "is FACT-09 in the ledger?" and never
# "is this sentence standing on FACT-09?", so a draft that cited FACT-09/FACT-10 one line off its real
# anchors passed. The arms below grade the new rule both ways on the SAME two fixtures: the
# contradicting citation is refused by this tree and PASSES the pre-fix checker (the red control), the
# matching citation passes on its own sentence rather than the paragraph widening, and the optional
# ledger anchor is honoured when valid and refused when it points past EOF.
# Part of section 52: an unnumbered block (no census change, no docs/ACCEPTANCE-PLAN.md row), like the
# CF-230 and CF-374 blocks above.
# BEGIN master-doc-correspondence
say "  section 52 correspondence (CF-311): a cited FACT-nn must be the fact its sentence stands on"
tmpd=$(mktemp -d)
# The two §3 bodies. The difference between them is the whole row: the first sentence is about the
# board and about a row closing, the second is about a scheduler cooldown and a roster rebuild, and it
# cites FACT-10, whose claim shares no content word with it.
printf '\nThe board store is append-only, one JSON object per line (fact: FACT-09).\nA row closes only with a re-runnable command in its evidence, never a commit message (fact: FACT-10).\nThe fixture source is three lines long `fixture_source.py:1`, `fixture_source.py:2` and `fixture_source.py:3`.\n' \
  > "$tmpd/body-green.md"
printf '\nThe scheduler refuses a lane whose cooldown window is still open (fact: FACT-10).\n' \
  > "$tmpd/body-contra.md"
# The module: the shipped eight-heading shape with three resolving locators and the VERIFIED stamp, so
# nothing except the CF-311 rule can red it.
mkmodule() {
  out=$1
  body=$2
  cat > "$out" <<'MD'
# 01. fixture_source.py

| Field | Value |
|---|---|
| Path | `fixture_source.py` |
| Status | **VERIFIED - three locators and two ledger facts, measured on the fixture repo** |

## 1. Purpose and why it matters

The fixture module exists so the correspondence rule can be graded on a real module rather than on a
sentence. It cites `fixture_source.py:1`, `fixture_source.py:2` and `fixture_source.py:3`.

## 2. Dependencies and library contracts

Standard library only; the fixture source is a three-line file the checker reads back.

## 3. Verification
MD
  cat "$body" >> "$out"
  cat >> "$out" <<'MD'

## 4. Metrics emitted

No metric is emitted; the only output is the gate summary line and its verdict.

## 5. Log lines it can generate

No levelled log line is generated; the module surface is the checker summary itself.

## 6. Failure modes

A missing section, a locator past the end of the fixture source, or an absent ledger fact reds.

## 7. Environment and settings it reads

No environment variable is read; the root is resolved from the repository argument.

## 8. Evidence of record

Every claim above comes from re-running the gate on this fixture directory, not a commit message.
MD
}
# The ledger: five original columns plus the optional CF-311 anchor column, empty unless given.
mkledger() {
  out=$1
  a9=$2
  a10=$3
  cat > "$out" <<MD
| id | claim | how measured | measured at | confidence | anchor |
|---|---|---|---|---|---|
| FACT-09 | The board is .coding-hermes/board/tasks.jsonl, append-only, one JSON object per line | AGENTS.md "The board" | 2026-11-06 | measured | $a9 |
| FACT-10 | A row closes only with a re-runnable command in its evidence, never a commit message | AGENTS.md rule 3 | 2026-11-06 | measured | $a10 |
MD
}
mkfixture() {
  d="$tmpd/$1"
  mkdir -p "$d/docs/handbook/appendices/units"
  printf '# fixture source line one\n# fixture source line two\n# fixture source line three\n' \
    > "$d/fixture_source.py"
  mkledger "$d/docs/handbook/appendices/units/_facts.md" "$3" "$4"
  mkmodule "$d/docs/handbook/appendices/units/01-fixture.md" "$2"
}
mkfixture green "$tmpd/body-green.md" "" ""
mkfixture contra "$tmpd/body-contra.md" "" ""
mkfixture anchor-ok "$tmpd/body-contra.md" "" "fixture_source.py:3"
mkfixture anchor-bad "$tmpd/body-green.md" "fixture_source.py:99" ""
# arm 1: a sentence that really does stand on the fact passes, and passes on its own sentence — the
# paragraph widening must not be what carried it.
out=$(env -u CF_MASTER_DIR python3 "$HERE/scripts/master_doc_check.py" --repo "$tmpd/green" 2>&1); rc=$?
if [ "$rc" -eq 0 ] \
  && printf '%s\n' "$out" | grep -q '^1 module(s): 1 VERIFIED' \
  && printf '%s\n' "$out" | grep -q 'MASTER-DOC: PASS' \
  && ! printf '%s\n' "$out" | grep -q 'matched on their paragraph'; then
  say "  PASS  matching citations -> exit 0, PASS, no paragraph borrowing"
else
  say "  FAIL  matching citations did not pass on their own sentence (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi
# arm 2: the same module citing a fact its sentence does not stand on is refused, and the refusal
# names the citation and the line it sits on.
out=$(env -u CF_MASTER_DIR python3 "$HERE/scripts/master_doc_check.py" --repo "$tmpd/contra" 2>&1); rc=$?
if [ "$rc" -ne 0 ] \
  && printf '%s\n' "$out" | grep -q '^   FAIL  fact: FACT-10 (line [0-9]*) does not match the ledger claim' \
  && ! printf '%s\n' "$out" | grep -q 'MASTER-DOC: PASS'; then
  say "  PASS  contradicting citation -> exit $rc, FAIL names FACT-10 and its line, no PASS"
else
  say "  FAIL  a contradicting citation was accepted (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi
# arm 3: the red control for arm 2. The pre-fix checker (ac695b30, before this row) must PASS the very
# fixture arm 2 refuses — otherwise the arm grades the fixture, not the fix.
prefix="$tmpd/prefix_master_doc_check.py"
if git -C "$HERE" show ac695b30:scripts/master_doc_check.py > "$prefix" 2>/dev/null; then
  pout=$(env -u CF_MASTER_DIR python3 "$prefix" --repo "$tmpd/contra" 2>&1); prc=$?
  if [ "$prc" -eq 0 ] && printf '%s\n' "$pout" | grep -q 'MASTER-DOC: PASS'; then
    say "  PASS  CF-311 red control: pre-fix ac695b30 PASSes the contradicting fixture (exit 0) — the arm is falsifiable"
  else
    say "  FAIL  pre-fix checker already refused the contradicting fixture (exit $prc)"; selftest_fail
    printf '%s\n' "$pout" | sed 's/^/    | /'
  fi
else
  say "  FAIL  CF-311 pre-fix source unavailable (git show ac695b30:scripts/master_doc_check.py)"; selftest_fail
fi
# arm 4: the optional anchor is what AC1's second half buys — a fact whose row carries a resolving
# anchor is accepted on that anchor even when the sentence words it differently, and the summary says
# so instead of passing silently.
out=$(env -u CF_MASTER_DIR python3 "$HERE/scripts/master_doc_check.py" --repo "$tmpd/anchor-ok" 2>&1); rc=$?
if [ "$rc" -eq 0 ] \
  && printf '%s\n' "$out" | grep -q '^correspondence: 0 citation(s) matched on their paragraph, 1 on a ledger anchor$' \
  && printf '%s\n' "$out" | grep -q 'MASTER-DOC: PASS'; then
  say "  PASS  contradicting sentence + valid ledger anchor -> exit 0, counted as anchor-backed"
else
  say "  FAIL  a valid ledger anchor did not carry the citation (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi
# arm 5: an anchor that points past the end of its file is a refusal against _facts.md, not a pass.
out=$(env -u CF_MASTER_DIR python3 "$HERE/scripts/master_doc_check.py" --repo "$tmpd/anchor-bad" 2>&1); rc=$?
if [ "$rc" -ne 0 ] \
  && printf '%s\n' "$out" | grep -q '^   FAIL  _facts.md FACT-09 anchor past EOF: fixture_source.py:99 (file has 3 lines)$' \
  && ! printf '%s\n' "$out" | grep -q 'MASTER-DOC: PASS'; then
  say "  PASS  anchor past EOF -> exit $rc, FAIL names FACT-09 and the anchor"
else
  say "  FAIL  an anchor past EOF was accepted (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi
rm -rf "$tmpd"
# END master-doc-correspondence

# CF-051: `--agent` is a REUSE, not a claim. Pre-fix, a supplied id was reported as reused without
# any check, so a nonexistent agent produced
#   PASS  spawn — reusing ghost-agent
# and work proceeded into staging; the operator only learned the truth from an unrelated
# downstream failure. Three arms share one PATH stub (no network, no real bunker): INFO_FAIL=1
# for the red arm, 0 for the green control, and the pre-fix revision re-run against the same
# fixture so the check keeps a demonstrable red. Every assertion names its row.
say "53. node-create refuses a --agent that does not exist, before any staging (CF-051)"
tmpd=$(mktemp -d)
mkdir -p "$tmpd/scripts/harness" "$tmpd/bin"
staged=$(bash "$HERE/scripts/node-create.sh" --staged-files); staged_rc=$?
if [ "$staged_rc" -eq 0 ]; then
  while IFS= read -r file; do
    cp "$HERE/scripts/$file" "$tmpd/scripts/$file" || selftest_fail
  done <<< "$staged"
else
  say "  FAIL  CF-051 fixture cannot stage the tree (manifest exit $staged_rc)"; selftest_fail
fi
cp "$HERE/scripts/node-create.sh" "$tmpd/scripts/" || selftest_fail
printf '#!/usr/bin/env bash\nexit 0\n' > "$tmpd/scripts/verify-node.sh"
chmod +x "$tmpd/scripts/verify-node.sh"
cat > "$tmpd/bin/bunker" <<'EOF'
#!/usr/bin/env bash
case "$1" in
  info)
    printf 'info %s\n' "${2:-}" >> "${FIXTURE_LOG:?}"
    [ "${FIXTURE_INFO_FAIL:-0}" = 0 ] || { echo "agent ${2:-}: no such agent" >&2; exit 1; }
    ;;
  spawn|cp|exec) printf '%s\n' "$*" >> "${FIXTURE_LOG:?}" ;;
  *) echo 'unexpected bunker command' >&2; exit 99 ;;
esac
EOF
chmod +x "$tmpd/bin/bunker"
# The stub records every invocation to FIXTURE_LOG, so a staging call is countable, not inferred.
cf051_run() {  # cf051_run <node-create path> <info-fails 0|1> <log>
  : > "$3"
  env -i HOME="$tmpd/control-home" PATH="$tmpd/bin:/usr/bin:/bin" BUNKER_SERVER=fixture-server \
    CRIER_URL=http://fixture.invalid:8767 NODE_DISK_FLOOR=1 \
    FIXTURE_INFO_FAIL="$2" FIXTURE_LOG="$3" \
    /bin/bash "$1" --project fixture --agent ghost-agent 2>&1
}
missing_row='  FAIL  agent — ghost-agent not found on fixture-server — spawn it (drop --agent) or pass an existing agent id'
reuse_row='  PASS  spawn — reusing ghost-agent'
# ARM 1 (red): the id does not exist -> one named FAIL naming id and remedy, exit 1, no staging.
out=$(cf051_run "$tmpd/scripts/node-create.sh" 1 "$tmpd/red.log"); rc=$?
if [ "$rc" -eq 1 ] \
  && [ "$(printf '%s\n' "$out" | grep -Fxc -- "$missing_row")" = 1 ] \
  && ! printf '%s\n' "$out" | grep -Fq -- "$reuse_row" \
  && grep -aFq 'info ghost-agent' "$tmpd/red.log" \
  && ! grep -aEq '^(spawn|cp|exec)( |$)' "$tmpd/red.log" \
  && ! printf '%s\n' "$out" | grep -Eq 'unbound variable|^unexpected bunker command|line [0-9]+:'; then
  say "  PASS  missing --agent -> named FAIL agent, exit $rc, info probed, zero staging calls"
else
  say "  FAIL  missing --agent was not refused before staging (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
  sed 's/^/    log| /' "$tmpd/red.log"
fi
# ARM 2 (green control): the id exists -> the reuse row prints and staging is reached, so the new
# check is a real test, not a blanket refusal of --agent.
out=$(cf051_run "$tmpd/scripts/node-create.sh" 0 "$tmpd/green.log"); rc=$?
if [ "$rc" -eq 0 ] \
  && [ "$(printf '%s\n' "$out" | grep -Fxc -- "$reuse_row")" = 1 ] \
  && ! printf '%s\n' "$out" | grep -Eq '^  FAIL  ' \
  && [ "$(grep -acE '^(spawn|cp|exec)( |$)' "$tmpd/green.log")" -gt 0 ] \
  && printf '%s\n' "$out" | grep -Fq 'NODE CREATED: ghost-agent'; then
  say "  PASS  existing --agent -> reuse row printed, staging reached, node created (exit $rc)"
else
  say "  FAIL  existing --agent was refused or never reached staging (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi
# ARM 3 (pre-fix control): the same fixture against the revision the row was raised on must still
# print the false PASS and stage into the absent agent, or this section proves nothing.
mkdir -p "$tmpd/before"
cp -a "$tmpd/scripts/." "$tmpd/before/" 2>/dev/null
# Pair the pre-fix node-create.sh with the project-node.sh of the SAME revision: the staging
# manifest validator reads project-node.sh's $HERE references, and the current one now names
# node_gateway_auth.py (CF-150), which the pre-fix manifest does not stage — mixing revisions
# would fail the control for the wrong reason.
git -C "$HERE" show 943ef98:scripts/project-node.sh > "$tmpd/before/project-node.sh" 2>/dev/null || true
if git -C "$HERE" show 943ef98:scripts/node-create.sh > "$tmpd/before/node-create.sh" 2>/dev/null; then
  out=$(cf051_run "$tmpd/before/node-create.sh" 1 "$tmpd/before.log"); rc=$?
  if [ "$rc" -eq 0 ] \
    && printf '%s\n' "$out" | grep -Fxq -- "$reuse_row" \
    && [ "$(grep -acE '^(spawn|cp|exec)( |$)' "$tmpd/before.log")" -gt 0 ] \
    && ! printf '%s\n' "$out" | grep -Fq -- "$missing_row"; then
    say "  PASS  pre-fix revision reports the false reuse row and stages anyway (fixture detects CF-051)"
  else
    say "  FAIL  pre-fix control did not reproduce the false reuse (exit $rc)"; selftest_fail
    printf '%s\n' "$out" | sed 's/^/    | /'
  fi
else
  say "  FAIL  pre-fix source unavailable (git show 943ef98:scripts/node-create.sh)"
  selftest_fail
fi
rm -rf "$tmpd"
# END cf051-agent-reuse

say "54. the bus worker decodes the wire directive member, and the pre-fix revision cannot (CF-354)"
# specs/ENVELOPE.md sends the directive as `text_b64`; this repo's node read only `text`, so every
# dispatch the scheduler actually sent was refused HERE with the `brief` row, and the fleet only
# worked because a dispatcher outside this repository decodes the member. The fixture asserts what
# the HARNESS RECEIVED, not what the worker said it would do: five arms, three of them the failure
# path, so a green here can go red. No network, no credential, everything under one mktemp -d.
cf354=$(mktemp -d)
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_bus_dispatch_encoding.py" \
     >"$cf354/out" 2>&1; then
  say "  PASS  text_b64 decoded to the harness bytes, legacy text still runs, corrupt text_b64 / absent instruction / base64 digest each refused"
else
  say "  FAIL  the dispatch encoding on the receiving side (tests/test_bus_dispatch_encoding.py)"
  selftest_fail
  sed 's/^/    | /' "$cf354/out"
fi
# ARM (red control): the SAME fixture against the revision this row was raised on. It must refuse
# the text_b64 dispatch with the named `brief` row — pointed at the fixed worker the control fails,
# so it discriminates rather than merely passing.
if git -C "$HERE" show 5b11bdc:scripts/node-bus-worker.py > "$cf354/node-bus-worker.py" 2>/dev/null; then
  if CF_BUS_WORKER_SOURCE="$cf354/node-bus-worker.py" CF_BUS_DISPATCH_PREFIX_CONTROL=1 \
       PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_bus_dispatch_encoding.py" \
       >"$cf354/prefix" 2>&1; then
    say "  PASS  pre-fix 5b11bdc refuses the text_b64 dispatch with the brief row (fixture detects CF-354)"
  else
    say "  FAIL  pre-fix control did not reproduce the brief refusal on a text_b64 dispatch"
    selftest_fail
    sed 's/^/    | /' "$cf354/prefix"
  fi
else
  say "  FAIL  pre-fix source unavailable (git show 5b11bdc:scripts/node-bus-worker.py)"
  selftest_fail
fi
rm -rf "$cf354"

# ch:trace row=CF-150 spec=specs/NODE.md#layer-20 test=tests/selftest.sh::gateway-basic-auth doc=docs/OPERATIONS.md prompt=none:worker-brief evidence=tests/selftest.sh::gateway-basic-auth witness=none:local-fixture verdict=none:foreman-verifies commit=none:self-referential-hash memory=none:foreman-owns
# BEGIN gateway-basic-auth
say "55. the create path stages dashboard.basic_auth before the adapter, and the gate still refuses without it (CF-150)"
# Layer 20 asks the Hermes adapter to start a PUBLIC bind; the adapter refuses that bind unless
# ~/.hermes/config.yaml parses to a non-empty dashboard.basic_auth, and NOTHING in the create path
# wrote it — so a freshly created node could never reach NODE: PASS (CF-150). The arms below are
# offline and touch no real HOME: one mktemp -d holds the stub bin, three node homes that start
# exactly where a fresh node starts, and a copy of the staged entry point.
#   staged  node-create.sh stages the producer that writes the block
#   A       the adapter still REFUSES a config without the block, and never starts serve
#   B       project-node.sh --apply --layers 20 stages a non-empty block and a mode-600 file,
#           and never prints the secret
#   C       the adapter in that staged home no longer prints the refusal: gateway_start PASSes
#   D       a dashboard block the producer cannot reconcile is a FAIL row the parent counts
cf150=$(mktemp -d)
cf150_python=$(command -v python3)
if python3 - "$cf150" <<'PY'
import sys
from pathlib import Path

root = Path(sys.argv[1])
(root / "bin").mkdir()
# The same stub surface section 10 (CF-071) measured: a python inside the pin's range, a venv
# hermes that reports the pin and records its own launch, an ss that sees no listener (so the
# adapter takes the start-the-gateway branch), and a curl that answers 200.
stubs = {
    "python": '#!/usr/bin/env bash\nif [ "$1" = --version ]; then echo \'Python 3.12.3\'; exit 0; fi\nexec "${CF150_PY:?}" "$@"\n',
    "hermes": '#!/usr/bin/env bash\nif [ "$1" = --version ]; then echo \'hermes 0.19.0\'; exit 0; fi\n[ "$*" = \'serve --host 0.0.0.0 --port 10800 --skip-build\' ] || exit 99\nprintf \'%s\\n\' \'serve launch reached\' > "${CF150_FIXTURE:?}/launch"\n',
    "ss": "#!/usr/bin/env bash\nexit 1\n",
    "nohup": '#!/usr/bin/env bash\nexec "$@"\n',
    "sleep": '#!/usr/bin/env bash\nfor ((i=0; i<100; i++)); do\n  [ ! -f "${CF150_FIXTURE:?}/launch" ] || exit 0\n  /bin/sleep 0.01\ndone\nexit 1\n',
    "curl": '#!/usr/bin/env bash\nprintf \'%s\' "${CF150_HTTP_CODE:?}"\n',
}
for name, text in stubs.items():
    path = root / "bin" / name
    path.write_text(text)
    path.chmod(0o755)
# A node home as a fresh node has it: a config with NO dashboard block (or one the producer must
# refuse), and the adapter's venv already at the pin — so --apply never reaches pip, no network.
for name, config in (
    ("refused-home", "model: {}\n"),
    ("staged-home", "model: {}\n"),
    ("conflict-home", "dashboard:\n  theme: dark\n"),
    ("listening-home", "model: {}\n"),
):
    home = root / name
    (home / ".hermes").mkdir(parents=True)
    (home / "hermes-venv/bin").mkdir(parents=True)
    (home / ".hermes/config.yaml").write_text(config)
    (home / "hermes-venv/bin/hermes").symlink_to(root / "bin/hermes")
    (home / "hermes-venv/bin/python").symlink_to(root / "bin/python")
# CF-192: a listener that this adapter did NOT start. The adapter's occupied-port branch greps
# `ss -tln` for ":<port> ", so this stub answers with a real LISTEN line (the shared `ss` above
# exits 1 and keeps every other arm on the not-listening path).
listen = root / "listen-bin"
listen.mkdir()
(listen / "ss").write_text(
    "#!/usr/bin/env bash\n"
    "printf '%s\\n' 'LISTEN 0 128 0.0.0.0:10800 0.0.0.0:*'\n"
    "exit 0\n"
)
(listen / "ss").chmod(0o755)
# The adapter's last counting row is inference_key. This home carries a dummy key (existence is all
# the row reads, the value is never used) so the ONLY row that can fail it is the port gate — that
# is what makes the pre-fix run reproduce the row's claim literally: PASS on a no-auth public bind.
(root / "listening-home/.hermes/.env").write_text("FIXTURE_API_KEY=fixture-not-a-key\n")
# The staged entry point, with a stub adapter: arm B proves the STAGING step, not the install
# ladder the adapter already owns.
tree = root / "tree/scripts"
(tree / "harness").mkdir(parents=True)
(tree / "harness/install-hermes.sh").write_text(
    '#!/usr/bin/env bash\n. "$(dirname "$0")/../lib.sh"\n'
    'ok "stub" "adapter reached"\nexit 0\n'
)
(tree / "harness/install-hermes.sh").chmod(0o755)
PY
then
  cf150_env() {  # cf150_env <home> <command...>
    rm -f "$cf150/launch"
    # CF150_BIN_PREFIX (optional) puts a stub dir ahead of the shared one — arm E uses it to swap
    # in the listening `ss` while every shared stub (python, hermes, curl, sleep) still resolves.
    env -i PATH="${CF150_BIN_PREFIX:+$CF150_BIN_PREFIX:}$cf150/bin:/usr/local/bin:/usr/bin:/bin" HOME="$1" \
      HERMES_PYTHON_BIN="$cf150/bin/python" HERMES_PIN=0.19.0 NODE_GATEWAY_PORT=10800 \
      CF150_PY="$cf150_python" CF150_FIXTURE="$cf150" CF150_HTTP_CODE=200 \
      NODE_PROJECT=fixture "${@:2}"
  }
  cp "$HERE/scripts/project-node.sh" "$HERE/scripts/lib.sh" "$HERE/scripts/disk_floor.py" \
     "$HERE/scripts/node_gateway_auth.py" "$cf150/tree/scripts/" || selftest_fail

  # ARM staged: the file the entry point runs is actually staged by node-create.sh. The manifest
  # validator derives that from project-node.sh's own $HERE references, so dropping
  # node_gateway_auth.py from the manifest turns this red.
  cf150_staged=$(bash "$HERE/scripts/node-create.sh" --staged-files 2>&1); cf150_staged_rc=$?
  if [ "$cf150_staged_rc" -eq 0 ] && printf '%s\n' "$cf150_staged" | grep -Fxq 'node_gateway_auth.py'; then
    say "  PASS  staged set carries node_gateway_auth.py ($(printf '%s\n' "$cf150_staged" | grep -c .) files)"
  else
    say "  FAIL  node_gateway_auth.py is not in the staged set (exit $cf150_staged_rc)"; selftest_fail
    printf '%s\n' "$cf150_staged" | sed 's/^/    | /'
  fi

  # ARM A: the negative control. Without the block the adapter refuses BY NAME, exits nonzero and
  # never launches serve — the gate this row must not weaken.
  out=$(cf150_env "$cf150/refused-home" /bin/bash "$HERE/scripts/harness/install-hermes.sh" --apply 2>&1); rc=$?
  cf150_refusal='  FAIL  gateway_start — refused: a public bind needs dashboard.basic_auth in ~/.hermes/config.yaml — block absent'
  if [ "$rc" -ne 0 ] && [ "$(printf '%s\n' "$out" | grep -Fxc -- "$cf150_refusal")" = 1 ] \
    && [ ! -f "$cf150/launch" ]; then
    say "  PASS  no dashboard.basic_auth -> exit $rc, refusal named, serve never launched"
  else
    say "  FAIL  the adapter did not refuse a config without dashboard.basic_auth (exit $rc)"; selftest_fail
    printf '%s\n' "$out" | grep -E 'PASS|FAIL' | tail -4 | sed 's/^/    | /'
  fi

  # ARM B: layer 20 stages the block BEFORE the adapter runs.
  out=$(cf150_env "$cf150/staged-home" /bin/bash "$cf150/tree/scripts/project-node.sh" \
    --apply --project fixture --layers 20 2>&1); rc=$?
  cf150_pass="  PASS  gateway_auth — dashboard.basic_auth present in $cf150/staged-home/.hermes/config.yaml; password in $cf150/staged-home/.node/auth/gateway.pass (mode 600, value not printed)"
  cf150_mode=$(stat -c '%a' "$cf150/staged-home/.node/auth/gateway.pass" 2>/dev/null || true)
  cf150_secret=$(cat "$cf150/staged-home/.node/auth/gateway.pass" 2>/dev/null || true)
  if [ "$rc" -eq 0 ] && [ "$(printf '%s\n' "$out" | grep -Fxc -- "$cf150_pass")" = 1 ] \
    && grep -Eq '^    username: [^ ]' "$cf150/staged-home/.hermes/config.yaml" \
    && grep -Eq '^    password: [^ ]' "$cf150/staged-home/.hermes/config.yaml" \
    && [ "$cf150_mode" = 600 ] && [ -n "$cf150_secret" ] \
    && ! printf '%s' "$out" | grep -Fq -- "$cf150_secret"; then
    say "  PASS  layer 20 staged a non-empty basic_auth block and a mode $cf150_mode password file, secret never printed"
  else
    say "  FAIL  layer 20 did not stage the block (exit $rc, mode ${cf150_mode:-missing})"; selftest_fail
    printf '%s\n' "$out" | sed 's/^/    | /'
  fi

  # ARM C: the gate is satisfied by what the staging step wrote — the refusal is gone and the
  # adapter reaches its gateway_start PASS. The run still exits 1 on inference_key (a fresh node
  # has no provider key yet), which is a different row from the refusal.
  out=$(cf150_env "$cf150/staged-home" /bin/bash "$HERE/scripts/harness/install-hermes.sh" --apply 2>&1); rc=$?
  if [ "$(printf '%s\n' "$out" | grep -Fxc '  PASS  gateway_start — /api/status -> 200')" = 1 ] \
    && ! printf '%s\n' "$out" | grep -Fq 'refused: a public bind needs dashboard.basic_auth' \
    && [ "$(cat "$cf150/launch" 2>/dev/null)" = 'serve launch reached' ]; then
    say "  PASS  staged home: gateway_start PASSes, no refusal row, serve launched (exit $rc is inference_key)"
  else
    say "  FAIL  the staged home still refuses the public bind (exit $rc)"; selftest_fail
    printf '%s\n' "$out" | grep -E 'PASS|FAIL' | tail -4 | sed 's/^/    | /'
  fi

  # ARM D: a dashboard block the producer cannot reconcile is a FAIL row the parent COUNTS, so
  # NODE: FAIL (n) stays truthful, and the node's own config is left untouched.
  out=$(cf150_env "$cf150/conflict-home" /bin/bash "$cf150/tree/scripts/project-node.sh" \
    --apply --project fixture --layers 20 2>&1); rc=$?
  if [ "$rc" -eq 1 ] \
    && [ "$(printf '%s\n' "$out" | grep -c '^  FAIL  gateway_auth — could not stage dashboard.basic_auth in ')" = 1 ] \
    && printf '%s\n' "$out" | grep -Fxq 'NODE: FAIL (1)' \
    && [ "$(cat "$cf150/conflict-home/.hermes/config.yaml")" = "$(printf 'dashboard:\n  theme: dark')" ]; then
    say "  PASS  a dashboard block without basic_auth -> one counted FAIL row, NODE: FAIL (1), config untouched"
  else
    say "  FAIL  the unreconcilable dashboard block was not a counted FAIL (exit $rc)"; selftest_fail
    printf '%s\n' "$out" | sed 's/^/    | /'
  fi
  # ARM E (CF-192): an occupied port is NOT evidence that the bind is legal. Measured at the
  # unfixed revision: with a listener on :10800 and a config carrying NO dashboard.basic_auth,
  # `--apply` printed `PASS port` / `PASS status_probe` / `HERMES: PASS` and exited 0 — a
  # 127.0.0.1 probe answers on an unauthenticated 0.0.0.0 gateway too, so the occupied branch
  # skipped the one gate that makes a public bind legal. Two arms on the listening stub: E-red
  # (no auth) must name a FAIL port row and never certify; E-green (the staged home arm B already
  # gave basic_auth) must keep today's PASS rows — "fail on any listener" is not a fix.
  CF150_BIN_PREFIX="$cf150/listen-bin"
  out=$(cf150_env "$cf150/listening-home" /bin/bash "$HERE/scripts/harness/install-hermes.sh" --apply 2>&1); rc=$?
  cf192_row='  FAIL  port — listening on :10800 (not started by this adapter; auth unverified — a public bind needs dashboard.basic_auth in ~/.hermes/config.yaml — block absent)'
  if [ "$rc" -ne 0 ] \
    && [ "$(printf '%s\n' "$out" | grep -Fxc -- "$cf192_row")" = 1 ] \
    && [ "$(printf '%s\n' "$out" | grep -Fxc 'HERMES: FAIL (1)')" = 1 ] \
    && ! printf '%s\n' "$out" | grep -Fq 'HERMES: PASS' \
    && ! printf '%s\n' "$out" | grep -Eq '^  PASS  (port|status_probe)' \
    && ! printf '%s\n' "$out" | grep -Eq 'unbound variable|^FAILED:' \
    && [ ! -f "$cf150/launch" ]; then
    say "  PASS  occupied :10800 without dashboard.basic_auth -> exit $rc, named FAIL port row, HERMES: FAIL (1), nothing certified"
    printf '%s\n' "$cf192_row"
  else
    say "  FAIL  an occupied :10800 with no dashboard.basic_auth was certified (exit $rc)"; selftest_fail
    printf '%s\n' "$out" | sed 's/^/    | /'
  fi
  # E-green: the SAME listener with the block arm B staged. A gateway a previous --apply started
  # must still be certifiable; in this home only inference_key may fail.
  out=$(cf150_env "$cf150/staged-home" /bin/bash "$HERE/scripts/harness/install-hermes.sh" --apply 2>&1); rc=$?
  unset CF150_BIN_PREFIX
  if [ "$rc" -eq 1 ] \
    && [ "$(printf '%s\n' "$out" | grep -Fxc '  PASS  port — listening on :10800')" = 1 ] \
    && [ "$(printf '%s\n' "$out" | grep -Fxc '  PASS  status_probe — /api/status -> 200')" = 1 ] \
    && [ "$(printf '%s\n' "$out" | grep -Fxc 'HERMES: FAIL (1)')" = 1 ]; then
    say "  PASS  occupied :10800 WITH dashboard.basic_auth keeps PASS port / PASS status_probe (only inference_key fails)"
  else
    say "  FAIL  the auth-carrying occupied port lost its PASS rows (exit $rc)"; selftest_fail
    printf '%s\n' "$out" | grep -E 'PASS|FAIL' | tail -4 | sed 's/^/    | /'
  fi
  # ch:trace row=CF-388 spec=specs/NODE.md#layer-20 test=tests/selftest.sh::gateway-fresh-home doc=README.md prompt=none:worker-brief evidence=tests/selftest.sh::gateway-fresh-home witness=none:local-fixture verdict=none:foreman-verifies commit=none:self-referential-hash memory=none:foreman-owns
  # CF-388: every arm above starts from a home that ALREADY has ~/.hermes (a config file is written
  # there before the writer runs), so not one of them could see the state the create path actually
  # starts from: a freshly created node has no ~/.hermes at all — the adapter that owns it runs
  # later in this same layer, and install-hermes.sh never creates it. Measured at 2dcef4c, the
  # writer opened <config>.cf-tmp into that absent directory and died with FileNotFoundError, so
  # layer 20 printed `FAIL gateway_auth` and the adapter then refused the bind. F/G below start
  # from an empty HOME (the writer alone, and the whole layer-20 path) and H is the control: the
  # SAME two probes against the pre-fix writer must fail, or this section proves nothing.
  cf388=$(mktemp -d)
  mkdir -p "$cf388/f" "$cf388/g" "$cf388/h" "$cf388/h2"
  cf388_pre=absent
  [ ! -e "$cf388/f/.hermes" ] || cf388_pre=present
  if [ "$cf388_pre" = absent ]; then
    say "  PASS  fixture starts where a fresh node starts: HOME exists, .hermes does not"
  else
    say "  FAIL  the CF-388 fixture pre-created .hermes — the arm cannot see the defect"; selftest_fail
  fi

  # ARM F: the producer alone, invoked exactly as layer 20 invokes it, against a HOME with no
  # ~/.hermes. env -i proves the success cannot come from an ambient HOME or PATH.
  out=$(env -i HOME="$cf388/f" "$cf150_python" "$HERE/scripts/node_gateway_auth.py" \
    "$cf388/f/.hermes/config.yaml" "$cf388/f/.node/auth/gateway.pass" 2>&1); rc=$?
  cf388_secret=$(cat "$cf388/f/.node/auth/gateway.pass" 2>/dev/null || true)
  cf388_mode=$(stat -c '%a' "$cf388/f/.node/auth/gateway.pass" 2>/dev/null || true)
  cf388_blocks=0
  [ -f "$cf388/f/.hermes/config.yaml" ] && cf388_blocks=$(grep -c 'basic_auth:' "$cf388/f/.hermes/config.yaml" || true)
  if [ "$rc" -eq 0 ] \
    && [ "$cf388_blocks" -ge 1 ] \
    && grep -Eq '^    username: [^ ]' "$cf388/f/.hermes/config.yaml" \
    && grep -Eq '^    password: [^ ]' "$cf388/f/.hermes/config.yaml" \
    && [ "$cf388_mode" = 600 ] && [ -n "$cf388_secret" ] \
    && [ "$(printf '%s\n' "$out" | grep -c '^PASS  gateway_auth — added dashboard.basic_auth ')" = 1 ] \
    && [ "$(printf '%s\n' "$out" | grep -c '^PASS  gateway_auth — password stored at .*mode 600 (not printed)$')" = 1 ] \
    && ! printf '%s' "$out" | grep -Fq -- "$cf388_secret"; then
    say "  PASS  no ~/.hermes -> exit $rc, block created, password mode $cf388_mode, secret never printed"
  else
    say "  FAIL  the writer did not stage the block on a HOME with no ~/.hermes (exit $rc, blocks ${cf388_blocks:-0}, mode ${cf388_mode:-missing})"; selftest_fail
    printf '%s\n' "$out" | sed 's/^/    | /'
  fi

  # ARM G: the whole layer-20 path from the same empty HOME — the row the create path prints, and
  # the row README promises. The block must be staged BEFORE the adapter's gate, and the secret
  # must not travel in the output the node logs.
  out=$(cf150_env "$cf388/g" /bin/bash "$cf150/tree/scripts/project-node.sh" \
    --apply --project fixture --layers 20 2>&1); rc=$?
  cf388_g_pass="  PASS  gateway_auth — dashboard.basic_auth present in $cf388/g/.hermes/config.yaml; password in $cf388/g/.node/auth/gateway.pass (mode 600, value not printed)"
  cf388_g_secret=$(cat "$cf388/g/.node/auth/gateway.pass" 2>/dev/null || true)
  cf388_g_blocks=0
  [ -f "$cf388/g/.hermes/config.yaml" ] && cf388_g_blocks=$(grep -c 'basic_auth:' "$cf388/g/.hermes/config.yaml" || true)
  if [ "$rc" -eq 0 ] && [ "$(printf '%s\n' "$out" | grep -Fxc -- "$cf388_g_pass")" = 1 ] \
    && ! printf '%s\n' "$out" | grep -q '^  FAIL  gateway_auth' \
    && [ "$cf388_g_blocks" -ge 1 ] \
    && [ -n "$cf388_g_secret" ] && ! printf '%s' "$out" | grep -Fq -- "$cf388_g_secret"; then
    say "  PASS  layer 20 on a fresh HOME -> gateway_auth PASSes, block written, secret never printed (exit $rc)"
  else
    say "  FAIL  layer 20 could not stage the block on a fresh HOME (exit $rc)"; selftest_fail
    printf '%s\n' "$out" | sed 's/^/    | /'
  fi

  # ARM H (pre-fix control): the revision this row was raised on. h1 is the producer alone — it
  # must die without creating anything, exactly as measured; h2 drives the same layer-20 path, so
  # the counted FAIL row the create path printed is reproduced rather than asserted from memory.
  if git -C "$HERE" show 2dcef4c:scripts/node_gateway_auth.py > "$cf388/prefix-writer.py" 2>/dev/null; then
    out=$(env -i HOME="$cf388/h" "$cf150_python" "$cf388/prefix-writer.py" \
      "$cf388/h/.hermes/config.yaml" "$cf388/h/.node/auth/gateway.pass" 2>&1); rc=$?
    if [ "$rc" -ne 0 ] && [ ! -e "$cf388/h/.hermes/config.yaml" ] \
      && printf '%s\n' "$out" | grep -Fq 'FileNotFoundError'; then
      say "  PASS  pre-fix 2dcef4c on a fresh HOME -> exit $rc, FileNotFoundError, nothing created (fixture detects CF-388)"
    else
      say "  FAIL  the pre-fix producer did not fail on a HOME with no ~/.hermes (exit $rc)"; selftest_fail
      printf '%s\n' "$out" | sed 's/^/    | /'
    fi
    cp -a "$cf150/tree" "$cf388/pretree"
    cp "$cf388/prefix-writer.py" "$cf388/pretree/scripts/node_gateway_auth.py"
    out=$(cf150_env "$cf388/h2" /bin/bash "$cf388/pretree/scripts/project-node.sh" \
      --apply --project fixture --layers 20 2>&1); rc=$?
    if [ "$rc" -ne 0 ] \
      && [ "$(printf '%s\n' "$out" | grep -c '^  FAIL  gateway_auth — could not stage dashboard.basic_auth in ')" = 1 ] \
      && ! printf '%s\n' "$out" | grep -Fq 'PASS  gateway_auth — dashboard.basic_auth present in' \
      && [ ! -e "$cf388/h2/.hermes/config.yaml" ]; then
      say "  PASS  pre-fix layer 20 on a fresh HOME -> one counted FAIL gateway_auth row, no block, exit $rc"
    else
      say "  FAIL  the pre-fix layer 20 did not report the staging failure (exit $rc)"; selftest_fail
      printf '%s\n' "$out" | sed 's/^/    | /'
    fi
  else
    say "  FAIL  pre-fix source unavailable (git show 2dcef4c:scripts/node_gateway_auth.py)"
    selftest_fail
  fi
  rm -rf "$cf388"
  unset -f cf150_env
else
  say "  FAIL  CF-150 fixture setup (stdlib Python required)"; selftest_fail
fi
rm -rf "$cf150"
# END gateway-basic-auth

# BEGIN cf006-harness-node
# ch:trace row=CF-006 spec=docs/handbook/OUTLINE.md#M5 wave=none:serial-worker test=tests/harness-node-e2e.sh doc=specs/HARNESS.md evidence=tests/harness-node-e2e.sh witness=none:local-fixture verdict=none:foreman-will-run-gitreins commit=HEAD memory=none:foreman-closeout
say "56. a foreign harness is measured in a node, and verify-node.sh re-measures what the manifest records (CF-006)"
# The failure this closes: node.json carried harness{name,port} only and verify-node.sh never
# opened it, so a node provisioned with one harness and running another still printed VERIFY: PASS.
# The arms live in tests/harness-node-e2e.sh (real adapters, real project-node.sh --apply, real
# verify-node.sh, one stub transport); this section drives that battery and proves it can go RED.
cf006="$HERE/tests/harness-node-e2e.sh"
if [ ! -x "$cf006" ]; then
  say "  FAIL  tests/harness-node-e2e.sh is absent — the node slice has no test"; selftest_fail
else
  out=$(bash "$cf006" 2>&1); rc=$?
  if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -Fxq 'HARNESS-NODE-E2E: PASS' \
     && printf '%s\n' "$out" | grep -Fq 'PASS  node:manifest — harness{name:codex, version:' \
     && printf '%s\n' "$out" | grep -Fq 'PASS  verify:green — a node created with codex -> VERIFY: PASS' \
     && printf '%s\n' "$out" | grep -Fq 'PASS  verify:red-version' \
     && printf '%s\n' "$out" | grep -Fq 'PASS  verify:null-version' \
     && printf '%s\n' "$out" | grep -Fq 'PASS  turn:directive'; then
    say "  PASS  node slice: the manifest records the measured harness, verify re-measures it, 4 red arms + a directive turn"
  else
    say "  FAIL  the node slice battery did not pass (exit $rc)"; selftest_fail
    printf '%s\n' "$out" | grep -E '^  FAIL|^HARNESS' | head -8 | sed 's/^/    | /'
  fi
  # A green child proves nothing unless it can go red on the same tree: drop the `binary` row from
  # a COPY of the codex adapter, so the node manifest records no binary, and the manifest arm must
  # FAIL. The mutation is confined to $cf006t — this checkout is never written.
  cf006t=$(mktemp -d)
  mkdir -p "$cf006t/tree/tests"
  cp -r "$HERE/scripts" "$cf006t/tree/scripts"
  cp "$cf006" "$cf006t/tree/tests/harness-node-e2e.sh"
  sed -i '/ok "binary"/d' "$cf006t/tree/scripts/harness/install-codex.sh"
  out=$(bash "$cf006t/tree/tests/harness-node-e2e.sh" 2>&1); rc=$?
  if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -Fq 'FAIL  node:manifest' \
     && printf '%s\n' "$out" | grep -Fq 'HARNESS-NODE-E2E: FAIL'; then
    say "  PASS  with the adapter's binary row removed the manifest arm goes RED (exit $rc) — the battery is falsifiable"
  else
    say "  FAIL  the node slice battery stayed green without the binary measurement (exit $rc)"; selftest_fail
    printf '%s\n' "$out" | grep -E '^  FAIL|^HARNESS' | head -6 | sed 's/^/    | /'
  fi
  rm -rf "$cf006t"

  # CF-006: criterion 1 says every adapter has a `--check` that is REAL. Two of them classified a
  # row that does not stop an install as a WARN, so on a host where the harness was installed and
  # measured they could not reach PASS: claude-code warned about a missing credential (a run input,
  # already reported as `--turn` SKIP) and pi-agent warned that an auth file "is not a binary"
  # beside a binary row that had just PASSed. The classification test pins both, each against the
  # PRE-FIX adapter from the same fixture, and keeps two negative arms (an ambient exported key,
  # a credential with no binary) so the fix cannot be "silence every non-green row".
  cf006c="$HERE/tests/harness/adapter-check-classification-test.sh"
  if [ ! -f "$cf006c" ]; then
    say "  FAIL  tests/harness/adapter-check-classification-test.sh is absent — the --check classification has no test"
    selftest_fail
  else
    out=$(bash "$cf006c" 2>&1); rc=$?
    if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -Fxq 'RESULT: PASS' \
       && printf '%s\n' "$out" | grep -Fq "claude-code: the pin installed with no credential reaches 'CLAUDE-CODE: PASS'" \
       && printf '%s\n' "$out" | grep -Fq 'claude-code: the pre-fix adapter' \
       && printf '%s\n' "$out" | grep -Fq 'pi-agent: a measured binary with an auth.json reaches' \
       && printf '%s\n' "$out" | grep -Fq 'pi-agent: the pre-fix adapter' \
       && printf '%s\n' "$out" | grep -Fq 'claude-code: an ambient exported key is still refused by name' \
       && printf '%s\n' "$out" | grep -Fq 'pi-agent: a credential file with no binary is still'; then
      say "  PASS  adapter --check classification: measured installs reach PASS, the pre-fix adapters do not, and the ambient/credential-only negatives still refuse"
    else
      say "  FAIL  the adapter --check classification test did not pass (exit $rc)"
      selftest_fail
      printf '%s\n' "$out" | grep -E '^  FAIL|^RESULT' | head -6 | sed 's/^/    | /'
    fi
  fi
fi
# END cf006-harness-node

# ch:trace row=CF-275 spec=specs/ENVELOPE.md#dispatch-control-host--node-inbox test=tests/selftest.sh::brief-digest-binding doc=docs/OPERATIONS.md prompt=none:worker-brief evidence=tests/selftest.sh::brief-digest-binding witness=none:local-fixture verdict=none:foreman-verifies commit=none:self-referential-hash memory=none:foreman-owns
say "57. the brief digest binds every effectful field, and the pre-fix worker runs a tampered gate (CF-275)"
# The failure this closes: brief.digest was sha256 over the directive TEXT alone while run_gate()
# hands gate.cmd to `/bin/sh -lc` in the clone, so a brief rewritten in flight verified and then
# executed attacker-chosen shell. The fixture asserts SIDE EFFECTS — a marker file the gate writes,
# or does not — not intentions: six arms, four of them refusal paths. No network, no credential,
# everything under one mktemp -d.
cf275=$(mktemp -d)
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_brief_digest_binding.py" >"$cf275/out" 2>&1; then
  say "  PASS  a bound text+gate+repo/ref digest runs its gate; a tampered gate.cmd, a legacy text-only digest beside a gate, and a gate with no digest are each refused without the gate starting"
else
  say "  FAIL  the brief digest binding on the receiving side (tests/test_brief_digest_binding.py)"
  selftest_fail
  sed 's/^/    | /' "$cf275/out"
fi
# ARM (red control): the SAME fixture against the revision this row was raised on. It must RUN the
# altered gate; pointed at the fixed worker the control fails, so it discriminates rather than
# merely passing.
if git -C "$HERE" show c05880d:scripts/node-bus-worker.py > "$cf275/node-bus-worker.py" 2>/dev/null; then
  if CF_BUS_WORKER_SOURCE="$cf275/node-bus-worker.py" CF_BRIEF_DIGEST_PREFIX_CONTROL=1 \
       PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_brief_digest_binding.py" \
       >"$cf275/prefix" 2>&1; then
    say "  PASS  pre-fix c05880d runs the gate whose cmd was altered after the digest was minted (fixture detects CF-275)"
  else
    say "  FAIL  pre-fix control did not reproduce the tampered-gate execution"
    selftest_fail
    sed 's/^/    | /' "$cf275/prefix"
  fi
else
  say "  FAIL  pre-fix source unavailable (git show c05880d:scripts/node-bus-worker.py)"
  selftest_fail
fi
rm -rf "$cf275"

# ch:trace row=CF-003 spec=specs/NODE.md#credentials--per-repo-deploy-keys wave=none:single-shared-checkout test=tests/test_node_provisioning.py doc=docs/handbook/chapters/M1-provisioning.md prompt=CF-003-brief evidence=tests/test_node_provisioning.py witness=bash tests/selftest.sh verdict=none:foreman-lifecycle commit=none:worker-commit-pending memory=none:foreman-closeout
# ch:trace row=CF-007 spec=docs/handbook/chapters/M8-safety.md#s1 wave=none:serial-worker test=tests/selftest.sh::section-58 doc=docs/handbook/chapters/M8-safety.md prompt=none:worker-brief evidence=tests/test_node_provisioning.py::OrphanReap witness=none:local-fixture verdict=none:foreman-will-run-gitreins commit=none:worker-commit memory=none:foreman-closeout
say "58. per-repo deploy key, node runtime, shared module cache, footprint, orphan reap (CF-003)"
# Two layers of proof. The unit battery owns the mechanisms (a key refused at 0644, a wrong
# digest installing nothing, a sealed cache that builds with GOPROXY=off and refuses to grow,
# a footprint that adds up, a reaper that spares live ids and symlinks). The shell arms below
# prove the WIRING: layer 10 must grade the runtime the ladder provisioned rather than an
# ambient PATH node, layer 40 must use the declared key for the clone and refuse a readable
# key instead of cloning without one, and layer 00 must print a footprint row.
cf003=$(mktemp -d)
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_node_credential_law.py" >"$cf003/law-out" 2>&1; then
  say "  PASS  CF-347 target law and node credential binding refusal"
else
  say "  FAIL  CF-347 target law or registry refusal boundary"; selftest_fail
  sed 's/^/    | /' "$cf003/law-out"
fi
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_node_provisioning.py" >"$cf003/out" 2>&1; then
  say "  PASS  five mechanisms with their refusal arms (deploy key, node pin, sealed GOMODCACHE, footprint, reap)"
  if grep -q 'MEASURED shared GOMODCACHE' "$cf003/out"; then
    say "  PASS  $(grep -m1 'MEASURED shared GOMODCACHE' "$cf003/out" | sed 's/^ *//')"
  else
    say "  ..    no MEASURED line: the go-backed no-download arm skipped (no Go toolchain here)"
  fi
else
  say "  FAIL  the CF-003 unit battery (tests/test_node_provisioning.py)"
  selftest_fail
  sed 's/^/    | /' "$cf003/out"
fi

# ARM: layer 10 grades the OWNED pin. A fresh node has no node at all; the row must name
# $HOME/node-toolchain/current/bin/node, not whichever node an ambient image exposes.
mkdir -p "$cf003/fakeroot/node-toolchain/current/bin"
printf '#!/bin/sh\necho v22.22.3\n' > "$cf003/fakeroot/node-toolchain/current/bin/node"
chmod +x "$cf003/fakeroot/node-toolchain/current/bin/node"
out=$(env HOME="$cf003/fakeroot" NODE_PROJECT=demo CRIER_URL=http://127.0.0.1:9 \
  bash "$HERE/scripts/project-node.sh" --check --project demo --kinds node --layers 10 2>&1); rc=$?
expected="  PASS  tool:node — $cf003/fakeroot/node-toolchain/current/bin/node (v22.22.3)"
if [ "$rc" -eq 0 ] && [ "$(printf '%s\n' "$out" | grep -Fxc -- "$expected")" = 1 ]; then
  say "  PASS  layer 10 grades the owned node pin, not a PATH runtime"
else
  say "  FAIL  layer 10 did not name the owned node runtime (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | grep -E 'tool:node|NODE:' | sed 's/^/    | /'
fi

# ARM: layer 40 clones with the declared per-repo key and pins it into that one repository.
git init -q -b main "$cf003/src"
git -C "$cf003/src" config user.email fixture@example.invalid
git -C "$cf003/src" config user.name fixture
echo fixture > "$cf003/src/README"
git -C "$cf003/src" add README
git -C "$cf003/src" commit -qm fixture
for arm in green red; do
  mkdir -p "$cf003/$arm/.node/keys"
  printf -- '[REDACTED PRIVATE KEY]\n' > "$cf003/$arm/.node/keys/demo.key"
  HOME="$cf003/$arm" git config --global url."file://$cf003/src".insteadOf git@gitlab.example:group/project.git
  python3 - "$HERE/scripts" "$cf003/$arm" <<'PY'
import hashlib, json, sys
from pathlib import Path
sys.path.insert(0, sys.argv[1])
from deploy_key import write_ssh_config
home = Path(sys.argv[2])
key = home / '.node/keys/demo.key'
entry = {'repo': 'git@gitlab.example:group/project.git', 'host': 'gitlab.example',
         'port': 22, 'key': str(key), 'sha256': hashlib.sha256(key.read_bytes()).hexdigest()}
registry = {'keys': {'demo': entry}}
(home / '.node/keys/keys.json').write_text(json.dumps(registry))
write_ssh_config(home, registry)
PY
done
chmod 600 "$cf003/green/.node/keys/demo.key"
chmod 644 "$cf003/red/.node/keys/demo.key"
out=$(env HOME="$cf003/green" NODE_PROJECT=demo CRIER_URL=http://127.0.0.1:9 \
  NODE_DEPLOY_KEY="$cf003/green/.node/keys/demo.key" \
  NODE_SSH_CONFIG="$cf003/green/.node/keys/ssh_config" \
  bash "$HERE/scripts/project-node.sh" --apply --project demo --repo git@gitlab.example:group/project.git --ref main --layers 40 2>&1); rc=$?
key_row="  PASS  repo_key — $cf003/green/.node/keys/demo.key mode 600"
conf_row="  PASS  repo_key:config — core.sshCommand set in $cf003/green/repo (this repository only)"
if [ "$rc" -eq 0 ] \
   && [ "$(printf '%s\n' "$out" | grep -Fxc -- "$key_row")" = 1 ] \
   && [ "$(printf '%s\n' "$out" | grep -Fxc -- "$conf_row")" = 1 ]; then
  say "  PASS  layer 40 clones with the declared key and pins core.sshCommand in that repo only"
else
  say "  FAIL  layer 40 did not use the declared deploy key (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | grep -E 'repo_key|repo_clone|repo —|NODE:' | sed 's/^/    | /'
fi
# CONTROL: the same fixture with the key readable by group/other must refuse the clone
# rather than fall back to an ambient identity.
out=$(env HOME="$cf003/red" NODE_PROJECT=demo CRIER_URL=http://127.0.0.1:9 \
  NODE_DEPLOY_KEY="$cf003/red/.node/keys/demo.key" \
  NODE_SSH_CONFIG="$cf003/red/.node/keys/ssh_config" \
  bash "$HERE/scripts/project-node.sh" --apply --project demo --repo git@gitlab.example:group/project.git --ref main --layers 40 2>&1); rc=$?
bad_key="  FAIL  repo_key — $cf003/red/.node/keys/demo.key mode 644 — group/other can read it (chmod 600)"
no_clone='  FAIL  repo_clone — not attempted — the declared deploy key is unusable (see repo_key)'
if [ "$rc" -ne 0 ] \
   && [ "$(printf '%s\n' "$out" | grep -Fxc -- "$bad_key")" = 1 ] \
   && [ "$(printf '%s\n' "$out" | grep -Fxc -- "$no_clone")" = 1 ]; then
  say "  PASS  a 0644 deploy key is refused and the clone is not attempted"
else
  say "  FAIL  a readable deploy key did not block the clone (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | grep -E 'repo_key|repo_clone|NODE:' | sed 's/^/    | /'
fi

# ARM (CF-003 spawn gate): the credential is validated on the CONTROL HOST before an agent
# exists, not after the bytes have been copied into one. Measured at the pre-fix revision
# (4f32a50): a mode-600 `.pub`, a mode-600 junk file and a passphrase-protected key each printed
# `PASS deploy_key — … mode 600` and went on to spawn; an HTTPS remote with a valid key did the
# same and only failed inside the node. Every arm below runs node-create.sh with NO BUNKER_SERVER,
# so a refusal is reached without a server, a bunker client or a spawned agent — and the green
# arm proves the gate ADMITS a usable credential by continuing to `server_declared`.
if ! command -v ssh-keygen >/dev/null 2>&1; then
  say "  SKIP  the node-create spawn gate — ssh-keygen absent from PATH, a deploy key cannot be measured here"
else
  mkdir -p "$cf003/keys"
  mkdir -p "$cf003/create-home"
  ssh-keygen -q -t ed25519 -N '' -f "$cf003/keys/real" -C cf003-fixture >/dev/null 2>&1
  ssh-keygen -q -t ed25519 -N 'passphrase' -f "$cf003/keys/enc" -C cf003-fixture >/dev/null 2>&1
  cp "$cf003/keys/real.pub" "$cf003/keys/public.key"
  printf 'not a key at all\n' > "$cf003/keys/junk.key"
  chmod 600 "$cf003/keys/real" "$cf003/keys/enc" "$cf003/keys/public.key" "$cf003/keys/junk.key"
  cf003_create() {
    env -u BUNKER_SERVER HOME="$cf003/create-home" NODE_PROJECT=demo \
      CRIER_URL=http://127.0.0.1:9 \
      bash "$HERE/scripts/node-create.sh" --project demo --repo "$1" --deploy-key "$2" 2>&1
  }
  gate_fail='  FAIL  deploy_key:loadable — '
  for unusable in public.key junk.key enc; do
    out=$(cf003_create git@gitlab.example:group/repo.git "$cf003/keys/$unusable"); rc=$?
    if [ "$rc" -eq 1 ] \
       && [ "$(printf '%s\n' "$out" | grep -cF "$gate_fail")" = 1 ] \
       && printf '%s\n' "$out" | grep -qF -- "$cf003/keys/$unusable does not load as an unencrypted private key" \
       && ! printf '%s\n' "$out" | grep -q '^  FAIL  server_declared' \
       && ! printf '%s\n' "$out" | grep -q '^  ..    spawning'; then
      say "  PASS  node-create refuses $unusable at the spawn gate, before any agent exists (exit $rc)"
    else
      say "  FAIL  node-create accepted $unusable as a deploy key (exit $rc)"; selftest_fail
      printf '%s\n' "$out" | sed 's/^/    | /'
    fi
  done
  # The other half of the same credential: an HTTPS remote can never be cloned with a deploy key.
  out=$(cf003_create https://gitlab.example/group/repo.git "$cf003/keys/real"); rc=$?
  if [ "$rc" -eq 1 ] \
     && [ "$(printf '%s\n' "$out" | grep -cF '  FAIL  deploy_key:repo — https://gitlab.example/group/repo.git is not an SSH remote')" = 1 ] \
     && ! printf '%s\n' "$out" | grep -q '^  FAIL  server_declared'; then
    say "  PASS  node-create refuses a deploy key on an HTTPS remote at the spawn gate (exit $rc)"
  else
    say "  FAIL  an HTTPS remote was accepted with a deploy key (exit $rc)"; selftest_fail
    printf '%s\n' "$out" | sed 's/^/    | /'
  fi
  # GREEN control: a real 0600 key on an SSH remote passes both rows and the run proceeds to the
  # next precondition. Without this, "refuses everything" would read as a pass.
  out=$(cf003_create git@gitlab.example:group/repo.git "$cf003/keys/real"); rc=$?
  if [ "$rc" -eq 1 ] \
     && [ "$(printf '%s\n' "$out" | grep -Fxc -- "  PASS  deploy_key — $cf003/keys/real mode 600")" = 1 ] \
     && [ "$(printf '%s\n' "$out" | grep -Fxc -- "  PASS  deploy_key:loadable — $cf003/keys/real loads as an unencrypted private key")" = 1 ] \
     && [ "$(printf '%s\n' "$out" | grep -Fxc -- '  PASS  deploy_key:repo — git@gitlab.example:group/repo.git is an SSH remote')" = 1 ] \
     && printf '%s\n' "$out" | grep -q '^  FAIL  server_declared' \
     && ! printf '%s\n' "$out" | grep -q '^  FAIL  deploy_key'; then
    say "  PASS  a usable read-only key passes the spawn gate and the run continues past it"
  else
    say "  FAIL  the spawn gate did not admit a usable deploy key (exit $rc)"; selftest_fail
    printf '%s\n' "$out" | sed 's/^/    | /'
  fi
  # RED proof: the same public-key fixture against the revision this row was raised on must NOT be
  # refused. Pointed at the fixed script the control fails, so the arm discriminates.
  mkdir -p "$cf003/prefix"
  cp -r "$HERE/scripts" "$cf003/prefix/scripts"
  if git -C "$HERE" show 4f32a50:scripts/node-create.sh > "$cf003/prefix/scripts/node-create.sh" 2>/dev/null; then
    chmod +x "$cf003/prefix/scripts/node-create.sh"
    out=$(env -u BUNKER_SERVER HOME="$cf003/create-home" NODE_PROJECT=demo CRIER_URL=http://127.0.0.1:9 \
      bash "$cf003/prefix/scripts/node-create.sh" --project demo \
      --repo git@gitlab.example:group/repo.git --deploy-key "$cf003/keys/public.key" 2>&1); rc=$?
    if [ "$rc" -eq 1 ] \
       && ! printf '%s\n' "$out" | grep -q 'deploy_key:loadable' \
       && printf '%s\n' "$out" | grep -qF -- "$cf003/keys/public.key mode 600" \
       && printf '%s\n' "$out" | grep -q '^  FAIL  server_declared'; then
      say "  PASS  pre-fix 4f32a50 accepts the public key as a deploy key — the gate arm is falsifiable"
    else
      say "  FAIL  the pre-fix control did not reproduce the unvalidated spawn gate (exit $rc)"; selftest_fail
      printf '%s\n' "$out" | sed 's/^/    | /'
    fi
  else
    say "  FAIL  pre-fix source unavailable (git show 4f32a50:scripts/node-create.sh)"; selftest_fail
  fi
  unset -f cf003_create
fi

# ARM: layer 00 reports the footprint it will occupy against the resolved floor.
out=$(env HOME="$cf003/fakeroot" NODE_PROJECT=demo CRIER_URL=http://127.0.0.1:9 \
  bash "$HERE/scripts/project-node.sh" --check --project demo --layers 00 2>&1)
if printf '%s\n' "$out" | grep -q '^  PASS  footprint — ' \
   && printf '%s\n' "$out" | grep -q '^  PASS  footprint:floor — '; then
  say "  PASS  layer 00 measures the node footprint and admits it against the floor"
else
  say "  FAIL  layer 00 printed no footprint row"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi
rm -rf "$cf003"

# ch:trace row=CF-141 spec=docs/handbook/OUTLINE.md#M5-HARNESS wave=none:serial-worker test=selftest:59 doc=specs/HARNESS.md,M5-harness.md evidence=tests/selftest.sh commit=none:self-referential-hash memory=none:foreman-closeout
say "59. an adapter's verdict counts its WARN rows, not just its FAIL rows (CF-141)"
# Measured defect (d4f2600): every adapter ended with
#   [ "$FAILED" -eq 0 ] && { say "X: PASS"; exit 0; } || { say "X: FAIL ($FAILED)"; exit 1; }
# and lib.sh's warn() counted nothing, so an adapter whose own banner says `UNVERIFIED adapter`
# printed `OPENCODE: PASS` and exited 0 beside two WARN rows. specs/HARNESS.md "The verdict line"
# is the authority: FAIL (n) / UNVERIFIED / PASS, decided by row counts. One fixture, three arms —
# only the rows the stub prints change, so nothing but the count can decide the verdict.
cf141="$(mktemp -d)"
mkdir -p "$cf141/bin" "$cf141/home/work" "$cf141/harness-bin"
cat > "$cf141/bin/stub-adapter.sh" <<'FIX'
#!/usr/bin/env bash
. "${FIXTURE_LIB:?}"
case "${STUB_ROWS:-pass}" in
  warn) warn "non_interactive" "fixture: no non-interactive surface advertised"
        warn "user_space_binary" "fixture: nothing installed under $HOME" ;;
  fail) bad  "binary" "fixture: absent — no stub binary on this HOST" ;;
  pass) ok   "binary" "$0" ;;
esac
say ""
verdict STUB
exit $?
FIX
chmod +x "$cf141/bin/stub-adapter.sh"
cf141_arm() {  # cf141_arm <rows> — the arms differ only in this one value
  env -i PATH="$cf141/bin:/usr/bin:/bin" HOME="$cf141/home" \
    FIXTURE_LIB="$HERE/scripts/lib.sh" STUB_ROWS="$1" \
    /bin/bash "$cf141/bin/stub-adapter.sh" 2>&1
}

# ARM (a): a WARN row is a measurement, not a green tick. Two WARN rows and no FAIL row must be
# UNVERIFIED with a nonzero exit, and `PASS` must not appear at all.
out=$(cf141_arm warn); rc=$?
printf '%s\n' "$out" > "$cf141/a.out"
if [ "$rc" -eq 3 ] \
   && [ "$(printf '%s\n' "$out" | grep -Fxc 'STUB: UNVERIFIED')" = 1 ] \
   && [ "$(printf '%s\n' "$out" | grep -c '^  WARN  ')" = 2 ] \
   && ! printf '%s\n' "$out" | grep -qF 'STUB: PASS'; then
  say "  PASS  a WARN row -> 'STUB: UNVERIFIED', exit 3, never PASS ($(printf '%s\n' "$out" | grep -c '^  WARN  ') WARN rows)"
else
  say "  FAIL  a WARN row did not end UNVERIFIED (exit $rc): $(printf '%s\n' "$out" | grep -E 'STUB: ' | tr '\n' ' ')"
  selftest_fail
fi

# ARM (b): the same fixture with a FAIL row is FAIL (n) — the count is on the line — and nonzero.
out=$(cf141_arm fail); rc=$?
printf '%s\n' "$out" > "$cf141/b.out"
if [ "$rc" -eq 1 ] \
   && [ "$(printf '%s\n' "$out" | grep -Fxc 'STUB: FAIL (1)')" = 1 ] \
   && ! printf '%s\n' "$out" | grep -qE '^STUB: (PASS|UNVERIFIED)$'; then
  say "  PASS  a FAIL row -> 'STUB: FAIL (1)', exit 1, never PASS/UNVERIFIED"
else
  say "  FAIL  a FAIL row did not end FAIL (n) with a nonzero exit (exit $rc): $(printf '%s\n' "$out" | grep -E 'STUB: ' | tr '\n' ' ')"
  selftest_fail
fi

# ARM (c): every row PASS is the ONLY state that may print PASS, and it exits 0. Without this arm
# "never PASS" could be satisfied by an adapter that can never go green.
out=$(cf141_arm pass); rc=$?
printf '%s\n' "$out" > "$cf141/c.out"
if [ "$rc" -eq 0 ] \
   && [ "$(printf '%s\n' "$out" | grep -Fxc 'STUB: PASS')" = 1 ] \
   && ! printf '%s\n' "$out" | grep -qE '^STUB: (FAIL|UNVERIFIED)'; then
  say "  PASS  all rows PASS -> 'STUB: PASS', exit 0"
else
  say "  FAIL  an all-PASS fixture did not print PASS with exit 0 (exit $rc): $(printf '%s\n' "$out" | grep -E 'STUB: ' | tr '\n' ' ')"
  selftest_fail
fi

# ARM (d): the row's own probe, against the REAL adapter. A PATH-local stub whose --help
# advertises no run/exec/serve mode: two WARN rows, no FAIL row, so the verdict is UNVERIFIED.
cat > "$cf141/harness-bin/opencode" <<'FIX'
#!/bin/sh
if [ "$1" = "--version" ]; then echo 9.9.9; else echo "opencode cli help"; fi
FIX
chmod +x "$cf141/harness-bin/opencode"
cf141_opencode() {  # cf141_opencode <adapter>
  env -i PATH="$cf141/harness-bin:/usr/bin:/bin" HOME="$cf141/home" /bin/bash "$1" --check 2>&1
}
out=$(cf141_opencode "$HERE/scripts/harness/install-opencode.sh"); rc=$?
printf '%s\n' "$out" > "$cf141/d.out"
if [ "$rc" -eq 3 ] \
   && [ "$(printf '%s\n' "$out" | grep -Fxc 'OPENCODE: UNVERIFIED')" = 1 ] \
   && [ "$(printf '%s\n' "$out" | grep -c '^  WARN  ')" = 2 ] \
   && ! printf '%s\n' "$out" | grep -qF 'OPENCODE: PASS'; then
  say "  PASS  install-opencode.sh --check on the row's stub -> 'OPENCODE: UNVERIFIED', exit 3, never PASS"
else
  say "  FAIL  the real adapter still misreports the verdict (exit $rc): $(printf '%s\n' "$out" | grep -E 'OPENCODE: ' | tr '\n' ' ')"
  selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

# The control that makes arm (d) falsifiable: the revision the row was raised on, on the SAME
# fixture, must print PASS and exit 0 — so the arm above is green because the adapter changed,
# not because the stub is new.
cp -r "$HERE/scripts" "$cf141/prefix-scripts"
mkdir -p "$cf141/prefix"
mv "$cf141/prefix-scripts" "$cf141/prefix/scripts"
if git -C "$HERE" show d4f2600:scripts/harness/install-opencode.sh > "$cf141/prefix/scripts/harness/install-opencode.sh" 2>/dev/null; then
  chmod +x "$cf141/prefix/scripts/harness/install-opencode.sh"
  pre_out=$(cf141_opencode "$cf141/prefix/scripts/harness/install-opencode.sh"); pre_rc=$?
  if [ "$pre_rc" -eq 0 ] \
     && printf '%s\n' "$pre_out" | grep -qF 'OPENCODE: PASS' \
     && [ "$(printf '%s\n' "$pre_out" | grep -c '^  WARN  ')" = 2 ]; then
    say "  PASS  pre-fix d4f2600 prints 'OPENCODE: PASS' with exit 0 beside the same two WARN rows — the arm is falsifiable"
  else
    say "  FAIL  the pre-fix control did not reproduce PASS-beside-WARN (exit $pre_rc): $(printf '%s\n' "$pre_out" | grep -E 'OPENCODE: ' | tr '\n' ' ')"
    selftest_fail
  fi
else
  say "  FAIL  pre-fix source unavailable (git show d4f2600:scripts/harness/install-opencode.sh)"
  selftest_fail
fi

# ARM (e): every shipped adapter reaches a verdict line, and that line is the one ITS OWN row
# counts require. install-hermes.sh used to `exit 1` at the interpreter gate with rows and no
# verdict (CF-141), so a caller could not tell a verdict from a crash.
cf141_bad=""
for name in opencode hermes claude-code codex pi-agent deepseek; do
  case "$name" in
    opencode) label=OPENCODE ;;
    hermes) label=HERMES ;;
    claude-code) label=CLAUDE-CODE ;;
    codex) label=CODEX ;;
    pi-agent) label=PI-AGENT ;;
    deepseek) label=DEEPSEEK ;;
  esac
  out=$(env -i PATH="$cf141/bin:/usr/bin:/bin" HOME="$cf141/home" \
        /bin/bash "$HERE/scripts/harness/install-$name.sh" --check 2>&1); rc=$?
  f=$(printf '%s\n' "$out" | grep -c '^  FAIL  ')
  wn=$(printf '%s\n' "$out" | grep -c '^  WARN  ')
  last=$(printf '%s\n' "$out" | grep -v '^$' | tail -1)
  if [ "$f" -gt 0 ]; then want="FAIL ($f)"; wrc=1
  elif [ "$wn" -gt 0 ]; then want="UNVERIFIED"; wrc=3
  else want="PASS"; wrc=0
  fi
  printf '%s\t%s\t%s\n' "$name" "$want" "$last" >> "$cf141/vocab.table"
  if [ "$last" != "$label: $want" ] || [ "$rc" -ne "$wrc" ]; then
    cf141_bad="$cf141_bad $name('$last',rc=$rc,want='$label: $want')"
  fi
done
if [ -z "$cf141_bad" ]; then
  say "  PASS  all six adapters end with the verdict their row counts require (table in the scratch dir)"
else
  say "  FAIL  adapter verdict(s) disagree with the printed rows:$cf141_bad"
  selftest_fail
fi

# ARM (f): criterion 4's named symptom — an unsupported interpreter. The ladder stops, but the
# verdict does not: `FAIL python` AND `HERMES: FAIL (1)`, exit 1, not a bare exit.
printf '#!/bin/sh\necho "Python 3.14.9"\n' > "$cf141/bin/python-unsupported"
chmod +x "$cf141/bin/python-unsupported"
out=$(env -i PATH="$cf141/bin:/usr/bin:/bin" HOME="$cf141/home" \
  HERMES_PYTHON_BIN="$cf141/bin/python-unsupported" \
  /bin/bash "$HERE/scripts/harness/install-hermes.sh" --check 2>&1); rc=$?
printf '%s\n' "$out" > "$cf141/f.out"
if [ "$rc" -eq 1 ] \
   && printf '%s\n' "$out" | grep -q '^  FAIL  python — ' \
   && [ "$(printf '%s\n' "$out" | grep -Fxc 'HERMES: FAIL (1)')" = 1 ]; then
  say "  PASS  an unsupported interpreter ends 'HERMES: FAIL (1)', exit 1, after the named row"
else
  say "  FAIL  the interpreter refusal printed no verdict line (exit $rc): $(printf '%s\n' "$out" | tail -1)"
  selftest_fail
fi
rm -rf "$cf141"

# ch:trace row=CF-006 spec=specs/HARNESS.md#adapters-and-their-measured-state wave=none:serial test=tests/selftest.sh::aider-goose-adapter doc=docs/handbook/chapters/M5-harness.md prompt=none:worker-brief evidence=tests/selftest.sh witness=none:local-fixture verdict=none:foreman-will-run-gitreins commit=none:self-referential-hash memory=none:foreman-closeout
say "60. every harness the spec names now has an adapter: aider and goose go red by name, never silent (CF-006)"
# Measured defect: specs/HARNESS.md names eight harnesses and states its own rule — "A harness named in
# the tables above with no adapter file is a FAIL, never a skip" — while scripts/harness/ shipped no
# install-aider.sh/install-goose.sh and tests/harness-conformance.sh listed neither, so both harnesses
# produced NO row at all. The fixed state is asserted on both surfaces here: each adapter prints named
# rows and exactly ONE verdict line, the verdict is the one its own PASS/WARN/FAIL counts require (so
# a hand-written `say "X: PASS"` or a bare exit code cannot satisfy the arm), and each --apply is a
# named refusal that places nothing on disk.
cf006="$(mktemp -d)"
mkdir -p "$cf006/home"
for cf006_pair in aider:AIDER goose:GOOSE; do
  cf006_id="${cf006_pair%%:*}"; cf006_label="${cf006_pair##*:}"
  cf006_adapter="$HERE/scripts/harness/install-$cf006_id.sh"

  # ARM (a): --check is a real check — named rows, one verdict line, and the verdict the rows imply.
  out=$(env -i PATH="$PATH" \
          XDG_CACHE_HOME="${CF_TOOLCHAIN_CACHE:+$CF_TOOLCHAIN_CACHE/xdg-cache}" \
          XDG_DATA_HOME="${CF_TOOLCHAIN_CACHE:+$CF_TOOLCHAIN_CACHE/xdg-data}" \
          HOME="$cf006/home" /bin/bash "$cf006_adapter" --check 2>&1); rc=$?
  printf '%s\n' "$out" > "$cf006/$cf006_id.check.out"
  rows=$(printf '%s\n' "$out" | grep -c '^  \(PASS\|FAIL\|WARN\)  ')
  f=$(printf '%s\n' "$out" | grep -c '^  FAIL  ')
  wn=$(printf '%s\n' "$out" | grep -c '^  WARN  ')
  if [ "$f" -gt 0 ]; then want="FAIL ($f)"; wrc=1
  elif [ "$wn" -gt 0 ]; then want="UNVERIFIED"; wrc=3
  else want="PASS"; wrc=0
  fi
  verdicts=$(printf '%s\n' "$out" | grep -Ec "^$cf006_label: (PASS|UNVERIFIED|FAIL \([0-9]+\))$")
  last=$(printf '%s\n' "$out" | grep -v '^$' | tail -1)
  if [ "${rows:-0}" -ge 1 ] && [ "${verdicts:-0}" -eq 1 ] && [ "$last" = "$cf006_label: $want" ] \
     && [ "$rc" -eq "$wrc" ]; then
    say "  PASS  $cf006_id --check — $rows named row(s), one verdict line '$last', exit $rc (the rows require it)"
  else
    say "  FAIL  $cf006_id --check — ${rows:-0} named row(s), ${verdicts:-0} '$cf006_label:' verdict line(s) ('${last:-none}'), exit $rc; the rows require '$cf006_label: $want' and exit $wrc"
    selftest_fail
  fi

  # ARM (b): --apply refuses BY NAME, ends FAIL (n) over its own rows, exits 1, and installs nothing.
  # A scratch HOME per harness, so "placed nothing" is measured rather than asserted.
  cf006_h="$cf006/home-$cf006_id"; mkdir -p "$cf006_h"
  out=$(env -i PATH="$PATH" \
          XDG_CACHE_HOME="${CF_TOOLCHAIN_CACHE:+$CF_TOOLCHAIN_CACHE/xdg-cache}" \
          XDG_DATA_HOME="${CF_TOOLCHAIN_CACHE:+$CF_TOOLCHAIN_CACHE/xdg-data}" \
          HOME="$cf006_h" /bin/bash "$cf006_adapter" --apply 2>&1); rc=$?
  printf '%s\n' "$out" > "$cf006/$cf006_id.apply.out"
  f=$(printf '%s\n' "$out" | grep -c '^  FAIL  ')
  wn=$(printf '%s\n' "$out" | grep -c '^  WARN  ')
  [ "$f" -gt 0 ] && want="FAIL ($f)" || { [ "$wn" -gt 0 ] && want="UNVERIFIED" || want="PASS"; }
  verdicts=$(printf '%s\n' "$out" | grep -Fxc "$cf006_label: $want")
  placed=$(find "$cf006_h" -type f -perm -u+x 2>/dev/null | wc -l)
  if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -q '^  FAIL  apply — refused' \
     && printf '%s\n' "$out" | grep -qi 'unmeasured' \
     && [ "$verdicts" -eq 1 ] && [ "${placed:-1}" -eq 0 ] \
     && ! printf '%s\n' "$out" | grep -q '^  PASS  install'; then
    say "  PASS  $cf006_id --apply — refused by name ($(printf '%s\n' "$out" | grep -c '^  FAIL  apply — refused') row + '$cf006_label: $want'), exit $rc, 0 executable(s) placed in a scratch \$HOME"
  else
    say "  FAIL  $cf006_id --apply — exit $rc (want 1), ${verdicts:-0} '$cf006_label: $want' line(s), ${placed:-?} executable(s) placed, or the refusal is not named"
    printf '%s\n' "$out" | tail -3 | sed 's/^/    | /'
    selftest_fail
  fi
done
rm -rf "$cf006"
# ch:trace row=CF-050 spec=docs/ACCEPTANCE-PLAN.md#section-61 wave=none:serial-worker test=tests/selftest.sh::CF050_publish_gate doc=docs/handbook/chapters/VIII-5-tests.md,docs/audits/cf050-repair-path.sh evidence=none:no-frozen-transcript witness=none:not-published verdict=none:foreman-runs-gitreins commit=none:foreman-commit memory=none:foreman-closeout
# CF-050: the published tree must not contain absolute host-home paths. The zero baseline
# makes this a hard publication gate; .gitreins and the foreman-owned board are excluded.
# CF-470: the second leak family is a private IPv4 literal — the published handbook named a live
# LAN host and its gateway port. The octets are ANCHORED on purpose: the board row's loose spelling
# `\b(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.)` matches ordinary prose list numbering
# ("10. **Do not grade your own homework.**") and can never pass on this tree — 626 hits against 4
# real ones. A gate that cannot pass is decoration, so the criterion is the per-octet pattern below.
cf050_publish_gate() {
  local root=$1 baseline=$2 H I repair_paths count paths repair_count
  # Grade the index as publication truth. A committed leak that the index no longer carries is a
  # staged repair, while a committed leak still carried by the index remains a refusal (CF-422).
  # A host-home leak is an absolute /home/<name>/ that is not part of a larger path expression, so
  # "$tmpd/fakeroot/repo" (a scratch-relative path) must not be read as a leak.
  local pat='(^|[^A-Za-z0-9])/home/[a-z][a-z0-9_-]*/'
  local addr='\b((192\.168)|(10\.[0-9]{1,3})|(172\.(1[6-9]|2[0-9]|3[01])))\.[0-9]{1,3}\.[0-9]{1,3}\b'
  local excl=(':!.gitreins/**' ':!.coding-hermes/board/**' ':!.coding-hermes/evidence/**')
  # An audit report's job is to quote the leak it reports, so docs/audits keeps the address it
  # names. The published handbook, the scripts and the tests do not get that exemption.
  # CF-493: `.coding-hermes/evidence/**` is exempt from BOTH arms — absolute host-home paths and
  # private-address literals — because an evidence transcript's job is to quote the run it records,
  # including the paths and addresses that run touched; redacting it would make the evidence
  # inauthentic. That exemption is the evidence subtree alone: the board keeps its own exclusion
  # and every other path, `.coding-hermes/` included, is still graded by both arms.
  local excl_addr=(':!.gitreins/**' ':!.coding-hermes/board/**' ':!.coding-hermes/evidence/**' ':!docs/audits/**')
  # Options must precede the pattern: `git grep <pattern> --cached` reads --cached as a pathspec.
  H=$(git -C "$root" grep -lIE "$pat" HEAD -- . "${excl[@]}" 2>/dev/null \
    | sed 's/^HEAD://' | sort -u || true)
  I=$(git -C "$root" grep --cached -lIE "$pat" -- . "${excl[@]}" 2>/dev/null \
    | sort -u || true)
  count=$(printf '%s\n' "$I" | grep -c . || true)
  paths=$(printf '%s\n' "$I" | sed -n '1,10p' | tr '\n' ' ')
  if [ "$count" -gt "$baseline" ]; then
    say "  FAIL  publish paths — baseline $baseline, current $count; paths: ${paths% }"
    return 1
  fi
  repair_paths=$(comm -23 <(printf '%s\n' "$H") <(printf '%s\n' "$I") | sed '/^$/d')
  repair_count=$(printf '%s\n' "$repair_paths" | grep -c . || true)
  if [ "$repair_count" -gt 0 ]; then
    repair_paths=$(printf '%s\n' "$repair_paths" | sed -n '1,10p' | tr '\n' ' ')
    repair_word=path
    [ "$repair_count" -eq 1 ] || repair_word='paths'
    say "  PASS  publish paths — baseline $baseline, current $count (REPAIR: $repair_count committed $repair_word staged for removal: ${repair_paths% })"
  else
    say "  PASS  publish paths — baseline $baseline, current $count"
  fi
  # CF-470: the private-IPv4 family, graded with the same index+HEAD union and the same staged-repair
  # semantics, so the commit that redacts an address is not refused by the gate it is fixing. The FAIL
  # row names the pattern AND every offending file:line — a bare count sends the reader back to grep.
  local a_head a_index a_hits a_count a_repair a_word
  # Options must precede the pattern: `git grep <pattern> --cached` reads --cached as a pathspec.
  a_head=$(git -C "$root" grep -nIE "$addr" HEAD -- . "${excl_addr[@]}" 2>/dev/null \
    | sed -E 's/^HEAD:([^:]+):([0-9]+):.*/\1:\2/' | sort -u || true)
  a_index=$(git -C "$root" grep --cached -nIE "$addr" -- . "${excl_addr[@]}" 2>/dev/null \
    | sed -E 's/^([^:]+):([0-9]+):.*/\1:\2/' | sort -u || true)
  a_count=$(printf '%s\n' "$a_index" | grep -c . || true)
  if [ "$a_count" -gt 0 ]; then
    a_hits=$(printf '%s\n' "$a_index" | sed -n '1,10p' | tr '\n' ' ')
    say "  FAIL  publish paths — private IPv4 — pattern: $addr — baseline 0, current $a_count; paths: ${a_hits% }"
    return 1
  fi
  a_repair=$(comm -23 <(printf '%s\n' "$a_head" | cut -d: -f1 | sort -u) \
    <(printf '%s\n' "$a_index" | cut -d: -f1 | sort -u) | sed '/^$/d')
  a_count=$(printf '%s\n' "$a_repair" | grep -c . || true)
  if [ "$a_count" -gt 0 ]; then
    a_word=path
    [ "$a_count" -eq 1 ] || a_word='paths'
    a_hits=$(printf '%s\n' "$a_repair" | sed -n '1,10p' | tr '\n' ' ')
    say "  PASS  publish paths — private IPv4 — baseline 0, current 0 (REPAIR: $a_count committed $a_word staged for removal: ${a_hits% })"
  else
    say "  PASS  publish paths — private IPv4 — baseline 0, current 0"
  fi
  return 0
}
say "61. the published tree does not add absolute host-home paths (CF-050)"
cf050_publish_gate "$HERE" 0 || selftest_fail
# Red proof: a committed fixture exercises the same git-grep path as HEAD. Build the path from
# pieces so this test does not itself seed the production tree with a host-specific literal.
cf050=$(mktemp -d)
git init -q -b trunk "$cf050/seed"
mkdir -p "$cf050/seed/docs"
printf '/%s/%s/fixture\n' home "${USER:-user}" > "$cf050/seed/docs/fixture.md"
git -C "$cf050/seed" add docs/fixture.md
git -C "$cf050/seed" -c user.name=fixture -c user.email=fixture@example.invalid commit -qm fixture
out=$(cf050_publish_gate "$cf050/seed" 0 2>&1); rc=$?
if [ "$rc" -ne 0 ] \
   && printf '%s\n' "$out" | grep -Eq '^  FAIL  publish paths — baseline 0, current 1; paths: docs/fixture\.md$'; then
  say "  PASS  seeded fixture -> FAIL names docs/fixture.md; gate is falsifiable"
else
  say "  FAIL  seeded fixture did not trigger the named publish-path row: $out"; selftest_fail
fi
# Blind-spot arm (CF-422): the leak is committed and only a clean file is staged. A gate that
# grades the index instead of the union reports PASS here, so this arm is the falsifier for the
# "the fix is not provable from a clean HEAD alone" failure mode the judge named.
printf 'clean\n' > "$cf050/seed/docs/clean.md"
git -C "$cf050/seed" add docs/clean.md
out=$(cf050_publish_gate "$cf050/seed" 0 2>&1); rc=$?
if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -Fq 'paths: docs/fixture.md'; then
  say "  PASS  staged clean file cannot hide a committed leak; gate grades index + HEAD"
else
  say "  FAIL  staged clean file hid the committed leak (exit $rc): $out"; selftest_fail
fi
git -C "$cf050/seed" reset -q docs/clean.md
rm -f "$cf050/seed/docs/clean.md"
git -C "$cf050/seed" rm -q docs/fixture.md
git -C "$cf050/seed" -c user.name=fixture -c user.email=fixture@example.invalid commit -qm clean
out=$(cf050_publish_gate "$cf050/seed" 0 2>&1); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -Fq '  PASS  publish paths — baseline 0, current 0'; then
  say "  PASS  removed fixture -> clean control passes"
else
  say "  FAIL  removed fixture did not restore PASS: $out"; selftest_fail
fi
# Repair arm: a committed leak that is removed in the index is safe to publish. The pre-fix union
# gate refuses this exact staged repair because HEAD still carries the leak.
cf050_repair="$cf050/repair"
git init -q -b trunk "$cf050_repair"
mkdir -p "$cf050_repair/docs"
printf '/%s/%s/repair\n' home "${USER:-user}" > "$cf050_repair/docs/leak.md"
git -C "$cf050_repair" add docs/leak.md
git -C "$cf050_repair" -c user.name=fixture -c user.email=fixture@example.invalid commit -qm fixture
git -C "$cf050_repair" rm -q docs/leak.md
out=$(cf050_publish_gate "$cf050_repair" 0 2>&1); rc=$?
if [ "$rc" -eq 0 ] \
   && printf '%s\n' "$out" | grep -Fq 'REPAIR: 1 committed path staged for removal: docs/leak.md'; then
  say "  PASS  staged removal -> committed leak is a named repair"
else
  say "  FAIL  staged removal did not open the repair path (exit $rc): $out"; selftest_fail
fi
# CF-470 arm (a): a committed private address must FAIL, and the row must name the pattern and the
# offending file:line. The octets are written as separate printf arguments for the same reason the
# host-home fixture builds its path from pieces: this test must not seed the tree it grades.
cf050_addr="$cf050/addr"
git init -q -b trunk "$cf050_addr"
mkdir -p "$cf050_addr/docs"
printf 'node_ip: %s.%s.%s.%s\n' 192 168 0 1 > "$cf050_addr/docs/leak.md"
git -C "$cf050_addr" add docs/leak.md
git -C "$cf050_addr" -c user.name=fixture -c user.email=fixture@example.invalid commit -qm fixture
out=$(cf050_publish_gate "$cf050_addr" 0 2>&1); rc=$?
if [ "$rc" -ne 0 ] \
   && printf '%s\n' "$out" | grep -Fq '  FAIL  publish paths — private IPv4 — pattern: ' \
   && printf '%s\n' "$out" | grep -Fq 'paths: docs/leak.md:1'; then
  say "  PASS  seeded private address -> FAIL names the anchored pattern and docs/leak.md:1; gate is falsifiable"
else
  say "  FAIL  a seeded private address did not trigger the named address row (exit $rc): $out"; selftest_fail
fi
# CF-470 arm (b): the anchor is load-bearing, so prose list numbering must NOT trip the gate. The row's
# loose spelling is measured on the same line (it matches) — that is why the anchored octets are the
# criterion and the loose one cannot be.
cf050_prose="$cf050/prose"
git init -q -b trunk "$cf050_prose"
mkdir -p "$cf050_prose/docs"
printf '%s\n' '10. **Do not grade your own homework.** The node reports what it did.' > "$cf050_prose/docs/prose.md"
git -C "$cf050_prose" add docs/prose.md
git -C "$cf050_prose" -c user.name=fixture -c user.email=fixture@example.invalid commit -qm fixture
out=$(cf050_publish_gate "$cf050_prose" 0 2>&1); rc=$?
cf050_loose=$(grep -cE '\b(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.)' "$cf050_prose/docs/prose.md" || true)
if [ "$rc" -eq 0 ] \
   && printf '%s\n' "$out" | grep -Fq '  PASS  publish paths — private IPv4 — baseline 0, current 0' \
   && [ "${cf050_loose:-0}" -ge 1 ]; then
  say "  PASS  prose list numbering does not trip the address arm; the loose spelling matches the same line ${cf050_loose}x and cannot pass"
else
  say "  FAIL  prose list numbering tripped the address arm or the loose spelling did not match (exit $rc, loose=${cf050_loose:-0}): $out"; selftest_fail
fi
# CF-470 arm (c): the staged-repair path must exist for the address family too, or the commit that
# redacts an address is refused by the gate it is fixing.
git -C "$cf050_addr" rm -q docs/leak.md
out=$(cf050_publish_gate "$cf050_addr" 0 2>&1); rc=$?
if [ "$rc" -eq 0 ] \
   && printf '%s\n' "$out" | grep -Fq 'private IPv4 — baseline 0, current 0 (REPAIR: 1 committed path staged for removal: docs/leak.md)'; then
  say "  PASS  staged removal of a private address -> named repair (a redaction commit is not self-refused)"
else
  say "  FAIL  staged address removal did not open the repair path (exit $rc): $out"; selftest_fail
fi
# CF-493 arm (a): `.coding-hermes/evidence/**` is exempt from BOTH arms. An evidence transcript
# records a run — including the host paths and the addresses that run touched — so redacting it
# would make the evidence inauthentic. Both leak families are placed under the exempt subtree here
# and each arm must still read a clean PASS row, not merely a nonzero exit.
cf050_ev="$cf050/evidence"
git init -q -b trunk "$cf050_ev"
mkdir -p "$cf050_ev/.coding-hermes/evidence/dogfood-run-1"
printf 'workspace: /%s/%s/fixture\n' home "${USER:-user}" \
  > "$cf050_ev/.coding-hermes/evidence/dogfood-run-1/proof.out"
printf 'node_ip: %s.%s.%s.%s\n' 192 168 0 1 \
  > "$cf050_ev/.coding-hermes/evidence/dogfood-run-1/probe.out"
git -C "$cf050_ev" add .coding-hermes/evidence
git -C "$cf050_ev" -c user.name=fixture -c user.email=fixture@example.invalid commit -qm fixture
out=$(cf050_publish_gate "$cf050_ev" 0 2>&1); rc=$?
if [ "$rc" -eq 0 ] \
   && printf '%s\n' "$out" | grep -Fq '  PASS  publish paths — baseline 0, current 0' \
   && printf '%s\n' "$out" | grep -Fq '  PASS  publish paths — private IPv4 — baseline 0, current 0'; then
  say "  PASS  evidence transcript -> host-home PASS and private IPv4 PASS under .coding-hermes/evidence/**"
else
  say "  FAIL  evidence transcript was not exempt from both arms (exit $rc): $out"; selftest_fail
fi
# CF-493 arm (b): the red control. The SAME content one directory OUTSIDE the exempt subtree is
# still graded, so what was added is a subtree exemption and not a disabled arm. The host-home row
# names the offending path; the address family is the arm that quotes a file:line, so it gets its
# own fixture and the same falsifier.
cf050_ev_red="$cf050/evidence-red"
git init -q -b trunk "$cf050_ev_red"
mkdir -p "$cf050_ev_red/docs"
printf 'workspace: /%s/%s/fixture\n' home "${USER:-user}" > "$cf050_ev_red/docs/leak.md"
git -C "$cf050_ev_red" add docs/leak.md
git -C "$cf050_ev_red" -c user.name=fixture -c user.email=fixture@example.invalid commit -qm fixture
out=$(cf050_publish_gate "$cf050_ev_red" 0 2>&1); rc=$?
if [ "$rc" -ne 0 ] \
   && printf '%s\n' "$out" | grep -Fq '  FAIL  publish paths — baseline 0, current 1; paths: docs/leak.md'; then
  say "  PASS  same content at docs/leak.md -> still FAIL naming docs/leak.md; the exemption is a subtree, not a disabled arm"
else
  say "  FAIL  the evidence exemption leaked outside the subtree (exit $rc): $out"; selftest_fail
fi
cf050_ev_red_addr="$cf050/evidence-red-addr"
git init -q -b trunk "$cf050_ev_red_addr"
mkdir -p "$cf050_ev_red_addr/docs"
printf 'node_ip: %s.%s.%s.%s\n' 192 168 0 1 > "$cf050_ev_red_addr/docs/leak.md"
git -C "$cf050_ev_red_addr" add docs/leak.md
git -C "$cf050_ev_red_addr" -c user.name=fixture -c user.email=fixture@example.invalid commit -qm fixture
out=$(cf050_publish_gate "$cf050_ev_red_addr" 0 2>&1); rc=$?
if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -Fq 'paths: docs/leak.md:1'; then
  say "  PASS  same content at docs/leak.md (address family) -> still FAIL quoting docs/leak.md:1"
else
  say "  FAIL  the address arm stopped quoting its offending file:line (exit $rc): $out"; selftest_fail
fi
# CF-493 arm (d): the staged-repair arm above (c) is unchanged and still asserted; this one adds
# the scope falsifier. The exemption is the evidence subtree alone. A leak under another
# `.coding-hermes/` path is still graded, so a later widening of that pathspec to the whole
# foreman-owned directory cannot pass here.
cf050_ev_scope="$cf050/evidence-scope"
git init -q -b trunk "$cf050_ev_scope"
mkdir -p "$cf050_ev_scope/.coding-hermes/notes"
printf 'workspace: /%s/%s/fixture\n' home "${USER:-user}" > "$cf050_ev_scope/.coding-hermes/notes/leak.md"
git -C "$cf050_ev_scope" add .coding-hermes/notes/leak.md
git -C "$cf050_ev_scope" -c user.name=fixture -c user.email=fixture@example.invalid commit -qm fixture
out=$(cf050_publish_gate "$cf050_ev_scope" 0 2>&1); rc=$?
if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -Fq 'paths: .coding-hermes/notes/leak.md'; then
  say "  PASS  .coding-hermes outside evidence is still graded -> FAIL names .coding-hermes/notes/leak.md"
else
  say "  FAIL  the evidence exemption widened to the whole .coding-hermes tree (exit $rc): $out"; selftest_fail
fi
rm -rf "$cf050"

# ch:trace row=CF-224 spec=F2/M1.S5 wave=none:serial test=tests/selftest.sh::section-62 doc=docs/OPERATIONS.md,specs/NODE.md prompt=~/.hermes/cache/scratch/code-factory-20261108-133437/brief-CF-224.txt evidence=docs/audits/cf-224-verify-transport-2026-11-08.md witness=none:offline-fixture verdict=none:foreman-runs-judge commit=none:self-referential-hash memory=none:foreman-writes-receipt
say "62. verify-node names its transport, and a probe that never leaves the node is a FAIL (CF-224)"
# The failure this closes: the verifier read `hostname -I` off the node and probed that address from
# the control host, so a bunker node (no LAN address by default) reported itself unverified while a
# completely green one printed `VERIFY: PASS` off a loopback address that answered on the CONTROL
# host. The arms below drive the REAL verifier over one fixture node home with a stub transport and
# a stub HTTP probe (no bunker, no network): the loopback fixture is measured twice — through the
# pre-fix verifier, which certifies it, and through this one, which refuses — and each transport is
# exercised for its PASS row and for its named unavailable row.
cf224=$(mktemp -d)
mkdir -p "$cf224/bin" "$cf224/tree" "$cf224/prefix" "$cf224/home/.hermes" "$cf224/seed-src/prompts"
cp -r "$HERE/scripts" "$cf224/tree/scripts"
rm -rf "$cf224/tree/scripts/__pycache__"
cp -r "$cf224/tree/scripts" "$cf224/prefix/scripts"
cf224_prefix=1
git -C "$HERE" show bf16c05:scripts/verify-node.sh > "$cf224/prefix/scripts/verify-node.sh" 2>/dev/null || cf224_prefix=0
# One stub transport for every leg: `hostname -I` answers FIXTURE_IP when one is set (the loopback
# arm), otherwise the body runs locally with the real positional convention — the freshness and seed
# legs then measure the fixture home exactly as they measure a node.
cat > "$cf224/bin/bunker" <<'EOF'
#!/usr/bin/env bash
if [ -n "${FIXTURE_IP:-}" ]; then
  for a in "$@"; do
    case "$a" in *hostname\ -I*) printf '%s\n' "$FIXTURE_IP"; exit 0 ;; esac
  done
fi
args=("$@")
i=0
while [ "$i" -lt "${#args[@]}" ]; do
  case "${args[$i]}" in bash|sh) break ;; esac
  i=$((i + 1))
done
[ "$i" -lt "${#args[@]}" ] || { printf 'stub bunker: no shell in argv\n' >&2; exit 2; }
shell="${args[$i]}"
body="${args[$((i + 2))]:-}"
rest=("${args[@]:$((i + 3))}")
exec "$shell" -c "$body" "${rest[@]}"
EOF
# One stub probe. `127.0.0.1:10800` is the INSIDE-the-node probe (the verifier's in-node diagnostic),
# anything else is the control-host probe the transport under test carries; the two are answered
# from different variables so an arm cannot confuse "the node answers itself" with "this host
# reached it".
cat > "$cf224/bin/curl" <<'EOF'
#!/usr/bin/env bash
o="" u=""
while [ $# -gt 0 ]; do
  case "$1" in
    -o) o="$2"; shift 2 ;;
    -*) shift ;;
    *) u="$1"; shift ;;
  esac
done
hp="${u#*://}"; hp="${hp%%/*}"
case "$hp" in 127.0.0.1:10800) inner=1 ;; *) inner=0 ;; esac
case "$u" in
  http://fixture.invalid:8767/health) c=200 ;;
  */api/system/stats) if [ "$inner" = 1 ]; then c="${CURL_IN_STATS:-401}"; else c="${CURL_STATS:-401}"; fi ;;
  *)                  if [ "$inner" = 1 ]; then c="${CURL_IN:-200}"; else c="${CURL_CODE:-200}"; fi ;;
esac
if [ -n "$o" ] && [ "$o" != /dev/null ]; then printf '%s' '{"status":"ok","auth_required":true}' > "$o"; fi
printf '%s' "$c"
EOF
chmod +x "$cf224/bin/bunker" "$cf224/bin/curl"
# The fixture node home: a real applied seed record and a clean checkout level with its origin, so
# steps 1/5/6 are green and the only thing any arm below moves is the transport.
printf 'prompts/foreman.md\n' > "$cf224/seed.manifest"
printf 'the foreman procedure\n' > "$cf224/seed-src/prompts/foreman.md"
python3 -B "$HERE/scripts/node_seed.py" build --manifest "$cf224/seed.manifest" \
  --repo-root "$cf224/seed-src" --out "$cf224/seed.tar" >/dev/null 2>&1
python3 -B "$HERE/scripts/node_seed.py" apply --tar "$cf224/seed.tar" \
  --record "$cf224/seed.tar.json" --home "$cf224/home" >/dev/null 2>&1
mkdir -p "$cf224/home/.node"
printf '%s\n' '{"bus":{"base":"http://fixture.invalid:8767"},"harness":{"name":"true","version":"true","binary":"/usr/bin/true"}}' > "$cf224/home/.node/node.json"
git init -q -b main --bare "$cf224/origin.git"
git clone -q "$cf224/origin.git" "$cf224/home/repo" 2>/dev/null
git -C "$cf224/home/repo" -c user.email=fixture@example.invalid -c user.name=fixture \
  commit -qm fixture --allow-empty
git -C "$cf224/home/repo" push -q -u origin main
git -C "$cf224/home/repo" fetch -q origin
cf224_run() {  # cf224_run <tree> [verify-node args...] — the fixture home is the "node"
  local tree="$1"; shift
  env -i PATH="$cf224/bin:$PATH" HOME="$cf224/home" FIXTURE_IP="${FIXTURE_IP:-}" \
    CURL_CODE="${CURL_CODE:-200}" CURL_IN="${CURL_IN:-200}" \
    CURL_STATS="${CURL_STATS:-401}" CURL_IN_STATS="${CURL_IN_STATS:-401}" \
    /bin/bash "$tree/scripts/verify-node.sh" --agent cf-fixture --server fixture "$@" 2>&1
}

# 1. The pre-fix control: this verifier had no transport at all, so an operator on a bunker could
#    not even declare one. That is the row's premise, measured rather than asserted.
if [ "$cf224_prefix" -eq 1 ]; then
  out=$(cf224_run "$cf224/prefix" --transport published-port --transport-address 203.0.113.9:10800); rc=$?
  if [ "$rc" -eq 2 ] && printf '%s\n' "$out" | grep -Fq 'unknown arg: --transport'; then
    say "  PASS  pre-fix bf16c05 has no --transport: exit $rc, 'unknown arg: --transport' (CF-224 premise)"
  else
    say "  FAIL  the pre-fix verifier did not refuse --transport (exit $rc): $(printf '%s\n' "$out" | head -2 | tr '\n' ' ')"
    selftest_fail
  fi
else
  say "  FAIL  pre-fix source bf16c05:scripts/verify-node.sh unavailable"; selftest_fail
fi

# 2. The wrong behaviour, recorded: a node that reports only loopback PASSes the pre-fix verifier
#    because the probe answered on THIS host — nothing names a transport, so nothing exposes it.
if [ "$cf224_prefix" -eq 1 ]; then
  out=$(FIXTURE_IP=127.0.0.1 cf224_run "$cf224/prefix"); rc=$?
  if [ "$rc" -eq 0 ] \
    && printf '%s\n' "$out" | grep -Fxq 'VERIFY: PASS' \
    && printf '%s\n' "$out" | grep -Fxq '  PASS  gateway_reachable — http://127.0.0.1:10800/api/status -> 200' \
    && ! printf '%s\n' "$out" | grep -q '^  PASS  transport'; then
    say "  PASS  pre-fix bf16c05 certifies a loopback-only node: VERIFY: PASS, exit $rc, no transport row (the fixture detects CF-224)"
  else
    say "  FAIL  the pre-fix loopback control did not pass (exit $rc): $(printf '%s\n' "$out" | grep -E '^(  (PASS|FAIL|WARN))|^VERIFY' | head -5 | tr '\n' ' ')"
    selftest_fail
  fi
fi

# 3. Same fixture, this verifier: a loopback address is not a transport, so the run cannot pass.
out=$(FIXTURE_IP=127.0.0.1 cf224_run "$cf224/tree"); rc=$?
if [ "$rc" -eq 3 ] \
  && printf '%s\n' "$out" | grep -Fq '  WARN  transport — node-address 127.0.0.1:10800 — refused:' \
  && printf '%s\n' "$out" | grep -Fq 'no LAN address for cf-fixture' \
  && printf '%s\n' "$out" | grep -Eq '^VERIFY: UNVERIFIED' \
  && ! printf '%s\n' "$out" | grep -Fxq 'VERIFY: PASS' \
  && ! printf '%s\n' "$out" | grep -Fq 'PASS  gateway_reachable'; then
  say "  PASS  a loopback-only node -> exit $rc, named transport refusal, VERIFY: UNVERIFIED (never a PASS row)"
else
  say "  FAIL  a loopback node was not refused as unverified (exit $rc): $(printf '%s\n' "$out" | grep -E '^(  (PASS|FAIL|WARN))|^VERIFY' | head -5 | tr '\n' ' ')"
  selftest_fail
fi

# 4. The local behaviour is preserved: a node on a reachable address still verifies, and the row now
#    says which transport carried the probe.
out=$(FIXTURE_IP=192.0.2.10 cf224_run "$cf224/tree"); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -Fxq 'VERIFY: PASS' \
  && printf '%s\n' "$out" | grep -Fxq '  PASS  transport — node-address 192.0.2.10:10800 — the node'"'"'s own address, probed from this host (the LAN case; a bunker node has no LAN address by default)' \
  && printf '%s\n' "$out" | grep -Fxq '  PASS  gateway_reachable — http://192.0.2.10:10800/api/status -> 200 (transport: node-address)'; then
  say "  PASS  a reachable node-address -> VERIFY: PASS, exit $rc, the row names node-address and the measured 200"
else
  say "  FAIL  a reachable node-address did not verify (exit $rc): $(printf '%s\n' "$out" | grep -E '^(  (PASS|FAIL|WARN))|^VERIFY' | head -5 | tr '\n' ' ')"
  selftest_fail
fi

# 5. A published port is the bunker transport: the probe runs HERE and the row names it.
out=$(cf224_run "$cf224/tree" --transport published-port --transport-address 203.0.113.9:10800); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -Fxq 'VERIFY: PASS' \
  && printf '%s\n' "$out" | grep -Fq '  PASS  transport — published-port 203.0.113.9:10800 — a port published on the bunker host, probed from this host (never inside the node)' \
  && printf '%s\n' "$out" | grep -Fxq '  PASS  gateway_reachable — http://203.0.113.9:10800/api/status -> 200 (transport: published-port)'; then
  say "  PASS  --transport published-port -> VERIFY: PASS, exit $rc, the gateway row names the transport and the code"
else
  say "  FAIL  a published port did not verify (exit $rc): $(printf '%s\n' "$out" | grep -E '^(  (PASS|FAIL|WARN))|^VERIFY' | head -5 | tr '\n' ' ')"
  selftest_fail
fi

# 6. An unavailable transport is NAMED, and no row prints a bare 000 (criterion 4).
out=$(CURL_CODE=000 cf224_run "$cf224/tree" --transport published-port --transport-address 203.0.113.9:10800); rc=$?
cf224_why=$(printf '%s\n' "$out" | grep -F '  WARN  gateway_reachable — no published port for cf-fixture:10800')
if [ "$rc" -eq 3 ] && [ -n "$cf224_why" ] \
  && printf '%s\n' "$out" | grep -Eq '^VERIFY: UNVERIFIED' \
  && ! printf '%s\n' "$out" | grep -Eq -- '-> 000|000000'; then
  say "  PASS  no published port -> exit $rc, 'no published port for cf-fixture:10800' in the row, and no 000 anywhere in the output"
else
  say "  FAIL  an unavailable published port was not named (exit $rc): $(printf '%s\n' "$out" | grep -E '^(  (PASS|FAIL|WARN))|^VERIFY' | head -5 | tr '\n' ' ')"
  selftest_fail
fi

# 7. A tunnel endpoint on THIS host is legal even when it is loopback, because the declaration says
#    what it is: the request still originates here and re-enters the node through the forward.
out=$(cf224_run "$cf224/tree" --transport tunnel --transport-address 127.0.0.1:18080); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -Fxq 'VERIFY: PASS' \
  && printf '%s\n' "$out" | grep -Fxq '  PASS  gateway_reachable — http://127.0.0.1:18080/api/status -> 200 (transport: tunnel)'; then
  say "  PASS  --transport tunnel 127.0.0.1:18080 -> VERIFY: PASS, exit $rc (a declared forward, not a node-internal loopback)"
else
  say "  FAIL  a declared tunnel endpoint did not verify (exit $rc): $(printf '%s\n' "$out" | grep -E '^(  (PASS|FAIL|WARN))|^VERIFY' | head -5 | tr '\n' ' ')"
  selftest_fail
fi

# 8. Criterion 3: a probe that never leaves the node is a FAIL, not a PASS — even though it measures
#    a 200 from the gateway's own loopback.
out=$(cf224_run "$cf224/tree" --transport bunker-exec); rc=$?
if [ "$rc" -eq 1 ] \
  && printf '%s\n' "$out" | grep -Fq '  FAIL  gateway_reachable — loopback inside the node -> 200 (transport: bunker-exec)' \
  && printf '%s\n' "$out" | grep -Fq 'a request that did not leave the node proves nothing about reachability, so this is a FAIL, not a PASS' \
  && printf '%s\n' "$out" | grep -Fxq 'VERIFY: FAIL (2)' \
  && ! printf '%s\n' "$out" | grep -Fq 'PASS  gateway_reachable' \
  && ! printf '%s\n' "$out" | grep -Eq '^VERIFY: (PASS|UNVERIFIED)'; then
  say "  PASS  --transport bunker-exec -> exit $rc, named loopback FAIL, VERIFY: FAIL (2) (never PASS, never UNVERIFIED)"
else
  say "  FAIL  an in-node loopback probe was not a FAIL (exit $rc): $(printf '%s\n' "$out" | grep -E '^(  (PASS|FAIL|WARN))|^VERIFY' | head -6 | tr '\n' ' ')"
  selftest_fail
fi

# 9. The transport flags fail closed as usage, so no run silently probes something nobody declared.
cf224_usage() {  # cf224_usage <expect-substring> [args...]
  local want="$1"; shift
  local got rc2
  got=$(FIXTURE_IP=192.0.2.10 cf224_run "$cf224/tree" "$@" 2>&1); rc2=$?
  [ "$rc2" -eq 2 ] && printf '%s\n' "$got" | grep -Fq -- "$want"
}
if cf224_usage '--transport must be node-address, published-port, tunnel or bunker-exec (got: bogus)' --transport bogus \
  && cf224_usage '--transport published-port needs --transport-address HOST:PORT' --transport published-port \
  && cf224_usage '--transport-address is used by --transport published-port|tunnel only' \
       --transport node-address --transport-address 203.0.113.9:10800; then
  say "  PASS  a bad transport, a missing address and an address with no transport are each exit 2 with a named refusal"
else
  say "  FAIL  the transport usage refusals did not all hold"; selftest_fail
fi
rm -rf "$cf224"
# END cf224-transport

# ch:trace row=CF-063 spec=specs/NODE.md#verifier-usage test=tests/selftest.sh::cf063-verify-node-usage doc=docs/handbook/chapters/M1-provisioning.md evidence=tests/selftest.sh::cf063-verify-node-usage witness=none:offline-fixture verdict=none:foreman-runs-judge commit=none:worker-sha memory=none:foreman-closeout STATUS=complete TIER=1 EVIDENCE=offline-fixture
# CF-063: the usage contract must be decided before BUNKER_SERVER, port, transport, or bunker use.
# The pre-fix source is run from the pinned base revision in an isolated prefix; the fixed source
# is exercised through its real adjacent lib.sh. Each outcome names the captured exit code and the
# exact first line, so a substring-only or shell-crash result cannot satisfy this arm.
say "  CF-063 verify-node usage is parse-first, environment-independent, and operational refusal remains named"
cf063=$(mktemp -d)
mkdir -p "$cf063/prefix/scripts" "$cf063/prefix/home"
if git -C "$HERE" show 5e112be2e7da734fa5fa3faec915ca1f58328229:scripts/verify-node.sh > "$cf063/prefix/scripts/verify-node.sh" 2>/dev/null \
  && cp "$HERE/scripts/lib.sh" "$cf063/prefix/scripts/lib.sh"; then
  chmod +x "$cf063/prefix/scripts/verify-node.sh"
  cf063_old_out=$(env -i PATH="$PATH" \
                    XDG_CACHE_HOME="${CF_TOOLCHAIN_CACHE:+$CF_TOOLCHAIN_CACHE/xdg-cache}" \
                    XDG_DATA_HOME="${CF_TOOLCHAIN_CACHE:+$CF_TOOLCHAIN_CACHE/xdg-data}" \
                    HOME="$cf063/prefix/home" /bin/bash "$cf063/prefix/scripts/verify-node.sh" --help 2>&1); cf063_old_rc=$?
  if [ "$cf063_old_rc" -eq 2 ] && printf '%s\n' "$cf063_old_out" | grep -Fxq 'unknown arg: --help'; then
    say "  PASS  CF-063 pre-fix verifier -> exit $cf063_old_rc, named unknown-arg control"
  else
    say "  FAIL  CF-063 pre-fix verifier did not reproduce unknown --help (exit $cf063_old_rc): $(printf '%s\n' "$cf063_old_out" | head -1)"
    selftest_fail
  fi
else
  say "  FAIL  CF-063 pre-fix source unavailable from 5e112be2:scripts/verify-node.sh"
  selftest_fail
fi
cf063_usage_line="usage: $HERE/scripts/verify-node.sh --agent ID [--server NAME] [--port P] [--transport T [--transport-address HOST:PORT]] [--artifact PATH] [--strict-freshness] [--strict-seed]"
cf063_check_usage() { # cf063_check_usage <label> [VAR=value ...] [script args...]
  local label="$1" got rc2 first arg
  local -a env_args=()
  shift
  while [ "$#" -gt 0 ]; do
    case "$1" in
      *=*) env_args+=("$1"); shift ;;
      *) break ;;
    esac
  done
  got=$(env -i PATH="$PATH" \
          XDG_CACHE_HOME="${CF_TOOLCHAIN_CACHE:+$CF_TOOLCHAIN_CACHE/xdg-cache}" \
          XDG_DATA_HOME="${CF_TOOLCHAIN_CACHE:+$CF_TOOLCHAIN_CACHE/xdg-data}" \
          HOME="$cf063/prefix/home" "${env_args[@]}" /bin/bash "$HERE/scripts/verify-node.sh" "$@" 2>&1); rc2=$?
  first=$(printf '%s\n' "$got" | head -1)
  if [ "$rc2" -eq 2 ] && [ "$first" = "$cf063_usage_line" ]; then
    say "  PASS  CF-063 $label -> usage, exit $rc2"
  else
    say "  FAIL  CF-063 $label -> exit $rc2, first line: $first"
    selftest_fail
  fi
}
cf063_check_usage bare
cf063_check_usage help --help
cf063_check_usage help-with-server BUNKER_SERVER=fixture --help
cf063_operational=$(env -i PATH="$PATH" \
                      XDG_CACHE_HOME="${CF_TOOLCHAIN_CACHE:+$CF_TOOLCHAIN_CACHE/xdg-cache}" \
                      XDG_DATA_HOME="${CF_TOOLCHAIN_CACHE:+$CF_TOOLCHAIN_CACHE/xdg-data}" \
                      HOME="$cf063/prefix/home" /bin/bash "$HERE/scripts/verify-node.sh" --agent fixture 2>&1); cf063_operational_rc=$?
if [ "$cf063_operational_rc" -eq 2 ] && printf '%s\n' "$cf063_operational" | grep -Fxq 'set BUNKER_SERVER or pass --server <name>'; then
  say "  PASS  CF-063 operational invocation -> exit $cf063_operational_rc, missing-server refusal names BUNKER_SERVER"
else
  say "  FAIL  CF-063 operational invocation lost its missing-server refusal (exit $cf063_operational_rc): $(printf '%s\n' "$cf063_operational" | head -1)"
  selftest_fail
fi
cf063_flag=$(env -i PATH="$PATH" \
               XDG_CACHE_HOME="${CF_TOOLCHAIN_CACHE:+$CF_TOOLCHAIN_CACHE/xdg-cache}" \
               XDG_DATA_HOME="${CF_TOOLCHAIN_CACHE:+$CF_TOOLCHAIN_CACHE/xdg-data}" \
               HOME="$cf063/prefix/home" /bin/bash "$HERE/scripts/verify-node.sh" \
  --agent fixture --server fixture --transport invalid 2>&1); cf063_flag_rc=$?
if [ "$cf063_flag_rc" -eq 2 ] && printf '%s\n' "$cf063_flag" | grep -Fq 'verify-node: --transport must be node-address, published-port, tunnel or bunker-exec (got: invalid)'; then
  say "  PASS  CF-063 --server alone satisfies the server guard before transport validation, exit $cf063_flag_rc"
else
  say "  FAIL  CF-063 --server alone did not reach transport validation (exit $cf063_flag_rc): $(printf '%s\n' "$cf063_flag" | head -1)"
  selftest_fail
fi
rm -rf "$cf063"

# ch:trace row=CF-133 spec=specs/ENVELOPE.md#result-node--reply_to-inbox test=tests/test_bus_result_delivery.py doc=docs/handbook/chapters/M2-dispatch.md#III.M2.S3 evidence=tests/test_bus_result_delivery.py::BusResultDeliveryTest::test_a1_completed_result_reaches_the_scheduler_inbox witness=none:local-fixture verdict=none:foreman-will-run-gitreins commit=none:worker-commit memory=none:foreman-close
# ch:trace row=CF-521 spec=specs/ENVELOPE.md#result-node--reply_to-inbox test=tests/test_bus_result_delivery.py::BusResultDeliveryTest::test_a8_observed_different_model_is_not_misattributed doc=docs/handbook/chapters/M2-dispatch.md#III.M2.S3 evidence=tests/test_bus_result_delivery.py witness=none:local-fixture verdict=none:foreman-runs-judge commit=none:worker-commit memory=none:foreman-close
# ch:trace row=CF-211 spec=specs/ENVELOPE.md#result-node--reply_to-inbox wave=none:serial-worker test=tests/test_bus_result_delivery.py doc=specs/ENVELOPE.md prompt=none:worker-brief evidence=tests/test_bus_result_delivery.py witness=none:local-fixture verdict=none:foreman-runs-judge commit=none:self-referential-hash memory=none:foreman-closeout
say "63. a node result completes a tick, fails one, and a wrong corr_id completes nothing (CF-211)"
# The scheduler always had the RECEIVING half: dispatch_leg.go polls its own inbox, correlates by
# in_reply_to / corr_id, acks and derives a verdict. What had never been exercised is the
# PRODUCING half — and two things were missing from it. The scheduler reads `payload["ok"]` and
# treats its ABSENCE as success, so a node that only said `"status": "failed"` had its failure
# closed as a COMPLETED tick; and a result was cached only AFTER delivery, so a refused or lost
# delivery re-ran the harness instead of re-sending the result. The fixture drives the REAL worker
# CLI against one stub relay that speaks crier's documented inbox surface, and models the
# scheduler's consumer from its own code (pinned by anchors in dispatch_leg.go when a checkout is
# present) plus the scheduler's own test names. No network, no credential, no live node.
cf211=$(mktemp -d)
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_bus_result_delivery.py" \
     >"$cf211/out" 2>&1; then
  say "  PASS  completed + failed results POST to reply_to before the ack; result attribution carries node host and harness model and correlates in the consumer mirror; a mismatched corr_id expires the tick and is named; refused/lost delivery retries with the same key and never re-runs the work"
else
  say "  FAIL  the result leg on the producing side (tests/test_bus_result_delivery.py)"
  selftest_fail
  sed 's/^/    | /' "$cf211/out"
fi
# ARM (red control): the SAME fixture against the revision this row was raised on. It must show no
# `ok`/`in_reply_to`/idempotency key, a failed gate read as a completed tick, and a redelivery that
# re-runs the harness — pointed at the fixed worker the control fails, so it discriminates.
if git -C "$HERE" show 9af58a0:scripts/node-bus-worker.py > "$cf211/node-bus-worker.py" 2>/dev/null; then
  if CF_BUS_WORKER_SOURCE="$cf211/node-bus-worker.py" CF_BUS_RESULT_PREFIX_CONTROL=1 \
       PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_bus_result_delivery.py" \
       >"$cf211/prefix" 2>&1; then
    say "  PASS  pre-fix 9af58a0 completes a failed gate and re-runs on redelivery (fixture detects CF-211)"
  else
    say "  FAIL  pre-fix control did not reproduce the result-leg defect"
    selftest_fail
    sed 's/^/    | /' "$cf211/prefix"
  fi
else
  say "  FAIL  pre-fix source unavailable (git show 9af58a0:scripts/node-bus-worker.py)"
  selftest_fail
fi
# The contract the arms assert is only the contract if the spec states it: the verdict field, the
# path home, the correlation rule, the durable-delivery rule and the ack-after-delivery rule.
cf211_doc_missing=""
for cf211_anchor in \
  '`ok` is the field the scheduler reads' \
  'POSTs the result envelope into the inbox named by the dispatch' \
  'never completes a tick' \
  'idempotency_key` derived from the **dispatch alone**' \
  'only after** its result' ; do
  grep -Fq -- "$cf211_anchor" "$HERE/specs/ENVELOPE.md" || cf211_doc_missing="$cf211_doc_missing [$cf211_anchor]"
done
if [ -z "$cf211_doc_missing" ]; then
  say "  PASS  specs/ENVELOPE.md states the verdict field, the path home, the correlation rule, the delivery budget/key and the ack-after-delivery rule"
else
  say "  FAIL  specs/ENVELOPE.md no longer documents:$cf211_doc_missing"
  selftest_fail
fi
rm -rf "$cf211"

# CF-359: the reply ladder is FOUR rungs at crier's door — sender, idempotency_key,
# X-Crier-Audience, and the signature over the FIVE-line transcript — and the shipped transcript()
# could only produce the four-line form, so a node with a configured audience could not sign what
# crier verifies. The same fixture also holds the two neighbouring rungs of the ladder that were
# still soft: a redelivery after an ack loss must not add a SECOND queue entry (crier's 24h
# idempotency window answers a repeat with the first accept, so the discriminating relay here does
# NOT dedupe — only then can a second entry be seen), and idle polls must back off with jitter
# instead of a fixed cadence that makes every node on a host wake together. Signatures are checked
# with OpenSSL, not with the worker's own signer, and the sleeps are the ones the real loop asks
# time.sleep for. No network, no credential, no live node.
cf359=$(mktemp -d)
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_bus_reply_ladder.py" >"$cf359/out" 2>&1; then
  say "  PASS  transcript() produces crier's five-line audience form and the signer sends the audience header only where crier signs it (OpenSSL-verified); a redelivery after an ack loss adds no second queue entry and still acks; idle polls back off with jitter, reset after a working poll and honour --backoff-max"
else
  say "  FAIL  the reply ladder / redelivery / backoff contract (tests/test_bus_reply_ladder.py)"
  selftest_fail
  sed 's/^/    | /' "$cf359/out"
fi
# ARM (red control): the SAME fixture against the revision this row was raised on. It must show no
# audience form at all, a SECOND queue entry on redelivery, and a fixed 2s interval — pointed at
# the fixed worker every one of those assertions fails, so the control discriminates.
if git -C "$HERE" show 2ce79472:scripts/node-bus-worker.py > "$cf359/node-bus-worker.py" 2>/dev/null; then
  if CF_BUS_WORKER_SOURCE="$cf359/node-bus-worker.py" CF_BUS_REPLY_LADDER_PREFIX_CONTROL=1 \
       PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_bus_reply_ladder.py" \
       >"$cf359/prefix" 2>&1; then
    say "  PASS  pre-fix 2ce79472 cannot sign the audience form, queues a second entry on redelivery and sleeps a fixed interval (fixture detects CF-359)"
  else
    say "  FAIL  pre-fix control did not reproduce the reply-ladder defect"
    selftest_fail
    sed 's/^/    | /' "$cf359/prefix"
  fi
else
  say "  FAIL  pre-fix source unavailable (git show 2ce79472:scripts/node-bus-worker.py)"
  selftest_fail
fi
rm -rf "$cf359"

# CF-521 red control: the decisive attribution arm must reject the builder that promoted CF_MODEL
# into served_model. A passing control means the old misattribution has returned.
cf521=$(mktemp -d)
if git -C "$HERE" show 9bccfae3:scripts/node-bus-worker.py > "$cf521/node-bus-worker.py" 2>/dev/null; then
  if PYTHONPATH="$HERE/scripts/harness${PYTHONPATH:+:$PYTHONPATH}" \
       CF_BUS_WORKER_SOURCE="$cf521/node-bus-worker.py" \
       CF_BUS_RESULT_ONLY_ARM=test_a8_observed_different_model_is_not_misattributed \
       PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_bus_result_delivery.py" \
       >"$cf521/red" 2>&1; then
    say "  FAIL  CF-521 red control: pre-fix builder passed the model-misattribution arm"
    selftest_fail
  elif grep -Fq 'misattribution:' "$cf521/red"; then
    say "  PASS  CF-521 red control: pre-fix builder fails the decisive model-misattribution arm"
    sed 's/^/    | /' "$cf521/red"
  else
    say "  FAIL  CF-521 red control failed for a reason other than model misattribution"
    selftest_fail
    sed 's/^/    | /' "$cf521/red"
  fi
else
  say "  FAIL  CF-521 pre-fix source unavailable (git show 9bccfae3:scripts/node-bus-worker.py)"
  selftest_fail
fi
rm -rf "$cf521"

# ch:trace row=CF-226 spec=specs/HARNESS.md#the-verdict-line wave=none:serial test=tests/harness/dsh-install-test.sh doc=specs/HARNESS-MATRIX.md#5-the-variable-contract--what-an-installer-and-a-harness-are-given prompt=none:worker-brief evidence=tests/harness/dsh-install-test.sh witness=none:local-fixture verdict=none:foreman-runs-judge commit=none:self-referential-hash memory=none:foreman-closeout
say "64. a credential-less --turn reaches the dsh adapter's documented SKIP before the §5 run set is required (CF-226)"
# CF-226: install-dsh.sh forced `cfv_validate contract` for --turn and called require_run_set in
# main, both BEFORE do_turn's credential gate — so with no credential the adapter exited 2
# "contract:required" and its documented SKIP (exit 3, specs/HARNESS.md "The verdict line") was
# unreachable. The adapter's own test asserted the SKIP, so the shipped test and the shipped
# subject disagreed; nothing in this suite ran that test, so the suite stayed green on the defect.
# This section runs the test file and then runs the SAME file against the pre-fix subject, where it
# must fail: a test that cannot fail on the defect is decoration (AGENTS.md rule 2). The test is
# hermetic here — a stub launcher reports the pin, so no credential, no network and no model turn.
dsh_env=(env -u DEEPSEEK_API_KEY -u CF_API_KEY_FILE -u CF_API_KEY -u DSH_API_KEY
         -u CF_MODEL -u CF_PROVIDER -u CF_WORKDIR -u CF_NAMESPACE -u CF_RUN_ID -u CF_LANE)
out=$("${dsh_env[@]}" bash "$HERE/tests/harness/dsh-install-test.sh" 2>&1); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q '^DSH-INSTALL-TEST: PASS' \
  && printf '%s\n' "$out" | grep -q '^  SKIP  no DeepSeek credential on this host'; then
  say "  PASS  tests/harness/dsh-install-test.sh is green ($(printf '%s\n' "$out" | grep -c '^  PASS') rows), with the live turn skipped by name"
else
  say "  FAIL  tests/harness/dsh-install-test.sh (exit $rc): $(printf '%s\n' "$out" | grep -E '^  FAIL|^DSH-INSTALL-TEST|^  SKIP' | head -4 | tr '\n' ' ')"
  selftest_fail
fi
# A green aggregate is not enough: the rows that decide the ordering must be present, so gutting
# the test into a bare `exit 0` cannot satisfy this section.
dsh_absent=""
for dsh_want in \
  'PASS  --turn reports SKIP with exit 3 when no credential exists' \
  'PASS  the run-set check does not pre-empt the credential gate' \
  'PASS  the skipped turn started nothing (the only launcher call was --version)' \
  'PASS  a credential-present --turn with no §5 run set is still refused' \
  'PASS  the refusal names every missing §5 run-set variable' ; do
  printf '%s\n' "$out" | grep -Fq -- "$dsh_want" || dsh_absent="$dsh_absent [$dsh_want]"
done
if [ -z "$dsh_absent" ]; then
  say "  PASS  the rows that decide the ordering are present: SKIP/3, no run-set refusal before it, nothing started, and the strict refusal kept"
else
  say "  FAIL  the dsh test did not print:$dsh_absent"
  selftest_fail
fi
# The red control: the same test file against the subject revision this row was raised on.
dsh_prefix=$(mktemp -d)
mkdir -p "$dsh_prefix/scripts/harness" "$dsh_prefix/tests/harness"
if git -C "$HERE" show 899bfe5:scripts/harness/install-dsh.sh > "$dsh_prefix/scripts/harness/install-dsh.sh" 2>/dev/null \
  && cp "$HERE/scripts/lib.sh" "$dsh_prefix/scripts/lib.sh" \
  && cp "$HERE/scripts/harness/harness-vars.sh" "$dsh_prefix/scripts/harness/harness-vars.sh" \
  && cp "$HERE/tests/harness/dsh-install-test.sh" "$dsh_prefix/tests/harness/dsh-install-test.sh"; then
  chmod +x "$dsh_prefix/scripts/harness/install-dsh.sh"
  rout=$("${dsh_env[@]}" bash "$dsh_prefix/tests/harness/dsh-install-test.sh" 2>&1); rrc=$?
  if [ "$rrc" -ne 0 ] \
    && printf '%s\n' "$rout" | grep -q 'refused the §5 run set before the credential gate'; then
    say "  PASS  pre-fix 899bfe5 fails the same test on the ordering row (exit $rrc) — this section discriminates"
  else
    say "  FAIL  pre-fix 899bfe5 did not fail the ordering row (exit $rrc): $(printf '%s\n' "$rout" | grep -E '^  FAIL|^DSH-INSTALL-TEST' | head -3 | tr '\n' ' ')"
    selftest_fail
  fi
else
  say "  FAIL  pre-fix source unavailable (git show 899bfe5:scripts/harness/install-dsh.sh)"
  selftest_fail
fi
rm -rf "$dsh_prefix"

say "65. resolver and ladder role tables stay in pair parity (CF-299)"
cf299=$(mktemp -d)
cf299_clean=$(python3 "$HERE/scripts/check_role_parity.py" 2>&1); cf299_clean_rc=$?
if [ "$cf299_clean_rc" -eq 0 ] && printf '%s\n' "$cf299_clean" | grep -q '^PASS role parity:'; then
  say "  PASS  clean role tables -> exit 0: $(printf '%s\n' "$cf299_clean" | grep '^PASS role parity:')"
else
  say "  FAIL  clean role tables -> exit $cf299_clean_rc: $cf299_clean"
  selftest_fail
fi
mkdir -p "$cf299/ladder/scripts" "$cf299/resolver/scripts" "$cf299/marker/scripts"
cp "$HERE/scripts/check_role_parity.py" "$cf299/ladder/scripts/check_role_parity.py"
cp "$HERE/scripts/check_role_parity.py" "$cf299/resolver/scripts/check_role_parity.py"
cp "$HERE/scripts/check_role_parity.py" "$cf299/marker/scripts/check_role_parity.py"
cp "$HERE/scripts/disk_floor.py" "$cf299/ladder/scripts/disk_floor.py"
cp "$HERE/scripts/project-node.sh" "$cf299/ladder/scripts/project-node.sh"
cp "$HERE/scripts/disk_floor.py" "$cf299/resolver/scripts/disk_floor.py"
cp "$HERE/scripts/project-node.sh" "$cf299/resolver/scripts/project-node.sh"
cp "$HERE/scripts/disk_floor.py" "$cf299/marker/scripts/disk_floor.py"
cp "$HERE/scripts/project-node.sh" "$cf299/marker/scripts/project-node.sh"
sed -i 's/builder) FLOOR_BUILTIN=10/builder) FLOOR_BUILTIN=12/' "$cf299/ladder/scripts/project-node.sh"
sed -i 's/"full": 20/"full": 25/' "$cf299/resolver/scripts/disk_floor.py"
sed -i 's/worker) FLOOR_BUILTIN=5/wkr) FLOOR_BUILTIN=5/' "$cf299/marker/scripts/project-node.sh"
cf299_ladder=$(python3 "$cf299/ladder/scripts/check_role_parity.py" --root "$cf299/ladder" 2>&1); cf299_ladder_rc=$?
cf299_resolver=$(python3 "$cf299/resolver/scripts/check_role_parity.py" --root "$cf299/resolver" 2>&1); cf299_resolver_rc=$?
cf299_marker=$(python3 "$cf299/marker/scripts/check_role_parity.py" --root "$cf299/marker" 2>&1); cf299_marker_rc=$?
if [ "$cf299_ladder_rc" -eq 1 ] && printf '%s\n' "$cf299_ladder" | grep -q '^FAIL role builder: resolver=10; ladder=12$'; then
  say "  PASS  ladder mutation -> exit 1: $(printf '%s\n' "$cf299_ladder" | grep '^FAIL role builder:')"
else
  say "  FAIL  ladder mutation -> exit $cf299_ladder_rc: $cf299_ladder"
  selftest_fail
fi
if [ "$cf299_resolver_rc" -eq 1 ] && printf '%s\n' "$cf299_resolver" | grep -q '^FAIL role full: resolver=25; ladder=20$'; then
  say "  PASS  resolver mutation -> exit 1: $(printf '%s\n' "$cf299_resolver" | grep '^FAIL role full:')"
else
  say "  FAIL  resolver mutation -> exit $cf299_resolver_rc: $cf299_resolver"
  selftest_fail
fi
if [ "$cf299_marker_rc" -eq 1 ] && printf '%s\n' "$cf299_marker" | grep -q '^FAIL role-set drift:'; then
  say "  PASS  case marker mutation -> exit 1: $(printf '%s\n' "$cf299_marker" | grep '^FAIL role-set drift:')"
else
  say "  FAIL  case marker mutation -> exit $cf299_marker_rc: $cf299_marker"
  selftest_fail
fi
cf299_dirty=$(git -C "$HERE" status --porcelain -- scripts/disk_floor.py)
if [ -z "$cf299_dirty" ]; then
  say "  PASS  fixture mutations stayed in scratch copies; tracked role-table files are unchanged"
else
  say "  FAIL  fixture mutation changed tracked files: $cf299_dirty"
  selftest_fail
fi
rm -rf "$cf299"

# CF-008 lifecycle arm: keep this inside the existing section census; supervisor, lease,
# process-group cancellation and destroy/create replay are one row-specific battery.
# The fixture owns every process and state file; live bunker state is intentionally UNVERIFIED.
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_node_lifecycle.py" >/dev/null 2>&1; then
  say "  PASS  CF-008 lifecycle supervisor restart evidence, TTL renewal/refusal, process-group cancellation and destroy/create replay"
else
  say "  FAIL  CF-008 lifecycle battery"
  selftest_fail
fi
# CF-398 arm: keep this inside the existing section census; evidence pointers are an
# additive board invariant, not a new numbered selftest section.
# CF-475: this arm grades the checker's CONTRACT on fixtures, never the live census.
# A finding resolves against events.jsonl PLUS the git-untracked .gitreins/history
# store, so the live derived count is a property of the checkout — 0 run dirs in a
# fresh clone or in CI, more in the checkout that owns the run directories — and an
# equality against it can only hold on the machine that measured it.
cf398_fixtures="$HERE/tests/fixtures/board_evidence"
cf398_scratch=$(mktemp -d)
cf398_ok=1
# The accepted id is read from the allowlist, so pruning the list cannot red the arm;
# the history root lives inside the scratch tree, so no run resolves by accident.
cf398_accepted_id=$(python3 -B -c 'import importlib.util, sys; spec = importlib.util.spec_from_file_location("bec", sys.argv[1]); module = importlib.util.module_from_spec(spec); spec.loader.exec_module(module); print(sorted(module.ACCEPTED_UNRESOLVED)[0] if module.ACCEPTED_UNRESOLVED else "")' "$HERE/scripts/board_evidence_check.py")
cf398_history="$cf398_scratch/no-history-store"
cf398_proof="an allowlisted finding set exits 0 (1 under --strict), "
if [ -n "$cf398_accepted_id" ]; then
  mkdir -p "$cf398_scratch/accepted/.coding-hermes/board"
  printf '%s\n' "{\"id\":\"$cf398_accepted_id\",\"status\":\"complete\",\"detail\":{\"evidence\":[{\"run_id\":\"cf398-accepted-unresolved-run\"}]}}" > "$cf398_scratch/accepted/.coding-hermes/board/tasks.jsonl"
  # (a) a finding set the allowlist fully accepts: exit 0 plain, exit 1 under --strict.
  cf398_acc_out=$(python3 -B "$HERE/scripts/board_evidence_check.py" --root "$cf398_scratch/accepted" --history-root "$cf398_history" --quiet-findings 2>&1); cf398_acc_rc=$?
  python3 -B "$HERE/scripts/board_evidence_check.py" --root "$cf398_scratch/accepted" --history-root "$cf398_history" --strict --quiet-findings >/dev/null 2>&1; cf398_acc_strict=$?
  [ "$cf398_acc_rc" -eq 0 ] || cf398_ok=0
  [ "$cf398_acc_strict" -eq 1 ] || cf398_ok=0
  printf '%s\n' "$cf398_acc_out" | grep -q '1 accepted findings of 1 findings, new=none, cleared=' || cf398_ok=0
  printf '%s\n' "$cf398_acc_out" | grep -q 'checked 1 complete rows, 1 unresolved' || cf398_ok=0
else
  # An empty allowlist means every complete row is evidenced. There is no accepted set
  # left to exercise, and the fixture arms below still carry the discrimination, so this
  # branch must not red the last row of debt someone closes (CF-475).
  cf398_proof="the allowlist is empty so no accepted set is exercised, "
fi
# (b) a complete row with an empty evidence pointer that is NOT allowlisted: the row
# is named and the strict run exits 1 (the CF-438 discrimination, fixture-driven).
cf398_zero_out=$(python3 -B "$HERE/scripts/board_evidence_check.py" --root "$cf398_fixtures/empty_evidence" --history-root "$cf398_history" --strict 2>&1); cf398_zero_rc=$?
# (c) one unresolvable run id that is NOT allowlisted: same shape.
cf398_unres_out=$(python3 -B "$HERE/scripts/board_evidence_check.py" --root "$cf398_fixtures/unresolvable" --history-root "$cf398_history" --strict 2>&1); cf398_unres_rc=$?
# (d) negative control: a run that resolves in events.jsonl is no finding, so neither
# mode fails — the arms above cannot pass by failing everything.
cf398_res_out=$(python3 -B "$HERE/scripts/board_evidence_check.py" --root "$cf398_fixtures/resolvable" --history-root "$cf398_history" --strict 2>&1); cf398_res_rc=$?
rm -rf "$cf398_scratch"
[ "$cf398_zero_rc" -eq 1 ] || cf398_ok=0
printf '%s\n' "$cf398_zero_out" | grep -q '^ZERO-EVIDENCE FIXTURE-EMPTY-EVIDENCE$' || cf398_ok=0
printf '%s\n' "$cf398_zero_out" | grep -q 'new=FIXTURE-EMPTY-EVIDENCE, cleared=' || cf398_ok=0
[ "$cf398_unres_rc" -eq 1 ] || cf398_ok=0
printf '%s\n' "$cf398_unres_out" | grep -q '^UNRESOLVED FIXTURE-UNRESOLVED missing-fixture-run$' || cf398_ok=0
printf '%s\n' "$cf398_unres_out" | grep -q 'new=FIXTURE-UNRESOLVED, cleared=' || cf398_ok=0
[ "$cf398_res_rc" -eq 0 ] || cf398_ok=0
printf '%s\n' "$cf398_res_out" | grep -q 'checked 1 complete rows, 0 unresolved' || cf398_ok=0
if [ "$cf398_ok" -eq 1 ]; then
  say "  PASS  CF-398 evidence checker contract on fixtures: ${cf398_proof}an unaccepted empty-evidence row and an unaccepted unresolved run exit 1 naming the row, and a run that resolves in events.jsonl is no finding"
else
  say "  FAIL  CF-398 evidence checker contract on fixtures (accepted ${cf398_acc_rc:-skipped}/strict ${cf398_acc_strict:-skipped}, empty-evidence $cf398_zero_rc, unresolved $cf398_unres_rc, resolvable $cf398_res_rc)"
  selftest_fail
fi

# P5G-02 durable records: execute the handbook's offline oracle. Its scratch-free
# checks prove the recovery table is present, complete and traceable.
say "durable records and crash recovery oracle is checkable (P5G-02)"
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_durable_records_vector.py"; then
  say "  PASS  P5G-02 durable-record vector and trace marker"
else
  say "  FAIL  P5G-02 durable-record vector or trace marker"
  selftest_fail
fi

# P5G-07 backup/restore: recompute the CV-06-B digest chain, then prove the same
# checker fails when a copy's store_sha256 claim no longer matches the bytes it
# covers. Unnumbered on purpose: the CF-198 arm census counts numbered headers.
say "backup and restore vector recomputes the F15 manifest digests (P5G-07)"
cfp507=$(mktemp -d)
cp "$HERE/docs/handbook/contract-vectors.json" "$cfp507/contract-vectors.json"
python3 -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p, encoding="utf-8")); next(v for v in d["vectors"] if v.get("id")=="CV-06-B")["store_sha256"]="0"*64; json.dump(d, open(p,"w",encoding="utf-8"), indent=2); open(p,"a",encoding="utf-8").write("\n")' "$cfp507/contract-vectors.json"
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_backup_restore_vector.py"; then
  cfp507_clean_rc=0
else
  cfp507_clean_rc=$?
fi
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_backup_restore_vector.py" "$cfp507/contract-vectors.json" >"$cfp507/corrupt-output" 2>&1; then
  cfp507_corrupt_rc=0
else
  cfp507_corrupt_rc=$?
fi
if [ "$cfp507_clean_rc" -eq 0 ] && [ "$cfp507_corrupt_rc" -eq 1 ] && grep -q "CV-06-B store_sha256 recomputes to" "$cfp507/corrupt-output"; then
  say "  PASS  P5G-07 F15 digest chain recomputed (repo vector exit $cfp507_clean_rc) and the corrupt-copy control fails naming the store_sha256 mismatch (exit $cfp507_corrupt_rc)"
else
  say "  FAIL  P5G-07 F15 vector arms (repo vector exit $cfp507_clean_rc, corrupt copy exit $cfp507_corrupt_rc)"
  selftest_fail
fi

# P5G-13 resident foreman contract: execute the checker, then prove its
# fail-closed identity/version controls catch weakened scratch copies.
say "resident foreman cancellation and reboot contract is wired and fail-closed (P5G-13)"
cfp513=$(mktemp -d)
mkdir -p "$cfp513/tests" "$cfp513/docs/handbook/chapters"
cp "$HERE/tests/test_resident_foreman_contract.py" "$cfp513/tests/test_resident_foreman_contract.py"
cp "$HERE/docs/handbook/contract-vectors.json" "$cfp513/docs/handbook/contract-vectors.json"
cp "$HERE/docs/handbook/chapters/M2-dispatch.md" "$cfp513/docs/handbook/chapters/M2-dispatch.md"
cp "$HERE/docs/handbook/chapters/M5-harness.md" "$cfp513/docs/handbook/chapters/M5-harness.md"
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_resident_foreman_contract.py" >"$cfp513/clean" 2>&1; then
  say "  PASS  resident foreman checker executes 8 tests"
else
  say "  FAIL  resident foreman checker did not pass"
  selftest_fail
  sed 's/^/    | /' "$cfp513/clean"
fi
sed -i 's/"native_session_id", //' "$cfp513/docs/handbook/contract-vectors.json"
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$cfp513/tests/test_resident_foreman_contract.py" >"$cfp513/native-session-control" 2>&1; then
  say "  FAIL  dropping native_session_id passed the checker"
  selftest_fail
else
  say "  PASS  dropping native_session_id is rejected without touching the tree"
fi
cp "$HERE/docs/handbook/contract-vectors.json" "$cfp513/docs/handbook/contract-vectors.json"
sed -i 's/"expected_state_version"/"state_version"/g' "$cfp513/tests/test_resident_foreman_contract.py"
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$cfp513/tests/test_resident_foreman_contract.py" >"$cfp513/version-control" 2>&1; then
  say "  FAIL  weakening expected_state_version handling passed the checker"
  selftest_fail
else
  say "  PASS  weakening expected_state_version handling is rejected without touching the tree"
fi
rm -rf "$cfp513"

# CF-238: GitHub App mode is exercised in a hermetic fixture. It must refuse absent keys,
# insecure key modes, and tokens that cannot read the repository; the control must pass.
say "66. GitHub App mode refuses incomplete credentials and proves repository access"
for cf238_script in scripts/github-app-setup.sh scripts/github-app-refresh.sh; do
  bash -n "$HERE/$cf238_script" && say "  PASS  bash -n $cf238_script" || { say "  FAIL  bash -n $cf238_script"; selftest_fail; }
done
python3 -c 'import ast,sys; ast.parse(open(sys.argv[1]).read())' "$HERE/scripts/github-app-token.py" \
  && say "  PASS  scripts/github-app-token.py parses" || { say "  FAIL  github-app-token.py parse"; selftest_fail; }
cf238=$(mktemp -d)
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$cf238/key.pem" 2>/dev/null
openssl rsa -in "$cf238/key.pem" -pubout -out "$cf238/pub.pem" 2>/dev/null
chmod 600 "$cf238/key.pem"
cp "$cf238/key.pem" "$cf238/key644.pem"; chmod 644 "$cf238/key644.pem"
printf 'GITHUB_APP_ID=1\nGITHUB_APP_INSTALLATION_ID=2\nGITHUB_APP_PRIVATE_KEY_FILE=%s\n' "$cf238/missing.pem" > "$cf238/missing.env"
printf 'GITHUB_APP_ID=1\nGITHUB_APP_INSTALLATION_ID=2\nGITHUB_APP_PRIVATE_KEY_FILE=%s\n' "$cf238/key.pem" > "$cf238/good.env"
printf 'GITHUB_APP_ID=1\nGITHUB_APP_INSTALLATION_ID=2\nGITHUB_APP_PRIVATE_KEY_FILE=%s\n' "$cf238/key644.pem" > "$cf238/loose.env"
chmod 600 "$cf238"/*.env
out=$(python3 "$HERE/scripts/github-app-token.py" check --env-file "$cf238/missing.env" --api-base http://127.0.0.1:9 2>&1); rc=$?
if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -q 'FAIL  private_key_file'; then say "  PASS  absent key file refused"; else say "  FAIL  absent key file accepted"; selftest_fail; fi
out=$(python3 "$HERE/scripts/github-app-token.py" check --env-file "$cf238/loose.env" --api-base http://127.0.0.1:9 2>&1); rc=$?
if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -q '0644' && printf '%s\n' "$out" | grep -q 'chmod 600'; then say "  PASS  key mode 0644 refused with remediation"; else say "  FAIL  key mode 0644 accepted"; selftest_fail; fi
# The setup check must not claim success when the API returns 403 for the repository.
# Its hermetic API fixture is covered by the source-branch conformance arm; this local arm
# additionally proves --check cannot pass merely because the key parses.
out=$(bash "$HERE/scripts/github-app-setup.sh" --check --env-file "$cf238/missing.env" --api-base http://127.0.0.1:9 2>&1); rc=$?
if [ "$rc" -ne 0 ] && ! printf '%s\n' "$out" | grep -q 'SETUP: PASS'; then say "  PASS  --check refuses without measurable App/repository evidence"; else say "  FAIL  --check passed vacuously"; selftest_fail; fi
# A local API fixture proves the repository-read refusal is a real verdict, not a key/parser check.
cat > "$cf238/api.py" <<'PY'
import json, os, sys
from http.server import BaseHTTPRequestHandler, HTTPServer
class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass
    def reply(self, code, body):
        raw = json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)
    def do_POST(self):
        if self.path.endswith("/access_tokens"):
            self.reply(201, {"token": "fixture-app-token", "expires_at": "2030-01-01T00:00:00Z", "permissions": {"contents": "write", "pull_requests": "write", "metadata": "read"}})
        else:
            self.reply(404, {"message": "Not Found"})
    def do_GET(self):
        if self.path.startswith("/installation/repositories"):
            self.reply(200, {"repositories": [{"full_name": "fixture/repo"}]})
        elif self.path.startswith("/repos/fixture/repo"):
            self.reply(403 if os.environ.get("CF238_FORBID") == "1" else 200, {"message": "Resource not accessible by integration"})
        else:
            self.reply(404, {"message": "Not Found"})
HTTPServer(("127.0.0.1", int(sys.argv[1])), Handler).serve_forever()
PY
cf238_port=$(PYTHONDONTWRITEBYTECODE=1 python3 -B -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1]);s.close()')
PYTHONDONTWRITEBYTECODE=1 CF238_FORBID=1 python3 -B "$cf238/api.py" "$cf238_port" >"$cf238/api.log" 2>&1 &
cf238_api_pid=$!
cf238_api="http://127.0.0.1:$cf238_port"
printf 'GITHUB_APP_ID=1\nGITHUB_APP_INSTALLATION_ID=2\nGITHUB_APP_PRIVATE_KEY_FILE=%s/key.pem\n' "$cf238" > "$cf238/api.env"
chmod 600 "$cf238/api.env"
out=$(bash "$HERE/scripts/github-app-setup.sh" --check --env-file "$cf238/api.env" --repo fixture/repo --api-base "$cf238_api" 2>&1); rc=$?
if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -q 'FAIL  repo_read — GET /repos/fixture/repo -> 403' && ! printf '%s\n' "$out" | grep -q 'SETUP: PASS'; then say "  PASS  repository token 403 -> named repo_read FAIL, no setup PASS"; else say "  FAIL  repository token 403 was not a verdict (exit $rc)"; selftest_fail; fi
kill "$cf238_api_pid" 2>/dev/null; wait "$cf238_api_pid" 2>/dev/null

# CF-238 timer installation uses only fixture HOME and fixture command stubs.
mkdir -p "$cf238/home" "$cf238/bin"
printf '#!/bin/sh\n[ "$1" = info ]\n' > "$cf238/bin/bunker"
printf '#!/bin/sh\nexit 0\n' > "$cf238/bin/systemctl-ok"
printf '#!/bin/sh\nexit 1\n' > "$cf238/bin/systemctl-fail"
chmod 755 "$cf238/bin/"*
cf238_service="$cf238/home/.config/systemd/user/cf-github-app-refresh-fixture-node.service"
cf238_timer="${cf238_service%.service}.timer"
out=$(HOME="$cf238/home" PATH="$cf238/bin:$PATH" CF_SYSTEMCTL="$cf238/bin/systemctl-ok" bash "$HERE/scripts/github-app-refresh.sh" --install-timer --node fixture-node --server fixture-server 2>&1); rc=$?
if [ "$rc" -eq 0 ] && [ "$(stat -c %a "$cf238_service" 2>/dev/null)" = 644 ] && [ "$(stat -c %a "$cf238_timer" 2>/dev/null)" = 644 ] && grep -Fq -- '--node fixture-node --server fixture-server --min-age 2400 --quiet' "$cf238_service" && grep -Fxq 'OnUnitActiveSec=20min' "$cf238_timer"; then
  say "  PASS  CF-238 timer installation writes both units with node, server, age, cadence, mode"
else
  say "  FAIL  CF-238 timer installation: $out"; selftest_fail
fi
cf238_before=$(sha256sum "$cf238_service" "$cf238_timer" 2>/dev/null)
out=$(HOME="$cf238/home" PATH="$cf238/bin:$PATH" CF_SYSTEMCTL="$cf238/bin/systemctl-ok" bash "$HERE/scripts/github-app-refresh.sh" --install-timer --node fixture-node --server fixture-server 2>&1); rc=$?
cf238_after=$(sha256sum "$cf238_service" "$cf238_timer" 2>/dev/null)
if [ "$rc" -eq 0 ] && [ -n "$cf238_before" ] && [ "$cf238_before" = "$cf238_after" ] && printf '%s\n' "$out" | grep -q unchanged; then
  say "  PASS  CF-238 second timer installation leaves both hashes unchanged"
else
  say "  FAIL  CF-238 timer idempotence: $out"; selftest_fail
fi
out=$(HOME="$cf238/home" PATH="$cf238/bin:$PATH" CF_SYSTEMCTL="$cf238/bin/systemctl-fail" bash "$HERE/scripts/github-app-refresh.sh" --install-timer --node fixture-failure --server fixture-server 2>&1); rc=$?
if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -q 'FAIL  install_timer' && printf '%s\n' "$out" | grep -q 'unarmed' && ! printf '%s\n' "$out" | grep -Eq 'PASS|success|enabled'; then
  say "  PASS  CF-238 failed daemon-reload refuses and names unarmed timer"
else
  say "  FAIL  CF-238 daemon-reload refusal: $out"; selftest_fail
fi
out=$(HOME="$cf238/home" PATH="$cf238/bin:$PATH" CF_SYSTEMCTL="$cf238/bin/no-such-systemctl" bash "$HERE/scripts/github-app-refresh.sh" --install-timer --node fixture-nosys --server fixture-server 2>&1); rc=$?
if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -q 'FAIL  install_timer' && printf '%s\n' "$out" | grep -q 'unavailable' && [ ! -e "$cf238/home/.config/systemd/user/cf-github-app-refresh-fixture-nosys.service" ] && [ ! -e "$cf238/home/.config/systemd/user/cf-github-app-refresh-fixture-nosys.timer" ]; then
  say "  PASS  CF-238 absent systemctl refuses before writing any unit"
else
  say "  FAIL  CF-238 absent-systemctl refusal: $out"; selftest_fail
fi
out=$(HOME="$cf238/home" PATH="$cf238/bin:$PATH" bash "$HERE/scripts/github-app-setup.sh" --check --node fixture-node --env-file "$cf238/missing.env" --api-base http://127.0.0.1:9 2>&1)
if printf '%s\n' "$out" | grep -q 'PASS  refresh.*fixture-node'; then
  say "  PASS  CF-238 setup check accepts matching node and 20-minute cadence"
else
  say "  FAIL  CF-238 setup check matching timer: $out"; selftest_fail
fi
out=$(HOME="$cf238/home" PATH="$cf238/bin:$PATH" bash "$HERE/scripts/github-app-setup.sh" --check --node fixture-other --env-file "$cf238/missing.env" --api-base http://127.0.0.1:9 2>&1)
if printf '%s\n' "$out" | grep -q 'WARN  refresh.*different node.*fixture-other'; then
  say "  PASS  CF-238 setup check warns on wrong node"
else
  say "  FAIL  CF-238 setup check wrong-node mismatch: $out"; selftest_fail
fi
rm -rf "$cf238"

say "67. load_lane_config.py is read-only unless --apply is explicit (CF-304)"
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_lane_config_readonly.py"; then
  say "  PASS  CF-304 default and dry-run leave copied DBs byte-identical; --apply is scoped; red control caught"
else
  say "  FAIL  CF-304 lane configuration read-only fixture"
  selftest_fail
fi

# ch:trace row=CF-319 spec=docs/handbook/chapters/M7-github.md#M7-S1 wave=none:serial test=tests/test_github_app_check.py doc=docs/audits/code-factory-CF-319-fix-2026-11-13.md prompt=none:foreman-brief evidence=tests/test_github_app_check.py::arms-a-b-c witness=none:local-stub verdict=none:foreman-judges commit=none:foreman-commit memory=none:foreman-writes
say "68. github app check reads the named repo and fails closed (CF-319)"
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_github_app_check.py"; then
  say "  PASS  CF-319 GitHub App repository-read fixture arms A/B/C"
else
  say "  FAIL  CF-319 GitHub App repository-read fixture"
  selftest_fail
fi

say "69. node_env --check measures both target file modes and --apply repairs them (CF-268)"
cf268=$(mktemp -d)
mkdir -p "$cf268/home/.hermes"
printf 'ENV_MODEL_NAME=selftest-model\n' > "$cf268/profile"
printf 'MODEL_NAME=selftest-model\n' > "$cf268/home/.hermes/.env"
chmod 644 "$cf268/home/.hermes/.env"
envrun268() { env -i HOME="$cf268/home" PATH="$PATH" python3 "$HERE/scripts/node_env.py" "$@"; }

out=$(envrun268 --env-file "$cf268/profile" --check 2>&1); rc=$?
if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -q "FAIL  mode:$cf268/home/.hermes/.env — expected 600, found 644"; then
  say "  PASS  a. --check fails a 644 .env, names the path and mode 644 (exit $rc)"
else
  say "  FAIL  a. --check did not fail the 644 .env fixture (exit $rc): $(printf '%s' "$out" | tail -1)"; selftest_fail
fi

chmod 600 "$cf268/home/.hermes/.env"
out=$(envrun268 --env-file "$cf268/profile" --check 2>&1); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q "PASS  mode:$cf268/home/.hermes/.env — 600"; then
  say "  PASS  b. --check passes the 600 .env control (exit $rc)"
else
  say "  FAIL  b. --check did not pass the 600 .env control (exit $rc): $(printf '%s' "$out" | tail -1)"; selftest_fail
fi

chmod 644 "$cf268/home/.hermes/.env"
out=$(envrun268 --env-file "$cf268/profile" --apply 2>&1); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q "corrected $cf268/home/.hermes/.env to mode 600" \
  && printf '%s\n' "$out" | grep -q 'ENV: APPLIED' \
  && ! printf '%s\n' "$out" | grep -q 'already matches (no change)' \
  && [ "$(stat -c %a "$cf268/home/.hermes/.env")" = 600 ]; then
  say "  PASS  c. --apply reports the .env correction and leaves mode 600 (exit $rc)"
else
  say "  FAIL  c. --apply did not report and make the .env mode correction (exit $rc): $(printf '%s' "$out" | tail -1)"; selftest_fail
fi

out=$(envrun268 --env-file "$cf268/profile" --apply 2>&1); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q 'ENV: PASS — already matches (no change)' \
  && [ "$(stat -c %a "$cf268/home/.hermes/.env")" = 600 ]; then
  say "  PASS  d. second --apply is an idempotent no-op (exit $rc)"
else
  say "  FAIL  d. second --apply was not a no-op (exit $rc): $(printf '%s' "$out" | tail -1)"; selftest_fail
fi

printf 'model:\n  provider: cf-proxy\n' > "$cf268/home/.hermes/config.yaml"
chmod 644 "$cf268/home/.hermes/config.yaml"
out=$(envrun268 --env-file "$cf268/profile" --config-set model.provider=cf-proxy --check 2>&1); rc=$?
if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -q "FAIL  mode:$cf268/home/.hermes/config.yaml — expected 600, found 644"; then
  say "  PASS  e. --check fails a 644 config.yaml, names the path and mode 644 (exit $rc)"
else
  say "  FAIL  e. --check did not fail the 644 config.yaml fixture (exit $rc): $(printf '%s' "$out" | tail -1)"; selftest_fail
fi
rm -rf "$cf268"

say "74. handbook spine grades the selected corpus, not a hardcoded checkout (CF-432)"
cf432=$(mktemp -d)
mkdir -p "$cf432/handbook/chapters"
cp "$HERE"/docs/handbook/chapters/*.md "$cf432/handbook/chapters/"
sed -i 's/18 contract IDs/19 contract IDs/' "$cf432/handbook/chapters/M6-documentation.md"
out=$(cd / && python3 "$HERE/scripts/handbook_spine.py" --handbook "$cf432/handbook" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && printf '%s\n' "$out" | grep -q "M6-documentation: '19 contract'"; then
  say "  PASS  CF-432 dirty fixture from / finds planted count claim (exit $rc)"
else
  say "  FAIL  CF-432 dirty fixture did not name planted count claim (exit $rc): $out"; selftest_fail
fi
sed -i 's/19 contract IDs/18 contract IDs/' "$cf432/handbook/chapters/M6-documentation.md"
out=$(cd / && python3 "$HERE/scripts/handbook_spine.py" --handbook "$cf432/handbook" 2>&1); rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q '^findings=0'; then
  say "  PASS  CF-432 clean fixture from / reports findings=0"
else
  say "  FAIL  CF-432 clean fixture was not green (exit $rc): $out"; selftest_fail
fi
missing="$cf432/missing"
out=$(cd / && python3 "$HERE/scripts/handbook_spine.py" --handbook "$missing" 2>&1); rc=$?
if [ "$rc" -eq 2 ] && printf '%s\n' "$out" | grep -q "handbook corpus directory not found: $missing"; then
  say "  PASS  CF-432 missing corpus fails closed with a named error"
else
  say "  FAIL  CF-432 missing corpus was not named (exit $rc): $out"; selftest_fail
fi
if [ "$(grep -c 'expanduser(\"~/code-factory' "$HERE/scripts/handbook_spine.py")" -eq 0 ]; then
  say "  PASS  CF-432 hardcoded ~/code-factory corpus path is absent"
else
  say "  FAIL  CF-432 hardcoded corpus path remains"; selftest_fail
fi
rm -rf "$cf432"

say "75. node-create --harness names the adapter set it derived, and --help asks nothing of the environment (CF-125)"
# Three cases used to collapse into one row. A typo, a name specs/HARNESS.md declares while this
# tree ships no installer for it, and a name this tree ships are now three diagnoses. The real entry
# point runs in every arm; the second and third are produced hermetically by deleting ONE installer
# from a private copy of scripts/ + specs/ and putting it back, so the derivation — not a hard-coded
# name — decides the branch. The last arm is the pre-fix revision as the red control: it must still
# answer `unknown arg: --help` and report the typo as a missing staged file, or the arms prove
# nothing about the change.
cf125=$(mktemp -d)
mkdir -p "$cf125/tree/specs" "$cf125/home"
cp -R "$HERE/scripts" "$cf125/tree/scripts"
rm -rf "$cf125/tree/scripts/__pycache__"
cp "$HERE/specs/HARNESS.md" "$cf125/tree/specs/HARNESS.md"
# A bus URL and NO server host on purpose: a harness this tree ships reaches the documented
# `server_declared` abort, which is how "this name is on the shipped branch now" becomes observable.
cf125_create() {  # cf125_create <tree-root> <harness>
  env -i PATH=/usr/bin:/bin HOME="$cf125/home" CRIER_URL=http://crier.example:8767 \
    /bin/bash "$1/scripts/node-create.sh" --project fixture \
    --repo https://github.com/github/gitignore --harness "$2" 2>&1
}
cf125_help() {  # cf125_help <tree-root> <flag> — CRIER_URL and BUNKER_SERVER are both unset here
  env -i PATH=/usr/bin:/bin HOME="$cf125/home" /bin/bash "$1/scripts/node-create.sh" "$2" 2>&1
}

# a. typo -> the row says the name is unknown AND lists the adapters the tree ships, so the operator
# learns what to type instead of which file is missing.
out=$(cf125_create "$HERE" hermes-typo); rc=$?
row_typo=$(printf '%s\n' "$out" | grep -F '  FAIL  harness — ' | head -1)
if [ "$rc" -ne 0 ] \
  && [ "$(printf '%s\n' "$out" | grep -Fc '  FAIL  harness — ')" = 1 ] \
  && printf '%s\n' "$row_typo" | grep -Fq "'hermes-typo' is not an adapter" \
  && printf '%s\n' "$row_typo" | grep -Fq 'aider' \
  && printf '%s\n' "$row_typo" | grep -Fq 'opencode' \
  && ! printf '%s\n' "$row_typo" | grep -Fq 'declared in specs/HARNESS.md'; then
  say "  PASS  a. typo -> exit $rc, one FAIL harness row naming the adapters this tree ships"
else
  say "  FAIL  a. typo did not name the shipped adapter set (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

# b. spec-declared adapter with no installer in this tree -> a different row that cites the spec and
# CF-006 and does not read as a broken checkout.
rm -f "$cf125/tree/scripts/harness/install-aider.sh"
out=$(cf125_create "$cf125/tree" aider); rc=$?
row_declared=$(printf '%s\n' "$out" | grep -F '  FAIL  harness — ' | head -1)
if [ "$rc" -ne 0 ] \
  && printf '%s\n' "$row_declared" | grep -Fq "'aider' is declared in specs/HARNESS.md but this tree ships no installer for it (no scripts/harness/install-aider.sh); see CF-006" \
  && [ -n "$row_typo" ] && [ "$row_declared" != "$row_typo" ] \
  && ! printf '%s\n' "$out" | grep -Fq 'staged_set'; then
  say "  PASS  b. declared adapter with no installer -> exit $rc, a different row citing specs/HARNESS.md and CF-006"
else
  say "  FAIL  b. the declared-but-missing branch was not distinguished from a typo (exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

# c. the reverse direction: putting the installer back moves the SAME name onto the shipped branch.
# The manifest carries it and the create path reaches the documented server_declared abort, so the
# derivation is not stale in either direction.
cp "$HERE/scripts/harness/install-aider.sh" "$cf125/tree/scripts/harness/install-aider.sh"
staged_out=$(env -i PATH=/usr/bin:/bin HOME="$cf125/home" \
  /bin/bash "$cf125/tree/scripts/node-create.sh" --staged-files --harness aider 2>&1); staged_rc=$?
out=$(cf125_create "$cf125/tree" aider); rc=$?
if [ "$staged_rc" -eq 0 ] && printf '%s\n' "$staged_out" | grep -Fxq 'harness/install-aider.sh' \
  && [ "$rc" -eq 1 ] && ! printf '%s\n' "$out" | grep -Fq '  FAIL  harness — ' \
  && printf '%s\n' "$out" | grep -Fxq '  FAIL  server_declared — BUNKER_SERVER unset — no agent host to create the node on'; then
  say "  PASS  c. the restored installer makes the name shipped: manifest exit $staged_rc carries it, create reaches server_declared"
else
  say "  FAIL  c. the restored installer did not move the name onto the shipped branch (manifest exit $staged_rc, create exit $rc)"; selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi

# d. --help and -h exit 0 with both environment values unset, and the usage line names every flag
# the parser accepts — derived from the parser itself, so a flag added there without a usage line
# turns this arm red.
help_out=$(cf125_help "$HERE" --help); help_rc=$?
short_out=$(cf125_help "$HERE" -h); short_rc=$?
usage_line=$(printf '%s\n' "$help_out" | grep -E '^usage: ' | head -1)
parsed_flags=$(grep -oE '^[[:space:]]+--[a-z-]+[)|]' "$HERE/scripts/node-create.sh" \
  | sed -e 's/^[[:space:]]*//' -e 's/[)|]$//' | grep -vx -- '--help' | sort -u)
missing_flags=""
n_flags=$(printf '%s\n' "$parsed_flags" | grep -c .)
for flag in $parsed_flags; do
  printf '%s\n' "$usage_line" | grep -Fq -- "$flag" || missing_flags="$missing_flags $flag"
done
if [ "$help_rc" -eq 0 ] && [ "$short_rc" -eq 0 ] \
  && [ -n "$usage_line" ] && [ -z "$missing_flags" ] \
  && printf '%s\n' "$usage_line" | grep -Fq -- '--port' \
  && printf '%s\n' "$usage_line" | grep -Fq -- '--staged-files' \
  && ! printf '%s\n' "$help_out" | grep -Fq '  FAIL  ' \
  && ! printf '%s\n' "$help_out" | grep -Fq 'CRIER_URL unset'; then
  say "  PASS  d. --help and -h -> exit 0 with CRIER_URL/BUNKER_SERVER unset, usage line names all $n_flags parser flags"
else
  say "  FAIL  d. --help demanded the environment or omitted a flag (help exit $help_rc, -h exit $short_rc, missing:${missing_flags:- none})"; selftest_fail
  printf '%s\n' "$help_out" | sed 's/^/    | /'
fi

# e. red control: the revision the row was raised on must still show BOTH collapsed behaviours.
mkdir -p "$cf125/before"
cp -R "$HERE/scripts" "$cf125/before/scripts"
rm -rf "$cf125/before/scripts/__pycache__"
# Pair the pre-fix entry point with the project-node.sh of the SAME revision: the staged-set
# validator reads that file's $HERE references, and mixing revisions would red the control for the
# wrong reason (the CF-051 precedent).
git -C "$HERE" show c1890a52:scripts/project-node.sh > "$cf125/before/scripts/project-node.sh" 2>/dev/null || true
if git -C "$HERE" show c1890a52:scripts/node-create.sh > "$cf125/before/scripts/node-create.sh" 2>/dev/null; then
  before_help=$(cf125_help "$cf125/before" --help); before_help_rc=$?
  before_out=$(cf125_create "$cf125/before" hermes-typo); before_rc=$?
  if [ "$before_help_rc" -eq 2 ] \
    && printf '%s\n' "$before_help" | grep -Fq 'unknown arg: --help' \
    && ! printf '%s\n' "$before_help" | grep -qE '^usage: ' \
    && [ "$before_rc" -ne 0 ] \
    && printf '%s\n' "$before_out" | grep -Fq 'FAIL  staged_set — missing scripts/harness/install-hermes-typo.sh' \
    && ! printf '%s\n' "$before_out" | grep -Fq 'is not an adapter'; then
    say "  PASS  e. pre-fix revision c1890a52 answers 'unknown arg: --help' and reports the typo as a missing staged file (red control)"
  else
    say "  FAIL  e. pre-fix control did not reproduce the collapsed behaviour (help exit $before_help_rc, typo exit $before_rc)"; selftest_fail
    printf '%s\n' "$before_help" | sed 's/^/    | /'
    printf '%s\n' "$before_out" | sed 's/^/    | /'
  fi
else
  say "  FAIL  e. pre-fix source unavailable (git show c1890a52:scripts/node-create.sh)"; selftest_fail
fi
rm -rf "$cf125"

# ch:trace row=CF-473 spec=README.md#quick-start test=tests/selftest.sh::cf473-python-remedy doc=README.md prompt=none:worker-brief evidence=tests/selftest.sh witness=none:local-fixture verdict=none:foreman-verifies commit=none:self-referential-hash memory=none:foreman-owns
# BEGIN cf473-python-remedy
# Part of section 75: a numbered §76 would need a matching row in the plan-side arm census that
# `docs/audits/cf198-section-mapping.sh` compares against this file (and section 39 grades), so
# this arm rides the last section rather than moving the census the plan binds.
tmpd=$(mktemp -d)
cat > "$tmpd/python-3.14" <<'EOF'
#!/usr/bin/env bash
if [ "$1" = "--version" ]; then
  printf '%s\n' 'Python 3.14.9'
  exit 0
fi
printf 'unexpected interpreter invocation: %s\n' "$*" >&2
exit 1
EOF
chmod +x "$tmpd/python-3.14"

# a. the shipped adapter names the escape hatch on the row that fails
cf473_out=$(env HOME="$tmpd/fakeroot-a" HERMES_PYTHON_BIN="$tmpd/python-3.14" \
  /bin/bash "$HERE/scripts/harness/install-hermes.sh" --apply 2>&1); cf473_rc=$?
if [ "$cf473_rc" -ne 0 ] \
  && printf '%s\n' "$cf473_out" | grep -Fq 'FAIL  python' \
  && printf '%s\n' "$cf473_out" | grep -Fq 'HERMES_PYTHON_BIN=python3.12'; then
  say "  PASS  a. the out-of-range python row names HERMES_PYTHON_BIN=python3.12"
else
  say "  FAIL  a. the out-of-range python row shipped without the remedy (exit $cf473_rc)"; selftest_fail
  printf '%s\n' "$cf473_out" | sed 's/^/    | /'
fi

# b. red control: strip the remedy from a copy and the same assertion must fail
mkdir -p "$tmpd/tree"
cp -R "$HERE/scripts" "$tmpd/tree/scripts"
rm -rf "$tmpd/tree/scripts/__pycache__"
sed -i 's/found \$version[^"]*"/found $version"/' "$tmpd/tree/scripts/harness/install-hermes.sh"
cf473_red=$(env HOME="$tmpd/fakeroot-b" HERMES_PYTHON_BIN="$tmpd/python-3.14" \
  /bin/bash "$tmpd/tree/scripts/harness/install-hermes.sh" --apply 2>&1)
if printf '%s\n' "$cf473_red" | grep -Fq 'FAIL  python' \
  && ! printf '%s\n' "$cf473_red" | grep -Fq 'HERMES_PYTHON_BIN=python3.12'; then
  say "  PASS  b. with the remedy stripped the FAIL row no longer names it (red control)"
else
  say "  FAIL  b. the red control did not strip the remedy from the row"; selftest_fail
  printf '%s\n' "$cf473_red" | sed 's/^/    | /'
fi

# c. the README Quick start carries the same remedy, so the path is complete
cf473_readme=$(awk '/^## Quick start/,/^## Provisioning/' "$HERE/README.md" | grep -c 'HERMES_PYTHON_BIN' || true)
if [ "${cf473_readme:-0}" -ge 1 ] && [ "${cf473_readme:-0}" -lt 5 ]; then
  say "  PASS  c. README Quick start names HERMES_PYTHON_BIN ($cf473_readme occurrence)"
else
  say "  FAIL  c. README Quick start does not name the remedy (count ${cf473_readme:-0})"; selftest_fail
fi
rm -rf "$tmpd"
# END cf473-python-remedy

# BEGIN cf481-readme-trace-guard
# CF-481: CF-480 stripped a seven-marker ch:trace block (plus STATUS/TIER/EVIDENCE lines whose own
# evidence= was README.md) from the end of README.md. No arm reds if one comes back, so a single
# checker decides both directions here and the arms after the first are its red controls.
readme_trace_block() {  # $1=README -> prints each offending line, returns 1 if a trace block is present
  local readme="$1" hits
  hits=$(grep -nE '^(ch:trace|STATUS:|TIER:|EVIDENCE:)' "$readme" 2>/dev/null)
  [ -z "$hits" ] && return 0
  printf '%s\n' "$hits"
  return 1
}
say "76. README carries no traceability block (CF-481)"
if readme_trace_block "$HERE/README.md" >/dev/null; then
  say "  PASS  published README.md carries no ch:trace / STATUS: / TIER: / EVIDENCE: line"
else
  say "  FAIL  published README.md carries a traceability block again:"; selftest_fail
  readme_trace_block "$HERE/README.md" | sed 's/^/    | /'
fi

tmpd=$(mktemp -d)
# a. red control: one planted marker line must be caught by the same checker
cp "$HERE/README.md" "$tmpd/planted-marker.md"
printf '%s\n' 'ch:trace row=CF-999 spec=none test=none doc=README.md' >> "$tmpd/planted-marker.md"
cf481_planted=$(readme_trace_block "$tmpd/planted-marker.md"); cf481_rc=$?
if [ "$cf481_rc" -eq 1 ] && printf '%s\n' "$cf481_planted" | grep -Eq '^[0-9]+:ch:trace row=CF-999'; then
  say "  PASS  a. red control: a planted ch:trace line is rejected, exit $cf481_rc"
else
  say "  FAIL  a. red control: the planted ch:trace line was not named (exit $cf481_rc)"; selftest_fail
  printf '%s\n' "$cf481_planted" | sed 's/^/    | /'
fi
# b. red control: the prefix forms the old footer used, one fixture per prefix
for cf481_prefix in STATUS: TIER: EVIDENCE:; do
  cp "$HERE/README.md" "$tmpd/planted-prefix.md"
  printf '%s\n' "$cf481_prefix PASS" >> "$tmpd/planted-prefix.md"
  cf481_out=$(readme_trace_block "$tmpd/planted-prefix.md"); cf481_rc=$?
  if [ "$cf481_rc" -eq 1 ] && printf '%s\n' "$cf481_out" | grep -Fq ":$cf481_prefix"; then
    say "  PASS  b. red control: a planted $cf481_prefix line is rejected, exit $cf481_rc"
  else
    say "  FAIL  b. red control: a planted $cf481_prefix line was not named (exit $cf481_rc)"; selftest_fail
  fi
done
# c. non-vacuity control: the same words mid-sentence are prose, not a block, and must be accepted.
# Self-contained fixture: it must not inherit arm (a)'s state, so this arm varies one input only.
printf '%s\n' '# fixture' '' \
  'The old footer began with a `ch:trace` line and ended with `STATUS: PASS`.' > "$tmpd/prose.md"
if readme_trace_block "$tmpd/prose.md" >/dev/null; then
  say "  PASS  c. a mid-sentence mention is accepted (the check is anchored to line starts)"
else
  say "  FAIL  c. a mid-sentence mention was rejected (the check matches substrings)"; selftest_fail
fi
rm -rf "$tmpd"
# END cf481-readme-trace-guard

# BEGIN cf485-7b-pipe-grep-guard
# CF-485: section 7b decides whether the board gate rejected a fixture. Under `pipefail`, a
# producer feeding `grep -q` can report 1 for a payload that DOES match: grep exits on the first
# match, printf takes SIGPIPE (141), and the negation reads TRUE — a false PASS, which is the one
# direction these instruments exist to catch. CF-482 replaced those three pipelines with the
# board_fixture_verdict helper; nothing red-ed when the shape came back. This scanner names every
# line of the section 7b block that still feeds a producer into `grep -q`, `grep -Fq` or
# `grep -Fxq`. It reads with awk on purpose: a scanner built from `printf | grep -q` would
# itself exhibit the shape it rejects.
# Block boundaries are the same rule docs/audits/cf482-decider-differential.sh uses: from
# `say "7b.` to the line before the next `^say "` at column 0. Section 7b's later arms (the
# unterminated-tail loop) compare exact output with producer-piped `grep -Fxq` deliberately and
# sit outside this range.
cf485_7b_pipe_grep() {  # $1=selftest file -> "BLOCK <lines> OFFENDING <n>" then "line N: text" per hit
  awk '
    /^say "7b\./ { inblk = 1; seen = 1 }
    inblk && /^say "/ && !/^say "7b\./ { done_ = 1 }
    inblk && !done_ {
      nb++
      if ($0 ~ /\|[[:space:]]*grep[[:space:]]+-[A-Za-z]*q([[:space:]]|$)/) {
        m++; hits[m] = sprintf("line %d: %s", NR, $0)
      }
    }
    END {
      if (!seen) { print "NOBLOCK"; exit 3 }
      printf "BLOCK %d OFFENDING %d\n", nb, m
      for (i = 1; i <= m; i++) print hits[i]
    }
  ' "$1"
}
say "77. section 7b never pipes a producer into grep -q (CF-485)"
cf485_scan=$(cf485_7b_pipe_grep "$HERE/tests/selftest.sh"); cf485_rc=$?
cf485_block=$(printf '%s\n' "$cf485_scan" | awk '/^BLOCK /{print $2; exit}')
cf485_off=$(printf '%s\n' "$cf485_scan" | awk '/^BLOCK /{print $4; exit}')
if [ "$cf485_rc" -eq 0 ] && [ "${cf485_off:-x}" = 0 ] && [ "${cf485_block:-0}" -gt 0 ]; then
  say "  PASS  a. shipped tests/selftest.sh section 7b scans clean — block $cf485_block lines, 0 offending"
else
  say "  FAIL  a. shipped tests/selftest.sh section 7b feeds a producer into grep -q (block ${cf485_block:-?} lines, ${cf485_off:-?} offending, exit $cf485_rc)"; selftest_fail
  printf '%s\n' "$cf485_scan" | awk '!/^BLOCK /{print "    | " $0}'
fi
# b. red control: the shape is planted inside the block of a COPY of the shipped suite, after its
# `say "7b.` line, and the same scanner must report exactly that one line.
tmpd=$(mktemp -d)
cf485_plant="  if printf '%s\n' \"\$out\" | grep -q '^  PASS'; then leaked=1; fi"
CF485_PLANT="$cf485_plant" awk '{ print } /^say "7b\./ && !d { print ENVIRON["CF485_PLANT"]; d = 1 }' \
  "$HERE/tests/selftest.sh" > "$tmpd/planted-selftest.sh"
cf485_scan2=$(cf485_7b_pipe_grep "$tmpd/planted-selftest.sh"); cf485_rc2=$?
cf485_off2=$(printf '%s\n' "$cf485_scan2" | awk '/^BLOCK /{print $4; exit}')
cf485_hit2=$(printf '%s\n' "$cf485_scan2" | awk '/^line [0-9]+:/{print; exit}')
case $cf485_hit2 in
  *"grep -q '^  PASS'"*) cf485_named=1 ;;
  *) cf485_named=0 ;;
esac
if [ "$cf485_rc2" -eq 0 ] && [ "${cf485_off2:-x}" = 1 ] && [ "$cf485_named" -eq 1 ]; then
  say "  PASS  b. red control: the planted producer-piped grep -q is the one offending line — $cf485_hit2"
else
  say "  FAIL  b. red control: the planted producer-piped grep -q was not reported as exactly one offending line (offending ${cf485_off2:-?}, exit $cf485_rc2)"; selftest_fail
  printf '%s\n' "$cf485_scan2" | sed 's/^/    | /'
fi
rm -rf "$tmpd"
# END cf485-7b-pipe-grep-guard

say "78. configure_family commits one lane per transaction and a shortfall exits non-zero (CF-356)"
# ch:trace row=CF-356 spec=specs/NODE.md#workdir-targets test=tests/test_configure_family.py doc=docs/handbook/chapters/M2-dispatch.md#10-failure-modes-indications-and-recovery evidence=tests/test_configure_family.py::PerLaneTransactionTest::test_each_lane_is_committed_before_the_next_api_call witness=none:local-fixture verdict=none:foreman-will-run-gitreins commit=none:worker-commit memory=none:foreman-close
# The suite carries its own red control: it materialises the pre-fix body from the pinned
# revision (tests/test_configure_family.py PrefixSource) and requires that body to exit 0 with
# every lane unconfigured. A body that silently "passes" the new arms therefore cannot make
# this section green — the red arm fails instead.
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_configure_family.py" >"${TMPDIR:-/tmp}/cf356-suite.out" 2>&1; then
  say "  PASS  per-lane transaction, busy retry and non-zero shortfall exit (CF-356)"
else
  say "  FAIL  configure_family write contract (CF-356); suite output:"; selftest_fail
  sed 's/^/    | /' "${TMPDIR:-/tmp}/cf356-suite.out" | tail -20
fi

# P5G-16 canonical bytes and signature transcripts: run the shipped artifact-register
# probe over this handbook, then re-run it over a scratch copy of docs/ with the register
# section removed. The stripped copy is the same fixture shape the pre-fix blob at
# 6f6b1c04 produces (it carries no IV.2.9 at all), so the red arm does not depend on a
# retained git revision. Unnumbered on purpose: the CF-198 arm census counts numbered
# `say "N.` headers, and a new numbered section would red the section-mapping instrument.
say "the artifact register pins canonical bytes and signature transcripts for all six classes (P5G-16)"
p5g16_out="${TMPDIR:-/tmp}/p5g16-probe-clean.out"
if bash "$HERE/docs/audits/p5g16-artifact-register-probe.sh" >"$p5g16_out" 2>&1; then
  say "  PASS  arms A-D hold: register present, every citation resolves, no minted profile or tag, published bytes recompute"
else
  say "  FAIL  artifact-register probe rejected this tree (exit $?)"
  selftest_fail
  sed 's/^/    | /' "$p5g16_out" | tail -20
fi
p5g16_fix=$(mktemp -d)
cp -a "$HERE/docs" "$p5g16_fix/docs"
awk '/^### IV\.2\.9 /{skip=1} skip && /^#{1,3} / && !/^### IV\.2\.9 /{skip=0} !skip{print}' \
  "$HERE/docs/handbook/parts/IV-contract-register.md" \
  > "$p5g16_fix/docs/handbook/parts/IV-contract-register.md"
P5G16_ROOT="$p5g16_fix" bash "$HERE/docs/audits/p5g16-artifact-register-probe.sh" >"$p5g16_fix/red.out" 2>&1
p5g16_rc=$?
p5g16_arms=$(awk '/^P5G-16: FAIL/{sub(/^P5G-16: FAIL — arms /,""); sub(/ do not hold.*$/,""); print; exit}' "$p5g16_fix/red.out")
if [ "$p5g16_rc" -eq 1 ] && [ "$p5g16_arms" = "A,B" ] && grep -q "MISSING: no '### IV.2.9' heading" "$p5g16_fix/red.out"; then
  say "  PASS  red control: register section removed -> exit 1 naming arms $p5g16_arms and the missing IV.2.9 heading"
else
  say "  FAIL  red control: register section removed -> exit $p5g16_rc naming arms '${p5g16_arms:-none}' (want exit 1, arms A,B, missing-heading message)"
  selftest_fail
  sed 's/^/    | /' "$p5g16_fix/red.out" | tail -20
fi
rm -rf "$p5g16_fix"

# CF-510: a non-zero tally must NAME the arms it counts. Driven against the SHIPPED file — the
# helpers are extracted from tests/selftest.sh itself, so a recorder that stops naming, a
# reporter that stops printing, or a tally that stops calling the reporter all red this arm.
# The FAILIF (AC2): a run ending `SELFTEST: FAIL (n)` whose output names no arm is the defect.
# Unnumbered on purpose: the CF-198 arm census counts numbered `say "N.` headers.
# ch:trace row=CF-510 spec=docs/handbook/chapters/VIII-5-tests.md#7a-the-tally-names-its-arms test=tests/selftest.sh doc=docs/handbook/chapters/VIII-5-tests.md evidence=none:measured-in-this-chapter witness=none:local-hermetic-fixture verdict=none:foreman-runs-gitreins commit=none:worker-commit memory=none:foreman-writes-after-publication
say "the selftest tally names the failing arms it counts (CF-510)"
cf510_fix=$(mktemp -d)
{
  sed -n '/^say() {$/,/^}$/p' "$HERE/tests/selftest.sh"
  sed -n '/^selftest_fail() {$/,/^}$/p' "$HERE/tests/selftest.sh"
  sed -n '/^selftest_section_label() {$/,/^}$/p' "$HERE/tests/selftest.sh"
  sed -n '/^selftest_report_failures() {$/,/^}$/p' "$HERE/tests/selftest.sh"
} > "$cf510_fix/tally.sh"
cat > "$cf510_fix/driver.sh" <<'CF510_DRIVER'
#!/usr/bin/env bash
# Drives the extracted tally helpers with three counted failures: two labelled arms and one
# increment that printed no row of its own.
set -uo pipefail
fails=0
selftest_fail_arms=()
selftest_pending_fail=""
selftest_section="startup"
selftest_last_command="initialization"
. "$(dirname "$0")/tally.sh"
selftest_section="11. lane workdir targets: local paths AND remote user@host targets"
say "  FAIL  lane target contract"
selftest_fail
say "  PASS  a passing row must not donate its label to the next failure"
say "  FAIL  CF-266: hook did not run on commit"
selftest_fail
selftest_section="12. node disk floor resolves from CLI/env/config with fail-closed values"
selftest_last_command="python3 scripts/disk_floor.py resolve --cli 5.9G"
selftest_fail
selftest_report_failures "$fails"
printf "COUNT=%s\n" "$fails"
printf "GREEN-ROWS="; selftest_report_failures 0 | grep -c "^FAIL ARM  section=" || true
CF510_DRIVER
cf510_wired=$(awk '/^finish\(\) \{/,/^\}/' "$HERE/tests/selftest.sh" | grep -c 'selftest_report_failures "\$count"')
cf510_out=$(bash "$cf510_fix/driver.sh" 2>&1)
cf510_rc=$?
cf510_count=$(printf '%s\n' "$cf510_out" | awk -F= '/^COUNT=/{print $2; exit}')
cf510_green=$(printf '%s\n' "$cf510_out" | awk -F= '/^GREEN-ROWS=/{print $2; exit}')
cf510_names=$(printf '%s\n' "$cf510_out" | grep -c '^FAIL ARM  section=')
cf510_first=$(printf '%s\n' "$cf510_out" | grep '^FAIL ARM  section=' | sed -n 1p)
cf510_second=$(printf '%s\n' "$cf510_out" | grep '^FAIL ARM  section=' | sed -n 2p)
cf510_third=$(printf '%s\n' "$cf510_out" | grep '^FAIL ARM  section=' | sed -n 3p)
cf510_ok=1
[ "$cf510_rc" -eq 0 ] && [ "${cf510_count:-x}" = 3 ] && [ "${cf510_names:-x}" = 3 ] || cf510_ok=0
[ "${cf510_green:-x}" = 0 ] && [ "${cf510_wired:-x}" = 1 ] || cf510_ok=0
case "$cf510_first" in "FAIL ARM  section=11  lane target contract") ;; *) cf510_ok=0 ;; esac
case "$cf510_second" in "FAIL ARM  section=11  CF-266: hook did not run on commit") ;; *) cf510_ok=0 ;; esac
case "$cf510_third" in "FAIL ARM  section=12  counted with no FAIL row (last command: python3 scripts/disk_floor.py resolve --cli 5.9G)") ;; *) cf510_ok=0 ;; esac
if [ "$cf510_ok" -eq 1 ]; then
  say "  PASS  CF-510: 3 counted failures -> 3 named arms (sections 11,11,12; the unlabelled one names its section and command), 0 failures -> $cf510_green rows, reporter wired in finish()"
else
  say "  FAIL  CF-510: tally did not name its arms (rc $cf510_rc, count ${cf510_count:-?}, named ${cf510_names:-?}, green ${cf510_green:-?}, wired ${cf510_wired:-?})"
  selftest_fail
  printf '%s\n' "$cf510_out" | sed 's/^/    | /' | tail -20
fi
rm -rf "$cf510_fix"

# --- CF-522: guard budget invariant ---
say "79. guard hook budget strictly exceeds the test budget (CF-522)"
cf522_dir=$(mktemp -d)
cf522_green=$(python3 "$HERE/scripts/check_guard_budget.py" --config "$HERE/.gitreins/config.yaml" 2>&1); cf522_green_rc=$?
if [ "$cf522_green_rc" -eq 0 ]; then
  say "  PASS  a. live guard budget: $cf522_green"
else
  say "  FAIL  a. live guard budget (exit $cf522_green_rc): $cf522_green"; selftest_fail
fi
printf 'guards:\n  test_timeout: 1200\n  hook_timeout: 300\n' > "$cf522_dir/inverted.yaml"
cf522_red=$(python3 "$HERE/scripts/check_guard_budget.py" --config "$cf522_dir/inverted.yaml" 2>&1); cf522_red_rc=$?
if [ "$cf522_red_rc" -eq 1 ] && [[ "$cf522_red" == *'FAIL guard budget: hook_timeout=300s <= test_timeout=1200s'* ]]; then
  say "  PASS  b. inverted budgets rejected: $cf522_red"
else
  say "  FAIL  b. inverted budgets not rejected with both values (exit $cf522_red_rc): $cf522_red"; selftest_fail
fi
printf 'guards:\n  test_timeout: 1200\n  hook_timeout: 1200\n' > "$cf522_dir/equal.yaml"
printf 'guards:\n  test_timeout: 1200\n' > "$cf522_dir/missing.yaml"
cf522_equal=$(python3 "$HERE/scripts/check_guard_budget.py" --config "$cf522_dir/equal.yaml" 2>&1); cf522_equal_rc=$?
cf522_missing=$(python3 "$HERE/scripts/check_guard_budget.py" --config "$cf522_dir/missing.yaml" 2>&1); cf522_missing_rc=$?
if [ "$cf522_equal_rc" -eq 1 ] && [[ "$cf522_equal" == *'hook_timeout=1200s <= test_timeout=1200s'* ]] \
  && [ "$cf522_missing_rc" -eq 2 ] && [[ "$cf522_missing" == *'missing guards.hook_timeout'* ]]; then
  say "  PASS  c. equal budgets rejected (exit 1); missing hook_timeout named (exit 2)"
else
  say "  FAIL  c. equal or missing control (equal exit $cf522_equal_rc: $cf522_equal; missing exit $cf522_missing_rc: $cf522_missing)"; selftest_fail
fi
rm -rf "$cf522_dir"

# --- CF-131: a completion that echoes dispatch text refuses itself at the relay's guard ---
# crier's control-key pre-match scans the WHOLE deliver body, string values included (escaped
# `\"prompt\":` inside a value matches `stringified_json`), so one dispatch-controlled string
# quoted verbatim into a plaintext envelope field — a failing gate's `cmd`, a rejected `vars`
# value, a mismatched `workdir` — refuses the reply's own delivery: 403 GUARD_BLOCKED, the
# dispatch stays unacked, the same body is re-sent on every redelivery, the tick never settles.
# The node now names dispatch-controlled input by bounded identity in plain members, carries the
# verbatim text only in base64 `reply_b64`, and declines to POST a body carrying the guard's
# shapes. specs/ENVELOPE.md §Reserved field names states the rule (CF-131).
say "80. a completion reply never carries dispatch text in a plain member (CF-131)"
cf131=$(mktemp -d)
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_bus_completion_guard.py" \
     >"$cf131/out" 2>&1; then
  say "  PASS  poisoned-gate/poisoned-vars completions deliver bounded and close the tick FAILED; a completed run echoes no task text; the deliver tripwire declines a poisoned body; the dispatcher completion payload pins the bounded field set (tests/test_bus_completion_guard.py)"
else
  say "  FAIL  the completion guard on the producing side (tests/test_bus_completion_guard.py)"
  selftest_fail
  sed 's/^/    | /' "$cf131/out"
fi
# ARM (red control): the SAME fixture against the revision this row was raised on. It must show
# the guard refusing the poisoned completion 403 GUARD_BLOCKED with nothing stored and nothing
# acked — pointed at the fixed worker the control fails, so it discriminates.
if git -C "$HERE" show e6b23a80:scripts/node-bus-worker.py > "$cf131/node-bus-worker.py" 2>/dev/null; then
  if CF_BUS_WORKER_SOURCE="$cf131/node-bus-worker.py" \
       CF_COMPLETION_GUARD_PREFIX_CONTROL=1 \
       PYTHONPATH="$HERE/scripts/harness" \
       PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_bus_completion_guard.py" \
       >"$cf131/prefix" 2>&1; then
    say "  PASS  pre-fix e6b23a80 refuses the poisoned completion 403 GUARD_BLOCKED and never acks it (fixture detects CF-131)"
  else
    say "  FAIL  pre-fix control did not reproduce the completion-guard defect"
    selftest_fail
    sed 's/^/    | /' "$cf131/prefix"
  fi
else
  say "  FAIL  pre-fix source unavailable (git show e6b23a80:scripts/node-bus-worker.py)"
  selftest_fail
fi
# AC2's repeatable live probe: the same reply refused with the task body present (403
# GUARD_BLOCKED), accepted with it stripped (201), against a fresh relay every run.
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/probe_cf131_guard_roundtrip.py" \
     >"$cf131/probe" 2>&1; then
  say "  PASS  live probe: task body present refused 403 GUARD_BLOCKED, stripped accepted 201, pinned to crier's seed table (tests/probe_cf131_guard_roundtrip.py)"
else
  say "  FAIL  the CF-131 guard round-trip probe (tests/probe_cf131_guard_roundtrip.py)"
  selftest_fail
  sed 's/^/    | /' "$cf131/probe"
fi
# The contract the arms assert is only the contract if the spec states it.
cf131_doc_missing=""
for cf131_anchor in \
  'A result envelope therefore never' \
  'carries dispatch-controlled text in a plain (non-base64) member' \
  'the tick never settles' ; do
  grep -Fq -- "$cf131_anchor" "$HERE/specs/ENVELOPE.md" || cf131_doc_missing="$cf131_doc_missing [$cf131_anchor]"
done
if [ -z "$cf131_doc_missing" ]; then
  say "  PASS  specs/ENVELOPE.md §Reserved field names names the CF-131 failure mode and the no-dispatch-text rule"
else
  say "  FAIL  specs/ENVELOPE.md no longer documents:$cf131_doc_missing"
  selftest_fail
fi
rm -rf "$cf131"

# ch:trace row=CF-537 spec=specs/M13-chat-gateways.md#4-wiring wave=none:serial-worker test=tests/test_m13_bunker_gateways.py evidence=tests/test_m13_bunker_gateways.py witness=none:local-fixture-stub-transport verdict=none:foreman-runs-gitreins commit=none:worker-sha memory=none:foreman-closeout
say "M13 gateways: artifact emission, verification, provision and re-sync (CF-537)"
cf537=$(mktemp -d)
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_m13_bunker_gateways.py" \
     >"$cf537/out" 2>&1; then
  say "  PASS  generator emits the token-free sibling artifact; verify-node grades a merged node; node_gateways_merge merges byte-idempotently (re-sync no-op) and refuses token bytes; bunker-provision.sh merges the artifact at --apply, warns GATEWAY_TOKEN_REF_UNRESOLVED (never fatal), and leaves a gateway-less config untouched (tests/test_m13_bunker_gateways.py)"
else
  say "  FAIL  the M13 gateways legs (tests/test_m13_bunker_gateways.py)"
  selftest_fail
  sed 's/^/    | /' "$cf537/out"
fi
rm -rf "$cf537"

# CF-544: one ordering rule. M4 §15.2 (ascending (created_seq, task_id), "The
# ordering does not include priority"), the schema const (the declared only home
# of the literal), and the CV-04/CV-19 vectors — digests included — must state
# the SAME rule. This arm is unnumbered on purpose: the CF-198 census counts
# numbered sections, and this is a consistency pin, not a numbered row.
say "M4 claim ordering: chapter §15.2 and the CV-04 claim vectors state one rule (CF-544)"
cf544=$(mktemp -d)
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_claim_ordering_consistency.py" \
     >"$cf544/out" 2>&1; then
  say "  PASS  schema const, CV-04-A/CV-04-D canonical digests and M4 §15.2 all state 'created_seq ASC, id ASC; dependencies must be settled; correction retains its original worker' with priority excluded (tests/test_claim_ordering_consistency.py)"
else
  say "  FAIL  the claim-ordering surfaces disagree (tests/test_claim_ordering_consistency.py)"
  selftest_fail
  sed 's/^/    | /' "$cf544/out"
fi
# Red control: a fixture copy of the chapter whose §15.2 ordering sentence is
# reverted to the priority-first rule must make the checker exit non-zero
# NAMING BOTH SURFACES — pointed at the fixed tree the control fails.
sed 's/The ordering does not include priority\./Claims are ranked by priority DESC, created_seq ASC, id ASC; dependencies must be settled; correction retains its original worker./' \
  "$HERE/docs/handbook/chapters/M4-board.md" > "$cf544/M4-board.md"
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_claim_ordering_consistency.py" \
     "$HERE/docs/handbook/contract-vectors.json" "$cf544/M4-board.md" \
     >"$cf544/red" 2>&1; then
  say "  FAIL  reverted-chapter control did not reproduce the disagreement"
  selftest_fail
else
  say "  PASS  reverted-chapter control: the checker refuses the priority-first rule naming §15.2 and the schema/vectors (fixture detects CF-544)"
  sed 's/^/    | /' "$cf544/red"
fi
# Red control, nested surface: CV-19-A carries the normative literal one level
# down at group_claim.ordering — reintroducing the priority-first rule there
# must fail too, not only the top-level/embedded spellings.
python3 - "$HERE/docs/handbook/contract-vectors.json" "$cf544/vectors-nested.json" <<'PYCF544'
import json, sys
doc = json.load(open(sys.argv[1]))
for vec in doc["vectors"]:
    if vec.get("id") == "CV-19-A" and isinstance(vec.get("group_claim"), dict):
        vec["group_claim"]["ordering"] = (
            "priority DESC, created_seq ASC, id ASC; dependencies must be "
            "settled; correction retains its original worker"
        )
json.dump(doc, open(sys.argv[2], "w"))
PYCF544
if PYTHONDONTWRITEBYTECODE=1 python3 -B "$HERE/tests/test_claim_ordering_consistency.py" \
     "$cf544/vectors-nested.json" "$HERE/docs/handbook/chapters/M4-board.md" \
     >"$cf544/red-nested" 2>&1; then
  say "  FAIL  nested group_claim.ordering control did not reproduce the disagreement"
  selftest_fail
else
  say "  PASS  nested group_claim.ordering control: the checker refuses a priority-first CV-19-A (fixture detects CF-544)"
  sed 's/^/    | /' "$cf544/red-nested"
fi
rm -rf "$cf544"

# CF-296: the seed-drift node-side JSON guard must run the INTENDED program with the record path as
# argv[1]. The old shape `python3 - "$REC" -c '<code>'` read the PROGRAM from stdin ('-') and left
# '<code>' in argv, so an empty stdin was a valid empty program and every record — a truncated one
# included — was called parseable; node_seed.py check then died on it and cost the operator the real
# cause. This arm EXTRACTS the invocation the template actually ships (a silent re-order fails the
# extraction), runs it against a good and a truncated record, and re-runs the old order as a red
# control. Unnumbered on purpose: the CF-198 census counts numbered sections; this is a gate arm.
say "M13 arm: seed-drift record guard runs the intended program (CF-296)"
cf296=$(mktemp -d)
cf296_prog=$(python3 - "$HERE/scripts/node_seed_drift.py" <<'PYCF296'
import re, sys
src = open(sys.argv[1]).read()
m = re.search(r"python3 -c '([^']+)' \"\$REC\"", src)
sys.stdout.write(m.group(1) if m else "")
PYCF296
)
if [ -z "$cf296_prog" ]; then
  say "  FAIL  could not extract the record-guard invocation from scripts/node_seed_drift.py (CF-296)"; selftest_fail
else
  printf '{"files":[{"path":"a","sha256":"x"}]}\n' > "$cf296/good.json"
  printf '{"files":[{"pa' > "$cf296/trunc.json"
  python3 -c "$cf296_prog" "$cf296/good.json" >/dev/null 2>&1 && cf296_good=0 || cf296_good=$?
  python3 -c "$cf296_prog" "$cf296/trunc.json" >/dev/null 2>&1 && cf296_bad=0 || cf296_bad=$?
  if [ "$cf296_good" -eq 0 ] && [ "$cf296_bad" -ne 0 ]; then
    say "  PASS  extracted invocation parses a good record (rc 0) and refuses a truncated one (rc $cf296_bad)"
  else
    say "  FAIL  extracted invocation: good rc=$cf296_good (want 0), truncated rc=$cf296_bad (want non-zero) — CF-296"
    selftest_fail
  fi
  # Red control: the OLD order hands the record to argv and reads the program from stdin. With an
  # empty stdin it exits 0 against the truncated record — the exact false green CF-296 filed.
  python3 - "$cf296/trunc.json" -c "$cf296_prog" </dev/null >/dev/null 2>&1 && cf296_red=0 || cf296_red=$?
  if [ "$cf296_red" -eq 0 ]; then
    say "  PASS  old order (record before program, empty stdin) accepts the truncated record — the arm detects CF-296"
  else
    say "  FAIL  old order rejected the truncated record (rc $cf296_red) — the red control can no longer detect CF-296"; selftest_fail
  fi
fi
rm -rf "$cf296"

# CF-260: the `server` row of bunker-provision.sh must match the requested name as a WHOLE
# TOKEN. The substring grep certified `probe-1` reachable against a client that listed only
# `probe-11` — any shorter name sat inside some longer one. The fixture below feeds the REAL
# provisioner a stub client whose only listed server is the decoy and demands the row FAIL
# naming what the client actually listed. Unnumbered on purpose: the CF-198 census counts
# numbered sections, and this is a gate arm (M4.S1), not a numbered row.
say "M4 gate arm: provision server match is whole-token (CF-260)"
cf260=$(mktemp -d)
mkdir -p "$cf260/bin" "$cf260/fakeroot"
cat > "$cf260/bin/bunker" <<'STUB'
#!/usr/bin/env bash
case "$1" in
  list) printf '  probe-11  running  6h\n' ;;
  info) echo "agent probe-1 6h" ;;
  exec) exit 0 ;;
  *) exit 1 ;;
esac
STUB
chmod +x "$cf260/bin/bunker"
cat > "$cf260/provision.conf" <<CONF
PROJECT=demo
AGENT=probe-1
SERVER=probe-1
REPO=git@example.invalid:org/repo.git
CONF
cf260_out=$(env PATH="$cf260/bin:$PATH" HOME="$cf260/fakeroot" /bin/bash "$HERE/scripts/bunker-provision.sh" --config "$cf260/provision.conf" --check 2>&1); cf260_rc=$?
if [ "$cf260_rc" -ne 0 ] \
  && printf '%s\n' "$cf260_out" | grep -Fq '  FAIL  server — probe-1 not listed by' \
  && printf '%s\n' "$cf260_out" | grep -Fq '(listed: probe-11)' \
  && ! printf '%s\n' "$cf260_out" | grep -q '^  PASS  server'; then
  say "  PASS  decoy hostname probe-11 does not certify requested probe-1 — the server row FAILs naming what the client listed"
else
  say "  FAIL  the server row accepted decoy probe-11 for requested probe-1 (rc $cf260_rc) — the match regressed to substring (CF-260 fixture)"; selftest_fail
  printf '%s\n' "$cf260_out" | grep -E '^  (PASS|FAIL)  server' | sed 's/^/    | /'
fi
# Red control (CF-260 AC4): a copy of the script with the match reverted to the substring grep
# (`grep -q` against the raw server name) must wrongly accept the decoy — proving this fixture
# detects the defect instead of passing on any green. lib.sh rides along because the script
# refuses to run without it beside itself.
cp "$HERE/scripts/lib.sh" "$cf260/lib.sh"
sed -e 's|^  if list_out=$(timeout 45 "$b" list 2>/dev/null) \\$|  if timeout 45 "$b" list 2>/dev/null \| grep -q -- "$SERVER"; then|' \
    -e '\|grep -Fxq -- "\$SERVER"; then|d' \
  "$HERE/scripts/bunker-provision.sh" > "$cf260/bunker-provision.sh"
cf260_red=$(env PATH="$cf260/bin:$PATH" HOME="$cf260/fakeroot" /bin/bash "$cf260/bunker-provision.sh" --config "$cf260/provision.conf" --check 2>&1); cf260_red_rc=$?
if printf '%s\n' "$cf260_red" | grep -Fq '  PASS  server — probe-1 reachable'; then
  say "  PASS  reverted-substring control wrongly accepts decoy probe-11 for probe-1 (fixture detects CF-260)"
else
  say "  FAIL  the substring red-control did not accept the decoy (rc $cf260_red_rc) — the fixture can no longer detect CF-260"; selftest_fail
  printf '%s\n' "$cf260_red" | grep -E '^  (PASS|FAIL)  server' | sed 's/^/    | /'
fi
rm -rf "$cf260"
# CF-271 — the gateway status body was staged at the FIXED path /tmp/node-status.json and grepped
# from there, so (a) a body a PREVIOUS run wrote could satisfy the auth gate for a node that never
# sent one, and (b) two concurrent verifies on one control host graded each other's body
# (docs/audits/code-factory-perf-2026-11-03-concurrency.md §17: 7 of 12 arms read a peer's body and
# certified a gate they never measured). The remedy that audit names is the one under test here:
# bind the body per invocation — `status_body=$(mktemp)`, curl -o "$status_body", grep that file,
# remove it on exit. These arms drive the REAL verifier over one stub transport (bunker) and one
# stub curl that RECORDS the -o path it is handed; that record is how "per-run" and "removed after
# use" are measured instead of grepped, and the pre-fix control is the immutable source at
# 4207f68b^ (its only relevant difference is the fixed path), so the arm can go red. Unnumbered on
# purpose: the CF-198 census counts numbered sections and this is a gate pin, not a numbered row.
say "M4 gate arm: verify-node auth body is per-run mktemp, stale-proof, collision-proof (CF-271)"
cf271=$(mktemp -d)
mkdir -p "$cf271/bin" "$cf271/tree" "$cf271/home" "$cf271/tmp" "$cf271/stale" "$cf271/legacy"
cp -r "$HERE/scripts" "$cf271/tree/scripts"
rm -rf "$cf271/tree/scripts/__pycache__"
cp -r "$cf271/tree/scripts" "$cf271/legacy/scripts"
# The pre-fix control. Its /tmp path is RELOCATED into the fixture and never written at the real
# /tmp: a host-global path is the whole defect under test, so reproducing it at the real one is the
# collision. Nothing else in the file differs from that revision.
git -C "$HERE" show 4207f68b^:scripts/verify-node.sh > "$cf271/legacy/prefix.sh"
cf271_prefix_rc=$?
sed "s#/tmp/node-status.json#$cf271/stale/node-status.json#g" "$cf271/legacy/prefix.sh" \
  > "$cf271/legacy/scripts/verify-node.sh"
cat > "$cf271/bin/bunker" <<'EOF'
#!/usr/bin/env bash
# CF-271 fixture transport: the node is alive and reports an address (the pre-fix verifier resolves
# its probe host through `hostname -I`); every other remote read answers nothing, so no leg but the
# gateway status body can move an arm below.
case "$*" in
  *'hostname -I'*) printf '127.0.0.1\n' ;;
  *ALIVE*)         printf 'ALIVE fixture-node\n' ;;
esac
exit 0
EOF
cat > "$cf271/bin/curl" <<'EOF'
#!/usr/bin/env bash
# CF-271 fixture curl. It RECORDS the -o path the verifier hands it — is that path per-run or
# shared? — answers /api/system/stats 401, and answers the status read 200 after writing the body
# THIS invocation was assigned. CF271_WRITE=0 models a 200 whose body never landed (a truncated
# response): then only a file some previous run left behind could satisfy the auth gate.
# CF271_DELAY / CF271_HOLD widen the write->read window so a peer run can land inside it.
o=""; u=""
while [ $# -gt 0 ]; do
  case "$1" in
    -o) o="$2"; shift 2 ;;
    -*) shift ;;
    *) u="$1"; shift ;;
  esac
done
case "$u" in
  */api/system/stats) printf '401'; exit 0 ;;
esac
[ -n "${CF271_LOG:-}" ] && [ -n "$o" ] && printf '%s\n' "$o" >> "$CF271_LOG"
sleep "${CF271_DELAY:-0}"
if [ "${CF271_WRITE:-1}" = 1 ] && [ -n "$o" ] && [ "$o" != /dev/null ]; then
  printf '%s' "${CF271_BODY:-}" > "$o"
fi
sleep "${CF271_HOLD:-0}"
printf '200'
EOF
chmod +x "$cf271/bin/bunker" "$cf271/bin/curl"
# The fixed verifier takes a NAMED transport; the pre-fix one predates --transport and resolves the
# node's own address (the stub answers 127.0.0.1), so it is invoked without the flags.
cf271_run() {  # cf271_run <scripts-tree> <curl-log>
  env PATH="$cf271/bin:$PATH" HOME="$cf271/home" TMPDIR="$cf271/tmp" CF271_LOG="$2" \
    /bin/bash "$1/scripts/verify-node.sh" --agent cf-fixture --server fixture \
    --transport published-port --transport-address 127.0.0.1:10800 2>&1
}
cf271_run_legacy() {  # cf271_run_legacy <scripts-tree> <curl-log> — pre-fix argv, no --transport
  env PATH="$cf271/bin:$PATH" HOME="$cf271/home" TMPDIR="$cf271/tmp" CF271_LOG="$2" \
    /bin/bash "$1/scripts/verify-node.sh" --agent cf-fixture --server fixture 2>&1
}

# Arm 1 — the gate arm the row names, plus the staging/removal shape it rests on.
cf271_src="$HERE/scripts/verify-node.sh"
cf271_mkt=$(grep -c 'mktemp' "$cf271_src"); cf271_mkt_rc=$?
if [ "$cf271_mkt_rc" -eq 0 ] && [ "$cf271_mkt" = 6 ] \
  && ! grep -q 'node-status' "$cf271_src" \
  && grep -q 'status_body=$(mktemp)' "$cf271_src" \
  && grep -q 'rm -f -- "$status_body"' "$cf271_src" \
  && grep -q 'trap cf271_status_cleanup EXIT' "$cf271_src"; then
  say "  PASS  CF-271 gate arm: grep -c mktemp -> $cf271_mkt (exit $cf271_mkt_rc); the status body is staged on mktemp, removed after use AND by an EXIT trap, and no fixed /tmp status path (node-status) remains"
else
  say "  FAIL  CF-271 gate arm: grep -c mktemp -> $cf271_mkt (exit $cf271_mkt_rc); mktemp staging, removal or trap shape missing, or a fixed status path returned"
  selftest_fail
fi

# Arm 2 — a pre-seeded stale body cannot satisfy the gate. The status read returns 200 and the
# fixture writes NOTHING, exactly the shape §17 measured: pre-fix read the leftover file and
# certified a node that sent no body; the per-run body is empty here, so the leg must refuse.
printf '%s' '{"status":"ok","auth_required":true,"node":"previous-run"}' > "$cf271/stale/node-status.json"
cf271_stale_sha=$(sha256sum "$cf271/stale/node-status.json" | cut -d' ' -f1)
out=$(CF271_BODY= CF271_WRITE=0 CF271_DELAY=0 CF271_HOLD=0 cf271_run "$cf271/tree" "$cf271/stale-fixed.log"); rc=$?
cf271_body=$(head -1 "$cf271/stale-fixed.log")
cf271_per_run=0
case "$cf271_body" in "$cf271/tmp/"*) cf271_per_run=1 ;; esac
if printf '%s\n' "$out" | grep -q '^  FAIL  auth_gate — ' \
  && [ "$cf271_per_run" -eq 1 ] \
  && [ "$cf271_body" != "$cf271/stale/node-status.json" ] \
  && [ ! -e "$cf271_body" ] \
  && [ "$(sha256sum "$cf271/stale/node-status.json" | cut -d' ' -f1)" = "$cf271_stale_sha" ]; then
  say "  PASS  CF-271 a 200 whose body never landed -> auth_gate FAIL; the body was read from $(basename "$cf271_body") (per-run mktemp under the run's TMPDIR, removed after use) and the pre-seeded stale body was neither read nor touched"
else
  say "  FAIL  CF-271 a pre-seeded stale body still had a say (rc $rc, staged '${cf271_body:-nothing}', per_run=$cf271_per_run, stale intact $([ -e "$cf271/stale/node-status.json" ] && echo yes || echo NO))"
  selftest_fail
  printf '%s\n' "$out" | sed 's/^/    | /'
fi
# Arm 2 control — the same fixture against the revision this row was raised on must PASS on the
# stale body, so arm 2 is not a green that cannot go red.
if [ "$cf271_prefix_rc" -eq 0 ]; then
  out=$(CF271_BODY= CF271_WRITE=0 CF271_DELAY=0 CF271_HOLD=0 cf271_run_legacy "$cf271/legacy" "$cf271/stale-prefix.log"); rc=$?
  cf271_body=$(head -1 "$cf271/stale-prefix.log")
  if printf '%s\n' "$out" | grep -q '^  PASS  auth_gate — ' \
    && [ "$cf271_body" = "$cf271/stale/node-status.json" ]; then
    say "  PASS  CF-271 pre-fix 4207f68b^ grades the pre-seeded stale body -> PASS auth_gate on a run that fetched nothing (fixture detects CF-271)"
  else
    say "  FAIL  CF-271 the pre-fix control did not reproduce the stale-body pass (rc $rc, read '${cf271_body:-nothing}')"
    selftest_fail
    printf '%s\n' "$out" | sed 's/^/    | /'
  fi
else
  say "  FAIL  pre-fix source unavailable (git show 4207f68b^:scripts/verify-node.sh)"
  selftest_fail
fi

# Arm 3 — two runs in parallel cannot collide. Both write their OWN body and hold the read open
# while the peer lands inside that window; each verdict must follow its own body (A PASS on
# auth_required:true, B FAIL on auth_required:false) and each must have read a DISTINCT path.
CF271_BODY='{"status":"ok","auth_required":true}'  CF271_WRITE=1 CF271_DELAY=0   CF271_HOLD=1.2 \
  cf271_run "$cf271/tree" "$cf271/conc-a.log" > "$cf271/conc-a.out" 2>&1 &
cf271_a=$!
CF271_BODY='{"status":"ok","auth_required":false}' CF271_WRITE=1 CF271_DELAY=0.4 CF271_HOLD=1.2 \
  cf271_run "$cf271/tree" "$cf271/conc-b.log" > "$cf271/conc-b.out" 2>&1 &
cf271_b=$!
wait "$cf271_a"; cf271_arc=$?
wait "$cf271_b"; cf271_brc=$?
cf271_apath=$(head -1 "$cf271/conc-a.log"); cf271_bpath=$(head -1 "$cf271/conc-b.log")
if grep -q '^  PASS  auth_gate — ' "$cf271/conc-a.out" \
  && grep -q '^  FAIL  auth_gate — ' "$cf271/conc-b.out" \
  && [ -n "$cf271_apath" ] && [ "$cf271_apath" != "$cf271_bpath" ]; then
  say "  PASS  CF-271 two concurrent runs: A (auth_required:true) PASS and B (auth_required:false) FAIL, each graded from its own body ($(basename "$cf271_apath") / $(basename "$cf271_bpath"))"
else
  say "  FAIL  CF-271 concurrent runs collided or graded the wrong body (A: $([ -n "$cf271_apath" ] && basename "$cf271_apath" || echo no-path) rc $cf271_arc, B: $([ -n "$cf271_bpath" ] && basename "$cf271_bpath" || echo no-path) rc $cf271_brc)"
  selftest_fail
  printf '%s\n' "$(grep 'auth_gate' "$cf271/conc-a.out")" | sed 's/^/    a| /'
  printf '%s\n' "$(grep 'auth_gate' "$cf271/conc-b.out")" | sed 's/^/    b| /'
fi
# Arm 3 control — the same pair against the pre-fix shared path. Both write one file, so at least
# one run grades a body it never fetched; that mismatch is the collision this row closes.
CF271_BODY='{"status":"ok","auth_required":true}'  CF271_WRITE=1 CF271_DELAY=0   CF271_HOLD=1.2 \
  cf271_run_legacy "$cf271/legacy" "$cf271/conc-legacy-a.log" > "$cf271/conc-legacy-a.out" 2>&1 &
cf271_a=$!
CF271_BODY='{"status":"ok","auth_required":false}' CF271_WRITE=1 CF271_DELAY=0.4 CF271_HOLD=1.2 \
  cf271_run_legacy "$cf271/legacy" "$cf271/conc-legacy-b.log" > "$cf271/conc-legacy-b.out" 2>&1 &
cf271_b=$!
wait "$cf271_a"; cf271_arc=$?
wait "$cf271_b"; cf271_brc=$?
if grep -q '^  PASS  auth_gate — ' "$cf271/conc-legacy-a.out" \
  && grep -q '^  FAIL  auth_gate — ' "$cf271/conc-legacy-b.out"; then
  say "  FAIL  CF-271 the pre-fix control did not collide — the fixture cannot discriminate"
  selftest_fail
else
  say "  PASS  CF-271 pre-fix control: both runs share $(basename "$cf271/stale/node-status.json") and at least one graded a body it never fetched (A rc $cf271_arc, B rc $cf271_brc) — the collision this row closes"
fi
rm -rf "$cf271"
# --- CF-293: a C-locale status line must not fail a write that already landed ----------------
# Under a non-UTF-8 stdout the PASS row's em dash raised UnicodeEncodeError AFTER os.replace:
# rc 1 over a merged manifest, which the caller reports as a refused merge. The primary arm
# forces the non-UTF-8 interpreter state the row names (LC_ALL=C alone is coerced to UTF-8 by
# Python's PEP 538/540 startup on this host), then reads the keys BACK from the file. The red
# arms point the same fixture at the pre-fix source and at a copy with every explicit encoding
# removed, so the arm discriminates instead of asserting a shape both revisions print.
say "node identity: a C-locale status line cannot fail a completed merge (CF-293)"
cf293=$(mktemp -d)
printf '{"node_id":"old","project":"demo","harness":{"name":"fixture","port":8767}}\n' > "$cf293/node.json"
cf293_out=$(env LC_ALL=C PYTHONUTF8=0 PYTHONCOERCECLOCALE=0 python3 "$HERE/scripts/node_identity.py" "$cf293/node.json" \
  node_id=cf293 'duckbrain.namespaces[]=code-factory,coder' bus.base=http://127.0.0.1:8767 2>&1); cf293_rc=$?
if [ "$cf293_rc" -eq 0 ] \
  && printf '%s\n' "$cf293_out" | grep -Fq "PASS  identity — merged node_id, duckbrain.namespaces[], bus.base into $cf293/node.json" \
  && [ "$(stat -c '%a' "$cf293/node.json")" = 600 ] \
  && python3 -B - "$cf293/node.json" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as fh:
    d = json.load(fh)
assert d["node_id"] == "cf293", d.get("node_id")
assert d["project"] == "demo", d.get("project")
assert d["harness"] == {"name": "fixture", "port": 8767}, d.get("harness")
assert d["duckbrain"]["namespaces"] == ["code-factory", "coder"], d.get("duckbrain")
assert d["bus"]["base"] == "http://127.0.0.1:8767", d.get("bus")
PY
then
  say "  PASS  CF-293: non-UTF-8 stdout exits 0, prints the PASS identity line, and the merged keys read back from node.json (mode 600)"
else
  say "  FAIL  CF-293: the C-locale merge did not exit 0 with the merged keys (exit $cf293_rc)"; selftest_fail
  printf '%s\n' "$cf293_out" | sed 's/^/    | /'
fi
# The literal command shape from the acceptance criteria also has to exit 0 and merge.
printf '{"node_id":"old","project":"demo"}\n' > "$cf293/plain.json"
cf293_plain=$(env LC_ALL=C python3 "$HERE/scripts/node_identity.py" "$cf293/plain.json" node_id=cf293 2>&1); cf293_plain_rc=$?
if [ "$cf293_plain_rc" -eq 0 ] \
  && printf '%s\n' "$cf293_plain" | grep -Fq "PASS  identity — merged node_id into $cf293/plain.json" \
  && python3 -B -c 'import json,sys; assert json.load(open(sys.argv[1]))["node_id"] == "cf293"' "$cf293/plain.json"; then
  say "  PASS  CF-293: env LC_ALL=C python3 exits 0 and node_id reads back from the file"
else
  say "  FAIL  CF-293: env LC_ALL=C python3 did not merge cleanly (exit $cf293_plain_rc)"; selftest_fail
  printf '%s\n' "$cf293_plain" | sed 's/^/    | /'
fi
# Red control 1: the pre-fix source must fail under the same ASCII stdout AND leave the merge
# on disk, which is the false refusal the row describes.
if git -C "$HERE" show ac695b30:scripts/node_identity.py > "$cf293/prefix.py" 2>/dev/null; then
  printf '{"node_id":"old","project":"demo"}\n' > "$cf293/red.json"
  cf293_red=$(env LC_ALL=C PYTHONUTF8=0 PYTHONCOERCECLOCALE=0 python3 "$cf293/prefix.py" "$cf293/red.json" node_id=cf293 2>&1); cf293_red_rc=$?
  if [ "$cf293_red_rc" -ne 0 ] \
    && printf '%s\n' "$cf293_red" | grep -Fq 'UnicodeEncodeError' \
    && python3 -B -c 'import json,sys; assert json.load(open(sys.argv[1]))["node_id"] == "cf293"' "$cf293/red.json"; then
    say "  PASS  CF-293 red control: pre-fix ac695b30 exits $cf293_red_rc on UnicodeEncodeError while node_id=cf293 is already on disk — this arm discriminates"
  else
    say "  FAIL  CF-293 red control: pre-fix ac695b30 did not reproduce the false refusal (exit $cf293_red_rc)"; selftest_fail
    printf '%s\n' "$cf293_red" | sed 's/^/    | /'
  fi
else
  say "  FAIL  CF-293: pre-fix source unavailable (git show ac695b30:scripts/node_identity.py)"; selftest_fail
fi
# Red control 2 (Chapter III.M4.S1 gate): removing every explicit encoding from the fixed
# source must turn the same merge back into a failure under LC_ALL=C.
sed -e '/reconfigure(encoding="utf-8")/d' -e 's/, encoding="utf-8"//' \
  "$HERE/scripts/node_identity.py" > "$cf293/no-encoding.py"
printf '{"node_id":"old","project":"demo"}\n' > "$cf293/mutant.json"
if ! grep -Fq 'encoding="utf-8"' "$cf293/no-encoding.py"; then
  cf293_mut=$(env LC_ALL=C PYTHONUTF8=0 PYTHONCOERCECLOCALE=0 python3 "$cf293/no-encoding.py" "$cf293/mutant.json" node_id=cf293 2>&1); cf293_mut_rc=$?
  if [ "$cf293_mut_rc" -ne 0 ] \
    && printf '%s\n' "$cf293_mut" | grep -Fq 'UnicodeEncodeError' \
    && python3 -B -c 'import json,sys; assert json.load(open(sys.argv[1]))["node_id"] == "cf293"' "$cf293/mutant.json"; then
    say "  PASS  CF-293 gate: stripping the explicit encoding turns the merge FAIL under LC_ALL=C (exit $cf293_mut_rc, file already merged)"
  else
    say "  FAIL  CF-293 gate: the encoding-stripped mutant still passed (exit $cf293_mut_rc)"; selftest_fail
    printf '%s\n' "$cf293_mut" | sed 's/^/    | /'
  fi
else
  say "  FAIL  CF-293 gate: could not strip every explicit encoding from the fixed source"; selftest_fail
fi
rm -rf "$cf293"
# CF-284: the operator docs must describe the SHIPPED claude-code installer, not the
# pre-CF-225 refusal. The installer installs the pin and reads the version back
# (scripts/harness/install-claude-code.sh:458–512, readback :497–503); a missing
# credential is a --turn SKIP (exit 3), never an install refusal. This arm is
# unnumbered on purpose: a consistency pin, not a new acceptance section.
say "operator docs match the shipped claude-code installer (CF-284)"
cf284=$(mktemp -d)
cf284_line_has() {
  sed -n "${1}p" "$HERE/scripts/harness/install-claude-code.sh" | grep -Fq -- "$2"
}
cf284_check_docs() {
  local root="$1" fail=0 f n
  for f in docs/OPERATIONS.md docs/THREAT-MODEL.md; do
    n=$(grep -c -- 'install-claude-code' "$root/$f" 2>/dev/null || true)
    if [ "$n" != 3 ]; then
      printf '  %s: %s install-claude-code mentions (want 3)\n' "$f" "$n"
      fail=1
    fi
  done
  while IFS= read -r stale; do
    if grep -Fq -- "$stale" "$root/docs/OPERATIONS.md" "$root/docs/THREAT-MODEL.md" 2>/dev/null; then
      printf '  stale claim still present: %s\n' "$stale"
      fail=1
    fi
  done <<'CF284_STALE'
`--apply` separately refuses at lines 33–39
explicitly mark their install ladders unverified; their `--apply` paths refuse
Claude Code prerequisite check/refusal
`install-claude-code.sh:30`
`scripts/harness/install-claude-code.sh` lines 1–6, 33–40
`scripts/harness/install-claude-code.sh` lines 33–40
Claude Code `--apply` paths separately refuse
CF284_STALE
  while IFS='|' read -r rel fixed; do
    if ! grep -Fq -- "$fixed" "$root/$rel" 2>/dev/null; then
      printf '  missing corrected claim in %s: %s\n' "$rel" "$fixed"
      fail=1
    fi
  done <<'CF284_FIXED'
docs/OPERATIONS.md|installs `@anthropic-ai/claude-code@2.1.318`
docs/OPERATIONS.md|then reads the version back
docs/OPERATIONS.md|A missing credential is a `--check` note
docs/THREAT-MODEL.md|measured ladders install
docs/THREAT-MODEL.md|installs its pinned package
docs/THREAT-MODEL.md|`--apply` installs the pin
specs/HARNESS.md|tests/harness-conformance.sh --only claude-code
specs/HARNESS.md|HARNESS CONFORMANCE: PASS
CF284_FIXED
  while IFS='|' read -r line needle; do
    if ! cf284_line_has "$line" "$needle"; then
      printf '  cited script line %s no longer carries: %s\n' "$line" "$needle"
      fail=1
    fi
  done <<'CF284_LINES'
195|contract:ambient
382|warn "auth"
401|note "auth
458|do_apply() {
486|npm install --global --prefix
499|version_readback
538|SKIP  turn
CF284_LINES
  return "$fail"
}
if cf284_check_docs "$HERE" >"$cf284/green" 2>&1; then
  say "  PASS  OPERATIONS/THREAT-MODEL carry 3 installer mentions each; stale refusal claims are absent; corrected install/readback/SKIP claims and cited script lines resolve"
else
  say "  FAIL  the operator docs still disagree with scripts/harness/install-claude-code.sh"
  selftest_fail
  sed 's/^/    | /' "$cf284/green"
fi
# Red control: the same checker against the pre-fix docs. It must fail, and the
# first named stale claim is what the lane was raised on.
mkdir -p "$cf284/pre/docs" "$cf284/pre/specs"
for cf284_f in docs/OPERATIONS.md docs/THREAT-MODEL.md specs/HARNESS.md; do
  git -C "$HERE" show "ac695b30:$cf284_f" > "$cf284/pre/$cf284_f" 2>/dev/null || true
done
if cf284_check_docs "$cf284/pre" >"$cf284/red" 2>&1; then
  say "  FAIL  pre-fix ac695b30 doc set passed the CF-284 checker (the arm is vacuous)"
  selftest_fail
else
  say "  PASS  pre-fix ac695b30 doc set fails the same checker: $(head -1 "$cf284/red" | sed 's/^  //')"
fi
rm -rf "$cf284"

# --- CF-563: a board append without a PRD re-anchor must not be pushable onto main ---
# Recurring incident class (a33d95d8, 62dc239c): a board commit appends rows/events to
# .coding-hermes/board/ and lands with the newest **Status census block in docs/PRD-code-factory.md
# describing the PREVIOUS board, so hosted CI's section-39 census arms go red after the push.
# The cure is pre-push, not post-merge: scripts/pre-push-census-check.sh reads the newest census
# block at the pushed tree, counts the board the SAME tree carries (non-blank parseable JSONL rows
# in tasks.jsonl + events.jsonl plus the distinct task-status histogram) and refuses the push with
# both sets of counts named. scripts/install-hooks.sh wires it into .git/hooks/pre-push.
say "82. pre-push census gate refuses a board append without a PRD re-anchor (CF-563)"
cf563=$(mktemp -d)
# a. the gate and the installer parse
if bash -n "$HERE/scripts/pre-push-census-check.sh" && bash -n "$HERE/scripts/install-hooks.sh"; then
  say "  PASS  a. bash -n clean: scripts/pre-push-census-check.sh, scripts/install-hooks.sh"
else
  say "  FAIL  a. bash -n: the census gate or the hook installer does not parse"; selftest_fail
fi
# b. the live gate on this checkout's own HEAD — PRD census vs the board HEAD carries
cf563_live="$(bash "$HERE/scripts/pre-push-census-check.sh" --repo "$HERE" --ref HEAD 2>&1)"; cf563_live_rc=$?
if [ "$cf563_live_rc" -eq 0 ] \
   && [[ "$cf563_live" == *'PASS'*'CF-563 census gate'* ]] \
   && [[ "$cf563_live" == *'task rows'* ]] && [[ "$cf563_live" == *'events'* ]]; then
  say "  PASS  b. live HEAD: $(printf '%s' "$cf563_live" | head -1 | sed 's/^  //')"
else
  say "  FAIL  b. live HEAD census disagrees with the board it carries (exit $cf563_live_rc) — re-anchor docs/PRD-code-factory.md before pushing"
  selftest_fail
  printf '%s\n' "$cf563_live" | sed 's/^/    | /'
fi
# c+d. red proof on a scratch branch inside a temp git worktree: replay the incident and show the
# gate refusing it BEFORE the push, then passing once the census is re-anchored. Deterministic
# temp-dir fixture; everything is cleaned up below.
git init -q "$cf563/repo"
git -C "$cf563/repo" config user.email cf563@selftest
git -C "$cf563/repo" config user.name cf563-selftest
mkdir -p "$cf563/repo/docs" "$cf563/repo/.coding-hermes/board" "$cf563/repo/scripts"
cp "$HERE/scripts/pre-push-census-check.sh" "$HERE/scripts/lib.sh" "$cf563/repo/scripts/"
cat > "$cf563/repo/docs/PRD-code-factory.md" <<'CF563_PRD'
# PRD
**Status 2026-12-07T00:00Z (board at this commit — 2 task rows, 3 events: 1 complete, 0 in_progress, 0 blocked, 1 pending): NOT MET.**
CF563_PRD
printf '{"id":"CF-001","status":"complete"}\n{"id":"CF-002","status":"pending"}\n' > "$cf563/repo/.coding-hermes/board/tasks.jsonl"
printf '{"id":"e1"}\n{"id":"e2"}\n{"id":"e3"}\n' > "$cf563/repo/.coding-hermes/board/events.jsonl"
git -C "$cf563/repo" add docs/PRD-code-factory.md .coding-hermes/board scripts
git -C "$cf563/repo" commit -qm "fixture: consistent tree (CF-563)"
git -C "$cf563/repo" worktree add -q -b scratch "$cf563/wt" HEAD
cf563_base_ok="$(bash "$cf563/repo/scripts/pre-push-census-check.sh" --repo "$cf563/repo" --ref HEAD 2>&1)"; cf563_base_rc=$?
if [ "$cf563_base_rc" -eq 0 ] && [[ "$cf563_base_ok" == *'PASS'*'2 task rows / 3 events'* ]]; then
  say "  PASS  c. consistent fixture tree passes: $(printf '%s' "$cf563_base_ok" | head -1 | sed 's/^  //')"
else
  say "  FAIL  c. consistent fixture tree did not pass (exit $cf563_base_rc)"; selftest_fail
  printf '%s\n' "$cf563_base_ok" | sed 's/^/    | /'
fi
printf '{"id":"e4"}\n' >> "$cf563/wt/.coding-hermes/board/events.jsonl"
git -C "$cf563/wt" add .coding-hermes/board/events.jsonl
git -C "$cf563/wt" commit -qm "chore(board): append one event without re-anchoring (CF-563 replay)"
cf563_scratch_tip="$(git -C "$cf563/wt" rev-parse HEAD)"
cf563_red="$(bash "$cf563/repo/scripts/pre-push-census-check.sh" --repo "$cf563/repo" --ref "$cf563_scratch_tip" 2>&1)"; cf563_red_rc=$?
if [ "$cf563_red_rc" -eq 1 ] \
   && [[ "$cf563_red" == *'FAIL  CF-563 census gate'* ]] \
   && [[ "$cf563_red" == *'PRD says 2 task rows / 3 events'* ]] \
   && [[ "$cf563_red" == *'board carries 2 task rows / 4 events'* ]]; then
  say "  PASS  d. append-without-re-anchor REFUSED with both counts named: $(printf '%s' "$cf563_red" | head -1 | sed 's/^  //')"
else
  say "  FAIL  d. the un-anchored append was not refused with both counts (exit $cf563_red_rc) — the failure path is decoration"
  selftest_fail
  printf '%s\n' "$cf563_red" | sed 's/^/    | /'
fi
sed -i 's/3 events/4 events/' "$cf563/wt/docs/PRD-code-factory.md"
git -C "$cf563/wt" add docs/PRD-code-factory.md
git -C "$cf563/wt" commit -qm "docs: re-anchor the census to the appended board (CF-563)"
cf563_re_tip="$(git -C "$cf563/wt" rev-parse HEAD)"
cf563_green="$(bash "$cf563/repo/scripts/pre-push-census-check.sh" --repo "$cf563/repo" --ref "$cf563_re_tip" 2>&1)"; cf563_green_rc=$?
if [ "$cf563_green_rc" -eq 0 ] && [[ "$cf563_green" == *'PASS'*'2 task rows / 4 events'* ]]; then
  say "  PASS  e. the same branch with the census re-anchored passes: $(printf '%s' "$cf563_green" | head -1 | sed 's/^  //')"
else
  say "  FAIL  e. the re-anchored tree did not pass (exit $cf563_green_rc)"; selftest_fail
  printf '%s\n' "$cf563_green" | sed 's/^/    | /'
fi
printf '{"id":"CF-002","status":"complete"}\n' > "$cf563/wt/.coding-hermes/board/tasks.jsonl"
git -C "$cf563/wt" add .coding-hermes/board/tasks.jsonl
git -C "$cf563/wt" commit -qm "chore(board): flip a status without re-anchoring (CF-563)"
cf563_flip_tip="$(git -C "$cf563/wt" rev-parse HEAD)"
cf563_flip="$(bash "$cf563/repo/scripts/pre-push-census-check.sh" --repo "$cf563/repo" --ref "$cf563_flip_tip" 2>&1)"; cf563_flip_rc=$?
if [ "$cf563_flip_rc" -eq 1 ] && [[ "$cf563_flip" == *'FAIL  CF-563 census gate'* ]] \
   && [[ "$cf563_flip" == *'PRD says 2 task rows / 4 events'* ]] \
   && [[ "$cf563_flip" == *'board carries 1 task rows / 4 events'* ]]; then
  say "  PASS  f. a status histogram drift is refused at equal totals: $(printf '%s' "$cf563_flip" | head -1 | sed 's/^  //')"
else
  say "  FAIL  f. the status-flip was not refused (exit $cf563_flip_rc)"; selftest_fail
  printf '%s\n' "$cf563_flip" | sed 's/^/    | /'
fi
# g. the wiring is verifiable from the tree, not prose: install the hook into the fixture repo and
# drive the hook protocol — the SAME append is refused through the installed hook and passes once
# re-anchored; a non-main ref is ungated; the installer is idempotent.
cf563_install="$(bash "$HERE/scripts/install-hooks.sh" --repo "$cf563/repo" 2>&1)"; cf563_install_rc=$?
if [ "$cf563_install_rc" -eq 0 ] && [[ "$cf563_install" == *'PASS'*'pre-push hook installed'* ]]; then
  say "  PASS  g. installer wires .git/hooks/pre-push: $(printf '%s' "$cf563_install" | head -1 | sed 's/^  //')"
else
  say "  FAIL  g. installer did not install the pre-push hook (exit $cf563_install_rc)"; selftest_fail
  printf '%s\n' "$cf563_install" | sed 's/^/    | /'
fi
cf563_hook_red="$(cd "$cf563/repo" && printf 'refs/heads/main %s refs/heads/main %s\n' \
  "$cf563_scratch_tip" "$cf563_scratch_tip" | bash .git/hooks/pre-push 2>&1)"; cf563_hook_red_rc=$?
cf563_hook_green="$(cd "$cf563/repo" && printf 'refs/heads/main %s refs/heads/main %s\n' \
  "$cf563_re_tip" "$cf563_re_tip" | bash .git/hooks/pre-push 2>&1)"; cf563_hook_green_rc=$?
cf563_hook_other="$(cd "$cf563/repo" && printf 'refs/heads/feature %s refs/heads/feature %s\n' \
  "$cf563_scratch_tip" "$cf563_scratch_tip" | bash .git/hooks/pre-push 2>&1)"; cf563_hook_other_rc=$?
if [ "$cf563_hook_red_rc" -eq 1 ] && [[ "$cf563_hook_red" == *'board carries 2 task rows / 4 events'* ]] \
   && [ "$cf563_hook_green_rc" -eq 0 ] && [[ "$cf563_hook_green" == *'PASS'* ]] \
   && [ "$cf563_hook_other_rc" -eq 0 ]; then
  say "  PASS  h. through the installed hook: un-anchored main push refused (rc=1, board 4 vs PRD 3 events), re-anchored push passes (rc=0), non-main ref ungated"
else
  say "  FAIL  h. hook protocol (red rc=$cf563_hook_red_rc, green rc=$cf563_hook_green_rc, other rc=$cf563_hook_other_rc)"; selftest_fail
  printf '%s\n' "$cf563_hook_red" "$cf563_hook_green" | sed 's/^/    | /'
fi
cp "$cf563/repo/.git/hooks/pre-push" "$cf563/hook.before"
bash "$HERE/scripts/install-hooks.sh" --repo "$cf563/repo" >"$cf563/reinstall" 2>&1
if diff -q "$cf563/hook.before" "$cf563/repo/.git/hooks/pre-push" >/dev/null 2>&1; then
  say "  PASS  i. installer is idempotent: a second run leaves the hook byte-identical"
else
  say "  FAIL  i. second installer run changed the hook (AGENTS.md rule 5)"; selftest_fail
  diff "$cf563/hook.before" "$cf563/repo/.git/hooks/pre-push" | sed 's/^/    | /'
fi
rm -rf "$cf563"

# CF-348: the doctrine rule "a script with no suite arm is a FAIL" is a CHECK here, not a sentence
# in the acceptance plan. The census grades the shipped scripts/ tree against a NAMED exemption
# list, and this section's own arms prove it can go red: an unarmed script is refused by name, a
# stale exemption (a script that gained an arm but kept its line) is refused, and an exemption
# naming a script the tree does not carry is refused.
cf348_census() {  # <root> <baseline> — PASS/FAIL rows; rc 1 on any failure
  local root=$1 baseline=$2 rc=0 rel line e
  local -a found=() exempt=()
  local -A claimed=()
  shopt -s nullglob
  found=("$root"/scripts/*.sh "$root"/scripts/*.py "$root"/scripts/harness/*.sh)
  shopt -u nullglob
  # the board entrypoint is an extensionless shell script; add it only when it exists, so a
  # fixture tree without one is never reported as a script that was never there
  [ -f "$root/scripts/boardctl" ] && found+=("$root/scripts/boardctl")
  if [ "${#found[@]}" -eq 0 ]; then
    printf '  FAIL  script-arms — no scripts found under %s/scripts (a census of nothing certifies nothing)\n' "$root"
    return 1
  fi
  if [ ! -r "$baseline" ]; then
    printf '  FAIL  script-arms — exemption list unreadable: %s\n' "$baseline"
    return 1
  fi
  while IFS= read -r line; do
    case "$line" in ''|'#'*) continue ;; esac
    set -- $line
    exempt+=("$1"); claimed["$1"]=1
  done < "$baseline"
  local armed=0 held=0
  for f in "${found[@]}"; do
    rel=${f#"$root"/}
    if grep -rqF -- "$(basename "$f")" "$root"/tests 2>/dev/null; then
      armed=$((armed + 1))
      if [ -n "${claimed[$rel]:-}" ]; then
        printf '  FAIL  script-arms — %s is named in tests/ but still holds an exemption: delete its line from %s\n' "$rel" "$baseline"
        rc=1
      fi
    elif [ -n "${claimed[$rel]:-}" ]; then
      held=$((held + 1))
    else
      printf '  FAIL  script-arms — %s has no arm in tests/ and no justified exemption in %s\n' "$rel" "$baseline"
      rc=1
    fi
  done
  for e in "${exempt[@]}"; do
    [ -e "$root/$e" ] || { printf '  FAIL  script-arms — exemption names a script that does not exist: %s\n' "$e"; rc=1; }
  done
  [ "$rc" -eq 0 ] && printf '  PASS  script-arms — %s scripts: %s armed, %s exempt and named\n' "${#found[@]}" "$armed" "$held"
  return "$rc"
}

say "83. a script with no suite arm is a FAIL, not an observation (CF-348)"
cf348_out="$(cf348_census "$HERE" "$HERE/docs/audits/cf348-unarmed-scripts.txt" 2>&1)"; cf348_rc=$?
if [ "$cf348_rc" -eq 0 ] && [[ "$cf348_out" == *'PASS  script-arms'* ]]; then
  say "  PASS  a. shipped tree: $(printf '%s' "$cf348_out" | head -1 | sed 's/^  //')"
else
  say "  FAIL  a. shipped tree carries a script with no arm"; selftest_fail
  printf '%s\n' "$cf348_out" | sed 's/^/    | /'
fi
cf348_dir=$(mktemp -d)
mkdir -p "$cf348_dir/scripts/harness" "$cf348_dir/tests"
printf '#!/usr/bin/env bash\n' > "$cf348_dir/scripts/unarmed.sh"
printf '# no arm names the script yet\n' > "$cf348_dir/tests/t.sh"
printf '# no exemptions\n' > "$cf348_dir/baseline.empty"
cf348_out="$(cf348_census "$cf348_dir" "$cf348_dir/baseline.empty" 2>&1)"; cf348_rc=$?
if [ "$cf348_rc" -ne 0 ] && [[ "$cf348_out" == *'scripts/unarmed.sh has no arm'* ]]; then
  say "  PASS  b. an unarmed script is refused by name: scripts/unarmed.sh"
else
  say "  FAIL  b. the census did not refuse an unarmed script (exit $cf348_rc)"; selftest_fail
  printf '%s\n' "$cf348_out" | sed 's/^/    | /'
fi
printf 'echo unarmed.sh\n' > "$cf348_dir/tests/t.sh"
cf348_out="$(cf348_census "$cf348_dir" "$cf348_dir/baseline.empty" 2>&1)"; cf348_rc=$?
if [ "$cf348_rc" -eq 0 ]; then
  say "  PASS  c. the same fixture passes once a test names the script: $(printf '%s' "$cf348_out" | head -1 | sed 's/^  //')"
else
  say "  FAIL  c. an armed script was still refused (exit $cf348_rc)"; selftest_fail
  printf '%s\n' "$cf348_out" | sed 's/^/    | /'
fi
printf 'scripts/unarmed.sh — armed now\n' > "$cf348_dir/baseline.stale"
cf348_out="$(cf348_census "$cf348_dir" "$cf348_dir/baseline.stale" 2>&1)"; cf348_rc=$?
if [ "$cf348_rc" -ne 0 ] && [[ "$cf348_out" == *'still holds an exemption'* ]]; then
  say "  PASS  d. a stale exemption is refused: an armed script must lose its line"
else
  say "  FAIL  d. a stale exemption was accepted (exit $cf348_rc)"; selftest_fail
  printf '%s\n' "$cf348_out" | sed 's/^/    | /'
fi
printf 'scripts/gone.sh — deleted\n' > "$cf348_dir/baseline.gone"
cf348_out="$(cf348_census "$cf348_dir" "$cf348_dir/baseline.gone" 2>&1)"; cf348_rc=$?
if [ "$cf348_rc" -ne 0 ] && [[ "$cf348_out" == *'does not exist: scripts/gone.sh'* ]]; then
  say "  PASS  e. an exemption naming an absent script is refused"
else
  say "  FAIL  e. an exemption naming an absent script was accepted (exit $cf348_rc)"; selftest_fail
  printf '%s\n' "$cf348_out" | sed 's/^/    | /'
fi
rm -rf "$cf348_dir"
# ch:trace row=CF-070 spec=none:board-row test=tests/selftest.sh::84 doc=docs/handbook/chapters/M5-harness.md prompt=none:worker-brief evidence=tests/selftest.sh witness=none:local-fixture verdict=none:foreman-will-run-gitreins commit=none:self-referential-hash memory=none:foreman-closeout
say "84. the inference-key gate proves a VALUE exists, not just a key name (CF-070)"
# Measured defect: the gate answered `grep -qE '^[A-Z_]+_API_KEY=*** so a .env whose only content
# is `DEMO_API_KEY=*** — an assignment that carries no value, a turn still dies at 'No inference
# provider configured' — printed PASS inference_key and exit 0. The fixed state: an empty or
# whitespace-only value is a named FAIL carrying the offending variable name, a non-empty value
# still PASSes with the value itself never printed, and a .env with no matching assignment keeps
# the previous wording. The red control plants the PRE-FIX gate text in a fixture copy of the
# adapter and requires the old false PASS there, so this section can fail (AGENTS.md rule 2:
# every check must be able to fail).
cf070=$(mktemp -d)
mkdir -p "$cf070/home/.hermes" "$cf070/bin"
printf '#!/bin/sh\necho "Python 3.12.3"\n' > "$cf070/bin/python3"
chmod +x "$cf070/bin/python3"
# cf070_gate <env-file-content> <adapter-path> — runs the adapter's --check against the fixture
# HOME and prints its full output. The .env reaches disk by cp, so the key value is never an
# argv element of anything, including this fixture.
cf070_gate() {
  printf '%s' "$1" > "$cf070/env.content"
  cp "$cf070/env.content" "$cf070/home/.hermes/.env"
  env -i PATH="$cf070/bin:/usr/bin:/bin" HOME="$cf070/home" \
    HERMES_PYTHON_BIN="$cf070/bin/python3" \
    /bin/bash "$2" --check 2>&1
}
cf070_pass_row="  PASS  inference_key — a provider key is present in ~/.hermes/.env (value not read)"
cf070_missing_row="  FAIL  inference_key — no provider key — a turn dies at 'No inference provider configured'"

# ARM (a) — red control: the planted PRE-FIX gate still certifies the empty assignment, so the
# arm can fail and the fix is pinned to behaviour, not to prose. The copy keeps the repo's
# scripts/harness layout, because the adapter sources lib.sh and harness-vars.sh from HERE.
mkdir -p "$cf070/scripts/harness"
cp "$HERE/scripts/lib.sh" "$cf070/scripts/lib.sh"
cp "$HERE/scripts/harness/harness-vars.sh" "$cf070/scripts/harness/harness-vars.sh"
cp "$HERE/scripts/harness/install-hermes.sh" "$cf070/scripts/harness/install-hermes.sh"
python3 - "$cf070/scripts/harness/install-hermes.sh" <<'CF070_PY'
import sys

path = sys.argv[1]
src = open(path).read()
start = src.index('# inference provider')
end = src.index('if [ "$MODE" = "--apply" ]', start)
old = (
    '# inference provider — the one thing install cannot supply\n'
    "if [ -f \"$HOME/.hermes/.env\" ] && grep -qE '^[A-Z_]+_API_KEY=' \"$HOME/.hermes/.env\" 2>/dev/null; then\n"
    '  ok "inference_key" "a provider key is present in ~/.hermes/.env (value not read)"\n'
    'else\n'
    "  bad \"inference_key\" \"no provider key — a turn dies at 'No inference provider configured'\"\n"
    'fi\n'
    '\n'
)
open(path, 'w').write(src[:start] + old + src[end:])
CF070_PY
cf070_a=$(cf070_gate "$(printf 'DEMO_API_KEY=\n')" "$cf070/scripts/harness/install-hermes.sh")
if printf '%s\n' "$cf070_a" | grep -Fxq "$cf070_pass_row"; then
  say "  PASS  a. red control: the planted pre-fix gate certifies DEMO_API_KEY=*** as PASS"
else
  say "  FAIL  a. red control did not reproduce the old false PASS on the planted pre-fix gate"
  selftest_fail
  printf '%s\n' "$cf070_a" | grep 'inference_key' | sed 's/^/    | /'
fi

# ARM (b) — an empty or whitespace-only value is a named FAIL carrying the offending variable
# name, for the name the .env actually uses.
cf070_b=$(cf070_gate "$(printf 'DEMO_API_KEY=\n')" "$HERE/scripts/harness/install-hermes.sh")
cf070_b2=$(cf070_gate "$(printf 'DEMO_API_KEY=   \n')" "$HERE/scripts/harness/install-hermes.sh")
cf070_b3=$(cf070_gate "$(printf 'OPENAI_API_KEY=\n')" "$HERE/scripts/harness/install-hermes.sh")
if printf '%s\n' "$cf070_b" | grep -Fxq "  FAIL  inference_key — DEMO_API_KEY is assigned but has no value (a turn dies at 'No inference provider configured')" \
   && printf '%s\n' "$cf070_b2" | grep -Fxq "  FAIL  inference_key — DEMO_API_KEY is assigned but has no value (a turn dies at 'No inference provider configured')" \
   && printf '%s\n' "$cf070_b3" | grep -Fxq "  FAIL  inference_key — OPENAI_API_KEY is assigned but has no value (a turn dies at 'No inference provider configured')" \
   && ! printf '%s\n' "$cf070_b" | grep -Fq "$cf070_pass_row"; then
  say "  PASS  b. empty and whitespace-only assignments fail naming DEMO_API_KEY / OPENAI_API_KEY"
else
  say "  FAIL  b. an empty assignment was not a named FAIL (rows: $(printf '%s' "$cf070_b" | grep -c inference_key) inference rows)"
  selftest_fail
  printf '%s\n' "$cf070_b" | grep 'inference_key' | sed 's/^/    | /'
fi

# ARM (c) — the positive control in the same run: a non-empty value still PASSes, and the value
# itself appears nowhere in the adapter's output (only the variable name and a presence verdict).
cf070_val="cf070-fixture-value-not-a-real-secret"
cf070_c=$(cf070_gate "$(printf 'DEMO_API_KEY=%s\n' "$cf070_val")" "$HERE/scripts/harness/install-hermes.sh")
if printf '%s\n' "$cf070_c" | grep -Fxq "$cf070_pass_row" \
   && ! printf '%s\n' "$cf070_c" | grep -Fq "$cf070_val"; then
  say "  PASS  c. a non-empty value PASSes with the verdict only — the value is never printed"
else
  say "  FAIL  c. non-empty value arm broke the PASS verdict or leaked the value into output"
  selftest_fail
  printf '%s\n' "$cf070_c" | grep -F "$cf070_val" | sed 's/^/    | /'
fi

# ARM (d) — a .env with no matching assignment keeps the previous wording.
cf070_d=$(cf070_gate "$(printf 'OTHER_VAR=x\n')" "$HERE/scripts/harness/install-hermes.sh")
if printf '%s\n' "$cf070_d" | grep -Fxq "$cf070_missing_row"; then
  say "  PASS  d. no matching assignment keeps 'no provider key — a turn dies at ...' verbatim"
else
  say "  FAIL  d. the no-assignment wording changed or vanished"
  selftest_fail
  printf '%s\n' "$cf070_d" | grep 'inference_key' | sed 's/^/    | /'
fi
rm -rf "$cf070"
# ch:trace row=CF-081 spec=docs/handbook/chapters/M4-board.md#iiim4s1---write-and-validate-rows-boardctl-board_lockpy wave=none:serial-worker test=tests/selftest.sh::85 doc=docs/BOARD.md#current-measured-state-newest-snapshot-names-the-tip-it-was-measured-at evidence=docs/audits/cf081-snapshot-drift-evidence.txt witness=none:local-fixture-and-live-tip verdict=none:foreman-runs-gitreins commit=none:worker-commit memory=none:foreman-closeout
# CF-081: docs/BOARD.md's "Current measured state" block was typed by hand and drifted — at task
# start the newest bullet read 590/930 against a live tree at 680/1228. The repair is a committed
# checker that grades the block's NEWEST snapshot bullet against the board at the tip the bullet
# ITSELF names (`git cat-file -e` first — a non-resolving label is itself a FAIL, the ac844cb
# precedent), never against the current tracked board, which moves with every append and would
# re-red the bullet on every board change (the flappy check CF-081 forbids). AGENTS.md rule 2: the
# red arms below prove the checker can fail — a corrupted count naming both number pairs, and a
# non-resolving tip label — and the green arm proves it passes on the shipped block. Red and green
# outputs are recorded in docs/audits/cf081-snapshot-drift-evidence.txt.
say "85. the BOARD.md measured-state block is checked against the tip it names (CF-081)"
snapshot_out=$(python3 "$HERE/scripts/board_snapshot_drift.py" --board "$HERE/docs/BOARD.md" --root "$HERE" 2>&1); snapshot_rc=$?
if [ "$snapshot_rc" -eq 0 ] && printf '%s\n' "$snapshot_out" | grep -Fq 'PASS board-snapshot'; then
  say "  PASS  CF-081 green: the checker derives the newest bullet's pair, split and warning count at the tip the bullet names (exit 0)"
  printf '%s\n' "$snapshot_out" | sed 's/^/    | /'
else
  say "  FAIL  CF-081 green arm: the shipped block failed its own check (exit $snapshot_rc)"; selftest_fail
  printf '%s\n' "$snapshot_out" | sed 's/^/    | /'
fi
snap081=$(mktemp -d)
# Red arm a: one corrupted count in the newest bullet must exit nonzero, name BOTH number pairs
# and print the DRIFT literal. The fixture bumps the newest bullet's task-row count by 7.
python3 "$HERE/docs/audits/cf081-fixture.py" bump-rows "$HERE/docs/BOARD.md" "$snap081/BOARD.md"
snap_out=$(python3 "$HERE/scripts/board_snapshot_drift.py" --board "$snap081/BOARD.md" --root "$HERE" 2>&1); snap_rc=$?
if [ "$snap_rc" -ne 0 ] \
  && printf '%s\n' "$snap_out" | grep -Fq 'DRIFT: docs/BOARD.md measured-state block is stale' \
  && printf '%s\n' "$snap_out" | grep -Eq 'doc says [0-9]+ task rows / [0-9]+ events, the board at tip `[0-9a-f]+` carries [0-9]+ / [0-9]+'; then
  say "  PASS  CF-081 red arm a: a corrupted count exits $snap_rc, names both number pairs and prints the DRIFT line"
  printf '%s\n' "$snap_out" | sed 's/^/    | /'
else
  say "  FAIL  CF-081 red arm a: the corrupted count was accepted or the mismatch was not named (exit $snap_rc)"; selftest_fail
  printf '%s\n' "$snap_out" | sed 's/^/    | /'
fi
# Red arm b: a tip label that does not resolve is itself a FAIL naming the label (ac844cb, the
# non-object the block itself documents).
python3 "$HERE/docs/audits/cf081-fixture.py" bad-tip "$HERE/docs/BOARD.md" "$snap081/BOARD2.md"
snap_out=$(python3 "$HERE/scripts/board_snapshot_drift.py" --board "$snap081/BOARD2.md" --root "$HERE" 2>&1); snap_rc=$?
if [ "$snap_rc" -ne 0 ] \
  && printf '%s\n' "$snap_out" | grep -Fq 'ac844cb' \
  && printf '%s\n' "$snap_out" | grep -Fq 'does not resolve'; then
  say "  PASS  CF-081 red arm b: a non-resolving tip label exits $snap_rc naming ac844cb"
else
  say "  FAIL  CF-081 red arm b: the non-resolving tip label was accepted or not named (exit $snap_rc)"; selftest_fail
  printf '%s\n' "$snap_out" | sed 's/^/    | /'
fi
rm -rf "$snap081"

cf162_section
say ""
[ "$fails" -eq 0 ] && finish 0 || finish 1
