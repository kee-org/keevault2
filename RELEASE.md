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

We use Patrol integration testing framework to orchestrate navigation through the app to the various places we need to take a screenshot for use in app stores.

0. Build:

BOTH:

Uncomment patrol dependency in pubspec.yaml and run `flutter pub get`

Above is needed until we can leave the dependency in permanently:
https://github.com/leancodepl/patrol/issues/681#issuecomment-1362021165

ios:

```
# seems to be necessary to clean and rebuild in order to swap between integration test support and general development/debugging support
# run project clean from xcode
# CLOSE XCODE
flutter clean
flutter build ios --config-only integration_test/manual_screenshots_test.dart
#cd ios
#pod install --repo-update # not necessary cos flutter build does this already, I think.
#cd ..
```

android:

```
flutter clean
flutter build android --config-only integration_test/manual_screenshots_test.dart
```

1. Check that only one device is present (manually stop and start simulators and unplug physical devices as necessary)

```
patrol devices
```

2. Start the test

```
patrol test --target integration_test/manual_screenshots_test.dart --verbose --no-label
```

3. Clear the system clipboard and check that "enable clipboard sharing" in android extended controls is disabled (it seems to cache the contents of host clipboard even after we wipe it).

```
pbcopy < /dev/null
```

4. Click the screenshot button each time we pause for that operation to happen

5. Go to where the simulators store the screenshots and upload them to whatever we use to convert them into something prettier

6. Export from that online tool and manually upload them to Apple App Store (later run `fastlane deliver init` and then automate this) and put them into the correct fastlane metadata location for Google Play screenshots (and later the automated Apple app store)

## Target screenshot devices / types

* iPhone 5.5" = iPhone SE (3rd gen) 16.4
* iPhone 6.5" = iPhone 14 Plus 16.4
* iPad = iPad Pro 12.9" 16.4
* Android phone = Nexus 6 (16:9) API 33
* Android tablet = Nexus 10 API 31 (do not go higher than this API until Google has enabled a way for us to hide the huge bottom taskbar introduced in API 32)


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

