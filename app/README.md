<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# Palinsestra – app desktop (Flutter)

Per installarla e usarla: [guide](../docs/guide/README.md). Qui ci sono le note per chi sviluppa.

App per Linux, Windows e macOS, più i progetti `android/` (compilato, mai avviato su un dispositivo) e `ios/` (mai
compilato): lista canali a gruppi, player libmpv (media_kit) con failover sicuro tra le varianti dello stesso canale,
guida EPG, registrazioni, editor, VPN. L'elenco di ciò che fa è nel [README](../README.md) del progetto.

## Struttura

- `lib/src/services.dart`: archivi (`LibraryStore`, `EpgStore` nella cartella dei dati),
  `PlaylistLoader`, `RefreshScheduler`, `EpgScheduler`, portachiavi.
- `lib/src/library_controller.dart`: stato della libreria per l'interfaccia (gruppo scelto,
  ricerca, errori, aggiunta/rimozione playlist). Le guide `url-tvg` delle playlist diventano
  sorgenti EPG (credenziali a parte, mai nell'archivio).
- `lib/src/playback.dart`: `PlaybackController` (cosa si guarda, failover) sopra l'interfaccia
  `PlaybackEngine`; `media_kit_engine.dart` è il motore vero (`hwdec=auto-safe`).
- `lib/src/ui/`: pagina principale (gruppi · canali · video), finestre delle playlist.
- `lib/src/android_wltv.dart`: WorldLiveTV su Android. Il sidecar Python gira dentro l'app con Chaquopy (Python 3.11);
  sul computer è un processo a parte. In tutti e due i casi l'interfaccia vede un `WltvCatalog`.

Scorciatoie: `F` o doppio clic sul video = solo video, `Esc` = esci, `PagSu`/`PagGiù` = canale
precedente/successivo.

## Sviluppo

```bash
tools/bootstrap.sh --flutter   # installa Flutter 3.50 in /opt/flutter (una volta)
tools/check.sh app             # formato + analisi + test
cd app && flutter run -d linux # oppure windows / macos
```

Linux: servono `clang cmake ninja-build pkg-config libgtk-3-dev libmpv-dev libsecret-1-dev`
(e un Secret Service attivo, GNOME Keyring o KWallet). Windows: componente C++ ATL di Visual Studio.
Le dipendenze native (SQLite, mimalloc, libmpv per Windows/macOS/iOS/Android) sono incluse in
[`third_party/`](../third_party/README.md): le build Linux e Windows non scaricano nulla; su macOS
eseguire prima `tools/deps.sh install macos` (dopo `flutter pub get`).

Per distribuire una build, aggiungere gli avvisi di licenza accanto all'eseguibile (la CI lo fa già):
`dart tool/notices.dart linux build/linux/x64/release/bundle` (o `windows`/`macos` con la loro cartella).

## Limiti attuali

- Credenziali nel portachiavi del sistema (`KeychainVault`); senza portachiavi (Linux senza Secret
  Service) restano solo in memoria con un avviso. Su macOS non ancora provato su un Mac vero.
- Android: per compilare servono Python 3.11 e `tools/android.sh`; mai avviato su un dispositivo vero.
- Che cosa manca e che cosa non è stato provato: `TODO.md` e la tabella nel [README](../README.md#-che-cosa-è-stato-provato).
