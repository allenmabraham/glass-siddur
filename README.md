# Siddur

A native iOS 26 & iOS 27 siddur with Liquid Glass UI. Hebrew on the right, English on the left, every paragraph paired with its translation. Text comes from [Sefaria](https://www.sefaria.org).

## Features

- **Four nusachim**: Ashkenaz, Sefard, Ari (Chabad, Hebrew only, weekday), Edot HaMizrach.
- **Synced translation**: each paragraph is one row, Hebrew right / English left, aligned at the top. Tap a paragraph to highlight it with its translation. In Hebrew-only mode a tap reveals the English beneath that paragraph (and vice versa). When type gets large on a phone the pair stacks automatically (Hebrew above English); this is the "Auto" layout, and side-by-side or stacked can be forced.
- **Hebrew by default, as on paper**: a single screen (any iPhone, or iPhone Duo closed) shows the Hebrew alone. Open an iPhone Duo and the translation appears beside it, the two pages having room for both. Each surface keeps its own choice, and Settings can switch the separate open-display choice off.
- **Language switch on the front screen**: עברית · Both · English, editing the choice for the screen in view. Also in the reader's bottom bar (or vertical bar on Duo).
- **Typography**: pinch to zoom or use the slider; Hebrew faces Ezra SIL (default, a printed-Tanakh face that places every nikud and ta'amim mark), Noto Serif, Cardo, Frank Ruhl, David, SF Hebrew, Arial Hebrew, Times, chosen in Settings → Reading → Hebrew typeface or the reader's text sheet. Frank Ruhl and David have no cantillation glyphs and are grouped apart; English faces New York (default), San Francisco, Charter, Georgia, Palatino, Iowan, Baskerville, Hoefler, Avenir, Times. Line spacing, side-by-side or stacked bilingual layout, vowels and cantillation toggles, light/sepia/dark.
- **Traditional page**: bold opening words, small gray rubrics for instructions, Hebrew headings between hairlines with spaced small-cap English beneath, as in a printed Orthodox siddur.
- **Today**: Hebrew date, Shabbat / Rosh Chodesh awareness, and the service for the current time (optional location for real sunrise and sunset).
- **Fully offline from install**: every prayer of every nusach (844 prayers, about 10 MB of JSON) ships inside the app. No download, no connection needed, ever. Sefaria is only contacted if a ref is somehow missing from the bundle.
- Bookmarks, continue reading, search by English or Hebrew title.
- **Shnayim Mikra and Chumash**: the whole Torah offline, with this week's parsha, aliyah progress and four reading structures. See [Chumash](#chumash).

## Chumash

| Today | Verse by verse | Chumash study |
|---|---|---|
| <img src="docs/screenshots/chumash/iphone-today.jpg" width="250" alt="This week's parsha on Today"> | <img src="docs/screenshots/chumash/iphone-verse-bilingual.jpg" width="250" alt="Each pasuk twice, then Onkelos, with English and Rashi"> | <img src="docs/screenshots/chumash/iphone-study-rashi.jpg" width="250" alt="Mikra once with inline Rashi"> |

| iPhone Duo open | iPad landscape |
|---|---|
| <img src="docs/screenshots/chumash/duo-open-bilingual.jpg" width="420" alt="English and Rashi on the left page, Hebrew on the right"> | <img src="docs/screenshots/chumash/ipad-landscape-bilingual.jpg" width="420" alt="Aliyot sidebar with two text columns"> |

More: [Duo cover](docs/screenshots/chumash/duo-cover-verse.jpg) · [Duo tabletop](docs/screenshots/chumash/duo-tabletop-study.jpg) · [Rashi script](docs/screenshots/chumash/iphone-rashi-script.jpg) · [Hebrew typefaces](docs/screenshots/chumash/iphone-hebrew-typefaces.jpg) · [English parsha names](docs/screenshots/chumash/iphone-english-names.jpg).

- **All 54 parshiyot, offline**: Mikra with nikud and ta'amim, Targum Onkelos, Rashi (Hebrew and English) and an English translation, divided into seven aliyot plus maftir. The bundle is 2.2 MB (five DEFLATE-compressed books plus an 11 KB index); a book is inflated only when opened and at most two stay in memory.
- **Reading structures**, switchable from the reader toolbar:
  - *Verse by verse* (default): each pasuk twice in Mikra, then once in Onkelos.
  - *Aliyah by aliyah*: the aliyah twice, then its Onkelos.
  - *Whole parsha*: the parsha twice, then all of Onkelos.
  - *Chumash study*: Mikra once, with Onkelos, English and Rashi as you choose.
- **Rashi** stays hidden, appears as a chip under each pasuk, or runs inline. Hebrew follows the app's font, nikud and cantillation settings, or Rashi script (Settings → Torah reading) with the dibur hamatchil in bold square letters, as printed; English follows the English font and language switch.
- **Parsha names in Hebrew** (פרשת ויחי, ויקהל־פקודי, בראשית פרק לב) in titles, cards and lists. Settings → Torah reading → Parsha names switches them to English transliterations (Vayechi).
- **This week's parsha** comes from the Hebrew calendar (`ParshaCalendar`). It handles leap years, joined parshiyot and festival Shabbatot, uses the Diaspora schedule by default and switches to Israel in Settings → Torah reading. After Shabbat ends at sunset, it moves on to the next week. The schedule is checked against Hebcal for every Shabbat of 5750–5870 in both locations.
- **Navigation and progress**: Today shows the weekly card. The Chumash tab browses by sefer, parsha or perek. Each aliyah has a dot to jump to it and a mark to check it off. Progress is saved locally for each week's cycle. When an aliyah is finished, the reader offers to mark it read and go to the next.
- **Layouts**: a single column on iPhone and the Duo cover, with toolbar controls in the cover's vertical glass bar. Opening the Duo gives facing pages: translation and English Rashi on the left, Hebrew on the right, or aliyot and controls opposite Hebrew-only text. On a tabletop Duo the text is on the upright half and aliyot on the flat half. iPad adds an aliyot sidebar and, when wide enough, two text columns.

## iPhone Duo

Captured on Apple's iPhone Duo simulator, iOS 27.2 (`24B91016s`). The cover and inner displays are separate simulator screens. These previews are scaled down from 1398×2034 and 2853×2007 pixels.

| Cover | Inner display |
|---|---|
| <img src="docs/screenshots/ios272-iphone-duo/cover_today.jpg" width="280" alt="Today on the cover"> | <img src="docs/screenshots/ios272-iphone-duo/inner_today.jpg" width="580" alt="Today with a separate service index"> |
| <img src="docs/screenshots/ios272-iphone-duo/cover_translation.jpg" width="280" alt="Tap for an inline translation"> | <img src="docs/screenshots/ios272-iphone-duo/inner_reader.jpg" width="580" alt="The same paragraph highlighted on facing pages"> |

More inner-display examples: [Hebrew with contents](docs/screenshots/ios272-iphone-duo/inner_contents.jpg) · [Dark mode](docs/screenshots/ios272-iphone-duo/inner_dark.jpg).

- **Cover display (closed)**: iOS 27.1 puts the status cluster, the tab bar and the toolbar items in a vertical glass bar on the trailing edge; the app takes the full width beside it. Text-only toolbar buttons (Done, Reset) stay in the horizontal bar, and the reader keeps its own controls (language, jump to, bookmark, text size) in the vertical bar rather than the tab bar.
- **Open like a book (fold vertical)**: the reader becomes a two-page spread. English sits on the left, Hebrew on the right. Each paragraph and its translation scroll together; tap to highlight both sides. In a single language, the facing page shows the section's contents, the language switch and the text-size slider. Today keeps the current service, language and nusach on one side and a separately scrolling index of daily and Shabbat services on the other.
- **Half open on a table (fold horizontal)**: the text sits on the upright half and the contents and controls on the flat half.
- **Language per surface**: closed, or on any single-screen iPhone, the default is Hebrew alone; opened, the default adds the English. Both are separate settings, and a toggle in Settings ("Choose separately when opened", shown only on a foldable) collapses them into one.
- Other iPhones and iPads keep a single reading surface.

`Siddur/Views/Components/Fold.swift` uses `GeometryProxy.reservedRegions(kind: .division, options: .includeInactive, layoutDirectionBehavior: .fixed)` to locate the spine even when the phone is flat. A flat, horizontal division allows two columns if the window has room. Layout follows the view's geometry, not hinge angles. `onHingeChange` selects the display's language preference. `toolbarVerticalCompressionBehavior` and `axisBehavior` let the system place the controls. These APIs are gated on the iOS 27.1 SDK and runtime.

### Run on iPhone Duo

In Xcode 27.2 → Settings → Components, install the **iPhone Duo** runtime. The ordinary iOS 27.2 runtime (`24B8117`) excludes Duo. Check `xcrun simctl list runtimes` for the identifier ending in `iOS-27-2-iPhone19-4`. For this Xcode release, the Duo build is `24B91016s` (`xcodebuild -downloadPlatform iOS -buildVersion 24B91016s -architectureVariant arm64`). Use the UDID of an existing Duo or create one:

```sh
DUO=$(xcrun simctl create "Siddur Duo" com.apple.CoreSimulator.SimDeviceType.iPhone-Duo \
  com.apple.CoreSimulator.SimRuntime.iOS-27-2-iPhone19-4)
xcrun simctl bootstatus "$DUO" -b
xcodebuild -project Siddur.xcodeproj -scheme Siddur -configuration Debug \
  -destination "platform=iOS Simulator,id=$DUO" -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
xcrun simctl install "$DUO" build/Build/Products/Debug-iphonesimulator/Siddur.app
xcrun simctl launch "$DUO" com.rowshr.siddur
xcrun simctl io "$DUO" enumerate
```

Use Device Hub's Closed, Partially Open and Open controls. Start on the cover, open a service, select a paragraph and unfold. Check that the same prayer is visible on both pages, switch to Hebrew and jump to another prayer from Contents, then close and reopen. Rotate the partially open device to check tabletop mode. Use `xcrun simctl io "$DUO" screenshot --display=<powered-screen-id> shot.png` for each pose.

## Screenshots

Earlier single-screen examples, captured on the iPhone 17 Pro simulator, iOS 26.5 (`docs/screenshots`). See [iPhone Duo](#iphone-duo) for the updated Today and Reader screens.

| Today | Reader (paired) | Tap to reveal |
|---|---|---|
| ![](docs/screenshots/01-home-light.png) | ![](docs/screenshots/06b-reader-bilingual-tap.png) | ![](docs/screenshots/07b-reader-hebrew-tap-reveal.png) |

## Building

Requires Xcode 26 or 27 (iOS 26 SDK or later) for Liquid Glass APIs; iOS 27 enhancements (reader toolbar minimization, reduced-resource backdrop pausing, iOS 27 Search bar placement) and iPhone Duo layouts compile out cleanly on older SDKs. Deployment target is iOS 26.0, so one build runs on iOS 26 and iOS 27.2.

```sh
brew install xcodegen      # only if you edit project.yml
xcodegen generate          # regenerates Siddur.xcodeproj
open Siddur.xcodeproj
```

Select the Siddur scheme, pick an iPhone running iOS 26 or 27, and run. Set your team under Signing & Capabilities for a device build.

## Building and testing from the command line

```sh
export DEVELOPER_DIR=/Applications/Xcode-27.2.app/Contents/Developer
xcodebuild -project Siddur.xcodeproj -scheme Siddur -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -derivedDataPath build CODE_SIGNING_ALLOWED=NO test
xcrun simctl boot "iPhone 18 Pro"; xcrun simctl install booted build/Build/Products/Debug-iphonesimulator/Siddur.app
xcrun simctl launch booted com.rowshr.siddur
```

### Screenshot walkthrough

`Siddur/Debug/SnapshotDriver.swift` (Debug builds only) walks every screen when the app is launched with `SIDDUR_SNAPSHOT_DIR` set. On iOS it writes `<name>.ready` markers into that directory and waits for `<name>.done`, so a shell loop can take the screenshots:

```sh
setopt nullglob 2>/dev/null || shopt -s nullglob
DIR="$(xcrun simctl get_app_container booted com.rowshr.siddur data)/tmp/snap"; mkdir -p "$DIR"
SIMCTL_CHILD_SIDDUR_SNAPSHOT_DIR="$DIR" xcrun simctl launch --terminate-running-process booted com.rowshr.siddur
while [ ! -e "$DIR/ALL-DONE" ]; do
  for r in "$DIR"/*.ready; do n=$(basename "$r" .ready); [ -e "$DIR/$n.done" ] && continue
    sleep 0.4; xcrun simctl io booted screenshot "shots/$n.png"; touch "$DIR/$n.done"; done; sleep 0.3
done
```

Add `SIMCTL_CHILD_SIDDUR_SNAPSHOT_SET=chumash` to walk the Chumash screens instead (Today's parsha card, the reader in each structure, Rashi, themes, large type, perek and book views). Add `SIMCTL_CHILD_SIDDUR_SNAPSHOT_ONLY=c00,c01,c15` to take only the scenarios whose names start with one of those prefixes.

On macOS the same driver captures its own window directly, which is how the app was first exercised before Xcode was installed:

```sh
# build a throwaway macOS bundle (see project.yml for the iOS build)
mkdir -p /tmp/Siddur.app/Contents/{MacOS,Resources}
cp Siddur/Resources/Indices/*.json Siddur/Resources/Fonts/*.ttf /tmp/Siddur.app/Contents/Resources/
xcrun swiftc -O -parse-as-library -target arm64-apple-macos26.0 -swift-version 6 \
  -sdk "$(xcrun --show-sdk-path)" -module-name Siddur \
  -o /tmp/Siddur.app/Contents/MacOS/Siddur $(find Siddur -name '*.swift')
# Info.plist needs CFBundleExecutable=Siddur, NSPrincipalClass=NSApplication, ATSApplicationFontsPath=.
SIDDUR_SNAPSHOT_DIR=/tmp/shots /tmp/Siddur.app/Contents/MacOS/Siddur
```

## Layout

```
Siddur/
  App/         SiddurApp, RootView (tabs: Today, Chumash, Library, Saved, Search)
  Models/      Nusach, SiddurNode (TOC), PrayerText, ServiceSlot,
               Chumash (books, parshiyot, aliyot), ShnayimMikra (reading order for each structure)
  Services/    SefariaClient (v3 texts API), TextRepository (memory+disk cache),
               SiddurLibrary (bundled TOCs), JewishClock (Hebrew date, sunrise/sunset), LocationService,
               ChumashLibrary (bundled Torah, decoded on demand), ParshaCalendar (weekly parsha, Diaspora/Israel)
  Settings/    ReadingSettings, FontCatalog, UserLibrary (bookmarks), ChumashSettings (structure, Rashi, progress)
  Text/        HTMLText (Sefaria HTML -> styled runs), HebrewText (nikud stripping)
  Views/       Home, Browse, Reader, Chumash, Settings, Components (Backdrop, glass pickers, Brand, Fold)
  Debug/       SnapshotDriver (Debug-only screenshot walkthrough, iOS and macOS),
               GeometryProbe (logs window, safe area, fold and hinge; `log show --predicate 'subsystem == "com.rowshr.siddur"'`)
  Resources/   Indices/*.json (compact Sefaria TOCs), Chumash/ (Torah bundle), Fonts/ (OFL), Assets.xcassets
```

## Data

Tables of contents are compacted from Sefaria's index API and bundled (`Resources/Indices`). Prayer text is bundled too (`Resources/Texts/<nusach>-texts.json`), produced by:

```sh
node Tools/fetch-texts.js            # all four nusachim
node Tools/fetch-texts.js ashkenaz   # one of them
```

The script pulls `https://www.sefaria.org/api/v3/texts/{ref}?version=hebrew&version=english` for every leaf and writes the same shape the app decodes. Re-run it to pick up corrections from Sefaria. At runtime `BundledTexts` serves the bundle first; `TextRepository` falls back to a disk cache and then to the API only for refs the bundle lacks. Launching a Debug build with `SIDDUR_OFFLINE=1` simulates no connectivity.

Coverage note: Sefaria's English is incomplete. Of the 844 prayers, 435 have Hebrew only (195 in Ashkenaz, 118 in Sefard, 81 in Edot HaMizrach, all 47 in Ari); those read as Hebrew regardless of the language setting.

The Chumash bundle (`Resources/Chumash`) is produced by:

```sh
cd Tools && npm install
node fetch-chumash.js                # all five books; or name some, e.g. Genesis
npm run parsha-fixtures              # regenerates SiddurTests/Fixtures/parsha-schedule.json from Hebcal
```

It fetches each book's Mikra, Onkelos, Rashi and English from Sefaria, takes aliyot and maftir from `@hebcal/leyning`, and writes `chumash-index.json` plus one raw-DEFLATE `<book>.chumash` per book. The exact Sefaria versions and their licenses are recorded in the index. Mikra: Miqra according to the Masorah (CC-BY-SA). Onkelos, Rashi and English: Metsudah Publications, 2009 (Onkelos CC-BY-NC, the rest CC-BY).

Hebrew: The Metsudah Siddur (1981). English: translation based on the Metsudah linear siddur by Avrohom Davis. Chabad text: Wikisource (Hebrew only). Fonts: Ezra SIL, Cardo, Noto Serif Hebrew, Noto Rashi Hebrew, Frank Ruhl Libre, David Libre under the SIL Open Font License (see `Resources/Fonts/OFL-*.txt`). Ezra SIL is bundled unmodified, as its Reserved Font Names require.
