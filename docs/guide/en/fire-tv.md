<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 🔥 Palinsestra on Fire TV, step by step

[← All the guides](../README.md) · [The full path](roadmap.md) · [🇮🇹 Italiano](../fire-tv.md)

A Fire TV has only the remote control: no keyboard, no mouse. This guide is written for that. Every step says **which key to press** and
**what appears**, and another device does the heavy work.

> [!WARNING]
> **Never tried on a real Fire TV.** The Android app builds and installing over the network has been tried with simulated TVs, but nobody
> has started it on a Fire TV yet. The names of the menus come from Amazon's documentation and may change a little with the version. If
> something differs from what is written here, [tell us](troubleshooting.md#asking-for-help).

## 🔎 First of all: will your Fire TV do?

Amazon sells two families of Fire TV that look the same from the outside. On one you can install Palinsestra, on the other you cannot.

1. From the home screen go to the **gear** ⚙ (on the right) and press **OK**.
2. Choose **My Fire TV**, then **About**. On TVs with Fire TV built in it is called **Device & Software**.
3. Look at the **Software version** line, at the bottom right.

| What you read | What it is | Palinsestra |
|---|---|---|
| **Fire OS 8** or **Fire OS 14** | recent Fire OS | ✅ file `palinsestra-standard.apk` |
| **Fire OS 7** | slightly older Fire OS | ✅ file `palinsestra-legacy.apk` |
| **Fire OS 5** or **6** | too old | ❌ not supported |
| **OS 1.…**, without the word “Fire” | **Vega OS** | ❌ Android apps cannot be installed |

At the moment Vega OS is on the second-generation Fire TV Stick HD, the Fire TV Stick 4K Select and the third-generation Fire TV Stick 4K;
the others, including 4K Plus, 4K Max, Cube and the TVs with Fire TV built in, have Fire OS
([AFTVnews' list, October 2026](https://www.aftvnews.com/these-are-the-fire-tvs-that-dont-support-sideloading-or-downloader-due-to-vega-os-replacing-fire-os/)).
What counts is still what you read on yours.

**Do you have Vega OS?** It is not your fault and there is no trick: on that system you can install only what is in Amazon's store. If you
have the [Palinsestra server](install-server.md) you can try opening `http://server-address:8750/tv` in the stick's browser, if it has one:
it is the same interface as the LG TV. We have never tried it there.

## 🧰 What you need

New words? **Helper**, **APK**, **address**, **guest network** and the keys of the remote are explained in
[The words, explained](words.md).

- The Fire TV switched on and connected to the **home Wi-Fi** (not to the guest network).
- A **helper** on the same network, any of these:
  - a computer with [Palinsestra](install-app.md);
  - an Android phone with Palinsestra;
  - the [Palinsestra server](install-server.md).
- The **files** `palinsestra-standard.apk` and `palinsestra-legacy.apk`: [where to download them](install-on-tv.md#-first-the-file). Give the
  helper both of them: it picks the right one.

There are two ways. **Way 1** does everything from the helper and on the TV you press a few keys. **Way 2** uses an app from Amazon's store
and does not ask you to turn on debugging, but on the TV you have to type an address made of numbers.

## Way 1: the helper sends it

### On the Fire TV, with the remote

1. **Gear** ⚙ → **My Fire TV** → **About**.
2. Stay on the **first entry**, the one with the name of the device, and press **OK seven times**. A countdown appears at the bottom, then a
   message saying that you are now a developer. Since 2022 Amazon hides the menu of the next step this way
   ([how it works](https://www.howtogeek.com/813766/fire-tv-developer-options/)).
3. Press **Back** once: **Developer Options** has appeared in the list. Open it.
4. Go to **ADB Debugging** and press **OK**: it must become **ON**
   ([Amazon's documentation](https://developer.amazon.com/docs/fire-tv/connecting-adb-to-device)).

> [!NOTE]
> **Developer Options** is missing, or there is no **ADB Debugging** in it? Check the [version](#-first-of-all-will-your-fire-tv-do) again:
> it is almost certainly Vega OS.

### On the helper

1. Open **TVs and other devices… → Install on a TV or a phone…** and choose **Fire TV**. With the server: open its page, section
   **Administration › Install on TVs and phones**.
2. The first time press **Choose the file…** and pick the two `.apk`. They are remembered for the next times.
3. Wait: the Fire TV **appears by itself** in the list. Choose it and press **Install Palinsestra**.

### On the Fire TV again

4. A window appears asking whether to **allow debugging**. With the arrows go to **Allow** (or **OK**) and press **OK**. If there is an
   **Always allow from this computer** box, you can leave it empty.
5. On the helper you see the percentage copied, then “The TV is installing it”. It may take a few minutes.
6. At the end **Palinsestra opens by itself** on the TV.

✅ **It worked if** the TV shows Palinsestra with **No playlists** and three buttons.

### Turn debugging off

The helper tries to turn debugging off by itself and tells you. On Fire TVs this step has never been verified, so **check it yourself**:
⚙ → **My Fire TV** → **Developer Options** → **ADB Debugging** must be **OFF**. While it is on, anybody on your network could try to get into
the TV.

## Way 2: with the Downloader app

*Downloader* is a free app by AFTVnews that is in Amazon's store: it downloads a file from an address and installs it.

### On the Fire TV

1. From the home screen go to **Find** (the magnifying glass) → **Search**, type `Downloader` and install it. You can also hold the
   **microphone** key and say “Downloader”.
2. Give it permission to install: ⚙ → **My Fire TV** → **Developer Options** → **Install Unknown Apps** → **Downloader** → **ON**. If you do
   not see **Developer Options**, first take steps 1 and 2 of [way 1](#on-the-fire-tv-with-the-remote). On older versions there is a single
   entry, **Apps from Unknown Sources**.

### On the helper

3. Open **Install on a TV or a phone…** and choose **Android phone or tablet**. An address appears, for example
   `http://192.168.1.20:8756`. With the server it is `http://server-address:8750/installa`.
4. **Keep that page open** until you have finished, and do not let the computer go to sleep.

### On the Fire TV again

5. Open **Downloader**, go to the address box and type the one shown by the helper. It is almost only numbers and dots: `http://` can usually
   be skipped. Press **Go**.
6. In the page that opens choose **Download Palinsestra**.
7. When Fire TV asks for confirmation choose **Install**, then **Done**. Downloader offers to delete the downloaded file: accept, it is no
   longer needed.
8. Take away the permission given in step 2 and open Palinsestra from **Your Apps**.

✅ **It worked if** Palinsestra opens and shows **No playlists**.

## 📄 The first start: the list without typing it

The first time it opens, Palinsestra shows **No playlists** and three buttons. Here you need a phone connected **to the same Wi-Fi as the
TV**: on the phone check that the Wi-Fi is on and that the name of the network is the home one.

1. With **↓** go to **Use another device** and press **OK**.
2. The TV shows an **address**, for example `http://192.168.1.60:8755`, and a **six-digit code**.
3. On the phone, connected to the same Wi-Fi, open the browser and type that address.
4. Type the code. It is needed only the first time: save the page among the phone's bookmarks.
5. Choose **Link (M3U, JSON or XML)** or **Xtream Codes**, paste the details of your list and confirm. It is handy to have the link on the
   phone already, for example in a message sent to yourself, so you can copy and paste it.
6. Tick the groups and channels you want, then press **Import**. Nothing gets in until you do.
7. The channels appear on the TV by themselves. Press **Back** to close the box and **OK** on a channel to watch it.

✅ **It worked if** the channel starts on the TV.

From the same page you hide the groups you do not need, change the order and set the channel numbers:
[everything you can do](manage-from-another-device.md). It answers only while Palinsestra is open on the TV.

**No list of your own?** Choose **Add playlist**, then **WorldLiveTV**: it is the first entry. After a wait (the first time even a minute, it
needs the Internet) a list of lists appears: you move with **↑ ↓**, tick or untick with **OK**, then go to **Add** and press **OK**. There is
nothing to type. It works from Italy; the details, and how to change the choices later, are in [WorldLiveTV channels](worldlivetv.md). Like
everything else on this page, it has not been tried on a real device yet.

**Would you rather type on the TV?** Choose **Add playlist**. To keep your sanity with the on-screen keyboard use Amazon's **Fire TV** app on
the phone: it works as a remote and [has a keyboard](https://digprjsurvey.amazon.co.uk/csad/help/node/GGKS6F6YNYGHK6YG).

## 🗄️ If you have the Palinsestra server

You do not have to type the token: the TV shows a code and you type it in the server's page, as with the LG TV.

1. On the TV choose **Add playlist**, then **Palinsestra server**.
2. Type the **server address**: the numbers are enough, for example `192.168.1.10`. Leave the token empty.
3. Go to **Link with a code** and press **OK**. A **six-digit code** appears, valid for ten minutes.
4. On the phone or the computer open the server's page, go to **Administration › Link a TV**, type the code and, if you like, choose for
   which user.
5. On the TV the window closes by itself and channels and guide arrive.

From then on the TV watches from the server, with shared favourites and recordings. You need a server updated at the end of December 2026 or
later. Do not mix this way with lists kept the same: [why](connect-everything.md#-two-ways-of-having-the-channels).

> [!NOTE]
> Linking with the code has been tried with automatic tests, not yet on a real TV.

## 🎮 The keys that are enough

| Key | While watching | In the list |
|---|---|---|
| **↑ ↓** | next / previous channel | scrolls |
| **OK** | opens the list | watch |
| **OK held**, or **☰** | quick menu: TV guide, recordings, audio, everything else | channel options |
| **←** | opens the list | moves to the groups |
| **→** | command bar, with **TV guide** first | channel options |
| **Back** | twice to leave | back to the video |
| **⏪ ⏩** | 10 seconds back / forward | |

Home, microphone, volume and the keys with the names of the services stay with Fire TV:
[the system does not pass them to the apps](https://developer.amazon.com/docs/fire-tv/remote-input). All the details are in
[From the sofa, with the remote](using-the-app.md#-from-the-sofa-with-the-remote-control).

### Groups and channels while you watch

While you watch a channel press **OK** (or **←**): the list opens on the left, and the video carries on beside it.

1. It opens on the **group and channel you are watching**. With **↑ ↓** you scroll the channels: for each one you see what is on and how far
   it has got.
2. With **←** you move to the **groups**: as you scroll, the channels beside them change. With **→** or **OK** you go back to the channels.
3. **OK** on the channel and it changes. **Back**: you return to the video, and nothing has changed.

With very long lists hold the arrow: the longer you hold it, the faster it runs.

## 🔄 Updating

Take the same way with the new files: lists, favourites and settings stay. The app on the Fire TV does not update itself.

## 🩹 If something goes wrong

| What you see | What to do |
|---|---|
| I press OK seven times and nothing happens | you must be on the **first** entry of **About**, the one with the name of the device |
| **Developer Options** is not there even afterwards | it is almost certainly Vega OS: [check](#-first-of-all-will-your-fire-tv-do) |
| The helper does not find the Fire TV | same network for both, not the guest one; then **Not found? Type the address**. The address is in ⚙ → **My Fire TV** → **About** → **Network** |
| The request to allow does not appear on the TV | turn **ADB Debugging** off and on again, then press **Install Palinsestra** again |
| “Signed with another key” | there is already a Palinsestra created on another computer: it has to be uninstalled, and its lists and preferences are lost |
| “App not installed” | check that you gave both files: Fire OS 7 needs `palinsestra-legacy.apk` |
| Downloader says it cannot install | the permission of step 2 of [way 2](#on-the-fire-tv) is missing |
| The `:8755` page does not open on the phone | Palinsestra must be open on the TV, and the phone on the same Wi-Fi |
| **Install on a TV** is missing in the app | the computer's app was built without Go: update it with the [script](install-app.md) |

More: [Troubleshooting](troubleshooting.md).

---

**Next:** [Connecting everything →](connect-everything.md)
