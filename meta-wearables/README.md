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

Keep one controller in the host app's lifecycle owner. Initialize it after Bluetooth permission, call `startRegistration(activity)` from a user action, and call `checkCameraPermissionStatus` whenever the app resumes from Meta AI or displays diagnostics; do not treat a cached host preference as the source of truth. Request `Permission.CAMERA` through `MetaCameraPermissionActivity` when needed, then create the camera session only after DAT reports a grant. If the listener reports `onCameraPermissionRequired()`, launch the permission activity. Consume each JPEG callback in the host application's own pipeline; call `stopCamera()` when streaming ends and `close()` when the owning component is destroyed.

The camera receives JPEG-compatible YUV frames and converts them to NV21/JPEG before delivering them. It rate-limits callbacks to one frame per second to match Proactiview's current Gemini image cadence. The legacy one-argument `startCamera` call preserves the `MEDIUM` quality default; consumers can pass a different CameraQuality tier. Consumers with different needs can use the SDK dependencies directly or adapt the frame policy without changing the app-facing API.

## DAT 1.1.1 session and stream lifecycle

The adapter observes `DeviceSession.state` and `DeviceSession.errors` before calling `start()`, then observes `Stream.state` and `Stream.errorStream` and subscribes to `videoStream` before calling stream `start()`. `CONNECTING` is not reported as `STREAMING`; the controller enters `STREAMING` only after DAT emits `StreamState.STREAMING`. The connection diagnostic waits for a decoded first frame, records a privacy-safe stage code, distinguishes session/stream pause from startup, and reports a decode failure instead of waiting for a generic frame timeout.

DAT `DeviceSession.stop()` is asynchronous. The adapter waits for `DeviceSessionState.STOPPED` before clearing the active session or reporting a successful stop. A timeout is reported as a stop failure, and the still-active session is kept from being silently overwritten by a retry. The Meta stream stage code is diagnostic context only; it does not prove that the Samsung glasses stream works on a physical device.

## Device support

Follow Meta's current official supported-device and firmware list. Proactiview does not hard-code a model allowlist. Compatibility with a particular device should be checked against Meta's current documentation and tested on the target hardware; this adapter does not certify device support.
