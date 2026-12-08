#!/usr/bin/env bash
# land-branch.sh — production caller for land-node-branch.sh: land a node's branch, then record it.
#
#   ./land-branch.sh --repo DIR --branch NAME --task-id CF-213 [--commit SHA] [--remote origin]
#                    [--main main] [--gate-cmd 'cmd'] [--run-id R] [--actor NAME]
#                    [--no-ff] [--dry-run]
#
# land-node-branch.sh had no production caller: the handbook's M3 census (docs/handbook/chapters/
# M3-repository.md, S2) measured `grep -rn 'land-node-branch' scripts/` matching only the script
# itself and the master-doc manifest, so F5 LANDING stayed operator-triggered and the board never
# learned what a landing landed. This script is the caller:
#
#   1. resolves the envelope's commit (--commit wins, else the tip of <remote>/<branch>, fetched
#      the same way the lander fetches it — in --dry-run, never fetched);
#   2. runs scripts/land-node-branch.sh with the landing's real arguments and streams its rows;
#   3. on a FAILED landing refuses nonzero naming the reason — nothing is appended, ever, so the
#      board cannot carry a landed sha that did not land;
#   4. on success parses the lander's LANDED line for the 40-hex commit it proved an ancestor of
#      <remote>/<main>, and appends one event to <repo>/.coding-hermes/board/events.jsonl:
#
#     {"id":N,"type":"task_completed","event_type":"task_completed","task_id":"<task-id>",
#      "actor":"<actor>","timestamp":"<UTC>","detail":{"landed_sha":"<40hex>",...}}
#
#    The line carries `type` (the event vocabulary the board row's acceptance criteria query with
#    jq) beside the canonical `event_type`, and `detail` as an object — a shape `boardctl validate`
#    grades `RESULT: OK (0 warning(s))`, measured on a scratch board before this shipped. The
#    repo's scripts/boardctl wrapper is not used for the append because it pins `-C` to THIS
#    repository and execs an optional external binary; a landing's target repo is a different
#    checkout that carries no fleet tooling, so the caller writes the append-only line itself,
#    guarded the way docs/BOARD.md's rules guard it: next id derived from the file (never a
#    rewrite), the line jq-validated before the append, and the file read back after it.
#   5. is idempotent (AGENTS.md rule 5): a board that already records <task-id> + landed_sha
#      reports `already recorded` and appends nothing, mirroring the lander's own already-landed
#      path. An appended event must not poison the NEXT landing either: the lander refuses a dirty
#      worktree, and an untracked .coding-hermes/ is exactly such dirt, so before landing the
#      caller adds `.coding-hermes/` to the repo's LOCAL .git/info/exclude (never a tracked file,
#      never history) unless the path is already ignored or git-tracked. A git-TRACKED events
#      file cannot be excluded — there the append leaves a modification the caller discloses in a
#      WARN row: commit the board line before the next landing, or that landing's workdir_clean
#      precondition will refuse it.
#
# Refuses (exit 1, named) before it runs the lander: missing --repo/--branch/--task-id, a --repo
# that is not a git worktree, jq absent (the event line is built and re-read with jq, so writing
# unvalidated JSON is not an option), a commit that cannot be resolved. Refuses after it: a lander
# exit code, a rc=0 run that printed no LANDED line naming a 40-hex sha (a landing without a
# landing claim is a defect, not a success), an append or read-back that does not verify.
# --dry-run appends nothing: it prints what WOULD be appended and exits 0.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/lib.sh"

REPO="" BRANCH="" TASK_ID="" COMMIT="" REMOTE=origin MAIN=main GATE="" RUN_ID="" \
  ACTOR="land-branch" FF_ONLY=1 DRY=0
LANDER="$HERE/land-node-branch.sh"

usage() { awk 'NR>1 && /^#/ { sub(/^# ?/, ""); print; next } NR>1 { exit }' "$0"; exit "${1:-2}"; }

# Same refusal shape as the lander's own refuse: the row, the reason, and a named verdict line.
refuse() {  # refuse <row> <reason>
  bad "$1" "$2"
  say ""
  say "LAND-BRANCH: REFUSED — $2"
  exit 1
}

while [ $# -gt 0 ]; do
  case "$1" in
    --repo)    [ $# -ge 2 ] || { say "refusing: --repo needs a value"; exit 2; }; REPO="$2"; shift 2 ;;
    --branch)  [ $# -ge 2 ] || { say "refusing: --branch needs a value"; exit 2; }; BRANCH="$2"; shift 2 ;;
    --task-id) [ $# -ge 2 ] || { say "refusing: --task-id needs a value"; exit 2; }; TASK_ID="$2"; shift 2 ;;
    --commit)  [ $# -ge 2 ] || { say "refusing: --commit needs a value"; exit 2; }; COMMIT="$2"; shift 2 ;;
    --remote)  [ $# -ge 2 ] || { say "refusing: --remote needs a value"; exit 2; }; REMOTE="$2"; shift 2 ;;
    --main)    [ $# -ge 2 ] || { say "refusing: --main needs a value"; exit 2; }; MAIN="$2"; shift 2 ;;
    --gate-cmd) [ $# -ge 2 ] || { say "refusing: --gate-cmd needs a value"; exit 2; }; GATE="$2"; shift 2 ;;
    --run-id)  [ $# -ge 2 ] || { say "refusing: --run-id needs a value"; exit 2; }; RUN_ID="$2"; shift 2 ;;
    --actor)   [ $# -ge 2 ] || { say "refusing: --actor needs a value"; exit 2; }; ACTOR="$2"; shift 2 ;;
    --no-ff)   FF_ONLY=0; shift ;;
    --dry-run) DRY=1; shift ;;
    -h|--help) usage 0 ;;
    *) say "unknown argument: $1"; usage 2 ;;
  esac
done

[ -n "$REPO" ] && [ -n "$BRANCH" ] && [ -n "$TASK_ID" ] \
  || { say "usage: $0 --repo DIR --branch NAME --task-id ID [--commit SHA] [--remote R] [--main M] [--gate-cmd CMD] [--run-id R] [--actor NAME] [--no-ff] [--dry-run]"; exit 2; }

[ -x "$LANDER" ] || [ -f "$LANDER" ] || refuse lander "no lander at scripts/land-node-branch.sh — the caller is dead wiring without it"
have jq >/dev/null || refuse jq "jq is not on PATH — the event line is built and re-read with jq, so this caller refuses rather than append unvalidated JSON"

TOP=$(git -C "$REPO" rev-parse --show-toplevel 2>/dev/null) \
  || refuse workdir "not a git worktree: $REPO"
BOARD="$TOP/.coding-hermes/board/events.jsonl"

say "land-branch — repo=$TOP branch=$BRANCH task=$TASK_ID $REMOTE/$MAIN commit=${COMMIT:-<branch tip>} $( [ "$DRY" -eq 1 ] && printf 'dry-run' || printf 'land' )"

# --- resolve the commit the landing will name ----------------------------------------------
# --commit wins (an envelope that names a commit is authoritative); otherwise the branch tip is
# the commit. The fetch mirrors the lander's own refspec so the caller resolves against the same
# state the lander will judge; --dry-run fetches nothing, matching the lander's read-only contract.
if [ -n "$COMMIT" ]; then
  commit_sha=$(git -C "$TOP" rev-parse --verify --quiet "${COMMIT}^{commit}" 2>/dev/null) \
    || refuse commit "$COMMIT is not a commit in $TOP"
else
  if [ "$DRY" -eq 0 ]; then
    if ! err=$(git -C "$TOP" fetch --quiet "$REMOTE" "+refs/heads/$BRANCH:refs/remotes/$REMOTE/$BRANCH" 2>&1); then
      note "fetch $REMOTE $BRANCH failed ($(printf '%s' "$err" | head -1 | cut -c1-160)) — resolving from the refs as they stand"
    fi
  fi
  commit_sha=""
  for cand in "refs/remotes/$REMOTE/$BRANCH" "refs/heads/$BRANCH"; do
    if cand_sha=$(git -C "$TOP" rev-parse --verify --quiet "$cand^{commit}" 2>/dev/null); then
      commit_sha="$cand_sha"; break
    fi
  done
  [ -n "$commit_sha" ] || refuse commit "cannot resolve the tip of $BRANCH in $TOP (no refs/remotes/$REMOTE/$BRANCH and no local branch) — fetch the node branch first"
fi
ok commit "landing $BRANCH @ ${commit_sha:0:12}"

# --- keep the append off the worktree's porcelain -------------------------------------------
# The lander refuses a dirty worktree (its own precondition, §42 leg a), and an untracked
# .coding-hermes/ is dirt its porcelain check counts — so a second landing after a first one
# recorded an event would refuse for a reason the recording itself created. A LOCAL exclude
# entry fixes exactly that without touching a tracked file or history; a git-tracked events
# file is left alone (ignore rules do not apply to tracked paths) and is handled by the WARN
# after the append instead.
board_tracked=0
if git -C "$TOP" ls-files --error-unmatch -- .coding-hermes/board/events.jsonl >/dev/null 2>&1; then
  board_tracked=1
elif ! git -C "$TOP" check-ignore -q .coding-hermes 2>/dev/null; then
  # --git-path answers relative to $TOP, not to this caller's cwd; make it absolute before use.
  exclude_file=$(git -C "$TOP" rev-parse --git-path info/exclude 2>/dev/null) || exclude_file=""
  case "$exclude_file" in
    /*) ;;
    */*) exclude_file="$TOP/$exclude_file" ;;
    *)  exclude_file="" ;;
  esac
  if [ -n "$exclude_file" ] \
    && mkdir -p "$(dirname "$exclude_file")" \
    && { grep -qxF '.coding-hermes/' "$exclude_file" 2>/dev/null || printf '.coding-hermes/\n' >> "$exclude_file"; }; then
    ok exclude ".coding-hermes/ stays off $TOP's porcelain (local $exclude_file)"
  else
    note "cannot write the local exclude entry — an untracked $TOP/.coding-hermes/ may refuse the NEXT landing's workdir_clean check"
  fi
fi

# --- land it ---------------------------------------------------------------------------------
landlog=$(mktemp)
trap 'rm -f "$landlog"' EXIT
land_args=(--workdir "$TOP" --branch "$BRANCH" --commit "$commit_sha" --remote "$REMOTE" --main "$MAIN")
[ -n "$GATE" ]   && land_args+=(--gate-cmd "$GATE")
[ -n "$RUN_ID" ] && land_args+=(--run-id "$RUN_ID")
[ "$FF_ONLY" -eq 0 ] && land_args+=(--no-ff)
[ "$DRY" -eq 1 ]     && land_args+=(--dry-run)

# The lander's rows are the operator's evidence, not an internal detail: stream them through.
/bin/bash "$LANDER" "${land_args[@]}" >"$landlog" 2>&1
land_rc=$?
cat "$landlog"
if [ "$land_rc" -ne 0 ]; then
  refuse lander "scripts/land-node-branch.sh exited $land_rc — the landing failed, so no event was appended"
fi

# A dry run predicted a landing; it names no LANDED line and records nothing — exit before the
# parse so a prediction is not refused for failing to be a landing.
if [ "$DRY" -eq 1 ]; then
  say ""
  say "dry-run: would append one task_completed event for $TASK_ID with detail.landed_sha=$commit_sha to $BOARD — appended nothing"
  say "LAND-BRANCH: DRY-RUN — the landing was predicted, no event appended"
  exit 0
fi

# --- parse the LANDED line -------------------------------------------------------------------
# Both success paths name the landed commit first on the line: `LANDED: <branch> @ <sha> in
# <remote>/<main> (pushed <merge>, tip <tip>)` and `LANDED (already): <branch> @ <sha> ...` — the
# first 40-hex match IS the commit the lander proved an ancestor of <remote>/<main>.
landed_line=$(grep -E '^LANDED( \(already\))?: ' "$landlog" | head -1)
landed_sha=$(printf '%s\n' "$landed_line" | grep -Eo '[0-9a-f]{40}' | head -1)
case "$landed_sha" in
  [0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]\
[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]\
[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]\
[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]) ;;
  *) refuse landed_line "the lander exited 0 but printed no LANDED line naming a 40-hex sha — a landing without a landing claim is not a recordable success" ;;
esac
ok landed "$landed_sha parsed from: ${landed_line:0:120}"

# --- record it -------------------------------------------------------------------------------
# Idempotence (AGENTS.md rule 5): an already-recorded landing must not append a twin event, the
# same way the lander's already-landed path merges nothing. The match keys on (task_id,
# landed_sha), so a retry after a refusal is safe and a different sha still records.
if [ -f "$BOARD" ]; then
  recorded=$(jq -s --arg t "$TASK_ID" --arg sha "$landed_sha" \
    '[ .[] | select(((.type // .event_type) == "task_completed") and .task_id == $t and .detail.landed_sha == $sha) ] | length' \
    "$BOARD" 2>/dev/null) || recorded=""
  if [ "${recorded:-0}" -ge 1 ] 2>/dev/null; then
    ok already_recorded "$BOARD already records $TASK_ID landed_sha=$landed_sha — appended nothing"
    say ""
    say "LANDED-BRANCH: $BRANCH @ $landed_sha already recorded for $TASK_ID in $BOARD"
    exit 0
  fi
fi

# Next id derived from the file (append-only: the file is never rewritten), jq-built and
# jq-validated BEFORE it touches the board, then appended and read back.
next_id=1
if [ -f "$BOARD" ]; then
  max_id=$(jq -s '[ .[] | (.id // 0) | numbers ] | max // 0' "$BOARD" 2>/dev/null) || max_id=""
  case "${max_id:-}" in ''|*[!0-9]*) max_id=0 ;; esac
  next_id=$((max_id + 1))
fi
ts=$(date -u +%Y-%m-%dT%H:%M:%SZ)
line=$(jq -nc --argjson id "$next_id" --arg task_id "$TASK_ID" --arg actor "$ACTOR" --arg ts "$ts" \
  --arg sha "$landed_sha" --arg branch "$BRANCH" --arg remote "$REMOTE" --arg main "$MAIN" \
  '{id: $id, type: "task_completed", event_type: "task_completed", task_id: $task_id, actor: $actor,
    timestamp: $ts, detail: {landed_sha: $sha, branch: $branch, remote: $remote, main: $main}}') \
  || refuse event_build "jq could not build the event line — nothing appended"
printf '%s\n' "$line" | jq -e . >/dev/null 2>&1 || refuse event_build "the built event line is not valid JSON — nothing appended"

mkdir -p "$(dirname "$BOARD")" || refuse board_append "cannot create $(dirname "$BOARD")"
if ! printf '%s\n' "$line" >> "$BOARD"; then
  refuse board_append "appending to $BOARD failed — nothing recorded"
fi

# Read the board back (docs/BOARD.md write rule 6): the last line is the line this run appended,
# and the row's own acceptance query returns the sha from THIS file before the append counts.
if ! tail -n 1 "$BOARD" | jq -e . >/dev/null 2>&1 || [ "$(tail -n 1 "$BOARD")" != "$line" ]; then
  refuse board_readback "the last line of $BOARD is not the event this run appended — the append did not verify"
fi
readback=$(jq -r --arg t "$TASK_ID" --arg sha "$landed_sha" \
  'select(((.type // .event_type) == "task_completed") and .task_id == $t) | select(.detail.landed_sha == $sha) | .detail.landed_sha' \
  "$BOARD" 2>/dev/null | tail -1)
[ "$readback" = "$landed_sha" ] \
  || refuse board_readback "the board's own task_completed query did not return $landed_sha for $TASK_ID (got '${readback:-nothing}') — the append did not verify"

# A tracked board cannot be excluded (ignore rules do not reach tracked paths), so the event this
# run appended sits as an uncommitted modification; name it instead of pretending the worktree is
# still clean — the next landing's workdir_clean precondition is the check that will refuse.
if [ "${board_tracked:-0}" -eq 1 ] \
  && [ -n "$(git -C "$TOP" status --porcelain -- .coding-hermes 2>/dev/null)" ]; then
  warn board_uncommitted ".coding-hermes/board/events.jsonl is git-tracked, so the appended event is an uncommitted modification — commit and push it before the next landing, whose workdir_clean precondition refuses a dirty worktree"
fi

say ""
ok recorded "$TASK_ID event $next_id carries detail.landed_sha=$landed_sha in $BOARD"
say "LANDED-BRANCH: $BRANCH @ $landed_sha recorded for $TASK_ID (event $next_id) in $BOARD"
exit 0
