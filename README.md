<div align="center">

# 📺 Palinsestra

**The director of your channels.**

Cross-platform IPTV player for **legal** playlists: full-featured player, EPG guide, smart editor,
recordings and an optional homelab server.

🇬🇧 English · [🇮🇹 Italiano](README.it.md)

</div>

---

<div align="center">

### 📖 [Step-by-step guides](docs/guide/README.md)

**[The whole path](docs/guide/en/roadmap.md)** · [Glossary](docs/guide/en/words.md) · [Install the app](docs/guide/en/install-app.md) · [First steps](docs/guide/en/first-steps.md) ·
[Use the app](docs/guide/en/using-the-app.md) · [Playlists and editor](docs/guide/en/playlists.md)<br>
[Install the server](docs/guide/en/install-server.md) · [Use the server](docs/guide/en/using-the-server.md) ·
[LG TV](docs/guide/en/lg-tv.md) · [Android TV](docs/guide/en/android-tv.md) · [Fire TV](docs/guide/en/fire-tv.md) ·
[Tying it all together](docs/guide/en/connect-everything.md)<br>
[WorldLiveTV](docs/guide/en/worldlivetv.md) · [Troubleshooting](docs/guide/en/troubleshooting.md)

[![Palinsestra main window](docs/guide/en/images/main.webp)](docs/guide/README.md)

</div>

> ⚠️ **Status (January 2027):** first public [beta, 0.10.1](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest). The desktop app is complete enough for first trials: on Linux it has been
> built and used with test streams, on macOS it **starts and plays real channels**, on Windows it **installs and works**.
> The Android app builds but has never been started on a device; the iPhone one has never been built. Details in [What has been tried](#-what-has-been-tried).

## 🚀 Getting started

**A single command** to copy and paste into the terminal: take it from here, or from the [**command page**](https://konjikinoyami1991.github.io/Palinsestra/?lang=en), which writes it with your choices, for the app and for the server. Script messages are in English, or in Italian if your system is.

### 💻 App on the computer

These commands download the ready-made package of the latest release, check its sha256 and install it for your user only, in about a minute. Run again, they update; your data stays.

**Windows 10/11, in PowerShell or the Command Prompt**

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -Command "irm https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main/install/get.ps1 | iex"
```

**macOS, in the Terminal**

```sh
curl -fsSL https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main/install/get.sh | bash
```

**Linux (64-bit Intel or AMD)**

```sh
curl -fsSL https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main/install/get.sh | bash
```

Or download the file yourself, from the [latest release](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest) (the checksums are there too):

| Computer | File |
|---|---|
| Windows 10/11 | [`palinsestra-windows-x64.zip`](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-windows-x64.zip) |
| macOS | [`palinsestra-macos.zip`](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-macos.zip) |
| Linux (64 bit) | [`palinsestra-linux-x64.tar.gz`](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-linux-x64.tar.gz) |

The packages are not signed: downloaded with the browser, Windows and macOS show a warning. How to open them, update and remove them: [guide](docs/guide/en/install-app.md#-ready-made-packages).

### 🔧 App built on your computer

It needs several GB and more time (up to half an hour, or longer), but then the app **updates itself** from the Updates button. It installs what is missing and takes the latest code.

<details>
<summary><b>🍎 App on macOS</b></summary>

First install **Xcode** from the App Store and open it once. Then, in Terminal:

```sh
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH" &&
{ command -v brew >/dev/null || { sudo -v && NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"; }; } &&
{ [ -d ~/Palinsestra ] || git clone https://github.com/KonjikiNoYami1991/Palinsestra.git ~/Palinsestra; } &&
~/Palinsestra/install/app.sh --update
```

</details>

<details>
<summary><b>🪟 App on Windows 10/11</b></summary>

In **PowerShell** or in the **Command Prompt**: it works in both, and there is no need to run them as administrator.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -Command "cd ~; if (-not (Get-Command git -ErrorAction SilentlyContinue)) { winget install -e --id Git.Git --accept-package-agreements --accept-source-agreements; [Environment]::SetEnvironmentVariable('Path', [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User'), 'Process') }; if (-not (Test-Path Palinsestra)) { git clone https://github.com/KonjikiNoYami1991/Palinsestra.git Palinsestra }; powershell -NoProfile -ExecutionPolicy Bypass -File Palinsestra\install\app.ps1 -Update"
```

</details>

<details>
<summary><b>🐧 App on Linux</b></summary>

```sh
{ command -v git >/dev/null || { $(command -v sudo) apt-get update && $(command -v sudo) apt-get install -y git; }; } &&
{ [ -d ~/Palinsestra ] || git clone https://github.com/KonjikiNoYami1991/Palinsestra.git ~/Palinsestra; } &&
~/Palinsestra/install/app.sh --update
```

For Debian and Ubuntu; on Fedora, Arch and openSUSE the first line changes: see the [guide](docs/guide/en/install-app.md#-linux).

</details>

### 🗄️ Server

These commands build the latest code; run again, they update it.

<details>
<summary><b>🐳 Server with Docker</b></summary>

Docker must already be installed.

```sh
{ command -v git >/dev/null || { $(command -v sudo) apt-get update && $(command -v sudo) apt-get install -y git; }; } &&
{ [ -d ~/Palinsestra ] || git clone https://github.com/KonjikiNoYami1991/Palinsestra.git ~/Palinsestra; } &&
~/Palinsestra/install/server-docker.sh --update
```

</details>

<details>
<summary><b>🧱 Server on Proxmox VE (creates the LXC container itself)</b></summary>

In the **Shell** of the Proxmox host, as root. [Guide](docs/guide/en/proxmox.md)

```sh
bash <(curl -fsSL https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main/install/proxmox-lxc.sh)
```

</details>

<details>
<summary><b>🗄️ Server without Docker (Debian or Ubuntu, LXC too)</b></summary>

```sh
{ command -v git >/dev/null || { $(command -v sudo) apt-get update && $(command -v sudo) apt-get install -y git; }; } &&
{ [ -d ~/Palinsestra ] || git clone https://github.com/KonjikiNoYami1991/Palinsestra.git ~/Palinsestra; } &&
$(command -v sudo) ~/Palinsestra/install/server-linux.sh --update
```

</details>

The scripts speak **English or Italian**, following your system language; to choose it: `--lang en` (`-Lang en` on Windows).

🪄 The [**command page**](https://konjikinoyami1991.github.io/Palinsestra/?lang=en#where=proxmox) writes the server's command (or the `docker-compose.yml`) with your choices: Proxmox, Linux or Docker. You can also link NAS folders and USB disks to the container, choosing where they appear.

The server commands run on their own. For a **guided** install, one question at a time, add ` --wizard` at the end.
You do not need a GitHub account.

Prefer to look first, or do it by hand? The guides explain every step: [app](docs/guide/en/install-app.md),
[server](docs/guide/en/install-server.md). Then move on to the
[first steps](docs/guide/en/first-steps.md).

### 📱 On TVs and phones

Here there is nothing to build: download the file and [send it to the TV over the home network](docs/guide/en/install-on-tv.md), without USB sticks.
Prefer the terminal? [The commands for LG TV and Android](docs/guide/en/install-on-tv.md#️-from-a-computers-terminal).

| Device | File | Guide |
|---|---|---|
| LG TV (webOS 22 and later) | [`palinsestra-tv-lg.ipk`](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-tv-lg.ipk) | [step by step](docs/guide/en/lg-tv.md) |
| Android 10 and later, Android TV, Google TV, Fire OS 8 and 14 | [`palinsestra-standard.apk`](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-standard.apk) | [step by step](docs/guide/en/android-tv.md) |
| Android 8 and 9, Fire OS 7 | [`palinsestra-legacy.apk`](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-legacy.apk) | [step by step](docs/guide/en/fire-tv.md) |

Android and Fire TV are **experimental**: the app builds but has never been started on a real device. Fire TVs with Vega OS cannot run it. There is no file for iPhone.

## ✅ What it does

### 🎬 Watching
- **libmpv-based player**: hardware or software decoding, the playlist's headers (`#EXTVLCOPT`, `|` suffix), quality choice,
  adjustable buffer, **data saving** (up to 720p or 480p, on
  mobile data only if you like; on LG TVs too) and a separate **technical info** panel (I)
- **Safe failover**: if a stream drops it switches to another variant **of the same channel**. If they all fail it stays there
  and retries by itself, never zapping on its own
- **Live pause**, with 10 seconds back or forward and back to live
- **Replay** (catch-up): "Rewatch" a past programme or "From the start" the one on air, when the playlist declares it (default,
  append, shift, Flussonic, Xtream, vod)
- **Movies and series** from Xtream Codes logins (N): posters, plots, seasons and episodes, search, "Continue watching"
- **Picture-in-picture** (Y): up to 4 small channels in a corner over the big one, swapped with a click
- **Multiview** up to 4 channels (V), **detached windows** (W) with full controls and "always on top" (A), **mini player** (P)
- **Audio, subtitles and picture** (T): tracks, preferred languages, aspect ratio, deinterlacing, levelled volume
- **Audio output**, automatic or chosen: mono, stereo, 5.1, 7.1, or Dolby and DTS untouched to an AV receiver
- **Sleep timer**, also "at the end of the programme", and an optional "Still watching?"
- **Screen stays on** while you watch, frame grab (S), an unobtrusive control bar:
  it only shows near the edges of the video and closes when you want

### 🗂️ Channels and playlists
- **Playlists from files and links**, in M3U, JSON (JSPF, W3U) or XML (XSPF), **Xtream Codes** logins (live channels, guide, catch-up, movies and series), including FTP, WebDAV and Google Drive, Dropbox, OneDrive and Nextcloud links; credentials in the
  system keychain and originals **never modified**
- **Channel tree**: variants of the same channel in a single entry, in playlist order; alphabetical, numeric or custom order
  only if you choose it
- **Search** as you type, even with typos and without accents; filters, several favourites lists, channel number from the keyboard
- **Partial import** (pick groups and channels) and **duplicate cleanup**
- **Child playlists**: logical copies of one or more playlists, to mix and edit without touching the parents. They follow
  their parents' updates while keeping your edits, or stay frozen
- **Editor**: unlimited undo and redo, bulk edits, validator with quick fixes, raw view of the M3U text, saved versions, export
  as M3U, M3U for Kodi, JSON or CSV (without credentials, unless you ask)
- **Manager**: automatic rules (hide, rename, move), history, comparison, statistics, guide coverage, stream health, adaptive
  refresh and profiles such as "Home" and "Sports"

### 📅 TV guide
- **XMLTV** `.xml` and `.xml.gz`, even huge ones, from the playlist or added by hand from a link or file; several guides with
  priorities
- **Grid** with a video inset and **search** for a programme across all channels
- **Matching** of channels by `tvg-id`, ignoring case, or by name with your confirmation
- **Reminders** 1 to 15 minutes before, also for every episode

### ⏺️ Recordings
- **On your computer or on the server**: right away, from the guide or with **automatic rules** for series (repeats skipped,
  how many to keep). On the computer, recording only works while the app is open
- Adjustable **margins** before and after, several channels at once, a single connection when you watch and record the same channel
- **Continuous disk space checks** and recording health, with interruptions highlighted, pause and resume
- **File names** with date, channel and programme, always valid on Windows too

### 🔐 VPN and protected channels
- **Built-in VPN, OpenVPN and WireGuard** (Windows, macOS, Linux, Android, LG TV and server): import your service's file and choose which playlists, groups
  or channels use it. It connects and disconnects by itself, with no administrator rights; blocking when the VPN drops is
  optional. If you want, it finds the right VPN by itself for channels you are entitled to watch while abroad too: off by default ([guide](docs/guide/en/using-the-app.md))
- **DRM channels** (Widevine, PlayReady, ClearKey) with the system's official modules and your service's licence: inside the app
  on Windows, Android and LG TVs, in the browser on Linux and Mac. No protection is bypassed and these channels cannot be recorded
- **YouTube and Twitch channels** only with their official player, ads included, or in their app on TVs. The stream is never
  extracted ([guide](docs/guide/en/using-the-app.md))

### 🛋️ Convenience
- **Users** with their own preferences, light, dark or system theme, **backup and restore**
- **Updates itself**, if you built it: tells you when there is a new version and installs it with one click (tried on Linux)
- **Parental control** with a PIN in the app, on the server and on the LG TV: locked channels, groups and playlists, timed unlock. The server itself refuses what is locked
- **Complete menus**: in the system bar on macOS, in the window on Windows and Linux; title bar with channel and
  programme, in the theme's colours (tested on Linux)
- **Customisable shortcuts** for keyboard and remote (`?` key for the list) and touch gestures
- **Accessibility**: visible focus, screen reader labels, text up to 200%
- **Proxy**, timeout and User-Agent settings; `.m3u` files open with Palinsestra from the file manager

### 🖥️ Palinsestra Server (optional)
- **One playlist and one guide for the whole home**, also for Kodi, VLC and other players, with a single connection per channel
- **Recordings** even with the computer off, failover between variants, automatic backups
- **Web page** for playlists, channel groups and order, guides, recordings, general settings and users, each with their own groups
- **TVs and other devices kept in sync**: it finds them on the network and brings them playlists, groups, order and numbers, even if they were off
- **Whatever connects gets everything**, LG TVs included: recordings and rules, catch-up, films and series, shared favourites,
  reminders and resume points

Technical details in [`server/README.md`](server/README.md).

### 🧩 WorldLiveTV
No playlist of your own? In **Add playlist › WorldLiveTV** you tick lists and groups of the independent WorldLiveTV project,
with no link to look for: the playlist builds itself and refreshes every 12 hours, as in Kodi. Available on Windows, Linux,
macOS, inside the Android and LG TV apps and from the server page; iPhones get it through the server. It works from Italy.

Palinsestra contains neither the WorldLiveTV component nor its lists: it downloads them from their authors when you turn it
on. A [separate component](sidecar/wltv_resolver/README.md) runs it without Kodi; it needs Python, which the install scripts
set up on their own (the Android and LG TV apps carry their own). [Step-by-step guide](docs/guide/en/worldlivetv.md).

*The name is a play on the Italian word* palinsesto *(TV schedule).*

## 🧪 What has been tried

| Part | Tried | Yet to be tried |
|---|---|---|
| Playlists, guide, library, storage | Automated tests | Real playlists and guides |
| App on Linux | Built, installed and used with test streams | Real channels; on Fedora, Arch and openSUSE only the installation of the package has been tried; COSMIC and Hyprland |
| App on Windows | On a real PC: built and installed with the script, started and working; the ready-made package on a test machine | Updating, recordings, VPN, DRM channels |
| App on macOS | On macOS 27.3: built with the script, started, real channels from a free list and a direct 4K stream; the ready-made package on a Mac with an Apple chip | Intel Macs, updating, recordings, VPN, DRM channels |
| Server | Automated tests; installation on Ubuntu 24.04 and Debian 13; full Docker image; LXC container on a test Proxmox VE 9.3 and on a home one | A real NAS; ARM (the ARM64 Docker image has never been built) |
| VPN | On Linux with test servers | A real VPN service, Windows and macOS |
| DRM channels | Widevine with a real licence on an LG TV (La7, Canale 5, TwentySeven) and on Linux (La7) | PlayReady with a real licence, Windows, Android, LG TV with the server |
| WorldLiveTV | Automated tests; from a home network in Italy (29 Dec 2026) the real list catalogue, same as Kodi 21, and 13 channels out of 17 answering | Video on screen; Mac, Android, a home server |
| YouTube and Twitch | On Linux; on a real LG TV Twitch works, YouTube asked to sign in | Windows, macOS, Android |
| Gestures, proxy, shared favourites | Automated tests | Real use |

## 💻 Platforms

| Platform | Status |
|---|---|
| Linux | Works with test streams |
| macOS | Works with real channels (tried on macOS 27.3) |
| Windows | Works (tried on a real PC) |
| LG TVs (webOS 22 and later) | In testing, standalone (favourites, reminders, catch-up, films and series included) or with the server; [managed from a phone or computer, also from the app, with playlists kept in sync](docs/guide/en/manage-from-another-device.md): [guide](docs/guide/en/lg-tv.md) |
| Android · Android TV · Google TV | Project written (gestures, picture-in-picture, remote control, VPN and WorldLiveTV included), built, never started; no automatic 50/60 Hz switching |
| Fire TV Stick (Fire OS) | Same as Android (same app) |
| Fire TV on Vega OS | Under evaluation (cannot run Android apps) |
| iPhone · iPad | Project written, never built; no recordings, VPN or DRM channels; distribution to be evaluated |
| Apple TV | Postponed |

On phones and TVs, in the meantime, you can use Kodi, VLC and other players connected to the server.

## 🔭 What is missing

- **Real-world trials**: recordings, VPN and DRM channels on Windows and macOS, first of all
- **Phones and TVs**: trying Android, Android TV and Fire TV on real devices, building iOS, automatic 50/60 Hz
- **Player**: teletext and DVB subtitles on real channels
- **Channels**: LCN for more countries (today Italy, France, United States, Hong Kong; only from sources that allow reuse), playlists from SFTP
- **Server**: settings shared across devices
- **Other**: signed packages for computers, profiles for children

The full list is in [`TODO.md`](TODO.md), the phases in the [roadmap](docs/ROADMAP.md).

## 🏗️ Layout

| Path | Contents |
|---|---|
| `app/` | Flutter application (UI and player via media_kit/libmpv) |
| `packages/m3u_core/` | M3U reading and writing without losing a byte (UTF-8, Latin-1, UTF-16) |
| `packages/epg_core/` | Streaming XMLTV reader (xml / xml.gz) and guide storage |
| `packages/library_core/` | Channel library: sources, tree, variants, order, failover, child playlists |
| `packages/storage_core/` | Data folder, SQLite databases, backups, safe file names |
| `packages/backend_core/` | Storage and background updates shared by app and server |
| `packages/stream_core/` | Stream relay, recordings and rules shared by app and server |
| `tv/remote/` | Page to manage the playlists of TVs, Android, computers and the server from another device |
| `data/lcn/` | Digital terrestrial channel numbers, by country and region |
| `tv/webos/` | App for LG TVs, standalone or with the server |
| `server/` | [Optional homelab server](server/README.md) |
| `sidecar/wltv_resolver/` | [Resolver](sidecar/wltv_resolver/README.md) for WorldLiveTV `plugin://` links (Python) |
| `vpn/` | VPN component, OpenVPN and WireGuard (Go) |
| `third_party/` | [Native dependencies](third_party/README.md): SQLite and mimalloc bundled, libmpv downloaded at build time |
| `install/` | Optional install scripts for app and server |
| `tools/` | Development tools: setup, checks, dependencies |
| `docs/` | [Guides](docs/guide/README.md), in English and Italian, [architecture](docs/ARCHITECTURE.md), [data and backups](docs/DATA_AND_BACKUP.md), [roadmap](docs/ROADMAP.md), [legal notes](docs/LEGAL_NOTES.md) |

## 🛠️ Development

```bash
tools/bootstrap.sh             # installs the Dart SDK if missing and fetches dependencies
tools/bootstrap.sh --flutter   # Flutter too, to work on the app
tools/check.sh                 # format, analysis and tests of the packages in packages/
tools/check.sh app             # the same for one part only: app, server, sidecar or vpn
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
- **The VPN is yours.** Palinsestra provides no VPN: it uses the one you import. It is not meant to give access to content
  you are not entitled to watch: use it only where the law and the service's terms allow it.
- **No affiliation.** Palinsestra is not affiliated with IPTV providers, broadcasters, Kodi, WorldLiveTV, Xtream Codes, LG
  or any other program or service mentioned: their names only indicate compatibility and the trademarks belong to
  their respective owners.
- **No warranty.** The program is provided "as is", without warranty of any kind and without liability
  for damages arising from its use, to the extent permitted by law (see sections 15 and 16 of the GPL-3.0).

Details, data sources and **how to request a removal**: [legal notes](docs/LEGAL_NOTES.md).

This section is informational and is not legal advice.

## 📄 License

Copyright (C) 2026 Palinsestra contributors

Palinsestra is free software: you can redistribute it and/or modify it under the terms of the
**GNU General Public License** as published by the Free Software Foundation, either version 3 of
the License, or (at your option) any later version (`GPL-3.0-or-later`).

Palinsestra is distributed in the hope that it will be useful, but **WITHOUT ANY WARRANTY**.
Full text in [`LICENSE`](LICENSE).
