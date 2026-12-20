# Spodrs v1.2 — developer handoff

Spodrs is an iPhone app for Latvia that answers two questions: **"Is it worth washing the car today?"** (a 1–100 wash index for today and the next two days) and **"Where?"** (car washes on a map, filtered by what suits the weather). Latvian is the source language, English is the second language.

This package is complete and approved for build. You have not seen the design discussions and you don't need them: every rule is in the files below.

## Start here
1. Open `docs/Preview.png`, then `design/prototype/Spodrs.html` in a desktop browser (works offline). The selector on the left opens all 35 screens. Choose 01 for the full first-run flow.
2. Read `docs/Spodrs-Spec-v1.2.md`. §5 is the index and eligibility logic, §7 lists every screen and how it should behave.
3. Run the engine tests: `node --experimental-strip-types code/tests/run-fixtures.ts` (Node 22.6+). Expect 19 lines starting with `ok`.
4. Build in the order of `TASKS.md`. Each phase has a gate. Close "Release checks" before submission.

## Folder map
```
README.md   TASKS.md   CHANGELOG.md
docs/
  Spodrs-Spec-v1.2.md/.pdf  the single specification (source of truth)
  Copy.md                 every UI string, LV + EN, generated from the catalog (for language review)
  Review-1.md             how each design-review item was resolved
  Preview.png, Onboarding.png, Spodrs-Motion.mp4   overview and motion reference
design/
  screens/                68 PNGs @3x. NN-Name = 393×852 pt; -375 = iPhone SE; -440 = Pro Max; -dark;
                          08b, 11b, 24b, 28b are alternate states; 12b is the long scroll
  prototype/              Spodrs.html (standalone) or index.html + app.js + style.css + icons.js + assets/
brand/
  tokens.json             colours, tier colours, sizes, type sizes (Theme.swift mirrors it)
  mark.svg, app-icon.svg, app-icon-1024.png
  icons/                  wash-type and service pictograms (24 pt, stroke) used in map pins and lists
code/
  ios/                    Theme.swift, Models.swift, SpodrsToday.swift, WashPreferences.swift,
                          PlatformControls.swift, Localizable.xcstrings (289 keys, LV + EN, plurals),
                          Assets.xcassets (AppIcon, car/rain/winter/intro scenes, w_* template icons)
  server/                 washIndex.ts (index + advice engine, executed by the tests), schema.sql
  tests/                  index-fixtures.json, run-fixtures.ts
```

## Things that are easy to get wrong
- **The server computes the index.** The app displays `IndexResponse` and applies `Advice` and `WashPreferences` on the device.
- **Eligibility is per offer, not per venue.** A venue with an indoor tunnel and outdoor bays is suitable on a rainy day through its tunnel. Type and placement filters apply to the same offer (spec §5.5).
- **Open now is for today only.** Opening the 19:00 alert or a future day must not hide venues that are closed right now (24b), and today's preference comes back on return to Today.
- **Salty roads change ranking at every tier:** underbody venues first, then distance. It is a hard filter only when the user asks for it or the score is below 40.
- **No hard-coded text.** Every visible string has a semantic key in `Localizable.xcstrings`; dynamic values (city, venue, times, distances, temperatures) are formatted at runtime with the device locale. Latvian time is 24-hour.
- **Prototype text must not ship:** `place.demo` and `privacy.preview` are placeholders (see Release checks).
- **Map pins carry a wash-type glyph**, never the Spodrs droplet. The droplet is only the app mark.

## Status of the code
- `code/server` and `code/tests`: executed; all 19 checks pass.
- `code/ios`: reviewed against the screens and the catalog, **never compiled** — no Swift toolchain was available. Expect small compiler fixes (TASKS 1.4). Two logic bugs found in review were fixed in this package (see CHANGELOG).
- No Xcode project, no compiled app and no Figma file are included. The HTML prototype is the visual reference; the PNGs are the acceptance reference.

## Open decisions (product owner: Mārtiņš)
- Final name and domain ("Spodrs" is the working name).
- Rights sign-off on generated imagery, especially the hatchback (TASKS, Release checks).
- Launch coverage: verified venues in all of Latvia, or Rīga first.
- Final privacy policy text and publication.
- Penalty weights and the pollen threshold: calibrate after 2–4 weeks of real forecasts.
