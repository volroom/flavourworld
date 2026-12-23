# Flavourworld

Globe showing where each spice/herb is used in traditional recipes, by country.
Rendered with MapLibre GL JS (globe projection), loaded from a CDN; no build step.

    python3 -m http.server   # then open http://localhost:8000

Hover a country for its dishes; click it to zoom in and list its dishes with that spice.

## Data

- `data/<spice>.tsv`: one row per dish, `iso3  dish  source`; the page groups them by country.
  Countries that aren't listed aren't coloured.
  Edit it by hand or in any spreadsheet.
- `data/<spice>-names.tsv`: `iso3  names`, what cooks in each country call it; research.sh
  searches in those languages. Written once like the About box: fix wrong names by hand
  (e.g. a related plant's name) before re-researching, or delete it to regenerate.
- `data/spices.json`: the spices in the dropdown.
- `data/<spice>.json`: the About box: `scientific`, `smell`, `taste`, `grown` (for a blend, how
  it's made) and `wikipedia` (page title, used for the picture). research.sh writes it once,
  then leaves it alone so hand edits stick; delete it to regenerate.
- `data/blends.tsv`: `blend  spice`, the core ingredients of each blend (only what nearly every
  recipe for it includes). A dish using a blend counts for each of those spices, once the blend
  itself has been researched. Give local variants their own name, e.g. `japanese-curry-powder`.
- `data/countries.geojson`: borders as the UK recognises them (`iso` = ADM0_A3).
  Rebuild with `./build-borders.sh [tolerance]` (needs GDAL 3.11+); the default gives roughly
  1:50m detail. Countries are simplified together so neighbours still share their borders exactly.
  It starts from Natural Earth's UK-view file and fixes its errors: Kosovo merged
  into Serbia, Abkhazia/South Ossetia not labelled Georgia, the Golan left as a hole.

## Refreshing

    ./research.sh tarragon    # research one spice or blend (new or existing) with Claude Code
    ./research.sh --more coriander  # keep what's there and add dishes, for spices used widely
    ./research.sh             # re-research every spice

The script drops rows with bad country codes, prints a diff of
country changes against the old file, and adds new spices to the dropdown.
Check the diff before you trust it.

It only searches; it doesn't open the pages. Check the links afterwards (no Claude usage):

    ./check.sh tarragon > check.tsv    # flags sources that are dead or never mention the spice
