# OSM car-wash import (Latvia)

Builds the bundled dataset `app/Spodrs/Resources/locations.json` from OpenStreetMap
(`amenity=car_wash` nodes, ways and relations inside Latvia). Plain Node 18+ (uses global `fetch`), no npm deps.

## Run

```sh
# from the project root
node tools/osm/import.mjs            # query Overpass, cache raw response, write locations.json
node tools/osm/import.mjs --cached   # offline: re-map tools/osm/raw-overpass.json only
```

- Endpoints: `https://overpass-api.de/api/interpreter`, falling back to `https://overpass.kumi.systems/api/interpreter`;
  up to 3 rounds with 15 s / 30 s back-off (the main server often answers 502 when busy).
- User-Agent `spodrs-import/1.0` — no personal data is sent.
- Query: `area["ISO3166-1"="LV"][admin_level=2]; nwr["amenity"="car_wash"](area); out center tags;`
- The raw response is written to `tools/osm/raw-overpass.json`; tweak the mapping and iterate with `--cached`.
- The script prints a summary (totals, top 15 cities, parsed hours, guessed offers, unparseable hours samples).

## Output

A JSON array, one object per line, sorted by city then name (Latvian collation). Keys are camelCase and match
`WashLocation` in `code/ios/Models.swift` (also decodes with `JSONDecoder.spodrs`, since `convertFromSnakeCase`
leaves camelCase keys alone). Extra keys are ignored by Swift but useful for the admin review / Supabase import:

| key | meaning |
|---|---|
| `sourceRef` | `node/123`, `way/456`, `relation/789` (→ `location.source_ref`) |
| `cellId` | weather cell `floor(lat/0.1)_floor(lon/0.15)` (→ `location.cell_id`) |
| `guessed` | `true` = no tag/name told us the wash type; `offers` is the placeholder `[{portal, indoor}]` |
| `offersFromBrand` | offers inferred only from a known fuel-station brand (Circle K, Neste, Virši, Viada, …) |
| `hoursUnknown` | `opening_hours` missing or unparseable; `hours` is 7 empty days, `alwaysOpen: false` |
| `mergedRefs` | OSM refs of duplicates merged into this entry |

`id` is a UUID v5 (SHA-1, URL namespace) of `https://www.openstreetmap.org/<type>/<id>`, so it is stable across runs
as long as the OSM object keeps its id. `brandId`, `photoPath`, `verifiedAt`, `distanceM` are `null`; `verified` is `false`; `source` is `"osm"`.

## Mapping rules

**Name** — `name` (or `name:lv`), else `<brand> mazgātava`, else `Automazgātava`. **brandName** — `brand`, else `operator`.

**Address / city** — `addr:street` (or `addr:place`) + `addr:housenumber`. City = `addr:city`, else the nearest of
~55 built-in Latvian towns. No street → address = city.

**Offers** (`WashType` raw values; several can apply):

| signal | offer |
|---|---|
| `car_wash=tunnel`, name contains `tunel`/`tunnel` | `tunnel`, indoor |
| `touchless=yes`, `brushless=yes`, name contains `bezkontakt`/`touchless` | `touchless`, indoor |
| `automated=yes`, name contains `automat`/`portal` | `portal`, indoor |
| `self_service=yes`, name contains `pašapkalpoš` | `self_service`, indoor only if `covered=yes`/`indoor=yes` |
| `self_service=no` and not automated, name contains `roku mazg` | `hand`, indoor |
| name/brand contains `detail` | `detailing`, indoor |
| name like `mobil… mazg…` | `mobile`, outdoor |
| nothing above, known fuel brand | `portal`, indoor (`offersFromBrand: true`) |
| nothing at all | `portal`, indoor (`guessed: true`) |

**Hours** — `24/7` / `Mo-Su 00:00-24:00` → `alwaysOpen: true`. Parses `Mo-Fr 08:00-20:00; Sa 09:00-18:00`,
day lists (`Mo,We,Fr`), wrapping ranges (`Fr-Mo`), split intervals (`08:00-12:00,13:00-18:00`), rules without
days (= every day), `off`/`closed`, comma-separated rules (`…20:00, Sa …`). Later rules override earlier ones;
days not mentioned are closed. `PH` rules are ignored. Anything else (sunrise, week numbers, months…) → `hoursUnknown`.

**Payments** — `payment:cards|credit_cards|debit_cards|visa|mastercard|maestro|contactless=yes` → `card`;
`payment:cash` → `cash`; `payment:coins` → `coins`; `payment:mobilly` → `mobilly`.

**Services** — `vacuum`/`vacuum_cleaner`/`car_wash:vacuum` → `vacuum`; `car_wash:underbody`/`underbody` → `underbody`;
`wax`/`car_wash:wax` → `wax`; `car_wash:interior`/`interior` → `interior`.

**Other** — `maxheight` (metres, or feet'inches") → `maxHeightM`; `phone`/`contact:phone` (first value);
`website`/`contact:website`/`url` with `https://` added when missing.

**Filtering / merging** — drop anything outside 55.6–58.1 N, 20.9–28.3 E. Two entries within 50 m whose normalised
names (lower-case, no diacritics) have bigram Dice similarity ≥ 0.6 are merged: the one with more OSM tags survives,
offers/payments/services are unioned (a guessed placeholder is replaced by real offers), and missing hours/phone/
website/address are filled from the other.

## Licence / attribution

Data © OpenStreetMap contributors, available under the Open Database License (ODbL 1.0) —
https://www.openstreetmap.org/copyright. The app must show "© OpenStreetMap līdzautori" in Settings and on place
profiles with `source = osm` (spec §8). `locations.json` is a derived database and stays under ODbL.
