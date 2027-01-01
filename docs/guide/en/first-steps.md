<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 🚀 First steps

[← All the guides](../README.md) · [🇮🇹 Italiano](../primi-passi.md)

From the empty window to the first channel. All you need is a list of channels you have the right to use, for example the one
that comes with your subscription: a **link**, an `.m3u` / `.m3u8` **file** or an **Xtream Codes** access
([what they are](words.md#-channels-and-lists)).

> [!TIP]
> **No list of your own?** Palinsestra contains no channels, but you can start from the lists of the independent project
> WorldLiveTV: in **Add playlist** choose **WorldLiveTV** and tick lists and groups, with no link to look for. It works from
> Italy. [Step by step](worldlivetv.md).

## 1. Add the playlist

The first time it opens, press **Add playlist**.

![The window for adding a playlist](../immagini/aggiungi-playlist.png)

Choose the type of list and the app asks you only for what it needs:

| You have… | Choose | What to type |
|---|---|---|
| a web address, even one shared from Google Drive, Dropbox, OneDrive or Nextcloud | **Link** | the link as it is. An M3U, JSON or XML list will do ([which ones](playlists.md#json-and-xml-lists)) |
| server, user name and password | **Xtream Codes** | the three pieces of information, each in its box ([details](playlists.md#xtream-codes-access)) |
| a `.m3u`, `.m3u8`, `.w3u`, `.jspf`, `.json`, `.xspf` or `.xml` file | **File on the device** | press the folder icon and pick it |
| a file on a NAS or a server | **FTP or WebDAV** | address of the file, plus user name and password if needed |
| a [Palinsestra server](using-the-server.md#️-connecting-the-app) | **Palinsestra server** | the address, then a six-digit code or the token |
| no list | **WorldLiveTV** | nothing: you tick lists and groups ([how](worldlivetv.md)). The entry is there on computers and Android |

- **Name**: optional, to recognise it (“Home”, “Sport”…).
- **Choose groups and channels before importing**: leave it ticked if the list is long and you only care about part of it.
- **Change type** goes back to the list of types.

🔐 User name, password and token, even those inside a link, end up in the system's keychain.

## 2. Choose what to import

![Choosing the groups to import](../immagini/importa.webp)

Untick the groups you do not want; the arrow opens a group so you can choose single channels. Then press **Import**.

With a huge list this is quicker:

- **Search** for a group (for example `italy sport`) and press **Only these**: everything else stays out. With **Add these**
  and **Remove these** you change only the groups found, and then you can search for others.
- **A range**: tick the first group, then **Shift+click** the last one. Without a keyboard, from the menu on the right of the group.
- **A whole branch**: from the menu on the right of the group, **Only this group**.
- **All**, **None** and **Invert** apply to the whole list, or to what you have searched for.

At the bottom you decide what to do with the **new groups** that appear in the future: import them or ignore them. You can change
your mind whenever you like, and the original file is never modified.

✅ **It worked if** the groups you ticked appear on the left and their channels in the middle.

## 3. Watch

![The main window](../immagini/principale.webp)

Three columns: **groups**, **channels**, **video**. One click on a channel and it starts.

✅ **It worked if** you see the picture and hear the sound. If it stays black or “Channel not available” appears, try another
channel: if the others work, the problem is that channel's ([other cases](troubleshooting.md#picture-and-sound)).

- ⭐ The star puts the channel in your **favourites**.
- A **number with an arrow** next to the channel (for example `2 ⌄`) says how many versions there are, such as SD and HD: click
  it to see them and choose one. If one stops working, the app moves on to the other: always the **same channel**, never a
  different one.
- At the bottom you see the programme that is on and the next one. The bar disappears by itself: move the mouse to get it back.

With **«** you hide the column of the groups or that of the channels (keys **B** and **C**, which also bring them back).

If the window is narrow, the groups go into a drawer: it opens with **Show the groups** or with **B**.

## 4. Open the TV guide

Press **G**, or the icon with the columns above the channels.

![The grid guide, with the channel being watched in the tile](../immagini/guida.webp)

The channel you are watching carries on in a tile. With a click on a programme you can watch it, record it or be told when it
starts.

The guide comes **from the playlist**, if the playlist names one, and you can
[add others](playlists.md#adding-a-tv-guide), even just by choosing a country. If it is empty:
[The TV guide is empty](troubleshooting.md#the-tv-guide-is-empty).

## 5. Four keys to remember

| Key | Does |
|---|---|
| **F** | full screen (to leave it: **Esc**) |
| **PgUp / PgDn** | previous / next channel |
| **K** | pauses and resumes live TV |
| **?** | the list of all the shortcuts |

---

**Next:** [Using the app →](using-the-app.md) · [Tidying up the playlists →](playlists.md)
