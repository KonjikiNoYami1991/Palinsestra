<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 🧩 Connecting everything

[← All the guides](../README.md) · [The full path](roadmap.md) · [🇮🇹 Italiano](../collegare-tutto.md)

New words? [IP address, port, token, home network](words.md) are explained separately, together with
[how to find the address of a device](words.md#finding-the-ip-address-of-a-device).

You have several pieces of Palinsestra, or are about to: a computer, one or more TVs, some phones, perhaps the server. Here is **how to
make them work together** typing as little as possible on the TVs, and what each of the codes you meet is for.

## 🏠 The picture

```mermaid
flowchart LR
    P["📄 Your playlists<br>and TV guides"]
    subgraph home["🏠 The home network"]
        S["🗄️ Server<br>always on"]
        C["🖥️ Computer"]
        L["📺 LG TV"]
        A["🤖 Android TV, Fire TV"]
        T["📱 Phones"]
        K["🎞️ Kodi, VLC"]
    end
    P --> S
    S --> C
    S --> L
    S --> A
    S --> T
    S --> K
```

With the server, the lists come into the house **at a single point**. Without a server each device has its own, and they can still be
[kept the same](#-without-a-server-keeping-two-devices-the-same).

## 🔀 Two ways of having the channels

Each device can take the channels in two ways. **Choose one per device:** with both you would see every channel twice.

| | 🅰️ Watches from the server | 🅱️ Has its own lists, kept the same |
|---|---|---|
| Who connects to whoever provides the channels | only the server, once per channel even with three screens on | each device on its own account |
| If the server is off | nothing can be watched | everything works all the same |
| Shared favourites and reminders | ✅ | ❌ |
| Recording and watching the recordings | ✅ from the server, even with everything switched off | only where the app can do it by itself |
| Searching the whole guide, for days back and ahead | ✅ | as far as the device's own guide goes |
| VPN | the server's, chosen once for everybody | each has its own |
| Users who see only some groups | ✅ | ❌: everything reaches the device |
| Who decides groups and order | the server | each device, or the server |

**Our advice:** if you have a server, use 🅰️ everywhere. Keep 🅱️ for the device that must work even when the server is off, for example a TV
in the holiday home.

## 🔌 Connecting each device

The same preparation applies to all: the playlists are already in the server's page, as [Using the server](using-the-server.md#-playlists-and-guides)
explains.

**“Server address”** means the four numbers the server wrote at the end of the installation, for example `192.168.1.10`. Its page opens by
typing `http://192.168.1.10:8750` in the browser, with your numbers in place of these. Lost them?
[How to find them again](words.md#finding-the-ip-address-of-a-device).

### 🖥️ Computer

**Add playlist › Palinsestra server**, then the address and the token, or the address and **Link with a code**:
[the steps](using-the-server.md#️-connecting-the-app).

### 📺 LG TV

You do not type any token: the TV shows a code and you type it in the server's page.

1. On the TV open Palinsestra and choose **From a Palinsestra server**. If it already uses its own lists: **Manage** → **Use a Palinsestra
   server**.
2. Type the server's address: the numbers are enough, for example `192.168.1.10`.
3. The TV shows a **six-digit code**.
4. On the computer or the phone open the server's page, go to **Administration › Link a TV**, type the code and, if you like, choose for
   which user.

✅ **It worked if** the code disappears from the TV and the groups and the channels appear.

Details and differences: [LG TV](lg-tv.md#3-or-use-the-server).

### 🤖 Android TV, Google TV and Fire TV

As on the LG TV, with a code instead of the token:

1. On the TV: **Add playlist › Palinsestra server**.
2. Type the server's address (the numbers are enough) and choose **Link with a code**.
3. Type the six-digit code in the server's page, in **Administration › Link a TV**.

✅ **It worked if** the window with the code closes by itself on the TV and the channels arrive.

The steps key by key: [Android TV](android-tv.md#️-if-you-have-the-palinsestra-server) · [Fire TV](fire-tv.md#️-if-you-have-the-palinsestra-server).

**Without a server** an Android TV or phone can still have the [WorldLiveTV](worldlivetv.md) channels: **Add playlist › WorldLiveTV**, straight
from the device.

### 📱 Android phones and tablets

As on the TVs: **Add playlist › Palinsestra server**, the address and then **Link with a code**. No token to send around.

### 🎞️ Kodi, VLC and other players

Palinsestra is not needed: you give them the two links of **Other players: Kodi, VLC…**. [The steps for Kodi and VLC](using-the-server.md#-kodi).

### 🌐 A TV where nothing can be installed

If it has a browser, open `http://server-address:8750/tv`: it is the same interface as the LG TV, and it links with the same six-digit code. It is
the only way for Fire TVs with Vega OS. Tried in computers' browsers, never in those of TVs.

### 🔁 Way 🅱️: keeping the lists the same

On the device ask for the code (**Manage from your phone or computer** on the LG TV; elsewhere **Settings › Other devices › Link a device**). In the
server's page: **Linked devices** → **Search the network** → **Choose** → code → **Link**.
[What happens next](using-the-server.md#-keeping-the-tvs-and-the-other-devices-the-same).

## 🔑 Which code is which

There are many, and they are easily confused. None of them is the TV's PIN or the Wi-Fi password.

| You see it… | What it looks like | You type it… | What it is for | How long it lasts |
|---|---|---|---|---|
| at the end of the server's installation | long, letters and numbers: the **token** | in the server's page; in the apps only if you want to | controlling the server | until you change it: keep it safe |
| on the LG TV choosing **From a Palinsestra server**, in the apps with **Link with a code** | six digits | in the server's page, **Administration › Link a TV** | letting that device watch from the server | ten minutes, and it is used once |
| on TVs and apps, in **Manage from your phone or computer** or **Link a device** | six digits | in the phone's browser, or in the app or the server that manage that device | managing its lists from outside | once per device |
| on Android TV, in **Wireless debugging** | six digits, with a **port** beside them | in the helper, under **Install on a TV** | installing Palinsestra | changes every time the box is opened |
| on the LG TV, in the **Developer Mode** app | six characters: the **Passphrase** | in the helper, under **Install on a TV** | installing Palinsestra | as long as **Key Server** is on |
| you choose it yourself, in **Parental control** | a **PIN** of digits | wherever something is blocked | opening what you blocked | until you change it |

And the ports, that is the number after the colon in the addresses:

| Port | Who answers | When |
|---|---|---|
| `8750` | the server: page, links for the players, `/tv`, `/installa` | always |
| `8755` | a TV or an app: the page for managing its lists | while Palinsestra is open there |
| `8756` | the app that is handing out the installation files | while you keep that page open |

## ⌨️ Typing as little as possible on the TV

In order, starting from the most convenient:

1. **Do not type on the TV.** Put the lists in the server, or open on the phone the `:8755` page the TV shows you. On the TV all that is left to
   type is, at most, six digits or an address made of numbers.
2. **Use the phone as a keyboard.** The official apps work as remotes: Amazon's **Fire TV**
   ([it has a keyboard](https://digprjsurvey.amazon.co.uk/csad/help/node/GGKS6F6YNYGHK6YG)), **Google TV** for
   [Android TV and Google TV](https://support.google.com/androidtv/answer/6122465), **LG ThinQ** for LG TVs. For the last two we have not verified
   that the keyboard appears inside Palinsestra.
3. **Connect a keyboard.** Many TVs and many boxes accept a USB or Bluetooth keyboard: it depends on the model.
4. **Use your voice.** It is fine for finding an app in the store, not for addresses and passwords.

When you really have to type an address on the TV: `https://` can be skipped, and for the server the numbers are enough (`192.168.1.10`), without
the port if it is 8750.

> [!TIP]
> Give the server and the TVs a **fixed address** in the router (the entry is usually called “DHCP reservation” or “static IP”). That way the
> addresses saved among the phone's bookmarks are good for ever. [How to do it](words.md#giving-a-device-an-address-that-does-not-change).

## 🤝 What is shared

| | With 🅰️, watching from the server | Otherwise |
|---|---|---|
| Playlists, groups, order, numbers | decided in the server's page, the same for all | per device, or [kept the same](#-way-️-keeping-the-lists-the-same) |
| Favourites, reminders, films watched | [the same everywhere](using-the-app.md#favourites-and-reminders-on-several-devices) | per device |
| Recordings | the server makes them and you watch them from any screen | the app makes them, only while it is open |
| VPN | [the server's](using-the-server.md#️-the-servers-vpn), for everybody | each imports its own |
| Who sees what | the [server's users](using-the-server.md#-users), with addresses of their own, and its parental control | the [parental control](using-the-app.md#-parental-control) of each app |

## 🔁 Without a server: keeping two devices the same

It also works between an app and a TV, without a server in between: in the app open **TVs and other devices…**, choose the TV, type the code and
turn on **Keep the playlists the same**. It applies while both are on: [how it works](manage-from-another-device.md#keeping-the-playlists-the-same).

## 🔄 Keeping everything up to date

| Piece | How it updates |
|---|---|
| App on the computer | ready-made package: [run the command again](install-app.md#-updating). App you built, by itself: it tells you and installs with a click; the **Updates** button is always in the bar |
| Server | [from its page](install-server.md#-updating), in **Administration › Updates**: one click, or (with Docker) the command to copy |
| LG TV with the server | the interface comes from the server: once the server is updated, so is the TV |
| LG TV on its own, Android TV, Fire TV, phones | **Install on a TV** again, with the new file. They do not update themselves and do not tell you: the installed version is shown in **Settings › Updates** (on the LG TV in **Manage › Version and updates**) |

Update **the server first**, then the rest.

## 🔒 Three safety rules

- **Do not open ports on the router.** To watch away from home you need a VPN to your home: [Away from home](using-the-server.md#-away-from-home).
- **Tokens and links are passwords.** Whoever has one of the server's links watches your channels. If one gets out, change it.
- **On the home network the lists travel in clear text**, passwords included: do all this only on a network you trust, and turn the TVs' debugging
  off after the installation.

## 🩹 If the pieces do not talk to each other

| What happens | What to check |
|---|---|
| One device does not find the other | same network for both: not the guest one, no VPN turned on on the phone |
| The server's page does not open | [The page does not open](troubleshooting.md#the-page-does-not-open) |
| I see every channel twice | that device watches from the server **and** has lists kept the same: [remove one of the two](#-two-ways-of-having-the-channels) |
| The TV has changed address | it can happen when the router is switched off: give it a fixed address |
| The TV watches but does not record | it was linked with an old version: link it again with a new code |
| On the Mac the search finds nothing | at the first search allow access to the local network |

More: [Troubleshooting](troubleshooting.md).

---

**Next:** [Using the server →](using-the-server.md)
