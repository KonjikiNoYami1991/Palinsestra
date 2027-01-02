<div align="center">

# 📺 Palinsestra

**La regista dei tuoi canali.**

Lettore IPTV multipiattaforma per playlist **legali**: player completo, guida EPG, editor intelligente,
registrazioni e un server facoltativo per l'homelab.

[🇬🇧 English](README.md) · 🇮🇹 Italiano

</div>

---

<div align="center">

### 📖 [Guide passo passo](docs/guide/README.it.md)

**[Il percorso completo](docs/guide/percorso.md)** · [Le parole, spiegate](docs/guide/parole.md) · [Installare l'app](docs/guide/installare-app.md) · [Primi passi](docs/guide/primi-passi.md) ·
[Usare l'app](docs/guide/usare-app.md) · [Playlist ed editor](docs/guide/playlist.md)<br>
[Installare il server](docs/guide/installare-server.md) · [Usare il server](docs/guide/usare-server.md) ·
[TV LG](docs/guide/tv-lg.md) · [Android TV](docs/guide/android-tv.md) · [Fire TV](docs/guide/fire-tv.md) ·
[Legare tutto insieme](docs/guide/collegare-tutto.md)<br>
[WorldLiveTV](docs/guide/worldlivetv.md) · [Problemi](docs/guide/problemi.md)

[![La finestra principale di Palinsestra](docs/guide/immagini/principale.webp)](docs/guide/README.it.md)

</div>

> ⚠️ **Stato (gennaio 2027):** prima [beta pubblica, la 0.10.1](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest). L'app per computer è completa per le prime prove: su Linux è stata compilata e
> usata con flussi di prova, su macOS **parte e mostra canali veri**, su Windows **si installa e funziona**.
> L'app Android si compila ma non è mai stata avviata su un dispositivo; quella per iPhone non è mai stata compilata. Il dettaglio è in [Che cosa è stato provato](#-che-cosa-è-stato-provato).

## 🚀 Per iniziare

**Un solo comando** da copiare e incollare nel terminale: prendilo da qui, oppure dalla [**pagina dei comandi**](https://konjikinoyami1991.github.io/Palinsestra/?lang=it), che lo scrive con le tue scelte, per l'app e per il server.

### 💻 App sul computer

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

Oppure scarica tu il file, dall'[ultima release](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest) (lì ci sono anche le impronte):

| Computer | File |
|---|---|
| Windows 10/11 | [`palinsestra-windows-x64.zip`](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-windows-x64.zip) |
| macOS | [`palinsestra-macos.zip`](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-macos.zip) |
| Linux (64 bit) | [`palinsestra-linux-x64.tar.gz`](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-linux-x64.tar.gz) |

I pacchetti non sono firmati: scaricati col browser, Windows e macOS mostrano un avviso. Come aprirli, aggiornarli e toglierli: [guida](docs/guide/installare-app.md#-pacchetti-pronti).

### 🔧 App compilata sul tuo computer

Servono diversi GB e più tempo (anche mezz'ora o più), ma poi l'app **si aggiorna da sola** dal pulsante Aggiornamenti. Installa quello che manca e prende il codice più recente.

<details>
<summary><b>🍎 App su macOS</b></summary>

Prima installa **Xcode** dall'App Store e aprilo una volta. Poi, nel Terminale:

```sh
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH" &&
{ command -v brew >/dev/null || { sudo -v && NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"; }; } &&
{ [ -d ~/Palinsestra ] || git clone https://github.com/KonjikiNoYami1991/Palinsestra.git ~/Palinsestra; } &&
~/Palinsestra/install/app.sh --update
```

</details>

<details>
<summary><b>🪟 App su Windows 10/11</b></summary>

In **PowerShell** oppure nel **Prompt dei comandi**: va bene in tutti e due, e non serve aprirli come amministratore.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -Command "cd ~; if (-not (Get-Command git -ErrorAction SilentlyContinue)) { winget install -e --id Git.Git --accept-package-agreements --accept-source-agreements; [Environment]::SetEnvironmentVariable('Path', [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User'), 'Process') }; if (-not (Test-Path Palinsestra)) { git clone https://github.com/KonjikiNoYami1991/Palinsestra.git Palinsestra }; powershell -NoProfile -ExecutionPolicy Bypass -File Palinsestra\install\app.ps1 -Update"
```

</details>

<details>
<summary><b>🐧 App su Linux</b></summary>

```sh
{ command -v git >/dev/null || { $(command -v sudo) apt-get update && $(command -v sudo) apt-get install -y git; }; } &&
{ [ -d ~/Palinsestra ] || git clone https://github.com/KonjikiNoYami1991/Palinsestra.git ~/Palinsestra; } &&
~/Palinsestra/install/app.sh --update
```

Per Debian e Ubuntu; per Fedora, Arch e openSUSE cambia la prima riga: vedi la [guida](docs/guide/installare-app.md#-linux).

</details>

### 🗄️ Server

Questi comandi compilano il codice più recente; rilanciati, lo aggiornano.

<details>
<summary><b>🐳 Server con Docker</b></summary>

Docker dev'essere già installato.

```sh
{ command -v git >/dev/null || { $(command -v sudo) apt-get update && $(command -v sudo) apt-get install -y git; }; } &&
{ [ -d ~/Palinsestra ] || git clone https://github.com/KonjikiNoYami1991/Palinsestra.git ~/Palinsestra; } &&
~/Palinsestra/install/server-docker.sh --update
```

</details>

<details>
<summary><b>🧱 Server su Proxmox VE (crea da solo il container LXC)</b></summary>

Nella **Shell** dell'host Proxmox, come root. [Guida](docs/guide/proxmox.md)

```sh
bash <(curl -fsSL https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main/install/proxmox-lxc.sh) --lang it
```

</details>

<details>
<summary><b>🗄️ Server senza Docker (Debian o Ubuntu, anche LXC)</b></summary>

```sh
{ command -v git >/dev/null || { $(command -v sudo) apt-get update && $(command -v sudo) apt-get install -y git; }; } &&
{ [ -d ~/Palinsestra ] || git clone https://github.com/KonjikiNoYami1991/Palinsestra.git ~/Palinsestra; } &&
$(command -v sudo) ~/Palinsestra/install/server-linux.sh --update
```

</details>

🪄 La [**pagina dei comandi**](https://konjikinoyami1991.github.io/Palinsestra/?lang=it#where=proxmox) scrive il comando del server (o il `docker-compose.yml`) con le tue scelte: Proxmox, Linux o Docker. Al container puoi collegare anche NAS e dischi USB, scegliendo dove compaiono.

I comandi del server vanno avanti da soli. Per un'installazione **guidata**, con una domanda alla volta, aggiungi ` --wizard` in fondo.

Non serve un account GitHub.
Gli script parlano **italiano o inglese**, secondo la lingua del sistema; per sceglierla: `--lang it` (`-Lang it` su Windows).

Preferisci vedere prima, o fare a mano? Le guide spiegano ogni passo: [app](docs/guide/installare-app.md),
[server](docs/guide/installare-server.md). Dopo si passa ai [primi passi](docs/guide/primi-passi.md).

### 📱 Su TV e telefoni

Qui non c'è niente da compilare: scarica il file e [mandalo alla TV dalla rete di casa](docs/guide/installare-su-tv.md), senza chiavette.
Preferisci il terminale? [I comandi per TV LG e Android](docs/guide/installare-su-tv.md#️-dal-terminale-di-un-computer).

| Dispositivo | File | Guida |
|---|---|---|
| TV LG (webOS 22 e successivi) | [`palinsestra-tv-lg.ipk`](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-tv-lg.ipk) | [passo passo](docs/guide/tv-lg.md) |
| Android 10 e successivi, Android TV, Google TV, Fire OS 8 e 14 | [`palinsestra-standard.apk`](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-standard.apk) | [passo passo](docs/guide/android-tv.md) |
| Android 8 e 9, Fire OS 7 | [`palinsestra-legacy.apk`](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-legacy.apk) | [passo passo](docs/guide/fire-tv.md) |

Android e Fire TV sono **sperimentali**: l'app si compila ma non è mai stata avviata su un dispositivo vero. Sulle Fire TV con Vega OS non va. Per iPhone non c'è un file.

## ✅ Che cosa fa

### 🎬 Guardare
- **Lettore basato su libmpv**: decodifica hardware o software, header della playlist (`#EXTVLCOPT`, suffisso `|`), scelta
  della qualità, buffer regolabile, **risparmio dati** (fino a 720p o 480p, anche
  solo con i dati mobili; pure sulle TV LG) e **info tecniche** in un pannello a parte (I)
- **Failover sicuro**: se un flusso cade passa a un'altra variante **dello stesso canale**. Se cadono tutte resta lì e
  riprova da solo, mai zapping automatico
- **Pausa della diretta**, con 10 secondi indietro o avanti e ritorno in diretta
- **Replay** (catch-up): "Rivedi" un programma passato o "Dall'inizio" quello in onda, se la playlist lo dichiara (default,
  append, shift, Flussonic, Xtream, vod)
- **Film e serie** dalle liste Xtream Codes (N): locandine, trame, stagioni ed episodi, ricerca, "Continua a guardare"
- **Riquadri** (PiP, tasto Y): fino a 4 canali piccoli in un angolo sopra quello grande, da scambiare con un clic
- **Multiview** fino a 4 canali (V), **finestre staccate** (W) con tutti i comandi e "sempre in primo piano" (A), **mini
  lettore** (P)
- **Audio, sottotitoli e immagine** (T): tracce, lingue preferite, formato, deinterlacciamento, volume livellato
- **Uscita audio** automatica o a scelta: mono, stereo, 5.1, 7.1, oppure Dolby e DTS così come sono al sintoamplificatore
- **Timer di spegnimento**, anche "a fine programma", e "Stai ancora guardando?" a scelta
- **Schermo sempre acceso** durante la visione, fotogramma salvato come immagine (S), barra dei comandi discreta: compare
  solo ai bordi del video e si chiude quando vuoi

### 🗂️ Canali e playlist
- **Playlist da file e link**, in M3U, JSON (JSPF, W3U) o XML (XSPF), accessi **Xtream Codes** (canali in diretta, guida, replay, film e serie), anche FTP, WebDAV e link di Google Drive, Dropbox, OneDrive e Nextcloud; credenziali nel portachiavi e
  originali **mai modificati**
- **Albero dei canali**: le varianti dello stesso canale in una voce sola, nell'ordine della playlist; ordine alfabetico, per
  numero o personalizzato solo se lo scegli tu
- **Ricerca** mentre scrivi, anche con refusi e senza accenti; filtri, più liste di preferiti, numero del canale da tastiera
- **Importazione parziale** (scegli gruppi e canali) e **pulizia dei doppioni**
- **Playlist figlie**: copie logiche di una o più playlist, da mischiare e modificare senza toccare le madri. Seguono i loro
  aggiornamenti tenendo le tue modifiche, oppure restano ferme
- **Editor**: annulla e ripeti illimitati, modifiche in massa, validatore con correzioni rapide, vista grezza del testo M3U,
  **cronologia delle versioni** (chi, quando e che cosa; confronto, nomi e ripristino), esportazione su file (come la vedi o com'è scritta, da ogni app e dalla pagina web) in M3U, M3U per Kodi, JSON o CSV (senza credenziali, salvo tua richiesta)
- **Gestore**: regole automatiche (nascondi, rinomina, sposta), cronologia, confronto, statistiche, copertura della guida,
  salute degli stream, aggiornamento adattivo e profili come "Casa" e "Sport"

### 📅 Guida TV
- **XMLTV** `.xml` e `.xml.gz`, anche enormi, dalla playlist o aggiunta a mano da link o file; più guide con priorità
- **Griglia** con il video in un riquadro e **ricerca** di un programma su tutti i canali
- **Abbinamento** dei canali per `tvg-id`, senza badare alle maiuscole, o per nome con la tua conferma
- **Promemoria** da 1 a 15 minuti prima, anche per tutte le puntate

### ⏺️ Registrazioni
- **Sul computer o sul server**: subito, dalla guida o con **regole automatiche** per le serie (repliche saltate, quante
  conservarne). Sul computer si registra solo con l'app aperta
- **Margini** regolabili prima e dopo, più canali insieme, un solo collegamento se guardi e registri lo stesso canale
- **Controllo continuo dello spazio** e salute della registrazione, con le interruzioni in evidenza, pausa e ripresa
- **Nomi dei file** con data, canale e programma, sempre validi anche su Windows

### 🔐 VPN e canali protetti
- **VPN integrata, OpenVPN e WireGuard** (Windows, macOS, Linux, Android, TV LG e server): importi il file del tuo servizio e scegli quali playlist,
  gruppi o canali ci passano. Si collega e si scollega da sola, senza permessi di amministratore; il blocco se la VPN cade
  è facoltativo. Se vuoi, cerca da sola la VPN giusta per i canali che hai il diritto di vedere anche quando sei all'estero: è spenta di partenza ([guida](docs/guide/usare-app.md))
- **Canali DRM** (Widevine, PlayReady, ClearKey) con i moduli ufficiali del sistema e la licenza del tuo servizio: dentro
  l'app su Windows, Android e TV LG, nel browser su Linux e Mac. Nessuna protezione viene aggirata e questi canali non si registrano
- **Canali su YouTube e Twitch** solo col loro lettore ufficiale, pubblicità compresa, o nella loro app sulle TV. Il flusso non
  viene mai estratto ([guida](docs/guide/usare-app.md))

### 🛋️ Comodità
- **Utenti** con le proprie preferenze, tema chiaro, scuro o di sistema, **backup e ripristino**
- **Si aggiorna da sola**, se compilata da te: avvisa quando c'è una versione nuova e la installa con un clic (provato su Linux)
- **Controllo parentale** con PIN nell'app, sul server e sulla TV LG: canali, gruppi e playlist bloccati, sblocco a tempo. È il server stesso a rifiutare ciò che è bloccato
- **Menù completi**: nella barra di sistema su macOS, nella finestra su Windows e Linux; barra del titolo con canale e
  programma, dei colori del tema (provati su Linux)
- **Scorciatoie personalizzabili** per tastiera e telecomando (tasto `?` per l'elenco) e gesti col dito
- **Accessibilità**: focus visibile, etichette per il lettore di schermo, testo fino al 200%
- **Proxy**, attesa e User-Agent regolabili; i file `.m3u` si aprono con Palinsestra dal gestore dei file

### 🖥️ Palinsestra Server (facoltativo)
- **Una playlist e una guida per tutta la casa**, anche per Kodi, VLC e altri lettori, con una sola connessione per canale
- **Registrazioni** anche a computer spento, failover tra le varianti, backup automatici
- **Pagina web** per playlist, gruppi e ordine dei canali, guide, registrazioni, impostazioni generali e utenti, ognuno con i suoi gruppi
- **TV e altri dispositivi sempre uguali**: li trova in rete e gli porta playlist, gruppi, ordine e numeri, anche se erano spenti
- **Chi si collega ha tutto**, TV LG compresa: registrazioni e regole, replay, film e serie, preferiti, promemoria e punto di
  ripresa in comune

Dettagli tecnici in [`server/README.it.md`](server/README.it.md).

### 🧩 WorldLiveTV
Non hai una lista tua? In **Aggiungi playlist › WorldLiveTV** spunti liste e gruppi del progetto indipendente WorldLiveTV, senza
link da cercare: la playlist si compone da sola e si aggiorna ogni 12 ore, come in Kodi. Vale su Windows, Linux, macOS, dentro
le app per Android e per TV LG e dalla pagina del server; l'iPhone li riceve dal server. Funziona dall'Italia.

Palinsestra non contiene né il componente di WorldLiveTV né le sue liste: li scarica dai suoi autori quando lo attivi tu. Un
[componente separato](sidecar/wltv_resolver/README.md) lo fa lavorare senza Kodi; serve Python, che gli script d'installazione
sistemano da soli (le app per Android e TV LG hanno il loro). [Guida passo per passo](docs/guide/worldlivetv.md).

## 🧪 Che cosa è stato provato

| Parte | Provato | Ancora da provare |
|---|---|---|
| Playlist, guida, libreria, archivi | Test automatici | Playlist e guide vere |
| App su Linux | Compilata, installata e usata con flussi di prova | Canali veri; su Fedora, Arch e openSUSE è provata solo l'installazione del pacchetto; COSMIC e Hyprland |
| App su Windows | Su un PC vero: compilata e installata con lo script, avviata e funzionante; il pacchetto pronto su una macchina di prova | Aggiornamento, registrazioni, VPN, canali DRM |
| App su macOS | Su macOS 27.3: compilata con lo script, avviata, canali veri di una lista gratuita e un flusso diretto in 4K; il pacchetto pronto su un Mac con chip Apple | Mac Intel, aggiornamento, registrazioni, VPN, canali DRM |
| Server | Test automatici; installazione su Ubuntu 24.04 e Debian 13; immagine Docker completa; container LXC su un Proxmox VE 9.3 di prova e su uno di casa | Un NAS vero; ARM (l'immagine Docker ARM64 non è mai stata costruita) |
| VPN | Su Linux con server di prova | Un servizio VPN vero, Windows e macOS |
| Canali DRM | Widevine con licenza vera su una TV LG (La7, Canale 5, TwentySeven) e su Linux (La7) | PlayReady con una licenza vera, Windows, Android, TV LG col server |
| WorldLiveTV | Test automatici; da una rete di casa in Italia (29/12/2026) elenco vero delle liste, uguale a quello di Kodi 21, e 13 canali su 17 che rispondono | Il video a schermo; Mac, Android, un server di casa |
| YouTube e Twitch | Su Linux; su una TV LG vera Twitch funziona, YouTube ha chiesto l'accesso | Windows, macOS, Android |
| Gesti, proxy, preferiti in comune | Test automatici | Uso reale |

## 💻 Piattaforme

| Piattaforma | Stato |
|---|---|
| Linux | Funziona con flussi di prova |
| macOS | Funziona con canali veri (provata su macOS 27.3) |
| Windows | Funziona (provata su un PC vero) |
| TV LG (webOS 22 e successivi) | In prova, da sola (anche preferiti, promemoria, replay, film e serie) o col server; [gestione da telefono o computer, anche dall'app e con le playlist sempre uguali](docs/guide/gestire-da-un-altro-dispositivo.md): [guida](docs/guide/tv-lg.md) |
| Android · Android TV · Google TV | Progetto scritto (gesti, picture-in-picture, telecomando, VPN e WorldLiveTV compresi), compilato, mai avviato; senza cambio automatico 50/60 Hz |
| Fire TV Stick (Fire OS) | Come Android (stessa app) |
| Fire TV con Vega OS | Da valutare (non esegue app Android) |
| iPhone · iPad | Progetto scritto, mai compilato; senza registrazioni, VPN e canali DRM; distribuzione da valutare |
| Apple TV | Rimandata |

Su telefoni e TV, intanto, si possono usare Kodi, VLC e altri lettori collegati al server.

## 🔭 Che cosa manca

- **Prove sul campo**: registrazioni, VPN e canali DRM su Windows e macOS, prima di tutto
- **Telefoni e TV**: provare Android, Android TV e Fire TV su dispositivi veri, compilare iOS, 50/60 Hz automatico
- **Player**: teletext e sottotitoli DVB su canali veri
- **Canali**: LCN di altri paesi (oggi Italia, Francia, Stati Uniti, Hong Kong; solo da fonti che permettono il riuso), playlist da SFTP
- **Server**: impostazioni in comune tra i dispositivi
- **Altro**: pacchetti firmati per i computer, profili per bambini

L'elenco completo è in [`TODO.md`](TODO.md), le fasi nella [roadmap](docs/ROADMAP.md).

## 🏗️ Struttura

| Percorso | Contenuto |
|---|---|
| `app/` | Applicazione Flutter (interfaccia e player tramite media_kit/libmpv) |
| `packages/m3u_core/` | Lettura e scrittura M3U senza perdere un byte (UTF-8, Latin-1, UTF-16) |
| `packages/epg_core/` | Lettura in streaming XMLTV (xml / xml.gz) e archivio della guida |
| `packages/library_core/` | Libreria dei canali: sorgenti, albero, varianti, ordine, failover, playlist figlie |
| `packages/storage_core/` | Cartella dei dati, archivi SQLite, backup, nomi di file sicuri |
| `packages/backend_core/` | Archivi e aggiornamenti in sottofondo, condivisi tra app e server |
| `packages/stream_core/` | Inoltro degli stream, registrazioni e regole, condivisi tra app e server |
| `tv/remote/` | Pagina per gestire le playlist di TV, Android, computer e server da un altro dispositivo |
| `data/lcn/` | Numeri dei canali del digitale terrestre, per paese e regione |
| `tv/webos/` | App per le TV LG, da sola o col server |
| `server/` | [Server facoltativo](server/README.it.md) per homelab |
| `sidecar/wltv_resolver/` | [Risolutore](sidecar/wltv_resolver/README.md) dei link `plugin://` di WorldLiveTV (Python) |
| `vpn/` | Componente della VPN, OpenVPN e WireGuard (Go) |
| `third_party/` | [Dipendenze native](third_party/README.md): SQLite e mimalloc incluse, libmpv scaricata durante la compilazione |
| `install/` | Script d'installazione facoltativi per app e server |
| `tools/` | Strumenti di sviluppo: preparazione, controlli, dipendenze |
| `docs/` | [Guide](docs/guide/README.it.md), [architettura](docs/ARCHITECTURE.md), [dati e backup](docs/DATA_AND_BACKUP.md), [roadmap](docs/ROADMAP.md), [note legali](docs/LEGAL_NOTES.md#italiano), [master per nuove sessioni](docs/MASTER.md) |

## 🛠️ Sviluppo

```bash
tools/bootstrap.sh             # installa il Dart SDK se manca e scarica le dipendenze
tools/bootstrap.sh --flutter   # anche Flutter, per lavorare sull'app
tools/check.sh                 # formato, analisi e test dei pacchetti in packages/
tools/check.sh app             # lo stesso per una parte sola: app, server, sidecar o vpn
```

## ⚖️ Uso legale e declinazione di responsabilità

Palinsestra è **solo un lettore**: non include, non fornisce, non vende, non distribuisce e non
promuove canali, playlist, guide o altri contenuti. Non aggira protezioni DRM né altre misure
tecniche di protezione: i contenuti protetti si riproducono solo con una licenza valida
fornita dal servizio e con i componenti ufficiali previsti, mai rimuovendo o eludendo la protezione.

- **Solo sorgenti legali.** Usa Palinsestra esclusivamente con playlist, flussi e guide che hai il
  diritto di ricevere e guardare (per esempio servizi in chiaro, abbonamenti regolari o contenuti tuoi).
- **La responsabilità è di chi lo usa.** Chi usa il programma risponde, secondo le leggi del proprio
  Paese, delle sorgenti che aggiunge e di ciò che riproduce, registra o condivide. Gli autori e i
  contributori di Palinsestra non controllano né verificano le sorgenti scelte dagli utenti e
  **declinano ogni responsabilità per usi impropri o illeciti** del programma.
- **La VPN è tua.** Palinsestra non fornisce VPN: usa quella che importi tu. Non serve ad avere accesso a contenuti che
  non hai il diritto di vedere: usala solo dove la legge e le condizioni del servizio lo permettono.
- **Nessuna affiliazione.** Palinsestra non è collegato a fornitori IPTV, emittenti, Kodi,
  WorldLiveTV, Xtream Codes, LG o ad altri programmi o servizi citati: i loro nomi servono solo a indicare la
  compatibilità e i marchi appartengono ai rispettivi titolari.
- **Nessuna garanzia.** Il programma è fornito "così com'è", senza garanzie di alcun tipo e senza
  responsabilità per danni derivanti dal suo uso, nei limiti consentiti dalla legge (vedi le
  sezioni 15 e 16 della licenza GPL-3.0).

Dettagli, fonti dei dati e **come chiedere una rimozione**: [note legali](docs/LEGAL_NOTES.md#italiano).

Questa sezione è un avviso informativo e non costituisce consulenza legale.

> **English summary.** Palinsestra is only a media player: it provides no channels, playlists or
> content and does not circumvent DRM (protected content only with a valid licence from the service). Use it only with sources you are legally entitled to access.
> Users are solely responsible for what they add, play, record or share; the authors and
> contributors disclaim any liability for improper or unlawful use. Provided "as is", without
> warranty (GPL-3.0, sections 15–16).

## 📄 Licenza

Copyright (C) 2026 Palinsestra contributors

Palinsestra è software libero: puoi ridistribuirlo e/o modificarlo secondo i termini della
**GNU General Public License** pubblicata dalla Free Software Foundation, versione 3 della
licenza o (a tua scelta) qualsiasi versione successiva (`GPL-3.0-or-later`).

Palinsestra è distribuito nella speranza che sia utile, ma **SENZA ALCUNA GARANZIA**.
Testo completo in [`LICENSE`](LICENSE).
