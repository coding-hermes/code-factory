#!/usr/bin/env bash
# CF-099 probe — do the PRD milestone block and the acceptance plan still describe this tree?
# Contract enforced: default mode checks the published-ref board snapshot (the PRD's live status
# block states row/event counts that must match the board at the PUBLISHED ref — CF099_REF,
# default origin/main — not the tip the acceptance plan freezes: the plan's counts and its tip
# were written together, so that comparison could not fail while the published board moved;
# CF-121), the milestone/open blockers, section census and PRD CF-102 layer arms; --sections-only
# checks only the plan/selftest census.
# CF099_PLAN and CF099_SELFTEST override the two census inputs for fixture testing; CF099_PRD
# overrides the PRD the same way (the blocker-leg fixture is a private PRD copy, not this tree's).
# Usage: bash docs/audits/cf099-prd-drift-probe.sh [--sections-only] (cwd: repository root)
set -uo pipefail
cd "$(git rev-parse --show-toplevel)" || exit 2
P=${CF099_PLAN:-docs/ACCEPTANCE-PLAN.md}
S=${CF099_SELFTEST:-tests/selftest.sh}
R=${CF099_PRD:-docs/PRD-code-factory.md}
# Phrasing-tolerant reader for the single "Current state" line. The plan has been written two
# ways ("carries N sections — numbered 1 through N" and "N numbered sections"), and a parser that
# only understands one of them reads the other as "none" and reports drift that is not there.
cs_line() { grep -m1 '^\*\*Current state' "$1"; }
n_sections() { cs_line "$1" | grep -oE 'carries [0-9]+ sections|[0-9]+ numbered sections' | head -1 | grep -oE '[0-9]+'; }
if [ "${1:-}" = --sections-only ]; then
  nsec=$(n_sections "$P")
  msec=$(grep -cE '^say "[0-9]+\.' "$S")
  [ "${nsec:-x}" = "$msec" ] || { echo "DRIFT: plan says ${nsec:-none} sections, tests/selftest.sh has $msec"; d=1; }
  d=${d:-0}
  echo "measured: plan_sections=${nsec:-none} selftest_sections=$msec plan=$P selftest=$S"
  exit "$d"
fi
d=0
ref=${CF099_REF:-origin/main}
nsec=$(n_sections "$P")
# CF-121: the snapshot leg grades the PRD's live status block (the present-tense instrument)
# against the board at the PUBLISHED ref. The old leg compared the plan's counts to the tip the
# plan itself names — both frozen together, so it could not fail while the published board moved
# ahead. Fail closed on every input this leg cannot read: an unresolvable ref, a ref that carries
# no board snapshot, or a status block that states no census.
block=$(awk '/^\*\*Status 20/{f=1} f&&/^$/{exit} f' "$R" | tr '\n' ' ')
prow_st=$(printf '%s' "$block" | grep -oE '[0-9]+ task rows' | head -1 | grep -oE '[0-9]+')
pev_st=$(printf '%s' "$block" | grep -oE '[0-9]+ events' | head -1 | grep -oE '[0-9]+')
if ! git rev-parse --verify --quiet "${ref}^{commit}" >/dev/null 2>&1; then
  echo "DRIFT: published ref $ref is not resolvable, so the snapshot leg certifies nothing"; d=1
elif ! git cat-file -e "$ref:.coding-hermes/board/tasks.jsonl" 2>/dev/null \
  || ! git cat-file -e "$ref:.coding-hermes/board/events.jsonl" 2>/dev/null; then
  echo "DRIFT: published ref $ref carries no board snapshot (.coding-hermes/board/tasks.jsonl and events.jsonl)"; d=1
elif [ -z "$prow_st" ] || [ -z "$pev_st" ]; then
  echo "DRIFT: PRD status block states no task-row/event census, so the snapshot leg certifies nothing"; d=1
else
  prow=$(git show "$ref:.coding-hermes/board/tasks.jsonl" | wc -l)
  pev=$(git show "$ref:.coding-hermes/board/events.jsonl" | wc -l)
  [ "$prow_st" = "$prow" ] || { echo "DRIFT: PRD status block says $prow_st task rows, published ref $ref carries $prow"; d=1; }
  [ "$pev_st" = "$pev" ] || { echo "DRIFT: PRD status block says $pev_st events, published ref $ref carries $pev"; d=1; }
fi
msec=$(grep -cE '^say "[0-9]+\.' "$S")
[ "${nsec:-x}" = "$msec" ] || { echo "DRIFT: plan says ${nsec:-none} sections, tests/selftest.sh has $msec"; d=1; }
printf '%s' "$block" | grep -qE 're-measured at `[0-9a-f]{7,40}`' \
  || { echo "DRIFT: PRD milestone block does not name the tip it was re-measured at"; d=1; }
# Leg A — the milestone's open-blocker list. The id list is read from the SENTENCE that follows
# the "open defect(s)" phrase, not from the whole tail of the block: a dated historical trail
# sentence inside the block (e.g. "the trail for the CF-131 close") names ids that are history,
# not current membership, and sweeping them made the probe report a completed row as a live
# blocker while the block's own list was correct (CF-552). Sentence bounding keeps the CF-115
# vacuity guards intact — the phrase is still required, and an id list that is not in the
# phrase's own sentence still fails closed as "no CF-id list" rather than certifying nothing.
open_part=$(printf '%s' "$block" | sed -nE 's/.*[Oo]pen defects?([^.]*).*/\1/p')
open_ids=$(printf '%s' "$open_part" | grep -oE 'CF-[0-9]{3}' | sort -u | tr '\n' ' ')
if [ -z "$open_part" ]; then
  echo "DRIFT: milestone Status block carries no open-defect phrase, so its blocker leg certifies nothing"
  d=1
elif [ -z "${open_ids// /}" ]; then
  echo "DRIFT: milestone open-defect phrase carries no CF-id list (open_blockers empty), so its blocker leg certifies nothing"
  d=1
fi
for id in $open_ids; do
  st=$(jq -r --arg i "$id" 'select(.id==$i)|.status' .coding-hermes/board/tasks.jsonl)
  [ "$st" = complete ] && { echo "DRIFT: milestone lists $id as an open blocker, board says complete"; d=1; }
done
for t in '§3' '§4' '§14' '§15' '§20' 'layer 10'; do
  grep -qiF -- "$t" "$R" || { echo "DRIFT: CF-102 layer-arm cell does not name $t"; d=1; }
done
# Leg D — the plan's reverse-direction table. CF-099 AC4 requires a reverse-table row for every
# checked-out selftest section, so a probe that never opens that table cannot see a row go missing
# (CF-115). The coverage check — range expansion included, so "| §22–§28 …" covers §23–§28 — already
# ships in docs/audits/cf198-section-mapping.sh; this leg invokes it rather than parsing the table a
# second time.
map_script=docs/audits/cf198-section-mapping.sh
uncovered=
if [ ! -r "$map_script" ]; then
  echo "DRIFT: reverse-direction table leg cannot run — $map_script is missing"
  uncovered=checker-missing
  d=1
else
  maprc=0
  mapout=$(bash "$map_script" --plan "$P" --selftest "$S" 2>&1) || maprc=$?
  uncovered=$(printf '%s\n' "$mapout" | grep -oE '^MISSING §[0-9]+' | grep -oE '[0-9]+' | sort -n | tr '\n' ' ')
  if [ -n "${uncovered// /}" ]; then
    for sec in $uncovered; do
      echo "DRIFT: tests/selftest.sh §$sec has no row in $P's reverse-direction table"
      d=1
    done
  elif [ "$maprc" -ne 0 ]; then
    # The shared coverage check failed for a reason that is not an uncovered tree section. Relay it
    # instead of letting a broken mapping leg read as "table intact".
    echo "DRIFT: reverse-direction table check failed (rc=$maprc): $(printf '%s\n' "$mapout" | sed -n 's/^  FAIL  section-mapping — //p' | tr '\n' ';')"
    d=1
  fi
fi
echo "measured: ref=$ref@$(git rev-parse --short "$ref" 2>/dev/null || echo unresolvable) rows=${prow:-?} events=${pev:-?} prd_rows=${prow_st:-none} prd_events=${pev_st:-none} sections=$msec open_blockers=${open_ids} reverse_table_uncovered=${uncovered:-none}"
[ "$d" -eq 0 ] && echo "OK: PRD status block, milestone blockers and layer arms agree with published ref $ref at $(git rev-parse --short HEAD)"
exit "$d"
