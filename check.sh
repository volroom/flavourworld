#!/usr/bin/env bash
# Check that each source in data/<spice>.tsv loads and mentions the spice, by its English name
# or any local name in data/<spice>-names.tsv, as whole words (so methi does not match "something").
#   ./check.sh fenugreek > check.tsv    rows: status (ok/NO-MENTION/DEAD), http code, iso3, dish, source
# NO-MENTION can be a false alarm: pages built by JavaScript, PDFs, bot blocks.
set -euo pipefail
cd "$(dirname "$0")"

slug=$(echo "$*" | tr 'A-Z ' 'a-z-')
[ -f "data/$slug.tsv" ] || { echo "No data/$slug.tsv" >&2; exit 1; }

export terms=$(mktemp)
trap 'rm -f "$terms"' EXIT
echo "${slug//-/ }" > "$terms"
if [ -f "data/$slug-names.tsv" ]; then
  tail -n +2 "data/$slug-names.tsv" | cut -f2 | tr ',' '\n' | sed 's/^ *//; s/ *$//' | grep . >> "$terms" || true
else
  echo "No data/$slug-names.tsv; matching on '${slug//-/ }' only." >&2
fi

check() {
  IFS=$'\t' read -r iso dish url <<<"$1"
  for try in 1 2; do  # retry once: one-off failures are common
    body=$(curl -sL -m 20 -A Mozilla -w '\n%{http_code}' "$url" 2>/dev/null | tr -d '\0') || true
    code=${body##*$'\n'}
    [ "$code" -ge 200 ] 2>/dev/null && [ "$code" -lt 400 ] && break
  done
  if ! [ "$code" -ge 200 ] 2>/dev/null || [ "$code" -ge 400 ]; then s=DEAD
  elif grep -qiwF -f "$terms" <<<"${body%$'\n'*}"; then s=ok
  else s=NO-MENTION; fi
  printf '%s\t%s\t%s\t%s\t%s\n' "$s" "$code" "$iso" "$dish" "$url"
}
export -f check

out=$(tail -n +2 "data/$slug.tsv" | xargs -P 16 -d '\n' -I{} bash -c 'check "$1"' _ {} | sort)
echo "$out"
cut -f1 <<<"$out" | sort | uniq -c >&2
