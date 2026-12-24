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

> ⚠️ **Stato:** in sviluppo, non ancora pronto per l'uso quotidiano. I pacchetti di base (playlist, guida EPG,
> libreria dei canali, archivi) sono completi e testati; l'app desktop è stata usata su Linux con flussi di prova, mai
> compilata su Windows e macOS veri. Android e iOS hanno il progetto, mai compilato. Avanzamento in [`TODO.md`](TODO.md).

## ✅ Già pronto

- **[Palinsestra Server](server/README.md)** (facoltativo) per Docker o LXC: una playlist e una guida per tutti i
  player di casa, una sola connessione per canale, passaggio automatico alle varianti dello stesso canale,
  registrazioni con controllo dello spazio e regole automatiche per le serie, utenti con i loro gruppi, pagina web di amministrazione e backup automatici; l'app si collega con
  indirizzo e token e registra sul server dalla sua guida
- **Playlist da file e link**, con credenziali nel portachiavi, aggiornamento automatico e originali **mai modificati**
- **Albero dei canali** con varianti, ordine della playlist rispettato, preferiti e ordine personalizzato;
  a richiesta, vista in ordine alfabetico (con i numeri in ordine naturale) o per numero di canale
- **Guida EPG** XMLTV (anche `.xml.gz` enormi) dalla playlist o aggiunta a mano, con griglia, "in onda / dopo" e `tvg-id` abbinati senza badare alle maiuscole
- **Importazione parziale** (scegli gruppi e canali) e **pulizia dei doppioni**, già all'importazione
- **Gestore delle playlist**, anche su telefono e TV:
  - playlist separate di default, priorità con i pulsanti, liste "sorelle" e confronto
  - **playlist figlie**: copie logiche di una o più playlist da mischiare a piacere, senza toccare gli
    originali (puoi sempre tornare a loro); seguono le madri campo per campo tenendo le tue modifiche, oppure
    restano ferme; i canali nuovi entrano, si ignorano o aspettano la tua approvazione (uno per uno, a
    gruppi o tutti insieme); nei conflitti vale la tua modifica, ma puoi prendere quella della madre; il gestore le mostra
    ad albero sotto ogni madre, e se elimini una madre scegli quali canali togliere dalle figlie
  - **editor delle figlie**: ricerca, filtri (conflitti, spariti, aggiunti da te, gruppo), modifica di nome,
    indirizzo, gruppo e attributi, aggiungi/duplica/elimina, su/giù con i pulsanti (va col telecomando),
    annulla/ripeti illimitati; modifiche **in massa** (gruppo, prefisso, trova e sostituisci anche con espressioni
    regolari, header HTTP, elimina) e **validatore** (doppioni, `tvg-id` senza guida, indirizzi non validi,
    `#KODIPROP` fuori posto, righe senza canale) con **correzioni rapide** (togli i doppioni, rimetti in ordine
    le proprietà); scorciatoie da tastiera (Ctrl+Z/Ctrl+Y, Ctrl+F, Canc); **vista grezza** del testo M3U, **abbinamento alla guida** per
    nome con conferma in massa, **versioni salvate** da ripristinare, **esportazione** in M3U così com'è, M3U
    per i lettori più comuni, M3U per Kodi, JSON o CSV (credenziali tolte, a meno che tu non chieda di includerle), disponibile anche per le playlist originali
  - **regole automatiche** (nascondi, rinomina, sposta) riapplicate a ogni aggiornamento, copiabili tra playlist
  - **cronologia**: cosa è cambiato a ogni aggiornamento e versioni precedenti delle tue scelte, da ripristinare
  - **copertura della guida**: quanti canali hanno l'EPG, quali no e perché, con abbinamenti proposti
  - **salute degli stream**: controllo a mano e lento (un canale alla volta), senza scaricare lo stream, con
    esiti chiari e la possibilità di nascondere i canali che non vanno da tempo
  - **aggiornamento adattivo**: le playlist che cambiano spesso si controllano più spesso, quelle ferme più di
    rado, sempre entro limiti sicuri e rispettando le indicazioni del server
  - **statistiche** di ogni playlist: gruppi, qualità indicata nei nomi, dirette/film/serie/radio, quanti
    canali hanno id della guida, logo e archivio, quanto resta in libreria dopo le tue scelte
  - **profili di playlist** (per esempio "Casa" e "Sport"): cambi con un clic quali playlist sono attive,
    con annulla
- **Ricerca** mentre scrivi, senza badare ad accenti e maiuscole, anche con qualche refuso, in nome, gruppo e numero
- Numero del canale da tastiera o telecomando, ultimo canale, tasti dei media e tasti colorati del telecomando;
  riepilogo delle scorciatoie col tasto `?`
- Schermo intero vero e lettore basato su libmpv, con gli header della playlist (`#EXTVLCOPT`, suffisso `|`)
- **Failover sicuro** tra le varianti dello stesso canale; se cadono tutte resta sul canale e riprova da solo
  (attesa crescente, oppure "Riprova ora"), mai zapping automatico
- **Controllo parentale**: PIN (salvato solo come impronta), canali, gruppi e playlist bloccati, gruppi per adulti nascosti (anche con parole tue),
  sblocco a tempo che poi si richiude da solo
- **Promemoria** dalla guida, anche per tutte le puntate di un programma: avviso discreto da 1 a 15 minuti prima con "Guarda" e "Ignora"
- **Utenti e impostazioni**: ogni persona ha le sue preferenze (tema, lingue, ordinamento, tasti, ricerche…), le
  impostazioni legate al computer valgono per tutti; si gestisce tutto da Impostazioni
- **Impostazioni** con tema scuro, chiaro o del sistema, ripresa dell'ultimo canale all'avvio, ordinamento della
  lista e timer ricordati tra un avvio e l'altro
- **Timer di spegnimento**: 15/30/60/90 minuti, a scelta o "a fine programma" dalla guida; avviso nell'ultimo
  minuto con "Rimanda"/"Annulla", volume che scende piano, poi ferma la riproduzione o chiude l'app; a scelta
  "Stai ancora guardando?" dopo alcune ore senza tasti né mouse
- **Statistiche del flusso** (pulsante sul video o tasto I): risoluzione, fotogrammi, codec, bitrate, buffer e
  decodifica hardware o software, aggiornate ogni secondo; nelle impostazioni si può forzare la decodifica software
- **Audio, sottotitoli e immagine** (pulsante o tasto T): scelta della traccia audio e dei sottotitoli, lingue
  preferite nelle impostazioni, adattamento automatico, 16:9, 4:3, riempi o allarga (tasto R); deinterlacciamento
  e volume livellato tra programmi e pubblicità; buffer regolabile e risparmio dati
- **Barra informazioni discreta**: sparisce dopo qualche secondo insieme al puntatore e torna col mouse, un tocco
  o il tasto Info (sempre visibile con il lettore di schermo)
- **Filtri della lista**: solo una playlist, solo preferiti, solo canali con la guida (anche insieme alla ricerca);
  ricerche recenti a portata di clic
- **Finestre strette e telefoni**: gruppi in un cassetto, video sopra e canali sotto
- **Pausa della diretta**: pausa, 10 secondi indietro o avanti e ritorno in diretta, con memoria regolabile; scelta della
  qualità nei flussi che ne hanno più di una
- **Registrazioni sul computer**, anche di più canali insieme e mentre guardi altro: subito, dalla guida o con **regole
  automatiche** per le serie (repliche saltate, margini, quante conservarne); un solo collegamento se guardi e registri lo
  stesso canale, controllo dello spazio, nomi dalla guida sempre validi su Windows
- **Ricerca nella guida**: quando danno un programma, su tutti i canali
- **Backup e ripristino** dalle Impostazioni e controllo dei canali **WorldLiveTV**
- **Fotogramma come immagine** (tasto S o pulsante sul video), salvato nella cartella Immagini
- **Finestre staccate** (tasto W): un canale in una finestra a parte, con i suoi comandi e il suo zapping, anche su un altro schermo
- **Preferiti e promemoria in comune** tra i dispositivi collegati allo stesso server (si accende nelle Impostazioni)
- **Canali protetti da DRM** (Widevine, PlayReady, ClearKey) con il modulo ufficiale del sistema e la licenza del tuo
  servizio: dentro l'app su Windows e Android, nel browser su Linux e Mac; non si registrano
- **VPN integrata, OpenVPN e WireGuard** (Windows, macOS, Linux): importi il file del tuo servizio e scegli quali playlist,
  gruppi o canali ci passano; si collega e si scollega da sola, senza permessi di amministratore
- **Salute delle registrazioni**: velocità, interruzioni con i buchi in evidenza, spazio che resta, pausa e ripresa; avviso se due registrazioni chiedono due collegamenti insieme
- **Gesti col dito** sul video: volume, luminosità, avanti e indietro, cambio canale, riempi; blocco dei tocchi (su telefono da provare)
- **Rete regolabile**: proxy, attesa e User-Agent; playlist e guide anche da **FTP, WebDAV e link Nextcloud**
- **Loghi conservati** su disco; i file `.m3u` si aprono con Palinsestra dal gestore dei file
- **Mini lettore** (tasto P): finestra piccola sempre in primo piano, solo video
- **Ordine dei gruppi** a scelta (clic destro o pressione lunga sul gruppo), con ritorno all'ordine della playlist
- **Schermo sempre acceso** mentre guardi (niente salvaschermo né standby), anche in multiview
- **Multiview**: 2, 3 o 4 canali insieme, audio da un riquadro solo, zapping e ingrandimento per riquadro (tasto V)
- **Replay** (catch-up): dalla guida "Rivedi" un programma passato o "Dall'inizio" quello in onda, se la playlist dichiara `catchup` (default, append, shift, Flussonic, Xtream, vod)
- **Scorciatoie personalizzabili** per tastiera e telecomando (Impostazioni › Scorciatoie), senza conflitti
- **Guida col video in un riquadro**: il canale in visione continua in un angolo mentre si sfoglia la guida
- **Menù del canale** (clic destro o pressione lunga): guarda, scegli la variante, preferiti e scheda del canale
  (numero, gruppo, guida, sorgenti; mai gli indirizzi)
- **Volume**: rotella sul video (o, a scelta, cambio canale), +/−, tasti volume e muto (M, tasto centrale del mouse) con ritorno al volume di prima

## ✨ Cosa farà

**🎬 Player robusto e completo** (libmpv)
- HLS, DASH, MPEG-TS; accelerazione hardware automatica con ripiego sul software
- Teletext e sottotitoli DVB provati su canali veri
- Limiti di qualità per rete Wi-Fi o mobile
- Riconnessione automatica e **failover sicuro**: passa solo a un'altra variante **dello stesso canale**, mai a un canale diverso
- Barra info semitrasparente al cambio canale e guida con il video in un riquadro

**🗂️ Playlist e canali**
- Sorgenti **file e/o link**, mescolabili, con credenziali custodite nel portachiavi del sistema; i link di condivisione di Google Drive, Dropbox e OneDrive si incollano così come sono
- Lista ad **albero intelligente**: niente doppioni, le varianti dello stesso canale in un unico nodo, gruppi annidati
- **Ordine della playlist sempre rispettato**; altri ordinamenti solo se li scegli tu
- Preferiti, ricerca istantanea tollerante ai refusi, controllo parentale con PIN e profili

**✏️ Editor intelligente e robusto**
- Riscrive le playlist **senza perdere un byte** e tocca solo ciò che modifichi
- Tollera file malformati e attributi sconosciuti (resistente alle novità dei provider)
- Abbinamento EPG automatico e manuale, validatore, undo/redo, export per Kodi

**📅 Guida EPG**
- XMLTV `.xml` e `.xml.gz` letti in streaming, anche file enormi; più sorgenti con priorità
- Loghi anche dalla guida o da repository
- Promemoria dei programmi e timer di spegnimento "a fine programma"

**⏺️ Registrazioni**
- Canali con l'audio separato dal video

**🖥️ Palinsestra Server (facoltativo)**
- Prima versione pronta ([guida](docs/guide/installare-server.md)): vedi "Già pronto"
- In arrivo: ordini e impostazioni in comune tra i dispositivi

**🧩 Compatibilità WorldLiveTV / Kodi**: link `plugin://` risolti da un componente separato.

## 💻 Piattaforme

| Piattaforma | Stato |
|---|---|
| Linux | Funziona (provata con flussi di prova) |
| Windows · macOS | Pronta da compilare, mai provata su un computer vero |
| Android · Android TV · Google TV | Progetto pronto, mai compilato; mancano gesti, picture-in-picture e 50/60 Hz automatico |
| Fire TV Stick (Fire OS) | Come Android (stessa app) |
| Fire TV con Vega OS | Da valutare (non esegue app Android) |
| iOS | Progetto pronto, mai compilato; niente registrazioni; distribuzione da valutare |
| Apple TV | Rimandata |

## 🏗️ Struttura

| Percorso | Contenuto |
|---|---|
| `app/` | Applicazione Flutter (interfaccia e player tramite media_kit/libmpv) |
| `packages/m3u_core/` | Parser/serializer M3U senza perdite (UTF-8, Latin-1, UTF-16) ✅ |
| `packages/epg_core/` | Lettura in streaming XMLTV (xml / xml.gz) e indicizzazione |
| `packages/backend_core/` | Archivi e aggiornamenti in sottofondo, condivisi tra app e server |
| `packages/stream_core/` | Inoltro degli stream, registrazioni e regole, condivisi tra app e server |
| `server/` | [Server facoltativo](server/README.md) per homelab |
| `sidecar/wltv_resolver/` | Risolutore dei link `plugin://` di WorldLiveTV |
| `install/` | Script d'installazione facoltativi per app e server ([guide](docs/guide/README.md#-gli-script-dinstallazione)) |
| `tools/` | `bootstrap.sh` (installa Dart) e `check.sh` (formato, analisi e test) |
| `docs/` | [Guide per chi lo usa](docs/guide/README.md), [architettura](docs/ARCHITECTURE.md), [roadmap](docs/ROADMAP.md), [analisi di altri player](docs/ANALISI_PLAYER.md), [master per nuove sessioni](docs/MASTER.md) |

## 🛠️ Sviluppo

```bash
tools/bootstrap.sh   # installa il Dart SDK se manca e scarica le dipendenze
tools/check.sh       # formato + analisi + test di tutti i pacchetti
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
