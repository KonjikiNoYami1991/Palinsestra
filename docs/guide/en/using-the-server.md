<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 📡 Using the server

[← All the guides](../README.md) · [🇮🇹 Italiano](../usare-server.md)

You use the server from a **web page**, opened in the browser of a computer, a phone or a tablet connected to the same home network. There you **watch** channels, guide, films and recordings,
without installing anything; in **Administration** you run it. Meanwhile it keeps serving TVs, apps and players. In the bar at the top of the browser type:

`http://SERVER-ADDRESS:8750`

In place of `SERVER-ADDRESS` go the four numbers the script wrote at the end of the installation, for example `http://192.168.1.10:8750`. You no longer have them?
[How to find them again](words.md#finding-the-ip-address-of-a-device). The words you do not know are in [The words, explained](words.md).

[Signing in](#-signing-in) · [Watching in the browser](#-watching-in-the-browser) · [Playlists and guides](#-playlists-and-guides) · [Connecting the app](#️-connecting-the-app) ·
[Kodi](#-kodi) · [Other players](#-vlc-and-other-players) · [Users](#-users) · [Parental control](#-parental-control) · [Recording](#️-recording) ·
[Settings](#️-general-settings) · [Updates](#-updates) · [Backup](#-backup) · [Away from home](#-away-from-home)

---

## 🔑 Signing in

![The server's sign-in page](images/server-sign-in.webp)

You need the **administration token**: a long line of letters and numbers, written at the end of the installation. Copy it and paste it in the box, without spaces before or after.

✅ **It worked if** the list of the channels appears. The first time it is empty: open **Administration** in the menu, where you find **Playlists**, **EPG guides**, **Users** and everything else. The
**Search a setting** box takes you straight to the right entry.

To read the token again, in the server's terminal:

| Installation | Command |
|---|---|
| Docker | `cat server/data/server-token` |
| Without Docker | `sudo cat /var/lib/palinsestra/server-token` |

It is a password: whoever has it controls the server. The players receive **another one**, which only allows watching and is already inside the addresses you copy.

## 🍿 Watching in the browser

![The page for watching](images/server-watch.webp)

Choose a group, then a channel: the video starts beside the list. In the menu there are also **TV guide**, **Films** and **Series** (if your lists have them) and **Recordings**. The search at the top
finds channels, programmes and films together.

- **While you watch**: favourites, recording, watching from the start, full screen, tile above the other windows. If you open another section the video stays in a corner.
- **Sleep timer** (the moon in the video's bar): in 15, 30, 60, 90 or 120 minutes, or at the end of the programme if there is a guide. One minute before it warns you, with **Snooze 15 min** and
  **Cancel**, then it turns the volume down little by little and stops the video.
- **Picture format** (the rectangle with the arrows): automatic, 16:9, 4:3, fill, stretch. Reloading the page brings back automatic. It is not there on YouTube and Twitch channels: there the picture
  belongs to their player.
- **Technical information**, below the video (on the phone **Information**, among the buttons): resolution, frames, codec, HDR, audio, bitrate, buffer, VPN, and whether the server is converting.
- **With the keyboard**: up and down arrows to change channel, space to pause, **F** for full screen, **M** to mute, **R** for the picture format, **I** for the technical information.
- **On another device** you do not need the token: open the page and type the code it shows in **Administration › Link a TV**. Or send each [user](#-users) **their address for watching in the browser**:
  they see only what you allow, and no administration.

**If the browser does not know the format** (Dolby, HEVC, MPEG-2 of older channels, many MKV films) the server takes care of it, converting it on the fly. Audio weighs almost nothing. Video instead
keeps the processor busy, so at most two are converted at a time: the number is changed in **Administration › Settings**. TVs, apps and players always receive the original stream.

**What does not work in the browser**: channels protected by DRM (browsers unlock them only in HTTPS pages, and the home server is over HTTP) and `udp://` or `rtsp://` addresses. They stay in the list,
with the reason written beside them: watch them with [the app](#️-connecting-the-app) or, the protected ones, with the [app for LG TVs](lg-tv.md). Protected channels have the **DRM** sign next to the name, or
**DRM?** if it is only found out by opening them ([what it means](using-the-app.md#-protected-channels-drm)).

**Where each channel comes from** is told by a sign: **YouTube** or **Twitch** if it is watched with their player and, if you have more than one playlist, the name of the one it comes from. It is the same
in the app and on the TV.

**YouTube channels** are watched in the page with YouTube's official player, advertising included: the first time it asks you. If the broadcaster does not allow it, or if the link has only a name
(`youtube.com/@name` or `youtube.com/c/name`) that YouTube does not tie to a channel with certainty, you find **Open on YouTube**. A link with the channel's code (`youtube.com/channel/UC…`) always opens in the page. **Twitch** lets itself be shown only in
HTTPS pages: with the home server over HTTP it opens in a separate tab. In `/admin` you can also add a [YouTube channel](using-the-app.md#following-a-youtube-channel), with its live stream and latest videos.

## 📥 Playlists and guides

![The playlists on the server](images/server-playlists.webp)

1. In **Playlists** choose the type of list (link, Xtream Codes, FTP or WebDAV, file), type the [link](words.md#-channels-and-lists) or the login and press **Add playlist**. The list of groups and
   channels opens: [choose what to import](#choosing-what-to-import). To take everything without choosing, first untick **Choose groups and channels before importing**.
2. If the playlist has no guide, add one in **EPG guides** (XMLTV format, `.gz` and `.xz` too). Without a link, open **Choose a guide by country** ([how it works](playlists.md#adding-a-tv-guide)).
3. **No list, or do you also want the WorldLiveTV channels?** Below there is **Choose or change the WorldLiveTV lists**: you tick lists and groups, without links. Its component is needed on the server:
   [how to turn it on](worldlivetv.md#with-the-server).

✅ **It worked if** the playlist appears in the list with its channels. The first reading of a large list may take a few minutes.

To use a **file**, first copy it into the `playlists` folder inside that of the data (`server/data/playlists`, or `/var/lib/palinsestra/playlists`): for safety the server reads only from there.

### Choosing what to import

As in the app: until you press **Import** no channel gets in.

- Tick whole groups, or open a group with **▸** and tick the single channels.
- **Search** among the groups or the channels, then **Only these**, **Add these** or **Remove these**.
- **Skip the channels already present** leaves out those you already have from another playlist.
- For many in a row: tick the first, then Shift+click the last. On the phone, **⋯** next to the last.
- At the bottom you decide whether to import by itself the groups the list adds in the future.

**Do not import** removes the playlist. If you close the page halfway, the playlist stays **waiting**: pick it up again from **Choose what to import**. To change your mind later press **Groups and
channels** next to the playlist.

The server connects to the source **only once** per channel: if three TVs watch the same one, the provider sees one connection. If a version drops it moves on to another of the same channel, without the
player noticing.

In **Other players: Kodi, VLC…** you find the two links to give to the players:

![The addresses for the players](images/server-addresses.webp)

> [!WARNING]
> These links are private too: whoever has them can watch your channels.

### Removing the duplicates

**Administration › Duplicates** lists the channels repeated among your playlists. The **certain** ones are hidden in one go with **Hide all the certain ones**; the others, such as similar names, regional
editions and the **+1** ones, are looked at one by one: **Hide** if they are the same, **Keep separate** if they are not. The original playlists do not change: with **Undo**, or from **Hidden entries**,
everything comes back.

### Joining the playlists into one

In **Administration › Derived playlists** you create a **child**: a copy of one or more playlists, the **parents**, that keeps updating. For each parent you choose what to do with new channels: include them,
ignore them or approve them yourself. The parents are usually turned off, otherwise you would see the channels twice: they update the child even when off. If you later delete a parent, its channels stay in the
child as still copies. To change single channels you still need the [app's editor](playlists.md#creating-a-child-and-editing-it), which works on the app's playlists and not on the server's.

### The link of a single channel

In **Channels and links** search for the channel and press **Link**. For every version you find two addresses to copy:

- **Server link**: good for any player in the house;
- **Original link**: the provider's, written in your playlist.

User name, password and token are covered by `***` until you press **Show all**. **Copy** always takes the whole link.

### Groups, order and numbers

**Groups and channel order** opens the same page that manages the TVs: hide the groups you do not watch, drag to change the order, set the
[television numbers](manage-from-another-device.md#tv-numbers-lcn). It applies to everybody who uses the server.

## 🔄 Keeping the TVs and the other devices the same

Do you have Palinsestra with **its own** playlists on an LG TV, an Android box, a phone or another computer? The server can keep them the same as its own. It is always on, so the change also reaches whoever is off
at that moment, as soon as they open Palinsestra again.

![The linked devices](images/server-devices.webp)

1. On the device ask for the code: on the LG TV **Manage from your phone or computer**, elsewhere **Settings › Other devices › Link a device**.
2. In the server's page, in **Linked devices**, press **Search the network** and then **Choose**.
3. Type the code and press **Link**.

✅ **It worked if** the device appears among the linked ones and its playlists match the server's.

The first time the playlists are joined, without duplicates and without deleting anything. Then every change travels in both directions. If the same thing changes on both sides, the server's applies.

- **It decides groups and order itself**: that device receives the lists, but hidden groups, order and lists turned off stay its own.
- **Do not keep the same**: it stays linked, but no longer receives or sends anything.
- A playlist removed on one side does not disappear from the other: the page asks you what to do.
- Files, derived playlists and favourites stay out.

> [!NOTE]
> Devices that already watch [from the server](#️-connecting-the-app) do not need it: they would see every channel twice.

> [!WARNING]
> The device also receives addresses and passwords of the playlists, unencrypted: do it only on the home network. Whoever uses it sees everything, even the groups you have hidden from [a user](#-users).

It does not find it? Open the page with the server's IP address, not with a name, or type by hand the one shown with the code.

## 🖥️ Connecting the app

1. In the app: **Add playlist › Palinsestra server**.
2. Type the address (for example `192.168.1.10`; if the port is 8750 you can leave it out) and the token.

✅ **It worked if** the channels of the server appear in the app.

**Without a token, with a code.** Handy on Android TV, Fire TV and phones: type only the address and choose **Link with a code**. The app shows six digits, which you type in the server's page, in
**Administration › Link a TV**, choosing a user if you like. The app receives the permission to watch and to record, never the administration token.

![Connecting the app to the server](images/connect-server.webp)

The administration token will do, which the app uses once and **does not keep**: it is left only with the permission to watch and to [record](#from-the-apps-guide). You can also paste the complete address of the
playlist, for example that of [a user](#-users). The channels update every hour.

From then on the app has everything the server offers: channels and guide, [catch-up](using-the-app.md#️-tv-guide-and-reminders), [films and series](using-the-app.md#-films-and-series) of its Xtream Codes lists,
recordings and rules. Favourites, reminders and films watched are [the same on all devices](using-the-app.md#favourites-and-reminders-on-several-devices).

## 📺 Kodi

You need the free **PVR IPTV Simple Client** component. The names of the menus may change a little with the version; here it is Kodi 20 or later.

1. **Settings › Add-ons › Install from repository › PVR clients › PVR IPTV Simple Client**, then **Install**.
2. Open **Configure**, then **Add add-on configuration**.
3. In **General**: *Location* → **Remote path**; in *M3U play list URL* the link of **Copy playlist**.
4. In **EPG**: *Location* → **Remote path**; in *XMLTV URL* the link of **Copy guide**.
5. Confirm and restart Kodi.

✅ **It worked if** the channels are in Kodi's **TV** section.

Typing those links with the remote is a penance: the **Kore** or **Yatse** app on the phone, which pastes the text, is a better idea.

<sub>Source: [the component's page on the Kodi wiki](https://kodi.wiki/view/Add-on:PVR_IPTV_Simple_Client).</sub>

## 📱 VLC and other players

- **VLC**: **Media › Open Network Stream** and paste the link of the playlist. VLC does not show the TV guide.
- **Other players** on phones, tablets and TVs: look for “add M3U playlist from URL” and, for the guide, “EPG URL” or “XMLTV”.

## 👥 Users

![A user's preferences](images/server-users.webp)

Optional. In **Users › Add a user** type a name and you get **addresses of their own**, to put on their devices. For each one you choose:

- the **groups to hide**;
- whether they **see the original link of the channels**: off at the start, because it may contain the login of your subscription. Without it, their devices show the server's link. The same applies to whoever uses
  the common address;
- whether they **see the recordings**, whether they can **record** and whether they see **films and series**. Users from whom you had already hidden groups start without films and without recording: you decide
  whether to turn them on.

**Change their addresses** makes the old ones useless: handy if a link ended up in the wrong hands or you lost a phone.

> [!NOTE]
> Hiding a group does not lock it: whoever knows the common address sees everything. To those who must see less give only theirs, and to lock something use [parental control](#-parental-control). These users are
> also separate from the app's.

## 🔒 Parental control

**Administration › Parental control.** What you block asks for a **PIN** on TVs, browsers, apps and any other player linked to this server: it is the server that does not send the channel, so knowing its address is
not enough. To begin with it is off and blocks nothing.

1. Choose a PIN of 4 to 8 digits, type it again and press **Turn parental control on**. The **groups for adults** are blocked by themselves: they are recognised by their name, and you can add other words.
2. In **Search a channel, a group or a playlist to block** find what you want and block it. Further down, **Blocked now** lists everything.
3. The groups for adults do not even appear until the PIN is typed. To see them in the lists with a padlock, untick **Do not even show them until the PIN is typed**. Everything else you block always stays visible, with the padlock.

✅ **It worked if** on the TV or in the browser, opening a blocked channel, you are asked for the PIN. On the TV you type it with the remote, on a number pad on the screen.

- Whoever types the PIN unlocks for the time they choose, on that device only. After several mistakes you have to wait before trying again.
- On the LG TV and in the page for watching you can block a channel or a group from where you watch too, with the PIN.
- Kodi, VLC and the other players cannot ask for the PIN: there what is blocked does not open. In **Users without blocks** you choose those to whom parental control does not apply; give their address only to those
  who may see everything.
- **Forgotten the PIN?** It cannot be read back. On the server's computer delete the `parental.json` file in the data folder and restart the server: parental control turns off, with all its blocks. The rest does not
  change. Installed with the script or on Proxmox (inside the container): `rm /var/lib/palinsestra/parental.json && systemctl restart palinsestra`. With Docker, from the `server` folder:
  `rm data/parental.json && docker compose restart`.

**Already using parental control in the app?** In the app's settings press **Block there too…**: the server gets the same PIN and the same blocks. In the app, opening a channel the server blocks, you are asked for
the server's PIN; if it is the same as the app's you type it only once. Channels for adults hidden by the server do not reach the app at all: give that app the address of a *user without blocks*, or show them with
the padlock.

Whoever has the administration token can change or turn off the blocks only with the PIN, but whoever can open the server's computer can delete that file. Whoever has a device in their hands can always remove the app or open the original playlist elsewhere. Devices kept [the same as the server](#-keeping-the-tvs-and-the-other-devices-the-same) receive the real addresses:
there [the app's parental control](using-the-app.md#-parental-control) applies.

## ⏺️ Recording

![The list of the recordings](images/server-recordings.webp)

With the tick boxes you choose more than one and then delete, stop or cancel them together. **Select all** leaves out those in progress and scheduled: those you tick yourself. The same boxes are in the list of the
**Playlists** and of the **EPG guides**.

In **Recordings › Record a channel**:

1. choose the **channel**;
2. leave the **title** empty to take it from the guide;
3. leave the **start** empty to begin right away, or choose day and time;
4. type the **length**, at most 24 hours. The server takes care of the [margins](#extra-minutes-before-and-after).

✅ **It worked if** the recording appears in the list as in progress or scheduled.

In the list you also read how the stream is doing: speed, interruptions and seconds lost. **Pause** and **Resume** leave out of the file a stretch you do not care about.

### From the app's guide

In the app linked to the server press **G**, choose a programme and press **Record**. If it is already on, it starts from that moment. If you linked the app with a ready-made link, the first time you need the
**administration token**: it is not kept, only the permission to record stays, in the keychain. **Always record** creates the rule for all the episodes.

In **Recordings** (key **H**) there is the server's part: you watch the finished ones, pause or stop those in progress, delete, and create, change, turn on or turn off the rules. The **Record** button while you watch a
channel of the server makes the server record.

From the same card you can cancel it, or stop it keeping the part already recorded.

### Series: automatic rules

In **New rule** type a title and, if you like, limit it to a channel, to some days or to a time slot. The server records by itself every new episode found in the next 7 days and skips the repeats. Before saving you can see
what it would record; with **To keep** it deletes the oldest by itself. With **Edit** you change a rule already saved.

In **Advanced options** there are several channels and groups, regular expressions, filters, folder and file name per rule, the choice for when the provider gives a single connection, and exporting to a file: everything is
explained in [Automatic recordings](automatic-recordings.md). Protected channels (DRM) are recorded only if there is a free version of them: otherwise you read it right away.

### Extra minutes before and after

Programmes start early or end late: that is why every recording starts **2 minutes before** and ends **10 minutes after**. The two values are changed in [General settings](#️-general-settings) (0 = no margin) and apply to the
recordings you add from that moment.

If you record **two programmes in a row on the same channel**, the margins overlap but nothing is lost: you have two whole files, and the server connects to the source only once. On **different channels** two connections are
needed for a few minutes: if your subscription allows only one, set the margins to 0.

### Where they end up

The finished recordings are downloaded from the server's page and appear in every player in the **Recordings** group. The files are named like this:

```text
2026.12.22-20.30.05.123-Piazza Uno-Evening news.ts
└──date──┘ └───time───┘ └channel─┘ └─programme┘
```

**If something is wrong it tells you**: space that will not be enough for what you have scheduled, a recording that failed, came out badly or is at risk, a playlist or a guide that do not work. You read it at the top of the
administration's **Overview** and, under **To know**, in the recordings of the page for watching, of the TV and of the app; urgent things also appear by themselves, once. **Seen** removes those already past. No emails and no
outside services.

Record only what the law and your contract allow you to, for personal use: recordings must not be published or shared outside the house.

**The space is under control.** If less than 5 GB is left free (it can be changed) the server does not start, and if it is recording it stops **keeping the file**. A scheduled recording waits for space to become available.

If the channel drops or the server restarts, it picks up by itself in the same file. The part lost in the meantime is missing, and the list says how much. The same goes for
the disk: if a NAS disappears for a moment, the recording goes on as soon as it is back.

Channels with **separate audio and video** (usually the main ones) end up in a single file, with all the languages and the audio description inside: you choose the audio in the player.

**Is the channel in several playlists?** It is always recorded from the unprotected version, even if you pressed “Record” on the protected one or if a rule chose it. A “DRM?” version is used only if there is no free one, or if
the free one does not open. In the list you read which playlist it comes from. Channels count as the same when they have the same name (Rai 1, RAI 1 HD) and a `tvg-id` and country that do not contradict each other: regional
editions and +1 stay separate. Whoever has hidden groups uses only the versions they see.

**Protected channels (DRM) cannot be recorded.** Those encrypted in a simple way (AES-128), with the key given to any player together with the stream, are recorded like the others. The server takes a look at the channel when you
schedule and again ten minutes before the start, if nothing else is open at that moment: if it cannot be recorded it tells you right away, if it is just off it writes so next to the recording and tries again at the right time.
Those that went wrong are kept apart, in **Failed**.

## ⚙️ General settings

![The general settings](images/server-settings.webp)

They apply to everybody and **right away**, without restarting. Emptying a box brings back the starting value.

Before changing the **folder of the recordings** the server must be able to write there: [with Docker](install-server.md#recording-and-backing-up-to-another-folder) it has to be linked to the container,
[without Docker](install-server.md#changing-port-or-folders) it has to be authorised. Those already made stay where they are and keep appearing.

## 🛡️ The server's VPN

The channels reach everybody from the server, so it is the server that can send them through a VPN. It works as [in the app](using-the-app.md#️-vpn): OpenVPN or WireGuard, only for what you choose, and it connects and disconnects by
itself. Docker and the installation script prepare everything; no special permissions are needed for the container.

1. In the server's page, under **VPN**, choose the `.ovpn` or `.conf` file and, if needed, type user name and password.
2. Press **Test**.
3. In **Choose channels, groups or playlists** search, tick everything you want (over several searches too) and press **Save the choice**. Until you choose, the VPN applies to nothing.

✅ **It worked if** you open one of those channels and at the top of the **VPN** page you read which VPN is connected and for which channel.

Under each VPN you read what it applies to. It disconnects by itself half a minute after nobody is watching a channel that goes through it any more. **Disconnect now** closes it at once, but if someone is watching through it, it
connects again: in that case take the channel off the list or turn the VPNs off.

**Do all the channels go through it?** If there is a notice that all channels go through a VPN, press **Only for what I choose**. The choices you have already made stay. Sending everything through it is still possible, in
**Advanced**.

The handiest way, though, is **from where you watch**, without entering the administration:

| Where | How |
|---|---|
| Browser | right click on a channel or a group, or the **VPN** button under the video |
| TV | with the **yellow** key on a group; on a channel **→**, then **VPN**; or **VPN** in the bar over the video |
| App | right click (or long press) on a channel or a group, then **Server VPN…** |

In one step you choose **this channel**, **the whole group**, **the whole playlist** or **several channels** together, and read which way it goes now and why. Next to the channels and groups that go through a VPN it says **VPN**. The
choice applies to everybody watching, so a user with limits cannot change it.

**Find the right VPN by itself** is off to begin with. Turn it on only for the channels you have the right to watch from where you are too: if one does not open, the server tries the VPN of its country and remembers it. Recordings
follow the same choices.

The configurations are in a file only the server can read (`vpn-keys.json`), outside the backups: after a restore they have to be imported again.

## 🔄 Updates

**Administration › Updates** shows the installed version, says whether there is a new one with the list of changes and, where it can, installs it with **Update now**. With Docker it shows the command to copy. How many hours between
checks (normally 6; 0 = never) is chosen in **Settings**. If a new version does not start, the server goes back to the one before by itself. The details: [Updating](install-server.md#-updating).

If the server has the WorldLiveTV component, below there is also the version of its add-on, with **Update now** and **Go back to the previous version**: [how it works](worldlivetv.md#4-open-the-first-channel).

## 💾 Backup

The server copies its archive by itself every 24 hours and keeps the last 7 copies. **Make a backup now** creates one on the spot. The copies are in `backups`, inside the data folder: keep a few on another disk too.

> [!IMPORTANT]
> These copies **are not enough** if the disk breaks: they sit right beside it, and do not contain recordings, users, settings, token and logins of the playlists. To save absolutely everything:
> **[Backup and restore](backup.md)**, with Proxmox, with Docker and without.

<details>
<summary><b>Restoring a backup</b></summary>

`DATA` is `server/data` with Docker, `/var/lib/palinsestra` without.

1. Stop the server: `docker compose stop` (from `server`) or `systemctl stop palinsestra`.
2. Put the `DATA/db/library.db` file aside, to be safe.
3. Copy in its place `DATA/backups/library-….db`, naming it `library.db`.
4. If they are there, remove `library.db-wal` and `library.db-shm` from the `DATA/db` folder.
5. Without Docker: `chown palinsestra: /var/lib/palinsestra/db/library.db`
6. Restart: `docker compose start` or `systemctl start palinsestra`.

</details>

## 🌍 Away from home

**Use a VPN**, such as WireGuard (often already in the router) or [Tailscale](https://tailscale.com/). The device behaves as if it were at home and you do not have to open the server's port.

Whoever already has a reverse proxy with HTTPS finds the details in the [technical reference](../../../server/README.md#security).

---

**Next:** [WorldLiveTV channels →](worldlivetv.md) · [Troubleshooting →](troubleshooting.md)
