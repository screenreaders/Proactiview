# Vena AI for iPhone and iPad with Meta glasses

- The native SwiftUI implementation of Vena AI for iPhone and iPad, including the Meta Wearables DAT camera integration. The portable product behavior and Gemini Live protocol are shared with Android and Windows where practical; UI, permissions, camera/audio lifecycle, and vendor SDK integration remain native adapters.
- The existing Proactiview macOS desktop target is retained separately; removing the mobile Standard variants does not remove that desktop app.

## Highlights

- Gemini Live voice conversations with immediate user interruption.
- iPhone and iPad camera streaming, switching, flashlight control, and photo capture, with Meta glasses as an available camera source.
- Background audio conversations, subject to iOS camera suspension rules.
- Local conversation history, favorites, portable archives, and conversation continuation.
- Assistant voice discovery and seven-day sample caching.
- Fourteen interface languages with per-language system instructions.
- VoiceOver labels, values, custom actions, predictable focus order, and reduced navigation cost.
- API keys stored in Apple Keychain; no API key is included in this repository.

## Requirements

- macOS 14 or later for development.
- Xcode 26.4 or later for Meta Wearables DAT 1.2.0; the iOS Meta workflow runs on the macOS 26 image.
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) 2.38 or later.
- Signing is required to install an app on a physical iPhone. The CI test IPA is intentionally unsigned.
- A Gemini API key entered by the user at runtime; it is not included in the repository or IPA.

The app uses marketing version 0.1.19, build 19, and reads both from repository-level `version.properties`; Android uses monotonic versionCode 33. For this release series, the mobile patch version tracks the build number: the next build 20 is version 0.1.20. The macOS desktop target has an independent version.

## Generate and open the project

```bash
cd Apple
xcodegen generate
open Proactiview.xcodeproj
```

The sole iOS application target and scheme is `Proactiview-iOS-Meta`. Its display name is `Vena AI`, and its bundle identifier is `info.screenreaders.vena` in Debug and Release.

For compile-only validation on a Mac:

```bash
xcodebuild \
  -project Proactiview.xcodeproj \
  -scheme Proactiview-iOS-Meta \
  -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO \
  build
```

Run the `Proactiview-iOS-Meta` test scheme to execute the Meta app's unit and accessibility tests.

## macOS desktop target (separate from mobile)

The existing Proactiview macOS application remains available and is not part of the Vena AI iPhone/iPad Meta build. Generate the project with XcodeGen, then build the desktop scheme without signing:

```bash
xcodegen generate
xcodebuild \
  -project Proactiview.xcodeproj \
  -scheme Proactiview-macOS \
  -configuration Debug \
  -destination 'generic/platform=macOS' \
  CODE_SIGNING_ALLOWED=NO \
  build
```

Its desktop version remains 4.1.0, build 3; mobile version changes do not update it.

## Meta glasses test build

The existing GitHub Actions workflow generates the project, tests the Meta scheme on an iOS simulator, archives the iPhone app, validates its metadata and device platform, and packages an unsigned IPA whose filename includes the marketing version and build (currently `VENA-AI-META-0.1.19-build-19-unsigned.ipa`). It does not use Apple signing certificates, provisioning profiles, or production Meta credentials. The workflow reads shared mobile metadata and validates the archived app's version, build, and bundle identifier before packaging.

For local Developer Mode/sideload testing, this target declares `com.meta.ar.wearable` and the `external-accessory` background mode to use the Bluetooth Classic transport from the working Gemini reference app. Meta's SDK selects Bluetooth Classic when these declarations are present; this path does not need the paid Wi-Fi capabilities, so the target's entitlements file is intentionally empty. Bluetooth Classic has lower bandwidth and can deliver lower frame rate/resolution. It is a development route: App Store review requires MFi authorization for this protocol. A store-distributed build must remove both Bluetooth Classic declarations and use the signed Wi-Fi capabilities instead. See [Meta SDK issue #276](https://github.com/meta/meta-wearables-dat-ios/issues/276) for the transport guidance and caveats.

For a device test, install the Meta AI companion app and pair the glasses. In Meta AI, open **Settings > Your glasses > Developer Mode** and enable Developer Mode for the glasses. Meta may also require the Meta AI account to be authorized as a test user for a verified Wearables Developer Center project. This variant uses Meta Developer Mode values (`MetaAppID=0`, `ClientToken=0`); do not replace them with real credentials in this public repository.

The Gemini API key is separate from Meta registration: enter it in Vena AI at runtime. It is stored in Apple Keychain and must not be sent in chat or committed. Meta DAT analytics and crash reporting are opted out with `MWDAT.Analytics.OptOut=true`.

## Project layout

- `Sources/App` contains the SwiftUI application, navigation, and screen composition.
- `Sources/Core` contains settings, localization, conversation models, persistence, and portable archives.
- `Sources/Services` contains Gemini Live transport, audio, camera, screen capture, shortcuts, Keychain storage, and accessibility announcements.
- `Resources` contains localized strings, the privacy manifest, app icons, and call sounds.
- `Tests` contains portable archive, policy, and accessibility checks.
- `Supporting` contains entitlements and application metadata.
- `project.yml` is the canonical XcodeGen project definition. Generated Xcode project files are intentionally ignored.

## Privacy and security

The application connects directly to Google's Gemini API over encrypted connections. The API key is stored in Apple Keychain and is never written to conversation history or diagnostic output. Text transcripts and preferences are stored locally. Call audio, camera frames, and screen frames are not added to conversation history.

The privacy manifest is in `Resources/PrivacyInfo.xcprivacy`. The public Apple-platform privacy policy source is in `docs/privacy-policy.html`.

Never commit API keys, signing certificates, provisioning profiles, exported archives, App Store credentials, or device logs.

## Accessibility

Accessibility is a release requirement, not a follow-up task. Changes to interactive views should be tested with VoiceOver on a physical iPhone. Preserve concise labels, meaningful values, custom actions for secondary commands, and direct navigation between conversation entries. Additional implementation notes are available in `docs/DOSTEPNOSC.md`.
