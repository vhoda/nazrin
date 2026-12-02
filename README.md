# Nazrin

Remote audio player for **iOS** and **Android** with wide codecs (FFmpeg/mpv) and **SMB 2/3**, **FTP**, **FTPS**, **SFTP**.

UI texts follow the device language: **Spanish** or **English**.

## Features

- FLAC, ALAC, Opus, APE, WavPack, DSD and common formats
- Tracker / OpenMPT extensions in the browser (`xm`, `it`, `s3m`, `mod`, …) and chip formats (`vgm`, …) when the bundled FFmpeg build can demux them
- SMB streaming + FTP range proxy
- Queue prefetch cache for the next tracks (mobile-friendly)
- Mini player footer with open transition
- Animated title / artist / album on track change
- Top toast errors (noisy SMB `pollhup` logs filtered)
- Local history ready for a future Wrapped

## Develop

```bash
flutter pub get
flutter run
```

## IPA for SideStore

Push to `main`/`master` or run the **iOS IPA** workflow, download the artifact, install with SideStore.
