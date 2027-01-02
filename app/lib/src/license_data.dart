// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// License data in pure Dart (without Flutter): used both by the app and by
// tool/notices.dart, which writes the notices file into the release packages.

import 'package:storage_core/language.dart';

/// Version shown in "About" and in the notices (equal to `version` in
/// pubspec.yaml: a test checks it).
const appVersion = '0.10.1';

/// Address of Palinsestra's source code (GPL: whoever receives the app must be
/// able to get the corresponding source).
const sourceCodeUrl = 'https://github.com/KonjikiNoYami1991/Palinsestra';

/// Where the sources of the native libraries distributed precompiled are.
String get nativeSourcesNote =>
    '${tr('Sources of the prebuilt native libraries (libmpv, FFmpeg and dependencies)', 'Sorgenti delle librerie native già compilate (libmpv, FFmpeg e dipendenze)')}: '
    'https://github.com/shinchiro/mpv-winbuild-cmake (bda10a28, 2026-11-08), '
    'https://github.com/media-kit/libmpv-darwin-build (v0.6.0), '
    'https://github.com/media-kit/libmpv-android-video-build (v1.1.7), '
    'https://github.com/alexmercerind/flutter-windows-ANGLE-OpenGL-ES (v1.0.1). '
    '${tr('List and check in third_party/README.md, in the Palinsestra repository.', 'Elenco e verifica in third_party/README.md nel repository di Palinsestra.')}';

/// A native component included in the app's packages, with its license texts
/// (files in `assets/licenses/`, shown one after the other).
class NativeComponent {
  const NativeComponent(this.name, this.license, this.platforms, this.files);

  final String name;

  /// SPDX identifier (or short description) of the chosen license.
  final String license;

  /// Systems whose packages include it (`tutti` = all).
  final String platforms;
  final List<String> files;

  String get about {
    final where = platforms == 'tutti'
        ? tr('all systems', 'tutti i sistemi')
        : platforms;
    return tr(
      'Licence: $license. Included in: $where.',
      'Licenza: $license. Incluso in: $where.',
    );
  }
}

const _all = 'Windows, macOS, iOS, Android';
const _noAndroid = 'Windows, macOS, iOS';
const _noWin = 'macOS, iOS, Android';
const _win = 'Windows';
const _winMac = 'Windows, macOS';
const _desktop = 'Windows, macOS, Linux';
const _noIos = '$_desktop, Android';

/// Native components distributed with the app. On Linux libmpv is the system's
/// (not included). Flutter adds the Dart/Flutter libraries by itself.
final nativeComponents = <NativeComponent>[
  const NativeComponent('Palinsestra', 'GPL-3.0-or-later', 'tutti', [
    'GPL-3.0',
  ]),
  const NativeComponent('SQLite', 'Public domain', 'tutti', ['sqlite.NOTICE']),
  const NativeComponent(
    'mpv (libmpv)',
    'GPL-2.0-or-later (Windows), LGPL-2.1-or-later (macOS, iOS, Android)',
    _all,
    ['mpv.Copyright', 'LGPL-2.1', 'GPL-3.0'],
  ),
  const NativeComponent(
    'FFmpeg',
    'GPL-3.0-or-later (Windows, macOS), LGPL-3.0-or-later (iOS, Android)',
    _all,
    ['ffmpeg.LICENSE', 'LGPL-3.0', 'GPL-3.0'],
  ),
  // Only in the full libmpv builds, those with all the audio filters.
  const NativeComponent('x264', 'GPL-2.0-or-later', _winMac, ['GPL-3.0']),
  const NativeComponent('libvpx', 'BSD-3-Clause', _winMac, [
    'libvpx.LICENSE',
    'libvpx.PATENTS',
  ]),
  const NativeComponent('libvorbis', 'BSD-3-Clause', _winMac, [
    'vorbis.COPYING',
  ]),
  const NativeComponent('libogg', 'BSD-3-Clause', _winMac, ['ogg.COPYING']),
  const NativeComponent('fftools-ffi', 'GPL-3.0-or-later', 'macOS', [
    'GPL-3.0',
  ]),
  const NativeComponent('libass', 'ISC', _all, ['libass.COPYING']),
  const NativeComponent('FreeType', 'FTL', _all, [
    'freetype.LICENSE',
    'freetype.FTL',
  ]),
  const NativeComponent('HarfBuzz', 'MIT', _all, ['harfbuzz.COPYING']),
  const NativeComponent('FriBidi', 'LGPL-2.1-or-later', _all, ['LGPL-2.1']),
  const NativeComponent('Mbed TLS', 'Apache-2.0', _noWin, ['mbedtls.LICENSE']),
  const NativeComponent('dav1d', 'BSD-2-Clause', _all, ['dav1d.COPYING']),
  const NativeComponent('libxml2', 'MIT', _all, ['libxml2.Copyright']),
  const NativeComponent(
    'uchardet',
    'LGPL-2.1-or-later (MPL-1.1/GPL-2.0/LGPL-2.1)',
    _noAndroid,
    ['uchardet.COPYING'],
  ),
  const NativeComponent('libpng', 'libpng-2.0', _noAndroid, ['libpng.LICENSE']),
  const NativeComponent(
    'media_kit (libmediakitandroidhelper)',
    'MIT',
    'Android',
    ['media-kit.LICENSE'],
  ),
  const NativeComponent('Shaka Player', 'Apache-2.0', 'tutti', [
    'shaka-player.LICENSE',
  ]),
  const NativeComponent('Microsoft WebView2 (SDK)', 'BSD-3-Clause', _win, [
    'webview2.LICENSE',
  ]),
  const NativeComponent('zlib', 'Zlib', _desktop, ['zlib.LICENSE']),
  const NativeComponent('Little CMS', 'MIT', _win, ['lcms2.LICENSE']),
  const NativeComponent('MuJS', 'ISC', _win, ['mujs.COPYING']),
  const NativeComponent('libjpeg-turbo', 'IJG, BSD-3-Clause, Zlib', _win, [
    'libjpeg-turbo.LICENSE',
    'libjpeg-turbo.README.ijg',
  ]),
  const NativeComponent('libjxl', 'BSD-3-Clause', _win, [
    'libjxl.LICENSE',
    'libjxl.PATENTS',
  ]),
  const NativeComponent('Highway', 'Apache-2.0 / BSD-3-Clause', _win, [
    'highway.LICENSE',
  ]),
  const NativeComponent('Brotli', 'MIT', _win, ['brotli.LICENSE']),
  const NativeComponent('libarchive', 'BSD-2-Clause', _win, [
    'libarchive.COPYING',
  ]),
  const NativeComponent('XZ Utils (liblzma)', '0BSD', _noIos, [
    'xz.COPYING',
    'xz.COPYING.0BSD',
  ]),
  const NativeComponent('bzip2', 'bzip2-1.0.6', _noIos, ['bzip2.COPYING']),
  const NativeComponent('Nettle', 'LGPL-3.0-or-later', _win, [
    'nettle.README',
    'LGPL-3.0',
  ]),
  const NativeComponent('libiconv', 'LGPL-2.1-or-later', _win, ['LGPL-2.1']),
  const NativeComponent('shaderc', 'Apache-2.0', _win, ['Apache-2.0']),
  const NativeComponent(
    'glslang',
    'BSD-3-Clause, BSD-2-Clause, MIT, Apache-2.0, GPL-3.0',
    _win,
    ['glslang.LICENSE'],
  ),
  const NativeComponent('SPIRV-Tools', 'Apache-2.0', _win, ['Apache-2.0']),
  const NativeComponent('SPIRV-Headers', 'MIT', _win, [
    'spirv-headers.LICENSE',
  ]),
  const NativeComponent('SPIRV-Cross', 'Apache-2.0', _win, ['Apache-2.0']),
  const NativeComponent('zimg', 'WTFPL', _win, ['zimg.COPYING']),
  const NativeComponent('graphengine', 'WTFPL', _win, ['graphengine.COPYING']),
  const NativeComponent('SoX Resampler (libsoxr)', 'LGPL-2.1-or-later', _win, [
    'soxr.LICENCE',
    'LGPL-2.1',
  ]),
  const NativeComponent('Speex', 'BSD-3-Clause', _win, ['speex.COPYING']),
  const NativeComponent('libmysofa', 'BSD-3-Clause', _win, [
    'libmysofa.LICENSE',
  ]),
  const NativeComponent('libbs2b', 'MIT', _win, ['libbs2b.COPYING']),
  const NativeComponent('Intel VPL', 'MIT', _win, ['libvpl.LICENSE']),
  const NativeComponent('AMD AMF (header)', 'MIT', _win, ['amf.LICENSE']),
  const NativeComponent('nv-codec-headers', 'MIT', _win, [
    'nv-codec-headers.LICENSE',
  ]),
  const NativeComponent('Fontconfig', 'HPND, MIT, Unicode', _win, [
    'fontconfig.COPYING',
  ]),
  const NativeComponent('libunibreak', 'Zlib', _win, ['libunibreak.LICENCE']),
  const NativeComponent('libwebp', 'BSD-3-Clause', _win, [
    'libwebp.COPYING',
    'libwebp.PATENTS',
  ]),
  // GPL "2 or later": version 3 applies here, as for the app.
  for (final name in const [
    'x265',
    'Xvid',
    'davs2',
    'Rubber Band',
    'LZO',
    'libdvdnav, libdvdread, libdvdcss',
    'ZVBI',
  ])
    NativeComponent(name, 'GPL-2.0-or-later', _win, ['GPL-3.0']),
  for (final name in const [
    'libbluray, libudfread',
    'LAME',
    'libssh',
    'libplacebo',
    'VapourSynth',
    'Game Music Emu',
    'AviSynth+ (header)',
  ])
    NativeComponent(name, 'LGPL-2.1-or-later', _win, ['LGPL-2.1']),
  const NativeComponent('OpenAL Soft', 'LGPL-2.0-or-later', _win, [
    'LGPL-2.1',
    'openal-soft.pffft',
  ]),
  const NativeComponent('OpenSSL', 'Apache-2.0', _noIos, ['Apache-2.0']),
  // Python inside the packages for computers and the Android app, for the
  // WorldLiveTV component (the addon is not included: it is downloaded from its
  // authors). OpenSSL, bzip2, xz and zlib come with it.
  const NativeComponent('Chaquopy', 'MIT', 'Android', ['chaquopy.LICENSE']),
  const NativeComponent('Python', 'PSF-2.0', _noIos, ['python.LICENSE']),
  const NativeComponent('libffi', 'MIT', _noIos, ['libffi.LICENSE']),
  const NativeComponent('Expat', 'MIT', _desktop, ['expat.COPYING']),
  const NativeComponent('Requests', 'Apache-2.0', _noIos, [
    'Apache-2.0',
    'requests.NOTICE',
  ]),
  const NativeComponent('urllib3', 'MIT', _noIos, ['urllib3.LICENSE']),
  const NativeComponent('idna', 'BSD-3-Clause', _noIos, ['idna.LICENSE']),
  const NativeComponent('charset-normalizer', 'MIT', _noIos, [
    'charset-normalizer.LICENSE',
  ]),
  const NativeComponent('certifi', 'MPL-2.0', _noIos, ['certifi.LICENSE']),
  const NativeComponent('Haivision SRT', 'MPL-2.0', _win, ['srt.LICENSE']),
  const NativeComponent('Opus', 'BSD-3-Clause', _win, ['opus.COPYING']),
  const NativeComponent('libaom', 'BSD-2-Clause', _win, [
    'aom.LICENSE',
    'aom.PATENTS',
  ]),
  const NativeComponent('SVT-AV1', 'BSD-3-Clause-Clear', _win, [
    'svtav1.LICENSE',
    'svtav1.PATENTS',
  ]),
  const NativeComponent('subrandr', 'MPL-2.0', _win, ['subrandr.LICENSE']),
  const NativeComponent('ICU4X', 'Unicode-3.0', _win, ['icu4x.LICENSE']),
  const NativeComponent('quick-xml', 'MIT', _win, ['quick-xml.LICENSE']),
  const NativeComponent(
    'Rust standard library, hashbrown, once_cell, unicode-bidi, windows-rs',
    'Apache-2.0 (Apache-2.0/MIT)',
    _win,
    ['Apache-2.0'],
  ),
  const NativeComponent('libsixel', 'MIT', _win, ['libsixel.LICENSE']),
  const NativeComponent('curl', 'curl', _win, ['curl.COPYING']),
  const NativeComponent('c-ares', 'MIT', _win, ['c-ares.LICENSE']),
  const NativeComponent('libpsl', 'MIT, BSD-3-Clause', _win, [
    'libpsl.LICENSE',
    'libpsl.LICENSE.chromium',
  ]),
  const NativeComponent('nghttp2', 'MIT', _win, ['nghttp2.COPYING']),
  const NativeComponent('nghttp3', 'MIT', _win, ['nghttp3.COPYING']),
  const NativeComponent('ngtcp2', 'MIT', _win, ['ngtcp2.COPYING']),
  const NativeComponent('uavs3d', 'BSD-3-Clause', _win, ['uavs3d.COPYING']),
  const NativeComponent('libopenmpt', 'BSD-3-Clause', _win, [
    'openmpt.LICENSE',
  ]),
  const NativeComponent('libmodplug', 'Public domain', _win, [
    'modplug.COPYING',
  ]),
  const NativeComponent('libaribcaption', 'MIT', _win, [
    'libaribcaption.LICENSE',
  ]),
  const NativeComponent('LuaJIT', 'MIT', _win, ['luajit.COPYRIGHT']),
  const NativeComponent('SDL', 'Zlib', _win, ['sdl2.LICENSE']),
  const NativeComponent('libva', 'MIT', _win, ['libva.COPYING']),
  const NativeComponent('libsamplerate', 'BSD-2-Clause', _win, [
    'libsamplerate.COPYING',
  ]),
  const NativeComponent('xxHash', 'BSD-2-Clause', _win, ['xxhash.LICENSE']),
  const NativeComponent('fast_float', 'MIT', _win, ['fast_float.LICENSE']),
  const NativeComponent('glad', 'MIT', _win, ['glad.LICENSE']),
  const NativeComponent('libdovi', 'MIT', _win, ['libdovi.LICENSE']),
  const NativeComponent('ANGLE', 'BSD-3-Clause', _win, ['angle.LICENSE']),
  const NativeComponent('SwiftShader', 'Apache-2.0', _win, ['Apache-2.0']),
  const NativeComponent('Vulkan Loader', 'Apache-2.0', _win, [
    'vulkan-loader.LICENSE',
  ]),
  const NativeComponent(
    'libc++ (LLVM)',
    'Apache-2.0 WITH LLVM-exception',
    _win,
    ['libcxx.LICENSE'],
  ),
  const NativeComponent('mimalloc', 'MIT', 'Linux', ['mimalloc.LICENSE']),
  // Inside palinsestra-vpn, the VPN program.
  const NativeComponent('wireguard-go', 'MIT', _noIos, [
    'wireguard-go.LICENSE',
  ]),
  const NativeComponent('gVisor', 'Apache-2.0', _noIos, ['Apache-2.0']),
  const NativeComponent('BTree (Google)', 'Apache-2.0', _noIos, ['Apache-2.0']),
  const NativeComponent('sing, sing-openvpn', 'GPL-3.0-or-later', _noIos, [
    'sing.LICENSE',
    'GPL-3.0',
  ]),
  const NativeComponent('go-krypto', 'MIT', _noIos, ['go-krypto.LICENSE']),
  const NativeComponent('go-lzo', 'MIT', _noIos, ['go-lzo.LICENSE']),
  const NativeComponent('go-camellia', 'MIT', _noIos, ['go-camellia.LICENSE']),
  const NativeComponent('lz4 (Go)', 'BSD-3-Clause', _noIos, ['lz4-go.LICENSE']),
  const NativeComponent('GMSM', 'Apache-2.0', _noIos, ['Apache-2.0']),
  const NativeComponent('certificate-transparency-go', 'Apache-2.0', _noIos, [
    'Apache-2.0',
  ]),
  const NativeComponent('edwards25519 (Go)', 'BSD-3-Clause', _noIos, [
    'edwards25519.LICENSE',
  ]),
  const NativeComponent('Go', 'BSD-3-Clause', _noIos, ['go.LICENSE']),
];

/// Path of a license text asset.
String licenseAsset(String file) => 'assets/licenses/$file.txt';

/// Is the component included in the packages for [platform] (e.g. `Linux`)?
bool includedIn(NativeComponent c, String platform) =>
    c.platforms == 'tutti' || c.platforms.split(', ').contains(platform);

const _rule =
    '--------------------------------------------------------------'
    '------------------';

/// Text of the notices file for the [platform] packages: Palinsestra, the
/// included native components (texts read with [readText], from the file name
/// in `assets/licenses/` without `.txt`) and, if any, the list of Dart/Flutter
/// libraries prepared by Flutter ([dartNotices], `NOTICES.Z` decompressed).
String buildNotices({
  required String platform,
  required String Function(String file) readText,
  String? dartNotices,
}) {
  final components = [
    for (final c in nativeComponents)
      if (includedIn(c, platform)) c,
  ];
  final out = StringBuffer()
    ..writeln(
      'Palinsestra $appVersion – ${tr('licence notices', 'avvisi di licenza')} ($platform)',
    )
    ..writeln()
    ..writeln('Copyright (C) 2026 Palinsestra contributors')
    ..writeln(
      tr(
        'Palinsestra is free software: GNU General Public License version 3 '
            'or later, WITHOUT ANY WARRANTY. Full text below.',
        'Palinsestra è software libero: GNU General Public License versione 3 '
            'o successiva, SENZA ALCUNA GARANZIA. Testo completo più sotto.',
      ),
    )
    ..writeln('${tr('Source code', 'Codice sorgente')}: $sourceCodeUrl')
    ..writeln()
    ..writeln(nativeSourcesNote)
    ..writeln();
  if (platform == 'Linux') {
    out
      ..writeln(
        tr(
          'On Linux libmpv is not included: the system one is used.',
          'Su Linux libmpv non è inclusa: si usa quella del sistema.',
        ),
      )
      ..writeln();
  }
  out.writeln(
    tr(
      'Components included in this package:',
      'Componenti inclusi in questo pacchetto:',
    ),
  );
  for (final c in components) {
    out.writeln('  - ${c.name} (${c.license})');
  }
  if (dartNotices != null) {
    out.writeln(
      tr(
        '  - Dart and Flutter libraries (at the end, section by section)',
        '  - librerie Dart e Flutter (in fondo, sezione per sezione)',
      ),
    );
  }
  for (final c in components) {
    out
      ..writeln()
      ..writeln(_rule)
      ..writeln(c.name)
      ..writeln(c.about)
      ..writeln(_rule);
    for (final f in c.files) {
      out
        ..writeln()
        ..writeln(readText(f).trimRight());
    }
  }
  if (dartNotices != null) {
    out
      ..writeln()
      ..writeln(_rule)
      ..writeln(
        tr(
          'Dart and Flutter libraries (list prepared by Flutter)',
          'Librerie Dart e Flutter (elenco preparato da Flutter)',
        ),
      )
      ..writeln(_rule)
      ..writeln()
      ..writeln(dartNotices.trimRight());
  }
  return out.toString();
}
