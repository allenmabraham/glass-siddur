# Siddur

A native iOS 26 & iOS 27 siddur with Liquid Glass UI. Hebrew on the right, English on the left, every paragraph paired with its translation. Text comes from [Sefaria](https://www.sefaria.org).

## Features

- **Four nusachim**: Ashkenaz, Sefard, Ari (Chabad, Hebrew only, weekday), Edot HaMizrach.
- **Synced translation**: each paragraph is one row, Hebrew right / English left, aligned at the top. Tap a paragraph to highlight it with its translation. In Hebrew-only mode a tap reveals the English beneath that paragraph (and vice versa). When type gets large on a phone the pair stacks automatically (Hebrew above English); this is the "Auto" layout, and side-by-side or stacked can be forced.
- **Hebrew by default, as on paper**: a single screen (any iPhone, or iPhone Duo closed) shows the Hebrew alone. Open an iPhone Duo and the translation appears beside it, the two pages having room for both. Each surface keeps its own choice, and Settings can switch the separate open-display choice off.
- **Language switch on the front screen**: עברית · Both · English, editing the choice for the screen in view. Also in the reader's bottom bar (or vertical bar on Duo).
- **Typography**: pinch to zoom or use the slider; Hebrew faces Frank Ruhl (default), David, Noto Serif, SF Hebrew, Arial Hebrew, Times; English faces New York (default), San Francisco, Charter, Georgia, Palatino, Iowan, Baskerville, Hoefler, Avenir, Times. Line spacing, side-by-side or stacked bilingual layout, vowels and cantillation toggles, light/sepia/dark.
- **Traditional page**: bold opening words, small gray rubrics for instructions, Hebrew headings between hairlines with spaced small-cap English beneath, as in a printed Orthodox siddur.
- **Today**: Hebrew date, Shabbat / Rosh Chodesh awareness, and the service for the current time (optional location for real sunrise and sunset).
- **Fully offline from install**: every prayer of every nusach (844 prayers, about 10 MB of JSON) ships inside the app. No download, no connection needed, ever. Sefaria is only contacted if a ref is somehow missing from the bundle.
- Bookmarks, continue reading, search by English or Hebrew title.

## iPhone Duo

The app is built for Apple's foldable. What it does on each surface:

- **Cover display (closed)**: iOS 27.1 puts the status cluster, the tab bar and the toolbar items in a vertical glass bar on the trailing edge; the app takes the full width beside it. Text-only toolbar buttons (Done, Reset) stay in the horizontal bar, and the reader keeps its own controls (language, jump to, bookmark, text size) in the vertical bar rather than the tab bar.
- **Open like a book (fold vertical)**: the reader becomes a two-page spread. Bilingual text runs English on the left page and Hebrew on the right with the crease as the gutter, and each prayer's title sits on its own page. In a single language the text keeps its page (Hebrew on the right, English on the left) and the facing page carries the section's contents, the language switch and the text-size slider. Today splits the same way: the day and the service on the left page, the pickers and the services grid on the right.
- **Half open on a table (fold horizontal)**: the text sits on the upright half and the contents and controls on the flat half.
- **Language per surface**: closed, or on any single-screen iPhone, the default is Hebrew alone; opened, the default adds the English. Both are separate settings, and a toggle in Settings ("Choose separately when opened", shown only on a foldable) collapses them into one.
- Every other iPhone and iPad keeps the single-column layout; nothing changes there.

Implementation: `Views/Components/Fold.swift`. The fold comes from `GeometryProxy.reservedRegions(kind: .division)`, the hinge from `onHingeChange` (both iOS 27.1), and toolbar placement from `toolbarVerticalCompressionBehavior` and `axisBehavior`. All of it is gated on the iOS 27.1 SDK (`canImport(SwiftUICore, _version: 8.0.85)`) and on `#available(iOS 27.1, *)`, so the project still builds with Xcode 27.0 and runs on iOS 26.

The cover display is verified on the iPhone Duo simulator (Xcode 27.1 beta, iOS 27.1) in `docs/screenshots/ios271-iphone-duo`. The open and tabletop layouts are written against the API but not yet seen running: the Xcode 27.1 beta ships no control for the hinge, so the simulator stays closed (its hinge reports `closed`, 0°).

| Cover: Today (Hebrew by default) | Cover: reader | Cover: reader with the translation on |
|---|---|---|
| ![](docs/screenshots/ios271-iphone-duo/00-home-default.png) | ![](docs/screenshots/ios271-iphone-duo/00-reader-default.png) | ![](docs/screenshots/ios271-iphone-duo/06b-reader-bilingual-tap.png) |

Known beta artifact: iOS 27.1 sometimes paints a blank black disc at the top of the vertical bar (seen in the reader and in sheets, not every run). It is drawn by the system, not the app; explicit sheet detents make it rarer but do not remove it.

Geometry of the simulator, for reference: cover display 466×678 pt at 3x (window is full width with an 84 pt trailing safe-area inset for the vertical bar; an app built with the iOS 27.0 SDK instead gets a 386 pt wide window and a black strip); inner display 669×951 pt at 3x. Build and run it with the 27.1 beta:

```sh
export DEVELOPER_DIR=/path/to/Xcode-27.1-beta.app/Contents/Developer
xcodebuild -project Siddur.xcodeproj -scheme Siddur -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone Duo' -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
xcrun simctl boot "iPhone Duo"; xcrun simctl install "iPhone Duo" build/Build/Products/Debug-iphonesimulator/Siddur.app
xcrun simctl launch "iPhone Duo" com.rowshr.siddur
xcrun simctl io "iPhone Duo" screenshot --display=1 cover.png   # --display=3 is the inner screen
```

## Screenshots

Captured on the iPhone 17 Pro simulator, iOS 26.5 (`docs/screenshots`). Verified on iOS 27.0 and iOS 27.2 with Xcode 27.2 on iPhone 18 Pro (`docs/screenshots/ios27-iphone18pro`) and iPad Pro 11-inch (`docs/screenshots/ios27-ipadpro11`): both Debug and Release builds compile with zero code warnings, and all SwiftUI/UIKit APIs are up to date for iOS 27.2.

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
  App/         SiddurApp, RootView (tabs: Today, Library, Saved, Search)
  Models/      Nusach, SiddurNode (TOC), PrayerText, ServiceSlot
  Services/    SefariaClient (v3 texts API), TextRepository (memory+disk cache),
               SiddurLibrary (bundled TOCs), JewishClock (Hebrew date, sunrise/sunset), LocationService
  Settings/    ReadingSettings, FontCatalog, UserLibrary (bookmarks)
  Text/        HTMLText (Sefaria HTML -> styled runs), HebrewText (nikud stripping)
  Views/       Home, Browse, Reader, Settings, Components (Backdrop, glass pickers, Brand, Fold)
  Debug/       SnapshotDriver (Debug-only screenshot walkthrough, iOS and macOS),
               GeometryProbe (logs window, safe area, fold and hinge; `log show --predicate 'subsystem == "com.rowshr.siddur"'`)
  Resources/   Indices/*.json (compact Sefaria TOCs), Fonts/ (OFL), Assets.xcassets
```

## Data

Tables of contents are compacted from Sefaria's index API and bundled (`Resources/Indices`). Prayer text is bundled too (`Resources/Texts/<nusach>-texts.json`), produced by:

```sh
node Tools/fetch-texts.js            # all four nusachim
node Tools/fetch-texts.js ashkenaz   # one of them
```

The script pulls `https://www.sefaria.org/api/v3/texts/{ref}?version=hebrew&version=english` for every leaf and writes the same shape the app decodes. Re-run it to pick up corrections from Sefaria. At runtime `BundledTexts` serves the bundle first; `TextRepository` falls back to a disk cache and then to the API only for refs the bundle lacks. Launching a Debug build with `SIDDUR_OFFLINE=1` simulates no connectivity.

Coverage note: Sefaria's English is incomplete. Of the 844 prayers, 435 have Hebrew only (195 in Ashkenaz, 118 in Sefard, 81 in Edot HaMizrach, all 47 in Ari); those read as Hebrew regardless of the language setting.

Hebrew: The Metsudah Siddur (1981). English: translation based on the Metsudah linear siddur by Avrohom Davis. Chabad text: Wikisource (Hebrew only). Fonts: Frank Ruhl Libre, David Libre, Noto Serif Hebrew under the SIL Open Font License (see `Resources/Fonts/OFL-*.txt`).
