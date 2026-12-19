# Architettura

## Panoramica

```
┌──────────────────────── app (Flutter) ────────────────────────┐
│  UI (TV / desktop / mobile)  ·  Player (media_kit → libmpv)    │
│  Playlist manager · Editor · Guida EPG · Cache loghi           │
└───────┬───────────────────────┬───────────────────────┬───────┘
        │                       │                       │
   m3u_core · library_core  epg_core           wltv_resolver (sidecar)
 parser lossless        XMLTV streaming        plugin:// → URL reale
                        + SQLite               (processo separato, GPL)
```

## Server (facoltativo)

`server/` (Dart, headless) riusa `m3u_core`, `library_core` ed `epg_core`: libreria centralizzata, proxy degli stream,
registrazioni 24/7, sincronizzazione tra dispositivi, sidecar WorldLiveTV. Gira su Proxmox (LXC/VM)
o NAS con Docker. I client funzionano anche senza server.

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

## Libreria canali

- Le sorgenti sono **file locali e/o URL**, mescolabili. Ogni canale ricorda la sua sorgente.
- La lista grafica è un **albero costruito al volo**, mai una copia dei file. Le varianti dello
  stesso canale si raggruppano in un nodo; i gruppi si annidano usando i separatori; un nodo con
  un solo figlio resta piatto.
- **Ordine:** di default quello della playlist (gruppi e canali per prima apparizione); ogni altro
  ordinamento è una scelta esplicita dell'utente, stabile e persistente.
- **Failover sicuro:** si passa solo tra varianti dello stesso canale (stesso `tvg-id` o
  raggruppamento confermato). Mai su un canale diverso, nemmeno se ha un nome simile.
- L'albero è una vista: le playlist originali non vengono toccate finché non le modifichi
  nell'editor. Importazione parziale, voci nascoste, unioni, ordini e preferiti sono **regole**
  salvate a parte, applicate sopra gli originali e reversibili (verificato da test byte per byte).
- **Playlist separate di default:** ogni sorgente ha i suoi gruppi e canali; con più sorgenti
  ognuna è una cartella di primo livello. Si uniscono solo le sorgenti che l'utente sceglie.

## Limiti noti

- libmpv non supporta DRM Widevine: i canali protetti non si riproducono.
