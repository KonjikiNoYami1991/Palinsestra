<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# Dipendenze native incluse

Qui ci sono i file che le build scaricherebbero da Internet (quasi sempre da GitHub). Avendoli nel
repository, test e build funzionano anche senza rete e restano riproducibili se un URL sparisce.
L'elenco con hash e URL originali è [`deps.tsv`](deps.tsv); lo script è [`tools/deps.sh`](../tools/deps.sh).

| Cartella | Cosa | Versione | Licenza | Usato da |
|---|---|---|---|---|
| `sqlite/` | SQLite, sorgente "amalgamation" | 3.55.0 | pubblico dominio | `package:sqlite3` (`source: source` nei `pubspec.yaml`): tutti i pacchetti, l'app e il server |
| `mimalloc/` | allocatore di memoria, sorgente | 2.1.2 | MIT | build Linux dell'app (`media_kit_libs_linux` 1.2.1) |
| `media_kit/windows/` | libmpv + ANGLE precompilati | 2023-09-24 / 1.0.1 | vedi sotto | build Windows (`media_kit_libs_windows_video` 1.0.11) |
| `media_kit/macos/` | libmpv xcframework (universale) | 0.6.0 | vedi sotto | build macOS (`media_kit_libs_macos_video` 1.1.4) |
| `media_kit/ios/` | libmpv xcframework (dispositivo + simulatore) | 0.6.0 | vedi sotto | build iOS (`media_kit_libs_ios_video` 1.1.4) |
| `media_kit/android/` | libmpv per arm64, armv7, x86_64, x86 | 1.1.7 | vedi sotto | build Android (`media_kit_libs_android_video` 1.3.8) |

Su Linux libmpv non è incluso: si usa quello di sistema (`libmpv-dev`).

## Come vengono usati
- **SQLite**: il build hook di `package:sqlite3` compila `sqlite/sqlite3.c` con le stesse opzioni dei suoi
  binari ufficiali (serve un compilatore C, già richiesto dalle build Flutter). Niente download.
- **Linux, Windows**: `app/linux/CMakeLists.txt` e `app/windows/CMakeLists.txt` copiano gli archivi nella
  cartella di build; media_kit controlla l'MD5 e non scarica nulla.
- **macOS, iOS**: dopo `flutter pub get`, `tools/deps.sh install macos` (o `ios`) mette l'archivio nella
  cache del Makefile di media_kit (dentro la cartella del pacchetto nella pub cache).
- **Android**: `tools/deps.sh install android` copia i `.jar` in `app/build/media_kit_libs_android_video/`
  (da ripetere dopo `flutter clean`). Da collegare a Gradle quando nascerà `app/android/`.

## Comandi
```bash
tools/deps.sh verify            # sha256 di tutti i file + versioni in app/pubspec.lock
tools/deps.sh fetch             # riscarica dagli URL originali i file mancanti o alterati
tools/deps.sh install macos     # oppure ios, android
```

## Dimensioni delle app (Android e iOS)
- Android: i quattro `.jar` pesano ~23 MB compressi. Un APK "universale" li contiene tutti: pubblicare
  con `flutter build appbundle` (lo store consegna solo l'architettura del dispositivo) o con
  `flutter build apk --split-per-abi`. x86/x86_64 servono solo per emulatori e rari box x86.
- iOS: l'xcframework contiene anche le parti per il simulatore, ma nell'app finisce solo quella per il
  dispositivo. Le librerie ffmpeg/libmpv restano comunque la parte più pesante dell'app.

## Licenze dei binari libmpv (da completare, vedi `TODO.md`)
Gli archivi non contengono file di licenza. mpv è GPL-2.0-or-later (LGPL-2.1-or-later se compilato con
`-Dgpl=false`), FFmpeg LGPL-2.1-or-later (GPL se compilato con componenti GPL), ANGLE BSD-3-Clause:
tutte compatibili con la GPL-3.0-or-later di Palinsestra. Va verificata la configurazione esatta nei
repository di build (sorgenti corrispondenti per chi riceve i binari):
- https://github.com/media-kit/libmpv-win32-video-build
- https://github.com/media-kit/libmpv-darwin-build
- https://github.com/media-kit/libmpv-android-video-build
- https://github.com/alexmercerind/flutter-windows-ANGLE-OpenGL-ES

## Aggiornare
1. Aggiornare il pacchetto (`sqlite3` o `media_kit_libs_*`) e leggere nel suo sorgente i nuovi URL e hash.
2. Sostituire i file qui, aggiornare `deps.tsv` (sha256) e le versioni attese in `tools/deps.sh`.
3. `tools/deps.sh verify`. L'archivio di mimalloc è quello generato da GitHub (`archive/refs/tags`); se
   quell'URL non è raggiungibile si ricrea identico con
   `git archive --format=tar.gz --prefix=mimalloc-2.1.2/ v2.1.2` (con `tar.tar.gz.command="gzip -cn"`).
