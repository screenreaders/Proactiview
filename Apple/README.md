# Proactiview for Apple platforms

This directory contains the native SwiftUI implementation of Proactiview for iPhone, iPad, and Mac. It shares the product behavior and Gemini Live protocol with the Android and Windows applications while following Apple platform conventions and accessibility APIs.

## Highlights

- Gemini Live voice conversations with immediate user interruption.
- Camera streaming, camera switching, flashlight control, and photo capture on iPhone and iPad; an optional Meta glasses camera source is available in the dedicated iOS variant.
- Primary-screen sharing, photo capture, and configurable call shortcuts on Mac.
- Background audio conversations on iPhone and iPad, subject to iOS camera suspension rules.
- Local conversation history, favorites, portable archives, and conversation continuation.
- Assistant voice discovery and seven-day sample caching.
- Fourteen interface languages with per-language system instructions.
- VoiceOver labels, values, custom actions, predictable focus order, and reduced navigation cost.
- API keys stored in Apple Keychain; no API key is included in this repository.

## Requirements

- macOS 14 or later for development.
- Xcode 16 or later for the standard iOS and macOS targets.
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) 2.38 or later.
- For Meta Wearables DAT 1.1.1, use Xcode 26.4 or later; the iOS Meta workflow runs on the macOS 26 image.
- Signing is required to install an app on a physical iPhone. The CI test IPA is intentionally unsigned.
- A Gemini API key entered by the user at runtime; it is not included in the repository or IPA.

The standard iOS and iPadOS target supports iOS 17.0 or later. The Meta Wearables variant requires iOS 17.2 or later. The macOS application supports macOS 14 or later. The mobile apps use marketing version 0.1.0 and explicit build number 9, recorded in the repository-level `version.properties`; Android uses monotonic versionCode 30.

## Generate and open the project

```bash
cd Apple
xcodegen generate
open Proactiview.xcodeproj
```

Select your development team in Xcode before running on a physical device. The standard app keeps bundle identifier `pl.proactivelive.app`; the iOS Debug configuration uses `pl.proactivelive.app.debug`. The Meta Vena AI variant is configured with bundle identifier `info.screenreaders.vena` in both Debug and Release.

For a compile-only validation that does not require signing:

```bash
xcodebuild \
  -project Proactiview.xcodeproj \
  -scheme Proactiview-iOS \
  -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO \
  build

xcodebuild \
  -project Proactiview.xcodeproj \
  -scheme Proactiview-macOS \
  -configuration Debug \
  -destination 'generic/platform=macOS' \
  CODE_SIGNING_ALLOWED=NO \
  build
```

Run the `Proactiview-iOS` test plan from Xcode to execute the portable archive tests and the VoiceOver-oriented UI checks.

## Meta glasses test build

Use the separate `Proactiview-iOS-Meta` scheme. Its iPhone display name is `Vena AI`, its bundle identifier is `info.screenreaders.vena`, and the current candidate is configured as version 0.1.0, build 9, not an App Store release. The XcodeGen definition pins Meta Wearables DAT to 1.1.1. The workflow archives the app, runs the standard `Proactiview-iOS` and `Proactiview-iOS-Meta` XCTest schemes on an iOS simulator, then packages an unsigned `VENA-AI-META-0.1.0-build-9-unsigned.ipa`; it does not use Apple signing certificates, provisioning profiles, or production Meta credentials. The workflow reads the shared mobile metadata and validates the archived app's version, build, and bundle identifier before packaging.

For a device test, install the Meta AI companion app and pair the glasses. In Meta AI, open **Settings > Your glasses > Developer Mode** and enable Developer Mode for the glasses. Meta may also require the Meta AI account to be authorized as a test user for a verified Wearables Developer Center project. This variant uses Meta Developer Mode values (`MetaAppID=0`, `ClientToken=0`); do not replace them with real credentials in this public repository.

The Gemini API key is separate from Meta registration: enter it in Proactiview at runtime. It is stored in Apple Keychain and must not be sent in chat or committed. Meta DAT analytics and crash reporting are opted out with `MWDAT.Analytics.OptOut=true`.

## Project layout

- `Sources/App` contains the SwiftUI application, navigation, and screen composition.
- `Sources/Core` contains settings, localization, conversation models, persistence, and portable archives.
- `Sources/Services` contains Gemini Live transport, audio, camera, screen capture, shortcuts, Keychain storage, and accessibility announcements.
- `Resources` contains localized strings, the privacy manifest, app icons, and call sounds.
- `Tests` and `UITests` contain portable archive and accessibility checks.
- `Supporting` contains sandbox entitlements and App Store export settings.
- `project.yml` is the canonical XcodeGen project definition. Generated Xcode project files are intentionally ignored.

## Privacy and security

The application connects directly to Google's Gemini API over encrypted connections. The API key is stored in Apple Keychain and is never written to conversation history or diagnostic output. Text transcripts and preferences are stored locally. Call audio, camera frames, and screen frames are not added to conversation history.

The privacy manifest is in `Resources/PrivacyInfo.xcprivacy`. The public Apple-platform privacy policy source is in `docs/privacy-policy.html`.

Never commit API keys, signing certificates, provisioning profiles, exported archives, App Store credentials, or device logs.

## Accessibility

Accessibility is a release requirement, not a follow-up task. Changes to interactive views should be tested with VoiceOver on a physical iPhone and with VoiceOver on Mac. Preserve concise labels, meaningful values, custom actions for secondary commands, and direct navigation between conversation entries. Additional implementation notes are available in `docs/DOSTEPNOSC.md`.
