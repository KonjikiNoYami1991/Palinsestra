# TODO

Detailed working list. The vision by phases is in [`docs/ROADMAP.md`](docs/ROADMAP.md).
Legend: `[ ]` to do · `[~]` in progress · `[x]` done.

## Tests only the user can do (December 2026)
- [x] Real Windows: `install/app.ps1` compiles and installs, the app starts and works
- [ ] Windows: single command pasted into the Command Prompt and into PowerShell (fixed on 28/12, never tested on real Windows)
- [ ] Windows: `-Update`, update from the app, recordings
- [ ] Updaters in plain sight (31/12, user request): **Updates** button in the app's bar with version, steps and outcome
      (tested only in the tests); on the server **Administration › Updates** with **Update now** through `palinsestra-update.path`
      (tested with a real systemd in a Debian container, 1/1/2027; still to do on the Proxmox at home) and, with Docker, the command to
      copy (image built and updated on x64); LG TV and Android show only the version and how to update
- [ ] Real channels: watching, pause, short and long recording, WorldLiveTV
- [x] Real Mac (macOS 27.3): `install/app.sh` compiles, the app starts, real channels of a free list and a direct 4K stream
- [ ] Mac: `--update`, update from the app, recordings, VPN, DRM channels · Android/Android TV: compiled, never started · iPhone: never compiled
- [ ] A real protected channel (Widevine or PlayReady) on Windows
- [ ] VPN on Android or Fire TV, on the LG TV (0.6.0) and in the server: file from the phone, **Test**, a group through the VPN
- [ ] VPN: a real `.ovpn` file, on Windows (import, **Test**, a group through the VPN, a channel outside it, disconnection by itself)
- [ ] Windows: tiles, "always on top", automatic audio output with 5.1/7.1 speakers, Dolby and DTS to an AV receiver
- [ ] Mac: tiles and "always on top" · Tiles with a real provider that limits connections
- [x] Proxmox at home: container created with the automatic command
- [ ] Proxmox at home: `--wizard`, update, recordings on a NAS, a backup and a restore
- [x] GitHub Pages active: https://konjikinoyami1991.github.io/Palinsestra/ (after every change to `site/` the `site` workflow is started by hand)
- [x] Page: "TVs and phones" (Fire TV, Android TV, LG TV, phones, browsers of other TVs) and `site/tv/` to open with Downloader (user
      request). It asks GitHub whether the release files are there: while they are missing it says so, then the links appear by themselves
- [x] After 0.10.1: README, guides and command page start from the ready-made packages (the app is the page's first target)
- [x] Ready-made server in the releases, x64 and ARM64, and commands that use it instead of compiling (user request, 02/01/2027): tried on GitHub's
      runners (Linux and Docker) and with a simulated Proxmox. [ ] On a real Proxmox and on an ARM NAS
- [ ] Next release (not before): apply the patch with README, guides and command page (server commands from the release, no more Python to install),
      kept by the release thread in the project files (`next-release/docs.patch`); add the two server archives to the files and to `SHA256SUMS.txt`
- [ ] Android, written in January 2027 and never tried on a device: Home and return (YouTube on a TV, catch-up, corner channels,
      multiview), **Exit Palinsestra** and reopening, a call, music from another app, headphones unplugged, `udp://` on Wi-Fi. Multiview
      does not ask for the sound yet: its tiles cannot be paused
- [ ] Test the "TVs and phones" page on a real Fire TV and Android TV, then mention it in the TV guides
- [ ] `/installa` of the server and the app: with recent Chrome every phone declares "Android 10; K", so Android 8 and 9 are offered the
      wrong file ("Choose the version yourself" remains)
- [ ] Gestures, brightness and small window on a phone; detached windows on two real screens; real proxy

## Hunt for defects in the app (user request, 02/01/2027)
- [x] The whole app and the VPN component read and tried with big playlists, slow or silent networks and disks, closures half way: the commits
      of 02/01/2027 say one by one what was wrong. Tried for real on Linux in the cloud; Android only compiled
- [ ] `parental.json` damaged: the app says so, but what was blocked is open until the PIN is set again. Locking everything would be safer, and
      nobody could open the app without a server: the user decides
- [ ] Updates window of the ready-made packages: compare the installed version with the latest published one, and say when there is a new one
- [ ] Mac: open an `.m3u` from the Finder (on Windows and Linux it works)
- [ ] Multiview on Android: ask for the sound like the single player (its tiles cannot be paused)
- [ ] YouTube and Twitch: a pause pressed inside their player is not seen by the app
- [ ] The notice of a reminder cannot be reached with Tab on a computer (the mouse, the remote control and the screen reader reach it)
- [ ] Catch-up that the provider cuts without having said its length: shown as finished instead of interrupted
- [ ] Server, page for installing on a TV: **Cancel**, as in the app (`TvInstaller.cancel()` is ready)

## Installing without USB sticks (user request: "a simple system to install palinsestra without using USB sticks")
- [x] "Install on a TV" in the app and the server: Android TV, Fire TV, LG TV; QR code for phones and Downloader
- [ ] Test on real devices: Google TV with code, Fire TV Stick 4K Max, LG TV, QR from a phone; turning debugging off on Fire OS
- [x] Rai 4K on the LG TV: HLG declared always (`tv/webos/service/hlg.js`), confirmed on the real TV with 0.9.5; the same in the
      server (`stream_core/hlg.dart`), tested with fake streams only
- [ ] New APKs, so that a phone can hand its own copy to the TV
- [ ] Stores (LG, Amazon, Google) and public download: the user's choices, analysis in `docs/DISTRIBUTION.md`
- [ ] Maybe: new-version notice in the Android app, taken from the home server

## Version history (user request: "Google Drive style, across the whole suite, especially the editor")
- [x] Database v12, editor, playlist settings, order; app, server, management page, LG TV (details in
      ARCHITECTURE). The old saved versions are imported by themselves
- [ ] User's test: desktop app, real LG TV, phone
- [ ] Maybe: bin for removed playlists; name of the server user who made the change

## Polished, accessible interface (user request: "the interface must be excellent and good-looking, it must follow the accessibility rules")
Applies to **every** screen, new or already done (derived playlists included).
- [~] Look: consistent theme (light/dark), careful spacing and typographic hierarchy, clear empty/loading/error
      states, sober animations. Done: single theme in `app/lib/src/ui/theme.dart` (standard density, marked focus),
      page transitions off with "reduce motion", light/dark/system choice in Settings. Missing:
      refinement of spacing and empty states. Done too the narrow layout: below 1000 px the groups go into a
      drawer, below 700 px (phone) the video is above and the channels below
- [~] Accessibility (reference WCAG 2.2 AA): contrast of at least 4.5:1 for text (3:1 for large text and icons),
      `Semantics` labels/tooltips for every icon and button, text scalable up to 200% without cuts,
      touch targets ≥ 48×48 dp, focus always visible, full navigation with keyboard and remote control,
      information never conveyed by colour alone. Done: common focus ring (`focus_ring.dart`), letters G/F
      inactive while typing, CH+/CH- and Back of the remote control, reordering with arrows (2.5.7), volume with a
      label, controls on the video with a dark background, state of the programmes in the guide by voice too.
      Arrows ←/→/↑/↓ between the cells of the guide (time scrolls by itself when the next programme is out of view).
      Missing: icons (3:1) not covered by the automatic tests
- [x] Review of the existing screens (channel list, guide, manager, player) and automatic tests
      (`app/test/accessibility_test.dart`: targets, labels, contrast in dark and light theme, text at 200%,
      keyboard/remote control), Editor tab included

## Case ignored (user request: "make everything as case-insensitive as possible")
- [x] `tvg-id` ↔ EPG guide: programmes looked up in lower case (EPG database v4, migrates the existing data)
- [x] Already case-insensitive: `tvg-id` in the library (variants, failover, duplicates, comparison), keys of the names
      of channels and groups (`NameNormalizer`), automatic rules, host in URL comparisons
- [x] Checked: channel and guide search (accents too), filters and import preview (group
      keys), favourites (keys), matching by name in the EPG coverage, XMLTV reader (`channel` in
      lower case), coverage search. Extended: `url-tvg`/`x-tvg-url` with any case and duplicate
      guides recognised with scheme/host ignoring case, HLS tags in the health check
      (`#extinf`), playlist groups by name, order of the EPG sources (`COLLATE NOCASE`).
      Never change the bytes of the original: only the comparisons become case-insensitive
- [ ] To do: WorldLiveTV sidecar (still empty); `#KODIPROP`/`#EXTVLCOPT` keys to be evaluated (left as they are
      so as not to change the behaviour towards Kodi)

## Inspiration (inspiration only!)
Palinsestra is an **original** program. From other players only the user-experience **ideas**
are studied, never their implementation.
- [ ] For every idea adopted: a solution **of our own** and, where possible, a better one
- [ ] Forbidden to copy: code, icons, artwork, logos, names, texts, colour combinations, identical layouts
- [ ] Visual identity of its own: logo, palette, typography and animations of Palinsestra

## Infrastructure
- [x] **Fixed rule**: update the README as we go, both `README.md` (eng) and `README.it.md` (ita), at every
      completed feature (user request). Catch-up done (state, manager Phases 1–2, EPG coverage,
      full disclaimer in English too, DRM note)
- [x] Repo, README (Italian and English), GPL-3.0-or-later licence
- [x] `tools/bootstrap.sh` (Dart SDK + dependencies) and `tools/check.sh` (format + analyze + test with minimal output)
- [x] CI on GitHub Actions (`.github/workflows/check.yml`): `tools/check.sh` (since 28/12 started by hand only, so as not to flood with emails), changed packages only (all if `tools/` or the workflow change); with `CI=true` a wrong format makes it fail
- [x] Add the Flutter SDK to `bootstrap.sh` when `app/` is born (`tools/bootstrap.sh --flutter`)
- [x] Trials of the install scripts when things go wrong (02/01/2027, `tools/test_install.sh`): full disk, interruptions, connection that drops,
      files in use, leftovers; Linux, Docker, Proxmox, Mac and Windows with a fake system. [ ] On a real Proxmox after these changes
- [x] Native dependencies in `third_party/` (SQLite 3.55.0 compiled from source, mimalloc) with sha256 in `deps.tsv` and
      `tools/deps.sh` (verify/fetch/install). Since 29/12 other people's binaries (libmpv, ANGLE) are downloaded from their original sites
- [~] Android: connect `tools/deps.sh install android` to Gradle when `app/android/` is born; publish as
      an app bundle or `--split-per-abi` (libmpv for 4 architectures, ~23 MB compressed)
      The connection is done (`app/android/settings.gradle.kts`) and tested by compiling the two APKs
- [ ] macOS/iOS: test on a real Mac `tools/deps.sh install macos|ios` + build without network

## Guides and installation (user request: "nice guides to put on github" and optional scripts)
- [x] Guides for those who use app, server and WorldLiveTV, with real screenshots and invented channels (`docs/guide/`)
- [x] Optional scripts (`install/`): app on Linux tested from scratch, with update and removal (Ubuntu 24.04);
      server with systemd likewise; server with Docker built, updated and rolled back on x64 (1/1/2027)
- [x] Robustness round before the first release (1/1/2027): damaged databases repaired, full disk, abrupt stops during a recording,
      network drops, a server update that does not start goes back by itself with its data. ARM64 image never built
- [x] All guides and READMEs in English (main version) and Italian, command page and scripts that link the guide in the chosen
      language (user request of 01/01/2027); links checked by `tools/check_links.py`. Screenshots in English in `docs/guide/en/images/`
- [x] First public release, 0.10.1 beta (02/01/2027), with terminal commands for the ready-made packages (`install/get.sh`, `get.ps1`). After every
      release run the `install` workflow by hand, without numbers: it tries the commands on the published files
- [x] Last Italian words in the English app ("derivata", "disattivata" in the playlist manager, "automatica" and "mai" in the
      history, DRM messages, two lines of the licence notices): on main after 0.10.1, in the next version
- [x] Texts of the English interface that had stayed in Italian: dates of the guide, languages of the tracks, Xtream Codes window, main user,
      a few labels, licence notices, "User name" in the server's page
- [x] A single command to download, install and update (README and guides), without a GitHub account (public repository)
- [x] No confirmations in the scripts, except to uninstall (user request)
- [x] Bilingual scripts, Italian and English (user request): system language, `--lang` to force it, parameters in English
- [x] Updater in the app (user request): automatic check, one click, local compilation, replacement on
      closing. Really tested on Linux
- [ ] Updater of the server: from the web page it cannot (it runs without privileges); a nightly timer is possible, but it must
      avoid the recordings in progress
- [x] Up-to-date versions (user request): `tools/versions.py` checks and updates Flutter, Dart and Go with the sha256s.
      31/12: pub packages, Go modules and workflow actions. Held back on purpose: `test_api` and `material_color_utilities`
      (pinned by Flutter), `cross_file` (file_selector), gVisor (wireguard-go), Gradle, AGP and Kotlin (the highest this
      Flutter declares to support), mimalloc and libmpv (media_kit; the Windows one is chosen by us)
- [x] Installation without scary messages (user request): the steps on screen, the rest in `install.log`; in case
      of error the useful lines. Functions `work`/`fail` in `install/comune.sh`, `Invoke-Quiet`/`Stop-Failed` in `app.ps1`
- [~] Android: `tools/android.sh` compiles the two APKs, `standard` (Android 10+) and `legacy` (8.0+). Compiled and signed
      on 28/12/2026 in the cloud (it needs an environment that can reach `dl.google.com`); never started on a device
- [ ] Android `legacy`: test on a real device whether `hwdec=mediacodec` (zero-copy) works, and whether 128 MB of pause are enough
- [ ] Test: `install/app.sh` on Fedora and Arch; server on ARM
- [x] LXC container creator for Proxmox VE and guides for those starting from scratch, mount points and backups (user request):
      `install/proxmox-lxc.sh`, `docs/guide/proxmox.md`, `server-da-zero.md`, `mount-point.md`, `backup.md`
- [x] Docker without volumes: only normal folders; `server-docker.sh` copies the data of an old volume (user request)
- [x] `server-linux.sh`: `--port`, `--recordings`, `--worldlivetv`
- [x] Page that composes commands and `docker-compose.yml` (`site/`), guided installation `--wizard` for Proxmox, Linux and Docker,
      folders and files with English names, old names migrated (user requests)
- [x] Folders and physical disks attached to the LXC, with a path of choice inside the container (user request): `--mount`, `--unmount` and
      `--list-disks` in `proxmox-lxc.sh`, rows in the page; `--backups` and `--playlists` for Linux and Docker
- [x] Page of the commands: export and import the choices of every target to a versioned JSON file (user request)
- [ ] Test with a real USB disk and NAS: so far only emulated USB disks in a virtual Proxmox
- [x] macOS: with the sandbox of the release version check playlists from a path, snapshots and the WorldLiveTV sidecar
      Solved by removing the sandbox (the app is distributed outside the App Store); the test on a real Mac remains
- [x] App: separate EPG guides, from link or file (`app/lib/src/ui/guides_dialog.dart`)
- [x] Full path and guides with the remote control alone (user request): `percorso.md`, `collegare-tutto.md`, `android-tv.md`,
      `fire-tv.md`, LG TV key by key. Menus of Fire TV and Android TV taken from the documentation, never seen on a device
- [x] App: linking to the server with a six-digit code (`ServerPairing`), like the LG TV, so as not to type the token with the
      remote control. Automatic tests; never tested on a TV
- [x] Guides reread for those starting from scratch (user request: "take nothing for granted"): `parole.md` with words and "how it is
      done", "it worked if" in the steps, WorldLiveTV from a freshly installed program to the first channel
- [x] WorldLiveTV without links: lists and groups are ticked in "Add playlist › WorldLiveTV" and in the server page
      (list and address come from the component). Never tested with the real service
- [x] WorldLiveTV: playlist from the feed that can be reopened and changed ("WorldLiveTV lists and groups…"); on the Mac Python is prepared by
      `install/app.sh` inside the app (never tested on a Mac)
- [ ] WorldLiveTV inside the Android app (user's choice): Python embedded with Chaquopy, component in the same process.
      Compiled (APK from about 45 to 64 MB), licences and versions pinned; **never started on a device**; app 0.1.0+7
- [x] WorldLiveTV tested with the real service from a home network (29/12): 11 lists equal to Kodi 21, 13 channels out of 17 answer
- [x] WorldLiveTV really played (31/12, from Linux, non-Italian network): Tv2000 in the app, La7 with the real Widevine licence in Chrome's page
- [ ] From the user's server no WorldLiveTV channel starts (from the Mac it does): maybe the component is missing, waiting for the outcome
- [x] WorldLiveTV: the resolved address is not reused after its expiry (Rai gave 403)
- [x] Pluto did not start with the libmpv included for Windows (January 2024): it rereads the empty subtitles without getting to the video.
      Tested mpv-dev-x86_64-20261108-git-55d3feb45c: 13 channels out of 13. Adopted on 31/12; the test in the app
      with a real graphics card is missing (to go back: `third_party/README.md`)
- [x] HLS live streams recognised with recent libmpv versions too, which declare them as videos with a duration (`LiveEdge`)
- [x] Channels on YouTube and Twitch, from WorldLiveTV and from any playlist: official player (see "YouTube and Twitch")
- [x] Channels marked with where they come from (user's request of 01/01/2027): YouTube or Twitch, and the playlist if there are several
- [ ] WorldLiveTV: empty `manifest` for some HLS behind a redirect
- [~] WorldLiveTV inside the LG TV app (user request, 01/01/2027): Python, `requests` and the sidecar are in the ipk (0.8.6); lists and groups are
      ticked from the remote control or the phone. On the real TV: Rai, Tv8, Nove, Real Time and, protected, La7, Canale 5, TwentySeven
- [ ] Ready download of APK and ipk: without it, whoever has only a TV must compile on a computer (user's choice)
- [ ] Guides in English

## m3u_core (M3U parser)
- [x] Byte-for-byte round trip (BOM, CRLF/LF/CR, Latin-1, no final newline) + fuzz test
- [x] Tolerant attributes (double/single/missing/unclosed quotes, stuck together, commas)
- [x] `#EXTGRP`, `#KODIPROP`, `#EXTVLCOPT`, `url|Header=...` headers, `plugin://`
- [x] Surgical edits: attributes, title, group, URL, KODIPROP/EXTVLCOPT, header
- [x] Adding, removing, moving channels; orphan lines
- [x] UTF-16 decoding (BOM `FF FE` / `FE FF`, even number of bytes): readable and always identical byte for byte,
      with unpaired surrogates too; without a BOM or with odd bytes the Latin-1 fallback remains
- [x] Editing the `#EXTINF` duration (`entry.duration = '3600'`/`null`: only that token changes)
- [x] Parsing in streaming/isolate for very large playlists (>100k channels) + benchmark
      (`packages/m3u_core/benchmark/parse_benchmark.dart`: 200,000 channels, 33 MB → read ~0.55 s, fields ~0.6 s,
      rewrite ~0.3 s in JIT in the cloud environment; the app already reads in the databases' isolate, so
      streaming is not needed for now. To be redone if real playlists exceed a million entries)
- [x] Joining playlists (merge) with deduplication by `tvg-id`/URL (`mergeDocuments`: by address by default,
      `tvg-id` only by choice because it joins the HD/SD variants; EPG guides gathered; channels copied line by line).
      In the app the union remains that of the child playlists; this one serves the server and the tools
- [x] Export: standard M3U, M3U for Kodi (IPTV Simple), JSON, CSV (`exportDocument`; choice of format in the app's
      "Export" window, always without credentials by default; CSV with formulas neutralised)
- [ ] Real anonymised fixtures in `test/fixtures/` (protected by `.gitattributes -text`)

## epg_core (XMLTV guide)
- [x] Streaming SAX reader for `.xml` and `.xml.gz` (decompression on the fly)
- [x] Gzip detection from the magic bytes (not from the extension)
- [x] Saving to SQLite with indexes (channel, start/end time); atomic import per source
- [x] Conditional update with ETag / If-Modified-Since (`EpgUpdater`; download to a temporary file,
      then atomic import)
- [x] `tvg-shift` and time zones handled (times in UTC; `shift` applied in the queries)
- [x] Several EPG sources with priorities: the best wins, the others only fill the free slots
- [x] Playlist and guide spell the ids differently (`rai1` / `Rai 1` / `Rai1.it`): `GuideIds`, same rule in the TV app
      (`tv/webos/service/guide.js`); channels repeated in different case count once; 8 days of past kept (all of yesterday,
      catch-up); logos from the guide for channels without their own (EPG database v5: sources are read again)
- [x] Guides compressed with xz (`xz.dart`, `tv/webos/service/xz.js`): read in pieces, dictionary at most 64 MB (16 on the TV),
      limits against files made to fill memory; channels also found by the name the guide shows, if only one has it
- [x] WorldLiveTV add-on: installed version with hotfix, last check and outcome, “Update now”, “Go back to the previous version”
      (user's request of 01/01/2027) in app, server and LG TV, from the phone too. Tried with the real add-on on TV service and server
      page; never on a real TV, Android, Windows or Mac
- [x] WorldLiveTV playlists bring their own guides (user's request of 01/01/2027; `wltvGuides`, `playlistGuides`, `GUIDES` in
      `tv/webos/service/wltv.js`): the add-on's own, by epg-guide.com (5 downloads an hour), then Rytec's for Italy for the
      gaps. DTT list: 67 channels of 157 with real programmes (60 with Rytec alone). On the LG TV what was read is kept (`guide_cache.js`): no
      download at every start. Stale in the first guide on that day: K2, Frisbee, La7 Cinema, Sportitalia. Never on real devices
- [x] Fake programmes («EPG non disponibile») discarded, in eight languages, before choosing which guide wins
      (`isPlaceholderTitle`, `placeholder` in `guide.js`, same cases; EPG database v7): they were 384 channels of 514 in
      epg-guide.com's file
- [x] Logos for every list (user's request of 01/01/2027): the list's, the guide's, then the iptv-org database, tried in order
      (`LogoCollection`, `tv/webos/service/logo_collection.js`, same cases). Only addresses, matched within the channel's
      country; in doubt the initials. DTT list: 141 of 157 with a logo that opens (10 from the list alone)
- [x] Guides chosen by country from all the lists of EPGImport (`backend_core/guide_sources.dart`,
      `tv/webos/service/guide_sources.js`, same rules): lists read from their GitHub repository when the choice is opened (no
      licence there: never copy them here), check that each guide answers, spare servers kept with the guide
      (`EpgFeed.mirrors`, EPG database v6). In app, server, phone page and LG TV. Never tried on real devices
- [x] Several guides removed together, with "select all" and one confirmation (app, server, phone page, LG TV); a guide removed
      while it is being downloaded no longer comes back
- [x] The same for recordings, playlists and groups (user's request of 01/01/2027), with one mechanism per interface:
      `tv/remote/several.js` (server and phone pages), `openSeveral` in `tv/ui/extra.js` (TV), `several_dialog.dart` (app).
      "Select all" leaves out recordings under way or scheduled. Groups: `show` with `keys`, announced by `several` in the state
- [ ] Say in the guide when a source has stopped updating (seen on 31/12/2026: a guide two days old, today empty)
- [x] Scheduling of the updates (`EpgScheduler`: interval per source, new attempt with a
      growing wait, "update now", cleanup of old programmes; configuration in `EpgStore.saveFeed`)
- [x] Sources from a local file: reimport when the file changes on disk (`EpgUpdater.importFile`)
- [x] In the app: connect `EpgScheduler.resolve` to the keychain (library_core's `CredentialVault`) for
      EPG URLs with credentials (e.g. `xmltv.php?username=…`), and the playlists' `url-tvg` to the EPG sources
- [x] Tests with files of hundreds of MB (60 MB always, 250 MB with `-t pesante`): limited memory
- [ ] Option to keep a truncated XMLTV (today the import is cancelled and the previous version stays)
- [x] In the app: `EpgStore` in a separate isolate (the `sqlite3` API is synchronous) (see "App (Flutter)")
- [x] Search in the programmes (FTS5) for the channel/programme search
      Done without FTS5 (`findProgrammes` in backend_core): app with Ctrl+F in the guide, server with `GET /v1/search`

## Derived playlists and editor
Design decided with the user: see `docs/ARCHITECTURE.md`, "Derived playlists (logical copies) and editor".
- [x] **Phase 1, families:** "derived" source type (own M3U document + origin per entry),
      several parents, no cycles; creation from one or more parents (everything or chosen groups/channels);
      synchronisation "follow the parents" (field by field, your edits win, conflicts reported) or
      "frozen copy"; new channels per link (include/ignore/to be approved); cascading updates in
      order (parents before children); tree manager (children indented under every parent, "also from: …",
      Family tab); removing a source with children: per child, remove the channels or keep them as an independent
      copy; "Join with…" replaced, existing unions converted into children (database v10).
      Done: `derived.dart` engine (three-way merge, entries found again by title or address, gone ones marked,
      a parent never loaded = gone), scheduler (parents loaded even if off for the children that are on,
      "Update from the parents now"), EPG guides of the parents without duplicates, Family tab, dialogs
- [x] Leftovers of Phase 1: choice of the channels on creation with "You choose (to be approved)" and approval
      by group or all together; old union code removed (`source_merge` table dropped in
      v10, database, rules, builder); conflict resolved with the parent's value ("Use the parent", only the
      contested fields); Family tab tested at phone width too (tests)
- [ ] Manual tests of Phase 1 on phone and TV with the remote control (no device here)
- [x] **Phase 2, editor:** "Editor" tab of the children (originals show "Create a child to
      edit it"): case-insensitive search (name, group, `tvg-id`, address), filters all/conflicts/gone/
      added by you and by group, edit dialog (full screen on the phone) with name, address, group,
      `tvg-*` and the other attributes, the parent's value and "use the parent" on conflicts; add/duplicate/delete,
      up/down with the buttons; unlimited undo/redo for the session with the name of the action
      (`library_core/editor.dart`, `EditHistory` in the background process). Remaining: manual test on phone and TV
- [x] **Phase 3, bulk and validator:** choice boxes and "Choose the visible ones"; the bulk button acts
      on the chosen ones or, without a choice, on the visible ones: group, name prefix (remove/add, ignoring case),
      find and replace (name, group, address, `tvg-*`; expressions with `$1`; name and address never empty),
      HTTP headers as `#EXTVLCOPT` (User-Agent, Referer, remove), delete with confirmation; everything can be undone, and
      edits that change nothing do not enter "Undo". Validator ("Problems" filter, written and not
      only coloured): duplicates (same stream), `tvg-id` the guide does not know (only with a guide loaded),
      invalid addresses, `#KODIPROP`/`#EXTVLCOPT` before `#EXTINF` (they stay loose lines in front of the
      channel), lines without a channel; the messages cut everything after `?` (no credentials)
      (`library_core/bulk.dart`). Remaining: manual test on phone and TV
- [x] **Phase 4:** "Tools" menu of the Editor (`library_core/raw.dart`, `epg_match.dart`, `editor_tools.dart`):
      **raw view** (M3U text editable full screen; entries that are identical or have the same unambiguous
      stream keep following the parent, the others become independent; can be undone); **match to the guide**
      (by name, approximate too with pairs of letters; never names with different numbers; the certain ones already ticked,
      bulk confirmation; writes the `tvg-id` into the child); **saved versions** (replaced by the history,
      see "Version history"); **export**
      (without credentials by default: user:password@, parameters like `username`/`password`/`token`, Xtream
      paths and `|Cookie=` headers become `xxx`; "Include the credentials" only on request, with a warning;
      "Copy the text" or a file: "Save as…" with `file_selector` on desktop, the system window on Android,
      the `esportazioni` folder of the data on iOS). The Editor's bar now scrolls away with the list (more room on the phone).
      Remaining: manual test on phone and TV; "Save as" on iOS
- [x] **Finishing touches of the Editor:** the M3U parser ties a `#KODIPROP`/`#EXTVLCOPT` written before `#EXTINF` to the
      channel that follows (before it stayed a loose line; round trip unchanged); quick fixes in the
      "Problems" filter: "Remove the duplicates" (the first stays) and "Properties after #EXTINF" (moves the lines, text
      identical), both can be undone and are kept on the parent's updates; keyboard shortcuts
      (Ctrl/Cmd+Z undo, Ctrl+Y or Ctrl+Shift+Z redo, Ctrl+F search, Del deletes the chosen ones with confirmation;
      in text fields the fields are in charge), written in the tooltips; "Export a copy" for the
      original playlists too; "Close" button in the export window

## Playlist sources
- [x] Input from **local files and/or remote links**, freely mixed in the same library
- [x] Every source has: type (file/URL), name, enabled yes/no, priority, update interval
- [x] Files: reread when they change on disk; URLs: download with cache, ETag and fallback to the last valid copy
      (`PlaylistLoader`: HTML pages and empty responses never replace the good copy)
- [x] Update scheduler (`RefreshScheduler`): periodic checks, "update now", new attempts
      with a growing wait, events only when the library really changes
- [~] **Uncommon sources, on all the platforms of the release** (user request): besides files and
      HTTP(S), playlists from **Google Drive, Dropbox, OneDrive** share links (automatic conversion to the
      direct download link), **WebDAV** (Nextcloud/ownCloud too), **FTP/FTPS, SFTP**, **SMB/NFS**
      shares and the like. Same guarantees as today: cache and last valid copy, conditional update
      where the protocol allows it (date/size for FTP/SFTP/WebDAV), credentials only in the keychain,
      never in error messages. They apply to EPG guides too
      Done Drive/Dropbox/OneDrive/Nextcloud links, WebDAV (`webdav://`, `webdavs://` = http/https), FTP and FTPS
      (`storage_core/ftp.dart`), for guides too; SMB/NFS as a mounted folder. SFTP is missing
- [x] **JSON and XML lists** (user request, 28/12): XSPF, JSPF, W3U, iptv-org's `streams.json`, Palinsestra's JSON and generic
      lists become M3U on loading (`library_core/foreign_list.dart`, on the LG TV `service/foreign.js`, same cases in
      `library_core/test/foreign_lists.json`). W3U linked lists are not followed. Tested for real only with `streams.json`; never with real XSPF or W3U
- [x] **Kind of list chosen when adding** (user request): M3U link, Xtream Codes, file, FTP/WebDAV, Palinsestra server,
      each with its own fields; `get.php` link recognised and offered as Xtream Codes
- [x] **Xtream Codes** (`library_core/xtream.dart`): saved as a link to `player_api.php` with the placeholders; the loader
      reads categories and live channels and makes an M3U playlist of them with guide (`xmltv.php`) and catch-up (`xc`, server time).
      It works for the Palinsestra server too, by adding the `player_api.php` link. Tested only with a fake server
- [x] **Xtream films and series** (user request): catalogue with categories, posters, search and sorting, detail pages,
      seasons and episodes, resume, watched, "My list", N key. Tested with a fake server and 100 thousand titles
- [ ] Xtream Codes: dedicated fields in the server page; a title in several
      categories appears only in the first; next episode automatically (by choice)
- [x] **Google Drive, Dropbox, OneDrive** share links converted by themselves into the direct download link
      when adding or editing a playlist (`directDownloadUrl` in library_core)
- [x] Unified view of all the sources, with the origin of every channel always tracked
      _Model, SQLite database (`LibraryStore`) and reading (`PlaylistLoader`) in `packages/library_core`;
      the interface is missing._
- [x] **Partial import**: at the first import (box "Choose groups and channels", on by default)
      and on request later (icon in the playlist list) groups and channels are chosen, with a tree and counts.
      The choice is a rule (`SourceFilter`, database v3), not a copy: it is reapplied at every update;
      new groups that appear later: "Import" or "Ignore" per source. Until a choice is made nothing gets in
- [x] The same choice from the server's pages, when adding and later, with the type of list (user request of 1/1/2027);
      [x] on the LG TV with its own playlists, from the remote control and the phone
      [x] in the app from "Manage" (Android TV) and when it adds a playlist to another device
- [x] **Duplicates while importing**: the preview marks every entry as new, already present (same address
      or `tvg-id`) or similar (same normalised name, to be checked); "Skip the channels already present"
- [x] **Duplicates already imported**: "Duplicate cleanup" page (same address; same `tvg-id` in several groups;
      similar name only as a suggestion). Actions: hide (with undo), keep separate, "Hidden" list
      with "Show again". Never join or hide in bulk channels that are only similar
- [x] **Playlists separate by default** (user request): every source keeps its own groups and channels
      (top-level folder with its name when there is more than one playlist); the union is a choice per
      source ("Join with…" / "Separate" in the manager), visible and reversible. Database v4
- [x] **Originals intact** (user request): playlists are never modified; partial import,
      hidden entries and unions are rules on top of the originals (written in ARCHITECTURE). Byte-for-byte tests for
      files (`controllers_test`) and links (`loader_test`, cache included)
- [ ] Duplicate cleanup: "keep as a variant" (confirmed union between groups/sources) after the separation
      by source; search in the preview tree for very large playlists
- [ ] **Playlist manager** — Phase 1 **done** (page with list and tabs, joining/separating,
      priority with buttons, settings, sister lists when adding and in the detail with "New version",
      comparison between two playlists; two columns on a wide screen, list → detail on the phone). To be tested
      by hand on a TV with the remote control. Phase 2 **done**: tabs "Rules" (hide groups/channels, rename groups,
      move channels; contains/is/regular expression; in order, with up/down, switch and preview of the matching
      groups; "Copy/Paste rules" through the clipboard, JSON `palinsestra-regole`) and "History"
      (updates with new/removed/changed links/moved, from the light summary of the entries with a fingerprint of
      the URL, no credentials nor copies of the playlist; versions of the choices saved before every edit,
      "Restore" that can be undone). Library database v5. Phase 3 remains (user request: "clever and so full of features as to be impressive"):
      dedicated page that gathers order and priority of the sources, state and updates, choice of groups
      and channels, duplicates, union per source and hidden entries. Before writing code: propose to the user
      a plan with the list of the features and let them choose. **Chosen plan, Phase 1**: playlists separate by default
      with "Join with…" per source, originals verified, page with the tabs (Overview, Contents, Duplicates,
      Hidden, Settings), "sister" lists, comparison between two playlists. Phase 2: what changed at every
      update, automatic rules (hide/rename/move), undo and history of the choices.
      Phase 3 (by choice): EPG coverage **done** ("Guide" tab: share with a guide, states with guide/expiring/
      over/unknown id/without id, suggestions by name, "match the safe suggestions", search among the channels
      of the guide; manual matches only for the guide, never for failover, in the history and exportable), stream health **done** ("Health" tab: only by hand, one at a time by default
      with a pause, gentle check that does not download the stream, states ok/slow/denied/not found/server error/
      timeout/unreachable/not a stream/empty playlist/to be resolved; filters, recheck, hide the
      channels with problems for at least 3 checks with undo; results saved without URLs), adaptive update **done** (for links with an interval, on by
      default and can be turned off: it learns whether the playlist really changes, interval from ¼ to 4× the chosen one, between
      30 min and 7 days; it respects Cache-Control max-age/Expires; the same bytes downloaded again do not count as
      news; errors do not make it forget; "Next check" in Overview), statistics **done** ("Statistics" tab: entries in total/in the
      library/excluded, groups from the largest with how many entries remain, quality written in the name SD/HD/Full HD/4K,
      live/films/series/radio, shares with tvg-id/logo/number/catch-up, HTTPS/HTTP/plugin, different servers
      (only the number), repeated addresses, own headers, declared DRM, health summary),
      source profiles **done** (sets of active playlists, e.g. "Home"/"Sport": menu in the main bar and
      in the manager, apply with undo, save the active ones, rename, update, delete with undo; the active
      profile is recognised from the playlists that are on, never saved apart; a profile with no playlists left does not
      switch everything off). **Phase 3 complete.** Switching a playlist on or off now applies right away (before, at the next round).
      **The manager must be there on mobile and TV too** (user request): one-column layout on the
      phone (list → detail), full navigation with the remote control on TV (visible focus, no
      mandatory dragging: priority with up/down buttons too, no actions only on hover)
- [~] Automatic rules: preview for channels too (today only for groups), rules shared by all the
      playlists, export to file besides the clipboard
      Done: "Save to file…" and "Open from file…" (JSON `palinsestra-regole`, on desktop) besides the clipboard
- [x] Show in the playlist list the sources "waiting for a choice": a press opens the choice
- [ ] Union per source with criteria of choice (only `tvg-id`, only address, groups with the same name too):
      today the union does everything together
- [x] **README: disclaimer** (user request): Palinsestra is only a player, it provides no
      content nor playlists, it is to be used only with legal sources and whoever uses it answers for what they play.
      Advise a legal review for a text with legal value

## "Smart" channel list (tree)
- [x] Quick choice of the groups to import (user request): search, "Only these", invert, branch, range with
      Shift (`import_selection.dart`); range with Shift in the children's editor too
- [x] No duplicates in a row: the variants of the same channel (same `tvg-id`, or normalised name
      like `Rai 1` / `Rai 1 HD` / `RAI 1 FHD`) become **a single node** with the variants as children
- [x] Visible variants (user request): the number next to the channel opens them below, with name and playlist; one click and
      that one is watched
- [x] Groups and channels columns can be hidden (user request): « at the top of the column, keys B and C
- [x] Tree only if necessary: a node with a single child stays flat
- [x] Hierarchical groups from separators in the group names (`Italia | Sport`, `Italia/Sport`) → `Italia › Sport`
- [x] Groups with the same name coming from different sources are joined
- [x] Preferred variant per channel (quality, source, priority) + failover to the next (see "Safe failover")
- [x] Editable grouping rules and a manual "separate" for false positives

## Safe failover (never to a different channel!)
- [x] Failover goes **only** between variants of the **same channel**: same `tvg-id`, or grouping
      confirmed by the user. Merely "fuzzy" similarities of the name are not enough
- [x] Never confuse similar but different channels: `+1`/timeshift, regional ones (`Rai 3` vs `Rai 3 TGR …`),
      local/foreign versions, "HD" channels with a different schedule
- [x] If all the variants go down: it stays on the channel with a clear message and new attempts, **never automatic zapping**
      (wait 5 s, 10 s, 20 s… up to 2 min, from the preferred variant; "Try again now"; reset when it works again)
- [x] Visible indicator of the variant in use and of when the failover happened ("source · 2/3 · fallback at 21:03")
- [x] Possibility to exclude a variant from failover

## Sorting (respects the playlist!)
- [x] Default: **original order of the playlist**, both for groups and for channels (order of first appearance).
      Never reorder automatically, unlike many players
- [x] Groups joined from different sources: position = priority of the source, then first appearance
- [x] Variants of a channel: in the order in which they appear, except for a preferred variant chosen by the user
- [x] Alternative sortings **only on request**: alphabetical (ignoring case and accents, natural numbers),
      by channel number (`tvg-chno`, those without it at the end), custom (`sortChannels`, "Sort" menu
      above the list; it applies to search and favourites too; with a sorting active no "Edit order").
      Remembered from one start to the next in the preferences
- [x] Custom order saved and stable after the update of the playlist too
      (new channels are inserted near their original "neighbours", not at the end at random)
- [x] Dragging in the interface for the order of the channels: "Edit order" mode (only on request) in
      groups without subgroups and in the favourites lists, "Playlist order" button to go back to the original
- [~] Custom order of the **groups** (database and interface) and of the channels in groups with subgroups.
      Groups done: right click or long press › "Move up/down", "Playlist order" (per level; new
      groups at the end), saved in `settings.json`. Channels in groups with subgroups are missing
- [x] Stable sorting: on equal criteria the playlist order is kept
- [x] **"All" of every playlist in LCN order** (user request) on app, Android TV, LG TV and server: rule in `all_channels.dart` and
      `everyChannel` (`view.js`). Without a chosen country the playlist numbers apply. Never tested on real devices
- [~] **LCN sorting** by country and region (user request), only if chosen. Done: tables in `data/lcn/` (Italy with
      19 areas, France with overseas, United States, Hong Kong; on 29/12 the countries whose source does not allow reuse were removed), regenerated from the
      official sources with `tools/lcn/feed.py`; choice in two steps (country, then national or region) equal in app, server, LG
      TV and page; channels without a number at the end with the label "Without an LCN number", never with the number of a namesake; downloaded from `main`; choice per list from the
      management page, on LG TV and Android. Missing: the same choice in the app's interface, other countries (only with verifiable
      sources: in Spain no official numbering is known), other platforms (satellite, cable), manual matching
- [ ] **Priority for mixed lists** (user request): with channels of different countries or sources in the same
      list, clear and editable rules on who wins: order of the countries (e.g. Italy first, then Switzerland),
      conflicting numbers (same LCN in two countries → second country moved to a block of its own, e.g. +1000 or
      after the last number), channels without an LCN at the end in their original order, source priority as a
      tie-breaker. All reversible and shown in a preview before applying it

## Favourites
- [x] Favourites per channel (the node, not the single variant): they survive the updates of the playlists
- [x] Several favourites lists (e.g. "Sport", "News") with a custom order
- [x] Stable recognition of the channel between updates: `tvg-id`, then normalised name + source
- [x] Favourites in a dedicated section above the groups: create, rename, delete lists; star on every channel
      (menu with boxes if there is more than one list); channels that disappeared are kept and shown again if they reappear
- [x] Quick access from the keyboard: `Ctrl+D` channel being watched in/out of the favourites (open list or the first,
      created if missing), `Ctrl+1`…`Ctrl+9` opens list N, `Ctrl+0` all channels
- [x] Quick access from the remote control (Android TV) and configurable keys (quick menu, channel menu)

## Channel search
- [x] Instant search as you type, tolerant of case, accents, spaces and typos (`ChannelSearch` in
      library_core: words in any order, one wrong letter from 4 letters, two from 8; the most similar first)
- [x] Searches name, `tvg-name`, group, channel number and (optional) current/future EPG programmes. Done name,
      `tvg-name`, group and number; programmes missing (needs FTS5 in the EPG database)
      Programmes are searched from the guide (Ctrl+F)
- [x] Filters: source, favourites, only channels with a guide (the group is the one open on the left)
- [x] "Only working ones" filter (needs the health state of the channels, PR 2)
      "Without those broken at the last check"
- [x] Results as in the tree, without duplicates (a channel with several variants is a single row)
- [x] Recent searches (those from which a channel was watched, 8 at most), with a button to clear them
- [x] Typing the channel number from remote control/keyboard (digits and keypad, Enter not to wait;
      `tvg-chno` in the view and then in the whole library, otherwise the position in the list)
- [x] Numbers given by the user (user request): channel menu, or in bulk from the "Sort" menu for the list in view;
      they win over those of the playlist, which does not change. Xtream Codes: the provider's number (`num`) arrives too
- [ ] Parental control: with many groups they are still blocked one at a time

## Playlist menu
- [ ] List of sources with state (last update, no. of channels, errors), add/edit/duplicate/delete
- [ ] Update now (one or all), enable/disable, reorder by priority
      (logic ready: `RefreshScheduler.refreshNow`, `LibraryStore.saveSource`/`setSourceOrder`; the interface is missing)
- [ ] Preview before the import (channels, groups, declared EPGs) and diagnosis of network/format errors
- [ ] Open in the editor, export, associate EPG

## Playlist credentials
- [x] Credentials per source: user/password (HTTP Basic or placeholder in the URL), token (Bearer),
      custom headers, User-Agent (`SourceCredentials` in library_core, used by `PlaylistLoader`)
- [x] Saved **only** in the system keychain (Keychain, Credential Manager, Secret Service, Keystore):
      never in clear on disk, in the logs or in exported playlists
      (`KeychainVault` in `app/` with `flutter_secure_storage`; `location` saved with
      `{{username}}`/`{{password}}` placeholders. On Linux an active Secret Service is needed (GNOME Keyring/KWallet):
      if it is missing, a notice in the interface and credentials in memory only, never files in clear.
      To be tested on a real Mac: classic Keychain, without the `keychain-access-groups` entitlement)
- [x] Server: read-only `SecretsFileVault` (`PALINSESTRA_SECRETS_FILE`, e.g. Docker secret).
      Note: Compose secrets without Swarm are files in clear on the host (see `docs/DATA_AND_BACKUP.md`)
- [x] Credentials in the URL (`user:pass@host`, query parameters): detected and masked in the interface
      (done `extractCredentials` to remove them on entry, `redactUrl` and masking of the secret
      values in the Xtream paths `/live/user/password/` too in errors; in the manager the origin is always shown
      with `redactUrl`); in the add dialog a notice while typing (credentials recognised, share
      link) with the address as it will be saved
- [x] 401/403 handled by asking for new credentials: in the manager, "Credentials…" button for links
      (highlighted with 401/403 or missing placeholders), user name, password and token only in the keychain (the
      password never goes back to the interface: it is replaced), then the playlist is downloaded again
- [x] Credentials for the links of the single channels (e.g. Xtream paths in the streams) when exporting a playlist: removed by
      default, it says how many channels have them and you choose; public CDN links (`/live/ch-c5/…`) are no longer touched
- [x] **Export a playlist as it is seen** (order, groups, numbers, hidden ones) from menu, manager, right click,
      settings and web page (`/api/export`; `documentAsSeen`). On Android you choose where to save. To be tested on a
      real phone; on iOS it stays in the `esportazioni` folder of the data

## Integrated VPN (user request, on all the platforms of the release)
- [x] **OpenVPN and WireGuard on desktop**: import from file or text, several configurations together, connection on request and
      disconnection 30 seconds after the last use, keys in the keychain. In user space, without an administrator (`vpn/`,
      `app/lib/src/vpn.dart`; see `docs/ARCHITECTURE.md`)
- [x] Choice by playlist, group and channel, with exclusions (`NetworkRoutes`, `RouteTarget`); optional blocking if it drops
- [x] **Only where it is needed** (user request of 31/12): channels outside the VPN no longer reuse its connections; one-step choice from
      channel, group and player, several channels together, marks in the lists, who is using it and why, immediate disconnection.
      Tried in the browser with a test OpenVPN server; never on a real TV, Android or a real VPN service
- [ ] Import from a QR code; logos through their channel's VPN; one-time codes (2FA) of OpenVPN
- [x] Android, Android TV and Fire TV, LG TV and server (user request of 28/12), without `VpnService`: same component, choice from
      remote control, phone and linked apps. Never tested on Android nor with a real VPN service
- [ ] iOS/tvOS with Network Extension (a paid Apple extension)
- [x] Block by country (user request of 25/12, supersedes the old "never for geographic blocks"): it looks by itself for the VPN of the
      channel's country and remembers it, off by default and with a notice since 29/12 (`packages/backend_core/lib/src/country_rescue.dart`). Never to get around DRM, subscriptions or licences
- [ ] The same for recordings and detached windows (today they use what the main player found)

## Settings menu
- [~] General and **per-user** settings (user request), in the app and in the server. Done: app with users managed from
      Settings and quick change in the bar (`app/lib/src/settings.dart`; general = `generalKeys`), server with
      general settings and users with their own addresses from the web page. Missing: favourites, reminders and parental control
      per user (now shared), choice of the user at start, same preferences on several devices through the server (favourites and reminders: done, `device_sync.dart`)
- [~] General: language, light/dark theme, start on the last channel. Done: "Settings" page (gear) in sections, with
      search, next to the video if there is room (`settings_page.dart`; entries in `settings_entries.dart`),
      dark/light/system theme, sorting of the list and action of the timer remembered in `settings.json` in the
      data folder (`app/lib/src/settings.dart`, safe write); "Resume the last channel watched"
      (only the channel key, never the address). Language: English and Italian, the system's (31/12); a choice inside the app is missing
- [x] Player: hardware or software-only decoding, preferred audio and subtitle languages
- [x] Player: buffer (1/5/15/30 s) and preferred quality (data saving = lowest variant in HLS streams)
- [ ] EPG: sources, update frequency, days to keep, time zone/offset
- [x] Recordings: folder, format, margins, minimum free space
      Format: that of the stream (TS or MP4), no choice
- [x] Network: timeout, attempts, proxy, default User-Agent
      `NetworkOptions` in storage_core: HTTP proxy without user name, wait, User-Agent (the home network stays direct)
- [~] Cache: size and cleanup (logos, EPG, playlists)
      Logos: 100 MB at most, cleanup by itself at start. Manual cleanup and the other caches are missing
- [x] Backup/restore of settings, sources, favourites and custom orders (credentials excluded)
      `app/lib/src/backup.dart`, Settings

## Player (robust and complete, not bare)
- [x] Automatic reconnection with backoff + failover to the next variant **of the same channel** (see "Safe failover");
      headers of the channel (`#EXTVLCOPT`, `|` suffix) passed to the player, the source's User-Agent as a base
- [x] Configurable buffer (Settings › Playback)
- [x] Pausing and rewinding live TV (local timeshift)
      In memory (128 MB–4 GB), keys K/J/L/D: `transport_bar.dart`
- [x] Audio and subtitle tracks chosen while watching (button or T key, Subtitles key of the remote control)
- [ ] DVB/teletext subtitles to be tested on real streams, A/V and subtitle synchronisation
- [x] Aspect ratio and zoom/crop: automatic, 16:9, 4:3, fill, stretch (R key)
- [x] Deinterlacing and levelled volume (settings)
- [x] Levelled volume, upmix and direct Dolby/DTS on Windows and macOS: full libmpv instead of media_kit's
      reduced one (`third_party/README.md`). The Windows one tested with Wine, the Mac one only checked: to be
      tested on real computers. On phones and TVs the controls are not shown
- [ ] media_kit and Swift Package Manager: the support is in media_kit's main branch but not on pub.dev (issue 1473). When
      it comes out, update `media_kit_libs_macos_video` and `media_kit_video`; their new libmpv is the reduced one again,
      so it must be replaced with the `encodersgpl` version. Until then do not move to a version of Flutter that
      refuses plugins without SPM
- [x] Channel bar with variant, origin and quality, − and + for channel and variant (Q key), thresholds near the edges;
      list from the left edge (`ui/edge_panel.dart`); collapsible playlists and groups (`closedGroups`, per user);
      right click everywhere (`ui/context_menu.dart`). To be tested on real Windows and Mac
- [x] Single-row bar in miniature and in small windows; duration of the bar in seconds (1-60), with the mouse far away too;
      bar and list from the edge slightly transparent (contrast ≥ 4.5:1 on white too)
- [x] Less sensitive control bar (only at the edges of the video), closable with ✕ or O; technical info in a separate panel (I)
- [x] Really stopping a channel (`.` key or ⏹), without touching the recordings; "Resume" button
- [x] Audio output: automatic, as the original, mono, stereo, 5.1, 7.1 and Dolby/DTS passthrough (`audio_output.dart`)
- [x] Tiles (PiP): 1 main channel + 4 small ones, swapping without reopening the streams, the provider's refusals written in the
      tile (`pip.dart`)
- [x] Real full screen (system window + video only): `F`, `F11`, double click or button on the video; `Esc` exits
- [x] Picture-in-picture, always on top: mini player (P key or button on the video) with a small 16:9
      window above the others, Esc to go back; `palinsestra/window` channel written in the desktop runners (no
      extra plugin). To be tested by hand on Windows and macOS; on Android the system PiP is needed (with `app/android/`)
- [x] Info overlay: current/next EPG, quality, bitrate, codec, buffer (statistics for diagnosis; button and I key)
- [x] Technical info on LG TV, Android TV and phones too: profile, HDR, language, dropped frames, kind of stream, VPN
- [x] "Show link" of the channel everywhere, credentials covered until asked for, local QR code on TVs
      (to be tested on real devices)
- [~] Fast zapping (preloading the next/previous channel), last channel, numbers from keyboard/remote control.
      Done last channel (Backspace, yellow) and numbers; preloading is missing
- [x] Configurable keyboard and remote-control shortcuts
- [x] Screenshot of the video (S key or button on the video): PNG in the Pictures folder, path shown
- [x] Catch-up when the source supports it (`catchup`, `catchup-source`, `catchup-days`,
      `catchup-correction`; modes default, append, shift, Flussonic, Xtream, vod): "Watch again"/"From the start" in the guide,
      "Back to live" on the video, no failover in catch-up
- [~] Catch-up: default values from the `#EXTM3U` header (the function accepts them, but the app does not have the
      header yet: it needs `backend.dart`, PR 2) and `{catchup-id}` from the guide
      Header values done; `{catchup-id}` from the guide is missing
- [x] **DRM-protected content, only in a legitimate way**: see "DRM content"

## Automatic hardware acceleration
- [ ] Automatic detection of the available hardware decoder (mpv `hwdec=auto-safe`):
      NVDEC/D3D11VA (Windows), VideoToolbox (macOS/iOS), VA-API (Linux), MediaCodec (Android)
- [ ] Immediate, silent software fallback if the hardware decoder fails, per single codec
- [x] Indicator in the statistics tile (hardware/software)
- [x] Manual override of the decoding in the settings (automatic hardware / software only)

## Remote control and shortcuts
- [x] Full navigation with arrows/OK/Back (`tv_scope.dart`): to be tested on Fire TV and real boxes
- [x] Long press of OK and ☰ = options; unnamed keys (`KEYCODE_UNKNOWN`) can be assigned (`remoteKey`)
- [x] On Android the volume keys stay with the system
- [~] Media keys, channel numbers, CH+/CH−, Info, Guide, Red/Green/Yellow/Blue, gamepad. Done: numbers,
      CH+/CH−, ⏭/⏮, ⏯ (stops or resumes), ⏹, Guide, Info, red favourites, green guide, yellow last channel, blue
      shortcuts, zoom = full screen. The gamepad is missing
- [x] Keyboard shortcuts for everything (zapping, volume, audio, subtitles, quality, record, favourites, search)
- [x] Customisable mapping with conflict detection and restoring the defaults (Settings ›
      Shortcuts: press the key to add; a key already in use moves to the new action and it says so)
- [x] Summary of the shortcuts on demand (`?` key)
- [~] Menus with all the functions (`ui/app_menu.dart`, entries in `home_page.dart`; a test checks that every keyboard
      action is there) and system title bar with channel, programme and theme colours (`ui/title_bar.dart`,
      `setTitleBar` in the runners). Tested on Linux; on the Mac it compiles and starts, the rest to be tested; never on Windows.
      On the Mac the green button just enlarges (user request): full screen belongs to the video only

## Multiview
- [x] Several channels at the same time: layouts 2 (side by side), 3, 4 (2×2 grid), 1 large + small ones (V key or
      button in the channel list; the channel being watched goes into the first tile and on exit the one with the audio is resumed)
- [x] Audio on a single tile at a time (the selected one), change with click/key (1…4)/touch
- [x] Enlarging a tile (double click or F) and going back to the grid (Esc); independent zapping per tile
- [~] Limits respected and reported: available hardware decoders, bandwidth, the provider's maximum connections
      (quality reduced automatically in small tiles). Done: notice in the layouts menu and errors
      written in the tile; counting the decoders and the reduced quality are missing
- [x] Safe failover valid for every tile too (every tile has its own player with new attempts)
- [x] Multiview configuration remembered (layout and channels of the tiles, in `settings.json`)

## Programme reminders
- [x] Reminder from the EPG guide on a programme (recurring by title too): "Reminder" and "All episodes"
      in the details of the guide (same channel and title ignoring case, next 7 days, episodes removed by hand not
      put back), list and series in Settings; `app/lib/src/reminders.dart`, `reminders.json`
- [~] Discreet notification before the start (configurable advance) with actions: "Watch", "Record", "Ignore".
      Done: notice at the bottom 1/2/5/10/15 minutes before (Settings › Reminders), read by screen readers, with
      "Watch", "Record" and "Ignore", above every page (`ui/reminder_notice.dart`); system notifications with the app closed are missing
- [x] Option of automatic switch to the channel at the start of the programme (only if chosen by the user: Settings ›
      Reminders; it goes through the parental control PIN if the channel is blocked)
- [x] Manageable list of reminders (Settings, with "remove"); overlaps between reminders of different channels
      reported with a notice
- [x] Conflicts with the recordings (when they exist)
      Notice if another channel is being recorded at the same time
- [x] Reminders updated if the EPG moves the time of the programme (same channel and title, within 3 hours)

## Guide with preview and info bar (inspiration: OpenATV/enigma2)
- [x] **Guide with the channel in a tile** (picture-in-guide): the video goes on in a corner while
      browsing the guide (can be reduced to a button); in the channel list the video is already beside it
- [x] **Info bar on channel change**: dark strip at the bottom with logo, number and name of the channel, current
      programme (title, time, progress) and next one; quality and tracks in the statistics tile and in the tracks menu
- [x] The bar disappears by itself after a few seconds (3/5/10 s or always visible); Info key or touch to call it back
- [ ] Preview of the channel selected in the list before confirming the zapping (optional)

## Automatic recordings from the guide (equivalent of enigma2's AutoTimer, user request)
Only the idea comes from enigma2: names, code, artwork and layout are ours.
- [x] Automatic recording rules: they search the EPG guide by title (exact, contains, starts with,
      regular expression), words in the description, channels or groups, days of the week and time slots
      Regular expressions in linear time (`SafePattern` in `backend_core`): no lookaround, no backreferences
- [x] Every update of the guide reapplies the rules and schedules the recordings (on the server too, 24/7)
- [x] No duplicates: skips episodes already recorded or scheduled (title + subtitle/episode/description,
      by choice), even if broadcast on another channel or repeated
- [x] Margins before/after, folder and file name per rule, limit of recordings to keep
- [x] Conflicts with the other recordings (tuners/the provider's maximum connections): notice and choice
      Automatic choice by priority only with Xtream Codes (the only one that declares its connections); elsewhere the notice
- [x] Preview "what this rule would record" before saving it; list of the recordings created by
      every rule; trial search on the current guide
- [x] Case-insensitive (see "Case ignored"); rules exportable like the playlist rules
- [x] Also: include/exclude filters, reruns by choice, date range, minimum and maximum length, maximum number of recordings
- [x] DRM, YouTube and Twitch channels: refused at once with the reason, skipped by the rules
- [x] Interface on phone and TV too (remote control), like the playlist manager: every option, advanced ones included, from the
      LG TV, the page for watching and the app (the server's rules too); tried in Chromium, never on the real TV
- [ ] Not done: "only switch to the channel" instead of recording, defaults for new rules,
      import of the `autotimer.xml` of an enigma2 receiver (to be proposed)
- Guide: `docs/guide/registrazioni-automatiche.md`

## Recordings: detailed panel (desktop)
- [~] In the Recordings tab, **detailed list of the recordings in progress**: channel, current programme
      from the EPG, expected start/end, recorded duration, file size, estimated space left
      Done channel, times, size, estimated space; the current programme is missing
- [x] **Health of the stream recorded so far**: current and average bitrate, interruptions and reconnections,
      lost segments, continuity errors, timeline with the "gaps" highlighted, coloured state (ok/warning/error)
      `recording_health.dart`; continuity errors only in direct TS streams
- [x] Buttons for every recording: **▶ watch** (while recording too), **⏸ pause**, **⏹ stop**
- [~] Recordings go on when closing the panel or the main window too
      They go on when closing the panel; when closing the window the app asks for confirmation and stops them

## Detachable windows (desktop, multi-screen)
- [x] **Detaching a channel into a separate window**, movable to another screen
      W key or button: `app/lib/src/detached.dart` (a second process connected to the first)
- [x] Every detached window has its own **stream controls** (volume, audio, subtitles, quality, full screen,
      stop, technical info, always on top)
      and a way to **zap** (compact channel list, CH+/CH−, quick search)
- [~] Reattaching to the main window with one click; position and screen remembered
      Reattaching done; remembered position and screen are missing
- [ ] Resource limits shared with multiview (decoders, bandwidth, connections)

## Sleep timer
- [x] Quick durations (15/30/60/90 min, custom 1–720) and **"at the end of the programme"** using the EPG
      (`app/lib/src/sleep_timer.dart`, menu with the moon in the player bar)
- [x] Notice before it expires with "Postpone" / "Cancel" (in the last minute, in the bar, read by screen
      readers); volume that goes down in the last 30 s and goes back to what it was afterwards
- [~] Configurable final action: stop playback or close the app (orderly exit) done; suspending the
      PC/device is missing (needs code for every system)
- [x] Optional "Are you still watching?" after 2/3/4/6 hours without keys or mouse (without an answer within 1 min it stops)
- [x] It never interrupts the recordings in progress

## Parental control
- [x] PIN (saved only as a hash, never in clear) to unlock blocked channels, groups or sources. Done
      (`app/lib/src/parental.dart`, `parental.json`): 4–8 digit PIN as PBKDF2-HMAC-SHA256 with salt (120,000 rounds,
      in an isolate), channels, groups (subgroups too) and whole playlists blocked, window from Settings ›
      Parental control
- [x] Also on the server (which decides: 423 without the PIN), in its pages, on `/tv`, on the LG TV without a server and from the phone
      (01/01/2027). Same rules and PIN record everywhere; the app sends its own with "Block there too…" (`app/lib/src/parental_share.dart`)
- [ ] Sending the blocks to an Android TV; keeping the blocks the same by themselves after the first time
- [ ] Block by EPG classification (XMLTV `<rating>`) when available, and by time slot
- [x] Automatically hide the adult groups (configurable keywords), not just block them: fixed
      whole words (adult, adulti, xxx, 18+, porn, erotic…) plus those added in the window
- [x] Temporary unlock (30 min, 1 hour, 3 hours or until closing), then automatic block (the blocked channel
      being watched stops); "Block now"
- [ ] Profiles (e.g. "Children") with a reduced channel list and settings
- [x] Settings and playlist edits protected by the PIN; PIN recovery provided for: with the blocks active
      Settings and the playlist manager ask for the PIN; recovery = deleting `parental.json` (written in the window)
- [~] Applied everywhere: list, guide, search, multiview, recordings and reminders. Done for list, search,
      guide, favourites, numbers, zapping and resuming at start (filter in `LibraryController`, gate in
      `PlaybackController.gate`); multiview/recordings/reminders when they exist

## Desktop controls: mouse, trackpad, PC remote control
- [x] Mouse: click to select, double click full screen, wheel for the volume, middle button = mute
- [x] Right click (or long press) on the channel = menu: watch, watch a variant, favourites, information
- [x] Mouse: wheel for zapping as an alternative to the volume (Settings › Playback)
- [x] "Record" in the channel menu when there are recordings
- [x] Pointer and overlays that hide by themselves when the mouse is still; overlays that appear on hover
- [ ] Trackpad: two-finger scrolling in the EPG guide (horizontal = time, vertical = channels),
      pinch to zoom/fill the video, two-finger gestures for zapping (configurable)
- [~] Dragging: playlists into the window, channels into the favourites and in the custom order
      Instead of dragging: `.m3u` opened with the app or as an argument (`single_instance.dart`)
- [ ] PC remote controls: MCE/IR (e.g. Flirc), air mouse, small keyboards with media keys, channel numbers
- [x] Every action reachable with mouse, keyboard **or** remote control, without dead ends

## Computers with a touch screen
- [x] Touch mode Automatic / Always / Never (`touch_scope.dart`): 56 dp controls, taller rows, keypad for numbers
      and PIN (`number_pad.dart`), previous/next channel and number in the bar, touch lock on desktop too
- [ ] Test on a real touch screen (Windows and Linux), including the system's on-screen keyboard in text fields

## Gesture controls (mobile)
- [x] Tap: shows/hides the controls; double tap on the left/right = back/forward in the timeshift
- [x] Vertical swipe: left half = brightness, right half = volume
- [x] Horizontal swipe = seeking in the timeshift; two-finger swipe up/down = zapping
- [~] Pinch = zoom/fill; long press = programme info and quick menu
      `touch_gestures.dart`, never tested on a device; the quick menu is missing
- [ ] Swipe from the edge = channel panel / EPG guide without stopping the video
- [~] Gestures that can be customised or turned off, haptic feedback, screen lock against accidental touches
      They can be turned off, short vibration, touch lock in full screen; not customisable
- [~] Automatic/locked rotation, PiP on leaving the app, controls on the lock screen
      Android PiP with the mini player's button, never tested; the rest is missing

## Multi-quality streams (HLS/DASH)
- [x] Data saving (user request, 01/01/2027: slow lines, Android and webOS): off, up to 720p, up to 480p, the lightest; on LG TV, in
      the app and from the phone's page. Lighter version of the channel first, playlists and guides once a day at most, recordings
      untouched. On Android also only on metered networks. Never tried on a real TV or Android device
- [ ] Data saving: the server's browser page (`server/web/player.js`), the app's "Manage the devices" page
- [ ] Modes: automatic (ABR) in the app, fixed quality or bitrate limit
- [ ] Preferences by single channel
- [x] Quality selector in the player, with the real variants of the manifest (resolution, fps, bitrate, codec)
      In the tracks menu (T)
- [ ] Codec preference (e.g. H.264 vs HEVC/AV1 depending on the hardware) and preferred audio language
- [~] Same logic for the channel variants grouped in the tree: with data saving the lighter one (`ChannelNode.lightest`)

## Recordings (separate menu, without disturbing the viewing)
- [x] Separate "Recordings" menu: in progress, scheduled, completed, errors
      `app/lib/src/ui/recordings_page.dart` (H)
- [x] Immediate recording of the channel being watched or of any other, **of several channels together too**
      E, or "Record…" in the channel menu: `app/lib/src/local_recorder.dart`
- [x] Engine separate from the player (copy of the stream without re-encoding): the viewing does not slow down
- [x] Scheduling from the EPG guide (done, on the linked server: `app/lib/src/server_recorder.dart`); with adjustable
      margins; recurrences by title or time slot are missing
      On the computer too and with rules by title and time slot
- [~] Free-space check, bandwidth/connection conflicts, resuming after interruptions of the stream
      Conflicts between connections are missing
- [ ] Quality to record (ABR or fixed), TS/MKV format
- [~] **File names from the EPG** if available (title, episode, channel, date/time), otherwise channel + date/time;
      customisable template (e.g. `{title} - {channel} - {date}`)
      Fixed scheme chosen by the user: `YYYY.mm.DD-HH.mm.SS.mmm-channel-programme`
- [x] Names **always valid for Windows** (on Linux/macOS too, for NAS and shares): no `< > : " / \ | ? *`
      and control characters, no trailing dot/space, no reserved names (`CON`, `PRN`, `AUX`, `NUL`,
      `COM1`–`COM9`, `LPT1`–`LPT9`), path length limit, numbering if the file already exists
- [ ] Discreet notifications (start/end/error) without interrupting the viewing
- [ ] Legal note: record only where allowed (personal use according to local law)

## Interface
- [ ] **Dark theme** as the default (plus a light theme), customisable accent colours
- [ ] Modern and beautiful, but **light**: fast start, smooth scrolling even with tens of thousands of channels
- [ ] **Not invasive**: no popups while watching; overlays that disappear by themselves; discreet notifications
- [ ] Short animations that can be turned off; contrast and sizes readable from the sofa too (TV mode)
- [ ] Adaptive layout: desktop, tablet, phone, TV

## DRM content
How it works: `docs/ARCHITECTURE.md`, "Protected channels (DRM)". Constraint: only authorised playback with the official
modules, **no circumvention of the protections**, no recordings.
- [x] DRM data from playlists (`#KODIPROP`, three forms) and from WorldLiveTV; engine chosen by itself channel by channel
- [x] Windows: WebView2 in the app, falling back to the browser · Linux and macOS: default browser · Android: WebView
- [x] «DRM» / «DRM?» mark next to the channels in app, server and TV (31/12), WorldLiveTV included, without opening them all
- [x] LG TV: keys of the remote control chosen by the viewer (user request, 01/01/2027: "the ok key or some keys associated with various
      functions while watching a channel"): `tv/ui/keys.js`, on the server's `/tv` page too. OK held down = menu of functions and keys
- [x] OK held down opens the menu with the real remote control (user, 01/01/2027, 0.9.3)
- [ ] Still to be tried there: ← and → held down, which coloured and playback keys arrive. On Android TV and Fire TV the coloured and
      playback keys can already be chosen in **Settings › Controls**; OK, arrows and "held down" cannot
- [x] LG TV: audio tracks, subtitles and sleep timer (user request, 01/01/2027), `tv/ui/playback.js`; the server's `/tv` page too. Only
      what the player lists. Picture format impossible: LG says `object-fit` does not apply to video and there is no API
- [ ] On the real LG TV: changing audio on an HLS channel with two languages and on a DASH one, subtitles, end of the timer
- [x] LG TV: protected channels, DASH, FLV and multicast, alone (0.9.0) or with the server (0.9.1)
- [ ] LG TV, on the real one: protected channels through the server (`tunnel.js`, `activityManager`), multicast, FLV
- [~] Test with a real service: Widevine ok on Linux and LG TV; PlayReady never
- [ ] Real Windows: WebView2 tile (position, clicks reaching the app, menus) and whether it contains Widevine
- [ ] Android: test `DrmView.kt` (it compiles); if the WebView limits the quality too much, evaluate Media3
- [~] Mac: La7 and Mediaset inside the window with FairPlay (user request, 02/01/2027), `stream_core/apple_streams.dart`. La7's licence and
      pictures seen on the user's Mac with a test page; the real app, and Mediaset (it answers only in Italy), still to be tried there
- [ ] Mac: RSI with FairPlay, through a Swiss VPN. Discovery, TV2000, Rai and Sky's free channels are clear today: nothing to do
- [ ] FairPlay on iPhone and iPad: the same route, with a view of its own

## YouTube and Twitch
How it works: `docs/ARCHITECTURE.md`, "YouTube and Twitch". Constraint: only official players, never covered, never the stream.
- [x] Links recognised in the app, in the server and on the LG TV; tested on screen on Linux (real
      app, Chromium, the two real services, 29/12)
- [x] The Android part compiles (standard APK, 29/12; never started on a device)
- [ ] Test for real: Windows (WebView2), Android, Android TV and Fire TV (opening the app), LG TV (YouTube app and browser)
- [ ] Mac: player inside the app with WKWebView, instead of the browser
- [ ] iPhone and iPad: open the official app or page
- [x] Server page: YouTube channels inside the page with the official player (user's request of 01/01/2027, tried with TRM h24);
      Twitch only in HTTPS or on localhost
- [x] LG TV, with and without a server: official players inside the app, keys included, and the open stream of the same channel first
      (user's request of 01/01/2027). On the real TV with 0.10.0: keys, list and Back work; YouTube asked to sign in, Twitch stood still
- [x] LG TV: a player that does not start says so and leaves a way out, OK starts it, quicker return from Twitch (real services in
      Chromium only). To be tried on the real TV, with the Twitch app's identifier (`tv.twitch.tv.starshot.lg`) too
- [x] `@name`, `/c/<name>` and `/<name>/live` inside the page when YouTube's public feed leads to a channel called like that (about 1 in 3
      of Free-TV's). The others need the YouTube API (a key)
- [x] YouTube channels chosen by the user, as playlists: live stream and latest videos (user's choice of 02/01/2027). Tried in Chromium with
      real channels and the LG interface; the app only with automatic tests. Not in 0.10.1
- [ ] YouTube asks to sign in on the user's home network (0.10.1 on the real TV, and a page outside Palinsestra too): find out whether it is
      the network. Twitch on the TV starts by itself in 28-38 seconds: the notice now waits a minute
- [ ] Search and subscriptions with the user's own API key: only if asked
- [ ] User's rule (01/01/2027): every source is watched inside the program. Still outside: Android TV and Fire TV (YouTube app), Mac and
      Linux (browser), iPhone and iPad (nothing), and in the app the links with only a name and Twitch's clips
- [x] App linked to a server: a WorldLiveTV channel of the server that leads to YouTube opens with the official player
      (`ServerRefusal`, 01/01/2027; automatic tests only, never tried with the app on screen and a real server)

## Logos
- [ ] Priority: `tvg-logo` → EPG `<icon>` → logo repository
- [x] Disk cache with expiry
      `logo_cache.dart`: 14 days, old copy if the server does not answer
- [~] Generated placeholder (initials + colour)
      Initials done

## App (Flutter)
- [x] `flutter create` in `app/` (Flutter 3.50, Linux/Windows/macOS): skeleton with groups · channels · video,
      info bar with current/next EPG, safe failover, adding/removing playlists, basic shortcuts
- [x] CI: `check.sh app` + Linux/Windows/macOS builds (`.github/workflows/app.yml`; Windows/macOS builds
      never tested locally: check the first run)
- [x] media_kit player (libmpv): licences of the included binaries verified on the binaries themselves: mpv `-Dgpl=false`,
      FFmpeg LGPLv3+, no GPL/nonfree, all compatible with GPL-3.0 (details in `third_party/README.md`)
- [x] Licence notices in the app: "About" (GPL, link to the source and to libmpv's sources) + licence page
      with 47 native components (`app/assets/licenses/`, `app/lib/src/license_data.dart`, checked by a test)
- [x] Release packages: `THIRD_PARTY_NOTICES.txt` next to the executable (`app/tool/notices.dart`, run by the CI
      after the build; only the components of that system + Dart/Flutter licences from `NOTICES.Z`)
- [ ] Notices inside the Android/iOS packages and in the installers too, when there are any
- [ ] Interface in Italian for Flutter's texts too (e.g. "View licenses" in the About window)
- [x] Windows: `d3dcompiler_47.dll` (Microsoft proprietary) excluded from the package, the system's one is used;
      check in CI
- [ ] Windows: test on a real PC that the video starts without `d3dcompiler_47.dll` in the package
- [x] System keychain behind `CredentialVault` (`KeychainVault`; entries go only when a source is removed in the app: no cleanup at start,
      which with another data folder or an older backup deleted good passwords). macOS: one entry for all (`SingleEntryStore`),
      so one permission per build; the migration from separate entries is to be confirmed on the real Mac
- [x] Databases in a separate isolate (`packages/backend_core`, shared with the server): databases, playlist loading, schedulers,
      building the tree and synchronising the `url-tvg` guides run there; the interface receives copies
      (`LibraryUpdate`) and asks for "now/next" in bulk, with a cache until the end of the programme.
      The keychain stays in the main isolate (system plugin) and the isolate uses it through messages
- [ ] Isolate: measure the cost of copying the tree with very large playlists (>100k channels); if needed,
      send only the differences or keep the tree in the isolate and ask for the visible pages
- [ ] Hardware decoding (NVDEC, VideoToolbox, VA-API) (`hwdec=auto-safe` set; to be verified on the three systems)
- [x] Favourites and channel order in the interface (see "Favourites" and "Sorting")
- [ ] Playlist manager (see "Playlist sources") (today: add, update, delete, state/errors)
- [x] Grid EPG guide (`app/lib/src/ui/guide_page.dart`, `G` key or button): channels of the current view
      (group, favourites or search), time horizontally (from 6 hours ago to 7 days ahead), "now" line,
      scrolling by dragging, Shift+wheel, trackpad, arrows, "Now"/±2 hours/next day; click on a
      programme = details and "Watch", click on the channel = tune in. Data in 6-hour blocks from the isolate
      (`GuideData`), one request per block with all the visible channels
- [~] Guide: video in a tile while browsing (see "Guide with preview"), jump to date/time,
      reminder and recording from the programme, full keyboard/remote navigation between the cells
      Jumping to a date of choice is missing
- [x] Guide on the phone: narrow channel column, buttons in a menu; on the TV a dedicated grid (`tv_guide.dart`)
- [ ] Guide: test it by hand with a real guide and many channels (smoothness of the scrolling)
- [~] Android / Android TV, then iOS (note: GPL and the App Store are in conflict)
      `app/android` compiled (never started on a device); `app/ios` written, never compiled

## Desktop: Windows, macOS, Linux
- [ ] **Windows** 10/11 x64 (then ARM64): installer (MSIX or Inno Setup) + portable version; D3D11VA/NVDEC decoding
- [ ] **macOS** 13+ universal (Apple Silicon and Intel): `.dmg`; VideoToolbox decoding;
      signing and notarisation require the Apple developer account (without it: Gatekeeper warning to be passed by hand)
- [ ] **Linux** x64 (then ARM64): AppImage and Flatpak (then `.deb`); X11 and Wayland; VA-API/NVDEC decoding
- [ ] `.m3u`/`.m3u8` file association, dragging playlists into the window, opening from the command line
- [x] Window: native full screen through `media_kit_video` (no extra dependency; `app/lib/src/window.dart`)
- [ ] Full screen: test it by hand on Windows, macOS and Linux; if the user leaves full screen through the system
      the app knows it on macOS and Linux, not yet on Windows
- [ ] Full screen: hide the mouse pointer after a few seconds of inactivity
- [~] Window: always on top, mini player, multi-monitor, remembered position
- [ ] Media keys of the keyboard and integration with the system's media controls
      (Windows SMTC, macOS Now Playing, Linux MPRIS)
- [x] Standby and screensaver inhibited while watching (in multiview too; not with the player
      stopped or in error): `KeepAwake` + `palinsestra/window` channel (GTK `gtk_application_inhibit`, Windows
      `SetThreadExecutionState`, macOS `IOPMAssertion`). To be tested by hand on the three systems
- [x] Linux without a keychain service: the app starts and warns that the credentials last only for the session. The
      crash came from the Flutter engine, which broke the C++ exceptions of the plugins (`runner/CMakeLists.txt`)
- [x] Linux, main desktops (user request): title bar, always on top, screen on (`runner/keep_awake.cc`),
      theme, icon, `.m3u`. Tested the window managers of GNOME, KDE (X11 and Wayland), Xfce, MATE, Cinnamon, Openbox, labwc,
      Sway and i3, without a GPU and without the full desktop around
- [ ] Linux: to be tested full COSMIC, Hyprland, Budgie and LXQt, real KWallet and KeePassXC, installation on Fedora, Arch, openSUSE
- [x] Correct data paths for every OS (AppData, Application Support, XDG)
- [ ] Automatic builds and tests for the three systems in the CI

## LG TV (webOS)
- [x] First version: `/tv` page of the server (`tv_page.dart`) and `tv/webos/` app that opens it; linking code,
      groups, channels, now on, numbers, zapping with the arrows, resuming after an interruption. Tested in Chrome with HLS, MPEG-TS
      and 20,000 fake channels; `.ipk` package created with the LG tools
- [x] App that works without a server (user request): internal service `tv/webos/service/`, M3U and Xtream Codes lists, guide,
      own headers, list sent from the phone with a code. With 100,000 fake channels: about 220 MB of memory on the PC
- [x] Management from another device (user request), on Android too: `tv/remote/` page with code and port 8755, lists,
      groups, order, LCN. Tested in Chromium with 60,000 channels on both; never on a real TV or phone
- [x] **Manager** (user request): the app for computer and phone finds the TVs on the network by itself and manages their lists
      (`device_manager.dart`, "TVs and other devices…"; never tested with a real TV)
- [x] **Synchronisation** (user request) between app and TV, both ways: lists, groups, order, LCN; can be enabled per TV, at the
      first connection the lists are joined, deletions are asked about. Rules in `library_core/list_sync.dart`, `/api/pull`,
      `/api/put`, `/api/order`. Tested between two apps and with the real webOS service (Free-TV); never with a real TV. Favourites are missing
- [x] Marks in the names, like Ⓖ (user request): `library_core/marks.dart` and `service/marks.js`; removed from the name and from the comparisons,
      label "blocked by country", free variants first
- [~] Groups and channels over the video while watching (user request, 1/1/2027): two columns on the left, the video beside, details of
      the highlighted channel; it opens on the group and channel being watched, held arrows go faster. Same on Android TV
      (`tv_browser.dart`). Tested in Chrome with 30,000 channels and 600 groups, never on real TVs
- [x] Grid TV guide (`tv/ui/guide.js`), without coloured keys too; 0 = previous channel. Never tested on the real TV
- [~] "Manage" on the LG TV with the remote control alone (user request): everything `tv/remote/` does, with the same operations
      (`/manage/…` in `service/server.js`, pages in `app/manage.js`). Out: VPN files from a USB stick (LG does not let apps
      read them) and turning synchronisation on, which is in the linked app. With the server, management stays on its page. To be tested on the TV
- [~] All the playlist settings everywhere (user request): interval, User-Agent, login, new groups, guides, rules,
      number and switch of every channel, on LG TV, Android TV, smartphone, computer and page (`settings`, `number`, `rules`,
      `guides` in the protocol). Tested in Chromium and with the tests, never on real TVs or phones. These fields do not enter the synchronisation
- [~] Logos on the LG TV (28/12: imgur refuses the TV's browser, 429): the internal service downloads them (`service/logos.js`), with a
      copy on disk and initials as a fallback: seen on the real TV. Light background under the dark ones (0.6.2, to be tested there). With the server the page still asks the sites for them: missing there
- [x] Interface symbols drawn (`ICONS` in `tv/ui/tv.js`): the TV's fonts do not have them all (☰)
- [~] Management page in a single request: on the TV's Wi-Fi now and then a connection stays silent, even
      those that are not Palinsestra's
- [x] Double channels only once, with the variants, on the LG TV and in the management page too (user request): same
      criteria in the app (`normalize.dart`, `builder.dart`) and on the TV (`service/variants.js`), shared cases in
      `library_core/test/names.json`. Fixed in the app too: non-Latin names became a single channel, and so did different
      channels with the same `tvg-id`. Tested with the Free-TV playlist (2168 entries)
- [x] **Server as manager** (user request): linked devices, edits delivered when a TV is switched back on
      (`server/lib/src/devices.dart`, `lists.dart`; shared parts in `backend_core`). Tested in Docker (normal network) with the
      real webOS service; never with a real TV, Android or LXC. Favourites are missing
- [x] **All the functions** for whoever relies on the server, webOS and Android TV included (user request): recordings and
      rules, favourites, reminders, films and series with resume, catch-up, channel versions (`films.dart`, `viewing.dart`,
      `tv/ui/extra.js`, `server_recordings.dart`). Tested in the browser and in the tests, never on a TV nor with a real Xtream
- [ ] Test on a real TV (65UT80006LA, born with webOS 24): MPEG-TS with the TV's player, numbers, CH+/CH−, start from `file://`
- [x] Without a server (user request, 01/01/2027: "everything"): favourites (from the phone too), reminders, catch-up, search, Xtream films and
      series with resume. Tried in Chromium and with the tests (Node 12 and 22), only with fake sources. Recording impossible in practice:
      LG gives apps no USB, and the service ends with the app; reminders only while the app is open (LG keeps notifications for system apps)
- [x] Hunt for defects (user request, 02/01/2027): slow lists, dropped channels, standby, pages that waited for ever, notices that disappeared
      (`tools/test_tv.js`). With 60,000 channels and a guide of 800,000 programmes, on the PC with Node 12: about 300 MB at the peak
- [ ] On the real LG TV: what `video.audioTracks` says on Rai 1 (`id`, `kind`, `label`, `language`), to name the audio tracks for certain
- [ ] On the real LG TV alone: favourites after switching off, a reminder, catch-up and films of a real Xtream subscription, memory with a large catalogue
- [x] DRM through the server: pieces and licences relayed only to the LG TV app, never recorded (`protected.dart`)

## Android TV and Google TV
- [x] TV launcher requirements: `LEANBACK_LAUNCHER` category, 320×180 banner, `leanback` and `touchscreen`
      declared as not required (same APK for phones, tablets and TVs)
      In the manifest; to be tested on a TV
- [~] "10-foot" interface: list above the video, quick menu and grid guide for the TV (`tv_*.dart`), same size
      on every box. The test on a device is missing; Settings, manager and editor use the desktop pages
- [ ] **Automatic change of the screen frequency** (50/60 Hz) according to the stream: in Italy TV is at 50 fps,
      without adaptation the picture stutters
- [ ] Audio passthrough (AC3/E-AC3/DTS) to soundbars/AV receivers and HDR handling
- [ ] Voice search and Google Assistant: search intents and deep links to the channels
- [ ] Integration with the system (to be evaluated): channels in the system's TV app through the TV Input Framework (TIF),
      "Watch next" / Continue watching in the Google TV home
- [ ] Android TV's native picture-in-picture
- [ ] Requirements for Google Play (if published): up-to-date target SDK, 64 bit, TV app quality checklist
- [ ] Tests on Android TV and Google TV emulators and on a real device (e.g. Chromecast with Google TV)

## Apple TV (tvOS) – ⏸️ POSTPONED (to be reconsidered after the desktop MVP + Android TV)
- [ ] Flutter **does not officially support tvOS**: evaluate the community embedder `flutter-tvos` (fluttertv.dev),
      checking its maturity, the supported Flutter version and the available plugins
- [ ] Player: libmpv on tvOS through MPVKit (LGPL build available, tvOS 17+); verify its stability
- [ ] Interface for the Siri Remote (touch/clickpad, gestures, Menu/Back key), Top Shelf
- [ ] Distribution: the App Store (and TestFlight) conflicts with the GPL → personal installation through Xcode
      (free account: 7-day profile; paid developer account: 1 year)
- [ ] Alternative if Flutter on tvOS is too fragile: minimal native SwiftUI app that reuses the shared logic
- [ ] "Do / postpone" decision after the Android TV MVP

## Fire TV Stick and TV boxes
- [ ] **Fire OS (Android)**: Fire TV Stick 4K Plus / 4K Max and earlier. Same Android TV build, with:
      D-pad only navigation (done: quick menu with ☰ or OK held down),
      no Google services (no Play Services/Firebase), little RAM (1–2 GB) and reduced storage
- [ ] Performance on modest hardware: virtualised lists, EPG on SQLite, MediaCodec decoding, contained cache
- [ ] Distribution: direct APK (installation from unknown sources) and evaluate the Amazon Appstore (verify compatibility with the GPL)
- [ ] **Vega OS** (Linux, not Android): Fire TV Stick HD and 4K Select from 2025–2026. APKs do **not** work,
      sideloading is effectively closed: a separate native Vega app is needed (SDK to be studied). Evaluate if and when
- [ ] Other boxes (see also "Android TV and Google TV"): Nvidia Shield, Chromecast with Google TV, Mi Box, TVs with built-in Google TV
- [ ] Tests on an Android TV emulator and on at least one real Fire OS device

## 🖥️ Palinsestra Server (homelab) ✨
**Optional** component, with its own web pages to watch and to manage it: the apps work on their own too, but with the server
they share everything. Designed to run 24/7 on Proxmox (LXC/VM) or on a NAS with Docker.

**Installation and management**
- [~] Docker image and LXC container on Proxmox (scripts and guides): done. ARM64 and a NAS package are missing
- [x] Configurable data paths (`PALINSESTRA_DATA_DIR`/`_DB_DIR`/`_CACHE_DIR`) for volumes and bind mounts,
      SQLite journal safe on NFS/SMB and hot backup (`storage_core`, see `docs/DATA_AND_BACKUP.md`)
- [x] Image: `PALINSESTRA_DATA_DIR=/data`, non-root user with PUID/PGID, example `docker-compose.yml` with a bind mount
- [x] Hot backup on request (page and API) and scheduled, with rotation of the copies
- [x] Web administration interface (responsive), in sections; [ ] the editor is missing
- [ ] Simple updates, backup/restore of the configuration, logs that can be consulted
- [x] Language: Dart, to **reuse** the packages (`backend_core`: same code for client and server)

**Centralised library**
- [x] Sources (files and links), credentials (kept **only** on the server), EPG downloaded and indexed only once
- [~] Channel tree, variants, orders and EPG matches computed on the server (done); the logo cache is missing
- [x] WorldLiveTV sidecar on the server (separate container): `plugin://` links work on TVs and phones without Python too

**Outputs to any client**
- [x] "Clean" M3U playlist and unified XMLTV generated by the server (for Kodi, VLC and other players too)
- [x] **Stream proxy/relay**: a single connection to the source shared by several clients
      (MPEG-TS and HLS), safe failover on the server side, without re-encoding
- [x] Links of every channel in the administration page (user request): the server's and the original, credentials covered,
      copy; `GET /tv/link` for TVs and apps, original link only with the user's permission (`providerLinks`)
- [x] Catch-up through the server; Xtream films and series with the same API (`/player_api.php`)
- [x] DASH through the server and in its pages, browser and TV (user's request of 01/01/2027): `stream_core/dash.dart`, Shaka Player.
      Missing: recordings, protected channels in the browser (they need HTTPS and the licences through the server)
- [ ] Proxy: udp/rtp/rtsp, connection limit per source
- [x] App: "Link a Palinsestra server" (address and token); only the players' token stays in the app
- [x] The guides declared by the playlists (`url-tvg`) update again by themselves every 3-12 hours (before, only once)
- [x] Page for watching: sleep timer, picture format, full technical information (`server/web/watch.js`, 01/01/2027)
- [x] Clean-up of duplicates and derived playlists in the administration (`server/lib/src/tidy.dart`, `server/web/tidy.js`, 01/01/2027).
      Regional editions and `+1` with the same `tvg-id` or address no longer count as certain duplicates, in the app too
- [ ] Editor in the administration: the engine is in `backend_core` (`editorView`, `editDerived`), but the edits are closures: they need
      a list of operations that can travel as JSON, and a page that holds huge lists. To be decided by the user
- [x] The server also acts as a client (user request): `/` to watch from any browser, `/admin` in sections with search
- [x] Conversion with ffmpeg for browsers, only if needed (AAC audio, H.264 video by the processor, 2 videos together at most)
- [ ] User's test: update the LXC, watch from PC, phone and tablet (Safari and iPhone never tested)
- [ ] Conversion with hardware acceleration (e.g. VA-API on the mini PC's iGPU) and reduced quality for remote connections
- [ ] HDHomeRun tuner emulation to use the channels in Plex/Jellyfin/Emby (to be evaluated)

**24/7 recordings**
- [~] Recordings made by the server directly on the NAS, with all the clients off too. Done: right away or at a set
      time, resuming after drops and restarts, space check before and during, web page and API. From the app's guide too, with margins before and
      after. With rules for series. HLS with separate audio too (tested on
      Windows with two real channels, MPEG-TS and MP4; HLS with plain AES-128 too, as Rai 1:
      user's choice of 01/01/2027, never DRM). The same channel in several playlists: always from the unprotected
      version (user's request of 01/01/2027; matches checked on the real WorldLiveTV and Free-TV lists, no real recording). Live DASH without
      protection too (`dash_reader.dart`; tried from the cloud on four free channels and on the DASH-IF live simulator)
- [x] The clients' recordings panel (▶ ⏸ ⏹, rules) connects to the server; what is wrong with the stream is in the alerts
- [~] Library of the recordings playable from every device (done: "Recordings" group), resuming from the point of interruption

**Synchronisation between devices**
- [~] Shared: favourites, reminders, watched films and resume point (done). Orders, history and settings are missing
- [~] Users with their own addresses, hidden groups and recordings yes/no (done, `server/lib/src/users.dart`);
      parental control enforced by the server (done 01/01/2027); synchronised app preferences are missing
- [ ] Offline operation of the client, realigning when the server is available again

**Network and security**
- [ ] Automatic discovery on the LAN (mDNS/Zeroconf) and pairing with a code or QR
- [~] Token authentication (administration and players) and LAN-only access by default (done); direct HTTPS
- [ ] Access from outside the home recommended through a VPN (WireGuard/Tailscale), **not** by exposing the server on the Internet
- [ ] Limits per client (bandwidth, simultaneous streams), access log

**Monitoring**
- [ ] Dashboard: active streams, connected clients, recordings, CPU/GPU/disk/bandwidth usage, health of the sources
- [x] Notifications: space running out (reckoned on what is scheduled too), recordings failed, incomplete, badly received or at
      risk, playlists and guides that do not work (`v1/alerts`). In the administration page, the page for watching, the TV and the
      app, which shows its own recordings' too. By choice no e-mail and no outside service
- [ ] Exportable metrics (e.g. Prometheus) for those who already have a monitoring system

**Inspiration (ideas only)**: TVHeadend, Threadfin/xTeVe, Dispatcharr, Jellyfin Live TV.

## WorldLiveTV sidecar
- [x] Study `plugin.video.wltvhelper` (GPL-3.0-or-later): every `broadcaster/<name>.py` exposes
      `play(channel)` → `BroadcasterResult` (URL, headers, DRM); link `?play/<broadcaster>/<channel>`
- [x] Local Python service (`sidecar/wltv_resolver`): `plugin://…` → real URL (HTTP on 127.0.0.1 with a token)
- [x] Automatic update of the addon and of the hotfix from the upstream repo (MD5, last valid copy)
- [x] Errors/timeouts handled: worker in a child process, stable error codes, 10-minute cache
- [x] Dart client in `library_core` (`wltv.dart`: `WltvClient`, `WltvSidecar`) and start of the sidecar
      by the app only at the first `plugin://` channel, with failover to the variants if the resolution fails,
      DRM reported without new attempts, responses arrived after a channel change discarded
- [~] Settings: path of Python and of the sidecar from the interface (now variables
      `PALINSESTRA_WLTV_PYTHON` / `PALINSESTRA_WLTV_SIDECAR_DIR` or search next to the executable)
      The check from Settings is done; the path is found by itself or with the variables
- [x] Distribution: sidecar and its own Python with `requests` in the ready-made packages for Windows, macOS and Linux (`tools/python.sh`; user
      request, 02/01/2027, after 0.10.1); the install scripts prepare Python on the computer. [ ] Sidecar in the server image
- [x] Android: inside the app (Chaquopy, Python 3.11), compiled; [ ] never started on a real device
- [x] LG TV: inside the app, with a relocatable Python (python-build-standalone, armv7 gnueabi); [ ] the complete app never started on the TV
- [x] Real test of 29/12/2026 from a home network in Italy: real list and 13 channels out of 17 that answer; [ ] video on screen
- [x] 30/12: guides and all the READMEs realigned (WorldLiveTV on Android and from the server, commands page, state of the tests)

## Known limits
- libmpv does not handle DRM: protected channels use the other engine, see "DRM content".
