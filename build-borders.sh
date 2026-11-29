#!/usr/bin/env bash
# Rebuild data/countries.geojson: Natural Earth borders as the UK recognises them, at roughly 1:50m detail.
#   ./build-borders.sh [tolerance=0.04]
# Needs GDAL >= 3.11 (for `gdal vector *-coverage`), jq, python3, curl.
# MapLibre simplifies per zoom level itself, so this only needs to keep the download size sensible.
set -euo pipefail
cd "$(dirname "$0")"
tol=${1:-0.04}
src=$(mktemp -d); trap 'rm -rf "$src"' EXIT
ne=https://raw.githubusercontent.com/nvkelso/natural-earth-vector/v5.1.2/10m_cultural
for f in ne_10m_admin_0_countries_gbr ne_10m_admin_0_countries; do
  for e in shp shx dbf prj; do curl -sfL -o "$src/$f.$e" "$ne/$f.$e"; done
done

# Assemble the UK view at full detail, fixing Natural Earth's UK file:
# - it merges Kosovo into Serbia, so cut Kosovo (standard file) out of the UK file's Serbia;
# - it drops the Golan from Israel without giving it to Syria: add Israel (standard) minus its UK-view neighbours to Syria.
# Outer edges always come from the UK file so they line up with the neighbours.
ogr2ogr -f GPKG "$src/src.gpkg" "$src/ne_10m_admin_0_countries_gbr.shp" -nln gbr -nlt MULTIPOLYGON \
  -sql "SELECT ADM0_A3 AS iso, NAME AS name FROM ne_10m_admin_0_countries_gbr"
ogr2ogr -append "$src/src.gpkg" "$src/ne_10m_admin_0_countries.shp" -nln def -nlt MULTIPOLYGON \
  -sql "SELECT ADM0_A3 AS iso, NAME AS name FROM ne_10m_admin_0_countries WHERE ADM0_A3 IN ('KOS','ISR')"
ogr2ogr -f GPKG "$src/world.gpkg" "$src/src.gpkg" -nln world -nlt MULTIPOLYGON -dialect sqlite -sql "
  SELECT iso, name, geom FROM gbr WHERE iso NOT IN ('SRB','SYR')
  UNION ALL SELECT 'SRB', 'Serbia', ST_Multi(ST_Difference(
    (SELECT geom FROM gbr WHERE iso = 'SRB'), (SELECT geom FROM def WHERE iso = 'KOS')))
  UNION ALL SELECT 'KOS', 'Kosovo', ST_Multi(ST_Intersection(
    (SELECT geom FROM gbr WHERE iso = 'SRB'), (SELECT geom FROM def WHERE iso = 'KOS')))
  UNION ALL SELECT 'SYR', 'Syria', ST_Multi(ST_Union((SELECT geom FROM gbr WHERE iso = 'SYR'), ST_Difference(
    (SELECT geom FROM def WHERE iso = 'ISR'),
    (SELECT ST_Union(geom) FROM gbr WHERE iso IN ('ISR','PSX','SYR','LBN','JOR')))))"

# Clean (close slivers where the two source files' linework doesn't quite agree), then simplify as a
# coverage: each shared border is simplified once, so neighbours still meet exactly.
gdal vector clean-coverage -q -i "$src/world.gpkg" -o "$src/clean.gpkg" --maximum-gap-width 0.05
gdal vector simplify-coverage -q -i "$src/clean.gpkg" -o "$src/out.geojson" --tolerance "$tol"
# Report any gaps/overlaps left between neighbours. A few are expected and harmless: rivers, bays and estuaries
# where a border meets the sea get flagged as narrow gaps (e.g. St Lawrence, Bay of Kotor); which ones depends
# on the tolerance. Anything inland is worth a look.
gdal vector check-coverage -q -i "$src/out.geojson" -o "$src/errors.geojson" --maximum-gap-width 0.01
jq -r '.features[].geometry.coordinates | flatten | "warning: coverage gap/overlap near \(.[0]), \(.[1])"' "$src/errors.geojson" >&2

python3 -I - "$src/out.geojson" data/countries.geojson <<'EOF'
import json, sys
src, dst = sys.argv[1], sys.argv[2]
out = []
for ft in json.load(open(src))['features']:
    p = ft['properties']
    if p['iso'] in ('B35', 'B37'):  # Abkhazia, South Ossetia: drawn separately but marked Georgian
        p = {'iso': 'GEO', 'name': 'Georgia'}
    # Round to ~10 m (shared points stay identical, file shrinks) and drop points that become repeats.
    polys = [[[c for i, c in enumerate(r) if i == 0 or c != r[i - 1]]
              for r in ([[round(x, 4), round(y, 4)] for x, y in r] for r in q)]
             for q in ft['geometry']['coordinates']]
    out.append({'type': 'Feature', 'properties': p, 'geometry': {'type': 'MultiPolygon', 'coordinates': polys}})
json.dump({'type': 'FeatureCollection', 'features': out}, open(dst, 'w'), separators=(',', ':'))
v = sum(len(r) for f in out for q in f['geometry']['coordinates'] for r in q)
print(f'{len(out)} features, {v} vertices -> {dst}', file=sys.stderr)
EOF
