# Spodrs

iPhone app for Latvia: "Is it worth washing the car today?" (1–100 wash index for today and the next two
days) and "Where?" (car washes on a map, filtered by what suits the weather). Latvian first, English second.

- `handoff/package/` — designer developer handoff v1.2 (source of truth: `docs/Spodrs-Spec-v1.2.md`, `TASKS.md`, screens).
- `app/` — native SwiftUI app (iOS 17+), XcodeGen `project.yml`, generated on the CI runner.
- `tools/xlsx/import.py` — owner-checked list (Spodrs-Latvia-Checked.xlsx, 20 Dec 2026) → `app/Spodrs/Resources/locations.json` (403 car washes). `tools/osm/` is the earlier raw OSM import, kept for refreshes.

## On-phone phase (owner decision 2026-12-20)
No server yet. The phone fetches Open-Meteo (forecast with `past_days=3` + pollen) and scores it with
`Core/WashIndex.swift`, a line-for-line port of `handoff/package/code/server/washIndex.ts` (same 19 fixture checks
in `SpodrsTests`). Car washes come bundled from OSM. The 19:00 "tomorrow" alert is a local notification scheduled
when the forecast refreshes (app open or background refresh). Reports stay in an on-device outbox.
Supabase (schema in the handoff) replaces these seams later: `ForecastService`, `PlaceStore`, `ReportOutbox`, `AlertScheduler`.

## Build
Manual GitHub Action `iOS → TestFlight` (macOS runner, XcodeGen, fastlane, ASC API key). Input `upload=false`
runs tests + screenshots only.
