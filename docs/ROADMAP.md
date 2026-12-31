# Roadmap

Vision by phases. The detailed working list is in [`TODO.md`](../TODO.md).

## Phase 0 – Foundations
- [x] Repository and structure
- [x] Choice of licence (GPL-3.0-or-later)
- [x] `m3u_core`: lossless parser and round-trip tests
- [x] `epg_core`: streaming XMLTV reader (xml / xml.gz) and SQLite
- [x] `library_core`: channel library model (tree, variants, order, safe failover)

## Phase 1 – Desktop MVP
- [x] Flutter app with media_kit player
- [x] Playlist manager (URL / file, updates)
- [x] Grid EPG guide
- [x] Logo cache on disk

## Phase 2 – Editor
- [x] Semantic view and raw view
- [x] Undo/redo and version history
- [x] Fuzzy EPG matching
- [x] Validator (duplicates, ids without a guide, invalid addresses)
- [x] Export: standard M3U, M3U for Kodi, JSON, CSV

## Phase 3 – WorldLiveTV
- [x] `wltv_resolver` sidecar
- [x] Automatic update of the resolvers

## Phase 4 – Mobile and TV
- [ ] Android / Android TV (remote-control interface): project written, to be compiled and tested
- [ ] iOS: project written, to be compiled and tested
