# Proactiview

Proactiview is an Android, Windows, iPhone, iPad, and Mac app for live voice conversations with Gemini 4 Live. It is designed for blind and low-vision users. With Proactive Video, Gemini can speak when it notices a useful change in the camera view. It can describe where something is and suggest how to reposition the camera when it needs a clearer view. [Gemini Live API documentation](https://aistudio.google.com/docs/live-api/capabilities#proactive-video)

## Download

- [Latest Android version (APK)](https://github.com/paoscripts/Proactiview/releases/latest/download/Proactiview-Android.apk)
- [Latest Windows x64 version (ZIP)](https://github.com/paoscripts/Proactiview/releases/latest/download/Proactiview-Windows-x64.zip)

Install the APK on Android 8.0 or later. On Windows, extract the ZIP to a writable folder and run `Proactiview.exe`. The Windows package includes .NET.

The Android update checker is currently disabled while its release source is corrected; it will not download updates. Windows update behavior is unchanged.

## Start a conversation

1. Enter a Gemini API key on the welcome screen and select **Save**. You can also import a Proactiview data file. [Get a Gemini API key from Google AI Studio](https://aistudio.google.com/apikey)
2. Select **Start conversation** and allow access to the microphone and camera. Both are on at the start of a call. Proactiview selects a rear camera when one is available and no other camera has been selected.
3. Wait for the connection sound. You can mute the microphone, turn the camera off, or switch cameras during the call. Open the live transcript to read the conversation as it happens. To hang up by voice, say “End this call.”

Open a saved conversation and select **Continue conversation** to give Gemini the latest portion of its transcript. New turns are added to the same entry. You can rename conversations, mark favorites, and select multiple entries to manage them together.

On Android and Windows, **Share conversation** sends the saved transcript as plain text to the system share sheet. **Help** on the home screen lists voice commands. On Android it also includes tips for TalkBack and the shake gesture. The app shows **What’s new** after you install an update.

To type during a call, choose **Write a message** under **More conversation controls** on Android. You can also use its screen reader action. Android pauses camera or screen video while the message editor is open. On Windows, use **Message to Gemini** in the call screen and press Enter or **Send**.

During an Android or Windows call, say “Search the web for where I can buy something like this.” Gemini can use a description of the item in the camera view to search for it. Help shows an example in your interface language.

To get a notification when something changes in the live view, say “Tell me when the screen lights up.” The system instruction asks Gemini to watch silently and speak once it sees the change.

In Settings, **Choose voice** shows Gemini voices tagged for the app language. Selecting a voice plays a sample. Proactiview caches voice samples and the voice list on the device for up to seven days. Use **Save** to keep your choice. Each interface language has its own system instruction. Settings also has three camera image-quality levels, with the highest selected by default: Meta glasses request up to 720 × 1280, while the phone targets a 1080p reference and uses the closest camera-supported size. Meta may lower its delivered resolution when the Bluetooth link is constrained. The optional **Use an offline Android voice for replies** setting reads Gemini's output transcript with an installed matching offline system voice when one is available. If no matching offline voice can be used, Proactiview announces that and plays the Gemini audio instead. Gemini Live may still generate its own audio, which Proactiview ignores while local TTS is active, so local speech does not reduce the time Gemini needs to analyze the image. The setting is off by default. The optional echo protection pauses microphone transmission while Gemini or the system voice speaks, and resumes it after the response. Settings also lets you open Google AI Studio billing. The interface is available in Arabic, Bengali, Chinese (Simplified), English, French, German, Hindi, Indonesian, Japanese, Polish, Portuguese, Russian, Spanish, and Urdu.

During a call, select **Share screen** under **More conversation controls** on Android or **Share primary screen** on Windows. The shared screen replaces camera video. Android asks which screen or app to share. Select **Stop sharing screen** or **Turn on camera** to change the source again.

On Android, Proactiview can turn on the flashlight if the rear-camera view is very dark at the start of a call. The TalkBack actions on **More conversation controls** include **Toggle flashlight**. You can use those actions directly from the button.

You can switch to another app during a call. On Android, the Proactiview notification lets you reopen or end the call. On iPhone and iPad, the audio conversation continues in the background while iOS may pause camera capture. On Android, shake the phone during the call to pause the microphone, camera and screen sharing, and turn off the lights. Shake again to restore the previous state. You can disable the gesture or open **Shake sensitivity** in Settings.

With the camera on, select **Take photo** during a call. On Android it is under **More conversation controls** and in the TalkBack actions for that button. The app’s menu keeps the selected control in place after a toggle. With the microphone on, try “Take a photo and name it letter,” “Take a photo when my whole face is in frame,” or “Take a screenshot.” Android asks for permission if the screen is not already shared. A name you say is kept when automatic naming is off.

A sound confirms that the image was saved. On Android and Windows, photo filenames begin with `img`, and screenshot filenames begin with `screen`. Settings has separate switches for automatic descriptions and the date and time in names. Both are on by default. Settings also lets you open the folder in the system file manager or choose a different folder. The default is **Pictures/Proactiview**. On Android, Settings displays the shared storage path, typically `/storage/emulated/0/Pictures/Proactiview`. On Android 8 and 9, allow storage access to save to the default folder. Photos use the camera feed, which is around 640 × 480 on Android and has a longest side of up to 640 pixels on Windows. The Android camera feed now selects the closest supported camera size to the chosen quality tier; the highest tier is a 720 × 1280 reference size and the actual phone mode may differ. Screenshots are saved as JPEGs with a longest side of up to 1280 pixels. iPhone and iPad save photos to the photo library. Mac saves them in **Pictures/Proactiview**.

## Shortcuts and keyboard controls

- On Android, open the launcher shortcut **Start conversation** from the app icon. You can also pin the shortcut from Settings. Open TalkBack's actions menu on a conversation to open, continue, rename, share, favorite, delete, or select it. You can also open these actions by long-pressing the conversation.
- On Windows, create a Start menu conversation shortcut from Settings.
- During a Windows call, **Ctrl+Shift+M** toggles the microphone, **Ctrl+Shift+O** toggles the camera, **Ctrl+Shift+P** takes a photo, **Ctrl+Shift+S** toggles screen sharing, **Ctrl+Shift+A** turns off the microphone and the active video source, and **Ctrl+Shift+H** ends the call. Use **Settings > Keyboard shortcuts during calls** to change the combinations or let them work while another app is active.
- Mac uses the same call shortcuts as Windows, including **Control+Shift+P** for a photo. Each shortcut can be enabled globally in Settings.
- In Windows conversation history, **Delete** deletes the selected conversation after confirmation. In Favorites, **Delete** removes it from Favorites. Press **Shift+F10** for more actions. In a transcript, **Up/Down** moves by line. **Ctrl+Up/Down** moves between messages and announces the message to a screen reader. **Ctrl+Left/Right** moves by word. **Ctrl+Home/End** goes to the start or end.

## Move data between devices

Use **Export history and settings** and **Import history and settings** in Settings. The **Include the API key** checkbox above the export button is selected by default. Clear it to create a copy without the key. Importing that copy preserves the API key saved on the destination device. On Windows, you can also copy `settings.json` from beside `Proactiview.exe` and import it directly on Android. Import replaces the settings included in the file and adds conversations that are missing on the device. Conversations with matching IDs keep their local content.

During a call, the app sends microphone audio and frames from the active video source to Gemini. The app keeps conversation transcripts locally. Exports contain readable transcripts. They also contain a readable API key if you include it. The Windows data file contains both.

The data file is UTF-8 JSON, up to 32 MiB. Its top-level fields are `format` (`"Proactiview"`), `version` (`1`), `settings`, and `conversations`.

- `settings` contains `voice`, `language`, `windowsCameraId`, `echoProtection`, `prompts`, and the optional `friendlyCaptureNames` and `captureNameDateTime` switches, plus `apiKey` if included. The `prompts` object maps language tags to system instructions. Empty voice and language values select the defaults. Android camera-quality and local-TTS choices are device-local and are not included in this portable format. iPhone and iPad photo library preferences remain platform-local.
- Each conversation contains `id` (UUID), `updatedAt` (Unix milliseconds), `name`, `favorite`, and `transcript`. Each transcript entry has `gemini` and `text`. Entries are stored in conversation order.

## Build from source

### Android

This repository builds one mobile Android application: Vena AI with Meta Wearables integration. Install JDK 17 and Android SDK 35. From the repository root, run `gradlew.bat :app:assembleDebug :app:lintDebug` on Windows or `./gradlew :app:assembleDebug :app:lintDebug` on macOS and Linux. The APK is written to `app/build/outputs/apk/debug/app-debug.apk`. The application ID is `info.screenreaders.vena`; the app requires Android API 29 or later. Local debug builds use Meta Developer Mode configuration and are not release-signed.

### Windows

Install the .NET 10 SDK. Run `dotnet run --project PC/Proactiview.csproj` from the repository root.

To publish a self-contained executable, run this command.

```powershell
dotnet publish PC/Proactiview.csproj -c Release -r win-x64 --self-contained -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -p:EnableCompressionInSingleFile=true -p:DebugType=None -o PC/release
```

### iPhone and iPad

Vena AI for iPhone and iPad is built from the sole XcodeGen scheme `Proactiview-iOS-Meta`, with Meta Wearables DAT support. Follow [`Apple/README.md`](Apple/README.md) for requirements and build steps. The app requires iOS 17.2 or later and uses bundle identifier `info.screenreaders.vena`. Mobile version 0.1.19, build 19, and Android versionCode 33 are recorded in [`version.properties`](version.properties). For the current mobile series, the patch component tracks the build number (for example, build 20 uses version 0.1.20); a host contract test checks this rule. The existing macOS desktop target remains separate and is not part of this mobile release. The existing Meta CI workflow tests the Meta scheme and packages an unsigned iPhoneOS IPA; it is not an App Store release and requires signing before device installation.

