<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# Dipendenze native

I **sorgenti** (SQLite, mimalloc) e tre componenti con licenza permissiva (WebView2, mpegts.js, hls.js) sono nel repository. I programmi
**già compilati da altri** (`media_kit/`, `libmpv/`, `webos/`) no: la compilazione li scarica dai siti di origine, controlla lo sha256 e li
tiene qui, dove git li ignora. Così non ridistribuiamo binari di altri. Serve la rete solo la prima volta.
L'elenco con hash e URL originali è [`deps.tsv`](deps.tsv); lo script è [`tools/deps.sh`](../tools/deps.sh).

| Cartella | Cosa | Versione | Licenza | Usato da |
|---|---|---|---|---|
| `sqlite/` | SQLite, sorgente "amalgamation" | 3.55.0 | pubblico dominio | `package:sqlite3` (`source: source` nei `pubspec.yaml`): tutti i pacchetti, l'app e il server |
| `mimalloc/` | allocatore di memoria, sorgente | 2.1.2 | MIT | build Linux dell'app (`media_kit_libs_linux` 1.2.1) |
| `media_kit/windows/` | libmpv + ANGLE precompilati | 2023-09-24 / 1.0.1 | vedi sotto | build Windows (`media_kit_libs_windows_video` 1.0.11) |
| `libmpv/windows/` | libmpv completa, quella che va nel pacchetto | 2026-11-08 (mpv 0.42.0-5-g55d3feb45c) | GPL-3.0, vedi sotto | build Windows (`app/windows/CMakeLists.txt`) |
| `media_kit/macos/` | libmpv xcframework completa (universale, versione "encodersgpl") | 0.6.0 | vedi sotto | build macOS (`media_kit_libs_macos_video` 1.1.4) |
| `media_kit/ios/` | libmpv xcframework (dispositivo + simulatore) | 0.6.0 | vedi sotto | build iOS (`media_kit_libs_ios_video` 1.1.4) |
| `media_kit/android/` | libmpv per arm64, armv7, x86_64, x86 | 1.1.7 | vedi sotto | build Android (`media_kit_libs_android_video` 1.3.8) |
| `webview2/` | intestazioni e caricatore di WebView2 (il motore è quello di Windows) | 1.0.4443.33 | BSD-3-Clause | build Windows, canali protetti (`app/windows/runner/drm_view.cpp`) |
| `mpegts/` | mpegts.js, lettore di MPEG-TS per il browser | 1.8.2 | Apache-2.0 (dentro ha es6-promise, MIT) | pagina `/tv` del server; dopo un aggiornamento `dart tools/embed_tv.dart` |
| `hls/` | hls.js, lettore HLS per il browser | 1.7.5 | Apache-2.0 | pagina per guardare del server; tolta solo la riga `sourceMappingURL`; dopo un aggiornamento `dart tools/embed_tv.dart` |
| (in `app/assets/drm/`) | Shaka Player, lettore DASH e canali protetti | quella della cartella | Apache-2.0 | app (canali protetti) e pagine del server (DASH): una copia sola, dopo un aggiornamento `dart tools/embed_tv.dart` |
| `webos/` | Python per la TV LG (python-build-standalone, armv7 gnueabi) più `requests`, `urllib3`, `idna`, `charset-normalizer` e `certifi`; `tv/webos/python.js` ne mette nell'ipk solo ciò che serve | 3.12.16 (15/12/2026), requests 2.34.2 | Python PSF-2.0, con OpenSSL Apache-2.0, SQLite pubblico dominio, expat e libffi MIT, bzip2, xz 0BSD, zlib; requests Apache-2.0, urllib3 e charset-normalizer MIT, idna BSD-3-Clause, certifi MPL-2.0: testi in `service/licenses` nell'ipk | ipk della TV LG, componente WorldLiveTV |
| (non in cartella) | Python per Android con Chaquopy, più `requests` e le sue dipendenze: li scarica Gradle da Maven Central e PyPI compilando | Chaquopy 17.2.0, Python 3.11 | Chaquopy MIT, Python PSF-2.0, requests Apache-2.0 | APK Android, componente WorldLiveTV (`app/android/app/build.gradle.kts`) |

Su Linux libmpv non è incluso: si usa quello di sistema (`libmpv-dev`).

## Perché libmpv diverse da quelle di media_kit
Le libmpv scelte da media_kit per Windows e macOS hanno solo i filtri `overlay` ed `equalizer` e nessun muxer: niente
volume livellato (`dynaudnorm`), niente upmix (`pan`), niente Dolby/DTS diretti (`spdif`; su Windows chiederli bloccava
la riproduzione). Al loro posto:
- **macOS**: stessa versione (0.6.0, mpv 0.36, FFmpeg 6.0) e stesso autore, nella variante "encodersgpl", con tutti i
  filtri e i muxer. `tools/deps.sh install macos` la mette dove il Makefile di media_kit cerca la sua.
- **Windows**: build di shinchiro (la base di quelle di media_kit). Dal 31/12/2026 quella dell'8/11/2026 (FFmpeg
  N-128607): con quella di prima (`mpv-dev-x86_64-20240114-git-bd35dc8`, sha256
  `e410207abf4f0d67acf871952fb2090a01714f639358e396864d06705834c13e`) i canali Pluto non partivano. Se quella nuova dà
  problemi si torna a questa, mai a una precedente al 9/1/2024: FFmpeg era compilato con `--enable-nonfree`, e quelle non si
  possono distribuire. Vuole `vulkan-1.dll` accanto (c'è, con ANGLE). Scarica con un suo modulo
  libcurl, che fa partire Rai 4 anche se 4 dei suoi 6 server non rispondono; con un proxy o la VPN l'app lo spegne
  (`curl-enabled=no`), perché chiede comunque al DNS di casa il record HTTPS del sito (letto nei sorgenti di curl,
  `lib/cf-https-connect.c`). I plugin si compilano con la libmpv di media_kit e nel pacchetto si sostituisce solo la dll.
  Quella del 2024 era stata provata con Wine: filtri, upmix, AC-3 compresso, immagine via ANGLE e via software.

## Come vengono usati
- **SQLite**: il build hook di `package:sqlite3` compila `sqlite/sqlite3.c` con le stesse opzioni dei suoi
  binari ufficiali (serve un compilatore C, già richiesto dalle build Flutter). Niente download.
- **Linux, Windows**: `app/linux/CMakeLists.txt` e `app/windows/CMakeLists.txt` mettono gli archivi nella
  cartella di build (su Windows li scarica se mancano); media_kit controlla l'MD5 e non scarica altro.
- **macOS, iOS**: dopo `flutter pub get`, `tools/deps.sh install macos` (o `ios`) scarica l'archivio, se manca, e lo mette nella
  cache del Makefile di media_kit (dentro la cartella del pacchetto nella pub cache).
- **Android**: `tools/deps.sh install android` scarica, se mancano, e copia i `.jar` in `app/build/media_kit_libs_android_video/`
  (da ripetere dopo `flutter clean`). Da collegare a Gradle quando nascerà `app/android/`.

## Comandi
```bash
tools/deps.sh verify            # sha256 dei file presenti + versioni in app/pubspec.lock
tools/deps.sh fetch             # riscarica dagli URL originali i file mancanti o alterati
tools/deps.sh install macos     # oppure ios, android
```

## Dimensioni delle app (Android e iOS)
- Android: i quattro `.jar` pesano ~23 MB compressi. Un APK "universale" li contiene tutti: pubblicare
  con `flutter build appbundle` (lo store consegna solo l'architettura del dispositivo) o con
  `flutter build apk --split-per-abi`. x86/x86_64 servono solo per emulatori e rari box x86.
- iOS: l'xcframework contiene anche le parti per il simulatore, ma nell'app finisce solo quella per il
  dispositivo. Le librerie ffmpeg/libmpv restano comunque la parte più pesante dell'app.

## Licenze dei binari libmpv (verificate il 17/12/2026)
Verifica fatta sui **binari usati**, non solo sulla documentazione: FFmpeg e mpv incorporano licenza,
opzioni di configure e funzioni attive (`strings` sulle librerie).

| Piattaforma | mpv | FFmpeg | Funzione `gpl` di mpv |
|---|---|---|---|
| Windows, nel pacchetto (shinchiro) | GPL-2.0-or-later | `--enable-gpl --enable-version3`, senza `nonfree` (dallo script di build al commit `bda10a28`: la dll non contiene più queste scritte) | presente |
| Windows, solo per compilare (media_kit) | `-Dgpl=false` → LGPL-2.1-or-later | `--disable-gpl --disable-nonfree --enable-version3` → "LGPL version 3 or later" | assente |
| macOS (xcframework "video-encodersgpl") | `-Dgpl=false` | `--enable-gpl --enable-version3` → "GPL version 3 or later" | assente |
| iOS (xcframework "video-default") | `-Dgpl=false` | `--enable-version3` → "LGPL version 3 or later" | assente |
| Android, 4 architetture (flavor "default") | `-Dgpl=false` | `--disable-gpl --disable-nonfree --enable-version3` → "LGPL version 3 or later" | assente |

Su Windows e macOS i pacchetti contengono quindi componenti **GPL** (x264, x265, Rubber Band, ...), tutti "2 o successiva"
e compatibili con la GPL-3.0-or-later di Palinsestra, e **niente "nonfree"**. OpenSSL (Windows) è la 3, Apache-2.0.
Nelle versioni ridotte (iOS, Android, Windows per compilare) niente componenti GPL né "nonfree": rubberband, libdvdnav ecc., pur presenti negli script di
build Windows, non risultano attivi. `--enable-version3` deriva da mbedtls (Apache-2.0) e porta FFmpeg a
LGPLv3+ (il README di libmpv-darwin-build dice LGPL-2.1, ma il binario dichiara v3: vale il binario).

Librerie collegate dentro libmpv (dagli script di build e dall'elenco delle funzioni attive): libass (ISC),
FreeType (FTL, con obbligo di citazione), HarfBuzz (MIT), FriBidi (LGPL-2.1+), mbedtls (Apache-2.0),
dav1d (BSD-2), libxml2 (MIT), uchardet (MPL-1.1/GPL-2/LGPL-2.1, si sceglie LGPL), libpng; solo su Windows
anche lcms2 (MIT), mujs (ISC), libjpeg-turbo (BSD/IJG), libjxl (BSD-3), libarchive (BSD-2), shaderc e
SPIRV-Cross (Apache-2.0), zimg (WTFPL), libiconv (LGPL-2.1+), zlib. ANGLE (Windows): libEGL/libGLESv2
(BSD-3, Google), SwiftShader e loader Vulkan (Apache-2.0), zlib.

**Compatibilità con la GPL-3.0-or-later di Palinsestra: sì** (LGPL v2.1+/v3+, Apache-2.0, BSD, MIT, ISC,
FTL sono compatibili con la GPLv3; la FTL non lo sarebbe con la sola GPLv2).

`d3dcompiler_47.dll` (ANGLE) è un binario **proprietario Microsoft**: **escluso dal pacchetto Windows**
(`app/windows/CMakeLists.txt` lo toglie da `PLUGIN_BUNDLED_LIBRARIES`; la CI controlla che manchi). ANGLE lo
carica dal sistema, dove c'è da Windows 8.1 (Flutter richiede comunque Windows 10+). Resta solo dentro
`ANGLE.7z`, che media_kit vuole intero e che si scarica dal suo autore: non è nel repository.

Windows, libarchive: lo script di build passa `--with-lzo2` (liblzo2 è GPL-2.0), ma liblzo2 **non è nel
binario**: nella dll mancano tutte le stringhe del filtro lzop (l'unico che lo usa) e la firma `liblzo2/`;
il linker (`--gc-sections`, LTO) l'ha scartato. Ricontrollato il 31/12/2026 sulla versione nuova; da rifare a ogni aggiornamento.
Con quella versione sono entrati SVT-AV1, subrandr (e le sue librerie Rust), libsixel, curl con c-ares, libpsl, nghttp2, nghttp3
e ngtcp2; sono usciti rav1e ed Expat. Il commit dello script è l'ultimo prima della data del file: la dll non lo dichiara.

Avvisi nell'app: "Informazioni" → licenze. I testi originali stanno in `app/assets/licenses/` (presi dai
repository ufficiali a dicembre 2026) e l'elenco dei componenti in `app/lib/src/license_data.dart`; un test
controlla che ogni testo citato esista e che nessuno resti inutilizzato. Nei pacchetti di release c'è anche
`THIRD_PARTY_NOTICES.txt` accanto all'eseguibile: lo scrive `dart tool/notices.dart <sistema> <cartella>`
(da `app/`, dopo `flutter build`; in CI è già un passo del workflow `app`). Se cambia una libreria nativa,
aggiornare elenco e testi.

Obblighi quando si distribuiscono le release (vedi `TODO.md`): testi delle licenze e avvisi (LGPL, Apache-2.0,
citazione FreeType) nell'app e nei pacchetti; indicazione delle sorgenti corrispondenti, cioè i repository di
build alle versioni usate (Windows: shinchiro/mpv-winbuild-cmake al commit `bda10a28`;
macOS/iOS: tag `v0.6.0`; Android: tag `v1.1.7`); librerie lasciate sostituibili (collegamento dinamico: già così).
- https://github.com/shinchiro/mpv-winbuild-cmake
- https://github.com/media-kit/libmpv-darwin-build
- https://github.com/media-kit/libmpv-android-video-build
- https://github.com/alexmercerind/flutter-windows-ANGLE-OpenGL-ES

## Aggiornare
1. Aggiornare il pacchetto (`sqlite3` o `media_kit_libs_*`) e leggere nel suo sorgente i nuovi URL e hash.
2. Sostituire i sorgenti qui (i binari no: solo l'URL), aggiornare `deps.tsv` (sha256) e le versioni attese in `tools/deps.sh`.
3. `tools/deps.sh verify`. L'archivio di mimalloc è quello generato da GitHub (`archive/refs/tags`); se
   quell'URL non è raggiungibile si ricrea identico con
   `git archive --format=tar.gz --prefix=mimalloc-2.1.2/ v2.1.2` (con `tar.tar.gz.command="gzip -cn"`).
