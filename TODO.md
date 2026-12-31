# TODO

Elenco operativo e dettagliato. La visione per fasi è in [`docs/ROADMAP.md`](docs/ROADMAP.md).
Legenda: `[ ]` da fare · `[~]` in corso · `[x]` fatto.

## Prove che può fare solo l'utente (dicembre 2026)
- [x] Windows vero: `install/app.ps1` compila e installa, l'app parte e funziona
- [ ] Windows: comando unico incollato nel Prompt dei comandi e in PowerShell (corretto il 28/12, mai provato su Windows vero)
- [ ] Windows: `-Update`, aggiornamento dall'app, registrazioni
- [ ] Aggiornatori in vista (31/12, richiesta utente): pulsante **Aggiornamenti** nella barra dell'app con versione, passi ed esito
      (provato solo nei test); nel server **Amministrazione › Aggiornamenti** con **Aggiorna adesso** via `palinsestra-update.path`
      (mai provato con systemd vero: serve un giro sul Proxmox di casa) e, con Docker, il comando da copiare (immagine mai costruita
      con `PALINSESTRA_INSTALL`); TV LG e Android mostrano solo versione e come si aggiorna
- [ ] Canali veri: visione, pausa, registrazione breve e lunga, WorldLiveTV
- [x] Mac vero (macOS 27.3): `install/app.sh` compila, l'app parte, canali veri di una lista gratuita e flusso diretto 4K
- [ ] Mac: `--update`, aggiornamento dall'app, registrazioni, VPN, canali DRM · Android/Android TV: compilati, mai avviati · iPhone: mai compilato
- [ ] Un canale protetto vero (Widevine o PlayReady) su Windows
- [ ] VPN su Android o Fire TV, sulla TV LG (0.6.0) e nel server: file dal telefono, **Prova**, un gruppo dalla VPN
- [ ] VPN: un file `.ovpn` vero, su Windows (importa, **Prova**, un gruppo dalla VPN, un canale fuori, lo scollegamento da sola)
- [ ] Windows: riquadri, "sempre in primo piano", uscita audio automatica con casse 5.1/7.1, Dolby e DTS a un sintoamplificatore
- [ ] Mac: riquadri e "sempre in primo piano" · Riquadri con un fornitore vero che limita i collegamenti
- [x] Proxmox di casa: container creato con il comando automatico
- [ ] Proxmox di casa: `--wizard`, aggiornamento, registrazioni su un NAS, un backup e un ripristino
- [x] GitHub Pages attivo: https://konjikinoyami1991.github.io/Palinsestra/ (dopo ogni modifica a `site/` si avvia a mano il workflow `site`)
- [x] Pagina: «TV e telefoni» (Fire TV, Android TV, TV LG, telefoni, browser di altre TV) e `site/tv/` da aprire con Downloader (richiesta
      utente). Chiede a GitHub se i file della release ci sono: finché mancano lo dice, poi i link compaiono da soli
- [ ] Dopo la release: provare la pagina «TV e telefoni» su una Fire TV e un'Android TV vere, poi citarla nelle guide delle TV
- [ ] `/installa` del server e dell'app: con Chrome recente ogni telefono dichiara «Android 10; K», quindi ad Android 8 e 9 propone il
      file sbagliato (resta «Scegli tu la versione»)
- [ ] Gesti, luminosità e finestrella su un telefono; finestre staccate su due schermi veri; proxy vero

## Installare senza chiavette (richiesta utente: "un sistema semplice per installare palinsestra senza usare chiavette")
- [x] «Installa su una TV» nell'app e nel server: Android TV, Fire TV, TV LG; codice QR per telefoni e Downloader
- [ ] Prova su dispositivi veri: Google TV con codice, Fire TV Stick 4K Max, TV LG, QR da un telefono; spegnimento del debug su Fire OS
- [ ] APK nuovi, perché un telefono possa passare la propria copia alla TV
- [ ] Negozi (LG, Amazon, Google) e download pubblico: scelte dell'utente, analisi in `docs/DISTRIBUZIONE.md`
- [ ] Forse: avviso di versione nuova nell'app Android, preso dal server di casa

## Cronologia delle versioni (richiesta utente: "alla googledrive, su tutta la suite, specialmente l'editor")
- [x] Archivio v12, editor, impostazioni delle playlist, ordine; app, server, pagina di gestione, TV LG (dettagli in
      ARCHITECTURE). Le vecchie versioni salvate si importano da sole
- [ ] Prova dell'utente: app desktop, TV LG vera, telefono
- [ ] Forse: cestino per le playlist tolte; nome dell'utente del server che ha fatto la modifica

## Interfaccia curata e accessibile (richiesta utente: "l'interfaccia dev'essere ottima e bella da vedere, deve seguire le regole per l'accessibilità")
Vale per **ogni** schermata, nuova o già fatta (playlist derivate comprese).
- [~] Aspetto: tema coerente (chiaro/scuro), spaziature e gerarchia tipografica curate, stati vuoti/caricamento/errore
      chiari, animazioni sobrie. Fatto: tema unico in `app/lib/src/ui/theme.dart` (densità standard, focus marcato),
      transizioni di pagina spente con "riduci movimento", scelta chiaro/scuro/sistema nelle Impostazioni. Manca:
      rifinitura di spaziature e stati vuoti. Fatto anche il layout stretto: sotto i 1000 px i gruppi vanno in un
      cassetto, sotto i 700 px (telefono) il video sta sopra e i canali sotto
- [~] Accessibilità (riferimento WCAG 2.2 AA): contrasto almeno 4.5:1 per il testo (3:1 per testo grande e icone),
      etichette `Semantics`/tooltip per ogni icona e pulsante, testo scalabile fino al 200% senza tagli,
      bersagli tattili ≥ 48×48 dp, focus sempre visibile, navigazione completa da tastiera e telecomando,
      informazioni mai affidate solo al colore. Fatto: anello di focus comune (`focus_ring.dart`), lettere G/F
      inattive mentre si scrive, CH+/CH- e Indietro del telecomando, riordino con frecce (2.5.7), volume con
      etichetta, controlli sul video con fondo scuro, stato dei programmi in guida anche a voce.
      Frecce ←/→/↑/↓ tra le celle della guida (il tempo scorre da solo quando il programma accanto è fuori vista).
      Manca: icone (3:1) non coperte dai test automatici
- [x] Revisione delle schermate esistenti (lista canali, guida, gestore, player) e test automatici
      (`app/test/accessibility_test.dart`: bersagli, etichette, contrasto in tema scuro e chiaro, testo al 200%,
      tastiera/telecomando), scheda Editor compresa

## Maiuscole indifferenti (richiesta utente: "rendi tutto il più possibile case-insensitive")
- [x] `tvg-id` ↔ guida EPG: programmi cercati in minuscolo (archivio EPG v4, migra i dati esistenti)
- [x] Già senza maiuscole: `tvg-id` nella libreria (varianti, failover, doppioni, confronto), chiavi dei nomi
      di canali e gruppi (`NameNormalizer`), regole automatiche, host nei confronti degli URL
- [x] Controllati: ricerca canali e guida (anche accenti), filtri e anteprima d'importazione (chiavi dei
      gruppi), preferiti (chiavi), abbinamento per nome nella copertura EPG, lettore XMLTV (`channel` in
      minuscolo), ricerca della copertura. Estesi: `url-tvg`/`x-tvg-url` con qualsiasi maiuscola e guide
      doppie riconosciute con schema/host senza maiuscole, etichette HLS nel controllo salute
      (`#extinf`), gruppi-playlist per nome, ordine delle sorgenti EPG (`COLLATE NOCASE`).
      Mai cambiare i byte dell'originale: solo i confronti diventano insensibili alle maiuscole
- [ ] Da fare: sidecar WorldLiveTV (ancora vuoto); chiavi `#KODIPROP`/`#EXTVLCOPT` da valutare (lasciate com'è
      per non cambiare il comportamento verso Kodi)

## Ispirazione (solo ispirazione!)
Palinsestra è un programma **originale**. Dagli altri lettori si studiano solo le **idee** di
esperienza d'uso, mai la loro implementazione.
- [ ] Per ogni idea adottata: soluzione **nostra** e, dove possibile, migliore
- [ ] Vietato copiare: codice, icone, grafica, loghi, nomi, testi, combinazioni di colori, layout identici
- [ ] Identità visiva propria: logo, palette, tipografia e animazioni di Palinsestra

## Infrastruttura
- [x] **Regola fissa**: aggiornare il README man mano, sia `README.md` (ita) sia `README.en.md` (eng), a ogni
      funzione completata (richiesta utente). Recupero fatto (stato, gestore Fasi 1–2, copertura EPG,
      declinazione completa anche in inglese, nota DRM)
- [x] Repo, README (italiano e inglese), licenza GPL-3.0-or-later
- [x] `tools/bootstrap.sh` (Dart SDK + dipendenze) e `tools/check.sh` (format + analyze + test a output minimo)
- [x] CI GitHub Actions (`.github/workflows/check.yml`): `tools/check.sh` (dal 28/12 solo avvio a mano, per non riempire di mail), solo pacchetti modificati (tutti se cambiano `tools/` o il workflow); con `CI=true` il formato errato fa fallire
- [x] Aggiungere Flutter SDK a `bootstrap.sh` quando nasce `app/` (`tools/bootstrap.sh --flutter`)
- [x] Dipendenze native in `third_party/` (SQLite 3.55.0 compilato dal sorgente, mimalloc) con sha256 in `deps.tsv` e
      `tools/deps.sh` (verify/fetch/install). Dal 29/12 i binari di altri (libmpv, ANGLE) si scaricano dai siti di origine
- [~] Android: collegare `tools/deps.sh install android` a Gradle quando nasce `app/android/`; pubblicare come
      app bundle o `--split-per-abi` (libmpv per 4 architetture, ~23 MB compressi)
      Fatto il collegamento (`app/android/settings.gradle.kts`) e provato compilando i due APK
- [ ] macOS/iOS: provare su un Mac vero `tools/deps.sh install macos|ios` + build senza rete

## Guide e installazione (richiesta utente: "belle guide da mettere su github" e script facoltativi)
- [x] Guide per chi usa app, server e WorldLiveTV, con schermate vere e canali inventati (`docs/guide/`)
- [x] Script facoltativi (`install/`): app su Linux provata da zero, con aggiornamento e rimozione (Ubuntu 24.04);
      server con systemd idem; server con Docker provato con l'immagine già pronta
- [x] Un comando solo per scaricare, installare e aggiornare (README e guide), senza account GitHub (repository pubblico)
- [x] Niente conferme negli script, tranne per disinstallare (richiesta utente)
- [x] Script bilingui, italiano e inglese (richiesta utente): lingua del sistema, `--lang` per forzarla, parametri in inglese
- [x] Aggiornatore nell'app (richiesta utente): controllo automatico, un clic, compilazione locale, sostituzione alla
      chiusura. Provato davvero su Linux
- [ ] Aggiornatore del server: dalla pagina web non può (gira senza privilegi); possibile un timer notturno, che però deve
      evitare le registrazioni in corso
- [x] Versioni aggiornate (richiesta utente): `tools/versions.py` controlla e aggiorna Flutter, Dart e Go con gli sha256.
      31/12: pacchetti pub, moduli Go e azioni dei workflow. Fermi apposta: `test_api` e `material_color_utilities`
      (li fissa Flutter), `cross_file` (file_selector), gVisor (wireguard-go), Gradle, AGP e Kotlin (i massimi che questa
      Flutter dichiara di supportare), mimalloc e libmpv (media_kit; quella di Windows è scelta da noi)
- [x] Installazione senza messaggi spaventosi (richiesta utente): a schermo i passi, il resto in `install.log`; in caso
      di errore le righe utili. Funzioni `work`/`fail` in `install/comune.sh`, `Invoke-Quiet`/`Stop-Failed` in `app.ps1`
- [~] Android: `tools/android.sh` compila i due APK, `standard` (Android 10+) e `legacy` (8.0+). Compilati e firmati
      il 28/12/2026 in cloud (serve un ambiente che raggiunga `dl.google.com`); mai avviati su un dispositivo
- [ ] Android `legacy`: provare su un dispositivo vero se `hwdec=mediacodec` (senza copia) va, e se 128 MB di pausa bastano
- [ ] Provare: `install/app.sh` su Fedora e Arch; server su ARM
- [x] Creatore di container LXC per Proxmox VE e guide per chi parte da zero, mount point e backup (richiesta utente):
      `install/proxmox-lxc.sh`, `docs/guide/proxmox.md`, `server-da-zero.md`, `mount-point.md`, `backup.md`
- [x] Docker senza volumi: solo cartelle normali; `server-docker.sh` copia i dati di un vecchio volume (richiesta utente)
- [x] `server-linux.sh`: `--port`, `--recordings`, `--worldlivetv`
- [x] Pagina che compone comandi e `docker-compose.yml` (`site/`), installazione guidata `--wizard` per Proxmox, Linux e Docker,
      cartelle e file con nomi inglesi, vecchi nomi migrati (richieste utente)
- [x] Cartelle e dischi fisici collegati all'LXC, con percorso a scelta dentro il container (richiesta utente): `--mount`, `--unmount` e
      `--list-disks` in `proxmox-lxc.sh`, righe nella pagina; `--backups` e `--playlists` per Linux e Docker
- [x] Pagina dei comandi: esportare e importare le scelte di ogni destinazione su file JSON con versione (richiesta utente)
- [ ] Provare con un disco USB e un NAS veri: finora solo USB emulati in un Proxmox virtuale
- [x] macOS: con la sandbox della versione release controllare playlist da percorso, istantanee e sidecar WorldLiveTV
      Risolto togliendo la sandbox (l'app si distribuisce fuori dall'App Store); resta la prova su un Mac vero
- [x] App: guide EPG a parte, da link o file (`app/lib/src/ui/guides_dialog.dart`)
- [x] Percorso completo e guide col solo telecomando (richiesta utente): `percorso.md`, `collegare-tutto.md`, `android-tv.md`,
      `fire-tv.md`, TV LG tasto per tasto. Menù di Fire TV e Android TV presi dalla documentazione, mai visti su un dispositivo
- [x] App: collegamento al server con un codice di sei cifre (`ServerPairing`), come la TV LG, per non scrivere il token col
      telecomando. Test automatici; mai provato su una TV
- [x] Guide rilette per chi parte da zero (richiesta utente: «non dare niente per scontato»): `parole.md` con parole e «come si
      fa», «ha funzionato se» nei passi, WorldLiveTV da programma appena installato a primo canale
- [x] WorldLiveTV senza link: liste e gruppi si spuntano in «Aggiungi playlist › WorldLiveTV» e nella pagina del server
      (elenco e indirizzo li dà il componente). Mai provato con il servizio vero
- [x] WorldLiveTV: playlist dal feed che si riapre e si cambia («Liste e gruppi di WorldLiveTV…»); su Mac Python lo prepara
      `install/app.sh` dentro l'app (mai provato su un Mac)
- [ ] WorldLiveTV dentro l'app Android (scelta dell'utente): Python incorporato con Chaquopy, componente nello stesso processo.
      Compilato (APK da circa 45 a 64 MB), licenze e versioni fissate; **mai avviato su un dispositivo**; app 0.1.0+6
- [x] WorldLiveTV provato con il servizio vero da una rete di casa (29/12): 11 liste uguali a Kodi 21, 13 canali su 17 rispondono
- [x] WorldLiveTV riprodotto davvero (31/12, da Linux, rete non italiana): Tv2000 nell'app, La7 con la licenza Widevine vera nella pagina di Chrome
- [ ] Dal server dell'utente non parte nessun canale WorldLiveTV (dal Mac sì): forse manca il componente, in attesa dell'esito
- [x] WorldLiveTV: l'indirizzo risolto non si riusa dopo la scadenza (Rai dava 403)
- [x] Pluto non partiva con la libmpv inclusa per Windows (gennaio 2024): rilegge i sottotitoli vuoti senza arrivare al video.
      Provata mpv-dev-x86_64-20261108-git-55d3feb45c: 13 canali su 13. Adottata il 31/12; manca la prova nell'app
      con una scheda grafica vera (per tornare indietro: `third_party/README.md`)
- [x] Dirette HLS riconosciute anche con le libmpv recenti, che le dichiarano come video con una durata (`LiveEdge`)
- [x] Canali su YouTube e Twitch, da WorldLiveTV e da qualsiasi playlist: lettore ufficiale (vedi «YouTube e Twitch»)
- [ ] WorldLiveTV: `manifest` vuoto per alcuni HLS dietro un rimando
- [ ] WorldLiveTV dentro l'app della TV LG (richiesta dell'utente): da verificare se un Python può stare nell'ipk
- [ ] Download pronto di APK e ipk: senza, chi ha solo una TV deve compilare su un computer (scelta dell'utente)
- [ ] Guide in inglese

## m3u_core (parser M3U)
- [x] Round-trip byte per byte (BOM, CRLF/LF/CR, Latin-1, nessun a capo finale) + fuzz test
- [x] Attributi tolleranti (virgolette doppie/singole/assenti/non chiuse, attaccati, virgole)
- [x] `#EXTGRP`, `#KODIPROP`, `#EXTVLCOPT`, header `url|Header=...`, `plugin://`
- [x] Modifiche chirurgiche: attributi, titolo, gruppo, URL, KODIPROP/EXTVLCOPT, intestazione
- [x] Aggiunta, rimozione, spostamento canali; righe orfane
- [x] Decodifica UTF-16 (BOM `FF FE` / `FE FF`, numero pari di byte): leggibile e sempre identica byte per byte,
      anche con surrogati spaiati; senza BOM o con byte dispari resta il fallback Latin-1
- [x] Modifica della durata `#EXTINF` (`entry.duration = '3600'`/`null`: cambia solo quel token)
- [x] Parsing in streaming/isolate per playlist molto grandi (>100k canali) + benchmark
      (`packages/m3u_core/benchmark/parse_benchmark.dart`: 200 000 canali, 33 MB → lettura ~0,55 s, campi ~0,6 s,
      riscrittura ~0,3 s in JIT nell'ambiente cloud; l'app legge già nell'isolate degli archivi, quindi lo
      streaming non serve per ora. Da rifare se le playlist reali superano il milione di voci)
- [x] Unione di playlist (merge) con deduplica per `tvg-id`/URL (`mergeDocuments`: per indirizzo di default,
      `tvg-id` solo a scelta perché unisce le varianti HD/SD; guide EPG riunite; canali copiati riga per riga).
      Nell'app l'unione resta quella delle playlist figlie; questa serve al server e agli strumenti
- [x] Export: M3U standard, M3U per Kodi (IPTV Simple), JSON, CSV (`exportDocument`; scelta del formato nella
      finestra "Esporta" dell'app, sempre senza credenziali di base; CSV con le formule neutralizzate)
- [ ] Fixture reali anonimizzate in `test/fixtures/` (protette da `.gitattributes -text`)

## epg_core (guida XMLTV)
- [x] Lettore SAX in streaming per `.xml` e `.xml.gz` (decompressione al volo)
- [x] Rilevamento gzip dai magic byte (non dall'estensione)
- [x] Salvataggio in SQLite con indici (canale, ora inizio/fine); importazione atomica per sorgente
- [x] Aggiornamento condizionale con ETag / If-Modified-Since (`EpgUpdater`; download in file temporaneo,
      poi importazione atomica)
- [x] Gestione `tvg-shift` e fusi orari (orari in UTC; `shift` applicato nelle query)
- [x] Più sorgenti EPG con priorità: la migliore vince, le altre riempiono solo le fasce libere
- [x] Pianificazione degli aggiornamenti (`EpgScheduler`: intervallo per sorgente, nuovo tentativo con
      attesa crescente, "aggiorna ora", pulizia dei programmi vecchi; configurazione in `EpgStore.saveFeed`)
- [x] Sorgenti da file locale: reimportazione quando il file cambia su disco (`EpgUpdater.importFile`)
- [x] Nell'app: collegare `EpgScheduler.resolve` al portachiavi (`CredentialVault` di library_core) per
      gli URL EPG con credenziali (es. `xmltv.php?username=…`), e l'`url-tvg` delle playlist alle sorgenti EPG
- [x] Test con file da centinaia di MB (60 MB sempre, 250 MB con `-t pesante`): memoria limitata
- [ ] Opzione per tenere un XMLTV troncato (oggi l'importazione si annulla e resta la versione precedente)
- [x] Nell'app: `EpgStore` in un isolate separato (l'API di `sqlite3` è sincrona) (vedi "App (Flutter)")
- [x] Ricerca nei programmi (FTS5) per la ricerca canali/programmi
      Fatta senza FTS5 (`findProgrammes` in backend_core): app con Ctrl+F nella guida, server con `GET /v1/search`

## Playlist derivate ed editor
Progetto deciso con l'utente: vedi `docs/ARCHITECTURE.md`, "Playlist derivate (copie logiche) ed editor".
- [x] **Fase 1, famiglie:** tipo di sorgente "derivata" (documento M3U proprio + provenienza per voce),
      madri multiple, niente cicli; creazione da una o più madri (tutto o gruppi/canali scelti);
      sincronizzazione "segue le madri" (campo per campo, vincono le tue modifiche, conflitti segnalati) o
      "copia ferma"; canali nuovi per collegamento (includi/ignora/da approvare); aggiornamenti a cascata in
      ordine (madri prima delle figlie); gestore ad albero (figlie rientrate sotto ogni madre, "anche da: …",
      scheda Famiglia); rimozione di una sorgente con figlie: per figlia, togli i canali o tienili come copia
      autonoma; "Unisci con…" sostituita, unioni esistenti convertite in figlie (archivio v10).
      Fatto: motore `derived.dart` (fusione a tre vie, voci ritrovate per titolo o indirizzo, sparite segnate,
      madre non caricata mai = sparita), pianificatore (madri caricate anche se spente per le figlie accese,
      "Aggiorna dalle madri ora"), guide EPG delle madri senza doppioni, scheda Famiglia, dialoghi
- [x] Rimasugli della Fase 1: scelta dei canali alla creazione con "Scegli tu (da approvare)" e approvazione
      per gruppo o tutti insieme; tolto il vecchio codice delle unioni (tabella `source_merge` eliminata in
      v10, archivio, regole, costruttore); conflitto risolto col valore della madre ("Usa la madre", solo i
      campi contesi); scheda Famiglia provata anche a larghezza di telefono (test)
- [ ] Prove a mano della Fase 1 su telefono e TV col telecomando (nessun dispositivo qui)
- [x] **Fase 2, editor:** scheda "Editor" delle figlie (le originali mostrano "Crea una figlia per
      modificarla"): ricerca senza maiuscole (nome, gruppo, `tvg-id`, indirizzo), filtri tutti/conflitti/spariti/
      aggiunti da te e per gruppo, dialogo di modifica (a tutto schermo sul telefono) con nome, indirizzo, gruppo,
      `tvg-*` e gli altri attributi, valore della madre e "usa la madre" sui conflitti; aggiungi/duplica/elimina,
      su/giù con i pulsanti; annulla/ripeti illimitati per la sessione con il nome dell'azione
      (`library_core/editor.dart`, `EditHistory` nel processo in background). Resta: prova a mano su telefono e TV
- [x] **Fase 3, in massa e validatore:** caselle di scelta e "Scegli i visibili"; il pulsante in massa agisce
      sui scelti o, senza scelta, sui visibili: gruppo, prefisso del nome (togli/aggiungi, senza maiuscole),
      trova e sostituisci (nome, gruppo, indirizzo, `tvg-*`; espressioni con `$1`; nome e indirizzo mai vuoti),
      header HTTP come `#EXTVLCOPT` (User-Agent, Referer, togli), elimina con conferma; tutto annullabile, e le
      modifiche che non cambiano nulla non entrano in "Annulla". Validatore (filtro "Problemi", scritto e non
      solo colorato): doppioni (stesso stream), `tvg-id` che la guida non conosce (solo con una guida caricata),
      indirizzi non validi, `#KODIPROP`/`#EXTVLCOPT` prima di `#EXTINF` (restano righe sciolte davanti al
      canale), righe senza canale; i messaggi tagliano tutto dopo `?` (niente credenziali)
      (`library_core/bulk.dart`). Resta: prova a mano su telefono e TV
- [x] **Fase 4:** menu "Strumenti" dell'Editor (`library_core/raw.dart`, `epg_match.dart`, `editor_tools.dart`):
      **vista grezza** (testo M3U modificabile a tutto schermo; le voci identiche o con lo stesso stream non
      ambiguo continuano a seguire la madre, le altre diventano autonome; annullabile); **abbina alla guida**
      (per nome, anche approssimato con coppie di lettere; mai nomi con numeri diversi; i sicuri già spuntati,
      conferma in massa; scrive il `tvg-id` nella figlia); **versioni salvate** (sostituite dalla cronologia,
      vedi "Cronologia delle versioni"); **esporta**
      (senza credenziali di base: utente:password@, parametri tipo `username`/`password`/`token`, percorsi
      Xtream e header `|Cookie=` diventano `xxx`; "Includi le credenziali" solo a richiesta, con avviso;
      "Copia il testo" o file: "Salva con nome…" con `file_selector` su desktop, la finestra del sistema su Android,
      la cartella `esportazioni` dei dati su iOS). La barra dell'Editor ora scorre via con la lista (più spazio sul telefono).
      Restano: prova a mano su telefono e TV; "Salva con nome" su iOS
- [x] **Rifiniture dell'Editor:** il parser M3U lega un `#KODIPROP`/`#EXTVLCOPT` scritto prima di `#EXTINF` al
      canale che segue (prima restava una riga sciolta; round-trip invariato); correzioni rapide nel filtro
      "Problemi": "Togli i doppioni" (resta il primo) e "Proprietà dopo #EXTINF" (sposta le righe, testo
      identico), entrambe annullabili e mantenute agli aggiornamenti della madre; scorciatoie da tastiera
      (Ctrl/Cmd+Z annulla, Ctrl+Y o Ctrl+Maiusc+Z ripete, Ctrl+F cerca, Canc elimina i scelti con conferma;
      nei campi di testo comandano i campi), scritte nei suggerimenti; "Esporta una copia" anche per le
      playlist originali; pulsante "Chiudi" nella finestra di esportazione

## Sorgenti playlist
- [x] Ingresso da **file locali e/o link remoti**, mescolabili liberamente nella stessa libreria
- [x] Ogni sorgente ha: tipo (file/URL), nome, abilitata sì/no, priorità, intervallo di aggiornamento
- [x] File: rilettura quando cambiano su disco; URL: download con cache, ETag e fallback all'ultima copia valida
      (`PlaylistLoader`: le pagine HTML e le risposte vuote non sostituiscono mai la copia buona)
- [x] Pianificatore degli aggiornamenti (`RefreshScheduler`): controlli periodici, "aggiorna ora", nuovi tentativi
      con attesa crescente, eventi solo quando la libreria cambia davvero
- [~] **Sorgenti non comuni, su tutte le piattaforme della release** (richiesta utente): oltre a file e
      HTTP(S), playlist da link di condivisione **Google Drive, Dropbox, OneDrive** (conversione automatica al
      link di scaricamento diretto), **WebDAV** (anche Nextcloud/ownCloud), **FTP/FTPS, SFTP**, condivisioni
      **SMB/NFS** e simili. Stesse garanzie di oggi: cache e ultima copia valida, aggiornamento condizionale
      dove il protocollo lo permette (data/dimensione per FTP/SFTP/WebDAV), credenziali solo nel portachiavi,
      mai nei messaggi d'errore. Valgono anche per le guide EPG
      Fatti link Drive/Dropbox/OneDrive/Nextcloud, WebDAV (`webdav://`, `webdavs://` = http/https), FTP e FTPS
      (`storage_core/ftp.dart`), anche per le guide; SMB/NFS come cartella montata. Manca SFTP
- [x] **Liste JSON e XML** (richiesta utente, 28/12): XSPF, JSPF, W3U, `streams.json` di iptv-org, JSON di Palinsestra ed elenchi
      generici diventano M3U al caricamento (`library_core/foreign_list.dart`, sulla TV LG `service/foreign.js`, stessi casi in
      `library_core/test/foreign_lists.json`). Le liste collegate di W3U non si seguono. Provato dal vero solo con `streams.json`; mai con XSPF o W3U veri
- [x] **Tipo di lista scelto all'aggiunta** (richiesta utente): link M3U, Xtream Codes, file, FTP/WebDAV, server Palinsestra,
      ognuno con i suoi campi; link `get.php` riconosciuto e proposto come Xtream Codes
- [x] **Xtream Codes** (`library_core/xtream.dart`): salvato come link a `player_api.php` con i segnaposto; il caricatore
      legge categorie e canali in diretta e ne fa una playlist M3U con guida (`xmltv.php`) e replay (`xc`, ora del server).
      Vale anche per il server Palinsestra, aggiungendo il link `player_api.php`. Provato solo con un server finto
- [x] **Film e serie Xtream** (richiesta utente): catalogo con categorie, locandine, ricerca e ordinamento, schede,
      stagioni ed episodi, ripresa, visti, "La mia lista", tasto N. Provato con un server finto e 100 mila titoli
- [ ] Xtream Codes: campi dedicati nella pagina del server; un titolo in più
      categorie compare solo nella prima; episodio successivo in automatico (a scelta)
- [x] Link di condivisione **Google Drive, Dropbox, OneDrive** convertiti da soli nel link di scaricamento diretto
      all'aggiunta o alla modifica di una playlist (`directDownloadUrl` in library_core)
- [x] Vista unificata di tutte le sorgenti, con l'origine di ogni canale sempre tracciata
      _Modello, archivio SQLite (`LibraryStore`) e lettura (`PlaylistLoader`) in `packages/library_core`;
      manca l'interfaccia._
- [x] **Importazione parziale**: alla prima importazione (casella "Scegli gruppi e canali", attiva di default)
      e a richiesta dopo (icona nell'elenco playlist) si scelgono gruppi e canali, con albero e conteggi.
      La scelta è una regola (`SourceFilter`, archivio v3), non una copia: si riapplica a ogni aggiornamento;
      gruppi nuovi comparsi dopo: "Importa" o "Ignora" per sorgente. Finché non si sceglie non entra nulla
- [x] **Doppioni in importazione**: l'anteprima segna ogni voce come nuova, già presente (stesso indirizzo
      o `tvg-id`) o simile (stesso nome normalizzato, da verificare); "Salta i canali già presenti"
- [x] **Doppioni già importati**: pagina "Pulizia doppioni" (stesso indirizzo; stesso `tvg-id` in più gruppi;
      nome simile solo come proposta). Azioni: nascondi (con annulla), tieni separati, elenco "Nascosti"
      con "Rimostra". Mai unire o nascondere in blocco i canali solo simili
- [x] **Playlist separate di default** (richiesta utente): ogni sorgente resta con i suoi gruppi e canali
      (cartella di primo livello col suo nome quando le playlist sono più d'una); l'unione è una scelta per
      sorgente ("Unisci con…" / "Separa" nel gestore), visibile e reversibile. Archivio v4
- [x] **Originali intatti** (richiesta utente): le playlist non vengono mai modificate; importazione parziale,
      voci nascoste e unioni sono regole sopra gli originali (scritto in ARCHITECTURE). Test byte per byte per
      file (`controllers_test`) e link (`loader_test`, cache compresa)
- [ ] Pulizia doppioni: "tieni come variante" (unione confermata tra gruppi/sorgenti) dopo la separazione
      per sorgente; ricerca nell'albero dell'anteprima per playlist molto grandi
- [ ] **Gestore delle playlist** — Fase 1 **fatta** (pagina con elenco e schede, unione/separazione,
      priorità con pulsanti, impostazioni, liste sorelle all'aggiunta e nel dettaglio con "Nuova versione",
      confronto tra due playlist; due colonne su schermo largo, elenco → dettaglio su telefono). Da provare a
      mano su TV col telecomando. Fase 2 **fatta**: schede "Regole" (nascondi gruppi/canali, rinomina gruppi,
      sposta canali; contiene/è/espressione regolare; in ordine, con su/giù, interruttore e anteprima dei gruppi
      che corrispondono; "Copia/Incolla regole" via appunti, JSON `palinsestra-regole`) e "Cronologia"
      (aggiornamenti con nuovi/tolti/link cambiati/spostati, dal riassunto leggero delle voci con impronta
      dell'URL, niente credenziali né copie della playlist; versioni delle scelte salvate prima di ogni modifica,
      "Ripristina" annullabile). Archivio libreria v5. Resta la Fase 3 (richiesta utente: "furbo e ricco di funzioni da essere impressionante"):
      pagina dedicata che riunisce ordine e priorità delle sorgenti, stato e aggiornamenti, scelta di gruppi
      e canali, doppioni, unione per sorgente e voci nascoste. Prima di scrivere codice: proporre all'utente
      un piano con l'elenco delle funzioni e farle scegliere. **Piano scelto, Fase 1**: playlist separate di default
      con "Unisci con…" per sorgente, originali verificati, pagina con le schede (Panoramica, Contenuto, Doppioni,
      Nascosti, Impostazioni), liste "sorelle", confronto tra due playlist. Fase 2: cosa è cambiato a ogni
      aggiornamento, regole automatiche (nascondi/rinomina/sposta), annulla e cronologia delle scelte.
      Fase 3 (a scelta): copertura EPG **fatta** (scheda "Guida": quota con guida, stati con guida/in scadenza/
      finita/id sconosciuto/senza id, suggerimenti per nome, "abbina i suggerimenti sicuri", ricerca tra i canali
      della guida; abbinamenti a mano solo per la guida, mai per il failover, in cronologia ed esportabili), salute degli stream **fatta** (scheda "Salute": solo a mano, uno alla volta di default
      con pausa, controllo delicato che non scarica lo stream, stati ok/lento/negato/non trovato/errore server/
      timeout/irraggiungibile/non è uno stream/playlist vuota/da risolvere; filtri, ricontrolla, nascondi i
      canali con problemi da almeno 3 controlli con annulla; esiti salvati senza URL), aggiornamento adattivo **fatto** (per i link con intervallo, attivo di
      default e disattivabile: impara se la playlist cambia davvero, intervallo da ¼ a 4× quello scelto, tra
      30 min e 7 giorni; rispetta Cache-Control max-age/Expires; gli stessi byte riscaricati non contano come
      novità; gli errori non fanno dimenticare; "Prossimo controllo" in Panoramica), statistiche **fatte** (scheda "Statistiche": voci totali/in
      libreria/escluse, gruppi dal più grande con quante voci restano, qualità scritta nel nome SD/HD/Full HD/4K,
      dirette/film/serie/radio, quote con tvg-id/logo/numero/catch-up, HTTPS/HTTP/plugin, server diversi
      (solo il numero), indirizzi ripetuti, intestazioni proprie, DRM dichiarato, riassunto della salute),
      profili di sorgenti **fatti** (insiemi di playlist attive, es. "Casa"/"Sport": menù nella barra principale e
      nel gestore, applica con annulla, salva le attive, rinomina, aggiorna, elimina con annulla; il profilo
      attivo si riconosce dalle playlist accese, mai salvato a parte; un profilo senza playlist rimaste non
      spegne tutto). **Fase 3 completa.** Accendere o spegnere una playlist ora vale subito (prima al giro dopo).
      **Il gestore deve esserci anche su mobile e TV** (richiesta utente): impaginazione a una colonna su
      telefono (elenco → dettaglio), navigazione completa col telecomando su TV (focus visibile, niente
      trascinamento obbligatorio: priorità anche con pulsanti su/giù, niente azioni solo al passaggio del mouse)
- [~] Regole automatiche: anteprima anche per i canali (oggi solo per i gruppi), regole comuni a tutte le
      playlist, esportazione su file oltre agli appunti
      Fatto: "Salva su file…" e "Apri da file…" (JSON `palinsestra-regole`, su desktop) oltre agli appunti
- [ ] Mostrare nell'elenco playlist le sorgenti "in attesa di scelta" (oggi si annulla e si toglie)
- [ ] Unione per sorgente con criteri a scelta (solo `tvg-id`, solo indirizzo, anche gruppi con lo stesso nome):
      oggi l'unione fa tutto insieme
- [x] **README: declinazione di responsabilità** (richiesta utente): Palinsestra è solo un lettore, non fornisce
      contenuti né playlist, va usato solo con sorgenti legali e chi lo usa risponde di ciò che riproduce.
      Consigliare una revisione legale per un testo con valore legale

## Lista canali "furba" (albero)
- [x] Scelta rapida dei gruppi da importare (richiesta utente): ricerca, "Solo questi", inverti, ramo, intervallo con
      Maiusc (`import_selection.dart`); intervallo con Maiusc anche nell'editor delle figlie
- [x] Niente doppioni in fila: le varianti dello stesso canale (stesso `tvg-id`, o nome normalizzato
      come `Rai 1` / `Rai 1 HD` / `RAI 1 FHD`) diventano **un solo nodo** con le varianti come figli
- [x] Varianti visibili (richiesta utente): il numero accanto al canale le apre sotto, con nome e playlist; un clic e si
      guarda quella
- [x] Colonne dei gruppi e dei canali nascondibili (richiesta utente): « in cima alla colonna, tasti B e C
- [x] Albero solo se necessario: un nodo con un solo figlio resta piatto
- [x] Gruppi gerarchici da separatori nei nomi dei gruppi (`Italia | Sport`, `Italia/Sport`) → `Italia › Sport`
- [x] Gruppi con lo stesso nome provenienti da sorgenti diverse vengono uniti
- [x] Variante preferita per canale (qualità, sorgente, priorità) + failover alla successiva (vedi "Failover sicuro")
- [x] Regole di raggruppamento modificabili e un "separa" manuale per i falsi positivi

## Failover sicuro (mai su un canale diverso!)
- [x] Il failover passa **solo** tra varianti dello **stesso canale**: stesso `tvg-id`, oppure raggruppamento
      confermato dall'utente. Le somiglianze solo "fuzzy" del nome non bastano
- [x] Mai confondere canali simili ma diversi: `+1`/timeshift, regionali (`Rai 3` vs `Rai 3 TGR …`),
      versioni locali/estere, canali "HD" con palinsesto diverso
- [x] Se tutte le varianti cadono: si resta sul canale con un messaggio chiaro e nuovi tentativi, **mai zapping automatico**
      (attesa 5 s, 10 s, 20 s… fino a 2 min, dalla variante preferita; "Riprova ora"; azzerati quando torna a funzionare)
- [x] Indicatore visibile della variante in uso e di quando è scattato il failover ("sorgente · 2/3 · ripiego alle 21:03")
- [x] Possibilità di escludere una variante dal failover

## Ordinamento (rispetta la playlist!)
- [x] Default: **ordine originale della playlist**, sia per i gruppi sia per i canali (ordine di prima apparizione).
      Mai riordinare in automatico, al contrario di molti player
- [x] Gruppi uniti da sorgenti diverse: posizione = priorità della sorgente, poi prima apparizione
- [x] Varianti di un canale: nell'ordine in cui compaiono, salvo una variante preferita scelta dall'utente
- [x] Ordinamenti alternativi **solo su richiesta**: alfabetico (senza maiuscole né accenti, numeri naturali),
      per numero canale (`tvg-chno`, chi non ce l'ha in fondo), personalizzato (`sortChannels`, menù "Ordina"
      sopra la lista; vale anche per ricerca e preferiti; con un ordinamento attivo niente "Modifica ordine").
      Ricordata tra un avvio e l'altro nelle preferenze
- [x] Ordine personalizzato salvato e stabile anche dopo l'aggiornamento della playlist
      (i canali nuovi si inseriscono vicino ai loro "vicini" originali, non in fondo a caso)
- [x] Trascinamento nell'interfaccia per l'ordine dei canali: modalità "Modifica ordine" (solo su richiesta) nei
      gruppi senza sottogruppi e nelle liste di preferiti, pulsante "Ordine della playlist" per tornare all'originale
- [~] Ordine personalizzato dei **gruppi** (archivio e interfaccia) e dei canali in gruppi con sottogruppi.
      Fatti i gruppi: clic destro o pressione lunga › "Sposta su/giù", "Ordine della playlist" (per livello; i
      gruppi nuovi in fondo), salvato in `settings.json`. Mancano i canali nei gruppi con sottogruppi
- [x] Ordinamento stabile: a parità di criterio si conserva l'ordine della playlist
- [x] **«Tutti» di ogni playlist in ordine LCN** (richiesta utente) su app, Android TV, TV LG e server: regola in `all_channels.dart` e
      `everyChannel` (`view.js`). Senza Paese scelto valgono i numeri della playlist. Mai provato su dispositivi veri
- [~] **Ordinamento LCN** per paese e regione (richiesta utente), solo se scelto. Fatto: tabelle in `data/lcn/` (Italia con
      19 aree, Francia con oltremare, Stati Uniti, Hong Kong; tolti il 29/12 i paesi la cui fonte non permette il riuso), rigenerate dalle
      fonti ufficiali con `tools/lcn/feed.py`; scelta in due passi (Paese, poi nazionale o regione) uguale in app, server, TV
      LG e pagina; canali senza numero in fondo con l'etichetta «Senza numero LCN», mai col numero di un omonimo; scaricate da `main`; scelta per lista dalla
      pagina di gestione, su TV LG e Android. Mancano: la stessa scelta nell'interfaccia dell'app, altri paesi (solo con fonti
      verificabili: in Spagna non risulta una numerazione ufficiale), altre piattaforme (satellite, cavo), abbinamento a mano
- [ ] **Priorità per le liste miste** (richiesta utente): con canali di paesi o sorgenti diversi nella stessa
      lista, regole chiare e modificabili su chi vince: ordine dei paesi (es. prima Italia, poi Svizzera),
      numeri in conflitto (stesso LCN in due paesi → secondo paese spostato in un blocco a parte, es. +1000 o
      dopo l'ultimo numero), canali senza LCN in fondo nel loro ordine originale, priorità della sorgente come
      spareggio. Tutto reversibile e mostrato in anteprima prima di applicarlo

## Preferiti
- [x] Preferiti per canale (il nodo, non la singola variante): sopravvivono agli aggiornamenti delle playlist
- [x] Più liste di preferiti (es. "Sport", "Notizie") con ordine personalizzato
- [x] Riconoscimento stabile del canale tra aggiornamenti: `tvg-id`, poi nome normalizzato + sorgente
- [x] Preferiti in una sezione dedicata in cima ai gruppi: crea, rinomina, elimina liste; stella su ogni canale
      (menù a caselle se le liste sono più di una); canali spariti tenuti e mostrati di nuovo se ricompaiono
- [x] Accesso rapido da tastiera: `Ctrl+D` canale in visione nei/fuori dai preferiti (lista aperta o la prima,
      creata se manca), `Ctrl+1`…`Ctrl+9` apre la lista N, `Ctrl+0` tutti i canali
- [x] Accesso rapido da telecomando (Android TV) e tasti configurabili (menù rapido, menù del canale)

## Ricerca canali
- [x] Ricerca istantanea mentre scrivi, tollerante a maiuscole, accenti, spazi e refusi (`ChannelSearch` in
      library_core: parole in qualsiasi ordine, una lettera sbagliata da 4 lettere, due da 8; i più somiglianti prima)
- [x] Cerca in nome, `tvg-name`, gruppo, numero canale e (opzionale) programmi EPG in onda/futuri. Fatti nome,
      `tvg-name`, gruppo e numero; mancano i programmi (serve FTS5 nell'archivio EPG)
      I programmi si cercano dalla guida (Ctrl+F)
- [x] Filtri: sorgente, preferiti, solo canali con la guida (il gruppo è quello aperto a sinistra)
- [x] Filtro "solo funzionanti" (serve lo stato di salute dei canali, PR 2)
      "Senza quelli guasti all'ultimo controllo"
- [x] Risultati come nell'albero, senza doppioni (un canale con più varianti è una riga sola)
- [x] Ricerche recenti (quelle da cui si è guardato un canale, al massimo 8), con pulsante per svuotarle
- [x] Digitazione del numero canale da telecomando/tastiera (cifre e tastierino, Invio per non aspettare;
      `tvg-chno` nella vista e poi in tutta la libreria, altrimenti la posizione nell'elenco)
- [x] Numeri dati dall'utente (richiesta utente): menù del canale, o in blocco dal menù "Ordina" per l'elenco in vista;
      vincono su quelli della playlist, che non cambia. Xtream Codes: arriva anche il numero del fornitore (`num`)
- [ ] Controllo parentale: con molti gruppi si bloccano ancora uno alla volta

## Menù Playlist
- [ ] Elenco sorgenti con stato (ultimo aggiornamento, n. canali, errori), aggiungi/modifica/duplica/elimina
- [ ] Aggiorna ora (singola o tutte), abilita/disabilita, riordina per priorità
      (logica pronta: `RefreshScheduler.refreshNow`, `LibraryStore.saveSource`/`setSourceOrder`; manca l'interfaccia)
- [ ] Anteprima prima dell'import (canali, gruppi, EPG dichiarati) e diagnostica errori di rete/formato
- [ ] Apri nell'editor, esporta, associa EPG

## Credenziali delle playlist
- [x] Credenziali per sorgente: utente/password (HTTP Basic o segnaposto nell'URL), token (Bearer),
      header personalizzati, User-Agent (`SourceCredentials` in library_core, usate da `PlaylistLoader`)
- [x] Salvate **solo** nel portachiavi del sistema (Keychain, Credential Manager, Secret Service, Keystore):
      mai in chiaro su disco, nei log o nelle playlist esportate
      (`KeychainVault` in `app/` con `flutter_secure_storage`; `location` salvata con segnaposto
      `{{username}}`/`{{password}}`. Su Linux serve un Secret Service attivo (GNOME Keyring/KWallet):
      se manca, avviso nell'interfaccia e credenziali solo in memoria, mai file in chiaro.
      Da provare su un Mac vero: Keychain classico, senza entitlement `keychain-access-groups`)
- [x] Server: `SecretsFileVault` in sola lettura (`PALINSESTRA_SECRETS_FILE`, es. secret Docker).
      Nota: i secret di Compose senza Swarm sono file in chiaro sull'host (vedi `docs/DATI_E_BACKUP.md`)
- [x] Credenziali nell'URL (`user:pass@host`, parametri query): rilevate e mascherate nell'interfaccia
      (fatti `extractCredentials` per toglierle all'inserimento, `redactUrl` e mascheratura dei valori
      segreti anche nei percorsi Xtream `/live/utente/password/` negli errori; nel gestore l'origine si mostra
      sempre con `redactUrl`); nel dialogo di aggiunta avviso mentre si scrive (credenziali riconosciute, link di
      condivisione) con l'indirizzo come verrà salvato
- [x] Gestione 401/403 con richiesta di nuove credenziali: nel gestore, pulsante "Credenziali…" per i link
      (in evidenza con 401/403 o segnaposto mancanti), nome utente, password e token solo nel portachiavi (la
      password non torna mai all'interfaccia: si sostituisce), poi la playlist si riscarica
- [x] Credenziali per i link dei singoli canali (es. percorsi Xtream nei flussi) quando si esporta una playlist: tolte di
      base, si dice quanti canali ne hanno e si sceglie; i link pubblici dei CDN (`/live/ch-c5/…`) non si toccano più
- [x] **Esportare una playlist come si vede** (ordine, gruppi, numeri, nascosti) da menù, gestore, tasto destro,
      impostazioni e pagina web (`/api/export`; `documentAsSeen`). Su Android si sceglie dove salvare. Da provare su un
      telefono vero; su iOS resta nella cartella `esportazioni` dei dati

## VPN integrata (richiesta utente, su tutte le piattaforme della release)
- [x] **OpenVPN e WireGuard su desktop**: importazione da file o testo, più configurazioni insieme, collegamento a richiesta e
      scollegamento dopo 3 minuti, chiavi nel portachiavi. In spazio utente, senza amministratore (`vpn/`,
      `app/lib/src/vpn.dart`; vedi `docs/ARCHITECTURE.md`)
- [x] Scelta per playlist, gruppo e canale, con esclusioni (`NetworkRoutes`, `RouteTarget`); blocco se cade facoltativo
- [ ] Importazione da codice QR; loghi dalla VPN del loro canale; codici usa e getta (2FA) di OpenVPN
- [x] Android, Android TV e Fire TV, TV LG e server (richiesta utente del 28/12), senza `VpnService`: stesso componente, scelta da
      telecomando, telefono e app collegate. Mai provati su Android né con un servizio VPN vero
- [ ] iOS/tvOS con Network Extension (estensione a pagamento di Apple)
- [x] Blocco per Paese (richiesta utente del 25/12, supera il vecchio "mai per i blocchi geografici"): cerca da sola la VPN del
      Paese del canale e se la ricorda, spenta di partenza e con un avviso dal 29/12 (`packages/backend_core/lib/src/country_rescue.dart`). Mai per aggirare DRM, abbonamenti o licenze
- [ ] Lo stesso per registrazioni e finestre staccate (oggi usano ciò che il player principale ha trovato)

## Menù Impostazioni
- [~] Impostazioni generali e **per utente** (richiesta utente), nell'app e nel server. Fatto: app con utenti gestiti da
      Impostazioni e cambio rapido nella barra (`app/lib/src/settings.dart`; generali = `generalKeys`), server con
      impostazioni generali e utenti con indirizzi propri dalla pagina web. Mancano: preferiti, promemoria e parentale
      per utente (ora comuni), scelta dell'utente all'avvio, stesse preferenze su più dispositivi tramite il server (preferiti e promemoria: fatto, `device_sync.dart`)
- [~] Generali: lingua, tema chiaro/scuro, avvio sull'ultimo canale. Fatti: pagina "Impostazioni" (ingranaggio) a sezioni, con
      ricerca, accanto al video se c'è posto (`settings_page.dart`; voci in `settings_entries.dart`),
      tema scuro/chiaro/sistema, ordinamento della lista e azione del timer ricordati in `settings.json` nella
      cartella dei dati (`app/lib/src/settings.dart`, scrittura sicura); "Riprendi l'ultimo canale guardato"
      (solo la chiave del canale, mai l'indirizzo). Manca la lingua
- [x] Player: decodifica hardware o solo software, lingue preferite di audio e sottotitoli
- [x] Player: buffer (1/5/15/30 s) e qualità preferita (risparmio dati = variante più bassa nei flussi HLS)
- [ ] EPG: sorgenti, frequenza di aggiornamento, giorni da conservare, fuso orario/offset
- [x] Registrazioni: cartella, formato, margini, spazio minimo libero
      Formato: quello del flusso (TS o MP4), senza scelta
- [x] Rete: timeout, tentativi, proxy, User-Agent predefinito
      `NetworkOptions` in storage_core: proxy HTTP senza nome utente, attesa, User-Agent (la rete di casa resta diretta)
- [~] Cache: dimensione e pulizia (loghi, EPG, playlist)
      Loghi: al massimo 100 MB, pulizia da sola all'avvio. Mancano la pulizia a mano e le altre cache
- [x] Backup/ripristino di impostazioni, sorgenti, preferiti e ordini personalizzati (credenziali escluse)
      `app/lib/src/backup.dart`, Impostazioni

## Player (robusto e completo, non scarno)
- [x] Riconnessione automatica con backoff + failover alla variante successiva **dello stesso canale** (vedi "Failover sicuro");
      header del canale (`#EXTVLCOPT`, suffisso `|`) passati al player, User-Agent della sorgente come base
- [x] Buffer configurabile (Impostazioni › Riproduzione)
- [x] Pausa e riavvolgimento del live (timeshift locale)
      In memoria (128 MB–4 GB), tasti K/J/L/D: `transport_bar.dart`
- [x] Tracce audio e sottotitoli scelte durante la visione (pulsante o tasto T, tasto Sottotitoli del telecomando)
- [ ] Sottotitoli DVB/teletext da provare su flussi veri, sincronizzazione A/V e sottotitoli
- [x] Rapporto d'aspetto e zoom/ritaglio: automatico, 16:9, 4:3, riempi, allarga (tasto R)
- [x] Deinterlacciamento e volume livellato (impostazioni)
- [x] Volume livellato, upmix e Dolby/DTS diretti su Windows e macOS: libmpv complete al posto di quelle ridotte di
      media_kit (`third_party/README.md`). Quella di Windows provata con Wine, quella del Mac solo controllata: da
      provare sui computer veri. Su telefoni e TV i comandi non si mostrano
- [ ] media_kit e Swift Package Manager: il supporto è nel ramo main di media_kit ma non su pub.dev (issue 1473). Quando
      esce, aggiornare `media_kit_libs_macos_video` e `media_kit_video`; la loro libmpv nuova è di nuovo quella ridotta,
      quindi va sostituita con la versione `encodersgpl`. Fino ad allora non passare a una versione di Flutter che
      rifiuta i plugin senza SPM
- [x] Barra del canale con variante, provenienza e qualità, − e + per canale e variante (tasto Q), soglie vicine ai bordi;
      elenco dal bordo sinistro (`ui/edge_panel.dart`); playlist e gruppi richiudibili (`closedGroups`, per utente);
      tasto destro ovunque (`ui/context_menu.dart`). Da provare su Windows e Mac veri
- [x] Barra di una riga in miniatura e finestre ridotte; durata della barra in secondi (1-60), anche col mouse lontano;
      barra ed elenco dal bordo un po' trasparenti (contrasto ≥ 4,5:1 anche sul bianco)
- [x] Barra dei comandi meno sensibile (solo ai bordi del video), chiudibile con ✕ o O; info tecniche in un pannello a parte (I)
- [x] Fermare davvero un canale (tasto `.` o ⏹), senza toccare le registrazioni; pulsante "Riprendi"
- [x] Uscita audio: automatica, come l'originale, mono, stereo, 5.1, 7.1 e passaggio diretto di Dolby/DTS (`audio_output.dart`)
- [x] Riquadri (PiP): 1 canale grande + 4 piccoli, scambio senza riaprire i flussi, rifiuti del fornitore scritti nel
      riquadro (`pip.dart`)
- [x] Schermo intero vero (finestra del sistema + solo video): `F`, `F11`, doppio clic o pulsante sul video; `Esc` esce
- [x] Picture-in-picture, sempre in primo piano: mini lettore (tasto P o pulsante sul video) con finestra 16:9
      piccola sopra le altre, Esc per tornare; canale `palinsestra/window` scritto nei runner desktop (niente
      plugin in più). Da provare a mano su Windows e macOS; su Android serve il PiP di sistema (con `app/android/`)
- [x] Overlay info: EPG corrente/successivo, qualità, bitrate, codec, buffer (statistiche per diagnosi; pulsante e tasto I)
- [x] Info tecniche anche su TV LG, Android TV e telefoni: profilo, HDR, lingua, fotogrammi persi, tipo di flusso, VPN
- [x] «Mostra link» del canale ovunque, credenziali coperte finché non si chiede, codice QR locale sulle TV
      (da provare su dispositivi veri)
- [~] Zapping veloce (precaricamento canale successivo/precedente), ultimo canale, numeri da tastiera/telecomando.
      Fatti ultimo canale (Backspace, giallo) e numeri; manca il precaricamento
- [x] Scorciatoie da tastiera e telecomando configurabili
- [x] Screenshot del video (tasto S o pulsante sul video): PNG nella cartella Immagini, percorso mostrato
- [x] Catch-up/replay quando la sorgente lo supporta (`catchup`, `catchup-source`, `catchup-days`,
      `catchup-correction`; modi default, append, shift, Flussonic, Xtream, vod): "Rivedi"/"Dall'inizio" nella guida,
      "Torna alla diretta" sul video, niente failover in replay
- [~] Catch-up: valori predefiniti dall'intestazione `#EXTM3U` (la funzione li accetta, ma l'app non ha ancora
      l'intestazione: serve `backend.dart`, PR 2) e `{catchup-id}` dalla guida
      Fatti i valori dell'intestazione; manca `{catchup-id}` dalla guida
- [x] **Contenuti protetti da DRM, solo in modo legittimo**: vedi «Contenuti DRM»

## Accelerazione hardware automatica
- [ ] Rilevamento automatico del decoder hardware disponibile (mpv `hwdec=auto-safe`):
      NVDEC/D3D11VA (Windows), VideoToolbox (macOS/iOS), VA-API (Linux), MediaCodec (Android)
- [ ] Fallback software immediato e silenzioso se il decoder hardware fallisce, per singolo codec
- [x] Indicatore nel riquadro statistiche (hardware/software)
- [x] Override manuale della decodifica nelle impostazioni (hardware automatica / solo software)

## Telecomando e scorciatoie
- [x] Navigazione completa con frecce/OK/Indietro (`tv_scope.dart`): da provare su Fire TV e box veri
- [x] Pressione lunga di OK e ☰ = opzioni; tasti senza nome (`KEYCODE_UNKNOWN`) assegnabili (`remoteKey`)
- [x] Su Android i tasti del volume restano al sistema
- [~] Tasti multimediali, numeri canale, CH+/CH−, Info, Guida, Rosso/Verde/Giallo/Blu, gamepad. Fatti: numeri,
      CH+/CH−, ⏭/⏮, ⏯ (ferma o riprende), ⏹, Guida, Info, rosso preferiti, verde guida, giallo ultimo canale, blu
      scorciatoie, zoom = schermo intero. Manca il gamepad
- [x] Scorciatoie da tastiera per tutto (zapping, volume, audio, sottotitoli, qualità, registra, preferiti, cerca)
- [x] Mappatura personalizzabile con rilevamento dei conflitti e ripristino predefiniti (Impostazioni ›
      Scorciatoie: si preme il tasto da aggiungere; un tasto già usato passa alla nuova azione e lo si dice)
- [x] Riepilogo scorciatoie richiamabile (tasto `?`)
- [~] Menù con tutte le funzioni (`ui/app_menu.dart`, voci in `home_page.dart`; un test controlla che ogni azione della
      tastiera ci sia) e barra del titolo del sistema con canale, programma e colori del tema (`ui/title_bar.dart`,
      `setTitleBar` nei runner). Provati su Linux; sul Mac si compila e parte, il resto da provare; mai su Windows.
      Sul Mac il pulsante verde ingrandisce e basta (richiesta utente): lo schermo intero è solo del video

## Multiview
- [x] Più canali contemporaneamente: layout 2 (affiancati), 3, 4 (griglia 2×2), 1 grande + piccoli (tasto V o
      pulsante nella lista canali; il canale in visione va nel primo riquadro e all'uscita si riprende quello con l'audio)
- [x] Audio su un solo riquadro alla volta (quello selezionato), cambio con clic/tasto (1…4)/tocco
- [x] Ingrandire un riquadro (doppio clic o F) e tornare alla griglia (Esc); zapping indipendente per riquadro
- [~] Limiti rispettati e segnalati: decoder hardware disponibili, banda, connessioni massime del provider
      (qualità ridotta automatica nei riquadri piccoli). Fatto: avviso nel menù delle disposizioni ed errori
      scritti nel riquadro; mancano il conteggio dei decoder e la qualità ridotta
- [x] Failover sicuro valido anche per ogni riquadro (ogni riquadro ha il suo player con nuovi tentativi)
- [x] Configurazione del multiview ricordata (disposizione e canali dei riquadri, in `settings.json`)

## Promemoria dei programmi
- [x] Promemoria dalla guida EPG su un programma (anche ricorrente per titolo): "Promemoria" e "Tutte le puntate"
      nei dettagli della guida (stesso canale e titolo senza maiuscole, prossimi 7 giorni, puntate tolte a mano non
      rimesse), elenco e serie nelle Impostazioni; `app/lib/src/reminders.dart`, `reminders.json`
- [~] Notifica discreta prima dell'inizio (anticipo configurabile) con azioni: "Guarda", "Registra", "Ignora".
      Fatto: avviso in basso 1/2/5/10/15 minuti prima (Impostazioni › Promemoria), letto dagli screen reader, con
      "Guarda", "Registra" e "Ignora"; mancano le notifiche di sistema ad app chiusa
- [x] Opzione di passaggio automatico al canale all'inizio del programma (solo se scelto dall'utente: Impostazioni ›
      Promemoria; passa dal PIN del controllo parentale se il canale è bloccato)
- [x] Elenco promemoria gestibile (Impostazioni, con "togli"); sovrapposizioni tra promemoria di canali diversi
      segnalate con un avviso
- [x] Conflitti con le registrazioni (quando esisteranno)
      Avviso se alla stessa ora si registra un altro canale
- [x] Promemoria aggiornati se l'EPG sposta l'orario del programma (stesso canale e titolo, entro 3 ore)

## Guida con anteprima e barra info (ispirazione: OpenATV/enigma2)
- [x] **Guida con il canale in un riquadro** (picture-in-guide): il video continua in un angolo mentre
      si sfoglia la guida (riducibile a un pulsante); nella lista canali il video è già accanto
- [x] **Barra info al cambio canale**: fascia scura in basso con logo, numero e nome del canale, programma in
      corso (titolo, orario, avanzamento) e successivo; qualità e tracce nel riquadro statistiche e nel menù tracce
- [x] La barra sparisce da sola dopo pochi secondi (3/5/10 s o sempre visibile); tasto Info o tocco per richiamarla
- [ ] Anteprima del canale selezionato nella lista prima di confermare lo zapping (opzionale)

## Registrazioni automatiche dalla guida (equivalente dell'AutoTimer di enigma2, richiesta utente)
Solo l'idea viene da enigma2: nomi, codice, grafica e impaginazione sono nostri.
- [~] Regole di registrazione automatica: cercano nella guida EPG per titolo (esatto, contiene, inizia con,
      espressione regolare), parole nella descrizione, canali o gruppi, giorni della settimana e fasce orarie
      Fatto (app e server, `stream_core`): titolo, trama, un canale, giorni, ora. Mancano espressioni regolari e gruppi
- [x] Ogni aggiornamento della guida riapplica le regole e programma le registrazioni (anche sul server, 24/7)
- [x] Niente doppioni: salta episodi già registrati o programmati (titolo + sottotitolo/episodio/descrizione,
      a scelta), anche se trasmessi su un altro canale o in replica
- [~] Margini prima/dopo, cartella e nome del file per regola, limite di registrazioni da tenere
      Fatti margini generali e numero da conservare; mancano cartella e nome per regola
- [~] Conflitti con le altre registrazioni (sintonizzatori/connessioni massime del provider): avviso e scelta
      Fatto l'avviso; manca la scelta automatica in base alle connessioni del fornitore
- [x] Anteprima "cosa registrerebbe questa regola" prima di salvarla; elenco delle registrazioni create da
      ogni regola; ricerca di prova sulla guida attuale
- [~] Insensibile alle maiuscole (vedi "Maiuscole indifferenti"); regole esportabili come le regole delle playlist
      Manca l'esportazione
- [~] Interfaccia anche su telefono e TV (telecomando), come il gestore delle playlist
      Scritta per tastiera e tocco, mai provata su un dispositivo

## Registrazioni: pannello dettagliato (desktop)
- [~] Nella scheda Registrazioni, **elenco dettagliato delle registrazioni in corso**: canale, programma corrente
      dall'EPG, inizio/fine previsti, durata registrata, dimensione del file, spazio residuo stimato
      Fatti canale, orari, dimensione, spazio stimato; manca il programma corrente
- [x] **Salute del flusso registrato fin lì**: bitrate attuale e medio, interruzioni e riconnessioni,
      segmenti persi, errori di continuità, linea temporale con i "buchi" evidenziati, stato a colori (ok/attenzione/errore)
      `recording_health.dart`; errori di continuità solo nei flussi TS diretti
- [x] Tasti per ogni registrazione: **▶ guarda** (anche mentre registra), **⏸ pausa**, **⏹ stop**
- [~] Le registrazioni continuano anche chiudendo il pannello o la finestra principale
      Continuano chiudendo il pannello; chiudendo la finestra l'app chiede conferma e le ferma

## Finestre staccabili (desktop, multi-schermo)
- [x] **Staccare un canale in una finestra separata**, spostabile su un altro schermo
      Tasto W o pulsante: `app/lib/src/detached.dart` (un secondo processo collegato al primo)
- [x] Ogni finestra staccata ha i suoi **controlli dello stream** (volume, audio, sottotitoli, qualità, schermo intero,
      stop, info tecniche, sempre in primo piano)
      e un modo per fare **zapping** (lista canali compatta, CH+/CH−, ricerca rapida)
- [~] Riaggancio alla finestra principale con un clic; posizione e schermo ricordati
      Riaggancio fatto; mancano posizione e schermo ricordati
- [ ] Limiti di risorse condivisi con il multiview (decoder, banda, connessioni)

## Timer di spegnimento
- [x] Durate rapide (15/30/60/90 min, personalizzata 1–720) e **"a fine programma"** usando l'EPG
      (`app/lib/src/sleep_timer.dart`, menù con la luna nella barra del player)
- [x] Avviso prima dello scadere con "Rimanda" / "Annulla" (nell'ultimo minuto, nella barra, letto dagli screen
      reader); volume che si abbassa negli ultimi 30 s e torna com'era dopo
- [~] Azione finale configurabile: ferma riproduzione o chiudi app (uscita ordinata) fatte; manca la sospensione
      del PC/dispositivo (serve codice per ogni sistema)
- [x] Opzionale "Stai ancora guardando?" dopo 2/3/4/6 ore senza tasti né mouse (senza risposta in 1 min si ferma)
- [x] Non interrompe mai le registrazioni in corso

## Controllo parentale
- [x] PIN (salvato solo come hash, mai in chiaro) per sbloccare canali, gruppi o sorgenti bloccati. Fatto
      (`app/lib/src/parental.dart`, `parental.json`): PIN di 4–8 cifre come PBKDF2-HMAC-SHA256 con sale (120 000 giri,
      in un isolate), canali, gruppi (anche i sottogruppi) e playlist intere bloccati, finestra da Impostazioni ›
      Controllo parentale
- [ ] Blocco per classificazione EPG (`<rating>` XMLTV) quando disponibile, e per fascia oraria
- [x] Nascondere automaticamente i gruppi per adulti (parole chiave configurabili), non solo bloccarli: parole fisse
      a parola intera (adult, adulti, xxx, 18+, porn, erotic…) più quelle aggiunte nella finestra
- [x] Sblocco temporaneo (30 min, 1 ora, 3 ore o fino alla chiusura), poi blocco automatico (il canale bloccato
      in visione si ferma); "Blocca adesso"
- [ ] Profili (es. "Bambini") con lista canali e impostazioni ridotte
- [x] Impostazioni e modifiche alle playlist protette dal PIN; recupero del PIN previsto: con i blocchi attivi
      Impostazioni e gestore delle playlist chiedono il PIN; recupero = cancellare `parental.json` (scritto nella finestra)
- [~] Applicato ovunque: lista, guida, ricerca, multiview, registrazioni e promemoria. Fatto per lista, ricerca,
      guida, preferiti, numeri, zapping e ripresa all'avvio (filtro in `LibraryController`, cancello in
      `PlaybackController.gate`); multiview/registrazioni/promemoria quando esisteranno

## Controlli desktop: mouse, trackpad, telecomando PC
- [x] Mouse: clic per selezionare, doppio clic schermo intero, rotella per volume, tasto centrale = muto
- [x] Clic destro (o pressione lunga) sul canale = menù: guarda, guarda una variante, preferiti, informazioni
- [x] Mouse: rotella per lo zapping in alternativa al volume (Impostazioni › Riproduzione)
- [x] "Registra" nel menù del canale quando ci saranno le registrazioni
- [x] Puntatore e overlay che si nascondono da soli quando il mouse è fermo; overlay che compaiono al passaggio
- [ ] Trackpad: scorrimento a due dita nella guida EPG (orizzontale = tempo, verticale = canali),
      pizzico per zoom/riempimento del video, gesti a due dita per lo zapping (configurabili)
- [~] Trascinamento: playlist nella finestra, canali nei preferiti e nell'ordine personalizzato
      Al posto del trascinamento: `.m3u` aperto con l'app o come argomento (`single_instance.dart`)
- [ ] Telecomandi PC: MCE/IR (es. Flirc), air mouse, tastierine con tasti multimediali, numeri canale
- [x] Ogni azione raggiungibile con mouse, tastiera **o** telecomando, senza vicoli ciechi

## Computer con lo schermo touch
- [x] Modalità touch Automatica / Sempre / Mai (`touch_scope.dart`): comandi da 56 dp, righe più alte, tastierino per numeri
      e PIN (`number_pad.dart`), canale prima/dopo e numero nella barra, blocco dei tocchi anche su desktop
- [ ] Prova su uno schermo touch vero (Windows e Linux), compresa la tastiera a schermo del sistema nei campi di testo

## Controlli a gesti (mobile)
- [x] Tocco: mostra/nasconde i controlli; doppio tocco a sinistra/destra = indietro/avanti nel timeshift
- [x] Scorrimento verticale: metà sinistra = luminosità, metà destra = volume
- [x] Scorrimento orizzontale = avanzamento nel timeshift; scorrimento a due dita in su/giù = zapping
- [~] Pizzico = zoom/riempimento; pressione lunga = info del programma e menù rapido
      `touch_gestures.dart`, mai provato su un dispositivo; manca il menù rapido
- [ ] Scorrimento dal bordo = pannello canali / guida EPG senza fermare la visione
- [~] Gesti personalizzabili o disattivabili, feedback aptico, blocco schermo contro tocchi accidentali
      Si spengono, vibrazione breve, blocco dei tocchi a schermo intero; non personalizzabili
- [~] Rotazione automatica/bloccata, PiP all'uscita dall'app, controlli nella schermata di blocco
      PiP di Android col pulsante del mini lettore, mai provato; il resto manca

## Flussi multiqualità (HLS/DASH)
- [ ] Modalità: automatica (ABR), qualità massima, qualità fissa, limite di risoluzione o di bitrate
- [ ] Preferenze per tipo di rete (Wi-Fi/Ethernet vs mobile) e per singolo canale
- [x] Selettore qualità nel player, con le varianti reali del manifest (risoluzione, fps, bitrate, codec)
      Nel menù delle tracce (T)
- [ ] Preferenza codec (es. H.264 vs HEVC/AV1 secondo l'hardware) e lingua audio preferita
- [ ] Stessa logica per le varianti di canale raggruppate nell'albero

## Registrazioni (menù a parte, senza disturbare la visione)
- [x] Menù "Registrazioni" separato: in corso, programmate, completate, errori
      `app/lib/src/ui/recordings_page.dart` (H)
- [x] Registrazione immediata del canale in visione o di qualsiasi altro, **anche di più canali insieme**
      E, oppure "Registra…" nel menù del canale: `app/lib/src/local_recorder.dart`
- [x] Motore separato dal player (copia del flusso senza ricodifica): la visione non rallenta
- [x] Programmazione dalla guida EPG (fatto, sul server collegato: `app/lib/src/server_recorder.dart`); con margini
      regolabili; mancano ricorrenze per titolo o fascia oraria
      Anche sul computer e con regole per titolo e fascia oraria
- [~] Controllo spazio libero, conflitti di banda/connessioni, ripresa dopo interruzioni dello stream
      Mancano i conflitti tra collegamenti
- [ ] Qualità da registrare (ABR o fissa), formato TS/MKV
- [~] **Nomi file dall'EPG** se disponibile (titolo, episodio, canale, data/ora), altrimenti canale + data/ora;
      modello personalizzabile (es. `{titolo} - {canale} - {data}`)
      Schema fisso scelto dall'utente: `AAAA.mm.GG-HH.mm.SS.mmm-canale-trasmissione`
- [x] Nomi **sempre validi per Windows** (anche su Linux/macOS, per NAS e condivisioni): niente `< > : " / \ | ? *`
      e caratteri di controllo, niente punto/spazio finale, niente nomi riservati (`CON`, `PRN`, `AUX`, `NUL`,
      `COM1`–`COM9`, `LPT1`–`LPT9`), limite di lunghezza del percorso, numerazione se il file esiste già
- [ ] Notifiche discrete (inizio/fine/errore) senza interrompere la visione
- [ ] Nota legale: registrare solo dove consentito (uso personale secondo la legge locale)

## Interfaccia
- [ ] **Tema scuro** come predefinito (più tema chiaro), colori d'accento personalizzabili
- [ ] Moderna e bella, ma **leggera**: avvio rapido, scorrimento fluido anche con decine di migliaia di canali
- [ ] **Non invasiva**: durante la visione nessun popup; overlay che spariscono da soli; notifiche discrete
- [ ] Animazioni brevi e disattivabili; contrasti e dimensioni leggibili anche dal divano (modalità TV)
- [ ] Layout adattivo: desktop, tablet, telefono, TV

## Contenuti DRM
Come funziona: `docs/ARCHITECTURE.md`, «Canali protetti (DRM)». Vincolo: solo riproduzione autorizzata con i moduli
ufficiali, **nessun aggiramento delle protezioni**, niente registrazioni.
- [x] Dati DRM dalle playlist (`#KODIPROP`, tre forme) e da WorldLiveTV; motore scelto da solo canale per canale
- [x] Windows: WebView2 nell'app, con ripiego sul browser · Linux e macOS: browser predefinito · Android: WebView
- [x] Segno «DRM» / «DRM?» accanto ai canali in app, server e TV (31/12), anche per WorldLiveTV senza aprirli tutti
- [ ] Provare con un servizio vero: Widevine e PlayReady (qui provato solo ClearKey con un flusso fatto in casa)
- [ ] Windows vero: riquadro WebView2 (posizione, clic che arrivano all'app, menù) e se contiene Widevine
- [ ] Android: provare `DrmView.kt` (compila); se la WebView limita troppo la qualità, valutare Media3
- [ ] FairPlay (iPhone, iPad, Safari): serve il certificato del servizio, che le playlist non portano

## YouTube e Twitch
Come funziona: `docs/ARCHITECTURE.md`, «YouTube e Twitch». Vincolo: solo lettori ufficiali, mai coperti, mai il flusso.
- [x] Link riconosciuti nell'app, nel server e sulla TV LG; provato a schermo su Linux (app
      vera, Chromium, i due servizi veri, 29/12)
- [x] La parte Android compila (APK standard, 29/12; mai avviato su un dispositivo)
- [ ] Provare dal vero: Windows (WebView2), Android, Android TV e Fire TV (apertura dell'app), TV LG (app di YouTube e browser)
- [ ] Mac: lettore dentro l'app con WKWebView, invece del browser
- [ ] iPhone e iPad: aprire l'app o la pagina ufficiale
- [ ] App collegata a un server: un canale WorldLiveTV del server che porta a YouTube non si apre (la TV LG sì)

## Loghi
- [ ] Priorità: `tvg-logo` → `<icon>` EPG → repository loghi
- [x] Cache su disco con scadenza
      `logo_cache.dart`: 14 giorni, copia vecchia se il server non risponde
- [~] Placeholder generato (iniziali + colore)
      Iniziali fatte

## App (Flutter)
- [x] `flutter create` in `app/` (Flutter 3.50, Linux/Windows/macOS): scheletro con gruppi · canali · video,
      barra info con EPG in onda/successivo, failover sicuro, aggiunta/rimozione playlist, scorciatoie base
- [x] CI: `check.sh app` + build Linux/Windows/macOS (`.github/workflows/app.yml`; build Windows/macOS
      mai provate in locale: controllare il primo giro)
- [x] Player media_kit (libmpv): licenze dei binari inclusi verificate sui binari stessi: mpv `-Dgpl=false`,
      FFmpeg LGPLv3+, niente GPL/nonfree, tutto compatibile con GPL-3.0 (dettagli in `third_party/README.md`)
- [x] Avvisi di licenza nell'app: "Informazioni" (GPL, link al sorgente e ai sorgenti di libmpv) + pagina licenze
      con 47 componenti nativi (`app/assets/licenses/`, `app/lib/src/license_data.dart`, controllati da un test)
- [x] Pacchetti di release: `THIRD_PARTY_NOTICES.txt` accanto all'eseguibile (`app/tool/notices.dart`, lo esegue la CI
      dopo la build; solo i componenti di quel sistema + licenze Dart/Flutter da `NOTICES.Z`)
- [ ] Avvisi anche dentro i pacchetti Android/iOS e negli installer, quando ci saranno
- [ ] Interfaccia in italiano anche per i testi di Flutter (es. "View licenses" nella finestra Informazioni)
- [x] Windows: `d3dcompiler_47.dll` (proprietario Microsoft) escluso dal pacchetto, si usa quello di sistema;
      controllo in CI
- [ ] Windows: provare su un PC vero che il video parta senza `d3dcompiler_47.dll` nel pacchetto
- [x] Portachiavi del sistema dietro `CredentialVault` (`KeychainVault`; pulizia delle voci di sorgenti rimosse)
- [x] Archivi in un isolate separato (`packages/backend_core`, condiviso col server): archivi, caricamento playlist, pianificatori,
      costruzione dell'albero e sincronizzazione delle guide `url-tvg` girano lì; l'interfaccia riceve copie
      (`LibraryUpdate`) e chiede "in onda/successivo" in blocco, con cache fino alla fine del programma.
      Il portachiavi resta nell'isolate principale (plugin di sistema) e l'isolate lo usa via messaggi
- [ ] Isolate: misurare il costo della copia dell'albero con playlist molto grandi (>100k canali); se serve,
      mandare solo le differenze o tenere l'albero nell'isolate e chiedere le pagine visibili
- [ ] Decodifica hardware (NVDEC, VideoToolbox, VA-API) (impostato `hwdec=auto-safe`; da verificare sui tre sistemi)
- [x] Preferiti e ordine dei canali nell'interfaccia (vedi "Preferiti" e "Ordinamento")
- [ ] Playlist manager (vedi "Sorgenti playlist") (oggi: aggiungi, aggiorna, elimina, stato/errori)
- [x] Guida EPG a griglia (`app/lib/src/ui/guide_page.dart`, tasto `G` o pulsante): canali della vista attuale
      (gruppo, preferiti o ricerca), tempo in orizzontale (da 6 ore fa a 7 giorni avanti), linea di "adesso",
      scorrimento con trascinamento, Maiusc+rotella, trackpad, frecce, "Adesso"/±2 ore/giorno dopo; clic su un
      programma = dettagli e "Guarda", clic sul canale = sintonizza. Dati a blocchi di 6 ore dall'isolate
      (`GuideData`), una richiesta per blocco con tutti i canali visibili
- [~] Guida: video in un riquadro mentre si sfoglia (vedi "Guida con anteprima"), salto a data/ora,
      promemoria e registrazione dal programma, navigazione completa da tastiera/telecomando tra le celle
      Manca il salto a una data a scelta
- [x] Guida sul telefono: colonna dei canali stretta, pulsanti in un menù; sulla TV una griglia apposta (`tv_guide.dart`)
- [ ] Guida: provarla a mano con una guida vera e molti canali (fluidità dello scorrimento)
- [~] Android / Android TV, poi iOS (nota: GPL e App Store sono in conflitto)
      `app/android` compilato (mai avviato su un dispositivo); `app/ios` scritto, mai compilato

## Desktop: Windows, macOS, Linux
- [ ] **Windows** 10/11 x64 (poi ARM64): installer (MSIX o Inno Setup) + versione portable; decodifica D3D11VA/NVDEC
- [ ] **macOS** 13+ universale (Apple Silicon e Intel): `.dmg`; decodifica VideoToolbox;
      firma e notarizzazione richiedono l'account sviluppatore Apple (senza: avviso Gatekeeper da superare a mano)
- [ ] **Linux** x64 (poi ARM64): AppImage e Flatpak (poi `.deb`); X11 e Wayland; decodifica VA-API/NVDEC
- [ ] Associazione file `.m3u`/`.m3u8`, trascinamento di playlist nella finestra, apertura da riga di comando
- [x] Finestra: schermo intero nativo tramite `media_kit_video` (nessuna dipendenza in più; `app/lib/src/window.dart`)
- [ ] Schermo intero: provarlo a mano su Windows, macOS e Linux; se l'utente esce dallo schermo intero dal sistema
      l'app lo sa su macOS e Linux, non ancora su Windows
- [ ] Schermo intero: nascondere il puntatore del mouse dopo qualche secondo di inattività
- [~] Finestra: sempre in primo piano, mini-player, multi-monitor, posizione ricordata
- [ ] Tasti multimediali della tastiera e integrazione con i controlli multimediali del sistema
      (Windows SMTC, macOS Now Playing, Linux MPRIS)
- [x] Inibizione dello standby e dello screensaver durante la visione (anche in multiview; non con il lettore
      fermo o in errore): `KeepAwake` + canale `palinsestra/window` (GTK `gtk_application_inhibit`, Windows
      `SetThreadExecutionState`, macOS `IOPMAssertion`). Da provare a mano sui tre sistemi
- [x] Linux senza un servizio portachiavi: l'app parte e avvisa che le credenziali valgono solo per la sessione. La
      chiusura veniva dal motore di Flutter, che rompeva le eccezioni C++ dei plugin (`runner/CMakeLists.txt`)
- [x] Linux, desktop principali (richiesta utente): barra del titolo, primo piano, schermo acceso (`runner/keep_awake.cc`),
      tema, icona, `.m3u`. Provati i gestori di finestre di GNOME, KDE (X11 e Wayland), Xfce, MATE, Cinnamon, Openbox, labwc,
      Sway e i3, senza GPU e senza il desktop completo attorno
- [ ] Linux: da provare COSMIC, Hyprland, Budgie e LXQt completi, KWallet e KeePassXC veri, installazione su Fedora, Arch, openSUSE
- [x] Percorsi dati corretti per ogni OS (AppData, Application Support, XDG)
- [ ] Build e test automatici per i tre sistemi nella CI

## TV LG (webOS)
- [x] Prima versione: pagina `/tv` del server (`tv_page.dart`) e app `tv/webos/` che la apre; codice di collegamento,
      gruppi, canali, in onda, numeri, zapping con le frecce, ripresa dopo un'interruzione. Provata in Chrome con HLS, MPEG-TS
      e 20.000 canali finti; pacchetto `.ipk` creato con gli strumenti LG
- [x] App che funziona senza server (richiesta utente): servizio interno `tv/webos/service/`, liste M3U e Xtream Codes, guida,
      intestazioni proprie, lista mandata dal telefono con un codice. Con 100.000 canali finti: circa 220 MB di memoria sul PC
- [x] Gestione da un altro dispositivo (richiesta utente), anche su Android: pagina `tv/remote/` con codice e porta 8755, liste,
      gruppi, ordine, LCN. Provata in Chromium con 60.000 canali su entrambi; mai su una TV o un telefono veri
- [x] **Manager** (richiesta utente): l'app per computer e telefono trova da sola le TV in rete e ne gestisce le liste
      (`device_manager.dart`, «TV e altri dispositivi…»; mai provato con una TV vera)
- [x] **Sincronia** (richiesta utente) tra app e TV, nei due sensi: liste, gruppi, ordine, LCN; attivabile per ogni TV, al
      primo collegamento si uniscono le liste, le cancellazioni si chiedono. Regole in `library_core/list_sync.dart`, `/api/pull`,
      `/api/put`, `/api/order`. Provata tra due app e col servizio webOS vero (Free-TV); mai con una TV vera. Mancano i preferiti
- [x] Segni nei nomi, come Ⓖ (richiesta utente): `library_core/marks.dart` e `service/marks.js`; via dal nome e dai confronti,
      etichetta «bloccato per Paese», prima le varianti libere
- [x] Guida TV a griglia (`tv/ui/guide.js`), anche senza tasti colorati; 0 = canale di prima. Mai provata sulla TV vera
- [~] «Gestisci» sulla TV LG col solo telecomando (richiesta utente): tutto ciò che fa `tv/remote/`, con le stesse operazioni
      (`/manage/…` in `service/server.js`, pagine in `app/manage.js`). Fuori: file VPN da chiavetta (LG non la fa leggere alle
      app) e accendere la sincronia, che sta nell'app collegata. Con il server la gestione resta sulla sua pagina. Da provare sulla TV
- [~] Tutte le impostazioni delle playlist ovunque (richiesta utente): intervallo, User-Agent, accesso, gruppi nuovi, guide, regole,
      numero e interruttore di ogni canale, su TV LG, Android TV, smartphone, computer e pagina (`settings`, `number`, `rules`,
      `guides` nel protocollo). Provate in Chromium e coi test, mai su TV o telefoni veri. Questi campi non entrano nella sincronia
- [~] Loghi sulla TV LG (28/12: imgur rifiuta il browser della TV, 429): li scarica il servizio interno (`service/logos.js`), con
      copia su disco e iniziali di riserva: visti sulla TV vera. Fondo chiaro sotto a quelli scuri (0.6.2, da provare lì). Con il server la pagina li chiede ancora ai siti: manca lì
- [x] Simboli dell'interfaccia disegnati (`ICONS` in `tv/ui/tv.js`): i caratteri della TV non li hanno tutti (☰)
- [~] Pagina di gestione in una richiesta sola: sul Wi-Fi della TV ogni tanto un collegamento resta muto, anche
      quelli che non sono di Palinsestra
- [x] Canali doppi una volta sola, con le varianti, anche sulla TV LG e nella pagina di gestione (richiesta utente): stessi
      criteri nell'app (`normalize.dart`, `builder.dart`) e sulla TV (`service/variants.js`), casi comuni in
      `library_core/test/names.json`. Corretto anche nell'app: i nomi non latini diventavano un canale solo, e così i canali
      diversi con lo stesso `tvg-id`. Provato con la playlist Free-TV (2168 voci)
- [x] **Server come gestore** (richiesta utente): dispositivi associati, modifiche consegnate quando una TV si riaccende
      (`server/lib/src/devices.dart`, `lists.dart`; parti comuni in `backend_core`). Provato in Docker (rete normale) col
      servizio webOS vero; mai con una TV, un Android o un LXC veri. Mancano i preferiti
- [x] **Tutte le funzioni** per chi si appoggia al server, webOS e Android TV comprese (richiesta utente): registrazioni e
      regole, preferiti, promemoria, film e serie con ripresa, replay, versioni dei canali (`films.dart`, `viewing.dart`,
      `tv/ui/extra.js`, `server_recordings.dart`). Provate nel browser e nei test, mai su una TV né con un Xtream vero
- [ ] Prova su una TV vera (65UT80006LA, nata con webOS 24): MPEG-TS col lettore della TV, numeri, CH+/CH−, avvio da `file://`
- [ ] Senza server: preferiti, replay, film e serie. Scelta di audio e sottotitoli; pausa delle registrazioni e regole a mano dalla TV
- [ ] DRM: la TV ha Widevine e PlayReady, ma il server non inoltra i canali protetti

## Android TV e Google TV
- [x] Requisiti del launcher TV: categoria `LEANBACK_LAUNCHER`, banner 320×180, `leanback` e `touchscreen`
      dichiarati come non obbligatori (stessa APK per telefoni, tablet e TV)
      Nel manifest; da provare su una TV
- [~] Interfaccia "10-foot": elenco sopra il video, menù rapido e guida a griglia per la TV (`tv_*.dart`), stessa grandezza
      su ogni box. Manca la prova su un dispositivo; Impostazioni, gestore ed editor usano le pagine del desktop
- [ ] **Cambio automatico della frequenza dello schermo** (50/60 Hz) in base al flusso: in Italia le TV sono a 50 fps,
      senza adattamento le immagini scattano
- [ ] Passthrough audio (AC3/E-AC3/DTS) verso soundbar/AV-receiver e gestione HDR
- [ ] Ricerca vocale e Assistente Google: intent di ricerca e deep link ai canali
- [ ] Integrazione con il sistema (da valutare): canali nell'app TV di sistema tramite TV Input Framework (TIF),
      "Guarda ancora" / Continua a guardare nella home di Google TV
- [ ] Picture-in-picture nativo di Android TV
- [ ] Requisiti per Google Play (se pubblicata): target SDK aggiornato, 64 bit, checklist qualità app TV
- [ ] Test su emulatore Android TV e Google TV e su un dispositivo reale (es. Chromecast con Google TV)

## Apple TV (tvOS) – ⏸️ RIMANDATA (si rivaluta dopo l'MVP desktop + Android TV)
- [ ] Flutter **non supporta ufficialmente tvOS**: valutare l'embedder comunitario `flutter-tvos` (fluttertv.dev),
      verificandone maturità, versione di Flutter supportata e plugin disponibili
- [ ] Player: libmpv su tvOS tramite MPVKit (build LGPL disponibile, tvOS 17+); verificare stabilità
- [ ] Interfaccia per il telecomando Siri Remote (touch/clickpad, gesti, tasto Menu/Indietro), Top Shelf
- [ ] Distribuzione: l'App Store (e TestFlight) è in conflitto con la GPL → installazione personale tramite Xcode
      (account gratuito: profilo di 7 giorni; account sviluppatore a pagamento: 1 anno)
- [ ] Alternativa se Flutter su tvOS è troppo fragile: app nativa SwiftUI minimale che riusa la logica condivisa
- [ ] Decisione "fare / rimandare" dopo l'MVP Android TV

## Fire TV Stick e box TV
- [ ] **Fire OS (Android)**: Fire TV Stick 4K Plus / 4K Max e precedenti. Stessa build Android TV, con:
      navigazione solo D-pad (fatta: menù rapido con ☰ o OK tenuto premuto),
      niente servizi Google (no Play Services/Firebase), poca RAM (1–2 GB) e storage ridotto
- [ ] Prestazioni su hardware modesto: liste virtualizzate, EPG su SQLite, decodifica MediaCodec, cache contenuta
- [ ] Distribuzione: APK diretto (installazione da sorgenti sconosciute) e valutare Amazon Appstore (verificare compatibilità con GPL)
- [ ] **Vega OS** (Linux, non Android): Fire TV Stick HD e 4K Select dal 2025–2026. Gli APK **non** funzionano,
      il sideload è di fatto chiuso: serve un'app nativa Vega a parte (SDK da studiare). Valutare se e quando
- [ ] Altri box (vedi anche "Android TV e Google TV"): Nvidia Shield, Chromecast con Google TV, Mi Box, TV con Google TV integrato
- [ ] Test su emulatore Android TV e su almeno un dispositivo Fire OS reale

## 🖥️ Palinsestra Server (homelab) ✨
Componente **facoltativo**, con le sue pagine web per guardare e per gestirlo: le app funzionano anche da sole, ma con il server
condividono tutto. Pensato per girare 24/7 su Proxmox (LXC/VM) o su un NAS con Docker.

**Installazione e gestione**
- [~] Immagine Docker e container LXC su Proxmox (script e guide): fatti. Mancano ARM64 e un pacchetto per NAS
- [x] Percorsi dei dati configurabili (`PALINSESTRA_DATA_DIR`/`_DB_DIR`/`_CACHE_DIR`) per volumi e bind mount,
      journal SQLite sicuro su NFS/SMB e backup a caldo (`storage_core`, vedi `docs/DATI_E_BACKUP.md`)
- [x] Immagine: `PALINSESTRA_DATA_DIR=/data`, utente non root con PUID/PGID, esempio `docker-compose.yml` con bind mount
- [x] Backup a caldo a richiesta (pagina e API) e pianificato, con rotazione delle copie
- [x] Interfaccia web di amministrazione (responsive), a sezioni; [ ] manca l'editor
- [ ] Aggiornamenti semplici, backup/ripristino della configurazione, log consultabili
- [x] Linguaggio: Dart, per **riusare** i pacchetti (`backend_core`: stesso codice di client e server)

**Libreria centralizzata**
- [x] Sorgenti (file e link), credenziali (custodite **solo** sul server), EPG scaricata e indicizzata una volta sola
- [~] Albero canali, varianti, ordini e abbinamenti EPG calcolati sul server (fatto); manca la cache dei loghi
- [x] Sidecar WorldLiveTV sul server (container a parte): i link `plugin://` funzionano anche su TV e telefoni senza Python

**Uscite verso qualsiasi client**
- [x] Playlist M3U "pulita" e XMLTV unificata generate dal server (anche per Kodi, VLC e altri player)
- [x] **Proxy/relay degli stream**: una sola connessione verso la sorgente condivisa tra più client
      (MPEG-TS e HLS), failover sicuro lato server, senza ricodifica
- [x] Link di ogni canale nella pagina di amministrazione (richiesta utente): del server e originale, credenziali coperte,
      copia; `GET /tv/link` per TV e app, link originale solo con il permesso dell'utente (`providerLinks`)
- [x] Replay (catch-up) tramite il server; film e serie Xtream con la stessa API (`/player_api.php`)
- [ ] Proxy: DASH, udp/rtp/rtsp, limite di connessioni per sorgente
- [x] App: «Collega un server Palinsestra» (indirizzo e token); nell'app resta solo il token dei player
- [x] Le guide dichiarate dalle playlist (`url-tvg`) si riaggiornano da sole ogni 3-12 ore (prima una volta sola)
- [x] Il server fa anche da client (richiesta utente): `/` per guardare da ogni browser, `/admin` a sezioni con ricerca
- [x] Conversione con ffmpeg per i browser, solo se serve (audio AAC, video H.264 dal processore, al massimo 2 video insieme)
- [ ] Prova dell'utente: aggiornare l'LXC, guardare da PC, telefono e tablet (Safari e iPhone mai provati)
- [ ] Conversione con accelerazione hardware (es. VA-API sulla iGPU del mini PC) e qualità ridotta per connessioni remote
- [ ] Emulazione di sintonizzatore HDHomeRun per usare i canali in Plex/Jellyfin/Emby (da valutare)

**Registrazioni 24/7**
- [~] Registrazioni eseguite dal server direttamente sul NAS, anche con tutti i client spenti. Fatto: subito o a
      orario, ripresa dopo cadute e riavvii, controllo dello spazio prima e durante, pagina web e API. Anche dalla guida dell'app, con margini prima e
      dopo. Con regole per le serie. Mancano: HLS con audio separato, salute del flusso registrato
- [~] Il pannello registrazioni dei client (▶ ⏸ ⏹, regole) si collega al server (fatto); manca la salute del flusso
- [~] Libreria delle registrazioni riproducibile da ogni dispositivo (fatto: gruppo «Registrazioni»), con ripresa dal punto di interruzione

**Sincronizzazione tra dispositivi**
- [~] Condivisi: preferiti, promemoria, film visti e punto di ripresa (fatto). Mancano ordini, cronologia e impostazioni
- [~] Utenti con indirizzi propri, gruppi nascosti e registrazioni sì/no (fatto, `server/lib/src/users.dart`);
      mancano controllo parentale applicato dal server e preferenze dell'app sincronizzate
- [ ] Funzionamento offline del client con riallineamento quando il server torna disponibile

**Rete e sicurezza**
- [ ] Rilevamento automatico in LAN (mDNS/Zeroconf) e abbinamento con codice o QR
- [~] Autenticazione con token (amministrazione e player) e accesso solo LAN di default (fatti); HTTPS diretto
- [ ] Accesso da fuori casa consigliato tramite VPN (WireGuard/Tailscale), **non** esponendo il server su Internet
- [ ] Limiti per client (banda, stream simultanei), registro degli accessi

**Monitoraggio**
- [ ] Cruscotto: stream attivi, client collegati, registrazioni, uso CPU/GPU/disco/banda, salute delle sorgenti
- [ ] Notifiche (sorgente morta, disco quasi pieno, registrazione fallita)
- [ ] Metriche esportabili (es. Prometheus) per chi ha già un sistema di monitoraggio

**Ispirazione (solo idee)**: TVHeadend, Threadfin/xTeVe, Dispatcharr, Jellyfin Live TV.

## Sidecar WorldLiveTV
- [x] Studiare `plugin.video.wltvhelper` (GPL-3.0-or-later): ogni `broadcaster/<nome>.py` espone
      `play(canale)` → `BroadcasterResult` (URL, header, DRM); link `?play/<broadcaster>/<canale>`
- [x] Servizio Python locale (`sidecar/wltv_resolver`): `plugin://…` → URL reale (HTTP su 127.0.0.1 con token)
- [x] Aggiornamento automatico dell'addon e dell'hotfix dal repo upstream (MD5, ultima copia valida)
- [x] Gestione errori/timeout: worker in un processo figlio, codici di errore stabili, cache 10 minuti
- [x] Client Dart in `library_core` (`wltv.dart`: `WltvClient`, `WltvSidecar`) e avvio del sidecar
      dall'app solo al primo canale `plugin://`, con failover alle varianti se la risoluzione fallisce,
      DRM segnalato senza nuovi tentativi, risposte arrivate dopo un cambio di canale scartate
- [~] Impostazioni: percorso di Python e del sidecar dall'interfaccia (ora variabili
      `PALINSESTRA_WLTV_PYTHON` / `PALINSESTRA_WLTV_SIDECAR_DIR` o ricerca accanto all'eseguibile)
      Fatto il controllo dalle Impostazioni; il percorso si trova da solo o con le variabili
- [~] Distribuzione: sidecar copiato nei pacchetti desktop, Python incluso per Windows/macOS
      (embeddable), sidecar nell'immagine del server
      Fatto negli script d'installazione (Python con `requests` su Windows); non nell'immagine del server
- [x] Android: dentro l'app (Chaquopy, Python 3.11), compilato; [ ] mai avviato su un dispositivo vero
- [ ] TV LG: dentro l'app solo se un Python relocabile gira sulla TV (prova da fare); intanto dal server
- [x] Prova reale del 29/12/2026 da una rete di casa in Italia: elenco vero e 13 canali su 17 che rispondono; [ ] video a schermo
- [x] 30/12: guide e tutti i README riallineati (WorldLiveTV su Android e dal server, pagina dei comandi, stato delle prove)

## Limiti noti
- libmpv non gestisce i DRM: i canali protetti usano l'altro motore, vedi "Contenuti DRM".
