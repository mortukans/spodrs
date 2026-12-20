# TASKS — build Spodrs v1.2 (MVP)

Screen numbers are the IDs in `design/screens` and `docs/Spodrs-Spec-v1.2.md` §7. Work in phase order. A phase is done only when its gate passes. Section "Release checks" at the end must be closed before App Store submission.

## Phase 0 — Backend and data
- [ ] 0.1 Supabase project with PostGIS. Review and apply `code/server/schema.sql` (it has not been run against a live database).
- [ ] 0.2 Port `code/server/washIndex.ts` to an Edge Function `compute-index`: Open-Meteo forecast with `past_days=3` + air-quality pollen (spec §5.1) for every cell that has a location or a push subscription; write `weather_cell`.
- [ ] 0.3 Run `compute-index` every 60 min (pg_cron). Fallback to MET Norway on failure (pollen = 0).
- [ ] 0.4 Import OSM `amenity=car_wash` for Latvia → `location` (`source=osm`, `verified=false`), map tags to offers, compute `cell_id`. Merge duplicates within 50 m and name similarity ≥ 0.6 (spec §8).
- [ ] 0.5 Edge Function `send-push`: at each subscriber's chosen local time, if tomorrow's score ≥ their threshold and `last_sent_on` ≠ today → APNs with `push.title` / `push.body` (spec §9), then set `last_sent_on`.
- **Gate:** `node --experimental-strip-types code/tests/run-fixtures.ts` prints 19 × ok against your ported engine. `weather_cell.updated_at` refreshes hourly. Locations exist for Rīga and at least two other towns.

## Phase 1 — Project and design system
- [ ] 1.1 New Xcode project, iOS 17+, SwiftUI, Latvian as the development language. Add everything in `code/ios` (5 Swift files, `Localizable.xcstrings`, `Assets.xcassets` with AppIcon, scenes and wash-type icons).
- [ ] 1.2 Apply `AppearancePreference` at the root. Tokens come only from `Theme.swift` (mirrors `brand/tokens.json`).
- [ ] 1.3 Tab bar: Šodien · Karte · Izlase (system `TabView`).
- [ ] 1.4 Fix whatever the compiler reports. The Swift files were reviewed but never compiled.
- **Gate:** clean build; app launches in Latvian and English; Light, Dark and System appearance all work.

## Phase 2 — Onboarding (01, 26, 27, 02, 03, 28, 28b, 20, 33)
- [ ] 2.1 Order 01 → 26 → 27 → 02 → 03 → 28 → Today (spec §4). Skip goes straight to Today. Changes stay in `WashSetup.draft` until 28 confirms.
- [ ] 2.2 Location is requested only after "Izmantot manu atrašanās vietu". Denied or manual → 20 / 33.
- [ ] 2.3 03 uses `AlertTimeField` (24-hour in Latvian), threshold slider 60–100, default 19:00 and 75, notifications off until enabled.
- [ ] 2.4 28 / 28b use `WashCopy.matches` (plural forms).
- **Gate:** fresh install completes with location allowed and with location denied; 28b appears for a setup with no matches; re-opening the app restores choices and opens Today.

## Phase 3 — Today and day detail (04, 05, 06, 25, 07, 21, 22, 31, 34)
- [ ] 3.1 Use `SpodrsToday`. Scene: `.winter` for snow, slush or ice; `.wet` for rain; `.clear` otherwise (25 is clear).
- [ ] 3.2 Reason line from `reasonKeys` (spec §5.3). The note under the action is chosen in `SpodrsToday.hintKey`.
- [ ] 3.3 Day detail 07: day switch, hourly temperature and rain, deductions that add up to the score, best window end-exclusive.
- [ ] 3.4 Loading 22, offline 21 (cached time, map disabled), forecast error 34, index guide 31.
- **Gate:** with the fixtures, 04/05/06/25 match the PNGs on iPhone 16, SE (`-375`) and 16 Pro Max (`-440`); VoiceOver reads the hero as one element; Reduce Motion shows final values.

## Phase 4 — Map, list, filters, search (08, 08b, 09, 10, 11, 11b, 23, 32, 24b)
- [ ] 4.1 MapKit annotations with wash-type glyph (template icons `w_*`), selection halo; unsuitable sites grey and dashed when "Der šodien" is off (08b).
- [ ] 4.2 Filtering with `WashPreferences.matches(…, isToday:)`. Open-now applies only to today; a push or future-day map ignores it and restores it on return to Today (24b).
- [ ] 4.3 Ranking: when `advice.addUnderbody`, venues with underbody service first, then distance (spec §5.5).
- [ ] 4.4 Filters 11 / 11b: "Visi veidi" when nothing is selected, saved types pre-checked, live result count. Radius 5 / 10 / 25 km / Visas.
- [ ] 4.5 Search 32 and no-results 23.
- **Gate:** at score < 60 or while raining no outdoor-only venue is suitable; below +2 °C outdoor self-service and mobile wash are never suitable; map and list show the same set and count.

## Phase 5 — Place, directions, network, report (12, 12b, 13, 14, 18, 19)
- [ ] 5.1 Profile with per-offer suitability, hours (today bold), payments, source and check date; OSM attribution when `source = osm`.
- [ ] 5.2 `DirectionsButton`: add `maps`, `comgooglemaps`, `waze` to `LSApplicationQueriesSchemes`; show only installed apps; copy-address fallback if none.
- [ ] 5.3 Report with `ReportPhotoField`, success 19.
- **Gate:** every navigation path in the spec §4 reaches its target; a report lands in the `report` table.

## Phase 6 — Favourites, settings, alerts, widgets (15, 16, 17, 29, 30, 35, 24)
- [ ] 6.1 Favourites stored locally; every row shows Der šodien, closed, or the reason it is unsuitable.
- [ ] 6.2 Settings 17 and preferences 29; reset 30 keeps city and favourites.
- [ ] 6.3 Register APNs, upsert `push_subscription` (cell, threshold, time, language). Alert opens tomorrow's map.
- [ ] 6.4 WidgetKit small + medium in light, dark and tinted (iOS 18+); tap opens Today.
- **Gate:** a test push arrives with the exact catalog text; at most one per local day across a date rollover; widgets render in all three appearances.

## Release checks (from the designer, unchanged in substance)
- [ ] Replace the sample photo, review date and fixture data on 12 / 12b with approved venue data. Remove `place.demo` only after that. Omit a date you can't verify.
- [ ] Replace `privacy.preview` on 35. Complete the production data-flow review (location, weather cells, anonymous install ID, reports and photos, notification tokens, local choices, retention, providers, deletion, contact), publish the policy in LV and EN. Proposed summary, to verify against the built app:
  - LV — Atrašanās vietu izmantojam vietējai prognozei un tuvāko mazgātavu meklēšanai. Vari izvēlēties pilsētu manuāli. Izlase un izvēles glabājas ierīcē. Ja ieslēdz paziņojumus vai nosūti ziņojumu, apstrādājam tā piegādei nepieciešamos datus. Plašāk lasi privātuma politikā.
  - EN — We use your location for the local forecast and nearby car washes. You can select a city manually. Favourites and preferences are stored on your device. If you enable notifications or send a report, we process the data needed to deliver it. See the privacy policy for details.
- [ ] Rights review for brand, fonts and all generated imagery. The v1.2 hatchback has no badges, but its side profile is close to a common European compact model; the owner decides whether to regenerate it as more generic.
- [ ] Check the upscaled photos (`car`, `rain`, `winter` 1500 px; `intro` 1320 × 2868) at full size on a Pro Max.
- [ ] Verify OpenStreetMap and Open-Meteo attribution against the deployed services.
- [ ] The release build contains no prototype or demo text (search the catalog for `demo`, `preview`, `prototip`).
