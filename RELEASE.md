# Releasing Siddur for iOS

## One-time setup

1. An Apple Developer Program membership ($99/year) and, in App Store Connect, a new app record: name "Siddur", bundle ID `com.rowshr.siddur`, SKU `siddur-ios`, primary language English.
2. In Xcode (27.2 or newer; iPhone Duo layouts require the iOS 27.1 SDK or later), sign in with the Apple ID under Settings → Accounts, then in the project's Signing & Capabilities tab pick the team. Automatic signing creates the certificates and profiles. Put the team ID in `ExportOptions.plist` (see below).

## Automated CI/CD (GitHub Actions)

`.github/workflows/ios-release.yml` runs on every push to `main` (and manually via *Run workflow*, where `submit_for_review` can be turned off). It:

1. Picks `/Applications/Xcode-27.2.app` (or the newest Xcode 27.x on the runner) and fails fast if the iOS 27.1+ SDK is missing.
2. Runs the release-script unit tests and `SiddurTests` on one iPhone simulator (`CODE_SIGNING_ALLOWED=NO`).
3. Asks App Store Connect for the highest build number of the current `MARKETING_VERSION` and uses `max + 1` (or the workflow run number for the first build), so `CFBundleVersion` never needs a manual bump.
4. Archives Release for `generic/platform=iOS` with automatic (cloud-managed) signing, exports with `method: app-store-connect` / `destination: upload`, and uploads the build.
5. Waits for processing, attaches the build to the `1.0.0` App Store version (creating it if needed), and submits it for review through the `reviewSubmissions` API (`Tools/asc_release.py`).
6. If App Store Connect still needs something a human must do (no app record yet, missing screenshots, age rating, review contact, and so on), the job stays green and the exact App Store Connect error plus a checklist lands in the run's step summary; the build is already in TestFlight.

Runs are serialized per branch and never cancelled mid-upload. Temporary keys, keychains and `ExportOptions.plist` are removed in an `if: always()` step.

**Secrets to add** (repository *Settings → Secrets and variables → Actions → Secrets*):

| Secret | Value |
| --- | --- |
| `APPLE_TEAM_ID` | 10-character Team ID from [developer.apple.com/account](https://developer.apple.com/account) → Membership details. |
| `ASC_KEY_ID` | Key ID of an App Store Connect API key (App Store Connect → Users and Access → Integrations → App Store Connect API). Role **App Manager** or **Admin**, with *Access to Cloud Managed Distribution Certificate* enabled so Xcode can sign without a local certificate. |
| `ASC_ISSUER_ID` | Issuer ID shown on the same Integrations page. |
| `ASC_PRIVATE_KEY_P8` | Full contents of the downloaded `AuthKey_<KEY_ID>.p8` (the `-----BEGIN PRIVATE KEY-----` block). Base64 of the file is accepted too. |

**Optional secrets** (only when cloud-managed signing is not wanted): `APPLE_DIST_CERT_BASE64` (an Apple Distribution certificate exported as `.p12`, base64-encoded: `base64 -i dist.p12 | pbcopy`) and `APPLE_DIST_CERT_PASSWORD` (its export password). When both are set the workflow imports the certificate into a temporary keychain for the archive step.

**Optional variable** (*Settings → Secrets and variables → Actions → Variables*): `IOS_CI_RUNNER`. Defaults to `macos-latest`. If GitHub-hosted images do not yet ship Xcode 27.2, set it to `self-hosted` (or any label of a self-hosted runner) pointing at a Mac with Xcode 27.2 installed at `/Applications/Xcode-27.2.app` or `/Applications/Xcode.app`.

Before the first automated run, create the app record in App Store Connect (step 1 of *One-time setup*). Without it the upload has nowhere to land; the workflow will say so in its summary.

Run the script's tests locally with `python3 -m unittest discover -s Tools -p 'test_*.py'`.

## Each release

1. Bump `MARKETING_VERSION` in `project.yml`, then `xcodegen generate`. `CURRENT_PROJECT_VERSION` (`CFBundleVersion`) is assigned by CI on every upload; only set it by hand for a manual upload.
2. Verify: Release builds without warnings, unit tests pass, and the privacy manifest and icons are in the bundle:
   ```sh
   export DEVELOPER_DIR=/Applications/Xcode-27.2.app/Contents/Developer
   xcodebuild -project Siddur.xcodeproj -scheme Siddur -configuration Release \
     -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
   xcodebuild -project Siddur.xcodeproj -scheme Siddur -configuration Debug \
     -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -derivedDataPath build CODE_SIGNING_ALLOWED=NO test
   ```
3. Merging to `main` does the rest (see *Automated CI/CD*). To archive and upload by hand instead, use Xcode (Product → Archive → Distribute App → App Store Connect → Upload) or the command line, picking a `CURRENT_PROJECT_VERSION` higher than any build App Store Connect already has for this version:
   ```sh
   xcodebuild -project Siddur.xcodeproj -scheme Siddur -configuration Release \
     -destination 'generic/platform=iOS' -archivePath build/Siddur.xcarchive archive \
     -allowProvisioningUpdates DEVELOPMENT_TEAM=<TEAMID> CURRENT_PROJECT_VERSION=<BUILD_NUMBER>
   xcodebuild -exportArchive -archivePath build/Siddur.xcarchive -exportPath build/export \
     -exportOptionsPlist ExportOptions.plist -allowProvisioningUpdates
   xcrun altool --upload-app -f build/export/Siddur.ipa -t ios --apiKey <KEY_ID> --apiIssuer <ISSUER_ID>
   ```
   `ExportOptions.plist` (not committed) needs `method` = `app-store-connect`, `teamID`, and `signingStyle` = `automatic`. An App Store Connect API key (Users and Access → Integrations) makes the upload non-interactive.
4. In App Store Connect (first release, or whenever the workflow summary reports a manual step): fill the listing from `docs/appstore/listing.md`, upload `docs/appstore/screenshots-6.9`, complete the age rating and review contact, and answer the export compliance question (no custom encryption; `ITSAppUsesNonExemptEncryption` is already false). The workflow attaches the build and submits for review once the listing is complete; re-run it or press *Add for Review* yourself. TestFlight first is a good idea: the same build can go to internal testers right after upload.

## What is already in place

- Privacy manifest `Siddur/PrivacyInfo.xcprivacy` (UserDefaults, reason CA92.1; no tracking, no collected data).
- App icon: light, dark and tinted 1024 px variants in `Assets.xcassets/AppIcon.appiconset`.
- Location usage string, launch screen, supported orientations, export-compliance flag in `project.yml`.
- Debug-only code (`SnapshotDriver`, `GeometryProbe`) compiles out of Release.
