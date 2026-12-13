# Releasing to TestFlight

The `.github/workflows/testflight.yml` workflow runs the Dart, SQL, Edge
Function and Python tests, builds with Flutter 3.38.7 / Xcode 26.6 on macOS 26,
signs an IPA and, when asked to, uploads it to App Store Connect. The IPA and
its dSYMs are kept as artifacts for 14 days. It runs on demand, not on every
push, and never publishes a version on the App Store.

## One-time setup

The App ID and the App Store Connect record use the bundle ID
`com.flutterlab.liftcycle`, with HealthKit enabled. Since 1.8.0 the IPA also
embeds the Apple Watch app (`com.flutterlab.liftcycle.watchkitapp`, see below).

In GitHub → Settings → Environments, create `testflight` and add the variable:

| Variable | Value |
| --- | --- |
| `APPLE_TEAM_ID` | Your Apple Developer team ID |

and these secrets (never commit the files themselves):

| Secret | Value |
| --- | --- |
| `APPLE_CERT_P12` | **Apple Distribution** certificate with its private key, exported as `.p12`, base64-encoded |
| `APPLE_CERT_PASSWORD` | Non-empty password of that `.p12` |
| `APPLE_PROVISIONING_PROFILE` | **App Store Connect** profile for the bundle ID, team and certificate above; base64 of the `.mobileprovision` |
| `APPLE_API_KEY` | Key ID of an App Store Connect team API key |
| `APPLE_API_ISSUER` | Issuer ID of that API key |
| `APPLE_API_KEY_P8` | Full contents of the `.p8`, header and footer included; not base64 |
| `APPLE_WATCH_PROVISIONING_PROFILE` | Optional: base64 App Store profile for the watch app (see below) |

The API key needs access to the app and permission to upload builds (Developer
or above). The certificate and profile are always required to sign the IPA;
the three `APPLE_API_*` secrets are needed to upload, and to fetch the watch
profile when it is not provided.

From a Mac with the files, load them without pasting them anywhere:

```sh
gh secret set APPLE_CERT_P12 --env testflight < <(base64 -i distribution.p12)
gh secret set APPLE_CERT_PASSWORD --env testflight
gh secret set APPLE_PROVISIONING_PROFILE --env testflight < <(base64 -i appstore.mobileprovision)
gh secret set APPLE_API_KEY_P8 --env testflight < AuthKey_KEYID.p8
gh secret set APPLE_API_KEY --env testflight
gh secret set APPLE_API_ISSUER --env testflight
gh variable set APPLE_TEAM_ID --env testflight --body YOUR_TEAM_ID
```

The pipeline checks the team, bundle ID, expiry, profile type and HealthKit
entitlement. It installs the signing identity in a temporary keychain and
deletes it even when the build fails; keys never end up in the artifacts.

## Running a release

1. Apply any pending database migration first (see the README). The workflow
   never touches Supabase, and new clients may depend on new SQL functions.
2. Open Actions → TestFlight → Run workflow. Pick a `MAJOR.MINOR.PATCH` version
   and an integer build number higher than the last upload. `upload=false` (the
   default) only builds the IPA so you can inspect it first.
3. Run again with `upload=true` to send it. A build number can only be used
   once: GitHub's **Re-run** keeps the inputs and Apple rejects duplicates.
4. Wait for Apple's processing in App Store Connect → TestFlight, answer the
   encryption question if asked, and assign the build to a tester group.
   External testers may need Beta App Review.

With the GitHub CLI:

```sh
gh workflow run testflight.yml --ref main \
  -f version=1.8.0 -f build_number=26 -f upload=true
```

Keep `ios/Podfile.lock` up to date when iOS dependencies change; the committed
one comes from the last successful signed build.

## Apple Watch app

The IPA embeds `LiftCycleWatch` (watchOS 10+) in `Runner.app/Watch`. Its App
Store profile is fetched by `scripts/ensure_watch_profile.py` with the
pipeline's API key: it reuses an active "Lift Cycle Watch App Store…" profile
signed with the same certificate, or creates one. If the API key cannot access
Certificates, Identifiers & Profiles, create the profile by hand and store it,
base64-encoded, in `APPLE_WATCH_PROVISIONING_PROFILE`.

Because the watch App ID inherits the app's HealthKit capability, App Store
Connect requires the Health purpose strings in the watch `Info.plist` too, even
though the watch app does not read Health data.

The target is generated with `ruby scripts/add_watch_target.rb` (`xcodeproj`
gem). The script is idempotent and keeps the iOS-only project settings out of
the watch target. The `watch-build.yml` workflow builds without signing to
catch Swift errors that the Linux checks cannot see.

## What can be checked on Linux

```sh
bash -n scripts/testflight.sh
python3 -m unittest discover -s scripts -p 'test_*.py'
make check
```

Real building and signing need the macOS runner and the Apple credentials;
these checks do not prove that an IPA was uploaded.

References: [signing Xcode apps in GitHub Actions](https://docs.github.com/en/actions/how-tos/deploy/deploy-to-third-party-platforms/sign-xcode-applications),
[Flutter iOS release](https://docs.flutter.dev/deployment/ios),
[uploading builds to App Store Connect](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds).
