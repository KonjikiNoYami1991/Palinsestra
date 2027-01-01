<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 🧱 The server on Proxmox, with one command

[← All the guides](../README.md) · [🇮🇹 Italiano](../proxmox.md) · [Installing the server](install-server.md)

**Proxmox VE** is a system that turns one computer into many separate computers. You control it from a web page. If you do not have it and do not know what it is, you do not need this page: go back to [Installing the server](install-server.md).

## Which way do I choose?

> [!TIP]
> **If you do not know what to choose, use the command below.** It creates a container, puts the server in it and turns it on.

| Way | When | Where |
|---|---|---|
| **The command on this page** | almost always | keep reading |
| **Container or virtual machine of your own** | you want to decide every detail, or already have one | [Container or VM of your own](server-from-scratch.md) |
| **Docker** | you already have a machine with Docker | [Installing the server](install-server.md#-way-a-docker) |

Two words you will often meet:

- a **container** (in Proxmox **CT**, or **LXC**) is a small Linux system separate from the others, which uses Proxmox's engine: it is light and starts in a few seconds. It is what the command creates;
- a **virtual machine** (**VM**) is a complete pretend computer, with its own operating system: heavier, more isolated.

## Automatic or guided?

| | How it works | How to run it |
|---|---|---|
| **Automatic** | it goes on by itself, without questions, with the recommended values or with the [options](#5-all-the-options) you add | the command below, as it is |
| **Guided** | it asks one question at a time, inside the Shell, with the recommended answer already written; at the end it shows the summary, and until you confirm it changes nothing | the same command, with ` --wizard` at the end |

In the guided one you move with the arrows, with **Tab** you go to the buttons at the bottom and with **Enter** you confirm. **Back** returns to the previous question.

## 1. Run the command

> [!TIP]
> 🪄 **Would you rather choose from a page?** [Open the command page](https://konjikinoyami1991.github.io/Palinsestra/?lang=en#where=proxmox): choose the options and it writes the command, to copy and paste. If a value is wrong it tells you first.

1. From the computer open Proxmox's page in the browser: it is usually `https://PROXMOX-ADDRESS:8006`.
2. Log in as the **root** user.
3. On the left click the **name of the node**: it is the entry with the symbol of a computer, under **Datacenter**.
4. In the column beside it choose **Shell**. A black box opens: it is Proxmox's [terminal](words.md#opening-the-terminal).
5. Copy this command, paste it there (right click › Paste, or **Ctrl + Shift + V**) and press **Enter**:

```sh
bash <(curl -fsSL https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main/install/proxmox-lxc.sh)
```

It asks no questions (if you want them, add `--wizard`). First it writes what it is about to do, then it goes on by itself for a few minutes, while a lot of text scrolls by: that is normal. Do not close the page until it has finished.

✅ **It worked if** the last lines begin with **✓ Container … is ready** and, just above, you find the **address** and the **token** (the server's password).

❌ **If it stops with ✗**, the line says why. The container left halfway is removed by itself: fix it and run the same command again. The most common cases are [at the bottom](#if-something-is-wrong).

**Do you only want to see what it would do?** Add `--dry-run` at the end: it changes nothing.

## 2. Three things to do right away

1. **Copy the token** and keep it like a password.
2. **Open the address** written at the end, for example `http://192.168.1.10:8750`, and sign in with the token.
3. **Fix the address.** Left alone the router might change it. The last part of the text says which address to reserve and for which network card (a code such as `BC:24:11:…`): [how it is done](words.md#giving-a-device-an-address-that-does-not-change).

Then go on with [Using the server](using-the-server.md): add the playlists and [connect TVs, phones and computers](connect-everything.md).

## 3. Using a USB disk, a NAS or another folder

Unless told otherwise the recordings are on the container's disk, which is 32 GB: enough for a few hours of high-definition channels.

In the [command page](https://konjikinoyami1991.github.io/Palinsestra/?lang=en#where=proxmox) press **Add a folder** or **Add a physical disk**: for each one choose **what** to connect, **where** to make it appear inside the container and **what it is for**. If the container is already there, choose **Folders and disks** first. Step by step, UUID of the disk included:
[Mount points, the short way](mount-points.md#-container-the-short-way).

For a **NAS** two things are needed first:

1. In Proxmox open **Datacenter › Storage › Add** and choose **NFS** (or **SMB/CIFS**). In **ID** type a short name, for example `nas`. In **Server** the address of the NAS. In **Export** (or **Share**) choose the folder from the list. In **Content** choose **Backup**: that way the same NAS is ready for the backups too. Press **Add**.
2. Give the server the [permission to write there](mount-points.md#-the-permissions): it is the step almost everybody skips.

The folder to write in the page is `/mnt/pve/nas/palinsestra`: `/mnt/pve/nas` is the place where Proxmox shows the storage called `nas`. The script checks that it can write there **before** creating anything.

> [!WARNING]
> **What is on a NAS, on a USB disk or in a Proxmox folder does not go into Proxmox's backup.** [What goes in and what does not](backup.md#-what-goes-into-proxmoxs-backup).

## 4. Updating

Run **the same command** as at the beginning again. It notices that the container is already there and updates the server in it: playlists, settings and recordings stay. From the server's page there is also [the button](install-server.md#-updating).

The container's Debian system is updated separately, every now and then. In Proxmox's Shell, putting your container's number in place of `100`:

```sh
pct exec 100 -- sh -c 'apt-get update && apt-get -y upgrade'
```

## 5. All the options

They are added at the end of the command, one after the other. The [command page](https://konjikinoyami1991.github.io/Palinsestra/?lang=en#where=proxmox) does it for you.

| Option | What it changes | If you leave it out |
|---|---|---|
| `--wizard` | guided installation: one question at a time | it goes on by itself |
| `--id 120` | number of the container | the first free one |
| `--hostname tv` | name | `palinsestra` |
| `--cores 4` · `--memory 4096` | processors · memory in MB | 2 · 2048 |
| `--disk 64` | disk, in GB | 32, or 12 if the recordings go elsewhere |
| `--swap 1024` | spare memory on the disk, in MB | 512 |
| `--storage NAME` | on which storage to put it | `local-lvm` or `local-zfs`, otherwise the one with most space |
| `--template-storage NAME` | where to keep the downloaded Debian template | `local` |
| `--mount FROM:WHERE[:ro][:USE]` | connects a Proxmox folder, a NAS or a disk (`UUID=…`): [how to write it](mount-points.md#-container-the-short-way). It can be repeated, and works for a container that is already there too | none |
| `--unmount WHERE` | removes a connection from a container that is already there; the files stay | |
| `--list-disks` | lists the disks with their UUID, without doing anything else | |
| `--recordings /path` | shortcut for `--mount /path:/mnt/recordings:recordings`, only when creating | the container's disk |
| `--port 8751` | port of the server | 8750 |
| `--worldlivetv` | adds the [WorldLiveTV channels](worldlivetv.md) | they are not there |
| `--ip 192.168.1.10/24 --gateway 192.168.1.1` | fixed address decided by you; `gateway` is the router's address | the router gives it |
| `--ipv6 auto` | IPv6: `auto`, `dhcp` or an address such as `fd00::10/64` (with `--gateway6`, if needed) | off |
| `--dns 192.168.1.1` | who translates the names of the sites into addresses; more than one with commas | automatic |
| `--search-domain home.lan` | search domain | automatic |
| `--bridge vmbr1` | the virtual “network socket” to connect it to | the first, usually `vmbr0` |
| `--vlan 20` | separate network, if you use them | none |
| `--mtu 1400` · `--mac BC:24:11:0A:0B:0C` | size of the packets · address of the network card | that of the bridge · at random |
| `--timezone Europe/Rome` | time zone, it matters for the time of the recordings | Proxmox's |
| `--tags tv,media` | other labels, besides `palinsestra` | no others |
| `--ask-password` | asks for a password for `root`, to log in from the **Console** | none: you get in with `pct enter` |
| `--ssh-key 'ssh-ed25519 AAAA…'` | your public SSH key, or the Proxmox file that contains it | none |
| `--protection` | Proxmox refuses to delete the container by mistake | it can be deleted |
| `--no-onboot` | it does not come on by itself with Proxmox | it comes on by itself |
| `--new` | creates a second container | updates the one that is there |
| `--keep` | if the installation fails it does not remove the container, so that you can look inside | it removes it |
| `--lang it` | messages in Italian; `--lang en` in English | the language of the system |
| `--dry-run` | only shows | |

The password is never written in the command: it would stay in Proxmox's history. That is why `--ask-password` asks for it while the script is working.

Memory, processors and disk can also be changed later, from Proxmox's page: click the container, then **Resources**. The disk can only be enlarged (**Volume Action › Resize**).

## 6. Deleting the container

```sh
bash <(curl -fsSL https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main/install/proxmox-lxc.sh) --uninstall
```

It is the only time it asks you to confirm: type `y` and press Enter. Before deleting, it saves playlists, settings, users and token in a file inside Proxmox's `/root`, and tells you its name ([how to put them back](backup.md#putting-the-data-back-in-a-new-container)). The recordings **inside** the container are lost, those on a NAS or on a USB disk stay.

## What exactly it does

- It creates a **Debian 13** container from Proxmox's official template, **unprivileged**: even its administrator, seen from Proxmox, is an ordinary user. It is the [recommended](https://pve.proxmox.com/wiki/Linux_Container#pct_settings) choice.
- Inside it runs [`install/server-linux.sh`](../../../install/server-linux.sh), the same script used by those who install without Proxmox.
- **It does not touch other containers, virtual machines or storages.** It recognises its own by a line in the container's notes (**Summary › Notes**): do not delete it.
- If something goes wrong it removes only what it created at that moment. The downloaded Debian template stays, useful for the next attempt.
- No special permissions are needed: the server's VPN does not use `/dev/net/tun`, and when it converts a video for the browser it uses the processor, so there is no graphics card to pass to the container.

You need Proxmox VE 8 or later; 9 is recommended. Version 8 has no longer received updates [since August 2026](https://pve.proxmox.com/wiki/FAQ).

## If something is wrong

| What you read or see | What to do |
|---|---|
| “This command is for the Proxmox VE host” | you are inside a container or a VM. Click the **name of the node**, then **Shell** |
| “The container got no address from the router” | the router does not assign them by itself, or the network is another one: add `--ip` and `--gateway`, or `--bridge` or `--vlan` |
| “has an address but cannot reach the Internet” | check that `--gateway` is the router's address; try `--dns 1.1.1.1` |
| “has … GB left and … are needed” | add `--disk 12`, or `--storage` with another name |
| The disk with that UUID is not found | check that it is plugged in and on, then make [the list](mount-points.md#finding-the-uuid-of-a-usb-disk) again |
| “The server could not write to …” | [the permissions](mount-points.md#-the-permissions) |
| It ended well, but the page does not open | the computer must be in the [same network](words.md#finding-out-whether-two-devices-are-on-the-same-network). If you use Proxmox's firewall: [the rule](server-from-scratch.md#proxmoxs-firewall) |
| After restarting Proxmox the container stays off | often the NAS connects later: [how to fix it](mount-points.md#if-the-nas-is-off) |
| You lost the token | `pct exec 100 -- cat /var/lib/palinsestra/server-token`, with your number in place of 100 |

## What was tried

Tests of 29, 30 and 31 December 2026, on a **real Proxmox VE 9.3 but inside a virtual machine**, not on a home mini PC.

✅ **Tried:** creation from beginning to end, updating with the same command, folder of the recordings on the host, on a test NAS through NFS and through SMB, interruption halfway (everything stays as before), Proxmox's backup and restore, removal with the data saved. Folders and disks: **emulated** ext4, exFAT and NTFS USB disks connected by UUID,
added and removed from a container that is already there too, read-only, turning on again with a disk unplugged.

✅ **It also succeeded on a home Proxmox:** the automatic creation, with the starting values.

⚠️ **Never tried:** real USB disks, real NAS (the menus change with the maker), Proxmox VE 8, ARM processors, real WorldLiveTV channels. If something does not add up, [tell us how it went](troubleshooting.md#asking-for-help).

---

**Next:** [Using the server →](using-the-server.md) · [Mount points: giving more space →](mount-points.md) · [Backup →](backup.md)
