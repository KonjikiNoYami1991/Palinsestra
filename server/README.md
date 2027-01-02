<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# Palinsestra Server

🇬🇧 English · [🇮🇹 Italiano](README.it.md)

**Optional** component for the homelab: it keeps playlists and guide in a single place and gives them to all the devices in the house, to Kodi, VLC and other players too. The app also works without it; to connect it: **Add playlist › Palinsestra server**, with address and token. Only the players' token stays in the app, in the keychain (and in the
local copy of the playlist). Recording takes one more permission: the server gives it in exchange for the administration token, which the app uses once and does not keep.

## What it does
- **One playlist and one guide for everybody**: one channel per entry (the server handles the versions), original addresses and logins never visible to the players.
- **One connection per channel**: if three TVs watch the same channel, the source sees one. For HLS every segment is downloaded only once.
- **Safe failover**: if a version drops it moves to another of the **same** channel, without closing the player. Never to a channel that is only similar.
- **WorldLiveTV**: `plugin://` links work on every device, through the sidecar. Lists and groups are chosen from the web page (“Choose or change the WorldLiveTV lists”), without typing links; the choices are in `worldlive.json` in the data folder.
- **Recordings** (first version): right away or scheduled, with the same connection as whoever is watching. If the stream drops it picks up in the same file, even after the server restarts. Finished ones appear in every player in the “Recordings” group. Files are named `YYYY.mm.DD-HH.mm.SS.mmm-channel-programme` (local start time of the programme, margins
  excluded, milliseconds included), with the title taken from the guide. Margins adjustable from the web page: 2 minutes before and 10 after. Two programmes in a row on the same channel give two whole files with a single connection. Free space is checked before starting and continuously: below the threshold (5 GB) it does not start, and a recording in progress stops
  keeping the file. A scheduled recording waits for space to become available.
- **General settings** from the web page: recordings folder, space to leave free, margins, backup. They apply at once, without restarting. The environment variables remain the starting value; what is chosen in the page (saved in `<data>/settings.json`) has precedence. Recordings already made stay in their folder and keep appearing.
- **Users** (optional): each has their own addresses for playlist and guide, the groups to hide and the choice of whether to see the recordings. No passwords: the addresses are given by the administrator, and can be changed or removed one at a time. The common address stays and shows everything. A stream already open ends when the player is closed.
- **Parental control** (off to begin with): channels, groups and playlists that ask for a PIN everywhere. The server decides: streams, catch-up, films, recordings and links of blocked channels answer 423 to whoever has not unlocked, and their original address is never written anywhere. Their titles stay readable in the guide and in the search; to hide them too, hide the group from the user. Only a hash of the PIN is saved (PBKDF2); after five mistakes you have to wait.
  [How to use it](../docs/guide/en/using-the-server.md#-parental-control).
- **Films and series**: the catalogues of the server's Xtream Codes lists reach TVs and apps, which also find the point where you left off and “My list”. They also work in Xtream Codes players: the server's address, any user name and the players' token as the password. There you find only films and series: the channels stay in the playlist.
- **Catch-up**: the channels that declare it can be watched again through the server (`catchup="default"` in the playlist).
- **LG TV** (or a TV's browser): the `/tv` page shows channels and guide and is used with the remote. It is linked with a six-digit code, valid for 10 minutes. See [the guide](../docs/guide/en/lg-tv.md).
- **Linked devices**: LG TVs, Android, phones and computers where Palinsestra has playlists of its own receive from the server lists, groups, order and numbers, in both directions. They are found on the network by themselves and linked with the code they show. If one is off, the changes reach it when it opens Palinsestra again (the server tries at most every minute).
  Every device can be excluded, or keep its own groups and order. Deletions are always asked about.
- **Tailored import**, as in the app: when you add a playlist, and whenever you want later, you choose groups and single channels, with search, ranges and comparison with what you already have.
- **Groups, order and numbers (LCN)** of the server's playlists, from the “Groups and channel order” page: they also apply in the unified playlist, on the TV and in the app.
- **Watching in the browser**: `/` is a complete application (channels, guide, films, series, recordings, search) for computer, phone and tablet. You sign in with the token, with the six-digit code or with a user's personal address.
- **Administration** at `/admin`, in sections and with search: playlists, guides, recordings, users, streams in progress, backup. Automatic **backup** with rotation.

TVs, apps and players receive the bytes as they arrive, without re-encoding. For **browsers** the original stream is tried first; if they cannot read it the server prepares with **ffmpeg** only the track that is needed (`server/lib/src/convert.dart`): audio in AAC, video in H.264. ffmpeg reads from the server itself, so single connection, failover, VPN and refusal of DRM apply.
Without ffmpeg everything else works.

Step-by-step guides for those who use it: [installing the server](../docs/guide/en/install-server.md) and [using the server](../docs/guide/en/using-the-server.md). This is the technical reference.

## Docker (NAS, VM)
The [command page](https://konjikinoyami1991.github.io/Palinsestra/?lang=en) writes the command, or the `docker-compose.yml`, with the choices made; with `--wizard` the scripts ask one question at a time.

Optional script: `install/server-docker.sh`. By hand:
```sh
cd server
cp .env.example .env              # check PUID and PGID (command: id)
mkdir -p data secrets data-wltv   # created by you, not by root
docker compose up -d --build
cat data/server-token             # administration token
```
Then open `http://server-address:8750`, sign in with the token and add the playlists. The WorldLiveTV channels need the two lines at the bottom of `.env` and `docker compose --profile wltv up -d --build`.

To update: `git pull` and `docker compose up -d --build` again.

Tried on 64-bit PCs. The ARM64 image has never been built.

No Docker volume: the data is in `data/` and `secrets/`, next to the compose file. The image does not declare `VOLUME`, so with `docker run` a folder has to be linked (`-v /path/data:/data`), otherwise the data disappears with the container. If it finds the data of an earlier container in a volume, `install/server-docker.sh` copies it into `data/`, compares it and leaves the
volume where it is.

## LXC on Proxmox (without Docker)
`install/proxmox-lxc.sh`, from the host's shell, creates the container and installs everything: [guide](../docs/guide/en/proxmox.md). In an unprivileged Debian 13 container, as root, in the repository folder: `install/server-linux.sh` (optional, `--dry-run` shows the commands without running them). By hand:
```sh
apt install -y git curl unzip clang lld llvm
tools/bootstrap.sh
cd server && dart pub get && dart build cli -o /tmp/out
rm -rf /opt/palinsestra && mv /tmp/out/bundle /opt/palinsestra
(cd ../vpn && CGO_ENABLED=0 go build -trimpath -o /opt/palinsestra/bin/palinsestra-vpn .)   # with Go, for the VPNs
useradd --system --home /var/lib/palinsestra palinsestra
install -m 644 palinsestra.service /etc/systemd/system/
systemctl enable --now palinsestra
cat /var/lib/palinsestra/server-token
```
With the script, `--port`, `--recordings`, `--backups`, `--playlists` and `--worldlivetv` write the choices in `/etc/systemd/system/palinsestra.service.d/10-*.conf` (`systemctl edit` wins over them). The `palinsestra` user has uid and gid 8750, if free. The WorldLiveTV component is a separate service (`palinsestra-wltv.service`) with a temporary user that cannot see the server's data.

The data goes on a local disk of the container, not on NFS/SMB (see `docs/DATA_AND_BACKUP.md`).

## Environment variables
Recordings folder, free space and backup can also be changed from the web page, which has precedence.

| Variable | Default | |
|---|---|---|
| `PALINSESTRA_PORT` / `_HOST` | `8750` / `0.0.0.0` | where it listens |
| `PALINSESTRA_TOKEN` | generated in `<data>/server-token` | administration token, at least 16 characters |
| `PALINSESTRA_PUBLIC_URL` | address used by the client | to be written in the playlists, behind a reverse proxy |
| `PALINSESTRA_ALLOW_REMOTE` | no | `1` = also accepts non-private addresses |
| `PALINSESTRA_SECRETS_FILE` | none | JSON file of the logins; if it is writable the server updates it |
| `PALINSESTRA_PLAYLIST_DIR` | `<data>/playlists` | the only folder playlists can be added from as files |
| `PALINSESTRA_RECORDINGS_DIR` | `<data>/recordings` | recordings (a NAS is fine too) |
| `PALINSESTRA_RECORDINGS_MIN_FREE_GB` | `5` | space to leave always free |
| `PALINSESTRA_BACKUP_DIR` | `<data>/backups` | |
| `PALINSESTRA_BACKUP_HOURS` / `_KEEP` | `24` / `7` | how often (`0` = never) and how many copies to keep |
| `PALINSESTRA_WLTV_URL` / `_TOKEN` | none | WorldLiveTV sidecar already started |
| `PALINSESTRA_WLTV_GUIDE` | automatic | `no`: the WorldLiveTV lists do not bring their TV guide |
| `PALINSESTRA_LOGOS` | automatic | `no`: missing logos are not looked up in the iptv-org collection |
| `PALINSESTRA_DATA_DIR`, `_DB_DIR`, `_CACHE_DIR`, `_DB_JOURNAL` | | see `docs/DATA_AND_BACKUP.md` |

## Security
- One token per user, which only allows watching their groups, and one for **recording**, derived from it: it travels only in the header and is good for recordings and rules of the channels the user sees. It changes together with the user's addresses. Plus two common ones: the **administration** one (only in the `Authorization: Bearer` header) and the **players'** one, derived from the first,
  which ends up in the addresses and only allows watching. Changing the first changes both.
- Only private addresses are accepted (LAN, VPNs such as Tailscale). **Careful:** with Docker or a reverse proxy the server may see their address instead of the real one, and the filter is not enough: do not open the port on the router.
- Configurations, keys and passwords of the VPNs are in `vpn-keys.json` (permissions 600), next to `PALINSESTRA_SECRETS_FILE` or, without it, in the data. The API never returns them and the backup does not copy them.
- The keys of the linked devices are in `device-keys.json` (permissions 600), outside the backup: after a restore on another disk the devices are linked again. They also receive addresses and passwords of the playlists, **unencrypted**: only on the home network. Groups hidden from a user do not apply to a linked device.
- The server speaks HTTP: to use it from outside, a VPN (WireGuard, Tailscale) or a reverse proxy with HTTPS.

## API
All under `/v1`, with the administration token. Recordings and rules also accept the recording one; search and guide of a channel also the players' one. Errors: `{"error": code, "message": text}`.

| Request | |
|---|---|
| `GET status` | status, addresses for the players, streams in progress |
| `GET channels[?guide=0]` | channels with group, logo, now and next (`guide=0`: without these two, much quicker) |
| `GET channels/<id>/guide?from=&to=` | programmes (ISO 8601 dates; default: the next 24 hours) |
| `GET sources` · `POST sources` | list · add (`location`, or `server`, `username`, `password` for Xtream Codes; optionally `name`, `id`, `refreshHours`, `userAgent`; with `choose: true` it stays waiting, `pending`, until what to import is chosen) |
| `PATCH sources/<id>` · `DELETE sources/<id>` | edit (also `enabled`, `priority`) · delete |
| `POST refresh[?source=<id>]` | update right away |
| `GET duplicates` · `POST duplicates` | duplicates (`sets`) and hidden entries · `certain: true` or `hide` (ids) to hide, `show` (entries) to show again, `separate` / `together` (ids) |
| `GET derived` · `POST derived` | derived playlists, by id · create (`name`, `parents`: `id` and `newChannels` = `include`, `ignore` or `review`; optionally `follow`, `parentsOff`) |
| `PATCH derived/<id>` | `parents`, `follow` (for the rest `sources/<id>` applies) |
| `POST derived/<id>/pending` · `POST derived/<id>/conflict` | `approve` and `entries` (`index`, `title`) · takes the parent's value (`index`, `title`) |
| `GET worldlive` · `POST worldlive` | lists and groups WorldLiveTV offers and those chosen · adds the composed playlist (`picks`: `[{list, groups}]`; with `id` it changes the choices of a playlist already added). The sidecar is needed |
| `GET guides` · `POST guides` · `DELETE guides/<name>` | EPG guides (`name`, `location`, `refreshHours`) |
| `GET recordings` · `POST recordings` | list · record (`channel`, `stop`, and optionally `start`, `title`); 422 `not_recordable` with the reason if the channel is protected (DRM) or on YouTube/Twitch and there is no free version of it in another playlist; `playlist` in the answer says which one it comes from |
| `GET alerts` · `POST alerts/seen` | what needs attention: space (also what will not be enough for the scheduled recordings), recordings that failed, are incomplete, came out badly or are at risk, and for the administrator playlists and guides that do not work · with `ids` removes those already seen (`dismissible`). The server sends nothing to anybody |
| `POST recordings/<id>/pause` · `POST recordings/<id>/resume` | suspends (that stretch does not end up in the file) · resumes |
| `POST recordings/<id>/stop` · `DELETE recordings/<id>` | stops keeping the file · cancels or deletes, file included |
| `GET rules` · `POST rules` | automatic rules: list (with `planned`, `made`, `skipped`, `blocked`) · add. `text` is needed; the rest is optional: `label`, `match` (`contains`, `startsWith`, `exact`, `regex`), `caseSensitive`, `everywhere`, `channelIds`, `groups` (paths, e.g. `[["Italy","News"]]`), `days` from 1 to 7, `fromMinute`, `toMinute`, `fromDate`, `toDate` (`YYYY-MM-DD`), `minMinutes`, `maxMinutes`, `include` and `exclude` (`[{"where": "any"/"title"/"subtitle"/"description", "text": …}]`), `repeats` (`skip`, `perChannel`, `all`), `before`, `after` (minutes), `folder`, `fileName` (`{title}`, `{channel}`, `{date}`, `{time}`), `keep`, `limit`, `priority` (0-2), `enabled`. The old `channelId` still works |
| `GET rules/export` · `POST rules/import` | all the rules in one file · reads them back (same format as the app) |
| `POST rules/preview` | what a rule would record, without saving it |
| `PUT rules/<id>` · `DELETE rules/<id>` | replaces · deletes (the recordings made stay) |
| `GET search?q=` | programmes of the next 14 days |
| `GET update` · `POST update/check` · `POST update/run` | installed version (`install.json` next to the program), new versions asked of GitHub, and request to update: an empty file that `palinsestra-update.path` picks up (systemd only; refused during a recording) |
| `GET settings` · `PATCH settings` | general settings (`recordingsDir`, `minFreeGb`, `marginBefore`, `marginAfter`, `backupHours`, `backupKeep`, `updateHours`, `maxConversions`: videos converted together for browsers, 0-16; `null` = starting value) |
| `GET users` · `POST users` | list with the addresses · add (`name`) |
| `PATCH users/<id>` · `DELETE users/<id>` | edit (`name`, `hiddenGroups`, `recordings`, `films`, `record`, `providerLinks`) · delete |
| `GET parental` · `PATCH parental` | parental control; if there is a PIN it must have been unlocked · `pin`, `current` (the present one, to change it or turn off), `off`, `hideAdult`, `extraKeywords`, `items` (`[{kind, id, on}]`, `kind` = `channel`, `group`, `title`, `source`, `user`) |
| `POST control` | recording permission (`control`) for whoever watches with `token` |
| `POST users/<id>/token` | changes their addresses |
| `POST tv` | links the TV that shows `code`, optionally only with the channels of `user` |
| `GET groups` | groups that can be hidden |
| `GET vpn` · `POST vpn` | VPNs, choices and status · add (`config`, and optionally `name`, `username`, `password`) |
| `PATCH vpn` | `enabled`, `auto` (looks for the VPN for channels not available from here, `false` to begin with), `everything` (VPN for everything else, `null` = none) |
| `GET vpn/targets` · `PUT vpn/rules` · `DELETE vpn/rules` | what can be chosen · choice (`target` or `channel`, `vpn`; `null` = normal network; several together with `items`) · remove it |
| `PATCH vpn/<id>` · `DELETE vpn/<id>` · `POST vpn/<id>/test` · `POST vpn/<id>/disconnect` | edit (`block`, `country`, `username`, `password`) · delete · really connects · disconnects now |
| `POST lists` | temporary address (12 hours) of the `/lists/` page, with import, groups, order and numbers |
| `GET installer` | files, TVs found and installation status |
| `POST installer/files` | adds a Palinsestra `.apk` or `.ipk` (the body is the file) |
| `POST installer/search` · `installer/pair` · `installer/install` | search (`address` optional) · pair (`kind`, `address`, `port`, `code`) · install (`kind`, `address`, `code`, `off`) |
| `GET devices` · `POST devices` | linked, found and status · link (`address`, `code`, and optionally `sync`, `listsOnly`) |
| `POST devices/search` · `POST devices/sync` | search the network · compare right away |
| `PATCH devices/<id>` · `DELETE devices/<id>` | edit (`name`, `sync`, `listsOnly`) · unlink (its playlists stay) |
| `POST devices/<id>/missing` | what to do with a playlist removed on one side (`list`, `choice`: `removeToo`, `restore`, `leave`) |
| `GET backups` · `POST backups` | copies present · make one now |

Outside `/v1`: `GET /health` (without token) and, with the players' token, `/playlist.m3u`, `/epg.xml`, `/epg.xml.gz`, `/stream/<id>` (or `<id>~<version>`), `/recordings/<id>`, `/replay/<id>?start=&end=` (Unix seconds), `/player_api.php` and `/movie|series/<name>/<token>/<id>.<format>` (films and series, like an Xtream Codes server).

For the TV: `GET /tv` (page), `POST /tv/pair` and `GET /tv/pair/<key>` (without token: code and collection of the token), `GET /tv/channels`, `GET /tv/now?ids=`, `GET /tv/guide?ids=&from=&to=`, `GET /tv/recordings` and `GET /tv/films/…` (players' token).

For the browser: `GET /` and `GET /admin` (pages), `GET /web/me` (who I am and what I can do), `GET /web/youtube?user=` (channel code of an old user name), `GET /tv/channels?all=1` (also the channels the browser cannot open, with the reason in `blocked`: `drm`, `protocol`, `plugin`). In the channels `drm` is `yes` (protected) or `maybe` (found out by opening it); `from`, only with several
playlists, is the one the channel comes from; `recordFrom` is the playlist with the free version that is recorded in its place. `POST /web/play` (`kind`: `channel`, `replay`, `movie`, `series`, `recording`; `id`, and optionally `start`, `end`, `format`, `at`, `audio`, `caps`) prepares a conversion and answers with `key` and `url` (HLS); the key is random and works as a permission,
`DELETE /web/play/<key>` closes it, and so do 40 seconds without requests.

`GET /tv/channels` also gives `playlists: [{id, name, order, channels}]`, that is “All” of every playlist: `order` is `lcn`, `number` or `list`; `channels` are positions in the list of the channels, already sorted and without duplicates, or `{at, variants}` for those in several groups.

`GET /tv/link?channel=<id>` gives the link of every version of the channel: `{versions: [{id, name, url, hidden, server, serverHidden, source}], provider}`. `url` is the original one (`provider: true`) only with the administration token or for a user with `providerLinks`; for everybody else it is the server's. `hidden` is the same link with the login covered. `GET /tv/vpn?channel=&of=` says
which way a channel, its group or its playlist goes (`of`: `channel`, `group`, `playlist`); `PUT` changes it (`{"vpn": id or null}`, with `"only": true` for “only this”, or `{"inherit": true}`), but not with a user's token. Without `channel` it lists the channels that go through a VPN.

`GET /sync` and `PUT /sync` (same token as the players) keep favourites and reminders shared among the apps: `{rev, state}`, `409` if something changed in the meantime, 1 MB at most. They are in `<data>/sync/`, one file per user.

`GET /viewing` and `POST /viewing` do the same with films watched and “My list”: `{entries, list}`; for every entry the most recent applies (`at`), and `removed` takes it away everywhere.

`GET /tv/channels?drm=1` also lists the protected channels, only for the LG TV app. `GET /tv/protected/<id>` opens one of those channels and gives the address of the manifest, the DRM systems and two timed routes, tied to the token: `/protected/<key>/fetch` for the pieces, still encrypted, and `/protected/<key>/license` for the licence, with the source's headers and VPN. The addresses that hold the login of the source go out under an invented name that only the server can read back. The address of the
licence does not leave the server, and a public manifest cannot make it point to the home network.

## Linked devices: searching the network
The server tries port 8755 of every address of the home network (/24 networks). In a container with Docker's normal network its cards show only the internal network: it works out the home one from the address you open the page with, from `PALINSESTRA_PUBLIC_URL` or from your device. So open the page with the server's IP (`http://192.168.1.10:8750`), not with a name. If the TV does not appear, type its
address by hand. The protocol is the same as the app's (`tv/remote/`, `/api/pull`, `/api/put`, `/api/order`). Files: `lists.json` (groups, order, numbers), `devices.json`, `devices-sync.json`.

## Restoring a backup
With the server stopped: copy the chosen `library-….db` file in place of `<data>/db/library.db`, remove `library.db-wal` and `library.db-shm` beside it if they are there, restart. The logins are not in the backup: they are in the file of `PALINSESTRA_SECRETS_FILE`.

## Current limits
- DASH: manifest and segments go through the server as for HLS. Encrypted ones (DRM) only towards the LG TV app: a browser unlocks them only in HTTPS pages.
- udp, rtp, rtsp and rtmp stay in the playlist with their original address, and so do the channels protected by DRM, for the players able to open them. If the channel is blocked, or the address of a protected one holds the login of the source, the playlist has the server's address instead.
- In the browser: no DRM, udp and rtsp. Video conversion uses the processor, not the graphics card.
- Films and series come only from Xtream Codes lists. The check on hidden groups applies to the list of the series, not to whoever already knows the address of an episode.
- Recordings: protected streams (DRM, SAMPLE-AES) cannot be recorded; HLS with AES-128 and the key in the stream can. HLS with separate audio and live DASH in MP4 (numbered or timed segments, several periods) become a single file, without ffmpeg.
- Synchronisation of the app's preferences is missing (see `TODO.md`).

Check: `tools/check.sh server`.
