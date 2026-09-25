#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

: "${RUNNER_TEMP:?Run this script on the GitHub macOS runner}"
: "${APPLE_TEAM_ID:?Configure the APPLE_TEAM_ID environment variable}"
: "${APP_VERSION:?App version is required}"
: "${BUILD_NUMBER:?Build number is required}"
: "${APPLE_CERT_P12:?Missing distribution certificate secret}"
: "${APPLE_CERT_PASSWORD:?Missing certificate password secret}"
: "${APPLE_PROVISIONING_PROFILE:?Missing App Store provisioning profile secret}"
# The watch app's profile comes from a secret or, by default, from the API key.
if [[ "${UPLOAD_TESTFLIGHT:-false}" == true || -z "${APPLE_WATCH_PROVISIONING_PROFILE:-}" ]]; then
  : "${APPLE_API_KEY:?Missing App Store Connect key ID}"
  : "${APPLE_API_ISSUER:?Missing App Store Connect issuer ID}"
  : "${APPLE_API_KEY_P8:?Missing App Store Connect private key}"
  [[ "$APPLE_API_KEY" =~ ^[A-Z0-9]{10}$ ]] || { echo 'Invalid ASC key ID' >&2; exit 1; }
fi

umask 077
signing_dir=$(mktemp -d "$RUNNER_TEMP/liftcycle-signing.XXXXXX")
keychain_path="$signing_dir/signing.keychain-db"
keychain_password=$(openssl rand -hex 32)
profile_path=''
watch_profile_path=''
cleanup() {
  security delete-keychain "$keychain_path" >/dev/null 2>&1 || true
  if [[ -n "$profile_path" ]]; then rm -f "$profile_path"; fi
  if [[ -n "$watch_profile_path" ]]; then rm -f "$watch_profile_path"; fi
  rm -rf "$signing_dir"
}
trap cleanup EXIT
export SIGNING_DIR="$signing_dir"
python3 - <<'PY'
import base64, os, pathlib
root = pathlib.Path(os.environ['SIGNING_DIR'])
for secret, filename in [('APPLE_CERT_P12', 'distribution.p12'),
                         ('APPLE_PROVISIONING_PROFILE', 'profile.mobileprovision')]:
    root.joinpath(filename).write_bytes(base64.b64decode(''.join(os.environ[secret].split()), validate=True))
PY
security cms -D -i "$signing_dir/profile.mobileprovision" > "$signing_dir/profile.plist"

# Apple Watch app: its own App Store profile, signed with the same certificate.
if [[ -n "${APPLE_WATCH_PROVISIONING_PROFILE:-}" ]]; then
  printf '%s' "$APPLE_WATCH_PROVISIONING_PROFILE" | tr -d '[:space:]' | base64 -D > "$signing_dir/watch.mobileprovision"
else
  # Homebrew's Python refuses global installs (PEP 668): use a throwaway venv.
  python3 -m venv "$signing_dir/venv"
  "$signing_dir/venv/bin/python" -m pip install --quiet --disable-pip-version-check pyjwt cryptography
  cert_serial=$(openssl pkcs12 -in "$signing_dir/distribution.p12" -passin env:APPLE_CERT_PASSWORD -nokeys 2>/dev/null \
    | openssl x509 -noout -serial | cut -d= -f2)
  [[ -n "$cert_serial" ]] || { echo 'Could not read the distribution certificate serial' >&2; exit 1; }
  "$signing_dir/venv/bin/python" scripts/ensure_watch_profile.py "$cert_serial" "$signing_dir/watch.mobileprovision"
fi
security cms -D -i "$signing_dir/watch.mobileprovision" > "$signing_dir/watch.plist"
export WATCH_PROFILE_PLIST="$signing_dir/watch.plist"

profile_uuid=$(python3 scripts/prepare_ios_signing.py "$signing_dir/profile.plist" "$signing_dir/ExportOptions.plist")
profile_dir="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
mkdir -p "$profile_dir"
profile_path="$profile_dir/$profile_uuid.mobileprovision"
cp "$signing_dir/profile.mobileprovision" "$profile_path"
watch_uuid=$(/usr/libexec/PlistBuddy -c 'Print :UUID' "$signing_dir/watch.plist")
watch_profile_path="$profile_dir/$watch_uuid.mobileprovision"
cp "$signing_dir/watch.mobileprovision" "$watch_profile_path"
security create-keychain -p "$keychain_password" "$keychain_path"
security set-keychain-settings -lut 21600 "$keychain_path"
security unlock-keychain -p "$keychain_password" "$keychain_path"
security import "$signing_dir/distribution.p12" -P "$APPLE_CERT_PASSWORD" -A -t cert -f pkcs12 -k "$keychain_path"
security set-key-partition-list -S apple-tool:,apple:,codesign: -k "$keychain_password" "$keychain_path" >/dev/null
security list-keychains -d user -s "$keychain_path" "$HOME/Library/Keychains/login.keychain-db"

xcodebuild -version
flutter pub get
flutter build ipa --release --build-name "$APP_VERSION" --build-number "$BUILD_NUMBER" \
  --export-options-plist "$signing_dir/ExportOptions.plist"
# Flutter can finish successfully even when Xcode IPA export fails.
shopt -s nullglob
ipas=(build/ios/ipa/*.ipa)
[[ ${#ipas[@]} -eq 1 ]] || { echo 'Expected exactly one exported IPA' >&2; exit 1; }
if [[ "${UPLOAD_TESTFLIGHT:-false}" == true ]]; then
  mkdir -p "$signing_dir/private_keys"
  printf '%s' "$APPLE_API_KEY_P8" > "$signing_dir/private_keys/AuthKey_$APPLE_API_KEY.p8"
  ipa_path="$PWD/${ipas[0]}"
  # altool searches ./private_keys for the API key. It never enters an artifact.
  (cd "$signing_dir" && xcrun altool --upload-app -f "$ipa_path" -t ios \
    --apiKey "$APPLE_API_KEY" --apiIssuer "$APPLE_API_ISSUER")
  printf 'Uploaded %s (%s) to App Store Connect. Apple processing and tester assignment follow in TestFlight.\n' \
    "$APP_VERSION" "$BUILD_NUMBER" >> "$GITHUB_STEP_SUMMARY"
else
  printf 'Built signed IPA %s (%s). Upload was disabled.\n' "$APP_VERSION" "$BUILD_NUMBER" >> "$GITHUB_STEP_SUMMARY"
fi
