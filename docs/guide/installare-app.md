<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 🖥️ Installare l'app

[← Tutte le guide](README.it.md) · [🇬🇧 English](en/install-app.md)

**La strada rapida è un comando**, che installa il [pacchetto pronto](#-pacchetti-pronti) per [Windows, macOS o Linux](#con-un-comando) in un minuto circa. Non serve un
account GitHub. Per telefoni e TV: [Android e iPhone](#-android-android-tv-e-iphone-sperimentale).

> [!TIP]
> **Mai aperto un terminale?** Nessun problema: [Le parole, spiegate](parole.md) dice che cos'è, come si apre e come si
> incolla un comando. Non devi capire i comandi né riscriverli: si copiano e si incollano interi.

Preferisci un'app che abbia sempre il codice più recente e **si aggiorni da sola**? Puoi [compilarla sul tuo computer](#-compilare-lapp-sul-tuo-computer), sempre con un
comando: servono più tempo e più spazio.

---

## 📦 Pacchetti pronti

### Con un comando

Questi comandi scaricano il pacchetto pronto dell'ultima versione, ne controllano lo sha256 e lo installano solo per il tuo utente, in un minuto circa. Rilanciati, aggiornano; i tuoi dati restano.

**Windows 10/11, in PowerShell o nel Prompt dei comandi**

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -Command "irm https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main/install/get.ps1 | iex"
```

**macOS, nel Terminale**

```sh
curl -fsSL https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main/install/get.sh | bash
```

**Linux (Intel o AMD a 64 bit)**

```sh
curl -fsSL https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main/install/get.sh | bash
```

✅ **Ha funzionato se** le ultime righe dicono che Palinsestra è installata: la trovi nel menu Start su Windows, nella cartella `Applicazioni` **della tua cartella Inizio** sul
Mac, nel menù delle applicazioni su Linux. Poi passa ai [Primi passi](primi-passi.md). Se avevi già installato l'app compilandola, il comando la lascia com'è:
quella si aggiorna da sola.

Per togliere l'app (playlist e impostazioni restano), su Windows e poi su macOS e Linux:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -Command "& ([scriptblock]::Create((irm https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main/install/get.ps1))) -Uninstall"
```

```sh
curl -fsSL https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main/install/get.sh | bash -s -- --uninstall
```

### A mano

| File | Per |
|---|---|
| [`palinsestra-windows-x64.zip`](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-windows-x64.zip) | Windows 10 e 11 a 64 bit |
| [`palinsestra-macos.zip`](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-macos.zip) | macOS |
| [`palinsestra-linux-x64.tar.gz`](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-linux-x64.tar.gz) | Linux a 64 bit |

Sono sempre i file dell'[ultima release](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest), dove ci sono anche le note e `SHA256SUMS.txt`.

> [!NOTE]
> Il pacchetto per macOS funziona su un Mac vero con chip Apple; quelli per Windows e Linux sono stati installati e avviati solo su macchine di prova. Nessun pacchetto è **firmato**, quindi Windows e macOS
> mostrano un avviso se li scarichi col browser: prosegui solo se vengono da qui. I pacchetti **non si aggiornano dall'app**: per una versione nuova si rilancia il comando, o si riscarica il file.
> Playlist e impostazioni restano, perché stanno altrove.

**Windows**

1. Apri la cartella **Download**, fai clic destro sul file e scegli **Estrai tutto…**.
2. Apri la cartella `Palinsestra` estratta e fai doppio clic su **palinsestra**.
3. Se compare «PC protetto da Windows»: **Ulteriori informazioni**, poi **Esegui comunque**.
4. Se dice che manca un file come `VCRUNTIME140.dll`, installa i [componenti Visual C++ di Microsoft](https://aka.ms/vs/17/release/vc_redist.x64.exe).

**macOS**

1. Fai doppio clic sul file, poi trascina **Palinsestra** in **Applicazioni**.
2. Aprila: la prima volta macOS la blocca. Chiudi l'avviso.
3. Vai in **Impostazioni di Sistema › Privacy e sicurezza**, scorri in basso e premi **Apri comunque**.

**Linux** (una distribuzione recente; la prima riga vale per Debian e Ubuntu), nel [terminale](parole.md):

```sh
sudo apt install libmpv2 libgtk-3-0 libsecret-1-0 libgles2
mkdir -p ~/Apps && tar -xzf palinsestra-linux-x64.tar.gz -C ~/Apps
~/Apps/Palinsestra/palinsestra
```

La seconda riga si dà dalla cartella in cui hai scaricato il file, di solito `cd ~/Scaricati`.

✅ **Ha funzionato se** si apre la finestra di Palinsestra. Passa ai [primi passi](primi-passi.md).

I [canali WorldLiveTV](worldlivetv.md) vogliono anche Python 3.10 o successivo con il modulo `requests`: chi compila l'app li ha senza fare nulla, coi
pacchetti vanno installati ([come](worldlivetv.md#2-controlla-che-sia-tutto-pronto)).

---

## 🔧 Compilare l'app sul tuo computer

Solo se vuoi il codice più recente, o l'app che si aggiorna da sola. Scegli il tuo sistema: [Windows](#-windows) · [macOS](#-macos) · [Linux](#-linux).

Non serve saper programmare, ma servono pazienza e spazio: gli strumenti occupano alcuni GB (di più su Windows e macOS) e la prima volta è la più lunga. Dopo puoi
[recuperare lo spazio](#recuperare-spazio).

Per ogni sistema c'è **un solo comando** che scarica, compila, installa e in seguito **aggiorna**. Crea la cartella `Palinsestra` nella tua cartella Inizio. Se hai già una
copia [scaricata in altro modo](README.it.md#️-scaricare-palinsestra), puoi lanciare lo script direttamente da lì. Prende il posto del pacchetto pronto, se c'era già;
playlist e impostazioni restano.

---

## 🪟 Windows

Windows 10 o 11 a 64 bit.

> [!NOTE]
> Su un PC vero lo script ha compilato e installato l'app, che parte e funziona. Mancano ancora le prove di registrazioni,
> VPN e canali protetti. Se qualcosa si ferma, il messaggio d'errore è prezioso: conservalo.

### Con un comando

1. Apri **PowerShell**: premi il tasto **Windows**, scrivi `powershell` e premi **Invio**. Va bene anche il **Prompt dei
   comandi**, e non serve aprirli come amministratore. Poi copia il comando qui sotto con l'icona dei **due quadratini**
   che compare in alto a destra del riquadro, fai clic nella finestra appena aperta, incolla con **Ctrl + V** e premi
   **Invio**:

   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -Command "cd ~; if (-not (Get-Command git -ErrorAction SilentlyContinue)) { winget install -e --id Git.Git --accept-package-agreements --accept-source-agreements; [Environment]::SetEnvironmentVariable('Path', [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User'), 'Process') }; if (-not (Test-Path Palinsestra)) { git clone https://github.com/KonjikiNoYami1991/Palinsestra.git Palinsestra }; powershell -NoProfile -ExecutionPolicy Bypass -File Palinsestra\install\app.ps1 -Update"
   ```

   Se hai già la cartella: `powershell -ExecutionPolicy Bypass -File install\app.ps1`

2. Lo script fa tutto da solo, **senza chiederti conferme**: installa ciò che manca e prosegue. Se hai Visual Studio,
   chiudilo prima. L'unica cosa che può chiederti è il **permesso di amministratore** di Windows. Ecco che cosa installa,
   accettandone le licenze a nome tuo:

   - **Git** e gli **strumenti C++ di Microsoft**, col Windows SDK (diversi GB). Se hai già Visual Studio, li aggiunge lì;
   - la **Modalità sviluppatore** di Windows, che puoi spegnere dopo l'installazione;
   - **Flutter** e **Go** (per la [VPN dell'app](usare-app.md#️-vpn)), in una cartella a parte, usati solo per compilare;
   - **Python**, se manca, per i [canali WorldLiveTV](worldlivetv.md).

3. **Quanto dura:** la prima volta anche più di mezz'ora, secondo la connessione e il computer. Mentre lavora scorre del
   testo: è normale. Non chiudere la finestra.
4. ✅ **Ha funzionato se** l'ultima riga comincia con **✓** e trovi **Palinsestra** nel menu Start. Se invece comincia con
   **✗**, dice che cosa è andato storto: cercalo in [Problemi e soluzioni](problemi.md#installazione).

Poi vai a [Primi passi](primi-passi.md).

`-ExecutionPolicy Bypass` vale solo per questo comando: non cambia le regole di sicurezza del computer.

<details>
<summary><b>A mano, senza script</b></summary>

1. Installa **Git**: `winget install -e --id Git.Git`
2. Installa **Visual Studio** (la versione Community è gratuita) da
   [visualstudio.microsoft.com](https://visualstudio.microsoft.com/). Nell'installazione spunta **Sviluppo di
   applicazioni desktop con C++** e, nei dettagli a destra, controlla che ci siano **C++ ATL** e **Windows SDK**.
   Visual Studio *Code* è un altro programma e non basta.
3. Attiva la **Modalità sviluppatore**: premi Win+R, scrivi `ms-settings:developers`, dai Invio e sposta
   l'interruttore.
4. Scarica [Flutter 3.50.4 per Windows](https://storage.googleapis.com/flutter_infra_release/releases/stable/windows/flutter_windows_3.50.4-stable.zip)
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

> [!NOTE]
> Su macOS 27.3 l'app si compila con lo script, parte e mostra canali veri. Mancano ancora le prove di aggiornamento,
> registrazioni, VPN e canali protetti. Senza la firma di uno sviluppatore Apple il **portachiavi** potrebbe non essere
> disponibile: in quel caso l'app ti avvisa e ricorda le credenziali solo fino alla chiusura.

### Con un comando

1. Installa **Xcode** dall'App Store: è gratuito ma molto grande, ed è l'unica cosa che lo script non può fare da solo.
   Aprilo una volta e accetta la licenza.
2. Apri il **Terminale** (premi **⌘ + barra spaziatrice**, scrivi `terminale`, premi **Invio**), copia il comando qui sotto
   con l'icona dei due quadratini, incollalo con **⌘ + V** e premi **Invio**:

   ```sh
   export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH" &&
   { command -v brew >/dev/null || { sudo -v && NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"; }; } &&
   { [ -d ~/Palinsestra ] || git clone https://github.com/KonjikiNoYami1991/Palinsestra.git ~/Palinsestra; } &&
   ~/Palinsestra/install/app.sh --update
   ```

   Se hai già la cartella, da lì basta `install/app.sh`.

3. Se manca altro, lo script lo sistema e prosegue: licenza e componenti di Xcode, [Homebrew](https://brew.sh/it/),
   CocoaPods, Flutter. Non chiede conferme, e accetta a nome tuo la licenza di Xcode. Quando serve ti chiede la password
   del Mac: mentre la scrivi non si vede nulla, è normale.

4. ✅ **Ha funzionato se** l'ultima riga comincia con **✓**. Trovi **Palinsestra** nella cartella Applicazioni **della tua
   cartella Inizio** (`~/Applications`), non in quella generale: così non serve la password. Nel Finder: menù **Vai ›
   Inizio**, poi **Applicazioni**. La prima volta può volerci più di mezz'ora.

Poi vai a [Primi passi](primi-passi.md).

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

2. Scarica Flutter 3.50.4: [processori Apple](https://storage.googleapis.com/flutter_infra_release/releases/stable/macos/flutter_macos_arm64_3.50.4-stable.zip)
   oppure [Intel](https://storage.googleapis.com/flutter_infra_release/releases/stable/macos/flutter_macos_3.50.4-stable.zip).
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

Provato su Ubuntu 24.04. Lo script riconosce anche Debian e derivate, Fedora, Arch e openSUSE, dove però non è ancora
stato provato.

Il desktop lo scegli tu: vedi [Desktop provati](#desktop-provati).

### Con un comando

Apri il terminale (**Ctrl + Alt + T**), incolla con **Ctrl + Maiusc + V** e premi **Invio**. Su Debian e Ubuntu, col tuo utente:

```sh
{ command -v git >/dev/null || { $(command -v sudo) apt-get update && $(command -v sudo) apt-get install -y git; }; } &&
{ [ -d ~/Palinsestra ] || git clone https://github.com/KonjikiNoYami1991/Palinsestra.git ~/Palinsestra; } &&
~/Palinsestra/install/app.sh --update
```

Su altri sistemi cambia solo la prima riga:

| Sistema | Prima riga |
|---|---|
| Fedora | `{ command -v git >/dev/null \|\| sudo dnf install -y git; } &&` |
| Arch | `{ command -v git >/dev/null \|\| sudo pacman -S --needed --noconfirm git; } &&` |
| openSUSE | `{ command -v git >/dev/null \|\| sudo zypper --non-interactive install git; } &&` |

Se hai già la cartella, da lì basta `install/app.sh`, **senza** `sudo`.

Se mancano dei pacchetti, lo script ti mostra il comando esatto e li installa con `sudo`, che può chiederti la password:
mentre la scrivi non si vede nulla, è normale.

✅ **Ha funzionato se** l'ultima riga comincia con **✓** e trovi **Palinsestra** nel menù delle applicazioni. Poi vai a
[Primi passi](primi-passi.md).

Per conservare le password delle playlist serve un portachiavi attivo: GNOME e KDE lo hanno già (GNOME Keyring,
KWallet). Con i desktop più leggeri può mancare: installa GNOME Keyring, oppure attiva in KeePassXC l'integrazione con il
servizio segreti (Secret Service). Senza, l'app funziona ma dimentica le credenziali alla chiusura, e te lo dice: non le scrive mai in chiaro.

### Desktop provati

| Desktop | Barra del titolo | «Sempre in primo piano» e mini lettore |
|---|---|---|
| GNOME, Budgie | dell'app, con canale e programma | su X11 sì · su Wayland li attivi dal desktop |
| KDE Plasma | del desktop | su X11 sì · su Wayland li attivi dal desktop |
| Xfce, MATE, Cinnamon, LXQt (Openbox) | del desktop | sì |
| labwc (Wayland) | del desktop | li attivi dal desktop |
| Sway, i3 | del desktop | rendi la finestra flottante |

Provati con il loro gestore delle finestre, non con il desktop completo. COSMIC e Hyprland dovrebbero comportarsi come KDE
su Wayland e come Sway, ma non li abbiamo provati.

Con Wayland nessuna app può mettersi da sola sopra le altre: se scegli «Sempre in primo piano», Palinsestra ti dice come
fare. Di solito basta il tasto destro sulla barra del titolo. Il tema «Sistema» segue quello chiaro o scuro del desktop.

<details>
<summary><b>A mano, senza script</b></summary>

1. Installa i pacchetti necessari. Su Ubuntu e Debian:

   ```sh
   sudo apt update
   sudo apt install curl git unzip xz-utils clang g++ cmake ninja-build pkg-config \
     libgtk-3-dev libmpv-dev libsecret-1-dev python3 python3-requests
   ```

   (`python3-requests` serve solo ai canali WorldLiveTV.)

2. Scarica Flutter 3.50.4 nella tua cartella:

   ```sh
   curl -L https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_3.50.4-stable.tar.xz | tar -xJ -C ~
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
> La versione **Android** si compila, ma nessuno l'ha ancora provata su un dispositivo vero; quella per **iPhone** non è
> mai stata compilata. Aspettati qualche intoppo.

**Su Android non devi creare niente:** scarica il file e [installalo dalla rete di casa](installare-su-tv.md), senza chiavette. Ci sono due
versioni dell'app, con le stesse funzioni:

| Dispositivo | File |
|---|---|
| Android 10 o più recente | [`palinsestra-standard.apk`](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-standard.apk) |
| Android 8 e 9, Fire TV con Fire OS 7 | [`palinsestra-legacy.apk`](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-legacy.apk): usa meno memoria e un modo più leggero di mostrare il video |

Android 7 e precedenti non sono supportati. Se il dispositivo si aggiorna ad Android 10, installa l'altra versione sopra
la prima: liste e preferenze restano.

La [VPN dell'app](usare-app.md#️-vpn) c'è su Android (telefoni, TV, box, Fire TV). Si registra **solo con l'app aperta e in primo piano**. I canali
[WorldLiveTV](worldlivetv.md) funzionano dentro l'app, senza server: porta con sé il suo Python, e per questo ogni `.apk` pesa circa 64 MB.

<details>
<summary><b>Creare da te i file per Android</b></summary>

1. Installa Flutter 3.50.4 come per il tuo sistema, qui sopra, e [Android Studio](https://developer.android.com/studio),
   che porta con sé gli strumenti di Android; poi lancia `flutter doctor --android-licenses`. Servono anche **Python 3.11**
   (proprio la 3.11: prepara la parte dell'app che apre i canali WorldLiveTV), **Go** per la VPN, e Internet durante la compilazione;
2. dalla cartella `Palinsestra`:

   ```sh
   tools/android.sh
   ```

   Su Windows lancialo da Git Bash. Con `tools/android.sh legacy` crei solo la versione per i dispositivi vecchi;
3. [installa sul dispositivo](installare-su-tv.md) i file di `app/build/apk/`. Sono firmati con la chiave di prova del tuo computer: gli
   aggiornamenti vanno creati sullo stesso computer, altrimenti Android chiede di disinstallare prima l'app. Se hai una
   chiave tua, indica il suo `key.properties` con `PALINSESTRA_ANDROID_KEY=/percorso/key.properties tools/android.sh`.

</details>

**iPhone e iPad.** Serve un Mac con Xcode: `tools/deps.sh install ios`, poi apri `app/ios/Runner.xcworkspace`, scegli il
tuo Apple ID in **Signing & Capabilities** e avvia sul telefono collegato. Non c'è un download perché Apple vuole che l'app sia firmata da
Xcode col tuo Apple ID, e con un account gratuito [la firma scade](https://developer.apple.com/forums/thread/761325) e l'app va
reinstallata. Su iPhone non c'è la VPN dell'app (usa quella del sistema), non si registra, e i canali WorldLiveTV arrivano solo
[dal server](worldlivetv.md#con-il-server).

---

## 🔄 Aggiornare

**Col pacchetto pronto**, chiudi Palinsestra e rilancia [lo stesso comando](#con-un-comando) dell'installazione: scarica l'ultima release. Questa app non ha un aggiornamento
suo.

**Se hai compilato l'app, fa tutto da sola, senza terminale.** Nella barra sopra l'elenco dei canali c'è sempre il pulsante **Aggiornamenti** (una
freccia verso il basso dentro un riquadro). All'apertura e ogni 6 ore l'app controlla da sola: quando c'è una versione nuova
sul pulsante compare un pallino e sopra i canali un avviso.

1. Premi **Aggiorna**, nell'avviso o nella finestra che apre il pulsante. L'app prepara la versione nuova su questo
   computer: ci vuole qualche minuto e intanto puoi guardare. La finestra dice a che passo è (1 di 3: scarica; 2: prepara
   gli strumenti; 3: compila, la parte più lunga) e da quanti minuti lavora.
2. Quando è pronta premi **Riavvia adesso**: Palinsestra si chiude e si riapre aggiornata, e te lo conferma con un avviso.
   Oppure premi **Più tardi**: si installa da sola quando la chiudi.

La stessa finestra, che si apre anche da **Aiuto → Aggiornamenti…** (su Mac dal menù **Palinsestra**) e da **Impostazioni →
Aggiornamenti**, mostra la **versione installata**, quella nuova con l'elenco delle modifiche, l'ora dell'ultimo controllo
e **Controlla adesso**. Lì si spegne anche il controllo automatico.

Se qualcosa non riesce, resta la versione di prima: l'app dice perché in parole semplici e mostra il comando da usare se
proprio non ne vuole sapere. Funziona se hai installato con lo script da una copia scaricata con
Git, come fanno i comandi di questa pagina.

> [!NOTE]
> Se hai installato Palinsestra prima di questa novità, aggiorna ancora una volta col comando: dalla volta dopo ci pensa l'app.
> Provato finora solo su Linux.

**L'app compilata, col comando.** Chiudi Palinsestra e incolla di nuovo lo stesso comando dell'installazione. Oppure, dalla sua cartella:

| Sistema | Comando |
|---|---|
| macOS, Linux | `install/app.sh --update` |
| Windows | `powershell -ExecutionPolicy Bypass -File install\app.ps1 -Update` |

Gli strumenti già scaricati si riusano; playlist, preferiti e impostazioni restano. A mano: `git pull`, poi di nuovo i
comandi di compilazione.

**Se avevi scaricato lo ZIP**, la prima volta lo stesso comando crea una copia che si può aggiornare, `Palinsestra` nella tua
cartella Inizio. Da lì in poi usa quella: la cartella dello ZIP si può cancellare.

## 🗑️ Disinstallare

Il pacchetto pronto: [i comandi sono qui](#con-un-comando). L'app compilata, dalla cartella `Palinsestra`:

| Sistema | Comando |
|---|---|
| Windows | `powershell -ExecutionPolicy Bypass -File install\app.ps1 -Uninstall` |
| macOS, Linux | `install/app.sh --uninstall` |

**I tuoi dati restano**, così puoi reinstallare senza ricominciare. Se vuoi eliminare anche quelli, cancella tu la
[cartella dei dati](usare-app.md#-dove-stanno-i-miei-dati).

### Recuperare spazio

Solo se hai compilato l'app. Dopo l'installazione puoi cancellare gli strumenti; al prossimo aggiornamento si riscaricheranno.

| Sistema | Flutter e Go scaricati dallo script | File della compilazione |
|---|---|---|
| Windows | `%LOCALAPPDATA%\palinsestra-build` | `app\build` |
| macOS, Linux | `~/.cache/palinsestra-build` | `app/build` |

---

**Avanti:** [Primi passi →](primi-passi.md)
