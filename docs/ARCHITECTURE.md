# Architecture

## Overview

```
┌──────────────────────── app (Flutter) ────────────────────────┐
│  UI (TV / desktop / mobile)  ·  Player (media_kit → libmpv)    │
│  Playlist manager · Editor · EPG guide · Logo cache            │
└───────┬───────────────────────┬───────────────────────┬───────┘
        │                       │                       │
   m3u_core · library_core  epg_core           wltv_resolver (sidecar)
 lossless parser        streaming XMLTV        plugin:// → real URL
                        + SQLite               (separate process, GPL)
```

## Server (optional)

`server/` (Dart, headless) uses `backend_core`, the same as the app: centralised library, unified playlist and
guide, stream relay (one connection per channel), WorldLiveTV sidecar, recordings and rules. Later:
synchronisation between devices. It runs on Proxmox (LXC/VM)
or on a NAS with Docker. The clients work without a server too.

**TV guide archive** (`epg_core/store.dart`, `epg.db`, which can exceed 1 GB): a single connection in the isolate of `Backend` answers everybody, so
nothing may keep it busy for more than a few hundredths of a second. Long work goes in pieces (`Pace`: imports, searches, cleanings, now/next of
thousands of channels), each transaction is short and never waits for anything. A new copy of a source is written beside the one in use, under its
own key (`source.data`), and takes its place in one go when whole: meanwhile, and if it fails, everybody sees the previous one. So the file holds up to
twice the guide. Copies no longer used are in `removed` and are deleted without hurry (`purge`). The checkpoint of the journal is made by another connection.
Queries go through the index, channel by channel, and never read a channel's past: a programme that began more than a day before is found only if no other
has begun since.

`packages/stream_core` contains the stream relay (`StreamHub`), recorder (`Recorder`) and rules (`AutoRecorder`),
used by server and app. In the app they are started by `LocalRecorder` (`app/lib/src/local_recorder.dart`) behind a
`127.0.0.1` address with a random key: if the channel being watched is also being recorded, the player goes through it and the source sees
a single connection.

DASH (`dash.dart`) goes through the server like HLS. Each `Representation` gets its own template with the server's addresses; the player
fills in only numbers (`n`, `t`), and the server puts them into the real template, so nothing else can be asked for. No `Location` is
sent: Shaka resolves the segments from it, ffmpeg from the manifest's address. The player asks again at the same address and
`StreamHub._refreshDash` goes on from the source's `Location`. The clock is the source's (`Date`), sent as `UTCTiming` `direct`.
Manifests with `ContentProtection` are refused here (see "Protected channels (DRM)" for the LG TV). The pages read it with the app's own copy of Shaka Player.

HLS channels with audio and video in separate playlists are recorded into one file by `TrackMerger`, in pure Dart: no ffmpeg, so
it works the same in the app and on phones. `TsMerger` interleaves the packets of MPEG-TS (bare AAC included) and rewrites PIDs,
counters and tables; `Mp4Merger` rewrites the headers of fragmented MP4, with a clock from zero. Nothing is re-encoded. The tracks
share the clock of the source (RFC 8216), so they are never shifted with respect to each other. The file only grows: after a
restart `Recording.position` says from which segment to go on, so what the source still has is not lost; at the end `finish` adds length and index. `Recorder.check`
reads only the playlists to say in advance whether a channel can be recorded (`Recording.doubt`); it never opens a channel while
another one is open. `DashReader` lists the segments of an unprotected DASH manifest in the same form, so DASH takes the same road;
a manifest that declares any protection is refused.

The options of a rule are described once for the web pages, in `tv/ui/rules.js` (names, choices, reading and writing): the TV's panel
and the watch page's window are drawn from it. The app uses one window (`rule_dialog.dart`) for its own rules and a server's.

A recording is taken from `ChannelIndex.forRecording`: the channel and the same one in other playlists and groups (`sameChannel`),
first those without protection, then those for which it is only known by opening them, never the protected ones. `Recording.channelId`
stays the channel asked for, `via` is the one in use. If one cannot be recorded or does not open, the next is tried, in the same
file if the container is the same. Only channels visible to whoever asked are used (`Recording.owner`, parental control in the app).

HLS with plain AES-128 is decrypted while recording (`aes_cbc.dart`, in an isolate) only if the playlist gives the address of
the key and the source hands over those 16 bytes as to any player. Everything that needs a licence (other methods, other
`KEYFORMAT`, `encv`/`enca` tracks) is refused.

## Principles

1. **Lossless round trip.** The M3U model keeps *everything* it does not
   know: unknown `#EXT…` tags, new attributes, order and comments.
   If you open and save without changes, the file stays identical byte for byte.
2. **Tolerance.** BOM, CRLF/LF, missing quotes, `#EXTGRP`, `#KODIPROP`,
   `#EXTVLCOPT`, headers in the URL (`url|User-Agent=…`).
3. **Two levels.** A semantic view (channel, group, logo, tvg-id) above
   a raw view that can always be edited.
4. **Streaming everywhere.** EPGs of hundreds of MB too, without loading them into RAM.
5. **Single licence.** The whole project is `GPL-3.0-or-later`, compatible with
   libmpv (GPL/LGPL) and with `plugin.video.wltvhelper` (GPL-3.0-or-later). The sidecar
   stays a separate process anyway, for technical reasons (it can be updated
   independently, and a crash does not stop the player).
6. **SPDX header** in every source file:
   `SPDX-License-Identifier: GPL-3.0-or-later`

## Languages

Every text for the user exists in English and Italian, side by side where it is used, without translation files.

- **Dart**: `tr(en, it)` and `trPair` for enums (`package:storage_core/language.dart`). The language is the system's;
  `PALINSESTRA_LANG=it|en` forces it. Without a language (`C`, `POSIX`: services and containers) the time zone of Italy
  means Italian, otherwise English. The server and the pages served by the app answer in the language of the request
  (`Accept-Language`, `withLanguage`), and the backend isolate in that of the caller.
- **Pages** (server, LG TV, management page, DRM): `T(en, it)`, from the browser's language, defined at the start of each
  page's first script. The HTML is written in Italian; if the browser is not Italian the same script replaces its fixed texts
  from a dictionary, so a text changed in the HTML must be changed there too.
- **LG TV service**: `tv/webos/service/lang.js`, language of the request. **VPN component**: `vpn/lang.go`, language passed by
  whoever starts it. **LCN data**: Italian, with the English next to it (`name_en`, `note_en`…).
- The WorldLiveTV component's messages are only technical details, in English: the app says the rest from the error code.
- No texts in constants evaluated only once where the language can change per request (server, TV service).
- The checks run in Italian (`tools/check.sh` sets `PALINSESTRA_LANG=it`, and `PALINSESTRA_WLTV_GUIDE=no`, `PALINSESTRA_LOGOS=no` to leave the real guides and logos alone).

## Channel library

- Sources are **local files and/or URLs**, which can be mixed. Every channel remembers its source.
- The graphical list is a **tree built on the fly**, never a copy of the files. The variants of the
  same channel are gathered in a node; groups nest using the separators; a node with
  a single child stays flat.
- **Order:** by default that of the playlist (groups and channels by first appearance); any other
  sorting is an explicit choice of the user, stable and persistent.
- **Safe failover:** it switches only between variants of the same channel (same `tvg-id` or
  confirmed grouping). Never to a different channel, not even if it has a similar name. Failures are forgotten only after
  20 seconds of real playing, so that a source that sends a notice and closes is not hammered.
- **Nothing arrives:** after 1.5 seconds the player says so; a live channel that receives nothing for 12 seconds (or the wait chosen
  by the user, if shorter) is opened again by `PlaybackController`, without waiting for libmpv's own timeout. A film or a replay cut
  before its end is opened again once from the same point, then there is a message that can be retried from there.
- The tree is a view: the original playlists are not touched until you edit them
  in the editor. Partial import, hidden entries, unions, orders and favourites are **rules**
  saved apart, applied on top of the originals and reversible (verified by tests byte for byte).
- **Playlists separate by default:** every source has its own groups and channels; with several sources
  each one is a top-level folder. Only the sources the user chooses are joined.

## Parental control
One set of rules (`ParentalRules`, `ParentalPin`, `PinAttempts` in `library_core/parental.dart`; the same in `tv/webos/service/parental.js`, which
reads the same PIN record) enforced by whoever hands out the channel, never only by the page:

- **App**: `PlaybackController.gate`, `LibraryController` filter; a recording follows the channel it was made from (`recordedFrom`), and asks for the PIN if that is gone. **Server**: `server/lib/src/parental.dart`, every address of a blocked channel
  (stream, catch-up, film, recording, conversion, link) answers 423 `locked`; titles in guide and search stay readable. **LG TV without a server**: `need`, `locks` and `watched` in
  `tv/webos/service/server.js`. New features that open or list a channel must go through these.
- `POST /parental/unlock` gives a **temporary token that takes the place of the viewer's**, so the addresses made with it stop working when it
  expires; what is open is cut. In the app `ServerLocks` swaps it into addresses and requests, and never saves it.
- The server's M3U marks blocked channels with `x-palinsestra-pin="1"`; the hidden adult ones are absent. Users "without blocks" are for players
  that cannot ask for a PIN.
- Five wrong PINs, then waits of 1, 2, 5 and 15 minutes, kept across restarts. There is no way to read the PIN back.

## Derived playlists (logical copies) and editor

Decision of the user (December 2026). The originals are never modified: only a
**derived playlist** ("child") is edited, created on purpose from one or more playlists ("parents").

- **Families as a graph:** every source can have several children, every child several parents, every child other
  children. No cycles (a playlist cannot be its own ancestor). Children are sources
  of the library like the others: they are switched on/off, enter the profiles, have rules and priorities.
- **Contents:** the child has **its own** M3U document (lossless, editable with `m3u_core`) and,
  for every entry, the origin: parent, entry of the parent and how it was at the time of the copy (base).
- **Updates from the parents, chosen per child:** "follow the parents" (for every field: if in the child
  it is equal to the base it takes the parent's new value, if you changed it yours wins; conflicts
  are shown) or "frozen copy" (updated only by hand). Entry gone from the parent: it stays in the
  child as an independent copy, marked for review; never deleted by itself.
- **New channels, chosen per parent→child link:** include, ignore, or to be approved.
- **Removing a source with children** (including a child with children): it asks, child by child,
  whether to remove the channels that came from there or keep them as an **independent copy** (same data, URL included, with
  no more updates from that parent).
- **Display:** in the manager the children are under the parents (indented); a child with several
  parents appears under each with "also from: …"; "Family" tab with parents and children. Switching between
  originals and "mixes" is done with profiles.
- **"Join with…" is replaced** by "Create a child from these playlists"; the existing unions are
  converted into children (which follow the parents and include the new channels).
- **Editor** only on children (on an original: "Create a child to edit it"); export to a
  file for other programs, credentials inserted only on explicit request.

## Version history

Request of the user (28 December 2026): "Google Drive style, across the whole suite, especially the editor".

- **A single database:** `history.dart` in library_core, tables `history_version` and `history_chunk` (database v12). A version is
  the state **after** a group of edits by the same person (10-minute pause, 30 at most). It is written in the same
  transaction as the edit: either both are there, or neither.
- **Space:** contents are split into chunks at points decided by the contents, compressed and saved only once: a channel
  changed in a huge list costs a few KB. The current one has no copy: it is the live content.
- **Three scopes** (`HistoryScope`): `editor` (contents of a child), `playlist` (settings, filter, rules, guides), `order`
  (orders, numbers, LCN; one per app user). A new kind of edit to a playlist goes through `_tracked` in `store.dart`.
- **Who:** `Backend.as(name, …)` carries the author to the isolate; from synchronisation and from the management page comes the name of the
  device. Restoring is a normal edit, so it synchronises and can be undone.
- **Credentials:** those in the keychain never enter the history; the links of the editor's entries do, as in the child.
  The comparison does not show addresses. If the link of that time leads to another server, the current one stays.
- **LG TV:** same rules in `tv/webos/service/history.js`, whole lists compressed in IndexedDB next to the lists (60 per list,
  600 KB in all). The requests are the same: `history`, `compare`, `restore`, `keep`.
- **Out:** updates from the provider (the summaries remain in "Updates", without credentials), favourites, VPN,
  general settings (backup).

## Network, several windows, several devices

- **Network:** every HTTP client is born from `NetworkOptions.client` (storage_core), which reads the preferences at every request;
  `Backend.setNetwork` takes them to the databases' isolate too, `MediaKitEngine.open` to mpv. Never a direct `HttpClient()`.
- **Data saving:** a limit in lines (`null` off, 720, 480, 0 = the lightest). HLS main playlists lose the qualities above it before the
  player sees them: `limitHls`/`pickHls` (stream_core) and `tv/webos/service/limit.js`, same cases in `test/hls_limits.json`. This
  matters most with libmpv, which at opening downloads a piece of **every** quality listed: `lightMaster` (app) hands it only the one
  due. DASH and protected channels: `abr.restrictions` of Shaka. The version to open first: `ChannelNode.lightest` and `tv/ui/saver.js`
  (`declared_heights.json`); one chosen by hand (`ChannelNode.chosen`) always wins. Automatic updates: `NetworkOptions.interval`.
  Recordings ask the source without a limit. With a server the limit belongs to the TV (`/stream/<id>?max=`).
- **FTP:** `ftpGet` (storage_core) for playlists and guides; date and size act as `ETag`.
- **Detached windows:** second process of the app, without databases, which asks the first for everything on 127.0.0.1 with a
  one-time key (`detached.dart`). The first also tells it, at every change, which channels take the PIN now: there they stay
  closed, because the PIN is typed only in the main window.
- **Tiles:** `PipSession` (`pip.dart`) keeps one `PlaybackController` per tile. Swapping does not reopen the streams:
  `EngineSlot.exchange` swaps the engines under the controllers. A refusal by the source stops the tile without automatic
  attempts; if the main channel drops right after opening a tile of the same source, the tile gives way.
- **Audio output:** `audio_output.dart` (`pan` matrices), chosen in `MediaKitEngine._fitAudio`. The downmix is done by mpv; in
  automatic mode filling the speakers is needed only with WASAPI, because on Linux PulseAudio and PipeWire do it. On Windows and macOS the
  libmpv used is the full one (`third_party/README.md`); phones and TVs have the reduced one, without `pan`, `dynaudnorm`
  and passthrough: there the controls are not shown (`fullAudio`).
- **Phones and TVs, out of view:** `OutOfView` stops every player (main, tiles, multiview) with `suspend` and picks them up with
  `resume`, same programme and same point. On Android Back on the first page is like Home (`popSystemNavigator`), the real exit is
  `leave()` in `main.dart`; the process may survive it, the embedded Python with it (`wltvToken`). `AudioFocus` takes the sound from
  the other apps only while the main player plays.
- **Single copy:** `single_instance.dart`; the first holds a lock of the system for as long as its process lives, the second waits if it is
  still starting or closing, hands it the playlist and closes.
- **Start and closing:** the window and the saved playlists first, then the keychain and the VPNs, and only then the downloads
  (`LibraryController.start(network:)`). Closing is a list of steps, each with its limit (`closing.dart`): none can hold the window.
- **Small JSON files** (settings, reminders…) are read with `readDataFile` (storage_core): damaged = set aside as `.rotto` and told to the
  user; impossible to read now = never written in that session.
- **Synchronisation:** `SyncState.merge(base, local, remote)` in library_core, `/sync` on the server, `DeviceSync` in the app. Data that were
  lost are not data that were deleted: after a repair here, or if the server's revision goes back, it merges without a base.

## Protected channels (DRM)

libmpv does not handle DRM, so there is a second engine, used only for the channels that declare a protection.

- `library_core/drm.dart` reads the data from the InputStream Adaptive properties (`license_type`/`license_key`,
  `drm_legacy`, `drm`) and from the response of the WorldLiveTV sidecar.
- `stream_core/drm_gateway.dart` serves on 127.0.0.1, with a random code, a page with Shaka Player
  (`app/assets/drm/`). It acts as a go-between for manifests, segments (still encrypted) and licence requests, because a web page
  cannot send the headers the source wants. The page takes commands from a WebSocket.
- **Decryption is done only by the official module (EME)** of whatever opens the page: WebView2 on Windows
  (`runner/drm_view.cpp`), WebView on Android (`DrmView.kt`), on Linux and macOS a
  Chrome, Edge or Vivaldi window with its own profile (`DrmHost.openWindow`), otherwise the default browser.
- **macOS, inside the window:** WKWebView (`Runner/DrmView.swift`, an `AppKitView` under the controls) has only Apple's module, FairPlay. So
  for the channels whose own site gives Safari a FairPlay stream (`stream_core/apple_streams.dart`: La7, Mediaset) `PlaybackController` asks
  `ownStream` before the WorldLiveTV sidecar: address, certificate and access token come from the site, as for any visitor. WebKit plays the
  HLS by itself, so `get?t=hls` rewrites its addresses to pass through the gateway (headers, VPN, `limitHls`). If it does not start
  `DrmSession.otherwise` takes the usual route, Widevine in the browser window. Virtual Macs get the licence but do not decode: to check
  the view there, workflow `mac-fairplay` (`app/tool/mac_drm.dart`). RSI would need a Swiss network to be tried.
  Steps of each opening: `protected.log` in the cache folder (no addresses or keys).
- **Protected channels from a Palinsestra server:** the server does not relay them; the app opens the same channel's `plugin://` link, found in
  its own playlists (`wltvLinks`, by name) or in the server's refusal (`link`), with the module of the device it runs on.
- `HybridEngine` chooses the engine; failover stays the usual one.
- Of a live stream Shaka goes on asking without end: the page reports each failed request (`hitch`) and `DrmEngine` turns 30 s of waiting into an
  error with a new attempt. A window or tab closed by the user (`DrmFailure.closed`) is not an error: no failover, no new attempt.
- A tab of the default browser stays connected after a clear channel and is used again; a window of its own closes at every stop.
- `DrmRelay` (`stream_core/drm_relay.dart`) fetches pieces and licences for one channel; the gateway and the server share it.
- **LG TV:** `tv/ui/tv.js` uses Shaka Player (copied into the ipk by `build.js`) for DASH, FLV and every protected channel. The Node
  service fetches pieces and licences (`/fetch`, `/license`, `service/drm.js`) with the source's headers, cookies and VPN; the page
  never sees the licence address. `service/multicast.js` turns `udp`/`rtp` of the home network into MPEG-TS.
- **LG TV with a server:** EME needs a secure context and `http://192.168…` is not one, so `service/tunnel.js` serves the server's own page on
  `http://127.0.0.1:8756` (checks `Host`, closes after 30 idle minutes, kept alive by an `activityManager` activity). The
  server side is `server/lib/src/protected.dart`: addresses found in a public manifest can not lead into the home network.
- On Windows the video is a system window above Flutter: the page leaves room for it (`VideoSlot`) and hides it
  under dialogs and menus. The window is disabled, so mouse and keys reach the app.
- Intended constraints: no recordings nor relay (`ServedChannel.relayable`), no snapshots, and no keys in
  clear if the manifest declares only a commercial DRM (`publishedKeysNotAllowed`).
- Mark next to the channel (`library_core/protection.dart`): `free`, `maybe` («DRM?»), `protected` («DRM»). For `plugin://` links the
  playlist says nothing, so `ProtectionMemory` (`protection.json`, one for the app and one for the server) remembers the outcome of each
  opening; the sidecar's `/v1/unprotected` reads the add-on's code and lists the broadcasters that never use a licence. Channels
  are never resolved in bulk, and an unknown one is never shown as free. The mark only informs: `relayable` does not look at the memory,
  so a channel that becomes free is opened, and corrected, by itself. APIs: `drm` = `yes`/`maybe`; playlist: `x-palinsestra-drm`.
- Where a channel comes from: `official.service` (YouTube, Twitch) and, only with several playlists, `from` in the APIs and
  `x-palinsestra-source` in the server's playlist (`ChannelVariant.origin`, `SourceBadge`).

## YouTube and Twitch

The two services allow their videos to be shown elsewhere **only** with their own player, with nothing in front and without touching
the ads. So the stream is never extracted and the path of the protected channels is reused.

- `library_core/official.dart` (`OfficialVideo.of`) recognises the links of the two sites and the `plugin://` ones of their Kodi addons;
  `tv/webos/service/official.js` is the same for the LG TV. The two versions must be kept equal.
- `DrmGateway.openOfficial` serves a second page (`app/assets/drm/official.*`) with a security policy of its own: it loads
  only `www.youtube.com` and `player.twitch.tv`. The app controls pause and volume with the public APIs of the two players.
- YouTube wants a `Referer` and the name of the app (`widget_referrer`); Twitch wants the domain that hosts the player (`parent`):
  `127.0.0.1` is accepted, on any port.
- `DrmEngine.openOfficial` chooses where: inside the app (Windows, Android), in the browser (Linux, macOS), outside (`DrmPlace.outside`:
  TV interface, links the player cannot open). Below the minimum size asked by the service the player is not shown.
- Server page (`server/web/app.js`, `showOfficial`): a plain frame, so none of their scripts runs next to the access token; the page's
  policy allows only the two players in `frame-src`. YouTube works from an HTTP page with an IP address (it gets a `Referer` through the
  frame's own policy); Twitch answers with `frame-ancestors https://<parent>`, so it works only in HTTPS or on `localhost`. Leaving the
  channels stops the player, which must never be small or covered.
- `youtube.com/user/<name>`: `server/lib/src/youtube.dart` reads the channel's identifier from the public feed when it is opened.
  `@name`, `/c/<name>` and `/<name>/live` may belong to somebody else among the old user names: the channel found must also be called like
  the link or like the entry of the list (`sameChannel`), otherwise they stay links. `service/youtube.js` is the same for the LG TV.
- LG TV (`tv/ui/official.js`): the player takes the largest free 16:9 part of the screen, measured on what is open, and is paused and
  hidden where there is none, so nothing new can ever cover it. The keys stay with the page, which takes the focus back after a click.
  The app's pages are files, without a `Referer`: YouTube goes in `/youtube` of the internal service, which passes on the messages.
  Twitch also checks every page around its player (`frame-ancestors`): a page of the service (`service/twitch.js`) takes the place of the whole page and
  comes back through the history, where the ways back (Twitch's own app, channel before, after, list) are written before leaving. Twitch's
  script runs there, so its address does not contain the token. As long as it is open (`/here`) the service stays as it is, even with the
  app's page gone: otherwise coming back would read all the lists again.
- LG TV, when a player does not start: YouTube's request to sign in is recognised at once (`errorCode` in `videoData`, not documented) and
  never got round; for everything else there is a limit of time, then OK starts the video and, if that is not enough, opens the
  service's app or the browser. The `Referer` is always 127.0.0.1, so `widget_referrer` says which app it is.
- A YouTube channel chosen by the user is a playlist whose link is on youtube.com: `library_core/youtube_feed.dart` (`YoutubeChannel`) and
  `service/youtube.js` (`load`) turn YouTube's public feed into M3U (live stream, then the latest videos). So lists, groups, sync and
  updates are the usual ones; every hour unless chosen otherwise. No search and no account: they need an API key, which a public
  repository cannot contain (YouTube's developer policies, III.D.1), and no API gives the embedded player an account.
- The same channel as an open stream (same `tvg-id` and name) comes first: `twin` in `/tv/channels` when it is in another group.
- `OfficialPane` takes the place of the whole video area: controls in a strip above, never in front.
- The first use asks for confirmation (`PlaybackController.askOfficial`), with links to terms and privacy. Tiles, multiview and
  detached windows do not ask, so they do not open them.
- The VPN does not apply inside the page: with blocking on the channel does not open, and the automatic search by country does not try.
- The server does not relay them: the original link stays in the playlist, the TV gets `official`, which opens with the official player.
  A WorldLiveTV channel is found out only on opening: the server answers 502 with `official` in the body. The player only sees an error, so
  the app asks again for that address (`ServerRefusal.of`) and, if it finds `official`, opens the official player.

## The app's VPN

`vpn/` (Go) produces `palinsestra-vpn`, with wireguard-go, sing-openvpn and the gVisor network stack **in user space**: no
network card, driver or administrator. Every configuration in use has its own process, which offers an HTTP proxy on a random
port of 127.0.0.1.

- **Where:** `VpnService` (`backend_core`, without Flutter) is the same in the app (`VpnController`, `app/lib/src/vpn.dart`) and in the server.
  `vpn.json` has names and rules, the keychain the keys. A file that cannot be read, even in part, is set aside as `vpn.json.damaged`
  before another is written; the file of a VPN whose keys are missing, imported again, gives them back to it with its rules.
- **Start:** it passes configuration, user name and password on stdin, never in the
  arguments or in a file, and reads the state in JSON from stdout. Once stdin is closed, the process exits: it does not outlive the app.
- **On request** (`vpn/link.go`): the process waits idle; the first request to the proxy connects the tunnel, 30 seconds without
  connections (or 10 minutes with connections that carry nothing) close it. Whoever asks waits up to 12 s; then, without blocking, the proxy opens from the normal network, with blocking
  it answers 504. So fallback and return do not touch the rest of the app. What went out from the normal network for want of the
  VPN is counted: until it ends the process says `direct` and goes on retrying, and when the VPN is back it is closed, so that the
  player and the recorder start again inside. `{"connect": true}` leaves alone a VPN that is already connected.
- **Retries:** every 15 s if the server does not answer; 30 s after the server ends the session; 5 minutes after it refuses user name
  and password, then 10, so as not to lock the account; never for faults of the configuration (certificates, ciphers).
- **Rules:** `NetworkOptions.routes` (`NetworkRoutes`), equal in every isolate and in the detached windows. `NetworkOptions.via`
  runs a job on behalf of `ChannelVariant.route` (channel, groups, playlist) with a Dart zone: HTTP client, FTP and
  sidecar look there for which rule applies, and the first wins. Whoever opens something for a channel or a playlist **must** use it.
- **One client per route** (`NetworkOptions.client`): Dart's `HttpClient` keeps https connections opened through a proxy in the pool of
  the site alone, so a direct channel of the same site would reuse the VPN's. Every tunnel has its own inner client: never put
  routes back into one `findProxy`.
- **Choosing:** `VpnService.choose(route, level, label, vpn, only:)`. `only` = just this one: with a VPN the wider choices that use one
  go; without, no choice is left behind unless a wider one would still send it through a VPN. The same in `tv/webos/service/vpn.js`
  (`picked`) and in `PUT /tv/vpn`. A new VPN applies to nothing; `everything` is asked for twice and shown as a warning.
- **Changes:** direct connections that now belong to a VPN are closed; the player reopens only if its own route has changed.
- **Block by country** (`packages/backend_core/lib/src/country_rescue.dart`; only if `auto` is on, off by default): when `PlaybackController` has run out of variants, `StreamProbe` looks at
  the response (451 or explicit text = declared, 403 = possible, anything else = no, except the channels marked Ⓖ in the playlist), `countriesOf` works out the channel's country and
  `VpnController.through` repeats the test from the VPNs of that country (3 at most, reserved rule `v:<id>`). If it works, it saves a
  rule for the channel with `auto`; any choice of the user about its route wins or deletes it.
- **Process stopped:** null `proxy`. Without blocking the normal network applies, with blocking `VpnDownException`. At the start, until
  `VpnService.ready`, everyone blocks.
- **DNS:** names are resolved inside the tunnel. Only the name of the VPN server stays outside (and whatever falls back to the normal network).
- **mpv:** it needs `httpproxy` in media_kit's list of protocols, otherwise HLS segments in https fail;
  `ytdl` stays off, or a channel that does not open would be retried by yt-dlp outside the VPN. Non-HTTP schemes go
  direct, or are refused with blocking; with `no_proxy` towards external names the VPN does not start, because mpv would skip the proxy.
- **Sidecar:** a single process; the channel's proxy goes with every request (`/v1/resolve?...&proxy=`).
- **Home network:** direct, except for `AllowedIPs` or `route` that name private networks. Outside the VPN's networks the proxy
  answers 403 with blocking; without, it opens from the normal network.
- **OpenVPN** (`vpn/ovpn.go`): `tun` only, certificates inside the file; scripts, external files, `tap` and 2FA refused or ignored.
  With several `remote` lines each server has 10 s (unless the file has its own `hand-window`), and a new tunnel begins with the last one tried.
- **Android:** from Android 10 only programs in the libraries folder can be run: the component is inside the APK as
  `libpalinsestra_vpn.so` (`tools/android.sh`), extracted on installation (`useLegacyPackaging`). With cgo, because names are
  looked up the way Android does. No Android `VpnService`: it would only serve to divert the whole device.
- **Server:** `VpnService` with the keys in `vpn-keys.json` (600). The rules apply to everyone; `/tv/vpn` lets linked TVs and
  apps choose them, `ServerVpn` (`library_core`) is the app side.
- **LG TV** (`tv/webos/service/vpn.js`): same rules rewritten in JavaScript, with the same component (32-bit ARM, static).
  LG forbids Node modules in C/C++ but starting a program of one's own works (tested on webOS with Node 20); the execute
  permission must already be in the ipk, so it is compiled from Linux or macOS. The TV's player has no proxy: channels
  through a VPN go through `/relay`. State and keys are saved by the page, like the lists.
- **Steady HLG on the LG TV** (`tv/webos/service/hlg.js`): Rai 4K declares BT.2020 SDR in the SPS (transfer 14) and HLG only in an
  SEI (147), which its packager drops from the first key frame of every 6 s segment: the signalling changes twice per segment. Channels
  whose name or address says 4K/UHD/HDR/HLG and whose playlist says `VIDEO-RANGE=HLG` go through `/relay`, which writes transfer 18 in
  the SPS of the header and of the segments: same length, pictures untouched. Confirmed on the real TV
  (0.9.5). The server does the same for every HLS channel (`stream_core/hlg.dart`, in `StreamHub`); recordings stay as broadcast.
- **WorldLiveTV on the LG TV** (`tv/webos/service/wltv.js`): the sidecar as a child process, like the VPN, started only if a list has
  its channels or somebody asks for the lists. `tv/webos/python.js` puts in the ipk a Python for the TV (python-build-standalone,
  armv7 **gnueabi**: the programs are 32-bit softfp even if the kernel says aarch64), without what it does not need, and `requests`.
  The add-on is not in the ipk. One process for everything (`PALINSESTRA_WLTV_INPROCESS=1`): a second Python per channel would cost
  time and memory. A site that hangs would hold up the next channels, so after 8 s the next request restarts the component.
  The choices (`picks`) are kept in the list; a link typed by hand removes them.
- **Updates of the WorldLiveTV add-on** (`updater.py`): `state.json` next to `current.json` keeps the previous copy, the version set
  aside by `POST /v1/rollback` and the outcome of the last check. The automatic check installs over a version set aside only something
  newer (version, then hotfix); `POST /v1/update` is always the person's and takes it back. After a failure it tries again in 5
  minutes, then twice as long each time, up to the usual 6 hours. Interfaces: `WltvAddon` (library_core) with `addon_section.dart`,
  `/v1/worldlive/addon` on the server (administrators), `addon` of the management protocol on the LG TV.
- **Favourites, catch-up, films on the LG TV alone:** the service answers the same requests as the server (`/sync`, `/viewing`, `/v1/search`,
  `/v1/channels/<id>/guide`, `/tv/films/…`), so `tv/ui/extra.js` is one; only the address of a video is asked for (`/tv/replay`, `/tv/film`),
  because it goes to the TV's player or through `/relay`. `personal.js` keeps favourites, reminders and what was watched; the page
  saves them (`keep` in the answers, `host.js`). `films.js` splits the catalogue while it arrives and writes it to a file: in memory there are 24 bytes
  a title plus the names, for five minutes after the last look. `catchup.js` follows `library_core/catchup.dart`, same cases in
  `library_core/test/catchup.json`. Everything asks `locks` and `locksFilm`. Recording is left out: no USB for apps, and the service ends with the app.
- **Slow or missing network on the LG TV:** lists are read one at a time, but one whose site says nothing for 4 s (`patience`) is left behind: the
  others are shown with its name in `waiting`, and the page asks again every 3 s. What fails keeps its last channels and is asked again after a few
  seconds, then more and more rarely. A channel that was playing and drops is tried again every 30 s for half an hour (`PATIENCE` in `tv/ui/tv.js`).
  `tools/test_tv.js` (in `tools/check.sh tv`) tries the interface in Chromium with a stand-in for the video: keys, time, network that comes and goes.
- **From the phone:** `vpn` action of the management protocol, equal on LG TV (`changeVpn`) and Android (`remote_vpn.dart`). Keys and
  passwords only go in: `/api/state` never contains them, and playlist synchronisation does not carry VPNs.
- **Tests:** `tools/check.sh vpn` uses the fake WireGuard and OpenVPN servers in `vpn/fake`.

## Installing on a TV
The same `palinsestra-vpn` with `{"install": true}` as its first line becomes the installer (`vpn/install*.go`): so there is no
other program to distribute. The LG TV's ipk leaves it out (`-tags noinstaller`).

- **Android** (`install_adb.go`, `install_pair.go`): ADB protocol rewritten as far as needed, without the `adb` program. Port 5555 with
  confirmation on the TV, or wireless debugging (TLS 1.3, code, SPAKE2 on Ed25519 like BoringSSL). The key is born with the process and dies with
  it: the authorisation left on the TV no longer opens anything. At the end `adb_enabled` to 0 and it checks that the port is closed.
- **LG** (`install_lg.go`): key from `:9991`, SSH on `:9922` as `prisoner`, then the same commands as `ares-install`.
- **Discovery** (`install_scan.go`): known ports on every address of the network; wireless debugging uses random ports, asked for with mDNS
  to every address as well (phones and containers often do not receive multicast).
- **Intended limits:** home addresses only and Palinsestra's packages only, read from the file's manifest.
- **Above:** `TvInstaller` (`backend_core`) is the same for the app (`InstallPage`) and the server (`/v1/installer`). The files are in
  `installers/` in the data folder; on Android there is also the APK of the app itself. `DownloadPage` is the page of the QR code
  (port 8756 in the app, `/installa` on the server).
- **Tests:** `PALINSESTRA_TEST_ADB=/path/adb go test -run RealADB .` makes the fake TV talk to Google's real program.
- Stores and public download: [DISTRIBUTION.md](DISTRIBUTION.md).

## Updates of the app
The ready-made packages of the releases are installed by `install/get.sh` and `get.ps1`: running the same command again updates them, the
app does not do it by itself and says so in the Updates window, with its version. The scripts that compile (`install/app.sh` and `app.ps1`) write `install.json` (clone,
commit, date) inside the app; `app/lib/src/updater.dart` runs `git fetch` in that clone and looks at whether anything that ends up
in the app changes between that commit and the remote branch. To install, it runs the same script with `PALINSESTRA_UPDATE_DIR` (state and
messages) and `PALINSESTRA_UPDATE_PID`: the script compiles at low priority, writes `ready`, waits for the app to close (a copy opened again
meanwhile too), swaps the folders (with rollback) and, if it finds the `restart` file, reopens it. `script.pid` in the same folder says which script
is at work: an app closed and reopened during the build follows that one instead of starting another. The credentials stay those of Git or
of `gh`: the check never opens windows that ask for them. If the published history has been rewritten and the installed
commit is no longer an ancestor of the remote branch, what is new is counted from the installation date; the script then
realigns by itself (`install/aggiorna.sh`). In the interface: `UpdateButton` in the bar (always visible on the computer),
`UpdateNotice` above the channels, `UpdateSection` in Settings and in the menu window; on phones and TVs `MobileUpdateInfo`.

## Updates of the server
The server comes ready-made from the releases: `tools/server_package.sh` (workflow `server`, x64 and ARM64) makes
`palinsestra-server-linux-<x64|arm64>.tar.gz`; `install/server.sh` downloads the one of the latest release, checks its sha256 and
starts the script inside it (`server-linux.sh` in `/opt/palinsestra-server`, `server-docker.sh` in `~/palinsestra-server`). From a clone the same
scripts fetch the package too; `--build` compiles the folder's code instead and is remembered. Releases without the package (up to 0.10.1) are
compiled. The package says its version in `release.json`, and an installed server newer than the release is left alone: an older program could not
read its archives. `tools/try_server.sh` tries all this for real, only on throwaway computers.

**When something goes wrong.** Every script prepares the new version beside the one in use (`.new`), and touches the latter only when the former is
whole: a full disk changes nothing. From the moment the server is switched off until the new one answers, whatever stops the script (an error,
Ctrl+C) puts the previous program and its archives back and switches it on; a connection that drops does not stop it. The same on Proxmox when the folders of a container change (`change_mounts`): halfway it would stay off. An update cut by a power cut is
found at the next run (`.previous`, `.old`). `tools/test_install.sh` (`tools/check.sh install`) tries these cases with a fake system in a separate
namespace: nothing of the computer changes.

Ready-made servers look for a newer release that has the package; those built with `--build` for what is new on `main`.
The scripts write `install.json` next to the program (commit, date, `linux` or `docker`, command to update by hand; with
Docker it goes through the build argument `PALINSESTRA_INSTALL`). `server/lib/src/updates.dart` asks GitHub's public API for the
commits after that date in the folders that end up in the server, every `updateHours` hours: by date and not by ancestors,
so it withstands a rewritten history. The server has no permission to update itself: "Update now" only writes the empty file
`update-request` among the data; `palinsestra-update.path` (systemd) sees it and starts, as administrator, `palinsestra-update.service`,
which always and only runs `install/server-linux.sh --update`. Steps and outcome are in `/var/lib/palinsestra-update`, which the
server can only read. The request is refused during a recording. In Docker the page shows the command.
Before replacing the program both scripts keep the previous one (`/opt/palinsestra.previous`, image tag `:previous`) and a copy of the
databases (`install/comune.sh`, `save_archives`); if the new server does not answer within ten minutes (or keeps closing) they put both back.

## Known limits

- VPN: not on iPhone and iPad; no UDP, RTP, RTSP or RTMP from the Internet; the DRM module may connect on its own.

- YouTube and Twitch: no recording, tiles, tracks, VPN; not on iPhone and iPad.
- Protected channels: no SmoothStreaming (Shaka Player does not read it), FairPlay only on macOS.
