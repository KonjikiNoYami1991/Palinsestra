# MASTER – punto di partenza per ogni nuova sessione

Documento di passaggio di consegne: **cosa è stato deciso, a che punto siamo, come si lavora, cosa fare dopo**.
Va letto all'inizio di una sessione (oppure lancia il comando `/avvio`). Aggiornalo a fine sessione
se cambia qualcosa di importante. I dettagli operativi stanno in [`TODO.md`](../TODO.md).

## 1. Il progetto in breve
Palinsestra è un lettore IPTV **originale**, multipiattaforma, solo per sorgenti legali: player completo (libmpv),
guida EPG XMLTV, editor di playlist senza perdite, lista canali ad albero, registrazioni, server facoltativo
per l'homelab, compatibilità con i link `plugin://` di WorldLiveTV/Kodi.

## 2. Stato attuale (23/12/2026)
- ✅ Repository `KonjikiNoYami1991/Palinsestra` (**pubblico** dal 29/12/2026: mai segreti, dati di casa o nomi veri, nemmeno nei test e nelle PR), branch `main`, README italiano + inglese.
- ✅ Licenza **GPL-3.0-or-later**, copyright "Palinsestra contributors".
- ✅ `packages/m3u_core`: parser M3U senza perdite, 23 test (incluso fuzz su 3000 documenti), tutti verdi.
- ✅ `packages/epg_core`: lettore XMLTV in streaming (`.xml`/`.xml.gz`) + archivio SQLite con priorità
  tra sorgenti (fusione senza sovrapposizioni) + download condizionale (`EpgUpdater`, ETag/Last-Modified)
  + pianificazione (`EpgScheduler`: URL e file, attesa crescente dopo gli errori, pulizia del passato),
  38 test (più uno da ~250 MB con `-t pesante`). Dipendenze: `xml` 7.2, `sqlite3` 3.9 (Dart ≥ 3.14).
- ✅ `packages/library_core`: modello della libreria canali (sorgenti miste, albero dei gruppi, varianti,
  ordine della playlist, failover sicuro, chiavi stabili, regole utente) + archivio SQLite `LibraryStore`
  (sorgenti con stato dell'ultimo caricamento, regole, preferiti, ordini personalizzati) + `PlaylistLoader`
  (file e URL, ETag, ultima copia valida, errori senza credenziali) + `RefreshScheduler` (aggiornamenti
  periodici e manuali, attesa crescente dopo gli errori) + credenziali fuori dall'archivio (`CredentialVault`,
  segnaposto `{{password}}` nell'URL, file di secret in sola lettura per il server) + playlist derivate
  (`derived.dart`: copie logiche con madri multiple, fusione a tre vie, archivio v10), 128 test. I canali non si salvano:
  si ricostruiscono dalle playlist a ogni avvio.
- ✅ `packages/storage_core`: cartella dei dati da variabili d'ambiente (bind mount Docker), journal SQLite
  sicuro su NFS/SMB, backup a caldo `VACUUM INTO`, 9 test. Vedi `docs/DATI_E_BACKUP.md`.
- ✅ `tools/bootstrap.sh`, `tools/check.sh` e `tools/deps.sh` (dipendenze native in `third_party/`; dal 29/12 libmpv e ANGLE non sono nel repository, si scaricano).
- ✅ CI GitHub Actions (`.github/workflows/check.yml`): `check.sh` sui pacchetti modificati; dal 28/12 solo avvio a mano (troppe mail; i minuti sono gratuiti da quando il repository è pubblico): come riaccenderla è scritto nei workflow.
- ✅ `TODO.md` con l'elenco completo dei requisiti (circa 230 voci).
- ✅ `app/`: scheletro Flutter 3.50 desktop (gruppi · canali · video libmpv, barra info EPG, failover sicuro,
  playlist e guide `url-tvg` collegate ai pianificatori, credenziali nel portachiavi del sistema,
  archivi e pianificatori in un isolate separato, preferiti e ordine dei canali, schermo intero nativo, riquadri (PiP) fino a 1+4 canali, uscita audio regolabile, guida EPG a griglia, importazione parziale e pulizia doppioni, gestore delle playlist con sorgenti separate, regole automatiche, cronologia, copertura EPG, salute degli stream, aggiornamento adattivo, statistiche, profili di sorgenti e playlist figlie ad albero), 37 test. CI `app.yml`: il 29/12/2026 test e build per Linux, Windows e macOS tutti verdi.
- ✅ `sidecar/wltv_resolver`: sidecar Python che risolve i link `plugin://plugin.video.wltvhelper/…`
  eseguendo i broadcaster dell'addon ufficiale (scaricato dall'upstream, MD5, hotfix) con un'imitazione
  minima di Kodi, worker isolato con timeout, API HTTP locale con token, 28 test (`tools/check.sh sidecar`).
  L'app lo avvia al primo canale `plugin://` (`WltvSidecar` in `library_core`, serve Python 3 con
  `requests`). Gli script d'installazione preparano Python e `requests`. Vedi
  `sidecar/wltv_resolver/README.md`.
- ✅ Xtream Codes (`library_core/xtream.dart`): canali in diretta, guida e replay da server, utente e password; nell'app la
  finestra «Aggiungi playlist» chiede prima il tipo di lista. Film e serie:
  catalogo SQLite in cache (`xtream_catalog.dart`, `xtream_media.dart`), pagine `media_page.dart` e
  `media_details_page.dart`, ripresa e visti in `viewing.json` per utente (`media_library.dart`). Il film che si guarda è
  un `ChannelNode` con chiave `media:`. Provato solo con un server finto.
- ✅ Liste JSON e XML (`library_core/foreign_list.dart`; TV LG: `service/foreign.js`): il caricatore le trasforma in M3U, come
  Xtream Codes. Le due copie seguono le stesse regole: ogni caso nuovo va in `library_core/test/foreign_lists.json`.
- ✅ `packages/stream_core`: inoltro degli stream, registratore e regole, condivisi tra server e app.
- ✅ App: registrazioni sul computer (con regole), pausa della diretta, ricerca nella guida, backup e ripristino, controllo
  WorldLiveTV. Usata a mano su Linux con flussi di prova, mai con canali veri.
- ⚠️ Android, due APK dallo stesso codice (`tools/android.sh`): `standard` da Android 10, `legacy` da 8.0 (scelta
  dell'utente: niente 6 e 7) con meno memoria e video senza copia (`app/lib/src/device_class.dart`).
  Compilati il 28/12/2026, **mai avviati** su un dispositivo. Firma: `PALINSESTRA_ANDROID_KEY=/percorso/key.properties`,
  sempre la stessa chiave (nella cartella privata del progetto, `android/firma/`), mai nel repository.
- ⚠️ `app/ios`: progetto scritto ma **mai compilato**. macOS
  27.3: compilata con `install/app.sh`, parte, canali veri ok (non ancora VPN, DRM, registrazioni). Windows:
  compilata e installata con `install/app.ps1` su un PC vero, funziona (stesse prove mancanti del Mac).
- ✅ Canali DRM: provati con un flusso cifrato ClearKey, app su Linux + Chrome. Mai provati: Widevine e PlayReady veri,
  WebView2 su Windows, WebView su Android. Vedi `docs/ARCHITECTURE.md`, «Canali protetti (DRM)».
- ✅ VPN dell'app, OpenVPN e WireGuard (`vpn/`, Go, spazio utente), a richiesta e solo per playlist, gruppi o canali scelti:
  provata su Linux a schermo con un server OpenVPN 2.6. Ricerca automatica della VPN per i canali non disponibili
  da qui, **spenta di partenza** con avviso (scelta utente del 29/12)
  (provato con un blocco simulato). Mai provati: un servizio VPN vero, Windows e macOS veri. Vedi `docs/ARCHITECTURE.md`, «VPN dell'app».
- ✅ VPN anche su Android (mai avviata su un dispositivo), nel server (provata con un tunnel vero) e sulla TV LG (0.6.0: il
  componente gira sulla TV vera, l'app con la VPN è da provare lì). File dal telefono; scelta anche da TV e app collegate al server.
- ⚠️ «Installa su una TV» (app e server): Android TV, Fire TV, LG e QR per i telefoni, senza chiavette. Protocollo Android provato con
  l'`adb` vero verso una TV finta, LG solo simulata. **Mai provato su una TV vera.** Vedi `docs/ARCHITECTURE.md`; negozi in `docs/DISTRIBUZIONE.md`.
- ✅ Listoni: scelta in blocco dei gruppi da importare (`import_selection.dart`), varianti apribili nell'elenco, colonne
  nascondibili (B, C), numeri dei canali dati dall'utente (`channelNumbers` in `settings.json`, per utente, chiave del
  canale → numero; vincono sul `tvg-chno`, la playlist non cambia).
- ✅ Tasto destro: `ContextArea` (`ui/context_menu.dart`) attorno a ogni riga o zona nuova, riusando le azioni che ci sono.
- ✅ Menù e barra del titolo (`ui/app_menu.dart`, `ui/title_bar.dart`): voci descritte una volta, mostrate nella barra di
  macOS o in cima alla finestra. **Ogni funzione nuova va aggiunta anche lì** (`_menus` in `home_page.dart`). La barra del
  titolo resta quella del sistema, colorata. Nativo provato solo su Linux.
- ⚠️ Interfaccia per la TV (`ui/tv_scope.dart`, `tv_browser.dart`, `tv_guide.dart`, `tv_menu.dart`): attiva da sola su TV e box
  (`isTvDevice`), o da Impostazioni. Nei widget nuovi: ciò che non è un pulsante usa `RemoteTarget`; `onLongPress` di un
  `InkWell` o `ListTile` vale già per OK tenuto premuto e ☰. Provata solo con tasti simulati, mai su una TV
- ✅ Modalità touch per i desktop (`ui/touch_scope.dart`): Automatica segue l'ultimo input. Nei widget nuovi, ciò che dipende
  dal mouse o dalla tastiera chiede `TouchScope.of(context)`; le misure arrivano già dal tema. Solo tocchi simulati.
- ✅ `packages/backend_core`: archivi e pianificatori in un isolate, senza Flutter, usati da app e server.
- ✅ `server/`: prima versione (playlist e guida unificate, stream condivisi con failover sicuro, WorldLiveTV
  tramite sidecar, pagina di amministrazione, registrazioni essenziali, backup, Docker/LXC). L'app si collega con indirizzo e token.
  Impostazioni generali (`settings.json`, vincono sulle variabili d'ambiente) e utenti senza password, ognuno con
  il suo token (`users.json`). Nell'app gli utenti stanno in `settings.json`: diversi dai «profili», che sono
  insiemi di playlist. Chi si collega ha tutte le funzioni del server (richiesta
  utente): registra con un token apposta (`control`, ricavato da quello dei player; quello di amministrazione non resta sui
  dispositivi), film e serie con la stessa API di Xtream Codes (`films.dart`), replay, visti in comune (`viewing.dart`), preferiti e
  promemoria (`device_sync.dart`). Vedi `server/README.md`.
- ✅ Il server è anche **client** (richiesta utente, 31/12): `/` è l'applicazione per guardare dal browser, `/admin` l'amministrazione a
  sezioni (`server/web/`, incorporate da `tools/embed_tv.dart`). Conversione con ffmpeg solo per i browser, solo se serve e solo la
  traccia che serve (`server/lib/src/convert.dart`). Provata in Chromium con flussi finti e con Free-TV; mai su Safari e iPhone.
- ✅ `install/proxmox-lxc.sh`: crea su Proxmox VE un LXC non privilegiato e ci lancia `server-linux.sh`; lo stesso comando aggiorna,
  `--uninstall` salva i dati e lo elimina. Tocca solo container con il suo segno nelle note. L'utente del server è sempre il numero
  8750 (108750 visto dall'host), così i permessi su NAS e cartelle si possono scrivere nelle guide. Mai volumi di Docker (richiesta
  utente): i dati stanno in `server/data` e `server/secrets`. Cartelle e dischi (`install/drives.sh`) si collegano con `--mount DA:DOVE`: i dischi
  sempre per UUID, mai formattati, in `/etc/fstab` con `nofail` e prima dei container; a disco assente la cartella è vuota e immutabile.
- ⚠️ TV LG (webOS): `tv/webos/`, app che fa da sé (M3U, Xtream Codes, guida) con un servizio Node
  interno, oppure apre la pagina `/tv` del server; l'interfaccia è la stessa, `tv/ui/`. Provata in Chrome con flussi finti e il
  servizio con Node 12, 16 e 20; la 0.3.0 si avvia su una TV vera, la 0.4.0 è da provare. Vedi `docs/guide/tv-lg.md`.
- ⚠️ Manager in `backend_core` (`device_service.dart`, `list_sync.dart`, `list_manager.dart`, dietro l'interfaccia `ListLibrary`), usato
  da app e server (`server/lib/src/devices.dart`, `lists.dart`). Più gestori sullo stesso dispositivo: si rilegge prima di creare.
  Nell'app: `device_manager.dart` (ricerca sulla /24 con `GET /hello`, token nel portachiavi), `ui/devices_page.dart`,
  `ui/device_lists_page.dart` e `ui/list_settings_page.dart` (le stesse pagine sono «Gestisci» per le playlist di questo
  dispositivo, con `RemoteLists.call`). Confronto delle impostazioni per piattaforma: `docs/guide/gestire-da-un-altro-dispositivo.md`.
  Mai provato con una TV vera.
- ⚠️ Sincronia delle playlist: confronto a tre in `library_core/lib/src/list_sync.dart` (puro), giro e
  domande in `backend_core/lib/src/list_sync.dart`, playlist in `list_records.dart`, lato TV `service/sync.js`. La guida chi
  comincia: l'app chiede `/api/pull` e scrive con `/api/put`, solo se collegata come app (`app: true` a `/login`).
- ⚠️ Gestione da un altro dispositivo: pagina `tv/remote/` servita sulla porta 8755 dalla TV LG (`service/remote.js`,
  `view.js`, `lcn.js`) e dall'app, anche su computer (`remote_lists.dart`; `remote_view.dart` e `lcn.dart` in
  `backend_core`), e dal server su `/lists/`. Stesso protocollo, da tenere uguale. Numeri LCN in `data/lcn/`, un file per paese, rigenerati dalle fonti con `tools/lcn/feed.py` (vedi `data/lcn/README.md`).

## 3. Decisioni prese (non rimetterle in discussione senza motivo)
| Tema | Decisione | Perché |
|---|---|---|
| Playlist | **Originali mai modificati**; sorgenti separate, unione solo su scelta | Richiesta utente: filtri, voci nascoste e unioni sono regole reversibili |
| Interfaccia | **Flutter** | Un solo codice per desktop, Android/TV, iOS |
| Player | **libmpv** tramite media_kit | Il motore più capace; HW decoding ovunque |
| Linguaggio logica | **Dart**, pacchetti in `packages/` | Riusati da app **e** server |
| Server | Dart, headless, Docker/LXC, **facoltativo** | Gira su Proxmox o NAS; le app funzionano anche senza |
| WorldLiveTV | **Sidecar Python separato** che risolve `plugin://` | Le loro playlist non hanno URL diretti |
| Licenza | GPL-3.0-or-later | Coerente con libmpv e wltvhelper (GPL) |
| Editor | Round-trip byte per byte, modifiche chirurgiche | "Furbo, robusto, resistente alle novità" |
| Ordine | Sempre quello della playlist; altri solo su richiesta | Molti player lo stravolgono |
| Failover | Solo tra varianti **dello stesso canale** (`tvg-id` uguale o conferma utente) | Mai finire su un canale diverso |
| Varianti | Raggruppate per nome normalizzato **solo nella vista**; nodi per gruppo, non globali | Comodità senza rischi |
| Priorità piattaforme | Desktop → Android/Android TV/Fire OS → iOS | Apple TV **rimandata**; Vega OS da valutare |
| TV LG | App web con servizio Node interno, non Flutter; il server è facoltativo (richiesta utente) | Il Flutter di LG parte da webOS 26. Una pagina della TV non può leggere altri siti (CORS) né scegliere le intestazioni: il servizio sì |
| DRM | Secondo motore (Shaka Player) con i soli moduli **ufficiali** del sistema o del browser; **mai aggirare** le protezioni, mai registrare | Legalità; niente licenza Google da chiedere, perché il modulo non lo distribuiamo noi |
| YouTube e Twitch | Solo il lettore ufficiale incorporato, con niente davanti, o l'app e la pagina ufficiali; **mai** estrarre il flusso (yt-dlp, streamlink) né passare dalla VPN dell'app | Lo chiedono le regole dei due servizi: il repository non deve dare motivi di lamentela a nessuno |
| VPN | OpenVPN e WireGuard **in spazio utente** dietro un proxy locale, solo per ciò che si sceglie; si collega a richiesta; il blocco se cade è facoltativo e spento di partenza (richiesta utente) | Niente amministratore né driver; la configurazione è dell'utente, non forniamo servizi VPN |
| Dati | Tutto sotto `PALINSESTRA_DATA_DIR` (bind mount), DB su disco locale, WAL solo dove sicuro | Backup = copiare la cartella del progetto |
| Ispirazione | Altri lettori e OpenATV: **solo idee** | Il programma deve essere originale |

## 4. Regole fisse
- **Repository inattaccabile** (richiesta utente del 29/12): niente dati, binari, loghi, liste o testi di altri senza un permesso
  scritto o una licenza che lo consenta; nomi di canali veri solo come indicazione, mai inviti ad aggirare blocchi o protezioni.
- **Cronologia riscritta il 29/12/2026** (scelta utente): tolti binari di altri, vecchi numeri LCN e analisi dei player. I commit di
  prima non valgono più: una copia vecchia non si unisce mai a `main`, si riallinea (`git fetch` e `git reset --keep origin/main`).
- **Mai** il nome o cognome reale dell'utente in codice, commit, file o metadati.
- Autore dei commit: `Claude <noreply@anthropic.com>`; messaggi in italiano; trailer di co-autore.
- Ogni file sorgente: `SPDX-License-Identifier: GPL-3.0-or-later`.
- Commenti/documentazione in italiano, identificatori in inglese.
- **README sempre aggiornato** (richiesta utente): a ogni funzione completata si aggiornano insieme
  `README.md` (italiano) e `README.en.md` (inglese), stato compreso, nello stesso commit della funzione.
- **Interfaccia ottima e accessibile** (richiesta utente): ogni schermata dev'essere curata e bella da vedere
  e seguire le regole di accessibilità (WCAG 2.2 AA: contrasto, etichette per i lettori di schermo, testo
  scalabile, bersagli grandi, focus visibile, tastiera e telecomando). Dettagli in `TODO.md`.
- **Sorgenti non comuni e VPN** (richiesta utente, per tutte le piattaforme della release): playlist anche da
  link Drive/Dropbox/OneDrive, WebDAV, FTP/SFTP, HTTP(S) ecc., e VPN integrata. Dettagli in `TODO.md`.
- **Nomi di file validi su Windows ovunque** (richiesta utente): ogni nome che dipende da dati variabili passa
  da `safeFileName` e si crea con `createFreeFile` (`packages/storage_core`), su qualunque sistema. I caratteri
  vietati si sostituiscono da soli: un nome non deve mai far fallire una scrittura o dare un errore.
- Dopo ogni commit si fa il push su `main` (un controllo automatico dell'ambiente lo richiede).

## 5. Come lavora l'utente (preferenze di metodo)
- Spesso chiede **prima di annotare e poi di programmare**: se dice "segna" o "no codice", si aggiorna
  solo `TODO.md`/documentazione, **senza** scrivere codice.
- Vuole fonti per le informazioni verificate sul web e la segnalazione di ciò che è incerto.
- Risparmio crediti: una sessione per argomento, output brevi, niente esplorazioni inutili.

## 6. Ambiente e strumenti
- Ambiente cloud **"palinsestra"**: lo script di avvio installa Dart in `/opt/dart-sdk` e scarica le dipendenze.
  Se Dart manca: `tools/bootstrap.sh`.
- Verifica: **solo** `tools/check.sh [pacchetto]` (formato + analisi + test, una riga se tutto ok).
  In locale corregge da solo la formattazione; con `CI=true` (GitHub Actions) invece fallisce.
- Dipendenze native in `third_party/` (vedi il suo README), sorgenti inclusi e binari di altri **solo scaricati**: SQLite 3.55.0 compilato dal sorgente
  dal build hook di `sqlite3` (`source: source` nei `pubspec.yaml`; serve un compilatore C), mimalloc e libmpv
  per Windows/macOS/iOS/Android con sha256 in `deps.tsv`. `tools/deps.sh verify|fetch|install <piattaforma>`.
- **Versioni non obsolete** (richiesta utente): `tools/versions.py` dice se Flutter, Dart e Go degli script sono gli ultimi
  stabili; `tools/versions.py update` li cambia ovunque. Poi `pub upgrade` nei pacchetti e tutti i controlli.
- Flutter: `tools/bootstrap.sh --flutter` (3.50.4 in `/opt/flutter`); verifica dell'app con `tools/check.sh app`.
  Build Linux: `libgtk-3-dev libmpv-dev libsecret-1-dev`; mimalloc arriva da `third_party/` (qui GitHub ne blocca il download).

## 7. Prossimi passi consigliati (in ordine)
1. Playlist derivate ed editor (progetto in `docs/ARCHITECTURE.md`, fasi in `TODO.md`): tutte e 4 le fasi
   fatte (figlie, editor, in massa e validatore, vista grezza/guida/versioni/esportazione), più le rifiniture
   (`#KODIPROP` prima di `#EXTINF` legato al canale che segue, correzioni rapide, scorciatoie, esportazione
   delle originali). Nota: le versioni
   della cronologia (28/12, ovunque: vedi ARCHITECTURE) contengono gli indirizzi come la figlia stessa; gli
   "Aggiornamenti" no. Prove a mano su Windows/macOS/Linux (e TV col telecomando) di gestore, importazione, doppioni, guida,
   schermo intero e preferiti. Il gestore va previsto **anche per mobile e TV**.
2. Correggere ciò che emerge dalle prove dell'utente su Windows e con canali veri ("Prove che può fare solo l'utente" in
   `TODO.md`). Niente release (scelta dell'utente): l'app si compila sul PC con `install/app.ps1`.
3. Poi: Android TV su un ambiente che raggiunga gli strumenti di Android, profili.

## 8. Mappa dei documenti
| File | A cosa serve |
|---|---|
| `CLAUDE.md` | Regole brevi caricate automaticamente a ogni turno |
| `docs/guide/` | (Proxmox, container e VM: `proxmox.md`, `server-da-zero.md`, `mount-point.md`, `backup.md`) Guide per chi usa app e server (da aggiornare insieme alle funzioni), con schermate. Si parte da `percorso.md`; una guida per TV (`tv-lg.md`, `android-tv.md`, `fire-tv.md`) e `collegare-tutto.md` |
| `install/` | Script d'installazione facoltativi: app (Linux, macOS, Windows), server (Docker, systemd, container LXC su Proxmox). Messaggi in italiano e inglese (richiesta utente): `info "italiano" "inglese"`, vedi `comune.sh`. Cartelle e file creati: sempre nomi inglesi (richiesta utente). Script del server: automatici di partenza, guidati con `--wizard` (`wizard.sh`, e `proxmox-wizard.sh` per Proxmox) |
| `site/` | Pagina che compone il comando o il `docker-compose.yml` del server; `tools/test_site.js` la confronta con gli script |
| `docs/MASTER.md` | Questo documento: contesto e decisioni |
| `TODO.md` | Elenco operativo completo, per area |
| `docs/ARCHITECTURE.md` | Schema dei componenti e principi tecnici |
| `docs/ROADMAP.md` | Fasi del progetto |
| `docs/DATI_E_BACKUP.md` | Cartelle dei dati, Docker/bind mount, SQLite su NAS, backup |
| `docs/NOTE_LEGALI.md` | Che cosa il progetto non fornisce, marchi, fonti dei dati, richieste di rimozione |

## 9. Prompt per iniziare una nuova sessione
Da copiare come primo messaggio (oppure basta scrivere `/avvio`):

> Lavoriamo su Palinsestra. Leggi `docs/MASTER.md` e le voci aperte di `TODO.md` che riguardano
> **[ARGOMENTO]**. Riassumimi in poche righe lo stato e proponimi un piano breve. Non scrivere codice
> finché non te lo dico.
