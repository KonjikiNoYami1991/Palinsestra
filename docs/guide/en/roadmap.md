<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 🗺️ The full path: from nothing to the whole house

[← All the guides](../README.md) · [🇮🇹 Italiano](../percorso.md)

This page is the **map**: it tells you what you need and in which order to do it. The actual steps are in the linked guides, one
for each piece. If you get lost, come back here.

**You do not need to know anything beforehand.** If you meet a word you do not know (playlist, server, IP address, port, token,
APK, terminal…) it is explained in [The words, explained](words.md), which also says **how to do** the things the guides ask for:
opening the terminal, pasting a command, finding an address.

> [!NOTE]
> Palinsestra is a player: it **contains no channels**. You bring the playlist, and you must have the right to use it
> ([legal notes](../../LEGAL_NOTES.md)). Channels and addresses in the examples of these guides are made up.

## 1. Three questions to know where you are

| Question | If the answer is yes |
|---|---|
| **Do I watch only from the computer?** | The [app](install-app.md) is all you need: go to [path A](#path-a-just-the-computer) |
| **Do I want to watch on a TV?** | You need the app for the TV and, just once, a helper: go to [path B](#path-b-a-tv-with-its-remote-control) |
| **Do I have several screens, or want to record even with everything switched off?** | The server is worth it: go to [path C](#path-c-the-whole-house-with-the-server) |

You are not choosing for ever: you can start from path A or B and add the server later, without redoing anything.

## 2. What each device needs

| Device | How Palinsestra gets there | Is the remote control enough? | Guide |
|---|---|---|---|
| Windows, macOS, Linux computer | one command to paste | – | [Installing the app](install-app.md) |
| LG TV (webOS 22 or newer) | a computer, an Android phone or the server sends it over the home network | almost: once only, you need an LG account and a helper | [LG TV](lg-tv.md) |
| Android TV, Google TV, Android box | as above, or with the *Downloader* app | almost: you need a helper that has the file | [Android TV and Google TV](android-tv.md) |
| Fire TV with Fire OS | as above | almost, as above | [Fire TV](fire-tv.md) |
| Fire TV with Vega OS (the most recent sticks) | **it cannot be done**: Android apps do not work there | – | [what is left](fire-tv.md#-first-of-all-will-your-fire-tv-do) |
| Android phone or tablet | you point the camera at a QR code | – | [Installing on TVs and phones](install-on-tv.md#-android-phones-and-tablets) |
| iPhone and iPad | only from a Mac with Xcode | – | [how to try](install-app.md#-android-android-tv-and-iphone-experimental) |
| Kodi, VLC and other players | no need to install Palinsestra: they read the server's link | – | [Using the server](using-the-server.md#-kodi) |

**All these devices must be on the same [home network](words.md#-home-network)**: connected to the same router, not to the guest
Wi-Fi.

**The helper** is a device with a keyboard that does the heavy work in place of the TV: a computer with Palinsestra, an Android
phone with Palinsestra, or the server. You need it to install and, if you like, to enter the lists without using the on-screen
keyboard.

> [!NOTE]
> **Where do I get the files for TVs and phones?** From the [downloads page](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest):
> [which file for which device](install-on-tv.md#-first-the-file). On computers and for the server there is no file to look for:
> the command is enough.

## 3. The paths

### Path A: just the computer

1. [Install the app](install-app.md) with the command for your system.
2. [First steps](first-steps.md): add the playlist, choose the groups, watch. **No list of your own?** Start from those of
   [WorldLiveTV](worldlivetv.md).
3. When you want more: [Using the app](using-the-app.md) and [Playlists and editor](playlists.md).

For a new version run the same command again; if you built the app, it [updates itself](install-app.md#-updating).

### Path B: a TV, with its remote control

```mermaid
flowchart LR
    F["📦 The file<br>(once)"] --> I["📲 The helper sends it<br>to the TV"]
    I --> L["📄 Add the list<br>from the phone"]
    L --> G["🛋️ Watch<br>with the remote"]
```

1. **Get the file** for your TV: [how](install-on-tv.md#-first-the-file).
2. **Install**, following the guide of your TV. Each one says which key to press and what appears on the screen:
   - [📺 LG TV](lg-tv.md)
   - [🤖 Android TV, Google TV and boxes](android-tv.md)
   - [🔥 Fire TV](fire-tv.md)
3. **Add the list without typing it on the TV**: the TV shows an address and a six-digit code, you open that address on the phone
   and paste the link there. Each of the three guides explains it. **No list of your own?** On Android TV, Fire TV and LG TV there
   is **Add playlist › WorldLiveTV**: you choose lists and groups with the remote, typing nothing ([how](worldlivetv.md)).
4. **Learn a handful of keys**: arrows, OK, Back. They are enough for everything.

### Path C: the whole house, with the server

Take the steps **in this order**: each one prepares the next.

```mermaid
flowchart TD
    S1["1️⃣ Install the server<br>on an always-on computer"] --> S2["2️⃣ Put playlists and guides<br>in the server's page"]
    S2 --> S3["3️⃣ Connect the computer"]
    S3 --> S4["4️⃣ Install and connect the TVs"]
    S4 --> S5["5️⃣ Phones, Kodi, other players"]
    S5 --> S6["6️⃣ Recordings, users, VPN, backup"]
```

| Step | What you do | Guide |
|---|---|---|
| 1 | You install the [server](words.md#-the-pieces-of-palinsestra) on a computer that stays always on (a NAS, a mini PC…): one command, which the [command page](https://konjikinoyami1991.github.io/Palinsestra/?lang=en) writes for you with your choices. At the end it writes its **address** and the **token**: note them down | [Installing the server](install-server.md) |
| 2 | On another computer you open the browser and type that address, for example `http://192.168.1.10:8750`. You sign in with the token and add playlists and guides **there** (the [WorldLiveTV](worldlivetv.md#with-the-server) lists too, by ticking them) | [Using the server](using-the-server.md#-playlists-and-guides) |
| 3 | On the computer: **Add playlist › Palinsestra server**, with the token or with a code | [Connecting the app](using-the-server.md#️-connecting-the-app) |
| 4 | You put Palinsestra on the TVs: the server itself does it, from its page. Then you link them with a code | [Connecting everything](connect-everything.md#-connecting-each-device) |
| 5 | You send the app to the phones with a QR code; Kodi and the other players get the server's link | [Connecting everything](connect-everything.md#-connecting-each-device) |
| 6 | You choose where to record, who sees what and which way the channels go | [Using the server](using-the-server.md#️-recording), and for a NAS the [mount points](mount-points.md) |
| 7 | You turn on the **backup**, before you need it | [Backup and restore](backup.md) |

**Step 2 is the one that makes the difference:** the lists are typed only once, in the server's page, with the computer's keyboard.
You never spell a link out to a TV again.

## 4. When you have finished: the final test

- [ ] On the computer you open a channel and the TV guide shows the programmes.
- [ ] On the TV you open the same channel using only the arrows, **OK** and **Back**.
- [ ] You add a group to the favourites on the computer: with the server, you find it on the TV.
- [ ] With the server: schedule a short recording, switch the computer off and check that it started all the same.
- [ ] You know where you wrote the server's **token** and, for the LG TV, the date when you have to press **EXTEND**.

Something does not add up? [Troubleshooting](troubleshooting.md) and the table of faults at the bottom of your TV's guide.

## 5. What has really been tried

These guides also describe parts that are still young. So that you do not waste time:

| | State |
|---|---|
| App on Windows, macOS and Linux | ✅ installed and used on real computers |
| Server, on its own or in Docker | ✅ tried on 64-bit PCs; ⚠️ NAS with ARM processors never tried |
| Server on Proxmox, with the command | ✅ created on a Proxmox at home; everything else tried on a virtual Proxmox VE 9.3 |
| LG TV | ✅ installed and used on a real TV (webOS, UT8000 series) |
| Android TV, Google TV, boxes, Fire TV | ⚠️ the app builds, but it **has never been started on a real device** |
| [WorldLiveTV](worldlivetv.md) channels | ✅ real list and channels that answer, from a home network in Italy; ⚠️ never started inside the Android app |
| **Install on a TV** | ⚠️ tried with simulated TVs and with Google's official program, **never with a real TV** |
| Android phones | ⚠️ as above |

If you try one of the items marked ⚠️, [tell us how it went](troubleshooting.md#asking-for-help): it is the most useful way to help.

---

**Next:** [Connecting everything →](connect-everything.md)
