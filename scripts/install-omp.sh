#!/usr/bin/env bash
# install-omp.sh — install the pinned oh-my-pi coding agent under $HOME, bun gated first (CF-221).
#
# Why this exists: @oh-my-pi/pi-coding-agent declares `engines: bun >= 1.4.4` and its `omp`
# entry point is a bun program, so on a node-only host npm can unpack the package while the
# binary can never run. Upstream's `curl omp.sh/install | sh` is banned in this repo (lib.sh:
# downloads are pinned, never piped to a shell), so every install here is a real package-manager
# transaction from the npm registry: bun first — pinned bun@1.4.4 via `npm install --prefix`
# when no satisfying bun exists — then @oh-my-pi/pi-coding-agent@18.16.0 pinned exactly.
#
#   install-omp.sh --check    # read-only: bun gate, then the pinned omp read back by version
#   install-omp.sh --apply    # install it (idempotent: a satisfied pin re-runs to nothing)
#
# Idempotence is the digest guarantee (AGENTS.md rule 5): --apply re-reads the installed
# `omp --version` and short-circuits BEFORE any package-manager call when it already reports
# the pin, so a second --apply cannot re-download and cannot change one byte of the binary.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/lib.sh"

OMP_PACKAGE="@oh-my-pi/pi-coding-agent"
OMP_PIN="18.16.0"
BUN_MIN="1.4.4"   # the floor the package's own engines field declares
BUN_PIN="1.4.4"   # what --apply installs when no bun on the host meets the floor
MODE=""
ROOT="${OMP_INSTALL_ROOT:-$HOME/omp-toolchain}"

usage() {
  echo "usage: $0 --check|--apply [--root DIR]" >&2
  exit 2
}
while [ $# -gt 0 ]; do
  case "$1" in
    --check|--apply) MODE="${1#--}"; shift ;;
    --root) [ $# -ge 2 ] || usage; ROOT="$2"; shift 2 ;;
    *) usage ;;
  esac
done
[ -n "$MODE" ] || usage

OWNED_BUN="$ROOT/bun/node_modules/.bin/bun"
OWNED_OMP="$ROOT/node_modules/.bin/omp"

# tool_version <path> — first line of `<path> --version`, leading v stripped, digits and dots
# only: a usage error or a stack trace must never parse as a version (AGENTS.md rule 3: a
# version row names the value it measured). Prints nothing and returns non-zero otherwise.
tool_version() {
  local out
  out="$("$1" --version 2>/dev/null | head -1)" || return 1
  out="${out#v}"
  case "$out" in
    ''|*[!0-9.]*) return 1 ;;
  esac
  printf '%s\n' "$out"
}

# version_at_least <version> <floor> — sort -V sorts ascending, so the floor sorts first
# exactly when version >= floor (equal strings sort together).
version_at_least() {
  [ "$(printf '%s\n' "$2" "$1" | sort -V | head -1)" = "$2" ]
}

# find_bun — prints "<path> <version>" for the first bun >= BUN_MIN, owned install first so a
# self-installed bun outranks whatever happens to be on PATH. Nothing on stdout when absent.
find_bun() {
  local candidate version
  for candidate in "$OWNED_BUN" "$(have bun)"; do
    [ -n "$candidate" ] || continue
    version="$(tool_version "$candidate")" || continue
    version_at_least "$version" "$BUN_MIN" || continue
    printf '%s %s\n' "$candidate" "$version"
    return 0
  done
  return 1
}

# omp_readback <path> — first line of `<path> --version` when it names the pin. The pin is
# matched as a substring so any upstream version format ("18.16.0", "omp 18.16.0", "v18.16.0")
# reads back; anything else certifies nothing.
omp_readback() {
  local out
  out="$("$1" --version 2>/dev/null | head -1)" || return 1
  case "$out" in
    *"$OMP_PIN"*) printf '%s\n' "$out"; return 0 ;;
    *) return 1 ;;
  esac
}

# find_omp <bun_dir> — prints "<path> <readback>" for the first omp reporting the pin, owned
# install first. omp runs on bun, so its bin dir leads PATH while the version is read.
find_omp() {
  local candidate out
  for candidate in "$OWNED_OMP" "$(have omp)"; do
    [ -n "$candidate" ] || continue
    out="$(PATH="$1:$PATH" omp_readback "$candidate")" || continue
    printf '%s %s\n' "$candidate" "$out"
    return 0
  done
  return 1
}

if [ "$MODE" = check ]; then
  # --- certification: bun gate first, then the pinned omp, nothing installed ---------------
  if ! bun_row="$(find_bun)"; then
    bad "bun" "no bun >= $BUN_MIN on PATH or under $ROOT — omp is a bun program, not a node one; run --apply or install bun >= $BUN_MIN first"
  else
    bun_path="${bun_row% *}"; bun_ver="${bun_row#* }"
    ok "bun" "$bun_path ($bun_ver) — floor $BUN_MIN"
    if omp_row="$(find_omp "$(dirname "$bun_path")")"; then
      omp_path="${omp_row% *}"; omp_out="${omp_row#* }"
      ok "omp" "$omp_path ($omp_out) — pin $OMP_PACKAGE@$OMP_PIN"
    else
      bad "omp" "no $OMP_PACKAGE@$OMP_PIN under $ROOT or on PATH (run --apply)"
    fi
  fi
  verdict "OMP"
  exit $?
fi

# --- apply: bun first, then the pinned package, each install a registry transaction --------
if ! bun_row="$(find_bun)"; then
  npm_bin="$(have npm)" || npm_bin=""
  if [ -z "$npm_bin" ]; then
    bad "bun" "no bun >= $BUN_MIN and no npm — omp cannot be installed here without a package manager (install bun >= $BUN_MIN or npm first)"
    verdict "OMP" action
    exit $?
  fi
  note "no bun >= $BUN_MIN — installing pinned bun@$BUN_PIN with npm (registry transaction, not a piped installer)"
  if ! "$npm_bin" install --prefix "$ROOT/bun" "bun@$BUN_PIN" >&2; then
    bad "bun" "npm install bun@$BUN_PIN into $ROOT/bun failed"
    verdict "OMP" action
    exit $?
  fi
  bun_row="$(find_bun)" || {
    bad "bun" "installed bun@$BUN_PIN did not read back >= $BUN_MIN from $OWNED_BUN"
    verdict "OMP" action
    exit $?
  }
fi
bun_path="${bun_row% *}"; bun_ver="${bun_row#* }"
bun_bin_dir="$(dirname "$bun_path")"
export PATH="$bun_bin_dir:$PATH"   # omp is `#!/usr/bin/env bun` — it needs bun to run
ok "bun" "$bun_path ($bun_ver) — floor $BUN_MIN"

if omp_row="$(find_omp "$(dirname "$bun_path")")"; then
  omp_path="${omp_row% *}"; omp_out="${omp_row#* }"
  ok "omp" "$omp_path ($omp_out) — already pinned $OMP_PACKAGE@$OMP_PIN (unchanged)"
  note "no package manager ran — the pinned install was already present"
else
  if [ -x "$OWNED_OMP" ]; then
    note "replacing a $ROOT install that no longer reads back $OMP_PIN"
  fi
  mkdir -p "$ROOT" || { bad "omp_root" "cannot create $ROOT"; verdict "OMP" action; exit $?; }
  note "installing $OMP_PACKAGE@$OMP_PIN with npm --prefix $ROOT (registry transaction, integrity-checked by npm)"
  if ! "$(have npm)" install --prefix "$ROOT" "$OMP_PACKAGE@$OMP_PIN" >&2; then
    bad "omp" "npm install $OMP_PACKAGE@$OMP_PIN into $ROOT failed"
    verdict "OMP" action
    exit $?
  fi
  omp_out="$(omp_readback "$OWNED_OMP")" || {
    bad "omp" "$OWNED_OMP did not read back $OMP_PIN after install"
    verdict "OMP" action
    exit $?
  }
  ok "omp" "$OWNED_OMP ($omp_out) — pin $OMP_PACKAGE@$OMP_PIN"
fi

# Convenience link, never a byte of the binary: only replace a link or an absent target, never
# a foreign regular file. Absent from PATH stays a note — the pin itself is already certified.
if [ -z "${omp_path:-}" ] || [ "$omp_path" != "$OWNED_OMP" ]; then
  if [ -e "$HOME/.local/bin/omp" ] && [ ! -L "$HOME/.local/bin/omp" ]; then
    warn "omp:link" "$HOME/.local/bin/omp exists and is not a symlink — left untouched"
  else
    mkdir -p "$HOME/.local/bin"
    ln -sfn "$OWNED_OMP" "$HOME/.local/bin/omp"
    case ":$PATH:" in
      *":$HOME/.local/bin:"*) ;;
      *) note "$HOME/.local/bin is not on PATH — run omp via $(readlink -f "$HOME/.local/bin/omp") or add it" ;;
    esac
  fi
fi

verdict "OMP" action
exit $?
