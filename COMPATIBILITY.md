# LoopCam compatibility and testing report

Honest statement of what works, what is limited, and what iOS does not
allow a third-party app to do. No unsupported claims are made.

## Supported

| Feature | Status |
|---|---|
| Photo import (Photo Library) | Supported via Photos framework / PHPicker |
| Photo import (Files app) | Supported via Files document picker |
| Video import | Supported (Photo Library and Files) |
| Video playback with loop | Supported (AVPlayer, optional loop) |
| Auto-advance photo slideshow | Supported (5 s dwell) |
| Source switching (Library / Camera / Files) | Supported |
| Display modes (Fit / Fill / Loop) | Supported |
| Floating control panel | Supported **inside LoopCam's own window only** |
| Camera preview inside the app | Supported with standard Apple camera permission |
| Application-owned WebRTC video stream to a browser | Supported on local Wi-Fi |
| Local-only media storage | Supported; no cloud uploads, no third-party hosting |
| Library restore after restart | Supported (JSON index in app container) |
| Last source remembered | Supported (UserDefaults) |

## Not supported — iOS platform limits

- **Overlaying other apps.** A floating panel inside LoopCam cannot
  appear over other applications. iOS does not give third-party apps
  that ability, and LoopCam makes no such claim.
- **Replacing the system camera.** Granting camera permission to
  LoopCam only lets LoopCam use the camera while the app is in the
  foreground. It does not change the system camera, other apps, or any
  system-wide behavior.
- **Background camera/video capture.** The camera stops when the app
  is backgrounded; only audio playback may continue via the `audio`
  background mode.
- **Streaming over the internet.** The browser demo works on the same
  Wi-Fi only; there is no cloud signaling (TURN/STUN) server.

## Tested configurations

| Item | Result |
|---|---|
| iPhone 17 Pro Max | Target device; requires a device build with a signing team. Not verifiable in this environment. |
| iOS 26 | Deployment target is iOS 16; uses only APIs available in iOS 16 and later. Not verifiable in this environment. |
| Safari browser compatibility | WebRTC `RTCPeerConnection` and `ontrack` used; supported. |
| Chrome browser compatibility | Same standard WebRTC APIs; supported. |
| Permission handling | Camera: `AVCaptureDevice.authorizationStatus` + `requestAccess`, with in-app explanation and Settings deep link. Photos: `PHPhotoLibrary.authorizationStatus(for: .readWrite)` + request. |
| Memory usage | One AVPlayer instance, one photo in memory at a time, discards late video frames. |
| Background/foreground behavior | Camera session stopped when camera view removed; publishing timer runs only while streaming is enabled. |

## Known limitations

- The LAN server binds to the `en0` interface; other network adapters
  (e.g. wired or VPN adapters) are not used for the advertised URL.
- Only port 8080 is used; if another app occupies it, streaming fails.
- The browser demo page is intentionally minimal (single video + button).
- The distributed artifact is an **unsigned IPA**. It will not launch
  until signed with a valid certificate — for example via the user's
  own ESign certificate, Sideloadly, AltStore, or an Apple Developer
  account. This is a platform requirement, not an app limitation.
