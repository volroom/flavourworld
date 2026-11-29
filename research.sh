#!/usr/bin/env bash
# Research a spice's traditional-recipe distribution with Claude Code and write data/<spice>.tsv.
#   ./research.sh cumin        research (or re-research) one spice; adds it to the map
#   ./research.sh              re-research every spice already on the map
set -euo pipefail
cd "$(dirname "$0")"

if [ $# -eq 0 ]; then
  for s in $(jq -r '.[]' data/spices.json); do "$0" "$s"; done
  exit
fi

slug=$(echo "$*" | tr 'A-Z ' 'a-z-')
name=${slug//-/ }
file="data/$slug.tsv"
countries=$(jq -r '.features[].properties | "\(.iso)\t\(.name)"' data/countries.geojson)

echo "Researching $name..." >&2
raw=$(claude -p --allowedTools "WebSearch,WebFetch" <<EOF
Research where $name is used in TRADITIONAL recipes (home and regional cooking
with historical roots, not modern fusion or restaurant trends), country by country.

List each country where it is traditionally used.
Omit countries with no meaningful traditional use. Be thorough: check every
continent, and confirm each country with at least one real source.

Output ONLY tab-separated rows, one row per dish, no header, no prose, no code fences:
ISO3<TAB>dish name<TAB>source URL for that dish
Include every well-known traditional dish that uses it (up to ~15 per country).

Use exactly these country codes (ISO3<TAB>name):
$countries
EOF
)

# Keep only well-formed rows with a known country code; report the rest.
rows=$(awk -F'\t' 'NR==FNR { ok[$1]; next }
  NF == 3 && ($1 in ok) { print; next }
  NF { print "rejected: " $0 > "/dev/stderr" }' <(jq -r '.features[].properties.iso' data/countries.geojson) <(echo "$raw") | sort -u)

[ -n "$rows" ] || { echo "No valid rows for $name; $file left unchanged." >&2; exit 1; }

new=$(printf 'iso3\tdish\tsource\n%s\n' "$rows")
[ -f "$file" ] && diff <(cut -f1,2 "$file") <(echo "$new" | cut -f1,2) >&2 || true
echo "$new" > "$file"
jq --arg s "$slug" '. + [$s] | unique' data/spices.json > data/spices.tmp && mv data/spices.tmp data/spices.json
echo "Wrote $(echo "$rows" | wc -l) dishes in $(echo "$rows" | cut -f1 | uniq | wc -l) countries to $file" >&2
