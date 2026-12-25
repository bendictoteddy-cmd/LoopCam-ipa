# LoopCam — native iOS app

LoopCam is a real, native SwiftUI iOS application (not a website or PWA).
It lets you import photos and videos, play them in-app with looping and
source switching, show the live camera inside the app, and share the
resulting application-owned video stream to a browser on your local
Wi-Fi using WebRTC.

## What it does

- **Media import** — from the iOS Photo Library (Photos framework via
  `PHPickerViewController`) and from the Files app. Everything is copied
  into local app storage. **No cloud uploads, no third-party hosting.**
- **Local persistence** — the library index is stored as JSON in the
  app's Application Support directory; the library is restored after a
  restart, and the last selected source is remembered.
- **Media engine** — video playback with optional looping, auto-advance
  through photos, play/pause, previous/next, source switching
  (Photo Library / Camera / Files) and display modes (Fit / Fill / Loop).
- **Camera** — used strictly inside the app. LoopCam requests normal,
  legitimate Apple camera permission. Granting it only affects LoopCam;
  it does not and cannot replace the system camera or affect other apps.
- **Browser streaming** — a tiny local server runs on the device. Open
  the shown URL in Safari or Chrome on the same Wi-Fi and press
  "Watch stream" to see LoopCam's media over WebRTC. Nothing leaves
  your network.
- **Floating control panel** — floats inside LoopCam's own window only.
  iOS does not permit a third-party app to draw over other apps, so
  LoopCam makes no such claim.

## Building

The Xcode project is generated from `ios/project.yml` with
[XcodeGen](https://github.com/yonaskolb/XcodeGen):

```bash
cd ios
xcodegen generate
open LoopCam.xcodeproj
```

Or build the IPA in the cloud with the included GitHub Actions workflow
(`.github/workflows/build-ipa.yml`, macOS runners). See
`docs/BUILDING.md` for signing instructions.

## Repository layout

```
ios/
  project.yml                     XcodeGen project definition
  LoopCam/
    Info.plist
    LoopCam.entitlements
    Assets.xcassets/AppIcon.appiconset/
    Sources/
      LoopCamApp.swift            app entry point
      ContentView.swift           main screen + library screen
      MediaDisplayView.swift      in-app media rendering
      MediaEngine.swift           playback, loop, source switching
      MediaStore.swift            import + local storage + persistence
      FloatingControlPanel.swift  floating controls
      StreamEngine.swift          application-owned video stream
      LocalServer.swift           LAN HTTP/WebSocket server + WebRTC
      BrowserDemoPage.swift       browser demo page
docs/
  BUILDING.md                     build + signing instructions
  COMPATIBILITY.md                compatibility + testing report
.github/workflows/build-ipa.yml   cloud IPA build
```
