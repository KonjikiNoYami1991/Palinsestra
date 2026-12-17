# Roadmap

Visione per fasi. L'elenco operativo dettagliato è in [`TODO.md`](../TODO.md).

## Fase 0 – Fondamenta
- [x] Repository e struttura
- [x] Scelta della licenza (GPL-3.0-or-later)
- [x] `m3u_core`: parser lossless e test di round-trip
- [x] `epg_core`: lettore streaming XMLTV (xml / xml.gz) e SQLite
- [x] `library_core`: modello della libreria canali (albero, varianti, ordine, failover sicuro)

## Fase 1 – MVP desktop
- [ ] App Flutter con player media_kit
- [ ] Playlist manager (URL / file, aggiornamento)
- [ ] Guida EPG a griglia
- [ ] Cache dei loghi

## Fase 2 – Editor
- [ ] Vista semantica e vista grezza
- [ ] Undo/redo e cronologia delle versioni
- [ ] Associazione EPG fuzzy
- [ ] Validatore (link morti, duplicati, loghi rotti)
- [ ] Export: M3U standard, M3U per Kodi, JSON, CSV

## Fase 3 – WorldLiveTV
- [ ] Sidecar `wltv_resolver`
- [ ] Aggiornamento automatico dei resolver

## Fase 4 – Mobile e TV
- [ ] Android / Android TV (interfaccia per telecomando)
- [ ] iOS
