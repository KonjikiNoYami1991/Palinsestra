<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# wltv_resolver – sidecar WorldLiveTV

Le playlist WorldLiveTV non contengono URL diretti ma link Kodi come
`plugin://plugin.video.wltvhelper/?play/rai/Rai 1`. Questo sidecar li trasforma in
URL riproducibili da libmpv (o da qualsiasi player), senza Kodi.

## Come funziona
1. **Addon dall'upstream.** Scarica l'addon ufficiale `plugin.video.wltvhelper`
   (GPL-3.0-or-later, WLTV Group) e il suo hotfix dal repository Kodi di WorldLiveTV
   (`addons.xml`, zip, `hotfix.json`), controlla l'MD5 e lo installa in
   `<cache>/wltv/runtime/<versione>+<hotfix>/`. Il codice dell'addon **non** è nel nostro
   repository: così gli hotfix arrivano senza una nuova versione di Palinsestra.
   Se un aggiornamento fallisce resta in uso l'ultima copia valida (e la precedente
   viene tenuta per un eventuale ritorno indietro).
2. **Imitazione di Kodi** (`wltv_resolver/kodi_shim/`, codice nostro): `xbmc`,
   `xbmcaddon`, `xbmcgui`, `xbmcplugin`, `xbmcvfs`, `routing`, `inputstreamhelper`.
   Le finestre non sono interattive (`select` sceglie la prima voce); le API sconosciute
   diventano oggetti neutri, così una novità di Kodi non rompe l'importazione.
3. **Worker isolato.** Ogni risoluzione esegue `broadcaster.<nome>.play(canale)` in un
   processo figlio (`python -I`) con timeout: un broadcaster bloccato o in crash non tocca
   né il sidecar né il player. Due richieste uguali in contemporanea usano un solo worker;
   il risultato resta in cache (10 minuti di default).
4. **API HTTP** solo su `127.0.0.1` (di default), con token.

## Uso
```sh
pip install requests            # serve ai broadcaster dell'addon
python -m wltv_resolver update  # scarica l'addon (lo fa anche `serve` all'avvio)
python -m wltv_resolver resolve 'plugin://plugin.video.wltvhelper/?play/rai/Rai 1'
python -m wltv_resolver serve   # stampa {"event":"ready","port":...,"token":...}
```

| Endpoint | Cosa fa |
|---|---|
| `GET /health` | stato e versione dell'addon (senza token) |
| `GET /v1/resolve?url=<link>[&proxy=host:porta]` | JSON (con `proxy` vale solo per quella richiesta, vuoto = nessuno): `url`, `headers`, `manifest` (`hls`/`dash`/null), `verify_tls`, `drm`, `kodi_url`, `alternatives`, `subtitles`, `title` |
| `GET /v1/play?url=<link>` | redirect 302 allo stream; 409 se servono header o DRM |
| `GET /v1/lists` | liste e gruppi che WorldLiveTV offre oggi (li chiede l'addon al suo servizio) |
| `GET /v1/lists/url?pick=<lista>:<gruppi>` | indirizzo della lista composta dall'addon; `pick` si ripete, senza gruppi vale tutta la lista |
| `POST /v1/update[?force=1]` | aggiorna subito l'addon |

Token: header `Authorization: Bearer <token>` o parametro `token`. Errori:
`{"error": codice, "message": ..., "details": [...]}` con codici stabili
(`invalid_url` 400, `not_allowed` 403, `not_found` 404, `timeout` 504,
`broadcaster_error`/`crash` 502, `not_installed`/`busy` 503).

## Variabili d'ambiente
| Variabile | Default |
|---|---|
| `PALINSESTRA_DATA_DIR`, `PALINSESTRA_CACHE_DIR` | come `storage_core` |
| `PALINSESTRA_WLTV_REPO` | `https://worldlivetv.github.io/repo` (anche `file://`) |
| `PALINSESTRA_WLTV_TOKEN` | generato a ogni avvio |
| `PALINSESTRA_WLTV_HOST` / `_PORT` | `127.0.0.1` / porta libera |
| `PALINSESTRA_WLTV_TIMEOUT` | 25 secondi |
| `PALINSESTRA_WLTV_CACHE_TTL` | 600 secondi |
| `PALINSESTRA_WLTV_DENY` | broadcaster esclusi, separati da virgola |
| `PALINSESTRA_WLTV_DEBUG` | `1` per i log dell'addon su stderr |

## Uso dall'app
L'app avvia il sidecar da sola al primo canale `plugin://` (`WltvSidecar` in
`packages/library_core/lib/src/wltv.dart`), con un token nuovo a ogni avvio, e lo chiude
all'uscita. Se cade, la richiesta successiva lo riavvia. Cerca:
- Python: `PALINSESTRA_WLTV_PYTHON` (es. `py -3`), altrimenti `python3`/`python` (`py -3` su Windows);
- il sidecar: `PALINSESTRA_WLTV_SIDECAR_DIR`, altrimenti una cartella `sidecar/wltv_resolver`
  accanto all'eseguibile o in una cartella superiore (va bene per le build di sviluppo).

## Legalità e DRM
Palinsestra serve solo per sorgenti legali: chi usa il sidecar resta responsabile delle
liste che carica. Con `PALINSESTRA_WLTV_DENY` si escludono i broadcaster che non si vogliono
usare. I dati DRM dichiarati dal broadcaster vengono **solo riportati** nel campo `drm`:
il sidecar non aggira nessuna protezione, e libmpv non riproduce Widevine.

## Verifica
`tools/check.sh sidecar` (ruff + 28 test senza rete, con un addon finto scritto nei test).
