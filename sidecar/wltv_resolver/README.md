<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# wltv_resolver – WorldLiveTV sidecar

WorldLiveTV playlists contain no direct URLs but Kodi links such as `plugin://plugin.video.wltvhelper/?play/rai/Rai 1`. This sidecar turns them into URLs that libmpv (or any player) can play, without Kodi.

## How it works
1. **Add-on from upstream.** It downloads the official add-on `plugin.video.wltvhelper` (GPL-3.0-or-later, WLTV Group) and its hotfix from WorldLiveTV's Kodi repository (`addons.xml`, zip, `hotfix.json`), checks the MD5 and installs it in `<cache>/wltv/runtime/<version>+<hotfix>/`. The add-on's code is **not** in our repository: that way hotfixes arrive without a new version of Palinsestra. If an
   update fails the last good copy stays in use (and the previous one is kept in case you go back).
2. **Imitation of Kodi** (`wltv_resolver/kodi_shim/`, our own code): `xbmc`, `xbmcaddon`, `xbmcgui`, `xbmcplugin`, `xbmcvfs`, `routing`, `inputstreamhelper`. Windows are not interactive (`select` picks the first entry); unknown APIs become neutral objects, so a Kodi novelty does not break the import.
3. **Isolated worker.** Every resolution runs `broadcaster.<name>.play(channel)` in a child process (`python -I`) with a timeout: a broadcaster that hangs or crashes touches neither the sidecar nor the player. Two identical requests at the same time use a single worker; the result stays in the cache (one minute by default, less if the address expires sooner).
4. **HTTP API** only on `127.0.0.1` (by default), with a token.

## Use
```sh
pip install requests            # needed by the add-on's broadcasters
python -m wltv_resolver update  # downloads the add-on (`serve` does it too when it starts)
python -m wltv_resolver resolve 'plugin://plugin.video.wltvhelper/?play/rai/Rai 1'
python -m wltv_resolver serve   # prints {"event":"ready","port":...,"token":...}
```

| Endpoint | What it does |
|---|---|
| `GET /health` | status and version of the add-on (without token) |
| `GET /v1/resolve?url=<link>[&proxy=host:port]` | JSON (`proxy` applies only to that request, empty = none): `url`, `headers`, `manifest` (`hls`/`dash`/null), `verify_tls`, `drm`, `kodi_url`, `alternatives`, `subtitles`, `title` |
| `GET /v1/play?url=<link>` | 302 redirect to the stream; 409 if headers or DRM are needed |
| `GET /v1/unprotected` | `broadcasters`: those that certainly do not use DRM (it reads the add-on's code, opens no channel) |
| `GET /v1/lists` | lists and groups WorldLiveTV offers today (the add-on asks its service for them) |
| `GET /v1/lists/url?pick=<list>:<groups>` | address of the list composed by the add-on; `pick` is repeated, without groups the whole list applies |
| `GET /v1/addon` | `installed`, `previous`, `skipped` (version set aside), `checked_at` and `error` of the last check, `updating`, `every_hours` |
| `POST /v1/update[?force=1]` | updates the add-on right away, to the version set aside too; answers like `/v1/addon`, plus `status` |
| `POST /v1/rollback` | goes back to the previous version and sets the present one aside: the automatic check skips it until a newer one comes out |

Token: `Authorization: Bearer <token>` header or `token` parameter. Errors: `{"error": code, "message": ..., "details": [...]}` with stable codes (`invalid_url` 400, `not_allowed` 403, `not_found` 404, `timeout` 504, `broadcaster_error`/`crash` 502, `not_installed`/`busy` 503).

## Environment variables
| Variable | Default |
|---|---|
| `PALINSESTRA_DATA_DIR`, `PALINSESTRA_CACHE_DIR` | as in `storage_core` |
| `PALINSESTRA_WLTV_REPO` | `https://worldlivetv.github.io/repo` (`file://` too) |
| `PALINSESTRA_WLTV_TOKEN` | generated at every start |
| `PALINSESTRA_WLTV_HOST` / `_PORT` | `127.0.0.1` / free port |
| `PALINSESTRA_WLTV_TIMEOUT` | 25 seconds |
| `PALINSESTRA_WLTV_CACHE_TTL` | 60 seconds |
| `PALINSESTRA_WLTV_DENY` | excluded broadcasters, separated by commas |
| `PALINSESTRA_WLTV_DEBUG` | `1` for the add-on's logs on stderr |

## Use from the app
The app starts the sidecar by itself at the first `plugin://` channel (`WltvSidecar` in `packages/library_core/lib/src/wltv.dart`), with a new token at every start, and closes it on exit. If it dies, the next request starts it again. It looks for:
- Python: `PALINSESTRA_WLTV_PYTHON` (e.g. `py -3`), otherwise `python3`/`python` (`py -3` on Windows);
- the sidecar: `PALINSESTRA_WLTV_SIDECAR_DIR`, otherwise a `sidecar/wltv_resolver` folder next to the executable or in a parent folder (good for development builds).

On the LG TV the app's service starts it (`tv/webos/service/wltv.js`), with the Python that `tv/webos/python.js` puts in the ipk. `serve --until-eof` makes it end when its input is closed, that is when whoever started it is gone.

On macOS `install/app.sh` prepares a Python with `requests` inside the app (`Contents/Resources/sidecar/python`).

### Inside the Android app
On Android there is no system Python: the app carries its own (Chaquopy, Python 3.11) and starts the sidecar with `wltv_resolver.android.start(data_dir, cache_dir, token)`, which answers on the port it returns. A child process cannot be started there, so the add-on runs **in the same process** (`Resolver(in_process=True)`, or `PALINSESTRA_WLTV_INPROCESS=1`): one request at a time, with the usual
timeout, and the environment restored after every call. Built, never started on a real device.

### Errors
Besides the network ones, `other_addon` (422): in Kodi the channel opens with another component (for example those of YouTube or Twitch) and the sidecar does not resolve it. The app opens YouTube and Twitch with their official player.

## Legality and DRM
Palinsestra is only for legal sources: whoever uses the sidecar remains responsible for the lists they load. With `PALINSESTRA_WLTV_DENY` you exclude the broadcasters you do not want to use. The DRM data declared by the broadcaster is **only reported** in the `drm` field: the sidecar gets around no protection, and libmpv does not play Widevine.

## Check
`tools/check.sh sidecar` (ruff + tests without a network, with a fake add-on written in the tests).
