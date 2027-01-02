<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 📲 Installing on TVs and phones, without USB sticks

[← All the guides](../README.md) · [🇮🇹 Italiano](../installare-su-tv.md)

Palinsestra puts itself on the TV over the home network: you turn on one entry on the TV, and Palinsestra finds the TV, copies the
file, installs the app and opens it. No USB sticks and no commands to type.

> [!WARNING]
> New since the end of December 2026: thoroughly tried with simulated TVs and with Google's official program for Android, but
> **not yet with a real TV**.

This page is the **summary**. The steps key by key, with what appears on the screen, are in the guide of each TV:
[LG TV](lg-tv.md) · [Android TV and Google TV](android-tv.md) · [Fire TV](fire-tv.md).

## 🧭 Which way is mine?

| Device | Way | Computer | How long it lasts |
|---|---|---|---|
| Android TV, Google TV, box | **Install on a TV**, with a six-digit code | no: an Android phone with Palinsestra, or the server, is enough | for ever |
| Fire TV with Fire OS (Android) | **Install on a TV** and an “Allow” on the TV, or the *Downloader* app | no, as above | for ever |
| Fire TV with Vega OS (the new sticks) | none: Android apps do not work there | – | – |
| Android phone or tablet | QR code | no | for ever |
| LG TV | **Install on a TV**, with a free LG account | no, as above | **1000 hours** (about 41 days), then it has to be renewed |
| iPhone and iPad | only from a Mac with Xcode ([how](install-app.md#-android-android-tv-and-iphone-experimental)) | yes | a few days with a free account |

## 📦 First: the file

Download the files to the helper, that is the computer or the phone that will send them to the TV:

| File | For |
|---|---|
| [`palinsestra-standard.apk`](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-standard.apk) | Android 10 and later: phones, tablets, Android TV, Google TV, Fire TV with Fire OS 8 and 14 |
| [`palinsestra-legacy.apk`](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-legacy.apk) | Android 8 and 9, Fire TV with Fire OS 7 |
| [`palinsestra-tv-lg.ipk`](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-tv-lg.ipk) | LG TVs with webOS 22 and later |

✅ **It worked if** you find the file in the Downloads folder. The browser may say that this type of file can be harmful: it says so
of every app that does not come from a store. Download it only from the addresses on this page. Whoever wants to check that the file
arrived whole finds the checksums in [`SHA256SUMS.txt`](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/SHA256SUMS.txt).

You choose the files only once and Palinsestra keeps them. Give it all of them: it picks the right one. **From the Android phone**
you do not even need this: it passes its own copy to the TV (if the TV has Android 10 or newer).

<details>
<summary><b>You prefer to create the files yourself</b></summary>

Only needed to try code newer than the release: the files can be created on a computer.

| File | How to create it | What the computer needs |
|---|---|---|
| the two `.apk` (about 64 MB each) | `tools/android.sh`, from the Palinsestra folder: [the steps](install-app.md#-android-android-tv-and-iphone-experimental) | Flutter, Android Studio and Python 3.11 |
| the `.ipk` | `node tv/webos/build.js`: [the steps](lg-tv.md#1-install-the-app), under *By hand* | Node.js |

Android accepts over an app only files signed with the same key. So whoever creates the files must create the updates **on the same
computer** too, and to move from a file you created to a downloaded one (or the other way round) the app has to be uninstalled first.

</details>

## ⌨️ From a computer's terminal

Only for those who prefer commands: the app does the same by itself.

**LG TV**, from a computer with [Node.js](https://nodejs.org/), after turning on developer mode and Key Server ([guide](lg-tv.md)):

```sh
npm install -g @webos-tools/cli
curl -fLO https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-tv-lg.ipk
ares-setup-device --add tv --info "{'host':'192.168.1.50','port':'9922','username':'prisoner'}"   # IP of the TV
ares-novacom --device tv --getkey   # asks for the passphrase
ares-install --device tv palinsestra-tv-lg.ipk
```

**Android TV, Fire TV, phones** *(experimental)*, from a computer with [adb](https://developer.android.com/tools/adb), after turning on debugging ([guide](android-tv.md)). For Android 8 and 9 and Fire OS 7 the file is `palinsestra-legacy.apk`. With “Wireless debugging” first run `adb pair` with the address and the code the TV shows, then `adb connect` with the other address it shows:

```sh
curl -fLO https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-standard.apk
adb connect 192.168.1.50:5555   # IP of the TV, then Allow on its screen
adb install -r palinsestra-standard.apk
```

In Windows PowerShell write `curl.exe` instead of `curl`. iPhone and iPad have no command.

## 📺 Android TV, Google TV and Fire TV

1. In the app: **TVs and other devices… → Install on a TV or a phone…**, then the type of TV. Or open the page of the
   [server](using-the-server.md), section **Administration › Install on TVs and phones**.
2. Follow the steps written there. In short: in the TV's information press **OK seven times** on the build number (on Fire TV on the
   first entry), then in **Developer options** turn on **Wireless debugging** (**ADB debugging** on Fire TV).
3. The TV appears by itself. With wireless debugging you type the six-digit code; otherwise choose **Allow** on the TV.
4. Press **Install Palinsestra**. At the end it opens on the TV. Wrong TV, or it does not answer? In the app press **Cancel**: debugging
   then stays as it is, turn it off on the TV.

**Debugging turns itself off** when the installation is over, and Palinsestra checks that the port is really closed. If it cannot do
it, it tells you: then turn it off yourself, in **Developer options**. Leaving it on lets whoever is on your network try to get into
the TV.

To **update**, do the same thing with the new file: lists and preferences stay.

### Fire TV and boxes: without turning on debugging

1. On the TV install **Downloader** from its store and allow it to install unknown apps.
2. In Palinsestra choose **Android phone or tablet**: an address appears, for example `http://192.168.1.20:8756`. With the server it
   is `http://server-address:8750/installa`.
3. Type it in Downloader and press **Download Palinsestra**. At the end take the permission away from Downloader.

## 📱 Android phones and tablets

Choose **Android phone or tablet** and point the camera at the QR code, staying on the same network. Android asks once to allow
installing from the browser: allow it, install, then take the permission away. You can also open
[the downloads page](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest) directly on the phone.

## 📺 LG TV

1. Create a free account on [webostv.developer.lge.com](https://webostv.developer.lge.com/).
2. From the TV's store install **Developer Mode**, sign in with the account and turn on **Dev Mode Status**: the TV restarts.
3. Open **Developer Mode** again, turn on **Key Server** and leave the app open.
4. In Palinsestra choose **LG TV**, type the **Passphrase** (six characters, capitals included) and press **Install**.
5. At the end turn off **Key Server**, but **leave Dev Mode Status on**: if you turn it off, the TV removes Palinsestra.

> [!IMPORTANT]
> On LG this is **not a permanent solution**. Developer mode lasts 1000 hours: before it runs out press **EXTEND** in **Developer
> Mode**. If it runs out, at the next restart [the TV removes the app](https://webostv.developer.lge.com/develop/getting-started/developer-mode-app);
> it does so also after ten restarts without a network, or
> [if you use the same account on another TV](https://forum.webostv.developer.lge.com/t/developer-mode-keeps-login-me-out-before-999h-run-out/6428).
> The only stable way is LG's store.

## 🩹 If something goes wrong

| What you see | What to do |
|---|---|
| The TV does not appear | same network for both (not the guest one); then **Not found? Type the address** |
| The code does not work | it changes every time you reopen the box: use the one you see now |
| It asks for the port | it is the number after the colon, next to the code on the TV |
| “Signed with another key” | there is already a Palinsestra created elsewhere: it has to be uninstalled, and its lists and preferences are lost |
| Fire TV without **Developer options** or without **ADB debugging** | it is probably a stick with Vega OS |
| **Install on a TV** is missing | the app was built without Go: update it with the [script](install-app.md) |
