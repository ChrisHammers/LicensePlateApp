# Firebase and local configuration setup

Private config files are **gitignored**. Copy the committed `.example.plist` templates, then replace placeholders with values from the Firebase Console. **Do not commit** real API keys or `GoogleService-Info*.plist` files.

## Firebase projects

| Build | Plist file | Firebase `PROJECT_ID` |
|-------|------------|------------------------|
| Debug | `LicensePlateApp/GoogleService-Info-Debug.plist` | `roadtrip-royale-dev-d2652` |
| Release / TestFlight | `LicensePlateApp/GoogleService-Info-Release.plist` | `roadtrip-royale-b694d` |

The bare id `roadtrip-royale` (no suffix) is **not** valid for Release builds.

## First-time setup

1. Copy examples (from `LicensePlateAppiOS/`):

   ```bash
   cp LicensePlateApp/GoogleService-Info-Debug.example.plist LicensePlateApp/GoogleService-Info-Debug.plist
   cp LicensePlateApp/GoogleService-Info-Release.example.plist LicensePlateApp/GoogleService-Info-Release.plist
   ```

2. **Debug:** Firebase Console → project `roadtrip-royale-dev-d2652` → your iOS app → download `GoogleService-Info.plist` and replace `GoogleService-Info-Debug.plist` (or paste keys into the copied file).

3. **Release:** Firebase Console → project `roadtrip-royale-b694d` → your iOS app → download `GoogleService-Info.plist` and save as `GoogleService-Info-Release.plist`. The file must include `CLIENT_ID` (required for Google Sign-In).

4. Optional generic fallback for Debug only: `GoogleService-Info.plist` (dev project), also gitignored.

5. **Simulator App Check debug token** (added 2026-12-17). It was moved out of the shared scheme, because that file is in git. Create `Config/AppCheckDebugToken.local.xcconfig` (gitignored) with one line:

   ```
   APP_CHECK_DEBUG_TOKEN = <token>
   ```

   The token comes from Firebase Console → `roadtrip-royale-dev-d2652` → App Check → Apps → the iOS app → Manage debug tokens. `Config/Debug.xcconfig` (in git, no secret) reads this file, and only the project's **Debug** configuration uses `Debug.xcconfig`. The shared scheme passes `$(APP_CHECK_DEBUG_TOKEN)` to the app as the `AppCheckDebugToken` environment variable. Without the file the setting is empty: the simulator falls back to a random token, and callables answer 403 until that token is registered by hand. Physical devices (DeviceCheck), TestFlight and the App Store (App Attest) don't use it. Copy this file into every new checkout or worktree, like the plists.

## Verify locally

```bash
plutil -extract PROJECT_ID raw LicensePlateApp/GoogleService-Info-Debug.plist
# expect: roadtrip-royale-dev-d2652

plutil -extract PROJECT_ID raw LicensePlateApp/GoogleService-Info-Release.plist
# expect: roadtrip-royale-b694d

plutil -extract CLIENT_ID raw LicensePlateApp/GoogleService-Info-Release.plist
# must succeed (non-empty CLIENT_ID)

plutil -extract REVERSED_CLIENT_ID raw LicensePlateApp/GoogleService-Info-Release.plist
# must succeed, and must equal the Release value of the build setting GOOGLE_REVERSED_CLIENT_ID
```

## Release build enforcement

The Xcode run script **Validate Firebase Release Config** runs on **Release** builds only. It fails the build if:

- `GoogleService-Info-Release.plist` is missing
- `PROJECT_ID` is not `roadtrip-royale-b694d`
- `CLIENT_ID` is missing
- `REVERSED_CLIENT_ID` is missing
- `REVERSED_CLIENT_ID` does not equal the Release value of the build setting `GOOGLE_REVERSED_CLIENT_ID`

Debug builds are not gated by this script.

### Google Sign-In URL scheme (added 2026-12-18)

The Google Sign-In URL scheme in `Info.plist` is `$(GOOGLE_REVERSED_CLIENT_ID)`, a build setting set per configuration on the `LicensePlateApp` target (Debug: the dev project's reversed client id; Release: the production project's). It is the same value as `REVERSED_CLIENT_ID` in that configuration's plist. It is not a secret: it ships in the Info.plist of every copy of the app. If a new Release plist comes with a different OAuth client, update the Release value of `GOOGLE_REVERSED_CLIENT_ID` (Build Settings → User-Defined); the check above stops the Release build until the two match. No Firebase app-id (`app-1-…`) scheme is registered.

### Release ships one Google plist (added 2026-12-18)

The Release configuration of the `LicensePlateApp` target excludes `GoogleService-Info*.plist` and `GoogleMaps-Info*.plist` from the build (`EXCLUDED_SOURCE_FILE_NAMES`) and lets back in only `GoogleService-Info-Release.plist` (`INCLUDED_SOURCE_FILE_NAMES`). So a Release build carries no dev Firebase file, no `.example` file, no Maps file and no stray download, even when those files lie in the folder. Debug is unchanged: it still bundles every file of the folder, including the generic fallback.

At runtime, **Release** loads only `GoogleService-Info-Release` (no fallback to the dev generic plist). **Debug** still may fall back to `GoogleService-Info.plist`.

## Firebase CLI (`.firebaserc`)

- Default / dev: `roadtrip-royale-dev-d2652`
- Production alias: `roadtrip-royale-b694d` (`production`, `RTR Prod`)

Example: `firebase use production` before deploying rules/functions to prod.

## Other gitignored config (out of scope here)

- `LicensePlateApp/RevenueCat-Info.plist`
- `LicensePlateApp/GoogleMaps-Info-Debug.plist`, `GoogleMaps-Info-Release.plist`, `GoogleMaps-Info.plist`

## Manual QA checklist

- [ ] Debug run: app uses dev Firebase (`roadtrip-royale-dev-d2652`)
- [ ] Release archive: succeeds only with valid Release plist
- [ ] Release archive: fails with missing plist, wrong `PROJECT_ID`, missing `CLIENT_ID`, missing `REVERSED_CLIENT_ID`, or a `GOOGLE_REVERSED_CLIENT_ID` that does not match it
- [ ] TestFlight build: data and auth hit `roadtrip-royale-b694d`
- [ ] Google Sign-In works on Release
- [ ] App Check (App Attest) and Crashlytics symbols for Release
