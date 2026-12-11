# Architettura

## Panoramica

```
┌──────────────────────── app (Flutter) ────────────────────────┐
│  UI (TV / desktop / mobile)  ·  Player (media_kit → libmpv)    │
│  Playlist manager · Editor · Guida EPG · Cache loghi           │
└───────┬───────────────────────┬───────────────────────┬───────┘
        │                       │                       │
   m3u_core                 epg_core           wltv_resolver (sidecar)
 parser lossless        XMLTV streaming        plugin:// → URL reale
                        + SQLite               (processo separato, GPL)
```

## Principi

1. **Round-trip senza perdite.** Il modello M3U conserva *tutto* quello che non
   conosce: tag `#EXT…` sconosciuti, attributi nuovi, ordine e commenti.
   Se apri e salvi senza modifiche, il file resta identico byte per byte.
2. **Tolleranza.** BOM, CRLF/LF, virgolette mancanti, `#EXTGRP`, `#KODIPROP`,
   `#EXTVLCOPT`, header nell'URL (`url|User-Agent=…`).
3. **Due livelli.** Una vista semantica (canale, gruppo, logo, tvg-id) sopra
   una vista grezza sempre modificabile.
4. **Streaming ovunque.** EPG anche da centinaia di MB senza caricarli in RAM.
5. **Licenza unica.** Tutto il progetto è `GPL-3.0-or-later`, compatibile con
   libmpv (GPL/LGPL) e con `plugin.video.wltvhelper` (GPL-3.0-or-later). Il sidecar
   resta comunque un processo separato, per motivi tecnici (aggiornabile in modo
   indipendente, e un crash non blocca il player).
6. **Intestazione SPDX** in ogni file sorgente:
   `SPDX-License-Identifier: GPL-3.0-or-later`

## Limiti noti

- libmpv non supporta DRM Widevine: i canali protetti non si riproducono.
