# Spodrs · Product and interface specification v1.2

## 1. Purpose

Help a driver in Latvia decide when to wash their car, then find a suitable wash nearby. Latvian is the source language. English translations are in code/ios/Localizable.xcstrings.

## 2. Scope

iPhone portrait, iOS 17 and later. Native SwiftUI, MapKit, WidgetKit and local favourites. No account or payment flow. The browser prototype uses fixtures. The 35 screen IDs are stable across design and development.

## 3. Defaults

Use system appearance, metric units and Europe/Riga time. Start with all wash types and no additional distance limit. Offer 5 km, 10 km, 25 km and Visas. A radius applies from a permitted location or the selected city centre. Never request location before the user chooses the location action. Notifications start off. Offer 19:00 and an inclusive threshold of 75.

## 4. Navigation

First visit follows 01 → 26 → 27 → 02 → 03 → 28 → 04. Selecting a city opens 20. The review step stages changes until confirmation. Skip goes straight to Today. On later visits restore the settings and open Today. Tabs are Today, Map and Favourites. The Today toolbar opens city selection and Settings. A forecast day opens detail. A listing opens its profile, and the navigation button opens a system confirmation dialog.

## 5. The wash index — exact specification

The server computes it (Supabase cron every 60 min per active weather cell). The app only displays it. Reference code: `code/server/washIndex.ts`. Test cases: `code/tests/index-fixtures.json` + `run-fixtures.ts` (19 checks: 10 index cases, the reason rule, 8 recommendation rules — all pass against the reference code).

### 5.1 Input
Open-Meteo hourly forecast + 72 h past (`past_days=3`) for the cell centre: `temperature_2m, precipitation_probability, precipitation, snowfall, weather_code, wind_gusts_10m, cloud_cover`; pollen from the Open-Meteo Air Quality API (`alder_pollen, birch_pollen, grass_pollen`, take the max). Units: °C, mm, cm, m/s (`wind_speed_unit=ms`), timezone `Europe/Riga`. Backup source: MET Norway (no pollen; pollen penalty = 0 when missing).

### 5.2 Per start hour `h` (each hour 09:00–18:00 of the day)

| Factor | Rule | Penalty |
|---|---|---|
| rain24 | max precipitation_probability over hours h+1…h+24, × 0.45 | 0–45 |
| rain48 | max precipitation_probability over h+25…h+48, × 0.2 | 0–20 |
| snow | any hour h+1…h+48 with snowfall > 0 or weather_code ∈ {56,57,66,67,71,73,75,77,85,86} | 30 |
| salt | any hour h−72…h with temp between −5 and +3 °C **and** precipitation ≥ 0.1 mm | 15 |
| dayRain | any hour 09–18 of that calendar day with precipitation ≥ 0.1 mm | 15 |
| frost | temp at h < 0 °C → 10; < −10 °C → 20 | 0–20 |
| wind | max gust h+1…h+24 > 10 m/s | 10 |
| pollen | max pollen h+1…h+24 ≥ 100 grains/m³ | 10 |
| heat | temp at h > 25 °C and cloud_cover < 30 % | 5 |

Each penalty is rounded on its own, half up (4.05 → 4, 4.5 → 5), then `index_h = clamp(100 − Σ, 1, 100)`.

### 5.3 Per day
- **Day index** = the highest `index_h` of 09:00–18:00.
- **Best window** = the contiguous run of hours around the best hour where `index_h ≥ day index − 5`. End is exclusive ("12:00–16:00" means you can start at 12, 13, 14 or 15).
- **Reason line** (below the verdict) = up to two parts joined with " · " (function `reasonKeys`):
  1. "Šobrīd līst" if it is raining now; else on excellent days (or no penalties) "Divas dienas bez lietus"; else the factor with the biggest penalty (ties: table order).
  2. The biggest **non-precipitation** penalty (salt, frost, wind, pollen, heat) that is ≥ 10 and not already part 1.
  On the cold example, pair the single salt reason with the best-hour temperature. Keep the extra outdoor warning below the main action. On 04 the header already shows the temperature, so the single dry reason stands alone.

### 5.4 Tiers

| Range | Tier | LV | Fill |
| --- | --- | --- | --- |
| 80–100 | excellent | Lieliska diena mazgāšanai | #138469 |
| 60–79 | good | Laba diena mazgāšanai | #6D963C |
| 40–59 | mid | Tīrs būs īsu laiku | #D59129 |
| 1–39 | poor | Labāk pagaidīt | #D54E44 |

### 5.5 Eligibility and ranking

Use Advice for the selected day. Below 60 or in current rain restrict to indoor offers. Outdoor self-service and mobile work also require at least +2 °C at the best hour. Apply type and placement to the same eligible offer. A mixed venue can qualify while some of its offers are unsuitable. Turning off weather suitability reveals ineligible sites with grey, dashed pins. Still respect explicit filters.

At every tier, saltyRoads sets addUnderbody. Surface an underbody hint and place venues offering the service first, then use distance. The note under the Today action uses today.cold (cold and salty), today.cold.only (cold) or today.salt.hint (salty) on any day where washing is recommended. It is a hard requirement only when selected by the user or using the below-40 fallback. The fallback says to wait and offers an indoor underbody search for drivers who must wash. Today-only open status never limits a future day, including notification entry. Preserve the preference for return to Today.

## 6. Visual system

Use brand/tokens.json and code/ios/Theme.swift. Use the split droplet only for the app. A venue pin contains a wash-type pictogram, with a selection halo and a spoken type and suitability. Use the system typeface in iOS, Inter as a browser fallback. Set 24 pt margins, a 28 pt continuous panel radius, 56 pt day rows, 54 pt primary actions and at least 44 pt hit areas. Keep score and verdict on clear sky above the vehicle, with the wheel above the forecast panel. Overlap the panel by 17 pt using layout padding. Use clear, wet and winter scene assets according to conditions. Use the winter scene for snow, slush or ice. Use the cold but sunny clear scene for 25.

Treat the score, verdict, reason and weather as one accessible action. Keep city, settings and forecast days separate. Allow text enlargement and scrolling. Keep explicit text alongside colour. Reduce Motion removes transforms, staggering and shimmer. The root walkthrough demonstrates the reference pacing. Use 340 ms for onboarding, 285 ms for selection, 460 ms for the score, 580 ms for the forecast fills and 370 ms for the map preview.

## 7. Screen inventory

| ID | Surface | Expected behaviour |
| --- | --- | --- |
| 01 | Welcome | Skip or start without requesting permission. |
| 02 | Location | Explain use, offer manual city and handle denial. |
| 03 | Alerts | Preview tomorrow’s alert, select time and minimum score, allow opt-out. |
| 04 | Today | Clear day, score 86, open nearby washes. |
| 05 | Rain | Score 52, indoor washes and a salt hint. |
| 06 | Winter | Score 24, winter image and underbody fallback. |
| 07 | Detail | Switch days, plot hourly temperature and rain, explain the deductions. |
| 08 | Map | Type pins, weather eligibility and search. 08b shows all types. |
| 09 | Selection | Check individual offers and open the profile or directions. |
| 10 | List | Same filters as map. Rank for salt where applicable. |
| 11 | Filters | Show Visi veidi when no types are selected. 11b shows saved types. |
| 12 | Place | Save, choose directions, inspect hours and offers. 12b is the expanded scroll. |
| 13 | Directions | Offer installed navigation apps only. Cancel returns to the previous view. |
| 14 | Network | View the network’s sites and type pins. |
| 15 | Favourites | Show Der šodien, closed or the reason for unsuitability on every row. |
| 16 | Empty favourites | Offer the map. |
| 17 | Settings | Edit preferences and choose Sistēma, Gaišs or Tumšs. |
| 18 | Report | Select the issue, comment and optionally attach a photo. |
| 19 | Confirmation | Return to the map after success. |
| 20 | City | Search with or without Latvian diacritics. |
| 21 | Offline | Show cached time and disable the map. |
| 22 | Loading | Use a placeholder while fetching. |
| 23 | No results | Explain filters and allow clearing them. |
| 24 | Widgets | Light, dark and tinted designs with an alert preview. 24b shows tomorrow. |
| 25 | Cold | Score 68, Uz ceļiem sāls · +1 °C, with a separate cold warning. |
| 26 | Methods | Multiple choices or all wash types. |
| 27 | Distance | Set radius, today-only opening preference and underbody requirement. |
| 28 | Review | Edit before saving. Use Latvian plurals. 28b offers a way to broaden the search. |
| 29 | Preferences | Edit each category independently. |
| 30 | Reset | Clear filters and alerts, retain the city and saved places. |
| 31 | Guide | Describe the four tiers and weather constraints. |
| 32 | Search | Search active results and recover from no matches. |
| 33 | Location unavailable | Open manual city selection. |
| 34 | Forecast error | Retry or visit favourites. |
| 35 | Privacy | Explain local prototype storage. Replace demo copy before launch. |

### 7.1 Responsive layouts

The default design is 393 × 852 pt. Compact 375 × 667 and large 440 × 956 exports are supplied for key flows. Respect the system safe areas. Support Dynamic Type and VoiceOver, including each hourly point and the end-exclusive time interval.

### 7.2 Appearance

Follow the OS unless the user selects an override. The tinted widget is an iOS 18+ rendering example. Use a single tone and retain the numerical score, disposition and magnitude bar when colours are overridden.

### 7.3 Language

Use auto, iekštelpās, Jauna mazgātava and Atiestatīt. Use semantic catalog keys and locale-aware formatting. Keep venue names, city names, addresses, measurements and times as data. Use review.matches for the match count. The catalog defines Latvian zero, one and other categories and English one and other.

## 8. Data and API

- Schema: `code/server/schema.sql` (brand, location, weather_cell, report, favourite, push_subscription). Offers are a list of `{type, indoor}` because one site can have an indoor tunnel and outdoor bays.
- `GET rpc/nearby_locations(lat, lon, radius_km=25)` → locations with `distance_m`. All other filters run on the device.
- `GET weather_cell?cell_id=eq.<id>` → `IndexResponse` (`code/ios/Models.swift`). Cell = `floor(lat/0.1)_floor(lon/0.15)`.
- Decode every response with `JSONDecoder.spodrs` (snake_case → camelCase, ISO timestamps and plain dates). Photos are Storage paths (`photo_path`), not URLs.
- `POST report`, `POST push_subscription` (anon key, rate-limited by device_id: 10 reports / day).
- **Import pipeline (admin, before launch):** OSM Overpass `amenity=car_wash` in Latvia → brand sites → manual check in Supabase Studio. Merge duplicates within 50 m with name similarity ≥ 0.6. Google Places only to find missing places; do not store Google data unless the licence allows it.
- **Attribution (required):** "© OpenStreetMap līdzautori" and "Open-Meteo.com" in Settings (screen 17) and on the place profile when `source = osm`.

## 9. Reminders and widgets

At the chosen local time notify at most once per day if tomorrow’s score meets the chosen minimum. Use push.title and push.body. Example at 78 is “Rīt laba diena mazgāšanai (78)” and “Rīga · vislabāk 12–16”. Pass the score, city and local window endpoints separately. Opening the alert uses tomorrow's forecast and suppresses open-now filtering. Tapping the widget opens Today. Refresh widget data on new forecasts.

## 10. Engineering handoff

The server engine, schema, Models.swift and fixture suite are unchanged. The new interface supersedes all earlier visual guidance. See TASKS.md in the package root for the build order, done gates, integration checks and production copy requirements.
