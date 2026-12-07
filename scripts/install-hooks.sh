#!/usr/bin/env bash
# install-hooks.sh — wire this repo's pre-push census gate (CF-563) into .git/hooks/pre-push.
#
#   scripts/install-hooks.sh [--repo DIR] [--force]
#
# Installs (or refreshes) the CF-563 block in <git dir>/hooks/pre-push so every push of
# refs/heads/main runs scripts/pre-push-census-check.sh before the ref moves. Idempotent:
# re-running refreshes the managed block in place and changes nothing else (AGENTS.md rule 5).
# An existing pre-push hook that does NOT carry the CF563 sentinel is foreign — the installer
# refuses to touch it unless --force is given; --force replaces the whole file.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/lib.sh"

REPO=""
FORCE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --repo)  [ $# -ge 2 ] || { say "FAIL  --repo needs a directory"; exit 2; }
             REPO="$2"; shift 2 ;;
    --force) FORCE=1; shift ;;
    --help|-h) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) say "FAIL  unknown argument: $1"; exit 2 ;;
  esac
done

if [ -z "$REPO" ]; then
  REPO="$(git rev-parse --show-toplevel 2>/dev/null)" || {
    bad "install-hooks --repo not given and cwd is not a git checkout" "run from the repo, or pass --repo"; exit 2; }
fi
GIT_COMMON="$(git -C "$REPO" rev-parse --git-common-dir 2>/dev/null)" || {
  bad "install-hooks: $REPO is not a git checkout" "git rev-parse --git-common-dir failed"; exit 2; }
case "$GIT_COMMON" in
  /*) ;;                       # absolute: worktrees report the main .git
  *)  GIT_COMMON="$REPO/$GIT_COMMON" ;;
esac
HOOKS_DIR="$GIT_COMMON/hooks"
CHECK_SCRIPT="$REPO/scripts/pre-push-census-check.sh"
HOOK_FILE="$HOOKS_DIR/pre-push"

[ -f "$CHECK_SCRIPT" ] || {
  bad "install-hooks: gate script missing at $CHECK_SCRIPT" "the hook would be dead wiring"; exit 2; }
mkdir -p "$HOOKS_DIR" || { bad "install-hooks: cannot create $HOOKS_DIR" "check permissions"; exit 2; }

BEGIN="# CF563-BEGIN (managed by scripts/install-hooks.sh — refresh by re-running the installer)"
END="# CF563-END"

if [ -f "$HOOK_FILE" ] && ! grep -q "CF563-BEGIN" "$HOOK_FILE"; then
  if [ "$FORCE" -eq 0 ]; then
    bad "install-hooks: $HOOK_FILE exists and is foreign (no CF563 sentinel)" \
        "inspect it; pass --force to replace the whole file"
    exit 2
  fi
  warn "replacing foreign pre-push hook at $HOOK_FILE (--force)"
fi

if [ -f "$HOOK_FILE" ]; then
  # strip any previous managed block, then append the fresh one — foreign lines survive a refresh
  sed -i '/^# CF563-BEGIN/,/^# CF563-END/d' "$HOOK_FILE"
fi
cat >> "$HOOK_FILE" <<EOF
$BEGIN
# CF-563: a board commit whose PRD census disagrees with the board it carries must not land on
# origin/main. Delegates the whole decision to the tracked gate so the hook cannot drift from it.
cf563_check="\$(git rev-parse --show-toplevel 2>/dev/null)/scripts/pre-push-census-check.sh"
if [ ! -f "\$cf563_check" ]; then
  echo "  FAIL  CF-563 census gate not found at \$cf563_check" >&2
  exit 1
fi
bash "\$cf563_check" --pre-push
exit \$?
$END
EOF
chmod 755 "$HOOK_FILE"

ok "pre-push hook installed at $HOOK_FILE" "gate: scripts/pre-push-census-check.sh"
bash -n "$HOOK_FILE" || { bad "installed hook fails bash -n" "$HOOK_FILE"; exit 1; }
note "idempotence: re-running this installer refreshes only the CF563 block"
exit 0
