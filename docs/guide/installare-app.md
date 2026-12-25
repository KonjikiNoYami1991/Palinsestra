<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
[← Tutte le guide](README.md)

# 🖥️ Installare l'app

Scegli il tuo sistema: [Windows](#-windows) · [macOS](#-macos) · [Linux](#-linux) ·
[Android e iPhone](#-android-android-tv-e-iphone-sperimentale)

Non c'è ancora un programma già pronto: l'app si **compila sul tuo computer**. Non serve saper programmare, ma
servono pazienza e spazio: gli strumenti occupano alcuni GB (di più su Windows e macOS) e la prima volta è la più
lunga. Dopo puoi [recuperare lo spazio](#recuperare-spazio).

**Prima di tutto** [scarica Palinsestra](README.md#️-scaricare-palinsestra) e apri un terminale nella sua cartella.

---

## 🪟 Windows

Windows 10 o 11 a 64 bit.

> [!WARNING]
> La versione attuale non è ancora stata provata su Windows, script compreso. Se qualcosa si ferma, il messaggio
> d'errore è prezioso: conservalo.

### Con lo script

1. Se non hai Git, installalo dal terminale e poi **riapri il terminale**:

   ```powershell
   winget install -e --id Git.Git
   ```

2. Dalla cartella `Palinsestra`:

   ```powershell
   powershell -ExecutionPolicy Bypass -File install\app.ps1
   ```

3. Lo script controlla che cosa manca e chiede conferma prima di ogni download. Durante il percorso Windows può
   chiederti due cose:
   - il **permesso di amministratore** per gli strumenti C++ di Microsoft (diversi GB);
   - di attivare la **Modalità sviluppatore**: lo script apre la pagina giusta delle Impostazioni, tu sposti
     l'interruttore e torni al terminale.

   Ti propone anche **Python**, che serve solo ai [canali WorldLiveTV](worldlivetv.md), e **Go** (circa 80 MB), che
   serve a compilare la [VPN dell'app](usare-app.md#️-vpn). Se non ti interessano, rispondi di no.

4. Alla fine trovi **Palinsestra** nel menu Start.

`-ExecutionPolicy Bypass` vale solo per questo comando: non cambia le regole di sicurezza del computer.

<details>
<summary><b>A mano, senza script</b></summary>

1. Installa **Git**: `winget install -e --id Git.Git`
2. Installa **Visual Studio** (la versione Community è gratuita) da
   [visualstudio.microsoft.com](https://visualstudio.microsoft.com/). Nell'installazione spunta **Sviluppo di
   applicazioni desktop con C++** e, nei dettagli a destra, anche **C++ ATL** per gli strumenti più recenti.
   Visual Studio *Code* è un altro programma e non basta.
3. Attiva la **Modalità sviluppatore**: premi Win+R, scrivi `ms-settings:developers`, dai Invio e sposta
   l'interruttore.
4. Scarica [Flutter 3.50.3 per Windows](https://storage.googleapis.com/flutter_infra_release/releases/stable/windows/flutter_windows_3.50.3-stable.zip)
   ed estrailo in una cartella tua, per esempio `C:\flutter` (non in `Programmi`).
5. Dalla cartella `Palinsestra`:

   ```powershell
   cd app
   C:\flutter\bin\flutter.bat pub get --enforce-lockfile
   C:\flutter\bin\flutter.bat build windows --release
   ```

6. L'app è `app\build\windows\x64\runner\Release\palinsestra.exe`. Sposta dove vuoi **tutta** la cartella
   `Release`, non solo il file `.exe`, e crea un collegamento.

</details>

---

## 🍎 macOS

macOS 12 o successivo, processore Apple o Intel.

> [!WARNING]
> La versione attuale non è ancora stata provata su un Mac, script compreso. Un limite prevedibile: senza la firma
> di uno sviluppatore Apple il **portachiavi** potrebbe non essere disponibile. In quel caso l'app ti avvisa e ricorda
> le credenziali solo fino alla chiusura.

### Con lo script

1. Installa **Xcode** dall'App Store: è gratuito ma molto grande, ed è l'unica cosa che lo script non può fare da solo.
2. Dalla cartella `Palinsestra`:

   ```sh
   install/app.sh
   ```

3. Se manca altro, lo script lo sistema e prosegue: licenza e componenti di Xcode, [Homebrew](https://brew.sh/it/),
   CocoaPods, Flutter. Chiede conferma prima di ogni passo e, quando serve, la password del Mac: mentre la scrivi non si
   vede nulla, è normale.

4. Trovi **Palinsestra** nella cartella Applicazioni **della tua cartella Inizio** (`~/Applications`), non in
   quella generale: così non serve la password.

<details>
<summary><b>A mano, senza script</b></summary>

1. Installa Xcode dall'App Store, poi nel Terminale completa Xcode e aggiungi CocoaPods, con
   [Homebrew](https://brew.sh/it/):

   ```sh
   sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
   sudo xcodebuild -license accept      # accetti la licenza di Xcode
   sudo xcodebuild -runFirstLaunch
   brew install cocoapods
   ```

2. Scarica Flutter 3.50.3: [processori Apple](https://storage.googleapis.com/flutter_infra_release/releases/stable/macos/flutter_macos_arm64_3.50.3-stable.zip)
   oppure [Intel](https://storage.googleapis.com/flutter_infra_release/releases/stable/macos/flutter_macos_3.50.3-stable.zip).
   Estrailo nella tua cartella Inizio, così da avere `~/flutter`.
3. Dalla cartella `Palinsestra`:

   ```sh
   export PATH="$HOME/flutter/bin:$PATH"
   (cd app && flutter pub get --enforce-lockfile)
   tools/deps.sh install macos
   (cd app && flutter build macos --release)
   mkdir -p ~/Applications
   cp -R app/build/macos/Build/Products/Release/Palinsestra.app ~/Applications/
   ```

</details>

---

## 🐧 Linux

Provato su Ubuntu 24.04. Lo script riconosce anche Debian e derivate, Fedora e Arch, dove però non è ancora stato
provato.

### Con lo script

Dalla cartella `Palinsestra`, **senza** `sudo`:

```sh
install/app.sh
```

Se mancano dei pacchetti, lo script ti mostra il comando esatto e chiede il permesso prima di usare `sudo`. Alla
fine trovi **Palinsestra** nel menù delle applicazioni.

Per conservare le password delle playlist serve un portachiavi attivo: GNOME e KDE lo hanno già (GNOME Keyring,
KWallet). Senza, l'app funziona ma dimentica le credenziali alla chiusura, e te lo dice.

<details>
<summary><b>A mano, senza script</b></summary>

1. Installa i pacchetti necessari. Su Ubuntu e Debian:

   ```sh
   sudo apt update
   sudo apt install curl git unzip xz-utils clang g++ cmake ninja-build pkg-config \
     libgtk-3-dev libmpv-dev libsecret-1-dev python3 python3-requests
   ```

   (`python3-requests` serve solo ai canali WorldLiveTV.)

2. Scarica Flutter 3.50.3 nella tua cartella:

   ```sh
   curl -L https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_3.50.3-stable.tar.xz | tar -xJ -C ~
   export PATH="$HOME/flutter/bin:$PATH"
   ```

3. Dalla cartella `Palinsestra`, compila e avvia:

   ```sh
   cd app
   flutter pub get --enforce-lockfile
   flutter build linux --release
   build/linux/x64/release/bundle/palinsestra
   ```

La cartella `bundle` è l'app completa: puoi spostarla dove vuoi, purché intera.

</details>

---

## 🛡️ Il componente della VPN, a mano

Gli script lo preparano da soli. Se compili a mano e vuoi la [VPN dell'app](usare-app.md#️-vpn), installa
[Go 1.27.5](https://go.dev/dl/) o successivo, poi dalla cartella `Palinsestra`:

| Sistema | Comandi |
|---|---|
| Windows | `cd vpn`, poi `go build -trimpath -ldflags "-s -w -H=windowsgui" -o palinsestra-vpn.exe .` |
| macOS, Linux | `cd vpn`, poi `go build -trimpath -ldflags "-s -w" -o palinsestra-vpn .` |

Sposta il file accanto al programma dell'app: nella cartella `Release` su Windows, in `bundle` su Linux, in
`Palinsestra.app/Contents/MacOS` su Mac. Su Mac va poi rifirmata l'app, come fa
[`install/app.sh`](../../install/app.sh).

---

## 📱 Android, Android TV e iPhone (sperimentale)

> [!WARNING]
> I progetti sono pronti, ma **nessuno li ha ancora compilati**: aspettati qualche intoppo. Non ci sono script.

**Android, Android TV e Fire TV** (la stessa app per tutti):

1. installa Flutter 3.50.3 come per il tuo sistema, qui sopra, e [Android Studio](https://developer.android.com/studio),
   che porta con sé gli strumenti di Android; poi lancia `flutter doctor --android-licenses`;
2. dalla cartella `Palinsestra`:

   ```sh
   cd app
   flutter pub get --enforce-lockfile
   flutter build apk --release --split-per-abi
   ```

3. copia sul dispositivo il file adatto da `app/build/app/outputs/flutter-apk/`: di solito quello `arm64-v8a`, su molte
   Fire TV Stick quello `armeabi-v7a`. È firmato con una chiave di prova: va bene per te, non per un negozio di app.

**iPhone e iPad** (serve un Mac con Xcode): `tools/deps.sh install ios`, poi apri `app/ios/Runner.xcworkspace`, scegli il
tuo Apple ID in **Signing & Capabilities** e avvia sul telefono collegato.

Sui telefoni non c'è la VPN dell'app: usa quella del sistema. Si registra **solo con l'app aperta e in primo piano**, e su iPhone non si registra affatto. I canali
WorldLiveTV passano solo dal [server](worldlivetv.md#con-il-server).

---

## 🔄 Aggiornare

Chiudi Palinsestra, poi dalla sua cartella:

| Sistema | Comando |
|---|---|
| macOS, Linux | `install/app.sh --aggiorna` |
| Windows | `git pull`, poi di nuovo lo script |

Gli strumenti già scaricati si riusano; playlist, preferiti e impostazioni restano. A mano: `git pull`, poi di nuovo i
comandi di compilazione.

**Se avevi scaricato lo ZIP**, la prima volta `--aggiorna` crea una copia che si può aggiornare, in `~/Palinsestra`, e apre
il browser per farti entrare in GitHub. Da lì in poi usa quella: la cartella dello ZIP si può cancellare.

## 🗑️ Disinstallare

| Sistema | Comando |
|---|---|
| Windows | `powershell -ExecutionPolicy Bypass -File install\app.ps1 -Disinstalla` |
| macOS, Linux | `install/app.sh --disinstalla` |

**I tuoi dati restano**, così puoi reinstallare senza ricominciare. Se vuoi eliminare anche quelli, cancella tu la
[cartella dei dati](usare-app.md#-dove-stanno-i-miei-dati).

### Recuperare spazio

Dopo l'installazione puoi cancellare gli strumenti; al prossimo aggiornamento si riscaricheranno.

| Sistema | Flutter e Go scaricati dallo script | File della compilazione |
|---|---|---|
| Windows | `%LOCALAPPDATA%\palinsestra-build` | `app\build` |
| macOS, Linux | `~/.cache/palinsestra-build` | `app/build` |

---

**Avanti:** [Primi passi →](primi-passi.md)
