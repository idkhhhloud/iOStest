# AtomCheck

[![Build unsigned IPA](https://github.com/idkhhhloud/iOStest/actions/workflows/build-ipa.yml/badge.svg)](https://github.com/idkhhhloud/iOStest/actions/workflows/build-ipa.yml)

iPhone hardware checks for iOS 17 and later. Designed around the standard iPhone 14. SwiftUI, UIKit, Core Motion, AVFoundation, Metal, Core Haptics, Local Authentication, Network, Core Bluetooth, Core Location and MetricKit. No third-party packages.

## Get an IPA

1. Open [Build AtomCheck IPA](https://github.com/idkhhhloud/iOStest/actions/workflows/build-ipa.yml) and select a successful run for the desired commit.
2. Download **AtomCheck-unsigned.ipa** under Artifacts while signed in to GitHub. The file is already packaged for signing. The run summary contains its SHA-256 checksum.
3. Sign the IPA with an authorized signing identity and compatible provisioning profile before installing on a real device. Keep certificates, profiles and private keys off GitHub.

Every push or PR to main runs the workflow. **Run workflow** also builds the selected branch on demand. Artifacts expire after 14 days. Builds use the GitHub macOS 15 Intel pool, prefer Xcode 16.4 and target generic arm64 iOS devices. CI validates the property lists, executable, absent signature and provisioning profile, payload layout and ZIP integrity. It gates upload on simulator XCTest. No signing secrets are needed.

For local development, open the committed AtomCheck.xcodeproj and choose the shared AtomCheck scheme. Use Product → Test with an iPhone simulator. Device builds from Xcode require your own development team. A simulator cannot establish hardware health.

## On-device acceptance checklist

Start a **full check** to go through each untested item, or use **Tests** to repeat any check. Pause leaves the current item unrecorded. A pass or fail reflects a user-confirmed observation. A suggestion describes a narrow measurement, such as receiving samples. Skips count toward progress. Reports → Start new session preserves prior results.

| Module | Verify on a real phone |
| --- | --- |
| Display | Step through six solid colors and gradients. Hold to exit full screen. Compare HDR and SDR strips. Confirm brightness restoration and frame intervals. |
| Touch | Swipe across cells, try five simultaneous touches and rotate. System gestures, the cutout and the exit control limit edge coverage. |
| Motion | Tilt, rotate, change elevation and test near/far transitions. Compare compass behavior away from accessories. |
| Cameras | Preview and capture on all three lenses. Try supported focus/exposure modes, flash and torch. Confirm torch stops on exit. |
| Audio | Begin at low volume. Compare channel, phase and receiver routing, then monitor and replay microphone samples. Disconnect an accessory during playback. |
| Haptics | Compare pulses and presets, test volume changes and manually confirm silent switch and rotation. |
| Authentication | Try cancellation, authentication and unavailable biometrics. Owner authentication can use Face ID or passcode. |
| Connectivity | Change Wi-Fi/cellular paths, initiate HTTPS timing, scan for BLE advertisements and check location accuracy outdoors. |
| Performance | Run bounded CPU, GPU, memory and storage checks separately. Stop early and background the app. MetricKit may take a day or more. |
| Device | Confirm model and display information. Connect power, disconnect and toggle Low Power Mode. |

Also deny and re-enable permissions, interrupt a test with a call, relaunch after a saved result, review the JSON and PDF, and test session deletion. See **Info → Sandboxed by iOS** for limitations. These checks cannot certify physical hardware or replace calibrated instruments.

## Privacy and capabilities

History lives in Application Support on this phone. There is no account or analytics service. The HTTPS check sends five HEAD requests to www.apple.com only when invoked. Bluetooth names, raw coordinates, media, tag contents and storage capacity are excluded from reports. Shared exports include model, OS, timestamps, status and selected measurements. Review before sharing.

The standard IPA has no app-specific entitlements. NFC is marked unavailable. The optional NDEF reader code is conditionally compiled with ATOMCHECK_NFC only for a separately provisioned target with Apple's Near Field Communication Tag Reading capability and a matching entitlement. An enterprise certificate alone does not grant it. Do not enable that flag in the unsigned workflow.
