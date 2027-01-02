<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 🩹 Troubleshooting

[← All the guides](../README.md) · [🇮🇹 Italiano](../problemi.md)

Look for what you see. Is a word not clear? [The words, explained](words.md). First of all, two questions that solve many cases:

1. **Does it happen with all the channels or with just one?** If it is one, it is almost always the channel.
2. **Does the same link work in VLC?** If not, the problem is the playlist, the subscription or the connection.

[Installation](#installation) · [Playlists](#playlists) · [Picture and sound](#picture-and-sound) · [TV guide](#tv-guide) · [VPN](#vpn) ·
[App](#app) · [Server](#server) · [Recordings](#recordings) · [Asking for help](#asking-for-help)

---

## Installation

### GitHub says “repository not found”

The repository is public: check that the address is typed correctly and that the network does not block GitHub. See [Downloading Palinsestra](../README.md#️-downloading-palinsestra).

### Windows: “Get-Command was unexpected at this time”

The old installation command was only good in PowerShell, and gave this error in the Command Prompt. The [current one](install-app.md#with-one-command) works in both: copy it again from the guide.

### Windows: “running scripts is disabled on this system”

Use the complete command, which applies to that time only:

```powershell
powershell -ExecutionPolicy Bypass -File install\app.ps1
```

### Windows: error about “symlinks”

The script turns on **Developer Mode** by itself. By hand: Win+R, `ms-settings:developers`, move the switch.

### Windows: “Unable to find suitable Visual Studio toolchain”

Visual Studio lacks **Desktop development with C++**, or Windows is waiting for a restart. Close Visual Studio and run the script again with `-Update`: it adds what is missing by itself. By hand: *Visual Studio Installer* → **Modify** → tick that entry and check that on the right there are
**C++ ATL** and **Windows SDK**.

### Mac: error about `CoreSimulator` or “xcodebuild failed to load a required plug-in”

Xcode has not completed its first launch, for example after an update. The current script notices and fixes it by itself; by hand: `sudo xcodebuild -runFirstLaunch`.

### “The downloaded file is not the expected one”

The download got damaged and the script threw it away. Run it again. If it always happens, an antivirus or the network is changing the files.

### The building stops

Check the **free space**: several GB are needed. Then run the script again, which reuses what was already downloaded.

On the screen the script shows only the steps and, if something does not succeed, the useful lines. Everything else, including the harmless warnings of the programs it uses, is in the **log** (`install.log`), to attach if you ask for help:

| Where | Log |
|---|---|
| App on Windows | `%LOCALAPPDATA%\palinsestra-build\install.log` |
| App on Linux and Mac | `~/.cache/palinsestra-build/install.log` |
| Server with Docker | `server/install.log` |
| Server without Docker, LXC | `/var/log/palinsestra-install.log` |

## Playlists

### “File not found” when adding a playlist

Type the complete path **without quotation marks**: Windows adds them with “Copy as path”. On macOS use a link, because the system's protections may prevent the app from reading the file.

### “The server rejects the login or it is missing”

User name or password have changed or expired. **Playlist manager › Overview › Login…**

### The app asks for the login at every start

The system's keychain is missing. On Linux install and unlock GNOME Keyring or KWallet, or turn on KeePassXC's secret service, then restart the app.

### The Mac asks for permission to use “flutter_secure_storage_service”

It is the keychain, where the passwords of your playlists are kept. Type the Mac's password and press **Always Allow**. After an update the request
comes back once, because for macOS the new app is another program. **Deny** deletes nothing: restart the app and choose **Always Allow**.

### I see the channels twice

You created a child and the parent is still on: [turn the parent off](playlists.md#creating-a-child-and-editing-it). Otherwise use **Duplicates**.

### Some channels are missing

Check in this order: active **Filters**, playlist **turned off**, **Contents** tab, **Hidden** tab, **Rules**.

## Picture and sound

### “Channel not available”

- **One channel only**: it is probably down at the source. Try again later.
- **All of them**: check connection and subscription. Many providers allow **one connection at a time**: close the other players and the multiview.
- **All of them, on a computer without speakers or headphones**: the app needs an audio output.

### A WorldLiveTV channel does not start, or the “WorldLiveTV” entry is missing

- **“WorldLiveTV” is not in “Add playlist”**: it is there on computers, on Android and on the LG TV from version 0.8.6. On iPhone those channels arrive only from the [server](worldlivetv.md#with-the-server).
- **The list of the lists does not appear**: you need the Internet, and it works only from Italy. On the computer look at what **Settings › Backup and checks › WorldLiveTV channels › Check if they work** says.
- **One channel only does not start**: it may be off at the source or visible only from some countries. All the messages, one by one, are in the table [If a channel does not start](worldlivetv.md#if-a-channel-does-not-start).

### A protected channel does not open

The reason is written below the name of the channel:

- **“Licence denied”**: the service does not recognise your access. Check the subscription and update the playlist.
- **“The official … module is missing”**: choose Chrome, Edge or Firefox as the default browser. Safari does not have Widevine; in Firefox turn on **Settings → General → Play DRM-controlled content**.
- **“Keys the broadcaster has not published”**: the playlist is not regular and Palinsestra does not use it.
- **The browser is waiting for a click**: press **Start the video** in the page.

### Black or jerky video, but you hear the sound

**Settings › Video › Hardware decoding**: turn it off and change channel.

### It stops often

Increase the **Buffer** and, if you can, use the network cable instead of Wi-Fi. Press **I** to see what is happening.

### Comb-like lines in fast scenes

On computers: **Settings › Video › Deinterlacing**. On phones and TVs the entry is not there, because the device decides: try turning
**Hardware decoding** on or off, in the same section.

### Voices too low, or audio only from some speakers

Press **T** › **Audio output** and choose **Stereo**, or **Surround 5.1** if you have the speakers. If you turned on **Dolby and DTS to the AV receiver** and hear nothing, turn it off.

### A tile does not start

If it says that the source does not give the stream together with the others, the subscription has a limit of connections: close one.

### Wrong language

Press **T**. For a fixed choice: **Settings › Audio and subtitles › Audio language**.

## TV guide

### The TV guide is empty

The app uses the guide named **by the playlist**. If there is none:

- ask the provider for a link that includes it;
- or [add one separately](playlists.md#adding-a-tv-guide), from the app or on the [server](using-the-server.md#-playlists-and-guides).

If you added it and it stays empty, open **TV guides** again: next to each guide it says whether it was downloaded or which error it gives.

### Only some channels have it

The others are not matched: **Playlist manager › Guide**, and accept the safe suggestions.

### The times are wrong

Check the computer's date, time and time zone. If they are right, the mistake is in the provider's guide.

## VPN

### “The VPN component is missing”

During the installation Go, or something else it needs, was not downloaded. Run the [installation command](install-app.md) again: it downloads only what is missing.

### The VPN does not connect or “does not answer”

In the VPN window press **Test** and read what it says. In this order:

1. **Is the user name or the password rejected?** Many services want a login **different from that of the site**, called “service credentials”. You change it with the **key** icon.
2. **Does the same file work in the official OpenVPN or WireGuard app?** If not, it has expired or is wrong: download another one from your service.
3. **Is the same WireGuard key in use elsewhere?** A key is good for one device at a time: create another.
4. **Does the network block it?** Hotels, offices and some phones do. With OpenVPN try the **TCP** file (often “port 443”) in place of the UDP one; WireGuard uses only UDP.
5. **Did Windows ask for the firewall permission** for `palinsestra-vpn`? Allow it.
6. Are the computer's **date and time** right?

### The VPN stays connected, or applies to all the channels

A VPN is used only for the channels, groups and playlists you choose, and disconnects half a minute after it is no longer needed. If it is not so:

- **You chose to send everything through it.** The VPN page or window says so: **All channels go through …**. Press **Only for what I choose**.
- **Someone is watching or recording** a channel that goes through it. The server's page says which; in the app click the shield.
- **The version is earlier than 31 December 2026.** A defect made the VPN be reused for other channels of the same site too, and so it did not disconnect. Update the app or the server.

### The channel can be seen, but not from the VPN

- Right click on the channel: **VPN** says which way it goes now.
- With **If it drops, block** off, when the VPN is not working the normal network is used: the shield turns red and says so.
- `udp://`, `rtp://`, `rtsp://` and `rtmp://` channels cannot go through it.

### “It may be a block by country”

It appears only if you turned on **Find the right VPN by itself**, to be used for the channels you have the right to watch from where you are too. The source refused the connection. The rest of the message says what is missing:

- **“You have no VPN there”**: among those imported there is none of that country. If there is, check **Country** in the VPN window.
- **“The channel's country is not known”**: right click on the channel › **VPN** › the right VPN.
- **“It does not open from … either”**: it may be an expired link, a subscription, or a broadcaster that does not allow VPNs: in that case the channel cannot be seen from here.

After a test that went badly the app waits ten minutes before doing it again, or tries again at once if you change the VPNs. [How it works](using-the-app.md#finding-the-right-vpn-by-itself).

### With the VPN a channel does not open

- **“It cannot go through the VPN”**: it is a type of stream the app's VPN does not carry, and you turned the block on. Right click › **VPN** › **this channel: normal network**, if that is fine with you.
- **Other channels work**: many broadcasters do not allow VPNs. Take the VPN off that channel.

### With the VPN it is jerky

Choose a closer server, then increase the **Buffer**. If the VPN of the router or of the computer is already on, you do not need the app's too.

### The VPN does not start and mentions `no_proxy`

The computer has a `no_proxy` environment variable that would make some addresses leave outside the VPN. Remove from it the names that are not of your home, then reopen the app.

## App

### I have forgotten the PIN

It cannot be recovered. Close the app and delete `parental.json` from the [data folder](using-the-app.md#-where-is-my-data). You will lose the blocks too. For the server's PIN: [Parental control](using-the-server.md#-parental-control). For that of an LG TV without a server:
[Parental control on the TV](lg-tv.md#-parental-control-on-the-tv).

### The reminders do not arrive

They work only with the app open.

### I cannot find the snapshots

They are in the **Pictures** folder.

## Server

### The page does not open

1. Is it running? `docker compose ps` from the `server` folder, or `systemctl status palinsestra`.
2. Are address and port right? It starts with `http://`, not `https://`.
3. Does the firewall of the NAS or of the computer let port 8750 through **from the home network**?
4. What does the log say? `docker compose logs --tail 50 palinsestra` or `journalctl -u palinsestra -n 50`.

### The port is already in use

Choose another: `install/server-docker.sh --port 8751`, or without Docker `sudo install/server-linux.sh --port 8751`.

### With Docker it keeps restarting, or mentions permissions

The `data` and `secrets` folders belong to another user. Compare `ls -ln` with `PUID` and `PGID` in `server/.env`, then correct (with **your** numbers):

```sh
sudo chown -R 1000:1000 data secrets
```

### “Token missing or not valid”

Copy the [token](using-the-server.md#-signing-in) again, without spaces. A player has to be updated if you changed its user's addresses.

### “The server accepts only the local network”

You are connecting from outside. Use a [VPN](using-the-server.md#-away-from-home), do not open the port.

### A channel works in the app but not from the server

Some types (`udp://`, `rtp://`, `rtsp://`, `rtmp://`) are passed to the player with the original address: the player must be able to open them, and must be able to reach them.

### After an update the previous version came back

It is not your mistake. If the new version closes by itself or does not answer within ten minutes, the script puts the previous one back, with playlists and settings as they were, and writes the reason. The same happens if the update stops half-way, for example because the disk is full or you close it with Ctrl+C. Try again later, or [ask for help](#asking-for-help) attaching what the script wrote.

### “Problems with the saved data”

It happens after a sudden stop or a full disk. The message says what was damaged. Palinsestra put back the last good copy, or set the damaged file aside and started that part afresh: check playlists, favourites and settings, because the last changes may be missing. The TV guide is downloaded again by itself. If it happens often, check the disk.

## Recordings

### There is no “Record” in the app's guide

It is missing if the programme is already over, if the channel is a file or uses a type of stream that cannot be recorded (`udp://`, `rtp://`, `rtsp://`, `rtmp://`).

### The scheduled recording did not start

Those of the app start only if **the app is open** and the computer is on, not asleep. To record always use the [server](using-the-server.md#️-recording).

### “The server does not accept the token”

To record you need the **administration** token, the one you use to sign in to the server's page. The addresses of the users and that of the playlist only allow watching.

### It does not start or stopped by itself

Read the status in **Recordings**, in the app (**H**) or in the server's page. The most common causes:

- **space is missing**: delete something or lower the minimum in the [settings](using-the-server.md#️-general-settings);
- **the channel cannot be recorded**: it is protected (DRM).

### “The server cannot write to that folder”

It has to be authorised first: [with Docker](install-server.md#recording-and-backing-up-to-another-folder) or [without](install-server.md#changing-port-or-folders).

## Asking for help

Open a report in the **Issues** tab of the [repository](https://github.com/KonjikiNoYami1991/Palinsestra/issues). Write the operating system, what you did, what you expected and what happened, with the exact message. English and Italian are both fine.

> [!CAUTION]
> **Before pasting anything, remove playlist links, user names, passwords and tokens.** Cover them in the screenshots too.
