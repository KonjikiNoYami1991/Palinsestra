<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 🤖 Palinsestra on Android TV, Google TV and boxes, step by step

[← All the guides](../README.md) · [The full path](roadmap.md) · [🇮🇹 Italiano](../android-tv.md)

For TVs with **Android TV** or **Google TV** (Sony, Philips, TCL, Hisense and others), for Google's devices and for Android boxes. All
you have is the remote control: every step says **which key to press** and **what appears**, and another device does the heavy work.

Do you have a **Fire TV**? Its menus are different: there is [a guide for it](fire-tv.md).

> [!WARNING]
> **Never tried on a real device.** The app builds and installing over the network has been tried with simulated TVs and with Google's
> official program, but nobody has started it on a TV yet. Every brand renames the menus a little: if an entry is not there, look for
> the one that resembles it. If something differs from what is written here, [tell us](troubleshooting.md#asking-for-help).

## 🔎 First of all: which Android does your TV have?

1. Open the **Settings**: the **gear** ⚙ at the top right. On Google TV it is in the panel that opens from your profile, and it may
   be called **All settings**.
2. Go to **System** → **About**. On less recent TVs it is **Device Preferences** → **About**.
3. Read the **Version** line (or **Android TV OS version**).

| Version | File to use |
|---|---|
| **10 or newer** | `palinsestra-standard.apk` |
| **8 or 9** | `palinsestra-legacy.apk` |
| **7 or earlier** | ❌ not supported |

Stay on this screen: you need it in a moment.

## 🧰 What you need

New words? **Helper**, **APK**, **address**, **guest network** and the keys of the remote are explained in
[The words, explained](words.md).

- The TV switched on and connected to the **home network** (not to the guest one).
- A **helper** on the same network, any of these:
  - a computer with [Palinsestra](install-app.md);
  - an Android phone with Palinsestra: if the TV has Android 10 or newer it passes its own copy on, with no other files;
  - the [Palinsestra server](install-server.md).
- The `.apk` **files**: [where to download them](install-on-tv.md#-first-the-file). Give the helper both of them: it picks the right one.

There are two ways. **Way 1** does everything from the helper. **Way 2** uses an app from the store and does not ask you to turn on
debugging, but on the TV you have to type an address made of numbers.

## Way 1: the helper sends it

### On the TV, with the remote

1. You are in **Settings** → **System** → **About**. Go down to the bottom, to **Android TV OS build** (on some TVs just **Build**).
2. Press **OK seven times**. A countdown appears, then “You are now a developer”
   ([Google's documentation](https://developer.android.com/training/tv/start/start)).
3. Press **Back** once: **Developer options** has appeared in **System**. Open it.
4. Look for **Wireless debugging** and turn it on. When it asks whether to allow it on this network answer **Allow**.
5. Go into **Wireless debugging** (press **OK** on the name, not on the switch) and choose **Pair device with pairing code**. A
   **six-digit code** and an address with a **port**, for example `192.168.1.60:37215`, stay on the screen. **Leave everything like
   that.**

> [!NOTE]
> **No “Wireless debugging”?** It happens with Android 10 and earlier, and on some brands. Then turn on **USB debugging**, or **Network
> debugging** if there is one: there will be no code, and when installing the TV will ask you to **allow** it. On some TVs without
> **Network debugging** this way does not work: move on to [way 2](#way-2-with-the-downloader-app).

### On the helper

1. Open **TVs and other devices… → Install on a TV or a phone…** and choose **Android TV, Google TV or box**. With the server: open its
   page, section **Administration › Install on TVs and phones**.
2. The first time press **Choose the file…** and pick the two `.apk`. They are remembered for the next times. From the Android phone
   this step may not be needed.
3. Wait: the TV **appears by itself** in the list. Choose it.
4. Type the **six-digit code** you see on the TV. If it also asks for the **port**, it is the digits after the colon next to the code.
5. Press **Install Palinsestra**.

### On the TV again

6. If a window asks you to **allow debugging**, go to **Allow** and press **OK**.
7. On the helper you see the percentage copied, then “The TV is installing it”. It may take a few minutes. If Google Play Protect asks
   whether to install anyway, confirm.
8. At the end **Palinsestra opens by itself** on the TV.

✅ **It worked if** the TV shows Palinsestra with **No playlists** and three buttons.

### Debugging turns itself off

When the installation is over the helper turns debugging off and **checks that the TV no longer answers**. If it cannot do it, it tells
you: then go back to **Developer options** and turn **Wireless debugging** (or **USB debugging**) off yourself. While it is on, anybody on
your network could try to get into the TV.

## Way 2: with the Downloader app

*Downloader* is a free app by AFTVnews: it downloads a file from an address and installs it.

1. **On the TV** open the **Play Store**, search for `Downloader` (by voice too, with the microphone key) and install it.
2. **On the helper** open **Install on a TV or a phone…** and choose **Android phone or tablet**. An address appears, for example
   `http://192.168.1.20:8756`. With the server it is `http://server-address:8750/installa`. Keep that page open until you have finished.
3. **On the TV** open Downloader, go to the address box and type the one shown by the helper. Press **Go**.
4. In the page that opens choose **Download Palinsestra**.
5. Android warns that Downloader cannot install apps: choose **Settings**, turn on the switch next to **Downloader** and press **Back**.
   The entry is in **Settings** → **Apps** → **Security & restrictions** → **Unknown sources**.
6. Choose **Install**, then **Done**. Delete the file when Downloader offers to.
7. Go back to **Unknown sources**, turn Downloader's switch off and open Palinsestra from your apps.

✅ **It worked if** Palinsestra opens and shows **No playlists**.

## 📄 The first start: the list without typing it

The first time it opens, Palinsestra shows **No playlists** and three buttons. Here you need a phone connected **to the same Wi-Fi as the
TV**: on the phone check that the Wi-Fi is on and that the name of the network is the home one.

1. With **↓** go to **Use another device** and press **OK**.
2. The TV shows an **address**, for example `http://192.168.1.60:8755`, and a **six-digit code**.
3. On the phone, connected to the same network, open the browser and type that address.
4. Type the code. It is needed only the first time: save the page among the phone's bookmarks.
5. Choose **Link (M3U, JSON or XML)** or **Xtream Codes**, paste the details of your list and confirm. It is handy to have the link on the
   phone already, for example in a message sent to yourself, so you can copy and paste it.
6. Tick the groups and channels you want, then press **Import**. Nothing gets in until you do.
7. The channels appear on the TV by themselves. Press **Back** to close the box and **OK** on a channel to watch it.

✅ **It worked if** the channel starts on the TV.

From the same page you hide the groups you do not need, change the order and set the channel numbers:
[everything you can do](manage-from-another-device.md). It answers only while Palinsestra is open on the TV.

**No list of your own?** Choose **Add playlist**, then **WorldLiveTV**: it is the first entry. After a wait (the first time even a minute,
it needs the Internet) a list of lists appears: you move with **↑ ↓**, tick or untick with **OK**, then go to **Add** and press **OK**.
There is nothing to type. It works from Italy; the details, and how to change the choices later, are in
[WorldLiveTV channels](worldlivetv.md). Like everything else on this page, it has not been tried on a real device yet.

**Would you rather type on the TV?** Choose **Add playlist**. To keep your sanity with the on-screen keyboard use the **Google TV** app on
the phone, which [works as a remote](https://support.google.com/androidtv/answer/6122465): tap **Connect TV**, choose the TV and type the
code it shows. When there is a box to fill in on the TV the phone's keyboard should appear; we have not verified it with Palinsestra.

## 🗄️ If you have the Palinsestra server

You do not have to type the token: the TV shows a code and you type it in the server's page, as with the LG TV.

1. On the TV choose **Add playlist**, then **Palinsestra server**.
2. Type the **server address**: the numbers are enough, for example `192.168.1.10`. Leave the token empty.
3. Go to **Link with a code** and press **OK**. A **six-digit code** appears, valid for ten minutes.
4. On the phone or the computer open the server's page, go to **Administration › Link a TV**, type the code and, if you like, choose for
   which user.
5. On the TV the window closes by itself and channels and guide arrive.

From then on the TV watches from the server, with shared favourites and recordings. You need a server updated at the end of December 2026
or later. Do not mix this way with lists kept the same: [why](connect-everything.md#-two-ways-of-having-the-channels).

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
| **CH+ CH−** | next / previous channel | page up / down |
| **0…9** | goes to the channel; **0** alone goes back to the previous one | goes to the channel |

If the box is not recognised as a TV and you see the phone interface: **Settings › Controls › TV interface › Always**. A key does something
else? You reassign it in **Settings › Keyboard and remote control**. All the details are in
[From the sofa, with the remote](using-the-app.md#-from-the-sofa-with-the-remote-control).

**Slow line?** In **Settings** look for **Data saving**: the picture stops at 720p, 480p or the lightest quality, among the versions of a
channel the lighter one opens, and playlists and guides update by themselves once a day at most. With **Only on metered networks** it
switches on by itself with mobile data or a phone's hotspot. Recordings keep the best quality, and a channel with only one quality cannot
be made lighter.

### Groups and channels while you watch

While you watch a channel press **OK** (or **←**): the list opens on the left, and the video carries on beside it.

1. It opens on the **group and channel you are watching**. With **↑ ↓** you scroll the channels: for each one you see what is on and how
   far it has got.
2. With **←** you move to the **groups**: as you scroll, the channels beside them change. With **→** or **OK** you go back to the channels.
3. **OK** on the channel and it changes. **Back**: you return to the video, and nothing has changed.

With very long lists hold the arrow: the longer you hold it, the faster it runs.

## 🔄 Updating

Take the same way with the new files: lists, favourites and settings stay. The app on the TV does not update itself.

## 🩹 If something goes wrong

| What you see | What to do |
|---|---|
| I press OK seven times and nothing happens | you must be on the **build** line, usually the last one in **About** |
| I cannot find **Developer options** | after the seven OKs it is in **System**, near **About**; on some TVs in **Device Preferences** |
| The helper does not find the TV | same network for both, not the guest one; then **Not found? Type the address**: it is the one next to the code |
| The code does not work | it changes every time you reopen the box: use the one you see now, and do not leave that screen |
| It asks for the port | it is the number after the colon, next to the code on the TV |
| “Signed with another key” | there is already a Palinsestra created on another computer: it has to be uninstalled, and its lists and preferences are lost |
| The `:8755` page does not open on the phone | Palinsestra must be open on the TV, and the phone on the same network |
| **Install on a TV** is missing in the app | the computer's app was built without Go: update it with the [script](install-app.md) |

More: [Troubleshooting](troubleshooting.md).

<sub>Sources for the menus: Google's [Android TV, get started](https://developer.android.com/training/tv/start/start) and
[developer options](https://developer.android.com/studio/debug/dev-options). The official pages speak of “Build” and of USB debugging; the
names of wireless debugging on TVs come from the recent versions of Google TV.</sub>

---

**Next:** [Connecting everything →](connect-everything.md)
