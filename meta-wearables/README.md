# Meta Wearables adapter for Android

This Android library is the reusable DAT integration boundary for host applications. It exposes one controller, camera-permission handoff, device-session lifecycle, and JPEG frame callbacks; consuming applications do not need to duplicate DAT session or YUV conversion code.

## Requirements

- Android 10 (API 29) or later for the Meta variant.
- Kotlin 2.2 or later, Java 17, and Wearables Device Access Toolkit 1.1.1.
- The host application declares its own Meta callback URI scheme and provides `mwdat_application_id` and `mwdat_client_token` manifest placeholders. Use `0` only for Developer Mode. For a release channel, keep real values in local build configuration, not source control.
- The host requests Android `BLUETOOTH_CONNECT` at runtime on Android 12 and later before initializing DAT.
- Register the app with Meta AI and grant the camera permission there before streaming.

## Public API

`MetaWearablesController` accepts an Android `Context`, initializes DAT once, starts registration and unregistration from an `Activity`, and starts/stops the Meta camera stream. It reports camera state changes, JPEG frames, recoverable permission requirements, and errors through `MetaWearablesController.Listener`. The listener frame includes JPEG bytes, dimensions, and the DAT presentation timestamp in microseconds. `startRegistrationMonitoring(listener)` reports DAT registration state separately from device connectivity and camera permission.

`startCamera(listener, quality)` accepts `CameraQuality.LOW`, `MEDIUM`, or `HIGH`; the one-argument overload preserves the existing `MEDIUM` default. DAT presets are 360×640, 504×896, and 720×1280 respectively. Meta can lower delivered quality when the Bluetooth link is constrained.

`startDeviceMonitoring(listener)` reports whether any registered wearable currently has `LinkState.CONNECTED` and continues reporting connection changes. It returns `false` when DAT cannot be initialized (for example, before the required Android Bluetooth permission is granted). Pairing alone is not treated as an active connection. Call `stopDeviceMonitoring()` when the host no longer needs connection updates.

`MetaCameraPermissionActivity` is a host-independent permission handoff. Launch it for result; `RESULT_OK` means Meta AI granted camera permission. The activity intentionally does not choose a device model. The SDK and Meta AI determine runtime compatibility.

## Add the module to another app

Include `:meta-wearables` in the host project's Gradle settings and add `implementation project(':meta-wearables')` to the Android variant that uses DAT. The library manifest contributes `MetaCameraPermissionActivity` and the DAT metadata when manifests are merged; verify these entries in the host's merged manifest. Provide the DAT manifest placeholders and an app-owned callback URI scheme. Request Android `BLUETOOTH_CONNECT` before `initialize()` on Android 12 and later.

Keep one controller in the host app's lifecycle owner. Initialize it after Bluetooth permission, call `startRegistration(activity)` from a user action, and call `startCamera(listener)` only after Meta AI has granted `Permission.CAMERA`. If the listener reports `onCameraPermissionRequired()`, launch `MetaCameraPermissionActivity` for result. Consume each JPEG callback in the host application's own pipeline; call `stopCamera()` when streaming ends and `close()` when the owning component is destroyed.

The controller requests decoded I420 frames with the selected quality preset and converts them to NV21/JPEG before delivering them. It rate-limits callbacks to one frame per second to match Proactiview's current Gemini image cadence. The legacy one-argument `startCamera` call preserves the `MEDIUM` quality default; consumers can pass a different CameraQuality tier. Consumers with different needs can use the SDK dependencies directly or adapt the frame policy without changing the app-facing API.

## Device support

Follow Meta's current official supported-device and firmware list. Proactiview does not hard-code a model allowlist. Compatibility with a particular device should be checked against Meta's current documentation and tested on the target hardware; this adapter does not certify device support.
