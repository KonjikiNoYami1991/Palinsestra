<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# Native dependencies

The **sources** (SQLite, mimalloc) and three components with a permissive licence (WebView2, mpegts.js, hls.js) are in the repository. The programs **already built by others** (`media_kit/`, `libmpv/`, `webos/`, `python/`) are not: the build downloads them from their original sites, checks the sha256 and keeps them here, where git ignores them. That way we do not redistribute other people's binaries. The network is needed only
the first time. The list with hashes and original URLs is [`deps.tsv`](deps.tsv); the script is [`tools/deps.sh`](../tools/deps.sh).

| Folder | What | Version | Licence | Used by |
|---|---|---|---|---|
| `sqlite/` | SQLite, "amalgamation" source | 3.55.0 | public domain | `package:sqlite3` (`source: source` in the `pubspec.yaml`s): all the packages, the app and the server |
| `mimalloc/` | memory allocator, source | 2.1.2 | MIT | Linux build of the app (`media_kit_libs_linux` 1.2.1) |
| `media_kit/windows/` | prebuilt libmpv + ANGLE | 2023-09-24 / 1.0.1 | see below | Windows build (`media_kit_libs_windows_video` 1.0.11) |
| `libmpv/windows/` | complete libmpv, the one that goes in the package | 2026-11-08 (mpv 0.42.0-5-g55d3feb45c) | GPL-3.0, see below | Windows build (`app/windows/CMakeLists.txt`) |
| `media_kit/macos/` | complete libmpv xcframework (universal, "encodersgpl" version) | 0.6.0 | see below | macOS build (`media_kit_libs_macos_video` 1.1.4) |
| `media_kit/ios/` | libmpv xcframework (device + simulator) | 0.6.0 | see below | iOS build (`media_kit_libs_ios_video` 1.1.4) |
| `media_kit/android/` | libmpv for arm64, armv7, x86_64, x86 | 1.1.7 | see below | Android build (`media_kit_libs_android_video` 1.3.8) |
| `webview2/` | WebView2 headers and loader (the engine is Windows' own) | 1.0.4443.33 | BSD-3-Clause | Windows build, protected channels (`app/windows/runner/drm_view.cpp`) |
| `mpegts/` | mpegts.js, MPEG-TS player for the browser | 1.8.2 | Apache-2.0 (it has es6-promise inside, MIT) | the server's `/tv` page; after an update `dart tools/embed_tv.dart` |
| `hls/` | hls.js, HLS player for the browser | 1.7.5 | Apache-2.0 | the server's page for watching; only the `sourceMappingURL` line removed; after an update `dart tools/embed_tv.dart` |
| (in `app/assets/drm/`) | Shaka Player, player for DASH and protected channels | that of the folder | Apache-2.0 | app (protected channels) and the server's pages (DASH): a single copy, after an update `dart tools/embed_tv.dart` |
| `webos/` | Python for the LG TV (python-build-standalone, armv7 gnueabi) plus the modules of `python/`; `tv/webos/python.js` puts only what is needed in the ipk | 3.12.16 (15/12/2026) | Python PSF-2.0, with OpenSSL Apache-2.0, SQLite public domain, expat and libffi MIT, bzip2, xz 0BSD, zlib; requests Apache-2.0, urllib3 and charset-normalizer MIT, idna BSD-3-Clause, certifi MPL-2.0: texts in `service/licenses` in the ipk | LG TV ipk, WorldLiveTV component |
| `python/` | Python for the ready-made packages for computers (python-build-standalone: Linux x64, Windows x64, macOS for Apple chips and Intel, joined into one) and, for every Python, `requests`, `urllib3`, `idna`, `charset-normalizer` and `certifi`; `tools/python.sh` puts only what is needed in the packages, without Microsoft's `vcruntime140*.dll` | 3.12.16 (15/12/2026), requests 2.34.2 | the same as `webos/`: in the list of `app/lib/src/license_data.dart` and in `THIRD_PARTY_NOTICES.txt` | `app.yml` packages, WorldLiveTV component |
| (not in a folder) | Python for Android with Chaquopy, plus `requests` and its dependencies: Gradle downloads them from Maven Central and PyPI while building | Chaquopy 17.2.0, Python 3.11 | Chaquopy MIT, Python PSF-2.0, requests Apache-2.0 | Android APK, WorldLiveTV component (`app/android/app/build.gradle.kts`) |

On Linux libmpv is not included: the system's is used (`libmpv-dev`).

## Why libmpv builds other than media_kit's
The libmpv builds chosen by media_kit for Windows and macOS have only the `overlay` and `equalizer` filters and no muxer: no levelled volume (`dynaudnorm`), no upmix (`pan`), no direct Dolby/DTS (`spdif`; on Windows asking for it blocked playback). In their place:
- **macOS**: same version (0.6.0, mpv 0.36, FFmpeg 6.0) and same author, in the "encodersgpl" variant, with all the filters and muxers. `tools/deps.sh install macos` puts it where media_kit's Makefile looks for its own.
- **Windows**: shinchiro's build (the base of media_kit's). Since 31/12/2026 the one of 8/11/2026 (FFmpeg N-128607): with the earlier one (`mpv-dev-x86_64-20240114-git-bd35dc8`, sha256 `e410207abf4f0d67acf871952fb2090a01714f639358e396864d06705834c13e`) the Pluto channels did not start. If the new one gives problems we go back to this one, never to one earlier than 9/1/2024: FFmpeg was built with
  `--enable-nonfree`, and those cannot be distributed. It needs `vulkan-1.dll` beside it (it is there, with ANGLE). It downloads with a libcurl module of its own, which makes Rai 4 start even if 4 of its 6 servers do not answer; with a proxy or the VPN the app turns it off (`curl-enabled=no`), because it still asks the home DNS for the site's HTTPS record (read in curl's sources,
  `lib/cf-https-connect.c`). The plugins are built with media_kit's libmpv and in the package only the dll is replaced. The 2024 one had been tried with Wine: filters, upmix, compressed AC-3, picture via ANGLE and via software.

## How they are used
- **SQLite**: the build hook of `package:sqlite3` compiles `sqlite/sqlite3.c` with the same options as its official binaries (a C compiler is needed, already required by the Flutter builds). No download.
- **Linux, Windows**: `app/linux/CMakeLists.txt` and `app/windows/CMakeLists.txt` put the archives in the build folder (on Windows they download them if missing); media_kit checks the MD5 and downloads nothing else.
- **macOS, iOS**: after `flutter pub get`, `tools/deps.sh install macos` (or `ios`) downloads the archive, if missing, and puts it in the cache of media_kit's Makefile (inside the package's folder in the pub cache).
- **Android**: `tools/deps.sh install android` downloads, if missing, and copies the `.jar`s into `app/build/media_kit_libs_android_video/` (to be repeated after `flutter clean`).

## Commands
```bash
tools/deps.sh verify            # sha256 of the files present + versions in app/pubspec.lock
tools/deps.sh fetch             # downloads missing or altered files again from the original URLs
tools/deps.sh install macos     # or ios, android
```

## Size of the apps (Android and iOS)
- Android: the four `.jar`s weigh ~23 MB compressed. A "universal" APK contains them all: publish with `flutter build appbundle` (the store delivers only the device's architecture) or with `flutter build apk --split-per-abi`. x86/x86_64 are only for emulators and rare x86 boxes.
- iOS: the xcframework also contains the parts for the simulator, but only the one for the device ends up in the app. The ffmpeg/libmpv libraries are still the heaviest part of the app.

## Licences of the libmpv binaries (checked on 17/12/2026)
Checked on the **binaries used**, not only on the documentation: FFmpeg and mpv embed licence, configure options and active features (`strings` on the libraries).

| Platform | mpv | FFmpeg | mpv's `gpl` feature |
|---|---|---|---|
| Windows, in the package (shinchiro) | GPL-2.0-or-later | `--enable-gpl --enable-version3`, without `nonfree` (from the build script at commit `bda10a28`: the dll no longer contains these strings) | present |
| Windows, only for building (media_kit) | `-Dgpl=false` → LGPL-2.1-or-later | `--disable-gpl --disable-nonfree --enable-version3` → "LGPL version 3 or later" | absent |
| macOS ("video-encodersgpl" xcframework) | `-Dgpl=false` | `--enable-gpl --enable-version3` → "GPL version 3 or later" | absent |
| iOS ("video-default" xcframework) | `-Dgpl=false` | `--enable-version3` → "LGPL version 3 or later" | absent |
| Android, 4 architectures ("default" flavor) | `-Dgpl=false` | `--disable-gpl --disable-nonfree --enable-version3` → "LGPL version 3 or later" | absent |

On Windows and macOS the packages therefore contain **GPL** components (x264, x265, Rubber Band, ...), all "2 or later" and compatible with Palinsestra's GPL-3.0-or-later, and **nothing "nonfree"**. OpenSSL (Windows) is version 3, Apache-2.0. In the reduced versions (iOS, Android, Windows for building) there are no GPL nor "nonfree" components: rubberband, libdvdnav etc., although present in the Windows
build scripts, do not turn out to be active. `--enable-version3` comes from mbedtls (Apache-2.0) and takes FFmpeg to LGPLv3+ (the README of libmpv-darwin-build says LGPL-2.1, but the binary declares v3: the binary counts).

Libraries linked inside libmpv (from the build scripts and the list of active features): libass (ISC), FreeType (FTL, with obligation to credit), HarfBuzz (MIT), FriBidi (LGPL-2.1+), mbedtls (Apache-2.0), dav1d (BSD-2), libxml2 (MIT), uchardet (MPL-1.1/GPL-2/LGPL-2.1, LGPL is chosen), libpng; on Windows only also lcms2 (MIT), mujs (ISC), libjpeg-turbo (BSD/IJG), libjxl (BSD-3), libarchive (BSD-2),
shaderc and SPIRV-Cross (Apache-2.0), zimg (WTFPL), libiconv (LGPL-2.1+), zlib. ANGLE (Windows): libEGL/libGLESv2 (BSD-3, Google), SwiftShader and Vulkan loader (Apache-2.0), zlib.

**Compatibility with Palinsestra's GPL-3.0-or-later: yes** (LGPL v2.1+/v3+, Apache-2.0, BSD, MIT, ISC, FTL are compatible with the GPLv3; the FTL would not be with the GPLv2 alone).

`d3dcompiler_47.dll` (ANGLE) is a **proprietary Microsoft** binary: **excluded from the Windows package** (`app/windows/CMakeLists.txt` removes it from `PLUGIN_BUNDLED_LIBRARIES`; CI checks that it is missing). ANGLE loads it from the system, where it has been since Windows 8.1 (Flutter requires Windows 10+ anyway). It remains only inside `ANGLE.7z`, which media_kit wants whole and which is downloaded from its
author: it is not in the repository.

Windows, libarchive: the build script passes `--with-lzo2` (liblzo2 is GPL-2.0), but liblzo2 **is not in the binary**: the dll lacks all the strings of the lzop filter (the only one that uses it) and the `liblzo2/` signature; the linker (`--gc-sections`, LTO) discarded it. Checked again on 31/12/2026 on the new version; to be redone at every update. With that version SVT-AV1, subrandr (and its Rust libraries),
libsixel, curl with c-ares, libpsl, nghttp2, nghttp3 and ngtcp2 came in; rav1e and Expat went out. The commit of the script is the last before the date of the file: the dll does not declare it.

Notices in the app: "About" → licences. The original texts are in `app/assets/licenses/` (taken from the official repositories in December 2026) and the list of the components in `app/lib/src/license_data.dart`; a test checks that every text mentioned exists and that none is left unused. In the release packages there is also `THIRD_PARTY_NOTICES.txt` next to the executable: `dart tool/notices.dart <system> <folder>`
writes it (from `app/`, after `flutter build`; in CI it is already a step of the `app` workflow). If a native library changes, update list and texts.

Obligations when distributing the releases (see `TODO.md`): licence texts and notices (LGPL, Apache-2.0, FreeType credit) in the app and in the packages; indication of the corresponding sources, that is the build repositories at the versions used (Windows: shinchiro/mpv-winbuild-cmake at commit `bda10a28`; macOS/iOS: tag `v0.6.0`; Android: tag `v1.1.7`); libraries left replaceable (dynamic linking: already so).
- https://github.com/shinchiro/mpv-winbuild-cmake
- https://github.com/media-kit/libmpv-darwin-build
- https://github.com/media-kit/libmpv-android-video-build
- https://github.com/alexmercerind/flutter-windows-ANGLE-OpenGL-ES

## Updating
1. Update the package (`sqlite3` or `media_kit_libs_*`) and read the new URLs and hashes in its source.
2. Replace the sources here (not the binaries: only the URL), update `deps.tsv` (sha256) and the expected versions in `tools/deps.sh`.
3. `tools/deps.sh verify`. The mimalloc archive is the one generated by GitHub (`archive/refs/tags`); if that URL cannot be reached it is recreated identical with `git archive --format=tar.gz --prefix=mimalloc-2.1.2/ v2.1.2` (with `tar.tar.gz.command="gzip -cn"`).
