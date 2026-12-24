// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Dati delle licenze in Dart puro (senza Flutter): li usano sia l'app sia
// tool/notices.dart, che scrive il file di avvisi nei pacchetti di release.

/// Versione mostrata in "Informazioni" e negli avvisi (uguale a `version` in
/// pubspec.yaml: lo controlla un test).
const appVersion = '0.1.0';

/// Indirizzo del codice sorgente di Palinsestra (GPL: chi riceve l'app deve
/// poter avere il sorgente corrispondente).
const sourceCodeUrl = 'https://github.com/KonjikiNoYami1991/Palinsestra';

/// Dove stanno i sorgenti delle librerie native distribuite già compilate.
const nativeSourcesNote =
    'Sorgenti delle librerie native già compilate (libmpv, FFmpeg e dipendenze): '
    'https://github.com/media-kit/libmpv-win32-video-build (2023-09-24), '
    'https://github.com/media-kit/libmpv-darwin-build (v0.6.0), '
    'https://github.com/media-kit/libmpv-android-video-build (v1.1.7), '
    'https://github.com/alexmercerind/flutter-windows-ANGLE-OpenGL-ES (v1.0.1). '
    'Elenco e verifica in third_party/README.md nel repository di Palinsestra.';

/// Un componente nativo incluso nei pacchetti dell'app, con i suoi testi di
/// licenza (file in `assets/licenses/`, mostrati uno dopo l'altro).
class NativeComponent {
  const NativeComponent(this.name, this.license, this.platforms, this.files);

  final String name;

  /// Identificatore SPDX (o descrizione breve) della licenza scelta.
  final String license;

  /// Sistemi nei cui pacchetti è incluso.
  final String platforms;
  final List<String> files;
}

const _all = 'Windows, macOS, iOS, Android';
const _noAndroid = 'Windows, macOS, iOS';
const _win = 'Windows';
const _desktop = 'Windows, macOS, Linux';

/// Componenti nativi distribuiti con l'app. Su Linux libmpv è quello di
/// sistema (non incluso). Le librerie Dart/Flutter le aggiunge Flutter da sé.
const nativeComponents = <NativeComponent>[
  NativeComponent('Palinsestra', 'GPL-3.0-or-later', 'tutti', ['GPL-3.0']),
  NativeComponent('SQLite', 'Pubblico dominio', 'tutti', ['sqlite.NOTICE']),
  NativeComponent('mpv (libmpv)', 'LGPL-2.1-or-later', _all, [
    'mpv.Copyright',
    'LGPL-2.1',
  ]),
  NativeComponent('FFmpeg', 'LGPL-3.0-or-later', _all, [
    'ffmpeg.LICENSE',
    'LGPL-3.0',
    'GPL-3.0',
  ]),
  NativeComponent('libass', 'ISC', _all, ['libass.COPYING']),
  NativeComponent('FreeType', 'FTL', _all, [
    'freetype.LICENSE',
    'freetype.FTL',
  ]),
  NativeComponent('HarfBuzz', 'MIT', _all, ['harfbuzz.COPYING']),
  NativeComponent('FriBidi', 'LGPL-2.1-or-later', _all, ['LGPL-2.1']),
  NativeComponent('Mbed TLS', 'Apache-2.0', _all, ['mbedtls.LICENSE']),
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
  NativeComponent('XZ Utils (liblzma)', '0BSD', _win, [
    'xz.COPYING',
    'xz.COPYING.0BSD',
  ]),
  NativeComponent('Expat', 'MIT', _win, ['expat.COPYING']),
  NativeComponent('bzip2', 'bzip2-1.0.6', _win, ['bzip2.COPYING']),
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
  NativeComponent('ANGLE', 'BSD-3-Clause', _win, ['angle.LICENSE']),
  NativeComponent('SwiftShader', 'Apache-2.0', _win, ['Apache-2.0']),
  NativeComponent('Vulkan Loader', 'Apache-2.0', _win, [
    'vulkan-loader.LICENSE',
  ]),
  NativeComponent('libc++ (LLVM)', 'Apache-2.0 WITH LLVM-exception', _win, [
    'libcxx.LICENSE',
  ]),
  NativeComponent('mimalloc', 'MIT', 'Linux', ['mimalloc.LICENSE']),
  // Dentro palinsestra-vpn, il programma della VPN.
  NativeComponent('wireguard-go', 'MIT', _desktop, ['wireguard-go.LICENSE']),
  NativeComponent('gVisor', 'Apache-2.0', _desktop, ['Apache-2.0']),
  NativeComponent('BTree (Google)', 'Apache-2.0', _desktop, ['Apache-2.0']),
  NativeComponent('sing e sing-openvpn', 'GPL-3.0-or-later', _desktop, [
    'sing.LICENSE',
    'GPL-3.0',
  ]),
  NativeComponent('go-krypto', 'MIT', _desktop, ['go-krypto.LICENSE']),
  NativeComponent('go-lzo', 'MIT', _desktop, ['go-lzo.LICENSE']),
  NativeComponent('go-camellia', 'MIT', _desktop, ['go-camellia.LICENSE']),
  NativeComponent('lz4 per Go', 'BSD-3-Clause', _desktop, ['lz4-go.LICENSE']),
  NativeComponent('GMSM', 'Apache-2.0', _desktop, ['Apache-2.0']),
  NativeComponent('certificate-transparency-go', 'Apache-2.0', _desktop, [
    'Apache-2.0',
  ]),
  NativeComponent('Go', 'BSD-3-Clause', _desktop, ['go.LICENSE']),
];

/// Percorso dell'asset di un testo di licenza.
String licenseAsset(String file) => 'assets/licenses/$file.txt';

/// Il componente è incluso nei pacchetti per [platform] (es. `Linux`)?
bool includedIn(NativeComponent c, String platform) =>
    c.platforms == 'tutti' || c.platforms.split(', ').contains(platform);

const _rule =
    '--------------------------------------------------------------'
    '------------------';

/// Testo del file di avvisi per i pacchetti di [platform]: Palinsestra, i
/// componenti nativi inclusi (testi letti con [readText], dal nome del file
/// in `assets/licenses/` senza `.txt`) e, se c'è, l'elenco delle librerie
/// Dart/Flutter preparato da Flutter ([dartNotices], `NOTICES.Z` decompresso).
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
