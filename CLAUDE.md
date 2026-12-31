# Palinsestra – istruzioni per Claude

Lettore IPTV multi-OS (solo sorgenti legali): Flutter + libmpv, EPG XMLTV, editor M3U lossless,
compatibilità WorldLiveTV/Kodi via sidecar. Rispondi in **italiano**.

## Regole tassative
- **Mai** il nome o cognome reale dell'utente in codice, commit, file o metadati.
  Copyright: `Palinsestra contributors`. Autore dei commit: `Claude <noreply@anthropic.com>`.
- Ogni file sorgente inizia con `SPDX-License-Identifier: GPL-3.0-or-later` (licenza del progetto).
- Commenti e documentazione in italiano; identificatori in inglese.
- Programma originale: da altri lettori solo idee di UX, mai codice, grafica, nomi o layout copiati.

## Risparmio crediti (importante)
- Setup: `tools/bootstrap.sh` (idempotente, non riscarica nulla se già presente).
- Verifica: **solo** `tools/check.sh [pacchetto]`: format + analyze + test, output di una riga se va tutto bene.
  Non lanciare `dart test` verboso, né comandi separati per format/analyze.
- Leggi solo i file che servono (usa `grep`/`sed -n`); non rileggere `LICENSE` né file appena scritti.
- Non usare subagent, ricerche web estese o screenshot se non richiesti.
- Contesto e decisioni: `docs/MASTER.md` (comando `/avvio [argomento]`). Stato dei lavori: `TODO.md`
  (aggiornali quando completi qualcosa). Non duplicare informazioni qui.
- Se l'utente dice "segna" o "no codice": aggiorna solo TODO/documentazione, senza scrivere codice.

## Struttura
- `packages/m3u_core/`: parser M3U. Invarianti: `parse(bytes).toBytes() == bytes` (c'è un fuzz test);
  modifiche chirurgiche (cambia solo il token toccato); attributi/direttive sconosciuti mai persi.
- `packages/epg_core/`: XMLTV in streaming (xml/xml.gz) + SQLite.
- `packages/library_core/`: libreria canali (sorgenti, albero, varianti, ordine, failover sicuro) + archivio SQLite.
- `packages/backend_core/`: servizi e archivi in un isolate (`Backend`), senza Flutter: condiviso tra app e server.
  Anche gestione delle playlist da fuori, ricerca dei dispositivi e sincronia.
- `packages/storage_core/`: cartella dati (variabili `PALINSESTRA_*_DIR`), apertura SQLite, backup. Gli archivi
  si aprono **sempre** con `openDatabase`, mai con `sqlite3.open` diretto.
- `packages/stream_core/`: inoltro degli stream, registratore e regole, condivisi tra app e server.
- `app/`: Flutter (media_kit/libmpv): desktop, più i progetti `android/` e `ios/` (mai compilati in cloud).
- `server/`: server facoltativo (Dart, Docker/LXC) che riusa i pacchetti: API, playlist/guida unificate,
  inoltro degli stream. `web/` sono le pagine per guardare (`/`) e per gestire (`/admin`): dopo ogni modifica `dart tools/embed_tv.dart`.
  Dettagli in `server/README.md`; verifica con `tools/check.sh server`.
- `tv/`: TV LG, solo HTML/JS. `ui/` è l'interfaccia, anche del server; `remote/` la pagina per gestire le playlist da fuori,
  anche dell'app Android (dopo ogni modifica, anche in `data/lcn/`, `dart tools/embed_tv.dart`);
  `webos/` l'app con il suo servizio Node (sintassi da Node 12). Verifica con `tools/check.sh tv server`.
- `vpn/`: Go, componente della VPN (OpenVPN, WireGuard) di app, server e TV LG (processo separato, proxy locale); verifica con
  `tools/check.sh vpn`.
- `sidecar/wltv_resolver/`: Python, risolve `plugin://plugin.video.wltvhelper/...` (le playlist
  WorldLiveTV non hanno URL diretti). Processo separato.
- `site/index.html`: la pagina che compone i comandi del server (GitHub Pages, pubblicata solo a mano). Ogni opzione corrisponde a un
  parametro degli script in `install/`, con le stesse regole: cambiandone uno si cambia l'altra.
  `site/tv/` è la paginetta da aprire sulla TV per scaricare l'app. Verifica: `node tools/test_site.js`.
- `third_party/`: dipendenze native: SQLite e mimalloc incluse, libmpv e ANGLE scaricate dai siti di origine (mai nel repository); `tools/deps.sh`.
- Dettagli: `docs/ARCHITECTURE.md`.

## Git
- Branch `main`. Commit piccoli, messaggi in italiano.
- `.gitattributes`: i file `.m3u`/`.m3u8` sono `-text` (le fixture devono restare identiche byte per byte).
