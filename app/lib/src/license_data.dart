// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// License data in pure Dart (without Flutter): used both by the app and by
// tool/notices.dart, which writes the notices file into the release packages.

/// Version shown in "About" and in the notices (equal to `version` in
/// pubspec.yaml: a test checks it).
const appVersion = '0.1.0';

/// Address of Palinsestra's source code (GPL: whoever receives the app must be
/// able to get the corresponding source).
const sourceCodeUrl = 'https://github.com/KonjikiNoYami1991/Palinsestra';

/// Where the sources of the native libraries distributed precompiled are.
const nativeSourcesNote =
    'Sorgenti delle librerie native già compilate (libmpv, FFmpeg e dipendenze): '
    'https://github.com/shinchiro/mpv-winbuild-cmake (bda10a28, 2026-11-08), '
    'https://github.com/media-kit/libmpv-darwin-build (v0.6.0), '
    'https://github.com/media-kit/libmpv-android-video-build (v1.1.7), '
    'https://github.com/alexmercerind/flutter-windows-ANGLE-OpenGL-ES (v1.0.1). '
    'Elenco e verifica in third_party/README.md nel repository di Palinsestra.';

/// A native component included in the app's packages, with its license texts
/// (files in `assets/licenses/`, shown one after the other).
class NativeComponent {
  const NativeComponent(this.name, this.license, this.platforms, this.files);

  final String name;

  /// SPDX identifier (or short description) of the chosen license.
  final String license;

  /// Systems whose packages include it.
  final String platforms;
  final List<String> files;
}

const _all = 'Windows, macOS, iOS, Android';
const _noAndroid = 'Windows, macOS, iOS';
const _noWin = 'macOS, iOS, Android';
const _win = 'Windows';
const _winAndroid = 'Windows, Android';
const _winMac = 'Windows, macOS';
const _desktop = 'Windows, macOS, Linux';
const _vpn = '$_desktop, Android';

/// Native components distributed with the app. On Linux libmpv is the system's
/// (not included). Flutter adds the Dart/Flutter libraries by itself.
final nativeComponents = <NativeComponent>[
  NativeComponent('Palinsestra', 'GPL-3.0-or-later', 'tutti', ['GPL-3.0']),
  NativeComponent('SQLite', 'Pubblico dominio', 'tutti', ['sqlite.NOTICE']),
  NativeComponent(
    'mpv (libmpv)',
    'GPL-2.0-or-later su Windows, LGPL-2.1-or-later altrove',
    _all,
    ['mpv.Copyright', 'LGPL-2.1', 'GPL-3.0'],
  ),
  NativeComponent(
    'FFmpeg',
    'GPL-3.0-or-later su Windows e macOS, LGPL-3.0-or-later altrove',
    _all,
    ['ffmpeg.LICENSE', 'LGPL-3.0', 'GPL-3.0'],
  ),
  // Only in the full libmpv builds, those with all the audio filters.
  NativeComponent('x264', 'GPL-2.0-or-later', _winMac, ['GPL-3.0']),
  NativeComponent('libvpx', 'BSD-3-Clause', _winMac, [
    'libvpx.LICENSE',
    'libvpx.PATENTS',
  ]),
  NativeComponent('libvorbis', 'BSD-3-Clause', _winMac, ['vorbis.COPYING']),
  NativeComponent('libogg', 'BSD-3-Clause', _winMac, ['ogg.COPYING']),
  NativeComponent('fftools-ffi', 'GPL-3.0-or-later', 'macOS', ['GPL-3.0']),
  NativeComponent('libass', 'ISC', _all, ['libass.COPYING']),
  NativeComponent('FreeType', 'FTL', _all, [
    'freetype.LICENSE',
    'freetype.FTL',
  ]),
  NativeComponent('HarfBuzz', 'MIT', _all, ['harfbuzz.COPYING']),
  NativeComponent('FriBidi', 'LGPL-2.1-or-later', _all, ['LGPL-2.1']),
  NativeComponent('Mbed TLS', 'Apache-2.0', _noWin, ['mbedtls.LICENSE']),
  NativeComponent('dav1d', 'BSD-2-Clause', _all, ['dav1d.COPYING']),
  NativeComponent('libxml2', 'MIT', _all, ['libxml2.Copyright']),
  NativeComponent(
    'uchardet',
    'LGPL-2.1-or-later (MPL-1.1/GPL-2.0/LGPL-2.1)',
    _noAndroid,
    ['uchardet.COPYING'],
  ),
  NativeComponent('libpng', 'libpng-2.0', _noAndroid, ['libpng.LICENSE']),
  NativeComponent('media_kit (libmediakitandroidhelper)', 'MIT', 'Android', [
    'media-kit.LICENSE',
  ]),
  NativeComponent('Shaka Player', 'Apache-2.0', 'tutti', [
    'shaka-player.LICENSE',
  ]),
  NativeComponent('Microsoft WebView2 (SDK)', 'BSD-3-Clause', _win, [
    'webview2.LICENSE',
  ]),
  NativeComponent('zlib', 'Zlib', _win, ['zlib.LICENSE']),
  NativeComponent('Little CMS', 'MIT', _win, ['lcms2.LICENSE']),
  NativeComponent('MuJS', 'ISC', _win, ['mujs.COPYING']),
  NativeComponent('libjpeg-turbo', 'IJG, BSD-3-Clause, Zlib', _win, [
    'libjpeg-turbo.LICENSE',
    'libjpeg-turbo.README.ijg',
  ]),
  NativeComponent('libjxl', 'BSD-3-Clause', _win, [
    'libjxl.LICENSE',
    'libjxl.PATENTS',
  ]),
  NativeComponent('Highway', 'Apache-2.0 / BSD-3-Clause', _win, [
    'highway.LICENSE',
  ]),
  NativeComponent('Brotli', 'MIT', _win, ['brotli.LICENSE']),
  NativeComponent('libarchive', 'BSD-2-Clause', _win, ['libarchive.COPYING']),
  NativeComponent('XZ Utils (liblzma)', '0BSD', _winAndroid, [
    'xz.COPYING',
    'xz.COPYING.0BSD',
  ]),
  NativeComponent('bzip2', 'bzip2-1.0.6', _winAndroid, ['bzip2.COPYING']),
  NativeComponent('Nettle', 'LGPL-3.0-or-later', _win, [
    'nettle.README',
    'LGPL-3.0',
  ]),
  NativeComponent('libiconv', 'LGPL-2.1-or-later', _win, ['LGPL-2.1']),
  NativeComponent('shaderc', 'Apache-2.0', _win, ['Apache-2.0']),
  NativeComponent('glslang', 'BSD-3-Clause e altre', _win, ['glslang.LICENSE']),
  NativeComponent('SPIRV-Tools', 'Apache-2.0', _win, ['Apache-2.0']),
  NativeComponent('SPIRV-Headers', 'MIT', _win, ['spirv-headers.LICENSE']),
  NativeComponent('SPIRV-Cross', 'Apache-2.0', _win, ['Apache-2.0']),
  NativeComponent('zimg', 'WTFPL', _win, ['zimg.COPYING']),
  NativeComponent('graphengine', 'WTFPL', _win, ['graphengine.COPYING']),
  NativeComponent('SoX Resampler (libsoxr)', 'LGPL-2.1-or-later', _win, [
    'soxr.LICENCE',
    'LGPL-2.1',
  ]),
  NativeComponent('Speex', 'BSD-3-Clause', _win, ['speex.COPYING']),
  NativeComponent('libmysofa', 'BSD-3-Clause', _win, ['libmysofa.LICENSE']),
  NativeComponent('libbs2b', 'MIT', _win, ['libbs2b.COPYING']),
  NativeComponent('Intel VPL', 'MIT', _win, ['libvpl.LICENSE']),
  NativeComponent('AMD AMF (header)', 'MIT', _win, ['amf.LICENSE']),
  NativeComponent('nv-codec-headers', 'MIT', _win, [
    'nv-codec-headers.LICENSE',
  ]),
  NativeComponent('Fontconfig', 'HPND e altre', _win, ['fontconfig.COPYING']),
  NativeComponent('libunibreak', 'Zlib', _win, ['libunibreak.LICENCE']),
  NativeComponent('libwebp', 'BSD-3-Clause', _win, [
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
    'libdvdnav, libdvdread e libdvdcss',
    'ZVBI',
  ])
    NativeComponent(name, 'GPL-2.0-or-later', _win, ['GPL-3.0']),
  for (final name in const [
    'libbluray e libudfread',
    'LAME',
    'libssh',
    'libplacebo',
    'VapourSynth',
    'Game Music Emu',
    'AviSynth+ (header)',
  ])
    NativeComponent(name, 'LGPL-2.1-or-later', _win, ['LGPL-2.1']),
  NativeComponent('OpenAL Soft', 'LGPL-2.0-or-later', _win, [
    'LGPL-2.1',
    'openal-soft.pffft',
  ]),
  NativeComponent('OpenSSL', 'Apache-2.0', _winAndroid, ['Apache-2.0']),
  // Python inside the Android app, for the WorldLiveTV component (the addon is
  // not included: it is downloaded from its authors). OpenSSL, bzip2 and xz
  // come with it.
  NativeComponent('Chaquopy', 'MIT', 'Android', ['chaquopy.LICENSE']),
  NativeComponent('Python 3.11', 'PSF-2.0', 'Android', ['python.LICENSE']),
  NativeComponent('libffi', 'MIT', 'Android', ['libffi.LICENSE']),
  NativeComponent('Requests', 'Apache-2.0', 'Android', [
    'Apache-2.0',
    'requests.NOTICE',
  ]),
  NativeComponent('urllib3', 'MIT', 'Android', ['urllib3.LICENSE']),
  NativeComponent('idna', 'BSD-3-Clause', 'Android', ['idna.LICENSE']),
  NativeComponent('charset-normalizer', 'MIT', 'Android', [
    'charset-normalizer.LICENSE',
  ]),
  NativeComponent('certifi', 'MPL-2.0', 'Android', ['certifi.LICENSE']),
  NativeComponent('Haivision SRT', 'MPL-2.0', _win, ['srt.LICENSE']),
  NativeComponent('Opus', 'BSD-3-Clause', _win, ['opus.COPYING']),
  NativeComponent('libaom', 'BSD-2-Clause', _win, [
    'aom.LICENSE',
    'aom.PATENTS',
  ]),
  NativeComponent('SVT-AV1', 'BSD-3-Clause-Clear', _win, [
    'svtav1.LICENSE',
    'svtav1.PATENTS',
  ]),
  NativeComponent('subrandr', 'MPL-2.0', _win, ['subrandr.LICENSE']),
  NativeComponent('ICU4X', 'Unicode-3.0', _win, ['icu4x.LICENSE']),
  NativeComponent('quick-xml', 'MIT', _win, ['quick-xml.LICENSE']),
  NativeComponent(
    'Libreria standard di Rust, hashbrown, once_cell, unicode-bidi, windows-rs',
    'Apache-2.0 (Apache-2.0/MIT)',
    _win,
    ['Apache-2.0'],
  ),
  NativeComponent('libsixel', 'MIT', _win, ['libsixel.LICENSE']),
  NativeComponent('curl', 'curl', _win, ['curl.COPYING']),
  NativeComponent('c-ares', 'MIT', _win, ['c-ares.LICENSE']),
  NativeComponent('libpsl', 'MIT, BSD-3-Clause', _win, [
    'libpsl.LICENSE',
    'libpsl.LICENSE.chromium',
  ]),
  NativeComponent('nghttp2', 'MIT', _win, ['nghttp2.COPYING']),
  NativeComponent('nghttp3', 'MIT', _win, ['nghttp3.COPYING']),
  NativeComponent('ngtcp2', 'MIT', _win, ['ngtcp2.COPYING']),
  NativeComponent('uavs3d', 'BSD-3-Clause', _win, ['uavs3d.COPYING']),
  NativeComponent('libopenmpt', 'BSD-3-Clause', _win, ['openmpt.LICENSE']),
  NativeComponent('libmodplug', 'Pubblico dominio', _win, ['modplug.COPYING']),
  NativeComponent('libaribcaption', 'MIT', _win, ['libaribcaption.LICENSE']),
  NativeComponent('LuaJIT', 'MIT', _win, ['luajit.COPYRIGHT']),
  NativeComponent('SDL', 'Zlib', _win, ['sdl2.LICENSE']),
  NativeComponent('libva', 'MIT', _win, ['libva.COPYING']),
  NativeComponent('libsamplerate', 'BSD-2-Clause', _win, [
    'libsamplerate.COPYING',
  ]),
  NativeComponent('xxHash', 'BSD-2-Clause', _win, ['xxhash.LICENSE']),
  NativeComponent('fast_float', 'MIT', _win, ['fast_float.LICENSE']),
  NativeComponent('glad', 'MIT', _win, ['glad.LICENSE']),
  NativeComponent('libdovi', 'MIT', _win, ['libdovi.LICENSE']),
  NativeComponent('ANGLE', 'BSD-3-Clause', _win, ['angle.LICENSE']),
  NativeComponent('SwiftShader', 'Apache-2.0', _win, ['Apache-2.0']),
  NativeComponent('Vulkan Loader', 'Apache-2.0', _win, [
    'vulkan-loader.LICENSE',
  ]),
  NativeComponent('libc++ (LLVM)', 'Apache-2.0 WITH LLVM-exception', _win, [
    'libcxx.LICENSE',
  ]),
  NativeComponent('mimalloc', 'MIT', 'Linux', ['mimalloc.LICENSE']),
  // Inside palinsestra-vpn, the VPN program.
  NativeComponent('wireguard-go', 'MIT', _vpn, ['wireguard-go.LICENSE']),
  NativeComponent('gVisor', 'Apache-2.0', _vpn, ['Apache-2.0']),
  NativeComponent('BTree (Google)', 'Apache-2.0', _vpn, ['Apache-2.0']),
  NativeComponent('sing e sing-openvpn', 'GPL-3.0-or-later', _vpn, [
    'sing.LICENSE',
    'GPL-3.0',
  ]),
  NativeComponent('go-krypto', 'MIT', _vpn, ['go-krypto.LICENSE']),
  NativeComponent('go-lzo', 'MIT', _vpn, ['go-lzo.LICENSE']),
  NativeComponent('go-camellia', 'MIT', _vpn, ['go-camellia.LICENSE']),
  NativeComponent('lz4 per Go', 'BSD-3-Clause', _vpn, ['lz4-go.LICENSE']),
  NativeComponent('GMSM', 'Apache-2.0', _vpn, ['Apache-2.0']),
  NativeComponent('certificate-transparency-go', 'Apache-2.0', _vpn, [
    'Apache-2.0',
  ]),
  NativeComponent('edwards25519 per Go', 'BSD-3-Clause', _vpn, [
    'edwards25519.LICENSE',
  ]),
  NativeComponent('Go', 'BSD-3-Clause', _vpn, ['go.LICENSE']),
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
    ..writeln('Palinsestra $appVersion – avvisi di licenza ($platform)')
    ..writeln()
    ..writeln('Copyright (C) 2026 Palinsestra contributors')
    ..writeln(
      'Palinsestra è software libero: GNU General Public License versione 3 '
      'o successiva, SENZA ALCUNA GARANZIA. Testo completo più sotto.',
    )
    ..writeln('Codice sorgente: $sourceCodeUrl')
    ..writeln()
    ..writeln(nativeSourcesNote)
    ..writeln();
  if (platform == 'Linux') {
    out
      ..writeln('Su Linux libmpv non è inclusa: si usa quella del sistema.')
      ..writeln();
  }
  out.writeln('Componenti inclusi in questo pacchetto:');
  for (final c in components) {
    out.writeln('  - ${c.name} (${c.license})');
  }
  if (dartNotices != null) {
    out.writeln('  - librerie Dart e Flutter (in fondo, sezione per sezione)');
  }
  for (final c in components) {
    out
      ..writeln()
      ..writeln(_rule)
      ..writeln(c.name)
      ..writeln('Licenza: ${c.license}. Incluso in: ${c.platforms}.')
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
      ..writeln('Librerie Dart e Flutter (elenco preparato da Flutter)')
      ..writeln(_rule)
      ..writeln()
      ..writeln(dartNotices.trimRight());
  }
  return out.toString();
}
