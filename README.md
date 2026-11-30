# ATH Workspace

A standalone iOS workspace for iPhone and iPad (iOS 16 or later). It keeps the ATH visual theme, license verification, and local file tools. Open `ATHWorkspace.xcodeproj` and use the shared `ATHWorkspace` scheme. There are no external Swift packages or third-party SDKs.

## What to test

1. Launch into **Files** and import a text file, PDF or supported image from the Files picker (up to 25 MiB per file).
2. Search for and preview the local copy. Delete it and confirm the original remains in Files.
3. On **License**, verify an authorized test key. Test Remember and Forget; restart the app after remembering a key. The app verifies again with the server on startup rather than trusting an old activation. The local workspace is usable without a key.
4. Verify a rejected key, then disconnect and reconnect to test Retry saved key. Turn Remember off and verify: the previous key should be removed even when the request fails.

Files are copied to the app's own Application Support directory and aren't sent to the license service. No cross-app modification, patching, private system APIs, or App Groups entitlement is included in this target. The legacy project is not built from this branch.

## Build and test

```sh
swift test
xcodebuild -project ATHWorkspace.xcodeproj -scheme ATHWorkspace \
  -configuration Release -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO build
```

For distribution, use Xcode's Archive workflow and select the Apple team that owns `com.ath.workspace.ios`. Signing identities, profiles, and API keys are not stored in this repo. This app's intended first distribution is internal TestFlight only.

See [license configuration](API_INTEGRATION.md).
