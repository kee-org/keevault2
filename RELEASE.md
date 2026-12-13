# Release procedures

**These instructions only work for luckyrat.**

## Before any of the below tasks

(For new client machines) check that ~/keystore-kv-play.jks exists
cd android
Set env variables by executing the code in the "Setup Env" field of these entries:
1. "Google Play Console API"
2. "Android kv-play keystore"

## Release to "internal" testing group

```
flutter build appbundle --dart-define KEEVAULT_STAGE=prod --dart-define KEEVAULT_CHANNEL=play --dart-define IAP_GOOGLE_PLAY=yes
bundle exec fastlane internal
```

## Promote latest "internal" release to "alpha" testing group

Create <=500 characters of release notes: android/fastlane/metadata/android/en-GB/changelogs/<release number>.txt

bundle exec fastlane alpha

## Promote latest "alpha" release to "beta" testing group

bundle exec fastlane beta

## Updating screenshots

The plan is `MARKETING_SCREENSHOTS_PLAN.md` in the private `kee-marketing` repository (next to this one). Store images are made in three steps, all run locally (no CI needed):

1. **Raw captures** of the real UI, from the marketing demo vault (`kee-marketing/demo_data.json`, next to this repository,
   or `MARKETING_DEMO_DATA`):
   - Most scenes are rendered in-process for every target:
     `fvm flutter test --tags marketing --run-skipped test/marketing` writes `build/marketing/raw/kee-vault/<target>/<scene>.png`
     (`--dart-define MARKETING_TARGETS=a,b` / `MARKETING_SCENES=x,y` filter). iOS targets render only on the Mac (SF Pro).
   - Scenes that show the system's own UI (the phone `search` scene with the real keyboard) are native captures, from Patrol, below.
2. **Compositing** (frames, Comfortaa captions, multi-device images) in the private `kee-marketing` repository:
   `npm run fetch-raw && npm run build -- --route google-play` (see its README).
3. **Upload**: copy the approved images to `android/fastlane/metadata/android/en-GB/images/` and run
   `bundle exec fastlane screenshots_only`; the App Store via `deliver` (Route B of the plan).

### Patrol scenes (Android emulator)

One-time setup: `dart pub global activate patrol_cli 4.10.0`, and a dedicated emulator (never a development one: Patrol
uninstalls the app and its data):

```
~/Android/Sdk/cmdline-tools/latest/bin/avdmanager create avd -n kv_marketing_phone \
  -k "system-images;android-34;google_apis_playstore;x86_64" -d pixel_7
```

Patrol stays commented out in `pubspec.yaml` (`#patrol: ^4.12.0`) because https://github.com/leancodepl/patrol/issues/681 is
still open, and so does its Android host test (`MainActivityTest.java`). `tool/marketing/patrol.sh run` switches both on for one
run and restores them and `pubspec.lock` afterwards, even if the run fails. It also uses FVM's Flutter
(`PATROL_FLUTTER_COMMAND`) and passes `--no-label`. `tool/marketing/check_patrol_disabled.sh` fails if Patrol was left on.

The emulator and the build use a lot of memory, so run each in a capped scope, one at a time:

```
systemd-run --user --scope -p MemoryMax=9G -p MemorySwapMax=0 --quiet \
  ~/Android/Sdk/emulator/emulator -avd kv_marketing_phone -no-window -no-audio -no-boot-anim -no-snapshot-save \
  -memory 2048 -gpu swiftshader_indirect &
adb wait-for-device
until [ "$(adb shell getprop sys.boot_completed | tr -d '\r')" = 1 ]; do sleep 3; done
sleep 20  # System UI ignores the demo commands below if they come too soon after boot
# Status bar as in the rendered images: 9:41, full battery and signal, no notifications
adb shell settings put global sysui_demo_allowed 1
adb shell am broadcast -a com.android.systemui.demo -e command enter
adb shell am broadcast -a com.android.systemui.demo -e command clock -e hhmm 0941
adb shell am broadcast -a com.android.systemui.demo -e command battery -e level 100 -e plugged false
adb shell am broadcast -a com.android.systemui.demo -e command network -e wifi show -e level 4 -e fully true
adb shell am broadcast -a com.android.systemui.demo -e command network -e mobile show -e level 4 -e datatype none -e fully true
adb shell am broadcast -a com.android.systemui.demo -e command notifications -e visible false

systemd-run --user --scope -p MemoryMax=16G -p MemorySwapMax=0 --quiet --setenv=PATH="$PATH" --working-directory="$PWD" \
  tool/marketing/patrol.sh run integration_test/marketing_test.dart -d emulator-5554
```

Screenshots go to `integration_test/screenshots` (named after the scene ids), and Patrol empties that folder at the start of
every run, so copy them out straight away. Add `--record-video` for one video per scene (`integration_test/videos`). 
Afterwards: `(cd android && ./gradlew --stop)`, `adb emu kill`. If a run was killed while building, delete the stale
`kernel_blob.bin` copies under `build/app` before the next one.

Patrol 4 takes native screenshots on Android (and web) only. On iOS `takeNativeScreenshot` does nothing until Patrol 5 is
released, so the iOS native scenes use the simulator script below instead.

### iOS (on the Mac)

The iOS targets need the Mac: they are drawn with the system's San Francisco font, which is never copied elsewhere.

```
# Rendered scenes, iPhone 6.9" and iPad 13"
fvm flutter test --tags marketing --run-skipped test/marketing --dart-define MARKETING_TARGETS=iphone_6_9,ipad_13
# Native scenes on the simulator (the iPhone search scene with iOS's keyboard)
tool/marketing/ios_native.sh
```

`tool/marketing/ios_native.sh` uses a dedicated simulator, `kv_marketing_iphone` (iPhone 17 Pro Max, 1320x2868), which it
creates on the first run with the newest installed iOS runtime that supports it. It boots it headless (so iOS shows its
own keyboard), sets the status bar to 9:41 and the appearance to dark, reinstalls the app, and runs
`integration_test/marketing_ios_test.dart` with plain `integration_test` (no Patrol). The test asks for each screenshot
through a file, and the script takes it with `xcrun simctl io <device> screenshot`, into
`build/marketing/raw/kee-vault/iphone_6_9/`. `integration_test` is added to `dev_dependencies` for the run only:
`pubspec.yaml`, `pubspec.lock` and `ios/Podfile.lock` are restored afterwards, even if the run fails.
`tool/marketing/ios_native.sh shutdown` stops the simulator.

**App Store upload** (Route B): after the images are approved in kee-marketing (`out/app-store/`),
`tool/marketing/publish.sh app-store` copies them to `ios/fastlane/screenshots/en-GB/` (removing the old ones), and
`cd ios && bundle exec fastlane ios screenshots_only` uploads them with `deliver`: screenshots only, replacing every
screenshot in the en-GB listing (the old 5.5", 6.5" and 12.9" sets too). It needs the App Store Connect API key in the
environment (`APP_STORE_CONNECT_API_KEY_KEY_ID`, `_ISSUER_ID`, `_KEY` as base64), and an App Store version that can still be edited.

## Devices for native captures

Almost every raw capture is **rendered**: `flutter test` draws the app's own widgets at each store's size, with no device
involved. The sizes are in `test/marketing/targets.dart`, so no emulator or simulator is needed for them.

A **native** capture is a screenshot of the whole screen of a running emulator or simulator. It is only needed where an image
shows something that the operating system draws and the app does not: the on-screen keyboard, or iOS's own AutoFill screens.

| Capture | Device | Needed because |
|---|---|---|
| `android_phone/search` | AVD `kv_marketing_phone`: Pixel 7, 1080x2400, API 34 (Patrol) | Keyboard |
| `iphone_6_9/search` | Simulator `kv_marketing_iphone`: iPhone 17 Pro Max, 1320x2868 (`tool/marketing/ios_native.sh`) | Keyboard |

No Android tablet or iPad is needed: the tablet sets are all rendered, and their `search` has no keyboard. iOS has no
`autofill` capture: the App Store's fifth image shows Settings alone (iOS's AutoFill list is the system's and the
extension's native UI, and needs AutoFill switched on by hand in the simulator's Settings). The App Store scales the 6.9" and 13" images
down for smaller devices, so there are no 5.5", 6.5" or 12.9" sets any more.


# Renewing Apple certificates

* Might cause TestFlight builds to become invalidated?

```
cd ios
bundle exec fastlane match nuke development
bundle exec fastlane match nuke distribution
bundle exec fastlane generate_new_certificates
bundle exec fastlane iapdevcert
```

`bundle exec fastlane certificates` on any other mac devices to get the latest certs that were just generated.

## Web build

```
tool/build_web.sh dev|beta|prod
```

This runs `flutter build web --wasm --release --no-web-resources-cdn` for the stage and then `tool/generate_sw.dart`, which
moves everything except `index.html`, `manifest.json`, `version.json` and `sw.js` into `build/web/b/<build id>/` (so no file name is ever reused
between builds: see `web_hosting/README.md`), writes `build/web/sw.js` (hash-verified precache list), applies the stage suffix to the manifest and fails if what one browser
stores (the shared files plus the largest compiled program and renderer) is over `PRECACHE_BUDGET_BYTES` (default 22000000). Test the result with `tool/e2e_web` (see its README). Hosting, the
Lambda@Edge headers, cut-over and rollback are in `web_hosting/README.md`.

The dev stage is not hosted. Develop at `https://app-dev.kee.pm:8087` with `tool/dev_web.sh`, and serve a dev release build there with
`node tool/e2e_web/server.js --dev-local build/web` (both use the certificate from `tool/dev_cert/dev_cert.sh`, or `KEEVAULT_DEV_CERT` and `KEEVAULT_DEV_KEY`).

## Desktop builds

```
tool/build_desktop.sh linux|windows|macos dev|beta|prod
```

Run it on the matching operating system. It gives the native build and the Dart code the same stage identity (application id,
product name, window title) and cleans the native build directory when the stage changes. `tool/e2e_linux/run.sh` runs a
built Linux bundle on a private Xvfb (see the script header). Updates of desktop builds are manual until signing (Q7) is
sorted out; MSIX App Installer/winget, Sparkle 2 and Flathub come after that.

On Windows, run it from Git Bash with Visual Studio 2022 (Desktop development with C++) installed. It also writes
`build/kee-vault-windows-<stage>.zip` and `build/kee-vault-<stage>.msix` (**unsigned** unless `MSIX_CERTIFICATE_PATH` and
`MSIX_CERTIFICATE_PASSWORD` name a certificate that you own; skip with `NO_PACKAGE=1`). Never trust the test certificate that ships
inside the `msix` package.

On macOS the same script prints `lipo -info` for the app and its frameworks (Apple Silicon only) and the signature summary. It needs
Xcode 26 and CocoaPods; M3 builds are signed with the Apple development team (`DEVELOPMENT_TEAM` in the project); Developer ID signing and
notarisation come later.

On Linux the build unsets `JAVA_HOME` (no JDK is needed; a JDK would only add an unused `libdartjni.so`). Flatpak files for each stage are generated by
`dart run tool/flatpak/generate.dart` into `flatpak/`; the application id base is in `flatpak/app_id.txt` and is provisional.

## Web deploy and the cut-over runbook

**Tags.** The existing Android and iOS release workflows start for a published release whose tag has no `_` or ends in their own suffix (`_android`,
`_ios`...). Web and desktop add suffixes in the same way, so a web release never starts a mobile release: `..._web` deploys **beta**, `..._web_prod` deploys
**production**, and the reserved desktop suffixes are `_windows`, `_macos` and `_linux`. `flutter_release_web.yml` can also be started by hand with a stage input.
There is no dev deploy: the dev stage is served locally only (see above).

**Workflow.** `.github/workflows/flutter_release_web.yml` analyses, tests and builds (`tool/build_web.sh <stage>`, including the precache size budget) and then, in the
GitHub environment `web-beta` or `web-prod`, uploads to S3 (every file except the entry points first, then `flutter_bootstrap.js`, `manifest.json`, `version.json`,
`index.html` and finally `sw.js`, because the service worker verifies the whole new version before it activates) and invalidates CloudFront. Configure:
- Environment **required reviewers** on `web-beta` and `web-prod`: their approval is the manual approval.
- AWS access by OpenID Connect (no stored keys): an IAM role that trusts the repository's `environment:web-<stage>` subject.
- Environment variables: The header of the workflow documents each of them.
- The Lambda@Edge response function (CSP, COOP/COEP, cache rules) and CORS are set up outside the workflow (`web_hosting/README.md`).

## Desktop releases

Desktop builds come from `tool/build_desktop.sh` (above); CI builds unsigned test artifacts for Windows (zip and unsigned MSIX), macOS (not signed) and Linux (tarball and an experimental Flatpak).
**`flutter_release_desktop.yml` is deliberately not written yet**: signing, notarisation, store/Flathub submission and the update channels (MSIX App Installer and winget, Sparkle 2,
Flathub) all depend on it, and a half-working release workflow would be worse than none. Until then internal testers install the CI artifacts. When it is written it triggers on
releases tagged `_windows`, `_macos` and `_linux`, in the same way as the web one.

