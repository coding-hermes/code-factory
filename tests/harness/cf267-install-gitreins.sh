#!/usr/bin/env bash
# End-to-end CF-267 regression; set GITREINS_VENV to a venv containing GitReins 0.17.1.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
venv=${GITREINS_VENV:-$HOME/gitreins-venv}
bin="$venv/bin/gitreins"
[ -x "$bin" ] && [ "$("$bin" --version)" = 'gitreins 0.17.1' ] || { echo 'FAIL: GITREINS_VENV must contain GitReins 0.17.1' >&2; exit 1; }
tmp=$(mktemp -d "${TMPDIR:-/tmp}/cf267.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" XDG_CONFIG_HOME="$tmp/home/.config" GIT_CONFIG_NOSYSTEM=1 GITREINS_VENV="$venv"
unset GIT_CONFIG_GLOBAL GIT_CONFIG_SYSTEM GIT_CO_AUTHOR || true
mkdir -p "$HOME" "$tmp/old"
git init -q --bare "$tmp/origin.git"
git clone -q "$tmp/origin.git" "$tmp/red"
git clone -q "$tmp/origin.git" "$tmp/fixed"
git -C "$root" show 6b7bd272:scripts/install-gitreins.sh > "$tmp/old/install-gitreins.sh"
cp "$root/scripts/lib.sh" "$tmp/old/lib.sh"
args=(--apply --author-name fixture --author-email fixture@example.invalid)
if bash "$tmp/old/install-gitreins.sh" "${args[@]}" --repo "$tmp/red" >"$tmp/red.log" 2>&1; then
  echo 'FAIL: old installer unexpectedly succeeded' >&2; exit 1
fi
[ -x "$tmp/red/.git/hooks/pre-commit" ] && [ ! -f "$tmp/red/.gitreins/config.yaml" ]
if (cd "$tmp/red" && "$bin" guard) >"$tmp/red-guard.log" 2>&1; then
  echo 'FAIL: old guard unexpectedly succeeded' >&2; exit 1
fi
grep -q 'no .gitreins/config.yaml' "$tmp/red-guard.log"
echo 'PASS red control: old installer wrote hook without config; guard refused missing config'
if bash "$root/scripts/install-gitreins.sh" "${args[@]}" --repo "$tmp/fixed" >"$tmp/fixed.log" 2>&1; then
  echo 'FAIL: installer accepted missing config' >&2; exit 1
fi
[ ! -e "$tmp/fixed/.git/hooks/pre-commit" ] && [ ! -f "$tmp/fixed/.gitreins/config.yaml" ]
[ "$(grep -c '  FAIL  ' "$tmp/fixed.log")" -eq 1 ]
grep -Fq 'gitreins init)' "$tmp/fixed.log"
echo 'PASS refusal: one actionable config failure; no hook written'
(cd "$tmp/fixed" && "$bin" init </dev/null) >"$tmp/init.log" 2>&1
[ -f "$tmp/fixed/.gitreins/config.yaml" ]
bash "$root/scripts/install-gitreins.sh" "${args[@]}" --repo "$tmp/fixed" >"$tmp/apply.log" 2>&1 || { cat "$tmp/apply.log"; exit 1; }
[ -x "$tmp/fixed/.git/hooks/pre-commit" ]
(cd "$tmp/fixed" && "$bin" guard) >"$tmp/guard.log" 2>&1 || { cat "$tmp/guard.log"; exit 1; }
grep -q 'PASS' "$tmp/guard.log"
echo 'PASS initialized clone: config exists, hook installed, GitReins guard PASS'
