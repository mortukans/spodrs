# Changelog

## v1.2 developer handoff — 20 Dec 2026
Packaged from the designer's v1.2 (`Spodrs-v1_2-Review-1.zip`) after review 1.

### Review 1 — all 22 items verified as resolved
I checked each item against the screens, the catalog and the Swift sources. Details per item are in `docs/Review-1.md`.
- R-01: the sports car is replaced by an unbadged hatchback and the venue photos by neutral photos. *A rights review is still open (Release checks).*
- R-02: a single catalog with 288 keys from the designer (289 after the addition below), LV + EN, semantic keys and plural rules. No Latvian literals in the Swift files, and every key used in Swift exists in the catalog.
- R-03: one specification (v1.2). `Theme.swift` matches `tokens.json` value for value, and the old components were removed.
- R-04: one push format, "Rīt laba diena mazgāšanai (78)" / "Rīga · vislabāk 12–16", on 03, 24 and in the catalog.
- R-05 to R-22: 24-hour time, native photo picker, wash-type pins, 5/10/25 km radius, checkmark filters, the salt hint at any tier, larger assets, the winter scene, the 25 reason line, plurals, standard terms, a system directions dialog, the Sistēma/Gaišs/Tumšs setting, statuses on favourites, tinted widgets, and open-now only today. All confirmed in the screens.

### Fixed while packaging
1. `SpodrsToday.swift`: the winter scene showed the rain photo (`Image(scene != .clear ? "rain" : "car")`). It now uses `Image(scene.rawValue)`, which gives "car", "rain" or "winter".
2. `SpodrsToday.swift`: the cold warning only appeared when the roads were also salty. `hintKey` now covers cold + salt, cold only, and salt only. Added the key `today.cold.only` ("Āra boksiem par aukstu" / "Too cold for outdoor bays") to the catalog and `Copy.md`.
3. `Assets.xcassets`: added the `AppIcon` set (1024 px, single size) and the 9 pictograms as vector template images. The photo sets were changed from a lone @3x slot to single-scale.
4. The folder layout matches the paths cited in the spec (`code/ios`, `code/server`, `code/tests`, `brand/tokens.json`). The spec text now points to `brand/tokens.json` and describes the Today note rule.

### Unchanged
`washIndex.ts`, `schema.sql`, `Models.swift` and the fixture suite (19/19 pass).
