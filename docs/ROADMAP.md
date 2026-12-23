# Roadmap

Visione per fasi. L'elenco operativo dettagliato è in [`TODO.md`](../TODO.md).

## Fase 0 – Fondamenta
- [x] Repository e struttura
- [x] Scelta della licenza (GPL-3.0-or-later)
- [x] `m3u_core`: parser lossless e test di round-trip
- [x] `epg_core`: lettore streaming XMLTV (xml / xml.gz) e SQLite
- [x] `library_core`: modello della libreria canali (albero, varianti, ordine, failover sicuro)

## Fase 1 – MVP desktop
- [x] App Flutter con player media_kit
- [x] Playlist manager (URL / file, aggiornamento)
- [x] Guida EPG a griglia
- [x] Cache dei loghi su disco

## Fase 2 – Editor
- [x] Vista semantica e vista grezza
- [x] Undo/redo e cronologia delle versioni
- [x] Associazione EPG fuzzy
- [x] Validatore (duplicati, id senza guida, indirizzi non validi)
- [x] Export: M3U standard, M3U per Kodi, JSON, CSV

## Fase 3 – WorldLiveTV
- [x] Sidecar `wltv_resolver`
- [x] Aggiornamento automatico dei resolver

## Fase 4 – Mobile e TV
- [ ] Android / Android TV (interfaccia per telecomando): progetto scritto, da compilare e provare
- [ ] iOS: progetto scritto, da compilare e provare
