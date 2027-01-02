<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 📖 The words, explained

[← All the guides](../README.md) · [🇮🇹 Italiano](../parole.md)

The guides use some words that not everybody knows. They are explained here once and for all, taking nothing for granted.
Further down you also find [how to do](#-how-to-do-it) the things the guides ask for most often.

## 📺 Channels and lists

| Word | What it is |
|---|---|
| **Playlist**, or **list** | The list of the channels. Palinsestra contains none: you get it from whoever provides your channels, for example with a subscription. It comes in one of the next three forms |
| **Link** of the playlist | A web address that starts with `http://` or `https://`. You copy it and paste it as it is, without opening it |
| **M3U file** | The same list saved in a file that ends with `.m3u` or `.m3u8` |
| **Xtream Codes** | Another way of receiving the list: instead of a link you have three pieces of information, the address of a site, a user name and a password |
| **TV guide**, **EPG** | The schedule: what is on now and what comes next. It often comes together with the playlist; otherwise it is a second link |
| **XMLTV** | The format the TV guide is written in. All you need to know is that “XMLTV link” means “link of the guide” |
| **Group** | A folder of channels inside the list, for example “News” or “Sport” |
| **Kodi**, **VLC** | Other programs that play video. They can read the channels from the Palinsestra server |
| **Stream** | The video of a channel while it travels from the broadcaster to you |
| **DRM** | The lock some broadcasters put on their channels. It opens only with an official licence; a channel with DRM can be watched, never recorded |
| **Replay**, **catch-up** | Watching again a programme that has already been on, when whoever provides the channels keeps a copy |

## 🏠 Home network

| Word | What it is |
|---|---|
| **Router**, or **modem** | The box with the little lights that brings the Internet into your home. All your devices talk to each other through it |
| **Home network** | All the devices connected to your router, by cable or by Wi-Fi. Palinsestra lets **only** devices of the same network talk to each other |
| **Guest network** | A second Wi-Fi many routers offer for friends. Whoever is on it **cannot see** the other devices of the house: it is no good for Palinsestra |
| **IP address** | The “house number” of a device on the home network: four numbers separated by dots, for example `192.168.1.50`. Every device has its own. [How to find it](#finding-the-ip-address-of-a-device) |
| **Port** | The number after the colon in an address, for example `8750` in `192.168.1.10:8750`. If the IP address is the house number, the port is the flat number: it says which program of that device you are knocking at |
| **Browser** | The program you visit websites with: Chrome, Safari, Firefox, Edge. “Open the address in the browser” means typing it in the bar at the top, where you usually type the name of a site |
| **QR code** | The square made of black and white dots. You point the phone's camera at it and it opens an address without typing it |
| **VPN** | A protected connection to another place: the channels that go through it “come out” from there. You need a VPN service of your own; Palinsestra does not provide one |
| **Opening a port on the router** | Making a device of your home reachable from the whole Internet. With Palinsestra you **must never do it** |

## 🧩 The pieces of Palinsestra

| Word | What it is |
|---|---|
| **App** | The program you watch with: on the computer, on the TV or on the phone |
| **Server** | A program that stays **always on** on a computer at home and hands out the channels to all the others. It is optional. It has no screen of its own: you control it from a page that opens in the browser |
| **Server's page** | The one you open by typing in the browser `http://` + the server's IP address + `:8750`, for example `http://192.168.1.10:8750` |
| **Token** | The server's password: a long line of letters and numbers, written by the server at the end of the installation. Whoever has it controls the server: do not hand it around |
| **Six-digit code** | A number that one device shows on its screen and that you type on another, to say “it is me, put them in touch”. It is valid for a few minutes. [Which code is which](connect-everything.md#-which-code-is-which) |
| **Helper** | In the guides for the TVs: a computer, an Android phone or the server, doing the work in place of the TV |
| **NAS** | A small computer without a screen that keeps the files of the house (Synology, QNAP and the like). It is always on, so it is a good home for the server |

## 📦 Installing

| Word | What it is |
|---|---|
| **Installing** | Putting a program on a device so that it stays there and can be opened whenever you want |
| **APK** | The file that contains an app for Android. It ends with `.apk`. Installing it from outside the store is allowed, but Android asks for your consent first |
| **IPK** | The same thing for LG TVs. It ends with `.ipk` |
| **Store** | Play Store on Android, Appstore on Fire TV, “Apps” on LG TVs. Today Palinsestra is in none of the three |
| **Release** | A version of Palinsestra ready to download, published on its GitHub page |
| **Terminal** | A window where you type commands instead of clicking. On Windows it is called **PowerShell** or **Command Prompt**, on Mac and Linux **Terminal**. [How to open it](#opening-the-terminal) |
| **Command** | A line of text to give to the terminal. In the guides you do not have to understand it or retype it: you **copy and paste it** whole, then press **Enter** |
| **Script** | A file with many commands in a row, which does a long job by itself. Palinsestra's scripts say first what they are going to do |
| **Building** (compiling) | Turning the code written by the programmers into the program you open. Only needed if you do not use the ready-made packages. The script does it: you wait. The first time it takes quite a while |
| **Git**, **GitHub** | Git is the program that downloads Palinsestra and keeps it up to date; GitHub is the site where it lives. You do not need an account |
| **Administrator**, **`sudo`** | The permission to change the system. When a command asks for it, you are asked for the computer's password: it is normal to see nothing while you type it |
| **Proxmox** | A system that turns one computer into many separate computers, controlled from a web page. If you do not know whether you have it, you do not |
| **Container**, **LXC**, **CT** | A small Linux system separate from the others, inside a bigger computer. Light: it starts in a few seconds |
| **Virtual machine**, **VM** | A whole pretend computer inside a real one, with its own operating system. Heavier than a container, more isolated |
| **Docker** | A program that runs other programs in separate, ready-made boxes. Many NAS devices offer it |
| **Mount point** | A folder that, when opened, leads somewhere else: a second disk, a NAS. [How to do it](mount-points.md) |
| **NFS**, **SMB** | Two ways in which a NAS lends its folders to other computers. SMB is the Windows one |
| **SSH** | Using another computer's terminal from your own. [How to do it](server-from-scratch.md#handy-commands-ssh) |
| **Backup** | A copy, on another disk, to start again from if something breaks. [How to do it](backup.md) |
| **Developer options**, **debugging** | A hidden menu of TVs and phones that, among other things, lets you install apps from the home network. You turn it on to install and off again right after |
| **Developer mode** (LG) | The equivalent on LG TVs: you enable it with a free LG app and an account, and it has to be renewed every month |

## 🎮 The remote control

| Word | What it is |
|---|---|
| **Arrows** | The ring, or the four keys, you move with: **↑ ↓ ← →** |
| **OK** | The key in the middle of the arrows. On some remotes nothing is written on it: it is the round one in the centre |
| **Back** | The key with the curved arrow ↩. It goes back to the previous screen |
| **Home** | The key with the little house ⌂. It goes back to the TV's home screen |
| **Gear** ⚙ | The symbol of the settings: it is on the screen, and on some remotes it is a key too |
| **Holding** | Pressing a key and letting it go after about a second |

## 🔧 How to do it

### Opening the terminal

| System | How |
|---|---|
| **Windows** | Press the **Windows** key (the one with the logo, at the bottom left of the keyboard), type `powershell` and press **Enter**. A blue or black window with some text opens |
| **macOS** | Press **⌘ + space bar**, type `terminal` and press **Enter** |
| **Linux** | Press **Ctrl + Alt + T**, or look for “Terminal” among the applications |
| **Server, NAS** | You connect from another computer: on Proxmox with the [Shell](proxmox.md#1-run-the-command), otherwise with [SSH](server-from-scratch.md#handy-commands-ssh) |

### Copying and pasting a command

1. In the guide, move the mouse over the grey box of the command: an icon with **two little squares** appears at the top right.
   Press it: the command is copied, all of it.
2. Click inside the terminal window.
3. Paste: **Ctrl + V** on Windows (or a right click), **⌘ + V** on a Mac, **Ctrl + Shift + V** on Linux.
4. Press **Enter**.

While the command works, text scrolls by: that is normal, and it can go on for long. It has finished when the empty line where
you can type comes back. Palinsestra's scripts end with a line that starts with **✓**; if something went wrong it starts with
**✗** and says what.

### Finding the IP address of a device

| Device | Where to look |
|---|---|
| **Palinsestra server** | the script writes it at the end of the installation, together with the token |
| **Windows computer** | type `ipconfig` in the terminal and press Enter: it is the **IPv4 Address** line |
| **Mac** | **System Settings › Network**, choose the Wi-Fi or the cable, then **Details** |
| **Linux** | type `hostname -I` in the terminal and press Enter: it is the first number |
| **LG TV** | **Settings › General › Network**, choose the connection in use. The Developer Mode app shows it too |
| **Android TV, Google TV** | **Settings › Network & Internet**, choose the connected network |
| **Fire TV** | **Settings › My Fire TV › About › Network** |
| **Android phone** | **Settings › Wi-Fi**, tap the connected network |
| **All of them** | your router's page lists the connected devices, each with its address |

The names of the menus change a little from one model to another. When Palinsestra needs you to open an address, it usually
**shows it to you** on the screen: copy it from there.

### Telling whether two devices are on the same network

Look at their IP addresses. At home the **first three numbers are usually the same**: `192.168.1.50` and `192.168.1.23` are on
the same network, `192.168.1.50` and `192.168.5.23` almost certainly are not. If they differ, one of the two is probably on the
guest Wi-Fi, or it is a phone using the SIM's data instead of the Wi-Fi.

### Giving a device an address that does not change

Left to itself, the router may give a device a different address every now and then, and the saved connections stop working.
To avoid that, you open the router's page and “reserve” the address for that device: the entry is usually called **DHCP
reservation**, **Reserved address** or **Static IP**. Every router has its own page: search for the model, written on the label
under the box, together with “DHCP reservation”. It is worth doing for the server and for the TVs.

### Opening an address from the phone

1. Check that the phone is connected to the **home Wi-Fi**, not to the mobile operator's network.
2. Open the browser (Chrome, Safari…).
3. Tap the bar at the top and type the **complete address, numbers and dots included**, for example `192.168.1.50:8755`.
   Careful: the colon comes before the last number.
4. Press **Go**. If an Internet search starts instead of the page, type `http://` in front too.
