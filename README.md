<div align="center">

# 📺 Palinsestra

**La regista dei tuoi canali.**

Lettore IPTV multipiattaforma per playlist **legali**: player completo, guida EPG, editor intelligente,
registrazioni e un server facoltativo per l'homelab.

🇮🇹 Italiano · [🇬🇧 English](README.en.md)

</div>

---

<div align="center">

### 📖 [Guide passo passo](docs/guide/README.md)

[Installare l'app](docs/guide/installare-app.md) · [Primi passi](docs/guide/primi-passi.md) ·
[Usare l'app](docs/guide/usare-app.md) · [Playlist ed editor](docs/guide/playlist.md)<br>
[Installare il server](docs/guide/installare-server.md) · [Usare il server](docs/guide/usare-server.md) ·
[WorldLiveTV](docs/guide/worldlivetv.md) · [Problemi](docs/guide/problemi.md)

[![La finestra principale di Palinsestra](docs/guide/immagini/principale.webp)](docs/guide/README.md)

</div>

> ⚠️ **Stato (dicembre 2026):** in sviluppo. L'app per computer è completa per le prime prove: su Linux è stata compilata e
> usata con flussi di prova, su Windows e macOS **non è mai stata avviata**, e nessuna versione ha ancora visto canali veri.
> Android e iOS hanno il progetto, mai compilato. Il dettaglio è in [Che cosa è stato provato](#-che-cosa-è-stato-provato).

## 🚀 Per iniziare

Non c'è un programma già pronto da scaricare: app e server **si compilano sul tuo computer**. Ci pensa uno script, che
controlla che cosa manca. Dalla cartella del progetto:

| Che cosa | Comando | Guida |
|---|---|---|
| App su Windows 10/11 | `powershell -ExecutionPolicy Bypass -File install\app.ps1` | [Windows](docs/guide/installare-app.md#-windows) |
| App su Linux | `install/app.sh` | [Linux](docs/guide/installare-app.md#-linux) |
| App su macOS | `install/app.sh` | [macOS](docs/guide/installare-app.md#-macos) |
| Server con Docker | `install/server-docker.sh` | [Docker](docs/guide/installare-server.md#-strada-a-docker) |
| Server senza Docker (anche LXC) | `install/server-linux.sh` | [Linux con systemd](docs/guide/installare-server.md#-strada-b-senza-docker) |

Gli script `.sh` accettano `--prova`: mostrano che cosa farebbero, senza fare nulla. Poi si passa ai
[primi passi](docs/guide/primi-passi.md).

## ✅ Che cosa fa

### 🎬 Guardare
- **Lettore basato su libmpv**: decodifica hardware o software, header della playlist (`#EXTVLCOPT`, suffisso `|`), scelta
  della qualità, buffer regolabile, risparmio dati e statistiche del flusso (tasto I)
- **Failover sicuro**: se un flusso cade passa a un'altra variante **dello stesso canale**. Se cadono tutte resta lì e
  riprova da solo, mai zapping automatico
- **Pausa della diretta**, con 10 secondi indietro o avanti e ritorno in diretta
- **Replay** (catch-up): "Rivedi" un programma passato o "Dall'inizio" quello in onda, se la playlist lo dichiara (default,
  append, shift, Flussonic, Xtream, vod)
- **Multiview** fino a 4 canali (tasto V), **finestre staccate** (W) e **mini lettore** sempre in primo piano (P)
- **Audio, sottotitoli e immagine** (T): tracce, lingue preferite, formato, deinterlacciamento, volume livellato
- **Timer di spegnimento**, anche "a fine programma", e "Stai ancora guardando?" a scelta
- **Schermo sempre acceso** durante la visione, fotogramma salvato come immagine (S), barra informazioni che sparisce da sola

### 🗂️ Canali e playlist
- **Playlist da file e link**, anche FTP, WebDAV e link di Google Drive, Dropbox, OneDrive e Nextcloud; credenziali nel portachiavi e
  originali **mai modificati**
- **Albero dei canali**: le varianti dello stesso canale in una voce sola, nell'ordine della playlist; ordine alfabetico, per
  numero o personalizzato solo se lo scegli tu
- **Ricerca** mentre scrivi, anche con refusi e senza accenti; filtri, più liste di preferiti, numero del canale da tastiera
- **Importazione parziale** (scegli gruppi e canali) e **pulizia dei doppioni**
- **Playlist figlie**: copie logiche di una o più playlist, da mischiare e modificare senza toccare le madri. Seguono i loro
  aggiornamenti tenendo le tue modifiche, oppure restano ferme
- **Editor**: annulla e ripeti illimitati, modifiche in massa, validatore con correzioni rapide, vista grezza del testo M3U,
  versioni salvate, esportazione in M3U, M3U per Kodi, JSON o CSV (senza credenziali, salvo tua richiesta)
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
- **VPN integrata, OpenVPN e WireGuard** (Windows, macOS, Linux): importi il file del tuo servizio e scegli quali playlist,
  gruppi o canali ci passano. Si collega e si scollega da sola, senza permessi di amministratore; il blocco se la VPN cade
  è facoltativo. Se un canale è bloccato per Paese prova da sola la VPN di quel Paese e se lo ricorda ([guida](docs/guide/usare-app.md))
- **Canali DRM** (Widevine, PlayReady, ClearKey) con i moduli ufficiali del sistema e la licenza del tuo servizio: dentro
  l'app su Windows e Android, nel browser su Linux e Mac. Nessuna protezione viene aggirata e questi canali non si registrano

### 🛋️ Comodità
- **Utenti** con le proprie preferenze, tema chiaro, scuro o di sistema, **backup e ripristino**
- **Controllo parentale** con PIN: canali, gruppi e playlist bloccati, sblocco a tempo
- **Scorciatoie personalizzabili** per tastiera e telecomando (tasto `?` per l'elenco) e gesti col dito
- **Accessibilità**: focus visibile, etichette per il lettore di schermo, testo fino al 200%
- **Proxy**, attesa e User-Agent regolabili; i file `.m3u` si aprono con Palinsestra dal gestore dei file

### 🖥️ Palinsestra Server (facoltativo)
- **Una playlist e una guida per tutta la casa**, anche per Kodi, VLC e altri lettori, con una sola connessione per canale
- **Registrazioni** anche a computer spento, failover tra le varianti, backup automatici
- **Pagina web** per playlist, guide, registrazioni, impostazioni generali e utenti, ognuno con i suoi gruppi
- **L'app si collega** con indirizzo e token, registra sul server dalla sua guida e può condividere preferiti e promemoria

Dettagli tecnici in [`server/README.md`](server/README.md).

### 🧩 WorldLiveTV
I link `plugin://` di WorldLiveTV sono risolti da un [componente separato](sidecar/wltv_resolver/README.md), senza Kodi. Serve
Python; vedi la [guida](docs/guide/worldlivetv.md).

## 🧪 Che cosa è stato provato

| Parte | Provato | Ancora da provare |
|---|---|---|
| Playlist, guida, libreria, archivi | Test automatici | Playlist e guide vere |
| App su Linux | Compilata, installata e usata con flussi di prova | Canali veri; Fedora e Arch |
| App su Windows | Solo parti del codice, da Linux | Tutto: script `install\app.ps1`, compilazione e uso |
| App su macOS | Niente | Tutto: script, compilazione e uso |
| Server | Test automatici; installazione su Ubuntu 24.04 | Costruzione completa dell'immagine Docker, LXC, ARM |
| VPN | Su Linux con server di prova | Un servizio VPN vero, Windows e macOS |
| Canali DRM | ClearKey su Linux con Chrome | Widevine e PlayReady con una licenza vera, Windows |
| WorldLiveTV | Test automatici | Canali veri |
| Gesti, proxy, preferiti in comune | Test automatici | Uso reale |

## 💻 Piattaforme

| Piattaforma | Stato |
|---|---|
| Linux | Funziona con flussi di prova |
| Windows · macOS | Pronta da compilare, mai provata su un computer vero |
| Android · Android TV · Google TV | Progetto scritto (gesti e picture-in-picture compresi), mai compilato; senza VPN e senza cambio automatico 50/60 Hz |
| Fire TV Stick (Fire OS) | Come Android (stessa app) |
| Fire TV con Vega OS | Da valutare (non esegue app Android) |
| iPhone · iPad | Progetto scritto, mai compilato; senza registrazioni, VPN e canali DRM; distribuzione da valutare |
| Apple TV | Rimandata |

Su telefoni e TV, intanto, si possono usare Kodi, VLC e altri lettori collegati al server.

## 🔭 Che cosa manca

- **Prove sul campo**: Windows, macOS e canali veri, prima di tutto
- **Telefoni e TV**: compilare e provare Android, Android TV e iOS, interfaccia da divano, 50/60 Hz automatico
- **Player**: teletext e sottotitoli DVB su canali veri, limiti di qualità per rete Wi-Fi o mobile
- **Registrazioni**: canali HLS con l'audio separato dal video
- **Canali**: ordinamento LCN per paese, playlist da SFTP
- **Server**: DASH e replay, controllo parentale, ordini e impostazioni in comune tra i dispositivi
- **Altro**: pacchetti d'installazione, guide in inglese, profili per bambini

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
| `server/` | [Server facoltativo](server/README.md) per homelab |
| `sidecar/wltv_resolver/` | [Risolutore](sidecar/wltv_resolver/README.md) dei link `plugin://` di WorldLiveTV (Python) |
| `vpn/` | Componente della VPN, OpenVPN e WireGuard (Go) |
| `third_party/` | [Dipendenze native incluse](third_party/README.md): SQLite, mimalloc, libmpv |
| `install/` | Script d'installazione facoltativi per app e server |
| `tools/` | Strumenti di sviluppo: preparazione, controlli, dipendenze |
| `docs/` | [Guide](docs/guide/README.md), [architettura](docs/ARCHITECTURE.md), [dati e backup](docs/DATI_E_BACKUP.md), [roadmap](docs/ROADMAP.md), [analisi di altri player](docs/ANALISI_PLAYER.md), [master per nuove sessioni](docs/MASTER.md) |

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
- **Nessuna affiliazione.** Palinsestra non è collegato a fornitori IPTV, emittenti, Kodi,
  WorldLiveTV o ad altri programmi o servizi citati: i loro nomi servono solo a indicare la
  compatibilità e appartengono ai rispettivi titolari.
- **Nessuna garanzia.** Il programma è fornito "così com'è", senza garanzie di alcun tipo e senza
  responsabilità per danni derivanti dal suo uso, nei limiti consentiti dalla legge (vedi le
  sezioni 15 e 16 della licenza GPL-3.0).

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
