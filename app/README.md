<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# Palinsestra – the app (Flutter)

To install and use it: [guides](../docs/guide/README.md). Here are the notes for developers.

App for Linux, Windows and macOS, plus the `android/` (built, never started on a device) and `ios/` (never built) projects: channel list in groups, libmpv player (media_kit) with safe failover among the variants of the same channel, EPG guide, recordings, editor, VPN. What it does is listed in the project's [README](../README.md).

## Layout

- `lib/src/services.dart`: databases (`LibraryStore`, `EpgStore` in the data folder), `PlaylistLoader`, `RefreshScheduler`, `EpgScheduler`, keychain.
- `lib/src/library_controller.dart`: state of the library for the interface (chosen group, search, errors, adding/removing playlists). The `url-tvg` guides of the playlists become EPG sources (credentials kept apart, never in the database).
- `lib/src/playback.dart`: `PlaybackController` (what is being watched, failover) on top of the `PlaybackEngine` interface; `media_kit_engine.dart` is the real engine (`hwdec=auto-safe`).
- `lib/src/ui/`: main page (groups · channels · video), playlist windows.
- `lib/src/android_wltv.dart`: WorldLiveTV on Android. The Python sidecar runs inside the app with Chaquopy (Python 3.11); on the computer it is a separate process. In both cases the interface sees a `WltvCatalog`.

Shortcuts: `F` or double click on the video = video only, `Esc` = leave, `PgUp`/`PgDn` = previous/next channel.

## Development

```bash
tools/bootstrap.sh --flutter   # installs Flutter 3.50 in /opt/flutter (once)
tools/check.sh app             # format + analysis + tests
cd app && flutter run -d linux # or windows / macos
```

Linux: `clang cmake ninja-build pkg-config libgtk-3-dev libmpv-dev libsecret-1-dev` are needed (and a running Secret Service, GNOME Keyring or KWallet). Windows: Visual Studio's C++ ATL component. The native dependencies (SQLite and mimalloc included, libmpv for Windows/macOS/iOS/Android downloaded while building) are described in
[`third_party/`](../third_party/README.md); on macOS run `tools/deps.sh install macos` first (after `flutter pub get`).

To distribute a build, add the licence notices next to the executable (CI already does it): `dart tool/notices.dart linux build/linux/x64/release/bundle` (or `windows`/`macos` with their folder).

## Current limits

- Credentials in the system keychain (`KeychainVault`); without a keychain (Linux without a Secret Service) they stay only in memory, with a notice.
- Android: building needs Python 3.11 and `tools/android.sh`; never started on a real device.
- What is missing and what has not been tried: `TODO.md` and the table in the [README](../README.md#-what-has-been-tried).
