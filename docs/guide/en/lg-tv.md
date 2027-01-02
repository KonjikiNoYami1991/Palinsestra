<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 📺 Palinsestra on an LG TV (webOS)

[← All the guides](../README.md) · [🇮🇹 Italiano](../tv-lg.md)

The TV app **works on its own** with your lists (M3U, JSON or XML links, or Xtream Codes). If you have the
[Palinsestra server](install-server.md) it can use that instead. Designed for webOS 22 and later.

> [!WARNING]
> Being tried out. The app has been installed and used on a real TV (webOS, UT8000 series) up to version 0.10.1, not in
> every part: see the [release notes](../../releases/0.10.1.md). **Install on a TV** towards an LG has been tried only with a simulated TV.

[The full path](roadmap.md) tells you where you are; here are the steps, **key by key**.

## 1. Install the app

LG lets you install apps of your own with the free **developer mode**. It is not a solution for ever: it lasts 1000 hours and
[has to be renewed](#-every-month-renew-developer-mode).

### What you need

New words? **Helper**, **ipk**, **IP address** and the keys of the remote are explained in [The words, explained](words.md).

- The TV connected to the **home network**.
- An **LG developer account**, free. Create it **on the phone or the computer**, not on the TV, at
  [webostv.developer.lge.com](https://webostv.developer.lge.com/): you need an email address and a password. Use a password you do not
  mind typing with the remote.
- A **helper** on the same network: a computer with [Palinsestra](install-app.md), an Android phone with Palinsestra, or the
  [server](install-server.md).
- The **`.ipk` file**: [where to download it](install-on-tv.md#-first-the-file).

### On the TV, with the remote

1. Press **Home** (the little house) and open **Apps**, LG's store.
2. Go to the **magnifying glass**, type `Developer Mode` and install the app with that name, by LG
   ([official page](https://webostv.developer.lge.com/develop/getting-started/developer-mode-app)).
3. Open it. It asks for the account's **email and password**: it is the only long thing to type on the TV. With the pointer of the Magic
   remote it is quicker than with the arrows.
4. Go to **Dev Mode Status** and press **OK**: the TV warns that it is going to restart. Let it.
5. When it is on again open **Developer Mode** once more. Now **Dev Mode Status** is **ON** and at the top you read **Remain Session**, the
   time left.
6. Turn on **Key Server**. The screen shows the TV's **IP address** and the **Passphrase**, six characters. **Leave the app open.**

### On the helper

1. Open **TVs and other devices… → Install on a TV or a phone…** and choose **LG TV**. With the server: open its page, section
   **Administration › Install on TVs and phones**.
2. The first time press **Choose the file…** and pick the `.ipk`. It is remembered for the next times.
3. The TV **appears by itself** in the list. Choose it. If it says that **Key Server** is off, go back to step 6.
4. Type the **Passphrase** exactly as it is: capitals and small letters count.
5. Press **Install Palinsestra** and wait. At the end the app opens on the TV.

✅ **It worked if** Palinsestra appears on the TV and asks where to take the channels from.

### On the TV again

7. Go back to **Developer Mode** and **turn Key Server off**.
8. **Leave Dev Mode Status on.** If you turn it off, the TV removes Palinsestra.

Palinsestra is now among the TV's apps, at the end of the row on the Home screen.

<details>
<summary><b>By hand, from the computer's terminal</b></summary>

You need [Node.js](https://nodejs.org/). Take steps 1 to 6 on the TV, then:

```sh
npm install -g @webos-tools/cli
ares-setup-device --add tv --info "{'host':'192.168.1.50','port':'9922','username':'prisoner'}"   # IP of the TV
ares-novacom --device tv --getkey          # asks for the passphrase
curl -fLO https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-tv-lg.ipk
ares-install --device tv palinsestra-tv-lg.ipk
ares-launch --device tv org.palinsestra.tv
```

In Windows use the **Command Prompt** (PowerShell may block the commands installed with npm).

**Creating the file yourself**, to try code newer than the release: in the Palinsestra folder run `node tv/webos/build.js`, then install the `.ipk` it leaves in
`tv/webos/build/`. To have the [VPN](#️-vpn-on-the-tv) too you need **Go** (`go.dev/dl`) and it
has to be created on Linux or macOS: Windows does not keep the permission to start the component, and the ipk comes out without it.

</details>

### ⏰ Every month: renew developer mode

> [!IMPORTANT]
> Developer mode lasts **1000 hours**, about 41 days. If it runs out, at the next restart
> [the TV removes the apps installed this way](https://webostv.developer.lge.com/develop/getting-started/developer-mode-app), and by then it
> can no longer be renewed: you start again from step 3.

1. With the TV connected to the network open **Developer Mode**.
2. Go to **EXTEND** and press **OK**: **Remain Session** starts from the beginning.

Set a **reminder on the phone every 30 days**. Two other things turn it off: ten restarts without a network, and
[the same account used on another TV](https://www.webosbrew.org/devmode/). Two TVs need two accounts. The only way without an expiry date would
be LG's store, where Palinsestra is not available today.

### If the installation goes wrong

| What you see | What to do |
|---|---|
| I cannot find **Developer Mode** in the store | search for the whole name; the store wants the TV to have accepted LG's terms of use |
| It does not accept email and password | they are those of the **developer** account: try signing in on LG's site from the computer |
| The helper does not find the TV | same network for both; then **Not found? Type the address**: it is the one shown by Developer Mode |
| It says that **Key Server** is off | turn it on and leave the Developer Mode app open |
| The Passphrase does not work | capitals and small letters count; `0` and `O`, `1`, `l` and `I` are easily confused |
| Palinsestra has disappeared from the TV | developer mode ran out or was turned off: redo the steps from 3. The lists have to be entered again, unless you use the server |

## 2. Add a list

1. Choose **From my lists**, then **Add a playlist** → **From your phone or computer**.
2. On the phone, connected to the same network, open the address shown by the TV (for example `http://192.168.1.50:8755`).
3. Type the six-digit code (only the first time) and add the list: paste the link, which is best to have on the phone already.
4. Tick the groups and channels you want, then press **Import**. Nothing gets in until you do.

✅ **It worked if** the groups and the channels appear on the TV, without touching the remote.

From the same page you choose the groups, change the order and set the **digital terrestrial numbers**, by region too:
[everything you can do](manage-from-another-device.md). It can be reached as long as the app is open.

### Everything with the remote

Without a phone or a computer you do the same things from the **Manage** entry, at the top of the groups:

| What | Where |
|---|---|
| Adding an M3U or Xtream Codes list | **Add a playlist**. `https://` can be left out, and what you typed stays if something goes wrong |
| Choosing what to import | it opens as soon as the list is added, and later from list → **Choose what to import**: **OK** ticks, **→** opens the single channels and the other choices, **Import** is at the top |
| Adding the [WorldLiveTV](worldlivetv.md) channels, without any link | **Add a playlist** → **WorldLiveTV**: **OK** on a list, then *The whole list* or the groups, and at the bottom *Add the chosen lists* |
| Turning on, renaming, moving, removing, changing link or password, setting a guide | open the list |
| Showing and hiding the groups | list → **Groups and channels**: **OK** shows or hides, *Show all* and *Hide all* are at the top |
| Finding a group among many | **↑** up to the top and type a word: the commands apply to those found |
| Hiding a channel, or giving it a number | group → channel → **Hide** or **Number…** |
| Moving a group or a channel | **→** on the group, or **OK** on the channel, then *Move*: ↑ ↓ and **OK**. To cancel, **→** again |
| Digital terrestrial numbers, by country and region | list → **Order and numbers of the channels** |
| Going back to how it was | list → **History**: **OK** on a version to see what changed, restore it or give it a name |
| Reading a list again right away | list → **Update now** |
| How often it updates, new groups, TV guide, User-Agent, user name and password, rules | list → **Other settings** |
| VPN | **VPN**; for a list, a group or a channel there is **Goes through** |
| Linking and unlinking other devices | **Manage from your phone or computer** |
| Choosing what the keys do while you watch | **Keys of the remote control** |
| Version of the WorldLiveTV add-on, updating it, going back to the previous one | **WorldLiveTV add-on** |
| Parental control | **Parental control**: a PIN, and groups, channels or whole playlists to block |
| Switching to a server | **Use a Palinsestra server** |

Two things cannot be done with the remote: reading a file from a **USB stick**, because
[LG does not allow apps to](https://forum.webostv.developer.lge.com/t/service-to-see-usb-storage/2820), and turning on
**synchronisation**, which is chosen in the linked Palinsestra app. The file of a VPN comes from the phone, from the computer or from a web
address.

The TV guide comes from the link named in the list. If it names many, the TV downloads only the 6 of the countries with the most visible
channels. Lists and guide are loaded again at every start and, unless you choose otherwise, every 12 hours.

The lists, passwords included, stay in the app's memory on the TV, unencrypted. From the phone to the TV they travel in clear text over the
home network: use a network you trust.

The comparison entry by entry between TV, phone and computer is in
[Managing the playlists](manage-from-another-device.md#-what-is-on-each-device).

## 3. Or use the server

1. Choose **From a Palinsestra server**. If the TV already uses its own lists: **Manage** → **Use a Palinsestra server**.
2. Type the server's address: the numbers are enough, for example `192.168.1.10`.
3. The TV shows a **six-digit code**.
4. On the phone or the computer open the server's page, go to **Administration › Link a TV** and type the code.

✅ **It worked if** the code disappears from the TV and the channels of the server arrive.

In *Who uses it* you can choose a user: the TV will see only their groups. To change the address press **OK** while it is connecting.

With the server you can try it even without installing the app: in the TV's browser open `http://192.168.1.10:8750/tv`.

| | App on its own | With the server |
|---|---|---|
| M3U and Xtream Codes lists, numbers | ✅ | ✅ |
| Grid TV guide | from 4 hours ago (from the catch-up days, for the channels that have them) to 36 hours ahead | from 7 days ago to 14 ahead, if the guide has them |
| Streams that ask for headers of their own | ✅ | ✅ |
| If one copy of the channel drops, moves on to another | no | ✅ |
| A single connection for several screens | no | ✅ |
| WorldLiveTV channels | ✅ | ✅ |
| Favourites and reminders | ✅, of this TV | ✅, the same as the app's |
| VPN for the channels you choose | ✅ | ✅ (the server's) |
| Recording, rules for series, watching the recordings | no | ✅ |
| Watching programmes that have already been on, if the list allows it | ✅ | ✅ |
| Xtream Codes films and series, with resume | ✅ | ✅ |
| Searching channels, films, series and programmes | ✅, in the next 36 hours | ✅ |

Recordings, films and series depend on what you allow the chosen **user**, in the server's page. A TV linked before this version watches
everything but does not record: link it again once with a new code.

Recordings are made by the server or the computer: LG [does not give apps](https://forum.webostv.developer.lge.com/t/webos-internal-storage-and-usb/27902)
USB sticks and disks, and a recording would stop as soon as you close Palinsestra.

### Favourites, reminders, catch-up, films and series without a server

From version 0.10.1 on, the TV and your lists are enough. The screens are the same as when there is the server.

- **Favourites**: **yellow** on a channel, or **→** on the channel and the first entry. From the phone: in the management page open the group,
  tap **⠿** next to the channel and choose **Add to the favourites**. The **★ Favourites** group appears above “All the channels”.
- **Reminders**: **→** on the channel, **OK** on a programme that has not started yet, **Remind me**. The notice comes two minutes before,
  **only if at that moment the TV is on Palinsestra**: LG [reserves the notices](https://webostv.developer.lge.com/develop/guides/notifications)
  for the system's apps, so nothing can appear when the app is closed.
- **Catch-up**: the past programmes marked **Watch again**. It needs a list that declares it (`catchup` in the M3U, archive in Xtream Codes).
- **Films and series**: they appear at the top of the groups if you have an Xtream Codes list. The first time the TV downloads the catalogue
  and it may take a while; then it keeps it aside and updates it with the list. **Continue watching** resumes from where you left off.

They stay on the TV even when you switch it off and when you update the app. **If you uninstall the app they are lost**, like the lists. With
parental control on, what is blocked stays blocked among films, catch-up and search too. Catch-up, films and series have been tried only with
made-up sources, never with a real subscription.

## 🔒 Parental control on the TV

Without a server: **Manage › Parental control**, then choose a PIN of 4 to 8 digits. You type it with the **numbers** of the remote or, if it has none,
with the **arrows** and **OK**.

- The groups for adults are blocked by themselves and do not even appear; you can choose to see them with a padlock. From there you also block groups,
  channels and whole playlists, or with **→** on a channel.
- Whoever types the PIN unlocks for the time they choose. When the app is opened again everything is blocked again. After five mistakes you have to
  wait, and switching the TV off does not get around it.
- With blocks on, **Manage** asks for the PIN too, on the TV and in the page on the phone. In that same page you find **Parental control**, to block
  and unlock; unlocking there does not unlock the TV.
- Do you already have blocks in the app on your computer or phone? [Send them to the TV](using-the-app.md#-parental-control) with the same PIN.
- **Forgotten the PIN?** On the TV it cannot be read back or removed: the only way is to uninstall the app and install it again, and **the TV's lists are
  lost too**.

With a server, [the server's parental control](using-the-server.md#-parental-control) applies, and the PIN is its own. The block concerns Palinsestra:
the TV's other apps are blocked from the TV's settings.

## 🛡️ VPN on the TV

The TV has no VPN of its own, but the app does: **only what you choose** goes through it (a channel, a group, a list, or everything), and the
rest of the TV does not notice. You need the `.ovpn` or `.conf` file of your service: see
[how to get it](using-the-app.md#adding-a-vpn).

Without a phone or a computer: **Manage** → **VPN** → **Add a VPN** → **From a web address**, if the file can be downloaded from a link.
Otherwise:

1. Connect the phone or the computer to the TV (see [above](#2-add-a-list)).
2. In the page that opens press **VPN**, choose the file and, if the service asks for them, type user name and password.
3. Press **Test**: the TV really connects and tells you whether it works.
4. Choose what goes through it: **Goes through** in the page of a list, or ⠿ next to a group or a channel. On the TV the **yellow** key on a
   group is enough; for a channel press **→** and choose **VPN…**.

The window says which way it goes now and why, and in one step you choose **this channel**, **the whole group**, **the whole playlist** or
**several channels** (with **OK** you send them through it or take them out, one by one). Next to what goes through a VPN it says **VPN**. The
VPN disconnects by itself half a minute after it is no longer needed; to close it sooner, **Manage** → **VPN** → the VPN → **Disconnect now**.

**Find the right VPN by itself** is off to begin with. Turn it on only for the channels you have the right to watch from where you are too, for
example with your subscription while travelling: if one does not open, the TV tries the VPN of its country and remembers it.

- **Prefer WireGuard** for 4K channels: on the processor of a 2024 LG it reaches about 280 Mbit/s, OpenVPN (AES) about 50. These are
  measurements of the encryption alone: with your service they may be lower.
- **File, keys and password** stay in the app's memory on the TV, unencrypted, like those of the lists. Whoever manages the TV from the phone
  cannot read them back.
- **With the server** the VPN is the server's: see [Using the server](using-the-server.md#️-the-servers-vpn).

## 🎮 Remote control

| Key | While watching | In the list |
|---|---|---|
| ↑ ↓ | next / previous channel | scrolls |
| CH+ CH− (if the TV passes them) | next / previous channel | page up / down |
| digits | go to the channel | go to the channel |
| 0 alone | back to the previous channel | back to the previous channel |
| OK | opens the list | watch |
| OK held | menu with all the functions and their keys | – |
| ← | opens the list (in films: 30 seconds back) | groups |
| → | bar with the commands: TV guide, channels, version, favourites, and with the server record (in films: 30 seconds forward) | channels; on a channel: its guide, with favourite, reminder, catch-up, VPN and link |
| green | TV guide | TV guide |
| yellow | adds to the favourites or removes from them | the same; on a group, with at least one VPN: its VPN |
| blue | search | search |
| CH+ CH− in films | 10 minutes forward / back | – |
| Back | stops and returns to the list | back to the video, or leaves |

With the server there is also **red**, which records or stops the recording; you can record from any programme of the guide too.

Up to 0.9.5, without a server, yellow on a channel opened its VPN: now it is in the bar (**→**), and you can put it back on yellow with
**Change the keys…**.

**CH+ and CH−**: LG [states](https://forum.webostv.developer.lge.com/t/cannot-press-channel-up-down-to-trigger-an-event/18008) that the TV does
not pass them to the apps. Palinsestra listens for them anyway, but rely on the arrows. The pointer and the wheel of the remote work too.

The numbers are the digital terrestrial ones if you chose them, otherwise those of the playlist (`tvg-chno`) or, if it has none, the position
in the list. If several channels have the same number, the one of the group you are in wins. Those chosen by hand in the app on the computer do
not reach the TV.

### Choosing what the keys do

You can change the keys of the “While watching” column, and the choice stays on that TV.

1. While you watch a channel hold **OK**: **Functions and keys** opens on the left, with everything you can do and the key that does it. With
   **OK** you run it right away. You also get there from **→** → **Keys**.
2. At the bottom choose **Change the keys…** (without a server it is also in **Manage** → **Keys of the remote control**).
3. Choose **Press the key to change…**, press it on the remote and then choose the function. If nothing happens, the TV keeps that key for
   itself.

- **Keys**: OK, ← and →, **held** too; ↑ ↓; the four coloured ones; Play, Pause, Stop and those for going forward and back. LG
  [lists](https://webostv.developer.lge.com/develop/guides/magic-remote) those that reach the apps: Home, volume and microphone do not. Many
  remotes do not have the coloured ones or the playback ones.
- **Functions**: command bar, groups and channels, TV guide, next and previous channel, last channel watched, version, technical info, audio and
  subtitles, sleep timer, data saving, VPN, link, pause, close, Manage, favourites, programmes of the channel and search. With the server also record and
  recordings.
- **Going back**: at the bottom of the page there is **Restore the starting keys**; if you change your mind, **Put my keys back**.
- **Back** and the digits cannot be changed, and one among OK and the arrows must always open the bar or the menu: that way you are never stuck.
- In films and catch-up the keys stay those of the table.

### Audio, subtitles and timer

While you watch press **→** (in a film **↑**) and choose:

- **Audio and subtitles**: the channel's tracks. With **OK** you change and hear the difference right away; **Back** returns to the video. The
  channel remembers it. Only the tracks the TV recognises appear: if there is just one it tells you. It does not read teletext and digital
  terrestrial subtitles. With live HLS, LG [states](https://webostv.developer.lge.com/develop/specifications/streaming-protocol-drm) only partial
  support for subtitles, meant for films.
- **Timer**: in 15, 30, 60, 90 or 120 minutes, or at the end of the programme. One minute before it warns you and you can postpone; then the
  video stops and the screen goes black. **The TV stays on**: LG
  [does not allow](https://forum.webostv.developer.lge.com/t/how-turn-on-and-off-the-tv-in-a-external-js-aplication/4385) apps to switch it off. If
  you want it to switch off, use the timer in the TV's settings.

The **picture format** (4:3, zoom, full screen) is changed in the settings **of the TV**, under the picture entry: LG
[does not leave it to the apps](https://forum.webostv.developer.lge.com/t/video-playback-fullscreen-issue/9362).

### Data saving: slow or metered lines

If the video stops because the line cannot cope, or you pay for what you use, choose how much the picture may weigh. It is off to begin with.

- **Where**: **Manage** → **Data saving**; while you watch, **OK held down** → **Data saving**; from the phone, at the bottom of the page of the lists. The
  channel on screen starts again right away with the new choice.
- **What you choose**: up to **720p**, up to **480p**, or **the lightest quality**. If the channel has nothing within that limit, it takes the lightest there is.
- **Channels in several versions** (HD, FHD, 4K…): the lightest opens by itself, but if you chose a version it stays that one.
- **Lists and guides** update by themselves once a day at most. **Update now** always works.
- **When it cannot help**: a channel broadcast in a single quality always weighs the same. The **technical info** tells you. A server in the house does not change
  things either: what you watch is downloaded from the same line anyway.
- **Recordings** stay at the best quality.
- If the TV uses a server, the choice applies to that TV.

An example measured on a test clip with five qualities: one minute weighs about 54 MB in 1080p, 18 in 720p, 7 in 480p and 2 in the lightest.

### Groups and channels while you watch

While you watch a channel press **OK** (or **←**): the list opens on the left, and the video carries on beside it.

1. It opens on the **group and channel you are watching**. With **↑ ↓** you scroll the channels: for each one you see what is on and how far it
   has got.
2. With **←** you move to the **groups**: as you scroll, the channels beside them change. With **→** or **OK** you go back to the channels.
3. **OK** on the channel and it changes. **Back**: you return to the video, and nothing has changed.

With very long lists hold the arrow: the longer you hold it, the faster it runs.

### TV guide

It opens from the **▦ TV guide** entry at the top of the groups, or with **→** and **OK** while you watch a channel: the coloured keys are not
needed. There is also the **green** key, which shows the group you are in. If the list has no guide the TV says so: the XMLTV link is added from
**Manage**, opening the list, in **Other settings**. There you can also choose one **by country**, without a link.

| Key | What it does |
|---|---|
| ← → | previous / next programme |
| ↑ ↓ | another channel, at the same time |
| ↑ from the first channel | goes to the buttons *Now*, *This evening*, *− 1 day*, *+ 1 day* |
| ⏪ ⏩ | three hours back / forward |
| digits | the selection goes to that channel |
| OK | what you can do with it: watch, reminder, catch-up and, with the server, record |
| Back | closes |

### If a channel drops or the network is missing

If a channel you were watching stops, you do not have to do anything. The app tries again right away, then every half a minute for half an hour, and
at once when the network comes back; meanwhile a notice stays on the screen. It waits by itself too when you switch the TV on and the Wi-Fi or the
server is not ready yet. If the site of one list says nothing, the channels of the others appear meanwhile. To go elsewhere just change
channel.

### Duplicate channels

Piazza Uno, Piazza Uno HD and the spare copy are **a single channel**, marked “3 versions”: while you watch, press **→** and choose **Version**:
the TV remembers your choice. If one does not start, it moves on to another by itself when the list says it is certainly the same channel. Regional
editions and “+1” channels stay separate.

The logos come from the sites named in the list and stay on the TV for a month. If a site does not give them, you see the channel's initials.

The signs some lists put in the names, such as Ⓖ or `[Geo-blocked]`, are not shown: the channel says “blocked by country”, and among its versions
it starts from a free one.

## Technical info and link of the channel

- **Technical info**: while you watch, **→** and then **ⓘ Technical info** (in films **↑**). Resolution, frames, codec and profile, HDR, audio and
  language, bitrate, buffer, type of stream and VPN stay on the screen until you press **Back**. The TV's player does not tell everything: what is
  not known is “not available”, never estimated.
- **Link**: while you watch, **→** and then **Link**; from the list, **→** on the channel and **Show link**, without starting it. User name,
  password and token are covered: **Show all** uncovers them and draws a **QR code** to point the phone at. The TV makes the code, the link goes
  to no service. **Where does it lead?** follows the site's redirects up to the final address.
- If the TV uses a server, you see the server's link. The provider's one is shown only to a user who is allowed to see it.

## 🔐 Protected channels (DRM) and DASH

They open like the others. The channels marked **DRM** (**DRM?** if it is only found out by opening them) are decrypted by the TV's official
module, Widevine or PlayReady, with your service's licence: Palinsestra bypasses nothing and these channels **cannot be recorded**. La7, Canale 5
and TwentySeven started on a real TV (webOS, UT8000 series).

- **VPN**: if the channel uses one, the pieces of the video and the licence go through it too.
- **With the home server**: you need the app from version 0.9.1 and an updated server. Browsers grant DRM only to secure pages, and a home server
  over HTTP is not one: that is why the page goes through the app on the TV. If you open the server's page in the TV's browser, protected channels
  stay closed. Tried in a browser, never on a real TV.
- **`udp` and `rtp` of the home network** (multicast): the TV receives them, if it is connected to the network where they arrive. Never tried on a
  real TV.

## YouTube and Twitch

**YouTube** and **Twitch** channels are watched inside Palinsestra, with the service's official player, advertising included. The first time you press **OK** to accept it, then
they start by themselves. The keys stay the usual ones: arrows to change channel, OK for the list, Back.

- The player cannot be covered: when the bar or the list opens it shrinks to make room, and when the guide takes the whole screen it stops.
- Its buttons, such as “Skip ad”, are pressed with the **pointer** of the remote (Magic Remote). Without a pointer the advert ends by itself.
- **Twitch** without a server takes up a page of its own: ↑ ↓ change channel, OK or Back return to the list. With the server Twitch's video is started with the pointer if it stands still, and you need the app for LG TVs, not the browser.
- The VPN, recording and the choice of audio and subtitles do not apply there. A channel with a VPN chosen asks for OK every time.
- If the same channel also exists in an open version (same `tvg-id` and same name), that one starts; the other is in “Version”.
- After version 0.10.1 you can also **follow a YouTube channel**, with its live stream and latest videos: [how](using-the-app.md#following-a-youtube-channel).
- **Twitch** may take up to a minute to start.
- **If the video stands still**, a message says so and OK starts it. If that is not enough, or if YouTube asks to sign in to confirm that you are not a bot, OK opens the YouTube or Twitch app. The sign-in cannot be done inside Palinsestra.
- **When it does not work**, the reason is written there and with OK the service's app or the TV's browser opens. It happens if the broadcaster does not allow it, if it is not live, or if
  the link has only a name (`youtube.com/@name`, `youtube.com/c/name`) that YouTube does not tie to a channel with certainty: with the channel's code (`youtube.com/channel/UC…`) it always works.

Tried in a browser that imitates the TV, with the real France 24; not yet on a real TV.

## What you cannot watch

- `rtsp`, `rtmp`, `mms` and `srt` addresses: the TV cannot read them. They stay in the list and, if you open them, the reason is written there.
- Channels protected with FairPlay (Apple) or with systems the TV does not have, those with keys the broadcaster has not published, and Smooth
  Streaming ones if they are protected, have headers of their own or go through a VPN.
- Recordings **without a server**: apps for LG TVs cannot use USB sticks nor work while closed.
- Does a channel stay black or silent? The TV does not know that format (for example DTS audio). There is no conversion.
- Huge lists: the app on its own stops at 100,000 channels per list.
