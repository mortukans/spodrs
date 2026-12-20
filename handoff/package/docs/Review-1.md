# Review 1 · changes in v1.2

| ID | Change | Where to verify |
| --- | --- | --- |
| R-01 | Replaced the sports car with an unbadged family hatchback and neutral service photography. Regenerated the walkthrough and screen exports. | 01, 04–06, 21, 25, assets |
| R-02 | Consolidated Latvian and English interface copy and plural rules under semantic keys. Dynamic names, dates, distances, weather and venue data are runtime values. | Reference/code/ios/Localizable.xcstrings, Copy.md, Swift sources |
| R-03 | Replaced the previous specification and token implementation. Excluded outdated components, visual references and duplicate tokens. | Specification v1.2 and Theme.swift |
| R-04 | Both previews use the same title and city plus time window. The fixture uses tomorrow’s score of 78. | 03, 24, push.title and push.body |
| R-05 | A 24-hour display mirrors the selected time. The native starter uses a locale-aware DatePicker. | 03 and PlatformControls.swift |
| R-06 | Added the Latvian photo action and attachment state. Included a native PhotosPicker. | 18 |
| R-07 | Wash-type glyphs replace branded venue pins. Unsuitable sites have grey dashed pins when eligibility filtering is off. | 02, 08, 08b, 09, 14 |
| R-08 | Radius choices are now 5, 10, 25 km or unrestricted. | 27, 11 and map chips |
| R-09 | Checkmarks reflect onboarding choices. Visi veidi is explicit. | 11, 11b, 26 |
| R-10 | Salt prioritises underbody services at any tier. The rain example has a separate hint. | 05, 10, specification `5.5 |
| R-11 | Delivered resampled 3× JPEG sets. Source detail remains limited to the originals. | iOS/Assets.xcassets |
| R-12 | Added a dedicated slush and snow scene, and clear, wet and winter scene selection. | 06, SpodrsToday.swift |
| R-13 | Kept the salt and temperature reason, with the outdoor warning below the action. | 25 |
| R-14 | Added locale-aware match counts and plural variants. | 28, 28b, review.matches |
| R-15 | Standardised auto, iekštelpās, Jauna mazgātava and Atiestatīt. | Copy.md and specification `7.3 |
| R-16 | The web mock shows a dialog. The SwiftUI example uses confirmationDialog and checks app availability. | 13 and PlatformControls.swift |
| R-17 | Added System, Light and Dark with System as the default. | 17 |
| R-18 | Kept the prototype disclosure accurate and documented release replacements. | 12b, 35, TASKS.md |
| R-19 | Replaced offset with negative padding. Combined the hero’s score, verdict, reason and weather in one accessible action. | SpodrsToday.swift |
| R-20 | Suitable, unsuitable and closed favourites each have a status. | 15 |
| R-21 | Added light, dark and tinted widget examples with magnitude bars. | 24 |
| R-22 | Open-now applies only to today. The notification and future-day map use the selected day. | 07, 24, 24b, WashPreferences.swift |

Browser behaviour has been exercised in Chrome. Device behaviour, visual rights clearance and production privacy wording remain release checks.
