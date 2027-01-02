<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 🧩 WorldLiveTV channels

[← All the guides](../README.md) · [🇮🇹 Italiano](../worldlivetv.md)

Have you just installed Palinsestra and have no list of your own? If you are in Italy, the lists of **WorldLiveTV** are the easiest way to see
something right away. This page starts from the freshly installed program and gets to the first open channel.

> [!NOTE]
> WorldLiveTV is an **independent** project: Palinsestra is not part of it, is not approved by its authors and includes neither its lists nor its
> component. You turn them on, and the component is downloaded from its authors only when you use those lists. Which channels you may watch is decided
> by the broadcasters: respect their terms, including those about the country you are watching from ([legal notes](../../LEGAL_NOTES.md)).

## What it is, in two lines

[WorldLiveTV](https://worldlivetv.github.io/) is a free component for the **Kodi** program: it gathers TV and radio channels, mostly Italian, with the TV
guide. On its site the authors write that it works “on Italian territory, according to the broadcasters' rules”, that it is distributed under the
GPL-3.0 licence or later and that they are not responsible for the use that is made of it.

Its lists have a peculiarity. Many channels do not have a real address, but a reference like this:

```text
plugin://plugin.video.wltvhelper/?play/broadcaster/Name of the channel
```

It means: “ask the WorldLiveTV component where this channel is right now”. An ordinary player cannot do it. Palinsestra can: it downloads that component
from its authors and asks it the question in Kodi's place. **You do not need Kodi.**

The component is written in the **Python** language, so the device must have Python. It is the only extra piece, and almost always Palinsestra's
installation takes care of it.

## 1. Where it works

| Where you watch | Does it work? | What you have to do |
|---|---|---|
| **Windows** computer, app built on your computer | ✅ | nothing: the installation has already prepared Python |
| **Linux** computer, app built on your computer | ✅ | nothing |
| **Windows**, **Mac**, **Linux** with the [ready-made package](install-app.md#-ready-made-packages) | ✅ with Python | install Python 3.10 or later and its `requests` module: the package does not contain them |
| **Mac**, app built on your computer | ✅ | nothing: the installation prepares Python inside the app. If it cannot: [below](#on-a-mac) |
| **Android TV**, **Fire TV**, **Android** phones and tablets | ✅ | nothing: Python is inside the app. **Being tried out**, see below |
| **LG TV** | ✅ from version 0.8.6 of the app | nothing: Python is inside the app. **Being tried out**, see below |
| **Kodi**, **VLC** and other players | only through the **server** | [With the server](#with-the-server) |
| **iPhone** and **iPad** | only through the **server** | as above |

**On Android** the app carries its own Python (which is why it weighs about 19 MB more, about 64 in all): **Add playlist › WorldLiveTV** works as on the
computer, even with just the remote. The WorldLiveTV component is not in the app: it is downloaded from its authors the first time, so you need the
Internet. This part was built but **never started on a real device**: if you try it, [tell us how it went](troubleshooting.md#asking-for-help).

**On the LG TV** the same applies: Python is in the app, the component is downloaded the first time. You start from **Manage › Add a playlist ›
WorldLiveTV**, with the remote, or from the page that opens on the phone, under **Type of list**. Channels protected by DRM, for example La7, open with the
[TV's official module](lg-tv.md#-protected-channels-drm-and-dash). Python and the component started on a real TV; the complete app was tried only in a
browser.

## 2. Check that everything is ready

On the computer, open Palinsestra and go to **Settings › Backup and checks**. Under **WorldLiveTV channels** press **Check if they work**.

- ✅ If you read **All ready for the WorldLiveTV channels**, move on to point 3.
- Otherwise the app writes what is missing: the solution is in the table [at the bottom](#if-a-channel-does-not-start).

### On a Mac

If you built the app on the Mac, the installation prepares by itself a Python with the `requests` module, **inside the app**: it does not touch the rest of the Mac. Did you install
before 29 December 2026? Run the installation command again, or update from the app: it adds it.

With the ready-made package, or if the check still says that something is missing: you need Python 3.10 or newer with `requests`. Open the
[Terminal](words.md#opening-the-terminal) and paste one line at a time, pressing **Enter** after each:

```sh
brew install python
python3 -m pip install --break-system-packages requests
```

If the first one answers “command not found”, [Homebrew](https://brew.sh/) is missing: Palinsestra's command for the Mac installs it, or the line at the
top of that page does. Then close and reopen Palinsestra and run the check again.

<details>
<summary><b>If you installed by hand, without the command</b></summary>

| System | What to do |
|---|---|
| **Linux** | `sudo apt install python3 python3-requests` |
| **Windows** | install [Python](https://www.python.org/downloads/), then in a new terminal: `py -3 -m pip install requests` |

If you moved the program, also copy next to it Palinsestra's `sidecar/wltv_resolver` folder, with the same names (`sidecar`, and inside it
`wltv_resolver`).

</details>

## 3. Choose the lists

**You do not have to look for any link.** The lists are not inside Palinsestra: the WorldLiveTV component asks its authors' service for them at that moment,
as it does inside Kodi.

> [!IMPORTANT]
> The WorldLiveTV service answers **only from Italy** (the authors write so on their [site](https://worldlivetv.github.io/)). From abroad the list does not
> arrive.

1. In Palinsestra press **Add playlist**.
2. Choose **WorldLiveTV**, the first entry. You do not see it? The component is not on that device: look at the [table above](#1-where-it-works).
3. Wait for the list. **The first time it may take a minute**: Palinsestra is downloading the component from its authors.
4. **Tick the lists** you want. Where there is an arrow you can open the list and tick only some **groups** of channels: fewer groups, a lighter list.
5. Press **Add**.

✅ **It worked if** **WorldLiveTV** appears among the playlists, with the groups on the left and the channels in the middle.

**It updates by itself.** The playlist is not a frozen copy: Palinsestra asks WorldLiveTV for it every 12 hours, so the channels added, removed or moved by
its authors arrive without doing anything.

**Changing the choices later.** Open the **Playlist manager**, right-click the **WorldLiveTV** playlist (on a touch screen: hold it) and choose **WorldLiveTV
lists and groups…**. You find your earlier ticks: change them and press **Save**. On the server: in its page, in **Playlists**, press **Choose or change the
WorldLiveTV lists**, change the ticks and press **Save the choices**. On the LG TV: **Manage**, the playlist, **Lists and groups of WorldLiveTV**. TVs and phones
linked to the server see the change by themselves.

Do you read that the WorldLiveTV service is not answering? Check the connection, that you are in Italy and without a VPN to another country, then press **Try
again**.

## 4. Open the first channel

Click on a channel.

- **The first time it takes a while**, even a minute: Palinsestra is downloading the component from its authors. If you read that it is still downloading it,
  wait and try again. It happens only once.
- ✅ **It worked if** the video starts. From then on the channels open in a few seconds.
- One channel does not start and the others do? It usually depends on the broadcaster's site: see [at the bottom](#if-a-channel-does-not-start).

**How it updates.** You do not have to do anything: the component checks by itself, at start-up and every 6 hours, whether the authors have published a new one
and downloads it. If an update does not succeed, the previous one stays in use and it tries again after a few minutes.

To see which version you have, when it checked and how it went, open **WorldLiveTV add-on**:

| Where | How to get there |
|---|---|
| App on the computer | **Updates** button above the channels, or **Settings › Updates** |
| App on Android | **Settings › Updates** |
| Server | **Administration › Updates**, for administrators only |
| LG TV without a server | **Manage › WorldLiveTV add-on**, with the remote or from the phone |

- **Update now** checks and installs right away, without waiting.
- **Go back to the previous version** is for when the channels no longer work after an update. The version just discarded is set aside: the automatic check skips
  it until a newer one comes out. If you want it back, press **Update now**. The button is there only when a previous version is left: the first time there is none
  yet.

> [!NOTE]
> **What was tried** (29 December 2026, from a home network in Italy, with component 1.2.14). Palinsestra received the real list: 11 lists, with the same groups
> Kodi 21 shows. Of 17 channels tried, 13 gave an address that answers; 2 were off at the source, 2 go through YouTube and Twitch: since then those open with the
> [official player](using-the-app.md#️-youtube-and-twitch-channels), but those two channels were not tried again. What was checked is the answer, not the picture on
> the screen. On Android this part has not been started on a real device yet: if you try it, [tell us how it went](troubleshooting.md#asking-for-help).

## The TV guide

It comes by itself: you do not have to add anything. A WorldLiveTV list brings two guides along, downloaded from the sites of those who make them:

1. the one WorldLiveTV itself uses, from [epg-guide.com](https://epg-guide.com/), free and made anew every morning;
2. the one for Italy by **Rytec**, which fills the gaps and stays if the first does not answer.

- **Had you already chosen one?** It stays first: these only fill the empty channels. On the LG TV without a server, instead, the guides you choose apply in place
  of these.
- **How many channels it covers**: on 1 January 2027, on the DTT list, 67 channels out of 157 have real programmes, the most watched national ones among them (60 with
  Rytec alone); 51 out of 129 of Pluto TV and 15 out of 112 of Rakuten TV. Still empty are La7 Cinema, QVC, the regional TGR, Bloomberg, France 24, the RaiPlay channels,
  Samsung TV and almost all the radios and local TVs: for them the guides have nothing, or just a text saying the guide is not available, which Palinsestra discards. Better
  empty than wrong.
- epg-guide.com allows few downloads per hour: Palinsestra fetches it once or twice a day.
- On the server, to do without it: `PALINSESTRA_WLTV_GUIDE=no`.

## The channels' logos

These come by themselves too, for every list. Palinsestra uses the logo written in the list; if it is missing or no longer opens it tries that of the TV guide, then looks up
the address in the public collection of [iptv-org](https://github.com/iptv-org/database). If the channel is not recognised with certainty the initials stay. On 1 January 2027,
in the DTT list, 141 channels out of 157 have a logo that opens. Your device loads the images from the sites that host them: there is none inside Palinsestra.

On the server, not to use the collection: `PALINSESTRA_LOGOS=no`.

## With the server

With the [Palinsestra server](install-server.md) the WorldLiveTV channels work on **all** devices: LG TV, Android TV, Fire TV, phones, iPhone, Kodi. Python is on the server,
and the others receive an ordinary channel.

1. **Turn the component on, on the server.** If the server is installed with Docker, in its [terminal](words.md#opening-the-terminal), from the `Palinsestra` folder:

   ```sh
   install/server-docker.sh --worldlivetv
   ```

   If it is installed **without Docker**: `sudo install/server-linux.sh --worldlivetv`. If it is in the **Proxmox container**, from Proxmox's Shell, with the number of your
   container: `pct exec 100 -- /root/Palinsestra/install/server-linux.sh --worldlivetv`

   It works even if the server is already installed: it updates it and adds the component. Later updates keep it.
2. **Choose the lists in the server's page.** Open it ([how](using-the-server.md)), go to **Playlists** and press **Choose or change the WorldLiveTV lists**: tick lists and
   groups, then **Add the chosen lists**. No link to look for.
3. **Connect the devices to the server**: [how, for each one](connect-everything.md#-connecting-each-device).

✅ **It worked if** on the TV you open one of those channels and it starts.

<details>
<summary><b>Docker, by hand, without the script</b></summary>

1. Generate a random token: `openssl rand -hex 32`
2. In `server/.env` remove the `#` in front of the last two lines and complete the second:

   ```ini
   PALINSESTRA_WLTV_URL=http://wltv:8765
   PALINSESTRA_WLTV_TOKEN=the-token-just-generated
   ```

3. From the `server` folder:

   ```sh
   mkdir -p data-wltv
   docker compose --profile wltv up -d --build
   ```

</details>

**By hand, without Docker and without the script**: the component is started separately and the server is told about it with `PALINSESTRA_WLTV_URL` and
`PALINSESTRA_WLTV_TOKEN`. The details are in the [technical reference](../../../sidecar/wltv_resolver/README.md).

## What it cannot do

- **Channels protected by DRM** open with the system's official module, if the site grants the licence
  ([how it works, and what the **DRM?** sign means](using-the-app.md#-protected-channels-drm)). Palinsestra does not get around any protection.
- Some channels can be watched only from their own country.
- If a site changes, the channel may stop until WorldLiveTV updates its component. The update arrives by itself.
- On iPhone and in Kodi or VLC, without the server, these channels do not open. On Android and on the LG TV they do: everything is inside the app.

## If a channel does not start

| Message | What to do |
|---|---|
| For the WorldLiveTV channels a piece of Python (“requests”) is missing | with the ready-made package install Python and `requests` ([commands](#2-check-that-everything-is-ready)); if you built the app, run its installation command again. On a Mac: [On a Mac](#on-a-mac) |
| The Python on this computer is too old | as above |
| Python 3 not found | as above, then reopen the app |
| The WorldLiveTV component is incomplete, or is missing here | the program was moved without its `sidecar` folder: run the installation command again |
| The server lacks the WorldLiveTV component | add it: [With the server](#with-the-server), step 1 |
| Still downloading the WorldLiveTV component | wait a minute: it happens only the first time |
| After an update of the add-on several channels do not work | **Go back to the previous version**: [here is where](#4-open-the-first-channel) |
| The WorldLiveTV component was not downloaded | check the Internet connection, then open the channel again |
| This channel broadcasts only to its own country | you appear to be abroad: turn off the VPN |
| The channel's website did not answer in time | try again later |
| The WorldLiveTV channel is not available right now | try another version, or later |
| The channel's website gave an answer the WorldLiveTV component does not understand | try again shortly; if it goes on, the site has perhaps changed: try again in a few days |
| Channel protected by DRM | it can be watched in the app (on Linux, and on a Mac if it does not start inside, in a separate window) and in the app for LG TVs, not in the browser from the server's page: Canale 5 and La7, for example |
| WorldLiveTV link not recognised | update the playlist |
| In Kodi this channel opens with another add-on | Palinsestra can open the YouTube and Twitch ones, not the others |

---

**Next:** [Troubleshooting →](troubleshooting.md)
