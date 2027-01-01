<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 🧰 The server from scratch, in a container or VM of your own

[← All the guides](../README.md) · [🇮🇹 Italiano](../server-da-zero.md) · [Installing the server](install-server.md)

This guide starts from a system just created, or still to be created, and gets to the connected devices. It is good for an LXC container, a virtual machine (VM) or an old computer with **Debian** or **Ubuntu**, whether on Proxmox or elsewhere.

> [!TIP]
> **Do you have Proxmox and no preferences?** You do not need this page: [a single command](proxmox.md) creates the container and does all the rest.

**Container or VM?** If you cannot decide: **container**. It uses less and starts right away. The VM is worth it if you want the highest isolation, if you want to keep Docker there too, or if your system does not know LXC containers.

Do you already have a system ready? Go to [step 2](#2-prepare-the-system).

## 1. Create the container or the VM

The sizes: **2 processors, 2 GB of memory, 12 GB of disk**, plus the space for the recordings if you want to keep them there (a high-definition channel takes roughly 2 to 4 GB an hour). They also hold the tools for building the program, which are needed at every update.

### Way 1: a container on Proxmox

The names are those of Proxmox's page in English, the language it starts with.

1. **Download the Debian template.** On the left click the **local** storage, then **CT Templates › Templates**. Search for `debian-13-standard`, select it and press **Download**. ✅ **It worked if** at the end you read **TASK OK**.
2. At the top right press **Create CT** and fill in the tabs, one after the other:

   | Tab | What to put |
   |---|---|
   | **General** | **Hostname**: `palinsestra`. **Password**: a new one, it is that of the container's `root` user. Leave **Unprivileged container** and **Nesting** ticked |
   | **Template** | the downloaded template |
   | **Disks** | **Disk size**: 12, or more if you record there |
   | **CPU** | **Cores**: 2 |
   | **Memory** | **Memory**: 2048 |
   | **Network** | **IPv4**: **DHCP**, or **Static** with a free address and `/24` at the end (`192.168.1.10/24`) and in **Gateway** the router's address |
   | **DNS** | leave empty |
   | **Confirm** | tick **Start after created** and press **Finish** |

3. On the left click the new container, then **Options**: double click **Start at boot** and tick it, so it comes back on by itself.
4. Open **Console** (if it is black, press Enter) and log in with `root` and the password from before.

✅ **It worked if** you see a line that ends with `#`, where you can type.

> [!NOTE]
> **Nesting** lets Debian 13 isolate its services: without it, the server may not start. **Unprivileged** means that, even if someone took control of the container, on Proxmox they would be nobody.

### Way 2: a VM on Proxmox

1. **Download Debian.** From [debian.org/distrib/netinst](https://www.debian.org/distrib/netinst) copy the link of the image for **amd64**. In Proxmox: storage **local › ISO Images › Download from URL**, paste, press **Query URL** and then **Download**.
2. At the top right **Create VM**:

   | Tab | What to put |
   |---|---|
   | **General** | **Name**: `palinsestra` |
   | **OS** | the Debian image just downloaded |
   | **System** | tick **Qemu Agent**, the rest as it is |
   | **Disks** | **Disk size**: 20, or more if you record there. Tick **Discard** |
   | **CPU** | **Cores**: 2 |
   | **Memory** | 2048 |
   | **Network** | as it is: bridge `vmbr0` |
   | **Confirm** | tick **Start after created**, then **Finish** |

3. Open **Console** and follow Debian's installation. The proposed answer is fine almost everywhere. Mind two points:
   - when it asks for the **root password**, leave it **empty** and go on: that way your user will be able to use `sudo`;
   - in **Software selection** untick the desktop environment and put **SSH server** and **standard system utilities**.
4. At the end the VM restarts. Click the VM, **Options › Start at boot**: tick it.
5. From the **Console** log in with your user.

### Way 3: elsewhere

Another program for virtual machines, a mini PC, an old laptop: install Debian 13 or Ubuntu 24.04, without a graphical environment, with the same sizes. If it is a VM, choose the **bridge** network (or “bridged adapter”), not **NAT**: with NAT the TVs do not see it.

## 2. Prepare the system

The commands are given **inside** the container or the VM, one at a time. If you logged in as `root` that is fine; otherwise write `sudo` in front and type your user's password when it asks for it.

**Update:**

```sh
apt update && apt -y full-upgrade
```

✅ **It worked if** the line where you type comes back, without lines starting with `E:`. If `Temporary failure resolving` appears, the system cannot reach the Internet: check address and gateway.

**Set the time**, which matters for the TV guide and for the recordings. Put your own zone in place of `Europe/Rome` (the list: `timedatectl list-timezones`):

```sh
timedatectl set-timezone Europe/Rome && date
```

✅ **It worked if** the last line shows the right time. If in a container `timedatectl` refuses, use `ln -sf /usr/share/zoneinfo/Europe/Rome /etc/localtime`.

**Only in a VM**, so that Proxmox can turn it off and save it properly: `apt install -y qemu-guest-agent`, then turn it off and on again from Proxmox.

**Look at the address** and write it down:

```sh
hostname -I
```

It is the first number, for example `192.168.1.10`. Make it stay always the same: [how it is done](words.md#giving-a-device-an-address-that-does-not-change).

### Handy commands: SSH

Proxmox's **Console** does not always let you paste. **SSH** is a way of using another computer's terminal from your own, where pasting works. From the [terminal](words.md#opening-the-terminal) of your computer:

```sh
ssh YOUR-USER@192.168.1.10
```

The first time it asks whether you trust it: type `yes`. Then the password; while you type it nothing is shown. In a container, where there is only `root`, there is a quicker way: from **Proxmox's** Shell type `pct enter 100`, with the container's number, and you are in.

## 3. Install the server

> [!TIP]
> 🪄 **Would you rather choose from a page?** [Open the command page](https://konjikinoyami1991.github.io/Palinsestra/?lang=en#where=linux): choose the options and it writes the command, to copy and paste. If a value is wrong it tells you first.

Copy the whole box, paste it and press Enter:

```sh
{ command -v git >/dev/null || { $(command -v sudo) apt-get update && $(command -v sudo) apt-get install -y git; }; } &&
{ [ -d ~/Palinsestra ] || git clone https://github.com/KonjikiNoYami1991/Palinsestra.git ~/Palinsestra; } &&
$(command -v sudo) ~/Palinsestra/install/server-linux.sh --update
```

It takes a few minutes and asks no questions: if you would rather choose one step at a time, add ` --wizard` at the end of the last line. ✅ **It worked if** it ends with **✓ Palinsestra Server is running**, the address and the **token**. The token is the server's password: copy it and keep it safe.

From now on the server comes on by itself together with the system. You can add, at the end of the last line:

| Option | What it does |
|---|---|
| `--recordings /mnt/recordings` | records in another folder: [it has to be connected first](mount-points.md) |
| `--backups /mnt/backups` · `--playlists /mnt/playlists` | the same, for the safety copies and for the playlist files |
| `--wizard` | guided installation: one question at a time |
| `--port 8751` | uses another port |
| `--worldlivetv` | adds the [WorldLiveTV channels](worldlivetv.md) |
| `--lang en` | chooses the language of the messages |

The choices stay after the updates too, without writing them again.

## 4. Open the page and add the lists

1. From your computer open `http://192.168.1.10:8750`, with **your** address.
2. Paste the token. ✅ **It worked if** the channel page opens, with **Administration** in the menu.
3. In **Administration › Playlists** paste the link of your list: [how](using-the-server.md#-playlists-and-guides).

Does the page not open? From the container or the VM type `systemctl status palinsestra` (you leave with **Q**): if it does not say **active (running)**, the reason is in `journalctl -u palinsestra -n 30`. If instead it is running, the problem is the network: read the next point.

## 5. The network, if it is not the simple one

In a house with a single router you do not have to do anything: skip to [step 6](#6-connect-the-devices).

### Several separate networks (VLAN)

Some people keep the TVs in a different network from the computers'. It works, but the **automatic search** looks only in the server's network: the TVs have to be added **by typing their address**. In the router or in the firewall these permissions are needed:

| From | To | Port (TCP) | For |
|---|---|---|---|
| TVs, phones, computers | server | 8750 | watching and using the page |
| server | TVs and phones | 8755 | [keeping the lists the same](manage-from-another-device.md) |
| server | LG TV | 9922 and 9991 | installing the app, that day only |
| server | Android TV, Fire TV | 5555, or the port shown by the TV | installing the app, that day only |

The handiest, if you can: give the container the same network as the TVs (**Network › VLAN Tag** in Proxmox).

### Proxmox's firewall

It is off, if you did not turn it on. If it is on: click the container or the VM, **Firewall › Add**, **Direction** `in`, **Action** `ACCEPT`, **Protocol** `tcp`, **Dest. port** `8750`, **Source** your network (`192.168.1.0/24`), tick **Enable**.

> [!CAUTION]
> **Do not open any port on the router.** To watch from outside you need a VPN to your home: [Away from home](using-the-server.md#-away-from-home).

### What is **not** needed

- **`/dev/net/tun`**, often mentioned for VPNs in containers: the [server's VPN](using-the-server.md#️-the-servers-vpn) does not use it.
- **The graphics card**: TVs, apps and players receive the channels as they arrive; for [browsers](using-the-server.md#-watching-in-the-browser), when needed, the processor converts them.
- **A privileged container**, not even for the NAS: [this is how it is done](mount-points.md).

## 6. Connect the devices

The server is ready. In this order:

1. the computer, the TVs, the phones and Kodi: [Connecting everything](connect-everything.md#-connecting-each-device);
2. where to record: [Mount points](mount-points.md);
3. who sees what: [Users](using-the-server.md#-users).

## 7. Keeping it in order

| What | How | How often |
|---|---|---|
| Updating Palinsestra | the command of [step 3](#3-install-the-server) again, or **Administration › Updates** | when you want the novelties |
| Updating Debian | `apt update && apt -y full-upgrade` | once a month |
| Making a **backup** | [Backup and restore](backup.md) | by itself, every night |
| Checking that it is running | `systemctl status palinsestra` | if something is wrong |

**Make the backup now**, not when you need it: [two minutes are enough](backup.md).

## What was tried

Tests of 29 December 2026.

✅ **Tried:** the command of [step 3](#3-install-the-server) on Debian 13 in a container (installation, different port, folder of the recordings, update, removal), and the containers created on a virtual Proxmox VE 9.3.

⚠️ **Never tried:** the steps of the **virtual machine** (installing Debian and **virtiofs**), written following the manuals of Proxmox and Debian; real NAS; ARM processors. If a screen is different from how you find it here, [tell us](troubleshooting.md#asking-for-help).

---

**Next:** [Mount points: giving more space →](mount-points.md) · [Backup and restore →](backup.md) · [Using the server →](using-the-server.md)
