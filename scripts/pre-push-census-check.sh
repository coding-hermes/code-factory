#!/usr/bin/env bash
# pre-push-census-check.sh — refuse a push whose PRD census disagrees with the board it carries.
#
#   scripts/pre-push-census-check.sh [--repo DIR] [--ref SHA]     check one tree, print, exit
#   scripts/pre-push-census-check.sh --pre-push                   pre-push hook protocol
#   scripts/pre-push-census-check.sh --help
#
# CF-563: a board commit that appends rows/events without re-anchoring the census block in
# docs/PRD-code-factory.md pushes main red (recurring: a33d95d8, 62dc239c). This check reads the
# newest `**Status` census block at the pushed tree and counts the board the SAME tree carries
# (.coding-hermes/board/tasks.jsonl and events.jsonl: non-blank parseable rows plus the distinct
# task-status histogram). Any disagreement FAILS with both sets of counts named; agreement PASSES
# with the measured values. Install it with scripts/install-hooks.sh so `git push` runs it.
#
# Exit codes: 0 PASS · 1 FAIL (measured disagreement or unparseable census/board) · 2 usage/env.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/lib.sh"

PRD="docs/PRD-code-factory.md"
TASKS=".coding-hermes/board/tasks.jsonl"
EVENTS=".coding-hermes/board/events.jsonl"
ZERO_SHA="0000000000000000000000000000000000000000"
MAIN_REF="refs/heads/main"
PRE_PUSH=0
REPO=""
REF=""

usage() {
  cat >&2 <<'USAGE'
usage: pre-push-census-check.sh [--repo DIR] [--ref SHA] | --pre-push
  --repo DIR   git checkout (or worktree) whose tree is graded; default: cwd's toplevel
  --ref SHA    commit whose tree is graded; default: HEAD of --repo
  --pre-push   read the pre-push hook's stdin (local_ref local_sha remote_ref remote_sha) and
               gate every refs/heads/main push; other refs pass ungated
exit: 0 PASS, 1 FAIL (census/board disagreement or unparseable inputs), 2 usage/environment
USAGE
}

while [ $# -gt 0 ]; do
  case "$1" in
    --repo)     [ $# -ge 2 ] || { say "FAIL  --repo needs a directory"; usage; exit 2; }
                REPO="$2"; shift 2 ;;
    --ref)      [ $# -ge 2 ] || { say "FAIL  --ref needs a commit"; usage; exit 2; }
                REF="$2"; shift 2 ;;
    --pre-push) PRE_PUSH=1; shift ;;
    --help|-h)  usage; exit 0 ;;
    *)          say "FAIL  unknown argument: $1"; usage; exit 2 ;;
  esac
done

# census_of LINE — print "task_rows events complete in_progress blocked pending" or return 1.
# The census block is one `**Status ...` line carrying all six numbers, e.g.
#   **Status 2026-12-05T19:05Z (board at this commit — 678 task rows, 1208 events:
#   335 complete, 19 in_progress, 5 blocked, 319 pending; ...)
census_of() {
  local line="$1" field
  for field in "task rows" "events" "complete" "in_progress" "blocked" "pending"; do
    printf '%s' "$line" | grep -oE "[0-9]+ $field" | head -1 | grep -oE '[0-9]+' > /dev/null || return 1
  done
  printf '%s %s %s %s %s %s\n' \
    "$(printf '%s' "$line" | grep -oE '[0-9]+ task rows'   | head -1 | grep -oE '[0-9]+')" \
    "$(printf '%s' "$line" | grep -oE '[0-9]+ events'      | head -1 | grep -oE '[0-9]+')" \
    "$(printf '%s' "$line" | grep -oE '[0-9]+ complete'    | head -1 | grep -oE '[0-9]+')" \
    "$(printf '%s' "$line" | grep -oE '[0-9]+ in_progress' | head -1 | grep -oE '[0-9]+')" \
    "$(printf '%s' "$line" | grep -oE '[0-9]+ blocked'     | head -1 | grep -oE '[0-9]+')" \
    "$(printf '%s' "$line" | grep -oE '[0-9]+ pending'     | head -1 | grep -oE '[0-9]+')"
}

# board_stats REF PATH — print "<parseable> <malformed> k:v,..." (statuses sorted) from the
# non-blank JSONL lines of <path> at <ref>. Python does the JSON parse; bash cannot.
board_stats() {
  git -C "$REPO" show "$1:$2" 2>/dev/null | python3 -c '
import json, sys
from collections import Counter
rows = 0
bad = 0
statuses = Counter()
for line in sys.stdin:
    if not line.strip():
        continue
    rows += 1
    try:
        statuses[str(json.loads(line).get("status", ""))] += 1
    except Exception:
        bad += 1
print(rows, bad, ",".join(f"{k}:{v}" for k, v in sorted(statuses.items())))'
}

# check_tree REPO REF — the single gate, reused by both modes.
check_tree() {
  local repo="$1" ref="$2"
  local census_line census tasks_stats events_stats
  census_line="$(git -C "$repo" show "$ref:$PRD" 2>/dev/null | grep -m1 '^\*\*Status ' || true)"
  if [ -z "$census_line" ]; then
    bad "CF-563 census gate — $PRD at $ref carries no \`**Status\` census block" \
        "cannot verify the board this push publishes"
    return 1
  fi
  census="$(census_of "$census_line")" || {
    bad "CF-563 census gate — $PRD at $ref: census block missing one of the six counts" \
        "$(printf '%s' "$census_line" | cut -c1-160)"
    return 1
  }
  tasks_stats="$(board_stats "$ref" "$TASKS")"
  if [ -z "$tasks_stats" ]; then
    bad "CF-563 census gate — $TASKS unreadable at $ref" "git show failed"
    return 1
  fi
  events_stats="$(board_stats "$ref" "$EVENTS")"
  if [ -z "$events_stats" ]; then
    bad "CF-563 census gate — $EVENTS unreadable at $ref" "git show failed"
    return 1
  fi
  local t_rows t_bad t_hist e_rows e_bad e_hist
  read -r t_rows t_bad t_hist <<< "$tasks_stats"
  read -r e_rows e_bad e_hist <<< "$events_stats"
  local c_rows c_events c_complete c_prog c_blocked c_pending
  read -r c_rows c_events c_complete c_prog c_blocked c_pending <<< "$census"
  local fail=""
  [ "$t_bad" -eq 0 ]  || fail="malformed task lines: $t_bad"
  [ "$e_bad" -eq 0 ]  || fail="$fail malformed event lines: $e_bad"
  [ "$t_rows" = "$c_rows" ]     || fail="task rows: PRD $c_rows vs board $t_rows"
  [ "$e_rows" = "$c_events" ]   || fail="$fail events: PRD $c_events vs board $e_rows"
  # status histogram: the census's four counts must equal the board's distinct counts exactly —
  # compared as sorted k:v lists with zero-count entries dropped, so a census that says "0
  # blocked" matches a board with no blocked rows, and any count the census omits or invents
  # (including statuses outside the four) still mismatches
  local hist hist_show
  hist_show="complete:$c_complete,in_progress:$c_prog,blocked:$c_blocked,pending:$c_pending"
  hist="$(printf '%s\n' "complete:$c_complete" "in_progress:$c_prog" "blocked:$c_blocked" "pending:$c_pending" \
          | grep -v ':0$' | sort | paste -sd, -)"
  if [ "$t_hist" != "$hist" ]; then
    fail="$fail statuses: PRD $hist vs board $t_hist"
  fi
  if [ -n "$fail" ]; then
    say "FAIL  CF-563 census gate at $ref: PRD says $c_rows task rows / $c_events events ($hist_show); board carries $t_rows task rows / $e_rows events ($t_hist)$([ "$t_bad" -gt 0 ] && printf ' [%s malformed]' "$t_bad")$([ "$e_bad" -gt 0 ] && printf ' [%s malformed]' "$e_bad")"
    note "re-anchor the newest **Status block in $PRD to the counts above before pushing"
    return 1
  fi
  ok "CF-563 census gate at $ref — PRD census = board" \
     "$c_rows task rows / $c_events events ($hist)"
  return 0
}

if [ "$PRE_PUSH" -eq 1 ]; then
  if [ -z "$REPO" ]; then
    REPO="$(git rev-parse --show-toplevel 2>/dev/null)" || {
      say "FAIL  --pre-push: not inside a git checkout"; exit 2; }
  fi
  rc=0
  gated=0
  while read -r local_ref local_sha remote_ref _remote_sha; do
    [ -n "${local_ref:-}" ] || continue
    [ "$remote_ref" = "$MAIN_REF" ] || continue
    [ "$local_sha" != "$ZERO_SHA" ] || continue   # deletion of main: nothing to grade
    gated=$((gated + 1))
    check_tree "$REPO" "$local_sha" || rc=1
  done
  [ "$gated" -gt 0 ] || note "CF-563 census gate: no refs/heads/main push in this invocation"
  exit "$rc"
fi

if [ -z "$REPO" ]; then
  REPO="$(git rev-parse --show-toplevel 2>/dev/null)" || {
    say "FAIL  --repo not given and cwd is not a git checkout"; usage; exit 2; }
fi
[ -d "$REPO" ] || { say "FAIL  --repo is not a directory: $REPO"; exit 2; }
if [ -z "$REF" ]; then
  REF="$(git -C "$REPO" rev-parse HEAD 2>/dev/null)" || {
    say "FAIL  --ref not given and $REPO has no HEAD"; exit 2; }
fi
git -C "$REPO" rev-parse --verify "${REF}^{commit}" >/dev/null 2>&1 || {
  say "FAIL  --ref is not a commit in $REPO: $REF"; exit 2; }
check_tree "$REPO" "$REF"
