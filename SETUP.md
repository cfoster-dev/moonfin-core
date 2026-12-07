# Gwyn (ANNWN Moonfin Fork) — Build & Sideload Setup

- **Fork:** `cfoster-dev/moonfin-core` (branch `annwn/main`)
- **Upstream:** `Moonfin-Client/Moonfin-Core` (branched from `upstream/main` at `cd7e86da1`)
- **Bundle ID:** `com.annwn.gwyn` (TopShelf: `com.annwn.gwyn.topshelf`)
- **Display Name:** `Gwyn`
- **Signing Apple ID:** `christopher.foster86@icloud.com` (free personal team; credentials never stored in repo)

## Pinned Toolchain (`brigid`, Mac M4, macOS 27.0)

- **Flutter (iOS/tests):** `3.47.9` (`~/flutter`)
- **flutter-tvos:** `v3.47.9-tvos.1.11.5` (`~/flutter-tvos`)
- **Xcode:** `27.2` (`Build version 27B52`, `/Applications/Xcode-27.2.0.app/Contents/Developer`)
  - iOS SDK: `iphoneos27.2`
  - tvOS SDK: `appletvos27.2`
- **CocoaPods:** `1.17.0` (`/opt/homebrew/bin/pod`)

## Local Signing Config (gitignored on `brigid`)

- `ios/Flutter/Local.xcconfig`: sets `MOONFIN_BUNDLE_IDENTIFIER = com.annwn.gwyn`, `MOONFIN_BUNDLE_DISPLAY_NAME = Gwyn`, `MOONFIN_ENTITLEMENTS = Runner/RunnerSideload.entitlements`, and empty widget app group for free sideloading.
- `build-ios.private.env`: sets `IOS_CODESIGN="0"`, `IOS_CORES_MODE="fetch"`, `FLUTTER_BIN="$HOME/flutter/bin/flutter"`.

## Build Commands

- **iOS unsigned IPA** (for SideStore on-device signing):
  ```zsh
  ./build-ios.sh
  # Output: ~/gwyn/Moonfin_iOS_v3.1.1_unsigned.ipa
  ```
- **tvOS unsigned IPA** (for `atvloadly` on `lugh`):
  ```zsh
  flutter-tvos build tvos --release --no-tree-shake-icons --dart-define=MOONFIN_TVOS=true || true
  python3 tvos/scripts/restore_tvos_plugins.py
  (cd tvos && pod install)
  # Stage flutter_assets -> tvos/Flutter/flutter_assets, then xcodebuild -sdk appletvos CODE_SIGNING_ALLOWED=NO
  # Output: ~/gwyn/Gwyn_tvOS_v3.1.1_unsigned.ipa
  ```

## Distribution & Auto-Refresh ($0 Forever)

- **iPhone / iPad:** **SideStore** (on-device 7-day auto-refresh over StosVPN/WireGuard; no Mac needed after initial install).
- **Apple TV:** **atvloadly** on `lugh` under Docker Compose (`mem_limit` capped, auto-refresh enabled).
