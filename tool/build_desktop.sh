#!/usr/bin/env bash
# Builds the desktop app for one stage with the stage identity applied consistently (spec 9.2).
#   tool/build_desktop.sh <linux|windows|macos> <dev|beta|prod> [extra flutter build arguments]
# Run it on the matching OS (Windows: Git Bash or WSL cannot run the Visual Studio toolchain, use a Developer prompt and set
# the same variables by hand, see port-status.md).
#
# One variable pair feeds three places so that they cannot disagree:
#  - the native build (CMake / xcconfig) through KEEVAULT_ID_SUFFIX and KEEVAULT_NAME_SUFFIX in the environment,
#  - the Dart code (window title, stage logic) through --dart-define,
#  - the stamp below, which forces a clean native configure when the stage changes.
set -euo pipefail
os="${1:?usage: tool/build_desktop.sh <linux|windows|macos> <dev|beta|prod> [flutter args]}"
stage="${2:?usage: tool/build_desktop.sh <linux|windows|macos> <dev|beta|prod> [flutter args]}"
shift 2
case "$os" in linux|windows|macos) ;; *) echo "unknown platform $os" >&2; exit 64 ;; esac
case "$stage" in
  dev) id_suffix=".dev"; name_suffix=" (dev)" ;;
  beta) id_suffix=".beta"; name_suffix=" (beta)" ;;
  prod) id_suffix=""; name_suffix="" ;;
  *) echo "unknown stage $stage" >&2; exit 64 ;;
esac
export KEEVAULT_ID_SUFFIX="$id_suffix"
export KEEVAULT_NAME_SUFFIX="$name_suffix"
FLUTTER="${FLUTTER:-fvm flutter}"

# The transitive `jni` plugin (pulled in by the Android-only path_provider_android and shared_preferences_android) builds
# libdartjni.so on Linux only if CMake finds a JDK, and links it to that JDK's libjvm.so with an RPATH into the build machine. Nothing on
# desktop ever loads it, so build without a JDK in sight: no libdartjni.so is bundled and no JDK is needed anywhere.
if [ "$os" = "linux" ]; then unset JAVA_HOME; fi

# CMake reads the environment only when it configures, and Xcode build settings are cached in the same way
stamp="build/.desktop-identity-$os"
wanted="$stage|$id_suffix|$name_suffix"
if [ ! -f "$stamp" ] || [ "$(cat "$stamp")" != "$wanted" ]; then
  rm -rf "build/$os"
fi

$FLUTTER build "$os" --release "$@" \
  --dart-define KEEVAULT_STAGE="$stage" \
  --dart-define KEEVAULT_CHANNEL="${KEEVAULT_CHANNEL:-sideload}" \
  --dart-define KEEVAULT_ID_SUFFIX="$id_suffix" \
  --dart-define KEEVAULT_NAME_SUFFIX="$name_suffix"
mkdir -p build
echo "$wanted" > "$stamp"

# macOS: show the architectures of the app and every embedded framework (Apple Silicon only, spec 11.2) and its signature.
if [ "$os" = "macos" ]; then
  for app in build/macos/Build/Products/Release/*.app; do
    echo "== $app"
    for bin in "$app"/Contents/MacOS/*; do lipo -info "$bin"; done
    for fw in "$app"/Contents/Frameworks/*.framework; do
      [ -e "$fw" ] && lipo -info "$fw/Versions/A/$(basename "$fw" .framework)"
    done
    codesign -dvv "$app" 2>&1 | grep -E "Identifier|Authority|TeamIdentifier|Signature" || true
  done
fi

# Windows: a zip of the runner for internal testers, and an MSIX (spec 10.5). Set NO_PACKAGE=1 to skip both.
#  - Without MSIX_CERTIFICATE_PATH (and MSIX_CERTIFICATE_PASSWORD) the MSIX is produced UNSIGNED (--sign-msix false). Never
#    sign with the certificate that ships inside the msix package: its private key is public, so trusting it on a machine
#    would let anyone sign packages that machine accepts. Testers use the runner zip, install the unsigned MSIX with
#    `Add-AppxPackage -AllowUnsigned`, or create their own certificate.
#  - For the unsigned package the publisher is MSIX_UNSIGNED_PUBLISHER (default CN=Kee Vault Unsigned), so its identity can
#    never be mistaken for a properly signed Kee Vault package; with a certificate the publisher from pubspec.yaml is used
#    and must equal the certificate's subject.
#  - Real signing is deferred (Q7).
if [ "$os" = "windows" ] && [ "${NO_PACKAGE:-0}" != "1" ]; then
  release_dir="build/windows/x64/runner/Release"
  zip_name="build/kee-vault-windows-$stage.zip"
  rm -f "$zip_name"
  if command -v zip >/dev/null 2>&1; then
    (cd "$release_dir" && zip -qr "$OLDPWD/$zip_name" .)
  else
    powershell.exe -NoProfile -Command "Compress-Archive -Path '$release_dir/*' -DestinationPath '$zip_name' -Force"
  fi
  echo "Runner zip: $zip_name"

  msix_args=(--build-windows false --display-name "Kee Vault$name_suffix" --identity-name "com.keevault.keevault$id_suffix"
    --output-path build --output-name "kee-vault-$stage")
  if [ -n "${MSIX_CERTIFICATE_PATH:-}" ]; then
    msix_args+=(--sign-msix true --certificate-path "$MSIX_CERTIFICATE_PATH"
      --certificate-password "${MSIX_CERTIFICATE_PASSWORD:-}")
    signed=yes
  else
    msix_args+=(--sign-msix false --publisher "${MSIX_UNSIGNED_PUBLISHER:-CN=Kee Vault Unsigned}")
    signed=no
  fi
  ${DART:-fvm dart} run msix:create "${msix_args[@]}"
  if [ "$signed" = "yes" ]; then
    echo "MSIX (signed with $MSIX_CERTIFICATE_PATH): build/kee-vault-$stage.msix"
  else
    echo "MSIX: build/kee-vault-$stage.msix is UNSIGNED. It will not install normally"
    echo "(runner zip, Add-AppxPackage -AllowUnsigned, or MSIX_CERTIFICATE_PATH with your own certificate)."
  fi
fi
