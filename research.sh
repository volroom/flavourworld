#!/usr/bin/env bash
# Research a spice's traditional-recipe distribution with Claude Code and write data/<spice>.tsv.
#   ./research.sh cumin        research (or re-research) one spice; adds it to the map
#   ./research.sh --more cumin fill gaps: keep the existing dishes and add new ones, thin countries first
#   ./research.sh              re-research every spice already on the map
set -euo pipefail
cd "$(dirname "$0")"

if [ $# -eq 0 ]; then
  for s in $(jq -r '.[]' data/spices.json); do "$0" "$s"; done
  exit
fi

more=
if [ "$1" = --more ]; then more=1; shift; fi
[ $# -gt 0 ] || { echo "Usage: ./research.sh [--more] <spice>" >&2; exit 1; }

slug=$(echo "$*" | tr 'A-Z ' 'a-z-')
name=${slug//-/ }
file="data/$slug.tsv"
[ ! "$more" ] || [ -f "$file" ] || { echo "No $file to add to; run ./research.sh $slug first." >&2; exit 1; }
# A name blends.tsv doesn't use won't pick up blend dishes; catch typos like chili/chilli.
jq -e --arg s "$slug" 'index($s)' data/spices.json >/dev/null || cut -f1,2 data/blends.tsv | tr '\t' '\n' | grep -qx "$slug" ||
  echo "Warning: '$slug' is new and not in data/blends.tsv; check the spelling matches any blend that contains it." >&2
countries=$(jq -r '.features[].properties | "\(.iso)\t\(.name)"' data/countries.geojson)

# ask < prompt: Claude with web search and nothing else. Opening pages and starting subagents used up
# a whole usage limit on one spice; check.sh checks the links with curl instead.
# Sonnet and standard searches keep the cost down.
ask() {
  claude -p --model sonnet --tools WebSearch --allowedTools WebSearch --strict-mcp-config \
    --append-system-prompt 'Always use WebSearch in "standard" mode, never "extended".'
}

# keep <columns> <text>: well-formed rows with a known country code (and a URL in column 3); report the rest.
keep() {
  awk -F'\t' -v n="$1" 'NR==FNR { ok[$1]; next }
    NF == n && ($1 in ok) && (n < 3 || $3 ~ /^https?:\/\//) { print; next }
    NF { print "rejected: " $0 > "/dev/stderr" }' <(jq -r '.features[].properties.iso' data/countries.geojson) <(echo "$2") | sort -u
}

# Extra rule for names that need one; goes into both prompts below.
note=
case $slug in
  cinnamon) note="Cassia does NOT count as cinnamon. Leave out names and dishes that mean cassia: Chinese 桂皮 and
肉桂, Vietnamese quế, Korean 계피, Indonesian kayu manis (Cinnamomum burmannii). A recipe that just says
cinnamon, or a language's general word for it (canela, tarçın, dalchini, قرفة), does count." ;;
  green-cardamom) note="A recipe that just says cardamom, or a language's general word for it (hel, elaichi, kardemumma),
counts as green cardamom. Black cardamom (badi elaichi, 草果 cao guo, thảo quả) and Ethiopian korarima do NOT count." ;;
  chilli) note="Chilli means HOT chillies: fresh, dried, flaked or ground, including cayenne, gochugaru and ají.
Paprika (pimentón, Hungarian paprika), bell peppers and other sweet peppers do NOT count, and nor does
black pepper. Leave out names that mean those; where one word covers several, give the hot chilli form." ;;
  paprika) note="Paprika means the ground dried red pepper, sweet, smoked or hot (pimentón, Hungarian paprika).
Fresh or whole peppers, chilli powder, cayenne and chilli flakes do NOT count. Where one word also means
the fresh vegetable (German Paprika, Hungarian paprika), count only dishes that use the ground spice." ;;
esac

# Local names, written once so hand fixes survive re-research; delete the file to regenerate.
names_file="data/$slug-names.tsv"
if [ ! -f "$names_file" ]; then
  echo "Finding local names for $name..." >&2
  names=$(keep 2 "$(ask <<EOF
For each country below where $name is known in cooking, give what cooks there call it
in the country's main languages: native script and common Latin transliteration, plus
regional names. Only names for $name itself, not related or similarly named plants
(e.g. utskho suneli is blue fenugreek, not fenugreek). If a country has no name of its own
for $name and uses the local word for a different plant instead, omit that country.
$note

Output ONLY tab-separated rows, no header, no prose, no code fences:
ISO3<TAB>names, comma-separated, a romanised spelling being a name of its own: كمون, kammūn
(no brackets, no language labels)

Use exactly these country codes (ISO3<TAB>name):
$countries
EOF
)")
  [ -n "$names" ] || { echo "No local names found for $name; $file left unchanged." >&2; exit 1; }
  printf 'iso3\tnames\n%s\n' "$names" > "$names_file"
  echo "Wrote $(echo "$names" | wc -l) countries' names to $names_file; check them, then rerun if you fix any." >&2
fi

existing= gaps=
if [ "$more" ]; then
  existing=$(tail -n +2 "$file")
  gaps="We already have the dishes below. Output ONLY NEW rows, never these again, not even under
another spelling or translation. Search first for countries that have no dishes yet, then
for those with few dishes for how much their cooking uses $name:
$(cut -f1,2 <<<"$existing")
"
fi

echo "Researching $name..." >&2
raw=$(ask <<EOF
Research where $name is used in TRADITIONAL recipes (home and regional cooking
with historical roots, not modern fusion or restaurant trends), country by country.

List each country where it is traditionally used.
Omit countries with no meaningful traditional use. Be thorough: check every
continent, and confirm each country with at least one real source.

When the searches are done, your next message must be the rows themselves, not a note that you will write them.
Output ONLY tab-separated rows, one row per dish, no header, no prose, no code fences:
ISO3<TAB>dish name<TAB>source URL for that dish
Include every well-known traditional dish that uses it (up to ~15 per country).
The source must be a page about that specific dish (its own Wikipedia article or a
recipe for it), with a URL copied exactly from your search results, never from memory
or guessed. Not a page about a whole cuisine or about $name itself, and don't reuse one URL for several dishes.
Leave a dish out if no search result shows that it uses $name.
Count only $name itself, not related or similarly named plants (e.g. black cardamom
or korarima when researching green cardamom, or blue fenugreek when researching fenugreek).
$note

Search each country in its own languages, using what cooks there call $name
(ISO3<TAB>local names). Countries not listed here are unlikely, but include them if
you find real evidence:
$(tail -n +2 "$names_file")

${gaps}
Use at most about 100 searches in total. Spend them on the countries where $name matters
most and on dishes that still lack a source, not on rechecking ones you have.

Use exactly these country codes (ISO3<TAB>name):
$countries
EOF
)

rows=$(keep 3 "$raw")

# With --more, add to the existing rows; on a repeated country and dish the existing row wins.
[ -n "$rows" ] && [ "$more" ] && rows=$(printf '%s\n%s\n' "$existing" "$rows" | awk -F'\t' '!seen[tolower($1 FS $2)]++' | sort -u)

[ -n "$rows" ] || { echo "No valid rows for $name; $file left unchanged." >&2; exit 1; }

new=$(printf 'iso3\tdish\tsource\n%s\n' "$rows")
[ -f "$file" ] && diff <(cut -f1,2 "$file") <(echo "$new" | cut -f1,2) >&2 || true
echo "$new" > "$file"
jq --arg s "$slug" '. + [$s] | unique' data/spices.json > data/spices.tmp && mv data/spices.tmp data/spices.json
echo "Wrote $(echo "$rows" | wc -l) dishes in $(echo "$rows" | cut -f1 | uniq | wc -l) countries to $file" >&2

# About-box info, written once so hand edits survive re-research; delete the file to regenerate.
info="data/$slug.json"
if [ ! -f "$info" ]; then
  echo "Writing $name info..." >&2
  ask <<EOF | sed '/^```/d' > "$info.tmp" || true
Write a short reference entry for the seasoning "$name" (a spice, herb or spice blend).
Output ONLY a JSON object, no prose, no code fences, with these string keys:
  "scientific": botanical name, e.g. "Cuminum cyminum" ("" for a blend)
  "smell": one or two sentences on its aroma
  "taste": one or two sentences on its flavour
  "grown": two or three sentences on how and where it is grown and harvested,
           or for a blend, where it comes from and how it is made
  "wikipedia": the exact title of its English Wikipedia article
Use British spelling.
EOF
  if jq -e 'type == "object" and (.smell | type == "string")' "$info.tmp" >/dev/null 2>&1; then
    jq . "$info.tmp" > "$info"; echo "Wrote $info" >&2
  else
    echo "Info for $name came back malformed; skipped." >&2
  fi
  rm -f "$info.tmp"
fi
