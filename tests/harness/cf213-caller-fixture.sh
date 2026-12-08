#!/usr/bin/env bash
# cf213-caller-fixture.sh — prove the production caller for land-node-branch.sh lands a branch
# AND records the landed commit in the target repo's board (CF-213).
#
#   bash tests/harness/cf213-caller-fixture.sh
#
# Builds a scratch git repo with a bare origin, pushes a node branch the way a node pushes it,
# and runs scripts/land-branch.sh — the production caller — against it. Asserts, all measured:
#   1. the caller exits 0 and its output carries the lander's LANDED line;
#   2. the 40-hex sha on that LANDED line is exactly what the board records:
#      jq -r 'select(.type=="task_completed" and .task_id=="CF-213") | .detail.landed_sha'
#      over the scratch repo's .coding-hermes/board/events.jsonl returns the same sha;
#   3. that sha is an ancestor of the bare origin's main (the landing really landed);
#   4. a landing that FAILS (red gate) refuses nonzero, names the refusal, and appends NOTHING —
#      the board never carries a landed sha that did not land;
#   5. re-running the caller after the landing is idempotent: exit 0 and still exactly one
#      task_completed event for CF-213 naming that sha (AGENTS.md rule 5).
# Prints `CF-213 caller fixture PASS` and exits 0 only when every assertion measured green.
# No network: every remote here is a local path.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
CALLER="$ROOT/scripts/land-branch.sh"
LANDER="$ROOT/scripts/land-node-branch.sh"

fail() {
  printf 'CF-213 caller fixture FAIL: %s\n' "$1"
  exit 1
}

# The red-proof contract: at the parent of the fix neither script exists, so this fixture must
# fail here, naming what is missing — never drift past it to a pass built on dead wiring.
[ -f "$CALLER" ] || fail "no production caller at scripts/land-branch.sh — nothing invokes $(basename "$LANDER"), so a landing cannot be recorded; this is the defect CF-213 fixes"
[ -f "$LANDER" ] || fail "no lander at scripts/land-node-branch.sh — the caller has nothing to call"

command -v jq >/dev/null 2>&1 || fail "jq is not on PATH — the board assertions are jq queries"
command -v git >/dev/null 2>&1 || fail "git is not on PATH"

tmpd=$(mktemp -d) || fail "cannot create a scratch dir"
trap 'rm -rf "$tmpd"' EXIT

export GIT_AUTHOR_NAME=fixture GIT_AUTHOR_EMAIL=fixture@example.invalid
export GIT_COMMITTER_NAME=fixture GIT_COMMITTER_EMAIL=fixture@example.invalid
# The lander reads an expected run id from the ambient CF_RUN_ID; an inherited value would turn
# this fixture's landings into attribution assertions it never asked for. Unset it (§42 does too).
unset CF_RUN_ID || true

# --- a scratch target repo with a bare origin, the way a node leaves one ---------------------
git init -q -b main "$tmpd/src" 2>/dev/null || fail "git init failed"
printf 'base\n' > "$tmpd/src/README"
git -C "$tmpd/src" add README && git -C "$tmpd/src" commit -qm base
git clone -q --bare "$tmpd/src" "$tmpd/origin.git" || fail "bare origin clone failed"
git clone -q "$tmpd/origin.git" "$tmpd/wd" || fail "work clone failed"

git -C "$tmpd/wd" checkout -q -b node/crier/cf213
printf 'node work\n' > "$tmpd/wd/node.txt"
git -C "$tmpd/wd" add node.txt && git -C "$tmpd/wd" commit -qm "node: land this (CF-213 fixture)"
git -C "$tmpd/wd" push -q origin node/crier/cf213:refs/heads/node/crier/cf213 || fail "node branch push failed"
git -C "$tmpd/wd" checkout -q main
[ -z "$(git -C "$tmpd/wd" status --porcelain)" ] || fail "scratch worktree is dirty before the landing"

board="$tmpd/wd/.coding-hermes/board/events.jsonl"

# --- 1+2+3: one landing, one event, one sha, and it is on origin/main ------------------------
out=$(/bin/bash "$CALLER" --repo "$tmpd/wd" --branch node/crier/cf213 --task-id CF-213 2>&1)
rc=$?
[ "$rc" -eq 0 ] || fail "caller exited $rc on a landing that should land; output follows
$out"
printf '%s\n' "$out" | grep -Eq '^LANDED: node/crier/cf213 @ [0-9a-f]{40} in origin/main' \
  || fail "caller output carries no LANDED line naming the landed commit; output follows
$out"
landed_sha=$(printf '%s\n' "$out" | grep -E '^LANDED: ' | head -1 | grep -Eo '[0-9a-f]{40}' | head -1)
printf '%s' "$landed_sha" | grep -Eq '^[0-9a-f]{40}$' || fail "no 40-hex sha parsed from the caller's LANDED line"

[ -f "$board" ] || fail "the caller appended no events file at $board"
recorded=$(jq -r 'select(.type=="task_completed" and .task_id=="CF-213") | .detail.landed_sha' "$board")
[ "$recorded" = "$landed_sha" ] || fail "the board records landed_sha='${recorded:-<empty>}', but the LANDED line names $landed_sha"
printf '%s' "$recorded" | grep -Eq '^[0-9a-f]{40}$' || fail "the recorded landed_sha is not a 40-hex commit sha: '$recorded'"

git -C "$tmpd/origin.git" merge-base --is-ancestor "$recorded" refs/heads/main \
  || fail "$recorded is not an ancestor of the fixture origin's main — the board would record a commit that did not land"
git -C "$tmpd/wd" fetch -q origin 2>/dev/null
git -C "$tmpd/wd" merge-base --is-ancestor "$recorded" refs/remotes/origin/main \
  || fail "$recorded is not an ancestor of origin/main from the target repo's view"

# The event reads under BOTH vocabularies it claims: the row's `type` (above) and the canonical
# writer's `event_type`, so a boardctl validate over the scratch board grades the shape too.
jq -se '[ .[] | select(.event_type=="task_completed" and .task_id=="CF-213" and .detail.landed_sha=="'"$landed_sha"'") ] | length == 1' \
  "$board" | grep -q true || fail "the event does not read as a canonical task_completed event naming the sha"

# --- 4: a landing that fails records NOTHING -------------------------------------------------
git -C "$tmpd/wd" checkout -q -b node/crier/cf213-bad main
printf 'bad work\n' > "$tmpd/wd/bad.txt"
git -C "$tmpd/wd" add bad.txt && git -C "$tmpd/wd" commit -qm "node: red gate fixture"
git -C "$tmpd/wd" push -q origin node/crier/cf213-bad:refs/heads/node/crier/cf213-bad || fail "bad-branch push failed"
git -C "$tmpd/wd" checkout -q main

out=$(/bin/bash "$CALLER" --repo "$tmpd/wd" --branch node/crier/cf213-bad --task-id CF-213 --gate-cmd 'exit 7' 2>&1)
rc=$?
[ "$rc" -ne 0 ] || fail "a red-gate landing exited 0 — the caller must refuse a failed landing; output follows
$out"
printf '%s\n' "$out" | grep -Fq 'LAND-BRANCH: REFUSED' \
  || fail "the failed landing did not print a named refusal; output follows
$out"
printf '%s\n' "$out" | grep -Fq 'no event was appended' \
  || fail "the refusal does not say whether an event was appended; output follows
$out"
bad_sha=$(git -C "$tmpd/wd" rev-parse refs/remotes/origin/node/crier/cf213-bad)
grep -q "$bad_sha" "$board" \
  && fail "the board names $bad_sha — a sha whose landing failed was recorded"
jq -se '[ .[] | select(((.type // .event_type)=="task_completed") and .task_id=="CF-213") ] | length == 1' \
  "$board" | grep -q true || fail "the failed landing changed the board's CF-213 event count"

# --- 5: the same landing again is idempotent -------------------------------------------------
out=$(/bin/bash "$CALLER" --repo "$tmpd/wd" --branch node/crier/cf213 --task-id CF-213 2>&1)
rc=$?
[ "$rc" -eq 0 ] || fail "re-running a landed landing exited $rc; output follows
$out"
jq -se '[ .[] | select(((.type // .event_type)=="task_completed") and .task_id=="CF-213" and .detail.landed_sha=="'"$landed_sha"'") ] | length == 1' \
  "$board" | grep -q true || fail "the re-run appended a duplicate event for the same landed sha"
grep -q 'already record' <<<"$out" || fail "the re-run did not report its idempotence; output follows
$out"

unset GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL
printf 'CF-213 caller fixture PASS\n'
