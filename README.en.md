<div align="center">

# 📺 Palinsestra

**The director of your channels.**

Cross-platform IPTV player for **legal** playlists: full-featured player, EPG guide, smart editor,
recordings and an optional homelab server.

[🇮🇹 Italiano](README.md) · 🇬🇧 English

</div>

---

<div align="center">

### 📖 [Step-by-step guides](docs/guide/README.md) (in Italian)

[Install the app](docs/guide/installare-app.md) · [First steps](docs/guide/primi-passi.md) ·
[Use the app](docs/guide/usare-app.md) · [Playlists and editor](docs/guide/playlist.md)<br>
[Install the server](docs/guide/installare-server.md) · [Use the server](docs/guide/usare-server.md) ·
[WorldLiveTV](docs/guide/worldlivetv.md) · [Troubleshooting](docs/guide/problemi.md)

[![Palinsestra main window](docs/guide/immagini/principale.webp)](docs/guide/README.md)

</div>

> ⚠️ **Status:** in development, not ready for daily use yet. The core packages (playlists, EPG guide,
> channel library, storage) are complete and tested; the desktop app has been used on Linux with test
> streams, never built on real Windows or macOS machines. Android and iOS have a project that was never built. Progress is tracked in [`TODO.md`](TODO.md) (in Italian).

## ✅ Already working

- **[Palinsestra Server](server/README.md)** (optional) for Docker or LXC: one playlist and one guide for every
  player at home, a single connection per channel, automatic switch between variants of the same channel,
  recordings with disk space checks and automatic rules for series, users with their own groups, web admin page and automatic backups; the app connects with address and token
  and records on the server from its own guide
- **Playlists from files and links**, credentials kept in the system keychain, automatic refresh, originals **never modified**
- **Channel tree** with variants, playlist order respected, favourites and custom order;
  on request, alphabetical view (numbers in natural order) or by channel number
- **XMLTV EPG guide** (even huge `.xml.gz` files), from the playlist or added by hand, with a grid, "now / next" and case-insensitive `tvg-id` matching
- **Partial import** (pick groups and channels) and **duplicate cleanup**, already at import time
- **Playlist manager**, on phones and TVs too:
  - playlists kept separate by default, priority buttons, "sister" lists and comparison
  - **child playlists**: logical copies of one or more playlists to mix as you like, without touching the
    originals (you can always go back to them); they follow their parents field by field while keeping your
    edits, or stay frozen; new channels are added, ignored or wait for your approval (one by one, by group or
    all at once); in a conflict your edit wins, but you can take the parent's value; the manager shows them
    as a tree under each parent, and when you delete a parent you choose which channels leave its children
  - **child playlist editor**: search, filters (conflicts, missing, added by you, group), edit name, URL,
    group and attributes, add/duplicate/delete, up/down buttons (remote-friendly), unlimited undo/redo;
    **bulk edits** (group, prefix, find and replace with optional regular expressions, HTTP headers, delete)
    and a **validator** (duplicates, `tvg-id` unknown to the guide, invalid URLs, misplaced `#KODIPROP`,
    lines without a channel) with **quick fixes** (remove duplicates, put properties back in order); keyboard
    shortcuts (Ctrl+Z/Ctrl+Y, Ctrl+F, Delete); **raw view** of the M3U text, **guide matching** by name with bulk
    confirmation, **saved versions** to restore, **export** as the M3U as it is, M3U for
    common players, M3U for Kodi, JSON or CSV (credentials removed unless you ask to include them), also available for original playlists
  - **automatic rules** (hide, rename, move) re-applied at every refresh, copyable between playlists
  - **history**: what changed at each refresh and earlier versions of your choices, ready to restore
  - **guide coverage**: how many channels have EPG data, which don't and why, with suggested matches
  - **stream health**: a manual, slow check (one channel at a time) that never downloads the stream, with
    clear results and the option to hide channels that have been failing for a while
  - **adaptive refresh**: playlists that change often are checked more often, quiet ones less often, always
    within safe limits and following the server's caching hints
  - **statistics** for each playlist: groups, quality stated in the names, live/movies/series/radio, how many
    channels have a guide id, logo and catch-up, and how much is left in your library after your choices
  - **playlist profiles** (for example "Home" and "Sports"): switch which playlists are active in one click,
    with undo
- **Search** as you type, ignoring accents and case, even with typos, in name, group and number
- Channel number from keyboard or remote, last channel, media keys and the remote's colour keys; shortcut list
  on the `?` key
- True fullscreen and a libmpv-based player, using the playlist's headers (`#EXTVLCOPT`, `|` suffix)
- **Safe failover** between variants of the same channel; if they all fail it stays on the channel and retries by
  itself (growing delay, or "Retry now"), never zapping on its own
- **Parental control**: PIN (stored only as a hash), locked channels, groups and playlists, adult groups hidden (also by your own words), timed unlock
  that locks again by itself
- **Reminders** from the guide, also for every episode of a show: a discreet notice 1 to 15 minutes before with "Watch" and "Dismiss"
- **Users and settings**: everyone has their own preferences (theme, languages, sorting, keys, searches…), while
  computer-related settings are shared; all managed from Settings
- **Settings** with dark, light or system theme, resume the last channel at startup; list sorting and timer
  remembered between launches
- **Sleep timer**: 15/30/60/90 minutes, custom or "at the end of the programme" from the guide; a warning in the last
  minute with "Snooze"/"Cancel", volume fading out, then it stops playback or closes the app; optional
  "Still watching?" after a few hours without keys or mouse
- **Stream statistics** (button on the video or the I key): resolution, frame rate, codecs, bitrate, buffer and
  hardware or software decoding, refreshed every second; software-only decoding can be forced in the settings
- **Audio, subtitles and picture** (button or the T key): audio and subtitle track choice, preferred
  languages in the settings, automatic, 16:9, 4:3, fill or stretch picture (R key); deinterlacing and
  levelled volume between programmes and ads; adjustable buffer and data saver
- **Unobtrusive info bar**: it fades out after a few seconds together with the pointer and comes back with the
  mouse, a tap or the Info key (always visible with a screen reader)
- **List filters**: one playlist only, favourites only, only channels with a guide (also together with search);
  recent searches one click away
- **Narrow windows and phones**: groups in a drawer, video on top and channels below
- **Live pause**: pause, 10 seconds back or forward and back to live, with adjustable memory; quality choice for streams
  that offer more than one
- **Recordings on your computer**, several channels at once and while you watch something else: right away, from the guide
  or with **automatic rules** for series (repeats skipped, margins, how many to keep); a single connection when you watch
  and record the same channel, disk space checks, file names from the guide that are always valid on Windows
- **Guide search**: when a programme is on, across all channels
- **Backup and restore** from Settings, and a check for **WorldLiveTV** channels
- **Frame grab** (S key or button on the video), saved to your Pictures folder
- **Detached windows** (W key): a channel in its own window, with its own controls and zapping, also on another screen
- **Shared favourites and reminders** across the devices linked to the same server (turned on in Settings)
- **DRM-protected channels** (Widevine, PlayReady, ClearKey) with the system's official module and your service's
  licence: inside the app on Windows and Android, in the browser on Linux and Mac; they cannot be recorded
- **Built-in VPN, OpenVPN and WireGuard** (Windows, macOS, Linux): import your service's file and choose which playlists,
  groups or channels use it; it connects and disconnects by itself, with no administrator rights
- **Recording health**: speed, interruptions with the gaps highlighted, space left, pause and resume; a warning when two recordings need two connections at once
- **Touch gestures** on the video: volume, brightness, back and forward, channel change, fill; touch lock (yet to be tried on a phone)
- **Network settings**: proxy, timeout and User-Agent; playlists and guides also from **FTP, WebDAV and Nextcloud links**
- **Logos kept** on disk; `.m3u` files open with Palinsestra from the file manager
- **Mini player** (P key): a small always-on-top window with just the video
- **Custom group order** (right click or long press on a group), with a way back to the playlist order
- **Screen stays on** while you watch (no screensaver or sleep), multiview included
- **Multiview**: 2, 3 or 4 channels at once, audio from one tile only, per-tile zapping and zoom (V key)
- **Replay** (catch-up): "Rewatch" a past programme or "From the start" the one on air from the guide, when the playlist declares `catchup` (default, append, shift, Flussonic, Xtream, vod)
- **Customisable shortcuts** for keyboard and remote (Settings › Shortcuts), with no conflicts
- **Guide with a video inset**: the current channel keeps playing in a corner while you browse the guide
- **Channel menu** (right click or long press): watch, pick a variant, favourites and channel details (number,
  group, guide, sources; never the addresses)
- **Volume**: mouse wheel on the video (or, if you prefer, channel switching), +/−, volume keys and mute (M, middle mouse button) back to the previous level

*The name is a play on the Italian word* palinsesto *(TV schedule).*

## ✨ What it will do

**🎬 Robust, full-featured player** (libmpv)
- HLS, DASH, MPEG-TS; automatic hardware acceleration with software fallback
- Teletext and DVB subtitles tried on real channels
- Quality limits per Wi-Fi or mobile network
- Automatic reconnection and **safe failover**: it only switches to another variant **of the same channel**, never to a different one
- Semi-transparent info bar on channel change and a guide with live video in a corner

**🗂️ Playlists and channels**
- **File and/or URL** sources, freely mixed, with credentials kept in the system keychain; Google Drive, Dropbox and OneDrive share links can be pasted as they are
- **Smart tree** list: no duplicates, variants of the same channel grouped in one node, nested groups
- **Playlist order always respected**; other sort orders only when you choose them
- Favorites, instant typo-tolerant search, parental control with PIN and profiles

**✏️ Smart, robust editor**
- Rewrites playlists **without losing a single byte** and only touches what you change
- Tolerates malformed files and unknown attributes (future-proof against provider changes)
- Automatic and manual EPG matching, validator, undo/redo, Kodi export

**📅 EPG guide**
- XMLTV `.xml` and `.xml.gz` parsed as a stream, even huge files; multiple sources with priorities
- Logos also from the guide or repositories
- Program reminders and an "end of program" sleep timer

**⏺️ Recordings**
- Channels with audio separate from video

**🖥️ Palinsestra Server (optional)**
- First version available ([guide, in Italian](server/README.md)): see the ready features above
- Coming: orders and settings shared across devices

**🧩 WorldLiveTV / Kodi compatibility**: `plugin://` links resolved by a separate component.

## 💻 Platforms

| Platform | Status |
|---|---|
| Linux | Works (tried with test streams) |
| Windows · macOS | Ready to build, never tried on a real computer |
| Android · Android TV · Google TV | Project ready, never built; gestures, picture-in-picture and automatic 50/60 Hz missing |
| Fire TV Stick (Fire OS) | Same as Android (same app) |
| Fire TV on Vega OS | Under evaluation (cannot run Android apps) |
| iOS | Project ready, never built; no recordings; distribution to be evaluated |
| Apple TV | Postponed |

## 🏗️ Layout

| Path | Contents |
|---|---|
| `app/` | Flutter application (UI and player via media_kit/libmpv) |
| `packages/m3u_core/` | Lossless M3U parser/serializer (UTF-8, Latin-1, UTF-16) ✅ |
| `packages/epg_core/` | Streaming XMLTV reader (xml / xml.gz) and indexing |
| `packages/backend_core/` | Storage and background updates shared by app and server |
| `packages/stream_core/` | Stream relay, recordings and rules shared by app and server |
| `server/` | [Optional homelab server](server/README.md) |
| `sidecar/wltv_resolver/` | Resolver for WorldLiveTV `plugin://` links |
| `install/` | Optional install scripts for app and server ([guides](docs/guide/README.md), in Italian) |
| `tools/` | `bootstrap.sh` (installs Dart) and `check.sh` (format, analysis and tests) |
| `docs/` | Architecture, roadmap and analysis of other players (in Italian) |

## 🛠️ Development

```bash
tools/bootstrap.sh   # installs the Dart SDK if missing and fetches dependencies
tools/check.sh       # format + analysis + tests for all packages
```

## ⚖️ Legal use and disclaimer

Palinsestra is **only a player**: it does not include, provide, sell, distribute or promote channels,
playlists, guides or any other content. It does not circumvent DRM or other technical protection
measures: protected content only plays with a valid licence provided by the service and the
official components meant for it, never by removing or bypassing the protection.

- **Legal sources only.** Use Palinsestra only with playlists, streams and guides you are entitled to
  receive and watch (for example free-to-air services, regular subscriptions or your own content).
- **Users are responsible.** Users answer, under the laws of their country, for the sources they add
  and for what they play, record or share. The authors and contributors do not check the sources chosen
  by users and **disclaim any liability for improper or unlawful use** of the program.
- **No affiliation.** Palinsestra is not affiliated with IPTV providers, broadcasters, Kodi, WorldLiveTV
  or any other program or service mentioned: their names only indicate compatibility and belong to
  their respective owners.
- **No warranty.** The program is provided "as is", without warranty of any kind and without liability
  for damages arising from its use, to the extent permitted by law (see sections 15 and 16 of the GPL-3.0).

This section is informational and is not legal advice.

## 📄 License

Copyright (C) 2026 Palinsestra contributors

Palinsestra is free software: you can redistribute it and/or modify it under the terms of the
**GNU General Public License** as published by the Free Software Foundation, either version 3 of
the License, or (at your option) any later version (`GPL-3.0-or-later`).

Palinsestra is distributed in the hope that it will be useful, but **WITHOUT ANY WARRANTY**.
Full text in [`LICENSE`](LICENSE).
