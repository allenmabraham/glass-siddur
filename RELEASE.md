# Releasing Siddur for iOS

## One-time setup

1. An Apple Developer Program membership ($99/year) and, in App Store Connect, a new app record: name "Siddur", bundle ID `com.rowshr.siddur`, SKU `siddur-ios`, primary language English.
2. In Xcode (27.2 or newer; iPhone Duo layouts require the iOS 27.1 SDK or later), sign in with the Apple ID under Settings → Accounts, then in the project's Signing & Capabilities tab pick the team. Automatic signing creates the certificates and profiles. Put the team ID in `ExportOptions.plist` (see below).

## Each release

1. Bump `CFBundleShortVersionString` and `CFBundleVersion` in `project.yml`, then `xcodegen generate`.
2. Verify: Release builds without warnings, unit tests pass, and the privacy manifest and icons are in the bundle:
   ```sh
   export DEVELOPER_DIR=/Applications/Xcode-27.2.app/Contents/Developer
   xcodebuild -project Siddur.xcodeproj -scheme Siddur -configuration Release \
     -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
   xcodebuild -project Siddur.xcodeproj -scheme Siddur -configuration Debug \
     -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -derivedDataPath build CODE_SIGNING_ALLOWED=NO test
   ```
3. Archive and upload, either from Xcode (Product → Archive → Distribute App → App Store Connect → Upload) or from the command line:
   ```sh
   xcodebuild -project Siddur.xcodeproj -scheme Siddur -configuration Release \
     -destination 'generic/platform=iOS' -archivePath build/Siddur.xcarchive archive \
     -allowProvisioningUpdates DEVELOPMENT_TEAM=<TEAMID>
   xcodebuild -exportArchive -archivePath build/Siddur.xcarchive -exportPath build/export \
     -exportOptionsPlist ExportOptions.plist -allowProvisioningUpdates
   xcrun altool --upload-app -f build/export/Siddur.ipa -t ios --apiKey <KEY_ID> --apiIssuer <ISSUER_ID>
   ```
   `ExportOptions.plist` (not committed) needs `method` = `app-store-connect`, `teamID`, and `signingStyle` = `automatic`. An App Store Connect API key (Users and Access → Integrations) makes the upload non-interactive.
4. In App Store Connect: attach the build to the matching version, fill the listing and screenshot slots per `docs/appstore/listing.md`, and complete the privacy, age-rating, content-rights and export-compliance questions (`ITSAppUsesNonExemptEncryption` is false). Do not submit until text rights and attribution are cleared. TestFlight first is a good idea: the same build can go to internal testers right after upload.

## What is already in place

- Privacy manifest `Siddur/PrivacyInfo.xcprivacy` (UserDefaults, reason CA92.1; no tracking, no collected data).
- App icon: light, dark and tinted 1024 px variants in `Assets.xcassets/AppIcon.appiconset`.
- Location usage string, launch screen, supported orientations, export-compliance flag in `project.yml`.
- Debug-only code (`SnapshotDriver`, `GeometryProbe`) compiles out of Release.
