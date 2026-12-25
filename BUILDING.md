# Building and signing LoopCam

## Prerequisites

- A Mac with Xcode 15 or newer (or use the GitHub Actions cloud build).
- For running on a device: a free or paid Apple Developer account.
- XcodeGen (`brew install xcodegen`) to generate the project file.

## Build locally

```bash
cd ios
xcodegen generate
xcodebuild -project LoopCam.xcodeproj -scheme LoopCam \
  -destination 'generic/platform=iOS' build
```

Open `LoopCam.xcodeproj` in Xcode to run on the simulator or a device.

## Cloud IPA build (GitHub Actions)

1. Push this repository to GitHub.
2. Go to **Actions → Build LoopCam IPA → Run workflow**.
3. Optional inputs:
   - **Team ID** — your Apple Developer Team ID (find it in Xcode →
     Settings → Accounts, or at developer.apple.com → Membership).
   - **Signing identity** — leave blank for an unsigned build.
4. The workflow archives the app, exports a development-signed IPA
   (when a Team ID is provided) and uploads it as a workflow artifact.

Unsigned builds produce an IPA with an unsigned `.app` inside — it will
not launch on a device until signed.

## Signing instructions

1. In Xcode, open the generated project, select the **LoopCam** target,
   then the **Signing & Capabilities** tab.
2. Check **Automatically manage signing** and pick your Team.
3. Connect an iPhone, select it as the run destination, and press
   **Run**. On first run, trust the developer profile on the phone:
   Settings → General → VPN & Device Management → your Apple ID → Trust.
4. To install the IPA manually, drag it onto the Devices window in
   Xcode, or use Apple Configurator, or distribute through
   TestFlight/App Store with the appropriate signing method.

## Installing with ESign (unsigned IPA)

1. Run the GitHub Actions workflow with the **Team ID blank** — this
   produces an **unsigned** `LoopCam.ipa` artifact.
2. Download the IPA to the computer you use with your iPhone.
3. Sign it with your ESign certificate using your existing ESign
   workflow (or Sideloadly / AltStore), then install it on the device.
4. After install, trust the signing profile under
   Settings → General → VPN & Device Management if prompted.

LoopCam never needs your private signing key: the repository contains
no certificates, and the unsigned build path is the default when no
Team ID is provided.

## Code signing identities

| Purpose | Identity |
|---|---|
| Device (development) | Apple Development certificate + provisioning profile |
| TestFlight / App Store | Apple Distribution certificate |
| Ad-hoc distribution | Apple Distribution + registered device UDIDs |

The workflow uses automatic signing with the provided Team ID, which
creates the correct profiles on the fly when `allowProvisioningUpdates`
can reach Apple's servers with a valid App Store Connect API key or
session. For fully unattended signing, add the App Store Connect API
key secrets to the repository and pass
`-allowProvisioningUpdates -authenticationKeyPath <key.p8>
-authenticationKeyID <id> -authenticationKeyIssuerID <issuer>`
to `xcodebuild -exportArchive` (see Apple's Xcode documentation).
