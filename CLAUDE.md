# Palinsestra – instructions for Claude

Cross-platform IPTV player (legal sources only): Flutter + libmpv, XMLTV EPG, lossless M3U editor,
WorldLiveTV/Kodi compatibility through a sidecar. Reply to the user in **Italian**.

## Strict rules
- **Never** the user's real first or last name in code, commits, files or metadata.
  Copyright: `Palinsestra contributors`. Commit author: `Claude <noreply@anthropic.com>`.
- Every source file starts with `SPDX-License-Identifier: GPL-3.0-or-later` (the project's licence).
- **Everything in English** (user request, 31/12/2026): comments, technical documentation, TODO, test names, tool output
  and commit messages. READMEs and guides: English first
  (`README.md`, `docs/guide/en/`), Italian beside (`README.it.md`, `docs/guide/*.md`); change both together, then `tools/check_links.py`.
- Texts the user reads: always both languages together, `tr('Open', 'Apri')` in Dart and Go, `T('Open', 'Apri')` in JavaScript;
  in HTML the text is Italian and its English goes in the dictionary of the page's first script. Details: `docs/ARCHITECTURE.md`, "Languages".
- Original program: from other players only UX ideas, never copied code, artwork, names or layouts.

## Saving credits (important)
- Setup: `tools/bootstrap.sh` (idempotent, downloads nothing again if already present).
- Verification: **only** `tools/check.sh [package]`: format + analyze + test, one line of output if all is well.
  Do not run verbose `dart test`, nor separate commands for format/analyze.
- Read only the files you need (use `grep`/`sed -n`); do not reread `LICENSE` or files just written.
- Do not use subagents, extensive web searches or screenshots unless asked.
- Context and decisions: `docs/MASTER.md` (command `/avvio [topic]`). State of the work: `TODO.md`
  (update them when you complete something). Do not duplicate information here.
- If the user says "segna" (note it down) or "no codice" (no code): update only TODO/documentation, without writing code.

## Structure
- `packages/m3u_core/`: M3U parser. Invariants: `parse(bytes).toBytes() == bytes` (there is a fuzz test);
  surgical edits (only the touched token changes); unknown attributes/directives never lost.
- `packages/epg_core/`: streaming XMLTV (xml/xml.gz) + SQLite.
- `packages/library_core/`: channel library (sources, tree, variants, order, safe failover) + SQLite database.
- `packages/backend_core/`: services and databases in an isolate (`Backend`), without Flutter: shared by app and server.
  Also playlist management from outside, device discovery and synchronisation.
- `packages/storage_core/`: data folder (`PALINSESTRA_*_DIR` variables), opening SQLite, backup. Databases are
  **always** opened with `openDatabase`, never directly with `sqlite3.open`.
- `packages/stream_core/`: stream relay, recorder and rules, shared by app and server.
- `app/`: Flutter (media_kit/libmpv): desktop, plus the `android/` and `ios/` projects (never compiled in the cloud).
- `server/`: optional server (Dart, Docker/LXC) that reuses the packages: API, unified playlist/guide,
  stream relay. `web/` holds the pages for watching (`/`) and managing (`/admin`): after every change `dart tools/embed_tv.dart`.
  Details in `server/README.md`; verify with `tools/check.sh server`.
- `tv/`: LG TV, HTML/JS only. `ui/` is the interface, the server's too; `remote/` the page for managing playlists from outside,
  the Android app's too, and `several.js`, the checkboxes shared with the server's pages (after every change, in `data/lcn/` too, `dart tools/embed_tv.dart`);
  `webos/` the app with its Node service (syntax from Node 12). Verify with `tools/check.sh tv server`.
- `vpn/`: Go, VPN component (OpenVPN, WireGuard) of app, server and LG TV (separate process, local proxy); verify with
  `tools/check.sh vpn`.
- `sidecar/wltv_resolver/`: Python, resolves `plugin://plugin.video.wltvhelper/...` (the WorldLiveTV
  playlists have no direct URLs). Separate process.
- `install/`: scripts that install, update and remove app and server; what is on `main` is what everybody runs. Verify with
  `tools/check.sh install` (fake system: full disk, interruptions, no network), for Windows too if PowerShell 7 is there.
- `site/index.html`: the page that composes the server commands (GitHub Pages, published only by hand). Every option matches a
  parameter of the scripts in `install/`, with the same rules: changing one means changing the other.
  `site/tv/` is the small page to open on the TV to download the app. Verify: `node tools/test_site.js`.
- `third_party/`: native dependencies: SQLite and mimalloc included, libmpv and ANGLE downloaded from their original sites (never in the repository); `tools/deps.sh`.
- Details: `docs/ARCHITECTURE.md`.

## Git
- Branch `main`. Small commits, messages in English.
- `.gitattributes`: `.m3u`/`.m3u8` files are `-text` (the fixtures must stay identical byte for byte).
