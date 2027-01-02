<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 🗂️ Playlists and editor

[← All the guides](../README.md) · [🇮🇹 Italiano](../playlist.md)

For those who have lists that are long, untidy or more than one. You do everything from the **Playlist manager**: the icon on the right in the bar above the channels.

> [!TIP]
> **You can experiment without fear.** Palinsestra never modifies the original playlist: your choices are saved separately and survive the updates.

## Which tool do I need?

| I want to… | Use |
|---|---|
| remove groups or channels I do not watch | [Contents](#choosing-groups-and-channels) |
| rename or move groups, always, in the future too | [Rules](#automatic-rules) |
| rename, move or add single channels | [a child and the editor](#creating-a-child-and-editing-it) |
| join several playlists into one | [a child with several parents](#creating-a-child-and-editing-it) |
| remove the repeated channels | [Duplicates](#removing-the-duplicates) |
| find out which channels no longer work | [Health](#checking-the-channels) |
| sort out the channels without a guide | [Guide](#matching-the-guide) |
| use the list in another program | [Export](#exporting) |

## Adding and managing

![The manager: the playlists on the left, the tabs at the top](images/manager.webp)

The **+** at the top right adds a playlist. For each one you can:

- **turn it off** with the switch: the channels disappear, but you lose nothing;
- **move it** with the arrows: among equal channels the playlist higher up has precedence;
- in **Settings**, decide how often to update it. Normally every 12 hours, less often if it never changes;
- in **Overview**, update right away, correct the **Login…** or delete it.

If the server refuses the link, the window stays open as you filled it in and says why. A playlist left without choosing what to import says **waiting: choose what to import**: press it to choose.

**Many together?** The icon with the ticks at the top, **Select several…**: you tick them, or **Select all**, and then **Turn on**, **Turn off** or **Delete**. Deleting a
playlist also removes the choices made on groups and channels and its history.

The icon with the layers, at the top, saves a set of turned-on playlists as a **profile** (“Home”, “Sport”), to call back with a click.

**Where it can come from.** A file, an `http` or `https` link, a sharing link of Google Drive, Dropbox, OneDrive or Nextcloud, an `ftp://` or `ftps://` address, or WebDAV
(`webdav://` or `webdavs://`). For a folder of the NAS just choose the file from the share. User name and password have their own boxes and end up in the keychain. Careful:
`ftp`, `http` and `webdav` send them in clear text, so use them only at home.

On Windows and Linux you can also open an `.m3u` file from the file manager by choosing Palinsestra: if it is already open, the offer to add it appears there.

### JSON and XML lists

You add them like the M3U ones, from a link or a file: Palinsestra recognises the format from the contents, on every device.

| Format | What it is |
|---|---|
| **XSPF** (`.xspf`) | [Xiph's XML standard](https://www.xspf.org/spec). Folders and VLC options are read too |
| **JSPF** (`.jspf`) | [the same format in JSON](https://xspf.org/jspf) |
| **W3U** (`.w3u`) | Wiseplay's JSON, with the groups. It has no official documentation: it is read as it is found around |
| lists with `channel` and `url` | a JSON with one entry per stream |
| **Palinsestra's JSON** | the one you get with [Export](#exporting) |
| other lists | JSON or XML with a name and an address per channel, in the most common fields. Without a standard, some may not work |

- In a W3U the entries that are **web pages** or **links to other lists** are skipped: add the other lists separately.
- An XMLTV file is a **guide**, not a list of channels: the app tells you and it has to be added among the guides.
- On the LG TV a JSON or XML list can be at most 30 MB.

### Xtream Codes access

It is the common name of a type of access used by many providers: Palinsestra can read it, but has no connection with whoever created it nor with the providers. Use it only
with a service authorised to broadcast those channels.

If the provider gave you **server address, user name and password**, press **+** and choose **Xtream Codes**. If they gave you a long link with `get.php`, paste it in the server
box: the other two fill in by themselves.

- Before adding the list the app checks the access, and if it does not work it tells you why: wrong password, expired subscription, server not answering.
- The **live channels** arrive with their groups, the **TV guide** and the **catch-up** where the server offers it. The server's **films** and **series** do not end up among the
  channels: they have their own page, [Films and series](using-the-app.md#-films-and-series) (key **N**).
- Films and series need the **Xtream Codes** type: with the same link added as **Link** the page stays empty.
- The password is in the keychain, but with Xtream Codes it is part of every channel's address: so it also appears in the copy of the list the app keeps on the disk. When you
  [export](#exporting) you can have it removed.
- If the server starts with `http://`, user name and password travel in clear text. If the provider has an `https://` address, use that one.

![The boxes for an Xtream Codes access](images/xtream.webp)

### Choosing groups and channels

In the **Contents** tab tick what you want to see. The choice is applied again at every update.

### Automatic rules

In the **Rules** tab press **Add rule**. A rule can hide groups or channels, rename groups or move channels. Some examples:

- *hide* the groups that contain `XXX`;
- *rename* the group `UK | SPORT` to `Sport`;
- *move* to `News` the channels that contain `NEWS`.

They are applied from top to bottom, each on the result of the one before. With **Copy rules** and **Paste rules** you take them to another playlist.

## Creating a child and editing it

To change the single channels you create a **child**: a copy that keeps following the original.

```mermaid
flowchart LR
    A["📄 Playlist A<br>original, untouched"] --> F["✏️ My list<br>child, editable"]
    B["📄 Playlist B<br>original, untouched"] --> F
    A -. "new channels and updates" .-> F
```

1. Choose the playlist, open **Family** and press **Create a child**.
2. Give it a name and tick one or more **parents**: with several parents you get a single list.
3. Leave **Follow the parents** on to receive the new channels. Your changes stay.

![Creating a child](images/child.webp)

4. Now parent and child are both on and you would see the channels twice: **turn off the parent** with its switch. The child keeps updating.

✅ **It worked if** each channel is in the list only once, under the name of the child.

### The editor

Choose the child and open **Editor**.

![The channel editor](images/editor.webp)

- The **⋮** menu edits, duplicates or deletes a channel; the arrows move it.
- Tick several channels, or use the button for all the visible ones after a search, to **change group**, **find and replace** or **remove the duplicates** in one go.
- **Ctrl+Z** undoes, **Ctrl+Y** redoes.
- In **Tools** you find the view of the M3U text. A very long one is saved to a file, changed with another program and applied from there.
- **History** shows all the versions of the playlist: every change is saved by itself. See [Going back to an earlier version](#going-back-to-an-earlier-version).

If you and the original playlist change the same thing, the channel appears in **Conflicts**: your version applies until you choose **Use the parent's value**.

## Cleaning up

### Removing the duplicates

In the **Duplicates** tab, or with the broom icon for all the playlists together. The **certain** ones (same address or same code, and the same name) are hidden in one go; those with
a **similar name**, the regional editions and the **+1** ones have to be looked at one by one. They are only hidden: from the **Hidden** tab you get everything back.

### Checking the channels

The **Health** tab opens one channel at a time, reads a little data and tells you which ones answer. It is slow on purpose, so as not to disturb the provider. If your subscription
allows a single connection, do not watch TV in the meantime.

### Matching the guide

The **Guide** tab shows which channels have programmes and suggests matches for the others. The safe suggestions are accepted all together.

### Adding a TV guide

The app uses by itself the guide **named in the playlist**, and the WorldLiveTV lists [already have theirs](worldlivetv.md#the-tv-guide). To add another one, in XMLTV format (`.xml`,
`.xml.gz` or `.xz`):

1. press **TV guides** in the **Guide** tab, or the last icon at the top in the grid guide (**G**);
2. paste the **link**, or the complete path of a file on the computer;
3. give it a name, if you like, and press **Add**.

✅ **It worked if** next to the guide you read when it was updated, and the channels show what is on.

The list says when each guide was updated, or why it cannot be downloaded. Those from a link are downloaded again every 12 hours, files when they change. If a channel is in several
guides, the first in the list applies.

**No link?** Press **Choose by country…**: you find the guides of the lists of [EPGImport](https://github.com/oe-alliance/EPGimport-Sources), those of the Enigma2 set-top boxes (Rytec
and others), for more than twenty countries. Choose the country, tick the guides you want, from different countries too, and press **Add**.

- The list is read from the Internet at that moment. The guides are made by others, not by Palinsestra.
- Next to each guide it says whether it is answering now, from which site and how big it is. Dead ones cannot be chosen.
- If a guide is on several sites and one stops answering, Palinsestra moves to the next by itself.
- It is also in the settings of a playlist from the phone, in the server's administration and on the LG TV (**Manage**). On the LG TV the chosen guides apply in place of those of the
  list, up to 6 per list.

**Added too many?** Press **Remove several guides**, tick those to remove, or **Select all**, and confirm only once. On the server the tick boxes are already in the list, in **EPG
guides**. Their programmes go too; playlists, matches and guides named by the playlists stay.

The channels are recognised by their identifier (`tvg-id`): if they stay empty, [match them](#matching-the-guide).

## Going back to an earlier version

It works like Google Drive's version history: you do not have to save anything. At every change Palinsestra keeps a version, with date, time, device and what changed.

| What you want back | Where |
|---|---|
| The channels changed in the editor | **Editor › History** |
| Name, link, chosen groups, rules and guides of a playlist | the playlist, tab **History › Settings, groups and rules** |
| The order of playlists, groups and channels, and the numbers | the clock icon at the top of the manager, or **History of the order…** in the menus |

Choose a version and:

- **look at what changed**: channels added, removed, modified and moved;
- **give it a name**, for example “Before tidying up”: a version with a name is never deleted by itself;
- **restore it**. You lose nothing: restoring is one more version, and you can go back to the one of now.

> [!TIP]
> Changes made in a row (within ten minutes) are in a single version. For the single steps there is **Ctrl+Z**.

**How much is kept.** All the versions of the last two days (up to 100), then one a day for a month, one a week for a year and one a month after that. The maximum space is 200 MB for all of
them: you see and change it with the icon at the top of the history. In practice it takes up little, because only what changes is saved.

**What stays out.** Favourites, VPN and settings of the app: for those there is the [backup](using-the-app.md#-where-is-my-data). If you remove a playlist, its history goes too. The updates that come
from the provider are not versions: the **History** tab lists what they changed, under **Updates**.

> [!IMPORTANT]
> The versions of a playlist in the editor contain the complete links, like the playlist itself. They stay in Palinsestra's archive on this device.

## Exporting

A playlist becomes a file to keep as a copy or to open with another program. Where to find it:

- **computer:** menu **File › Export a playlist…**, or right click on the playlist;
- **phone:** **Playlist manager**, open the playlist and press **Export to file…**. You choose the folder, or an app such as Drive;
- **server, TVs and other devices:** from the [page in the browser](manage-from-another-device.md) open the playlist and press **Export to file**: the file is downloaded on the phone or computer
  you are using. From the app, open the linked device, the playlist and **Other settings**.

The file contains the playlist **as you see it**: only the visible channels, in your order, with your groups and your numbers. In the app you can turn off **As I see it in Palinsestra** and have the
whole playlist as it is written, and choose the format: M3U, M3U for ordinary players, M3U for Kodi, JSON or CSV for spreadsheets.

> [!WARNING]
> If your login is in the addresses (usually with Xtream Codes), Palinsestra tells you and you choose. **Without the login** there is `xxx` in its place: the file can be given to others, but those
> channels do not open until the login is put back. **With the login** it works right away, but whoever receives it can use your subscription.

- The page of a TV or of a phone gives only the file without the login, because it is not encrypted. The complete one is exported from a linked Palinsestra app. The server's page gives both.
- From an LG TV the channels the TV cannot open are missing (for example protected ones).

---

**Next:** [Installing the server →](install-server.md) · [Troubleshooting →](troubleshooting.md)
