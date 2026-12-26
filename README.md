# Nazrin

Remote audio player for **iOS**, **Android**, and **Windows** with wide codecs (FFmpeg/mpv), **SMB 2/3**, **FTP**, **FTPS**, **SFTP** and local folders.

UI texts follow the device language: **Spanish** or **English**.

## Features

### Playback and formats

- FLAC, ALAC, Opus, APE, WavPack, DSD and common formats (mpv + FFmpeg).
- Tracker modules through **libopenmpt** (`xm`, `it`, `s3m`, `mod`, …) and chip formats (`vgm`, …) when the bundled FFmpeg build can demux them. Module sample rate is configurable.
- Player views: original artwork or a live **oscilloscope** (stereo master; one scope per channel for modules).
- Format pill (`.xm`, `.flac`, …) in the footer and as placeholder when there is no cover art.
- Queue prefetch cache for the next tracks on remote servers (SMB/FTP/HTTPS), in directory or shuffle order. Required for mobile data; local folders skip it.

### Library

- SMB streaming + FTP range proxy; HTTPS libraries.
- Local folders (iOS uses security-scoped bookmarks).
- Album folder covers (`cover` / `folder` / `front`), album header with total duration, and **Play all** / **Play everything** (album 1 → 2 → 3…).
- Local history: recent plays and *Continue listening*.
- Liked songs and playlists stored only on the device (small SQLite rows, no audio copies). Heart on every track; extra Home sections and navbar tabs.

### Share to Instagram Stories (iOS)

- In *Now Playing*, the 3-line menu has **Share to Stories** and **Options** (player view).
- The card follows the Apple Music look: the cover blurred as 9:16 background plus a card with cover, title and artist. Nothing else from the player is exposed.
- After *Image only* or *With audio*, Nazrin asks whether to keep the cover or use a photo from the library as background (normal or enlarged). The song card stays as the sticker. If the photo cannot be used, the cover background is restored.
- Modules and files without art show the format pill on the card.
- Needs Instagram installed. The Meta App ID lives in `InstagramStoryShare.facebookAppId` (`lib/services/instagram_story_share.dart`).

### UI

- Mini player footer with open transition and shared cover hero.
- Windows desktop shell with left sidebar (Spotify-like) and desktop shortcut.
- Animated title / artist / album on track change.
- Top toast errors (noisy SMB `pollhup` logs filtered).
- **Discord Rich Presence** on desktop.

## Develop

```bash
flutter pub get
flutter run
# Windows:
flutter run -d windows
```

## iOS IPA

GitHub Actions is disabled and is no longer used. Build the **unsigned** IPA on Windows with xcross (SideStore, etc.).

### Windows with xcross (no Mac, no Apple ID)

Requirements: xcross with Swift, LLVM and the Darwin SDK extracted from an `Xcode.xip`, plus `unzip` and `lipo` on `PATH`.

```powershell
# 1. Build libopenmpt for iphoneos arm64 and vendor it into the local plugin
pwsh ios/OpenMPT/build_libopenmpt.ps1

# 2. Unsigned IPA
xcross flutter build --release --ipa
# -> build/xcross-ios/nazrin.ipa
```

Notes:

- libopenmpt is linked through the local SwiftPM plugin `packages/nazrin_openmpt`, because xcross ignores the Runner `OTHER_LDFLAGS`. The vendored sources (`Vendor/`) are generated and git-ignored.
- `dsymutil` may crash on Windows; the build continues without `App.framework.dSYM`.
- Dart on Windows is not long-path aware: if the FFmpeg native-asset hook fails on paths over 260 characters, move the hooks cache to a short path (e.g. a junction from `.dart_tool/hooks_runner`).
- Avoid `xcross auth` with your main Apple ID; the unsigned build does not need it.
