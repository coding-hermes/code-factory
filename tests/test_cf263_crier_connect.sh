#!/usr/bin/env bash
# Hermetic CF-263 regression; pass an alternate script path for a red control.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
script=${1:-$root/scripts/bunker-crier-connect.sh}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/node/.node"
export CF263_TMP="$tmp"
cat > "$tmp/bin/bunker" <<'FAKE'
#!/usr/bin/env bash
set -eu
case "$1" in
  cp) cp "$2" "$CF263_TMP/node/.node/crier.json"; printf 'copy\n' >> "$CF263_TMP/copies" ;;
  exec)
    shift
    while [ "$1" != '--' ]; do shift; done
    shift 3
    HOME="$CF263_TMP/node" bash -c "$1" ;;
esac
FAKE
cat > "$tmp/bin/curl" <<'FAKE'
#!/usr/bin/env bash
for arg in "$@"; do url=$arg; done
printf '%s\n' "$url" >> "$CF263_TMP/urls"
case "$url" in
  */health) printf '%s' "${CF263_HEALTH:-200}" ;;
  *) printf '%s' "${CF263_INBOX:-200}" ;;
esac
FAKE
chmod +x "$tmp/bin/bunker" "$tmp/bin/curl"
export PATH="$tmp/bin:$PATH"
args=(--agent demo --server fake --url http://bus --project project)
bash "$script" "${args[@]}" --apply > "$tmp/first"
file="$tmp/node/.node/crier.json"
[ "$(wc -l < "$tmp/copies")" -eq 1 ]
touch -t 202001010000 "$file"
cp -p "$file" "$tmp/original"
bash "$script" "${args[@]}" --apply > "$tmp/second"
cmp -s "$file" "$tmp/original" || { printf 'FAIL: identity bytes changed on second apply\n' >&2; exit 1; }
[ "$(stat -c %y "$file")" = "$(stat -c %y "$tmp/original")" ] || { printf 'FAIL: identity timestamp changed on second apply\n' >&2; exit 1; }
[ "$(wc -l < "$tmp/copies")" -eq 1 ] || { printf 'FAIL: identity was copied again\n' >&2; exit 1; }
grep -F 'no write needed' "$tmp/second" >/dev/null
grep -Fx 'http://bus/agents/demo/inbox/stats' "$tmp/urls" >/dev/null
if grep -F 'inbox?limit=' "$tmp/urls" >/dev/null; then printf 'FAIL: leasing retrieve used\n' >&2; exit 1; fi
if CF263_HEALTH=404 CF263_INBOX=404 bash "$script" "${args[@]}" --check > "$tmp/404"; then
  printf 'FAIL: 404 unexpectedly passed\n' >&2; exit 1
fi
grep -F '404 (ANSWERED-BUT-UNKNOWN: health route not present)' "$tmp/404" >/dev/null
grep -F '404 (ANSWERED-BUT-UNKNOWN: agent or route unknown on the bus)' "$tmp/404" >/dev/null
if grep -F '404 (bus not answering)' "$tmp/404" >/dev/null; then printf 'FAIL: 404 mislabelled\n' >&2; exit 1; fi
# A changed value must still cause a write.
bash "$script" --agent demo --server fake --url http://bus --project changed --apply > "$tmp/changed"
[ "$(wc -l < "$tmp/copies")" -eq 2 ]
python3 -c 'import json,sys; assert json.load(open(sys.argv[1]))["project"] == "changed"' "$file"
printf 'PASS: CF-263 idempotence, 404 classification, non-leasing URL and changed identity\n'
