# TODO

Elenco operativo e dettagliato. La visione per fasi è in [`docs/ROADMAP.md`](docs/ROADMAP.md).
Legenda: `[ ]` da fare · `[~]` in corso · `[x]` fatto.

## Infrastruttura
- [x] Repo, README, licenza GPL-3.0-or-later
- [x] `tools/bootstrap.sh` (Dart SDK + dipendenze) e `tools/check.sh` (format + analyze + test a output minimo)
- [ ] CI GitHub Actions: `tools/check.sh` su push/PR (solo pacchetti modificati)
- [ ] Aggiungere Flutter SDK a `bootstrap.sh` quando nasce `app/`

## m3u_core (parser M3U)
- [x] Round-trip byte per byte (BOM, CRLF/LF/CR, Latin-1, nessun a capo finale) + fuzz test
- [x] Attributi tolleranti (virgolette doppie/singole/assenti/non chiuse, attaccati, virgole)
- [x] `#EXTGRP`, `#KODIPROP`, `#EXTVLCOPT`, header `url|Header=...`, `plugin://`
- [x] Modifiche chirurgiche: attributi, titolo, gruppo, URL, KODIPROP/EXTVLCOPT, intestazione
- [x] Aggiunta, rimozione, spostamento canali; righe orfane
- [ ] Decodifica UTF-16 (BOM `FF FE` / `FE FF`): oggi ricade su Latin-1 (lossless ma illeggibile)
- [ ] Modifica della durata `#EXTINF`
- [ ] Parsing in streaming/isolate per playlist molto grandi (>100k canali) + benchmark
- [ ] Unione di playlist (merge) con deduplica per `tvg-id`/URL
- [ ] Export: M3U standard, M3U per Kodi (IPTV Simple), JSON, CSV
- [ ] Fixture reali anonimizzate in `test/fixtures/` (protette da `.gitattributes -text`)

## epg_core (guida XMLTV)
- [ ] Lettore SAX in streaming per `.xml` e `.xml.gz` (decompressione al volo)
- [ ] Rilevamento gzip dai magic byte (non dall'estensione)
- [ ] Salvataggio in SQLite con indici (canale, ora inizio/fine)
- [ ] Aggiornamento incrementale con ETag / If-Modified-Since
- [ ] Gestione `tvg-shift` e fusi orari
- [ ] Più sorgenti EPG con priorità
- [ ] Test con file da centinaia di MB (memoria costante)

## Editor
- [ ] Vista semantica (tabella canali) + vista grezza (testo) sincronizzate
- [ ] Undo/redo illimitato e cronologia delle versioni
- [ ] Associazione EPG fuzzy (`Rai 1 HD` ≈ `rai1.it`), conferma in massa, memoria delle scelte
- [ ] Validatore: link morti, duplicati, `tvg-id` senza EPG, loghi rotti, righe orfane
- [ ] Modifica in massa (gruppo, prefissi, header HTTP)
- [ ] Ricerca e filtri

## Sorgenti playlist
- [ ] Ingresso da **file locali e/o link remoti**, mescolabili liberamente nella stessa libreria
- [ ] Ogni sorgente ha: tipo (file/URL), nome, abilitata sì/no, priorità, intervallo di aggiornamento
- [ ] File: rilettura quando cambiano su disco; URL: download con cache, ETag e fallback all'ultima copia valida
- [ ] Vista unificata di tutte le sorgenti, con l'origine di ogni canale sempre tracciata

## Lista canali "furba" (albero)
- [ ] Niente doppioni in fila: le varianti dello stesso canale (stesso `tvg-id`, o nome normalizzato
      come `Rai 1` / `Rai 1 HD` / `RAI 1 FHD`) diventano **un solo nodo** con le varianti come figli
- [ ] Albero solo se necessario: un nodo con un solo figlio resta piatto
- [ ] Gruppi gerarchici da separatori nei nomi dei gruppi (`Italia | Sport`, `Italia/Sport`) → `Italia › Sport`
- [ ] Gruppi con lo stesso nome provenienti da sorgenti diverse vengono uniti
- [ ] Variante preferita per canale (qualità, sorgente, priorità) + failover automatico alla successiva se lo stream cade
- [ ] Regole di raggruppamento modificabili e un "separa" manuale per i falsi positivi

## Ordinamento (rispetta la playlist!)
- [ ] Default: **ordine originale della playlist**, sia per i gruppi sia per i canali (ordine di prima apparizione).
      Mai riordinare in automatico, al contrario di molti player
- [ ] Gruppi uniti da sorgenti diverse: posizione = priorità della sorgente, poi prima apparizione
- [ ] Varianti di un canale: nell'ordine in cui compaiono, salvo una variante preferita scelta dall'utente
- [ ] Ordinamenti alternativi **solo su richiesta**: alfabetico, per numero canale (`tvg-chno`), personalizzato
- [ ] Ordine personalizzato con trascinamento, salvato e stabile anche dopo l'aggiornamento della playlist
      (i canali nuovi si inseriscono vicino ai loro "vicini" originali, non in fondo a caso)
- [ ] Ordinamento stabile: a parità di criterio si conserva l'ordine della playlist

## Loghi
- [ ] Priorità: `tvg-logo` → `<icon>` EPG → repository loghi
- [ ] Cache su disco con scadenza
- [ ] Placeholder generato (iniziali + colore)

## App (Flutter)
- [ ] `flutter create` in `app/` (desktop prima: Linux/Windows/macOS)
- [ ] Player media_kit (libmpv): verificare build LGPL/GPL dei binari inclusi
- [ ] Decodifica hardware (NVDEC, VideoToolbox, VA-API)
- [ ] Playlist manager (vedi "Sorgenti playlist") e preferiti
- [ ] Guida EPG a griglia
- [ ] Temi chiaro/scuro, interfaccia per telecomando (Android TV)
- [ ] Android / Android TV, poi iOS (nota: GPL e App Store sono in conflitto)

## Sidecar WorldLiveTV
- [ ] Studiare `plugin.video.wltvhelper` (GPL-3.0-or-later): API dei "broadcaster"
- [ ] Servizio Python locale: `plugin://…` → URL reale (HTTP su localhost)
- [ ] Aggiornamento automatico dei resolver dal repo upstream
- [ ] Gestione errori/timeout: un crash del sidecar non blocca il player

## Limiti noti
- libmpv non gestisce DRM Widevine: canali protetti non riproducibili.
