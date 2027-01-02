# MASTER – starting point for every new session

Handover document: **what has been decided, where we are, how the work is done, what to do next**.
Read it at the start of a session (or run the `/avvio` command). Update it at the end of a session
if something important changes. The working details are in [`TODO.md`](../TODO.md).

## 1. The project in short
Palinsestra is an **original**, cross-platform IPTV player, for legal sources only: full player (libmpv),
XMLTV EPG guide, lossless playlist editor, channel list as a tree, recordings, optional server
for the homelab, compatibility with the `plugin://` links of WorldLiveTV/Kodi.

## 2. Current state (23/12/2026)
- ✅ Repository `KonjikiNoYami1991/Palinsestra` (**public** since 29/12/2026: never secrets, home data or real names, not even in tests and PRs), branch `main`, README in Italian + English.
- ✅ Licence **GPL-3.0-or-later**, copyright "Palinsestra contributors".
- ✅ `packages/m3u_core`: lossless M3U parser, 23 tests (including a fuzz test on 3000 documents), all green.
- ✅ `packages/epg_core`: streaming XMLTV reader (`.xml`/`.xml.gz`) + SQLite database with priorities
  between sources (merge without overlaps) + conditional download (`EpgUpdater`, ETag/Last-Modified)
  + scheduling (`EpgScheduler`: URLs and files, growing wait after errors, cleanup of the past),
  38 tests (plus one of ~250 MB with `-t pesante`). Dependencies: `xml` 7.2, `sqlite3` 3.9 (Dart ≥ 3.14).
- ✅ `packages/library_core`: channel library model (mixed sources, group tree, variants,
  playlist order, safe failover, stable keys, user rules) + SQLite database `LibraryStore`
  (sources with the state of the last load, rules, favourites, custom orders) + `PlaylistLoader`
  (files and URLs, ETag, last valid copy, errors without credentials) + `RefreshScheduler` (periodic
  and manual updates, growing wait after errors) + credentials outside the database (`CredentialVault`,
  `{{password}}` placeholders in the URL, read-only secret file for the server) + derived playlists
  (`derived.dart`: logical copies with several parents, three-way merge, database v10), 128 tests. Channels are not saved:
  they are rebuilt from the playlists at every start.
- ✅ `packages/storage_core`: data folder from environment variables (Docker bind mount), SQLite journal
  safe on NFS/SMB, hot backup `VACUUM INTO`, 9 tests. See `docs/DATA_AND_BACKUP.md`.
- ✅ `tools/bootstrap.sh`, `tools/check.sh` and `tools/deps.sh` (native dependencies in `third_party/`; since 29/12 libmpv and ANGLE are not in the repository, they are downloaded).
- ✅ CI on GitHub Actions (`.github/workflows/check.yml`): `check.sh` on the changed packages; since 28/12 started by hand only (too many emails; minutes are free since the repository is public): how to turn it back on is written in the workflows.
- ✅ `TODO.md` with the full list of requirements (about 230 items).
- ✅ `app/`: Flutter 3.50 desktop skeleton (groups · channels · libmpv video, EPG info bar, safe failover,
  playlists and `url-tvg` guides linked to the schedulers, credentials in the system keychain,
  databases and schedulers in a separate isolate, favourites and channel order, native full screen, tiles (PiP) up to 1+4 channels, adjustable audio output, grid EPG guide, partial import and duplicate cleanup, playlist manager with separate sources, automatic rules, history, EPG coverage, stream health, adaptive update, statistics, source profiles and child playlists as a tree), 37 tests. CI `app.yml`: on 29/12/2026 tests and builds for Linux, Windows and macOS all green.
- ✅ `sidecar/wltv_resolver`: Python sidecar that resolves `plugin://plugin.video.wltvhelper/…` links
  by running the broadcasters of the official addon (downloaded from upstream, MD5, hotfixes) with a minimal
  imitation of Kodi, isolated worker with timeout, local HTTP API with token, 28 tests (`tools/check.sh sidecar`).
  The app starts it at the first `plugin://` channel (`WltvSidecar` in `library_core`, needs Python 3 with
  `requests`). The ready-made packages contain them (`tools/python.sh`, after 0.10.1); the install scripts prepare them. See
  `sidecar/wltv_resolver/README.md`.
- ✅ Xtream Codes (`library_core/xtream.dart`): live channels, guide and catch-up from server, user and password; in the app the
  "Add playlist" window first asks for the kind of list. Films and series:
  SQLite catalogue in the cache (`xtream_catalog.dart`, `xtream_media.dart`), pages `media_page.dart` and
  `media_details_page.dart`, resume and watched in `viewing.json` per user (`media_library.dart`). The film being watched is
  a `ChannelNode` with a `media:` key. Tested only with a fake server.
- ✅ JSON and XML lists (`library_core/foreign_list.dart`; LG TV: `service/foreign.js`): the loader turns them into M3U, as with
  Xtream Codes. The two copies follow the same rules: every new case goes into `library_core/test/foreign_lists.json`.
- ✅ `packages/stream_core`: stream relay, recorder and rules, shared by server and app.
- ✅ App: recordings on the computer (with rules), pausing live TV, search in the guide, backup and restore, WorldLiveTV
  check. Used by hand on Linux with test streams, never with real channels.
- ⚠️ Android, two APKs from the same code (`tools/android.sh`): `standard` from Android 10, `legacy` from 8.0 (choice
  of the user: no 6 and 7) with less memory and zero-copy video (`app/lib/src/device_class.dart`).
  Out of view and sound shared with the other apps: `out_of_view.dart`, `audio_focus.dart` (01/2027).
  Compiled on 2/1/2027, **never started** on a device. Signature: `PALINSESTRA_ANDROID_KEY=/path/key.properties`,
  always the same key (in the project's private folder, `android/firma/`), never in the repository.
- ⚠️ `app/ios`: project written but **never compiled**. macOS
  27.3: compiled with `install/app.sh`, starts, real channels ok (not yet VPN, DRM, recordings). Windows:
  compiled and installed with `install/app.ps1` on a real PC, works (same missing tests as the Mac).
- ✅ DRM channels: tested with a ClearKey-encrypted stream, app on Linux + Chrome. Real Widevine: Linux and LG TV. Never tested: real PlayReady,
  WebView2 on Windows, WebView on Android. See `docs/ARCHITECTURE.md`, "Protected channels (DRM)".
- ✅ The app's VPN, OpenVPN and WireGuard (`vpn/`, Go, user space), on request and only for chosen playlists, groups or channels:
  tested on Linux on screen with an OpenVPN 2.6 server. Automatic search of the VPN for channels not available
  from here, **off by default** with a notice (user's choice of 29/12)
  (tested with a simulated block). Never tested: a real VPN service, real Windows and macOS. See `docs/ARCHITECTURE.md`, "The app's VPN".
- ✅ VPN on Android too (never started on a device), in the server (tested with a real tunnel) and on the LG TV (0.6.0: the
  component runs on the real TV, the app with the VPN is to be tested there). File from the phone; choice also from TVs and apps linked to the server.
- ⚠️ "Install on a TV" (app and server): Android TV, Fire TV, LG and QR codes for phones, without USB sticks. Android protocol tested with
  the real `adb` towards a fake TV, LG only simulated. **Never tested on a real TV.** See `docs/ARCHITECTURE.md`; stores in `docs/DISTRIBUTION.md`.
- ✅ Huge lists: bulk choice of the groups to import (`import_selection.dart`), variants that open in the list, columns
  that can be hidden (B, C), channel numbers given by the user (`channelNumbers` in `settings.json`, per user, channel
  key → number; they win over `tvg-chno`, the playlist does not change).
- ✅ Choice of what to import from the server's pages too (1/1/2027, user request), and from the Android app's page: same logic as the
  app's window (`ImportChoice` in library_core). The choice under way stays with whoever answers (`import_drafts.dart`, requests
  `/api/import` and `/api/choose`), the page `tv/remote/` only gets the rows on screen: tried in Chromium with Free-TV and with
  100,000 channels. On the LG TV with its own playlists too (`imports.js`, same protocol; remote control in `manage.js`) and from the app's "Manage", for this device and for the others (`list_import_page.dart`); not the comparison with a similar playlist ("new version", "mix") that the app offers.
- ✅ Right click: `ContextArea` (`ui/context_menu.dart`) around every new row or area, reusing the actions that exist.
- ✅ Menus and title bar (`ui/app_menu.dart`, `ui/title_bar.dart`): entries described once, shown in the bar of
  macOS or at the top of the window. **Every new feature must be added there too** (`_menus` in `home_page.dart`). The title
  bar stays the system's one, coloured. Native part tested only on Linux.
- ⚠️ TV interface (`ui/tv_scope.dart`, `tv_browser.dart`, `tv_guide.dart`, `tv_menu.dart`): active by itself on TVs and boxes
  (`isTvDevice`), or from Settings. In new widgets: whatever is not a button uses `RemoteTarget`; `onLongPress` of an
  `InkWell` or `ListTile` already counts for OK held down and ☰; a `Focus` as large as the page has `skipTraversal`, and a new page
  of the menu goes in `test/tv_pages_test.dart`. Tested only with simulated keys, never on a TV
- ✅ Phones draw the app under the system bars and the notch: a new full page uses `PageScaffold` (`ui/page_scaffold.dart`), not `Scaffold`.
- ✅ Touch mode for desktops (`ui/touch_scope.dart`): Automatic follows the last input. In new widgets, whatever depends
  on the mouse or the keyboard asks `TouchScope.of(context)`; the sizes already come from the theme. Simulated touches only.
- ✅ `packages/backend_core`: databases and schedulers in an isolate, without Flutter, used by app and server.
- ✅ `server/`: first version (unified playlist and guide, shared streams with safe failover, WorldLiveTV
  through the sidecar, administration page, essential recordings, backup, Docker/LXC). The app links with address and token.
  General settings (`settings.json`, they win over the environment variables) and users without passwords, each with
  their own token (`users.json`). In the app the users are in `settings.json`: different from the "profiles", which are
  sets of playlists. Whoever links has all the functions of the server (user
  request): records with a dedicated token (`control`, derived from the players' one; the administration token does not stay on the
  devices), films and series with the same API as Xtream Codes (`films.dart`), catch-up, shared watched state (`viewing.dart`), favourites and
  reminders (`device_sync.dart`). See `server/README.md`.
- ✅ The server is also a **client** (user request, 31/12): `/` is the application for watching from the browser, `/admin` the administration in
  sections (`server/web/`, embedded by `tools/embed_tv.dart`). Conversion with ffmpeg only for browsers, only if needed and only the
  track that needs it (`server/lib/src/convert.dart`). Tested in Chromium with fake streams and with Free-TV; never on Safari and iPhone.
- ✅ `install/proxmox-lxc.sh`: creates an unprivileged LXC on Proxmox VE and runs `server-linux.sh` in it; the same command updates,
  `--uninstall` saves the data and deletes it. It touches only containers with its mark in the notes. The server user is always number
  8750 (108750 seen from the host), so the permissions on NAS and folders can be written in the guides. Never Docker volumes (user
  request): the data are in `server/data` and `server/secrets`. Folders and disks (`install/drives.sh`) are attached with `--mount FROM:WHERE`: disks
  always by UUID, never formatted, in `/etc/fstab` with `nofail` and before the containers; with the disk missing the folder is empty and immutable.
- ⚠️ Data saving (slow or metered lines): LG TV, app and phone's page; see ARCHITECTURE, "Network". Measured with libmpv on Linux and in
  Chrome; never on a real TV or Android device, where the Kotlin for metered networks compiles but was never run.
- ⚠️ LG TV (webOS): `tv/webos/`, an app that works by itself (M3U, Xtream Codes with films and series, guide, favourites, reminders, catch-up, WorldLiveTV with its own Python) with an internal Node
  service, or opens the server's `/tv` page; the interface is the same, `tv/ui/`. Tested in Chrome with fake streams and the
  service with Node 12, 16 and 20. On the real TV 0.9.0 plays protected channels with its own Widevine (La7, Canale 5,
  TwentySeven); protected channels through the server (0.9.1) only tested in Edge. See `docs/guide/en/lg-tv.md`.
- ⚠️ Manager in `backend_core` (`device_service.dart`, `list_sync.dart`, `list_manager.dart`, behind the `ListLibrary` interface), used
  by app and server (`server/lib/src/devices.dart`, `lists.dart`). Several managers on the same device: it rereads before creating.
  In the app: `device_manager.dart` (discovery on the /24 with `GET /hello`, token in the keychain), `ui/devices_page.dart`,
  `ui/device_lists_page.dart` and `ui/list_settings_page.dart` (the same pages are "Manage" for the playlists of this
  device, with `RemoteLists.call`). Comparison of the settings by platform: `docs/guide/en/manage-from-another-device.md`.
  Never tested with a real TV.
- ⚠️ Playlist synchronisation: three-way comparison in `library_core/lib/src/list_sync.dart` (pure), round and
  questions in `backend_core/lib/src/list_sync.dart`, playlists in `list_records.dart`, TV side `service/sync.js`. It is driven by whoever
  starts it: the app asks `/api/pull` and writes with `/api/put`, only if linked as an app (`app: true` at `/login`).
- ⚠️ Management from another device: page `tv/remote/` served on port 8755 by the LG TV (`service/remote.js`,
  `view.js`, `lcn.js`) and by the app, on computers too (`remote_lists.dart`; `remote_view.dart` and `lcn.dart` in
  `backend_core`), and by the server on `/lists/`. Same protocol, to be kept equal. LCN numbers in `data/lcn/`, one file per country, regenerated from the sources with `tools/lcn/feed.py` (see `data/lcn/README.md`).

## 3. Decisions taken (do not reopen them without a reason)
| Subject | Decision | Why |
|---|---|---|
| Playlists | **Originals never modified**; separate sources, union only by choice | User request: filters, hidden entries and unions are reversible rules |
| Interface | **Flutter** | A single codebase for desktop, Android/TV, iOS |
| Player | **libmpv** through media_kit | The most capable engine; HW decoding everywhere |
| Logic language | **Dart**, packages in `packages/` | Reused by app **and** server |
| Server | Dart, headless, Docker/LXC, **optional** | Runs on Proxmox or a NAS; the apps work without it too |
| WorldLiveTV | **Separate Python sidecar** that resolves `plugin://` | Their playlists have no direct URLs |
| Licence | GPL-3.0-or-later | Consistent with libmpv and wltvhelper (GPL) |
| Editor | Byte-for-byte round trip, surgical edits | "Smart, robust, resistant to novelties" |
| Order | Always the playlist's; others only on request | Many players scramble it |
| Failover | Only between variants **of the same channel** (equal `tvg-id` or user confirmation) | Never end up on a different channel |
| Variants | Grouped by normalised name **only in the view**; nodes per group, not global | Convenience without risks |
| Platform priority | Desktop → Android/Android TV/Fire OS → iOS | Apple TV **postponed**; Vega OS to be evaluated |
| LG TV | Web app with an internal Node service, not Flutter; the server is optional (user request) | LG's Flutter starts from webOS 26. A page on the TV cannot read other sites (CORS) nor choose the headers: the service can |
| DRM | Second engine (Shaka Player) with only the **official** modules of the system or the browser; **never circumvent** the protections, never record | Legality; no Google licence to ask for, because we do not distribute the module |
| YouTube and Twitch | Only the official embedded player, with nothing in front, or the official app and page; **never** extract the stream (yt-dlp, streamlink) nor go through the app's VPN | The rules of the two services require it: the repository must not give anyone grounds for complaint |
| Every source inside the program | YouTube and Twitch too, with their official players; outside only as the last resort, saying why (user's rule of 01/01/2027) | Leaving Palinsestra is awkward, above all on a TV |
| VPN | OpenVPN and WireGuard **in user space** behind a local proxy, only for what is chosen; it connects on request; blocking when it drops is optional and off by default (user request) | No administrator nor driver; the configuration belongs to the user, we do not provide VPN services |
| Data | Everything under `PALINSESTRA_DATA_DIR` (bind mount), DB on local disk, WAL only where safe | Backup = copy the project folder |
| Inspiration | Other players and OpenATV: **ideas only** | The program must be original |

## 4. Fixed rules
- **Unassailable repository** (user request of 29/12): no data, binaries, logos, lists or texts of others without a written
  permission or a licence that allows it; names of real channels only as an indication, never invitations to get around blocks or protections.
- **History rewritten on 29/12/2026** (user's choice: other people's binaries, old LCN numbers and analyses of the players removed) and on
  **31/12/2026** (commit messages translated to English). Commits from before are no longer valid: an old copy is never merged into `main`,
  it is realigned (`git fetch` and `git reset --keep origin/main`).
- **Never** the user's real first or last name in code, commits, files or metadata.
- Commit author: `Claude <noreply@anthropic.com>`; messages in English; co-author trailer.
- Every source file: `SPDX-License-Identifier: GPL-3.0-or-later`.
- **English** for comments, documentation, TODO, test names, tool output, identifiers and commits (user request of 31/12/2026).
  READMEs and guides are in **English first, with Italian beside** (user request of 1/1/2027): `README.md`, `docs/guide/en/` and `docs/guide/README.md`
  in English; `README.it.md`, `docs/guide/*.md` and `docs/guide/README.it.md` in Italian. Italian guide addresses do not move.
- **Texts the user reads: always in English and Italian**, written together where they are used; how: `docs/ARCHITECTURE.md`, "Languages".
- **README always up to date** (user request): at every completed feature `README.md` (English) and `README.it.md` (Italian)
  are updated together, state included, in the same commit as the feature.
- **Excellent, accessible interface** (user request): every screen must be polished and good-looking
  and follow the accessibility rules (WCAG 2.2 AA: contrast, labels for screen readers, scalable
  text, large targets, visible focus, keyboard and remote control). Details in `TODO.md`.
- **Uncommon sources and VPN** (user request, for all the platforms of the release): playlists also from
  Drive/Dropbox/OneDrive links, WebDAV, FTP/SFTP, HTTP(S) etc., and an integrated VPN. Details in `TODO.md`.
- **File names valid on Windows everywhere** (user request): every name that depends on variable data goes
  through `safeFileName` and is created with `createFreeFile` (`packages/storage_core`), on any system. Forbidden
  characters are replaced by themselves: a name must never make a write fail or give an error.
- After every commit, push to `main` (an automatic check of the environment requires it).

## 5. How the user works (method preferences)
- Often asks **to note first and program later**: if they say "segna" (note it down) or "no codice" (no code), only
  `TODO.md`/documentation is updated, **without** writing code.
- Wants sources for the information verified on the web and to be told what is uncertain.
- Saving credits: one session per topic, short outputs, no useless exploration.

## 6. Environment and tools
- Cloud environment **"palinsestra"**: the start script installs Dart in `/opt/dart-sdk` and downloads the dependencies.
  If Dart is missing: `tools/bootstrap.sh`.
- Verification: **only** `tools/check.sh [package]` (format + analysis + tests, one line if all is ok).
  Locally it fixes the formatting by itself; with `CI=true` (GitHub Actions) it fails instead.
- Native dependencies in `third_party/` (see its README), sources included and other people's binaries **only downloaded**: SQLite 3.55.0 compiled from source
  by the build hook of `sqlite3` (`source: source` in the `pubspec.yaml` files; needs a C compiler), mimalloc and libmpv
  for Windows/macOS/iOS/Android with sha256 in `deps.tsv`. `tools/deps.sh verify|fetch|install <platform>`.
- **Versions not obsolete** (user request): `tools/versions.py` says whether the Flutter, Dart and Go of the scripts are the latest
  stable ones; `tools/versions.py update` changes them everywhere. Then `pub upgrade` in the packages and all the checks.
- Flutter: `tools/bootstrap.sh --flutter` (3.50.4 in `/opt/flutter`); verify the app with `tools/check.sh app`.
  Linux build: `libgtk-3-dev libmpv-dev libsecret-1-dev`; mimalloc comes from `third_party/` (here GitHub's download of it is blocked).

## 7. Recommended next steps (in order)
1. Derived playlists and editor (design in `docs/ARCHITECTURE.md`, phases in `TODO.md`): all 4 phases
   done (children, editor, bulk and validator, raw view/guide/versions/export), plus the finishing touches
   (`#KODIPROP` before `#EXTINF` tied to the channel that follows, quick fixes, shortcuts, export
   of the originals). Note: the versions
   of the history (28/12, everywhere: see ARCHITECTURE) contain the addresses like the child itself; the
   "Updates" do not. Manual tests on Windows/macOS/Linux (and TV with the remote control) of manager, import, duplicates, guide,
   full screen and favourites. The manager must be planned **for mobile and TV too**.
2. Fix what emerges from the user's tests on Windows and with real channels ("Tests only the user can do" in
   `TODO.md`). First public release: 0.10.1 (beta), 02/01/2027, tag on b4160dc; `install/get.sh` and `get.ps1`
   install its packages, `install/app.sh` and `app.ps1` compile the latest code. From the next release `install/server.sh` does the same for the server
   (ARCHITECTURE, "Updates of the server"). Releases are published by the user from the site.
3. Then: Android TV on an environment that can reach the Android tools, profiles.

## 8. Map of the documents
| File | What it is for |
|---|---|
| `CLAUDE.md` | Short rules loaded automatically at every turn |
| `docs/guide/` | Guides, in English (`en/`) and Italian, for those who use app and server (to be updated together with the features), with screenshots. Start from `en/roadmap.md`; one guide per TV (`en/lg-tv.md`, `en/android-tv.md`, `en/fire-tv.md`), `en/connect-everything.md`. Both languages change in the same commit; then `python3 tools/check_links.py` |
| `install/` | Optional install scripts: app (Linux, macOS, Windows), server (Docker, systemd, LXC container on Proxmox). Messages in Italian and English (user request): `info "italiano" "english"`, see `comune.sh`. Folders and files created: always English names (user request). Server scripts: automatic by default, guided with `--wizard` (`wizard.sh`, and `proxmox-wizard.sh` for Proxmox) |
| `site/` | Page that composes the server's command or `docker-compose.yml`; `tools/test_site.js` compares it with the scripts |
| `docs/MASTER.md` | This document: context and decisions |
| `TODO.md` | Full working list, by area |
| `docs/ARCHITECTURE.md` | Component diagram and technical principles |
| `docs/ROADMAP.md` | Phases of the project |
| `docs/DATA_AND_BACKUP.md` | Data folders, Docker/bind mount, SQLite on a NAS, backups |
| `docs/LEGAL_NOTES.md` | What the project does not provide, trademarks, data sources, removal requests |

## 9. Prompt to start a new session
To be copied as the first message (or just write `/avvio`):

> Let's work on Palinsestra. Read `docs/MASTER.md` and the open items of `TODO.md` that concern
> **[TOPIC]**. Summarise the state in a few lines and propose a short plan. Do not write code
> until I tell you.
