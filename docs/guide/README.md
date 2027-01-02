<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
<div align="center">

# 📺 Palinsestra guides

**From the installation to the first evening on the sofa, one step at a time.**

🇬🇧 English · [🇮🇹 Italiano](README.it.md)

</div>

Palinsestra is an IPTV player for **your** legal playlists: it shows the channels and the TV guide and puts the lists in order. It contains no channels and supplies none: you bring the playlist ([legal use](../../README.md#️-legal-use-and-disclaimer)).

![The main window: groups on the left, channels in the middle, video on the right](en/images/main.webp)

> [!NOTE]
> The screenshots are real, but channels and programmes were made up for these guides.

## 🧭 Where do I start?

| I want to… | Read |
|---|---|
| **understand what I need and in which order** | **[The full path](en/roadmap.md)** |
| understand a word, or how to open a terminal | [The words, explained](en/words.md) |
| see something right away, without a list of my own | [WorldLiveTV channels](en/worldlivetv.md) |
| watch TV on my computer | [Installing the app](en/install-app.md), then [First steps](en/first-steps.md) |
| discover everything the player does | [Using the app](en/using-the-app.md) |
| record every episode of a programme by itself | [Automatic recordings](en/automatic-recordings.md) |
| tidy up messy playlists, join them, edit them | [Playlists and editor](en/playlists.md) |
| have the same channels on TV, phone and Kodi | [Installing the server](en/install-server.md), then [Using the server](en/using-the-server.md) |
| have the command for the app or the server written for me, choosing from a page | [The command page](https://konjikinoyami1991.github.io/Palinsestra/?lang=en) |
| put the server on Proxmox with one command | [The server on Proxmox](en/proxmox.md) |
| create the container or the virtual machine for the server myself | [Container or VM of your own](en/server-from-scratch.md) |
| use a NAS, a USB disk or an extra disk | [Mount points](en/mount-points.md) |
| lose nothing if a disk breaks | [Backup and restore](en/backup.md) |
| put Palinsestra on an LG TV, with just the remote | [LG TV (webOS)](en/lg-tv.md) |
| put it on Android TV, Google TV or a box | [Android TV and Google TV](en/android-tv.md) |
| put it on a Fire TV | [Fire TV](en/fire-tv.md) |
| put it on a phone, or see a summary of the ways | [Installing on TVs and phones](en/install-on-tv.md) |
| make server, TVs, phones and computers work together | [Connecting everything](en/connect-everything.md) |
| manage the lists of TVs and Android from the phone or the computer | [Managing from another device](en/manage-from-another-device.md) |
| understand why something is wrong | [Troubleshooting](en/troubleshooting.md) |

**If in doubt, start from the [full path](en/roadmap.md)**, or from just the app on the computer. The server is optional and can be added later.

## 🧩 The three pieces, in short

```mermaid
flowchart LR
    P["📄 Your playlists<br>and TV guides"]
    subgraph home["🏠 Your home"]
        A["🖥️ App<br>computer, TV, phones"]
        S["🗄️ Server<br>optional, always on"]
        K["📺 Kodi, VLC<br>and other players"]
        W["🧩 WorldLiveTV<br>optional"]
    end
    P --> A
    P --> S
    S --> A
    S --> K
    W -.-> A
    W -.-> S
```

| Piece | What it is for | You need it if… |
|---|---|---|
| **App** | watching and recording the channels, with guide, favourites, multiview and editor | you want to watch on the computer, a TV or a phone |
| **Server** | gathering playlists and guide in one place and giving them to all the devices; recording even with the computer off | you have several screens, use Kodi, or want to record always |
| **WorldLiveTV** | putting together a playlist of free channels by choosing lists and groups, and opening them. It is a separate project: Palinsestra downloads its component from its authors | you have no list of your own, or want those channels beside yours |

## 🚧 How far along it is

Palinsestra is **in development**: it works, but expect a few rough edges.

- **On computers and for the server** [one command](#-the-installation-scripts) is enough. On computers it installs the [ready-made package](en/install-app.md#-ready-made-packages), or builds an app that then updates itself; for the server it builds and updates the program.
- **For Android, Android TV, Fire TV and LG TVs** there are [files to download](en/install-on-tv.md#-first-the-file). On Android and Fire TV it is **experimental**: nobody has started it on a real device yet. For iPhone there is no file.
- What has really been tried:

| | State |
|---|---|
| App on Linux (Ubuntu 24.04, 64-bit PC) | ✅ built, installed and used |
| App on macOS 27.3 | ✅ built, started and used with real channels; ⚠️ recordings, VPN and protected channels still to be tried |
| App on Windows | ✅ built, installed and working on a real PC; ⚠️ recordings, VPN and protected channels still to be tried |
| Recordings, pausing live TV and searching the guide in the app | ✅ used on Linux with test streams; ⚠️ never with real channels, nor on Mac or Windows |
| Detached windows and opening `.m3u` files | ✅ used on Linux |
| Tiles, stopping the channel, mono/stereo/5.1/7.1 audio output | ✅ used on Linux with test streams; ⚠️ to be tried on Windows and Mac, with real providers and with an AV receiver |
| The app's VPN (OpenVPN and WireGuard) | ✅ used on Linux with test servers; ⚠️ never with a real VPN service, nor on Windows or Mac |
| VPN on Android, LG TV and server | ✅ server and TV service with real test tunnels; ⚠️ never on an Android device, nor while watching on the TV |
| Finger gestures, shared favourites, proxy | ⚠️ automatic tests only |
| App on Android, Android TV, Fire TV | ⚠️ built, never started; the same goes for WorldLiveTV inside the app |
| App on iPhone | ⚠️ never built |
| App on LG TV | ✅ installed and used on a real TV, 0.10.1 included; ⚠️ catch-up, films and series without the server, and the VPN, are being tried out |
| **Install on a TV** (TVs, Fire TV, phones) | ⚠️ tried with simulated TVs, never with a real one |
| Managing the playlists from another device, TV numbers | ✅ used in a browser with 60,000 test channels; ⚠️ to be tried on real TVs and phones |
| Server, started directly or in Docker | ✅ tried on 64-bit PCs |
| Complete build of the Docker image | ✅ tried on 64-bit PCs |
| Server in a Proxmox LXC container | ✅ tried on a virtual Proxmox VE 9.3: creation, update, NAS, backup, restore, removal; creation succeeded on a home Proxmox too |
| Server on NAS or ARM boards | ⚠️ never tried: the ARM64 Docker image has never been built |
| WorldLiveTV channels | ✅ from a home network in Italy, on 29 December 2026: real list (11 lists, the same as those of Kodi 21) and 13 channels out of 17 that answer; ⚠️ what was checked is the answer, not the video on screen |
| YouTube and Twitch channels | ✅ tried on Linux; on a real LG TV Twitch works, ⚠️ YouTube asked to sign in; to be tried on Windows, Mac and Android |
| Command page and guided installation of the server | ✅ page online; guided one tried on a virtual Proxmox |

## ⬇️ Downloading Palinsestra

**You usually do not need this:** the single command of the [app](en/install-app.md) and of the [server](en/install-server.md) takes care of it. Here are the ways to do it separately. The repository is **public**: you do not need a GitHub account.

**With Git:**

```sh
git clone https://github.com/KonjikiNoYami1991/Palinsestra.git
cd Palinsestra
```

**Without Git:** in the repository's page press **Code › Download ZIP** and extract the file. At the first update the app's script creates a copy that updates itself; for the server you will have to download it again.

✅ **It worked if** you have a folder with `app`, `install` and `server` inside.

> [!TIP]
> Keep the folder in a stable place with a short path, for example `C:\Palinsestra` or `~/Palinsestra`: you will need it for the updates too.

## 🧰 The installation scripts

They are **optional**: every guide also explains the steps by hand. They are run from the `Palinsestra` folder, except `get`, which needs no folder. The [command page](https://konjikinoyami1991.github.io/Palinsestra/?lang=en) writes the right command with your choices, for the app and for the server.

**Do you want to keep your choices?** In the page press **Export the choices**: it saves a file, for example `palinsestra-proxmox.json`, with everything you chose for that destination, folders and disks included. To pick them up again, on another computer too, press **Import** and choose that file. It contains your paths and home addresses, but no password: it stays
on your computer, the page does not send it to anybody.

| Script | For | Dry run first |
|---|---|---|
| [`install/get.sh`](../../install/get.sh), [`get.ps1`](../../install/get.ps1) | app on the computer, [ready-made](en/install-app.md#-ready-made-packages): nothing is built | – |
| [`install/app.sh`](../../install/app.sh) | app on Linux and macOS | `install/app.sh --dry-run` |
| [`install/app.ps1`](../../install/app.ps1) | app on Windows | `… -File install\app.ps1 -DryRun` |
| [`install/server-docker.sh`](../../install/server-docker.sh) | server with Docker | `install/server-docker.sh --dry-run` |
| [`install/server-linux.sh`](../../install/server-linux.sh) | server without Docker (LXC, virtual machine) | `install/server-linux.sh --dry-run` |
| [`install/proxmox-lxc.sh`](../../install/proxmox-lxc.sh) | LXC container on Proxmox, with the server already inside | [the same command](en/proxmox.md) with `--dry-run` |

They speak **English or Italian**: they follow the language of the system, and use English for every other language. To choose it add `--lang en` or `--lang it` (`-Lang en` on Windows). The parameters are the same for all of them (`get` has only the ones to uninstall and to choose the language):

| Parameter | On Windows | What it does |
|---|---|---|
| `--update` | `-Update` | downloads the new version and installs it |
| `--dry-run` | `-DryRun` | shows what it would do, without doing anything |
| `--uninstall` | `-Uninstall` | uninstalls; your data stays (not there for the server with Docker) |
| `--yes` | `-Yes` | when uninstalling, does not ask you to confirm |
| `--port 9000` | | changes the port (server only) |
| `--wizard` | | guided installation, one question at a time (server only) |
| `--recordings /folder` | | where to record (server only) |
| `--backups /folder` · `--playlists /folder` | | safety copies and playlist files (server only) |
| `--mount FROM:WHERE` | | connects [folders, NAS and USB disks](en/mount-points.md#-container-the-short-way) to the container (Proxmox only) |
| `--worldlivetv` | | adds the WorldLiveTV channels (server only) |
| `--lang en` | `-Lang en` | chooses the language of the messages |
| `--help` | | lists the parameters |

Their promises:

- **They tell you first what they will do**, then go on by themselves: no confirmations, at most the password or the administrator's permission. They accept the licences of the programs they install on your behalf. They ask you to confirm only to uninstall.
- **They use recent and checked versions** of Flutter, Dart and Go: the latest tried with Palinsestra, verified with their checksum (sha256) before being used.
- **They never delete your data**: playlists, favourites and settings stay even if you uninstall.
- **The dry run** lists the commands without running them.
- **They fix by themselves what is missing** and go on, where it can be done safely.
- **They update**: the app you build [also updates by itself](en/install-app.md#-updating), for the ready-made one you run the command again; with `--update` (`-Update` on Windows) they download the new version and install it.

---

For developers: [project README](../../README.md) · [architecture](../ARCHITECTURE.md) · [technical reference of the server](../../server/README.md)
