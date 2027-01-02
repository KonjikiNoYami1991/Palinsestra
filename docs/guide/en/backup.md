<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 💾 Backing up and restoring the server

[← All the guides](../README.md) · [🇮🇹 Italiano](../backup.md) · [Using the server](using-the-server.md)

A backup is a copy to start again from if a disk breaks or someone makes a mess. It is worth something only if it is **on another disk** and if you know **what it contains**. Choose the part that concerns you: [Proxmox](#️-on-proxmox) · [Docker](#-with-docker) · [Computer or VM without Proxmox](#-without-docker-and-without-proxmox).

## What there is to save

| | Where it is | If you lose it |
|---|---|---|
| **Playlists, settings, users, token, favourites** | data folder: `/var/lib/palinsestra`, or `server/data` with Docker | you redo everything by hand |
| **User names and passwords of the lists, VPN** | `secrets` folder: inside the data one, or `server/secrets` with Docker | you type them again |
| **Recordings** | `recordings` folder in the data, or where you chose | they do not come back |
| The program | it is downloaded again | nothing |

The server already makes by itself one copy a day of its **archive** ([details](using-the-server.md#-backup)), but on the same disk and without the lists' passwords or recordings. It protects you from a mistake, not from a broken disk. Don't give those copies to others if you use [derived playlists](playlists.md#creating-a-child-and-editing-it): they also hold the addresses of their channels, and those of Xtream Codes contain user name and password.

> [!WARNING]
> These backups contain passwords and tokens. Keep them where only you can read them.

---

## 🖥️ On Proxmox

### Turning the automatic backup on

1. You need a place **different from Proxmox's disk**: a NAS is perfect. If it is not there yet: **Datacenter › Storage › Add › NFS** (or **SMB/CIFS**), and in **Content** choose **Backup**.
2. **Datacenter › Backup › Add**. In **Storage** choose the NAS; in **Schedule** the time, for example `02:30`; in the list tick Palinsestra's container or VM. In **Retention** choose how many copies to keep, for example **Keep Last** 7. Press **Create**.
3. Try it right away: select the row just created and press **Run now**. ✅ **It worked if** at the bottom, among the tasks, you read **OK**.

You do not need to turn anything off: Proxmox takes a snapshot and copies that.

### 📦 What goes into Proxmox's backup

**Read this table.** The backup says **OK** even when your largest files are not in it.

| Where things are | Does it go in? |
|---|---|
| Main disk of the container (**Root Disk**): program, playlists, settings, token | ✅ yes |
| Recordings left on the main disk | ✅ yes, and they make it larger |
| Container: extra disk (**Mount Point** created in a storage) | ❌ **no**, until you tick **Backup** on that mount point |
| Container: Proxmox folder, NAS or USB disk connected (`--mount`, `pct set … -mp0 /…`) | ❌ **never** |
| VM: all its disks | ✅ yes, except those you removed **Backup** from |
| VM: folder of a NAS (NFS, SMB) or virtiofs | ❌ **never**: it is not a disk of the VM |

<sub>Sources: [Proxmox, backup of containers](https://pve.proxmox.com/pve-docs/pve-admin-guide.html#chapter_vzdump) (“Device and bind mounts are never backed up”) and [bind mounts](https://pve.proxmox.com/pve-docs/pve-admin-guide.html#_bind_mount_points).</sub>

**So, for recordings on a NAS** the NAS has to take care of it: use its backup program towards another disk or another NAS. Several disks in RAID are not a backup: they protect from a broken disk, not from a deletion.

**How to check:** open the result of the last backup (double click on the task, at the bottom). For a container you find lines such as *including mount point rootfs* and *excluding bind mount point mp0*: the second is a folder that was **not** saved.

### Restoring

1. On the left click the storage of the backups, then **Backups**. Choose the copy and press **Restore**.
2. With **a new number** a second container is born beside the earlier one: it is the safest way to try. With the same number, the present one is **replaced**.
3. If you are doing a test, turn the original off before turning the copy on: they would have the same address and the same token.

✅ **It worked if** you open the server's page and find your playlists again.

The folders of Proxmox or of the NAS are not in the copy, but the connection is: if the folder still exists, it is found in its place. If the restore refuses it, run it from the Shell as `root`: only root can connect folders of the host.

### Putting the data back in a new container

When you delete the container with `--uninstall`, the script saves the data in a file such as `/root/palinsestra-data-100-20261229-153000.tar.gz`. To put it back, [create the new container](proxmox.md), then in Proxmox's Shell (in place of `101` the new number, in place of `FILE` the name of the file):

```sh
pct push 101 /root/FILE /root/data.tar.gz
pct exec 101 -- sh -c 'systemctl stop palinsestra && tar -xzpf /root/data.tar.gz -C /var/lib && chown -R palinsestra: /var/lib/palinsestra && rm /root/data.tar.gz && systemctl start palinsestra'
```

✅ **It worked if** the page opens with **the token from before**, and playlists, settings and users are back.

---

## 🐳 With Docker

**No hidden volume.** Docker often puts the data in *volumes*, which it keeps in a folder all of its own: whoever copies their files does not notice and loses them. Palinsestra **does not use any**. Everything is in ordinary folders inside `~/Palinsestra/server`:

| Inside `server/` | What it contains |
|---|---|
| `data/` | playlists, settings, users, token, recordings |
| `secrets/` | user names and passwords of the lists, VPN |
| `data-wltv/` | WorldLiveTV component: it is created again by itself |
| `.env` | your choices: port and user |
| `docker-compose.override.yml` | only if you created it |

> [!NOTE]
> **Did you use a volume before?** Palinsestra's file never had any, but if you started the server by hand there may be one. `install/server-docker.sh --update` recognises it, stops the server, copies the data into `server/data`, compares every file and starts again from there. The old volume is **not touched**: at the end the script tells you how to remove it, when you are sure.

### Making the backup

The server has to be stopped for a few seconds, otherwise you risk copying the archive halfway through a write. From the `Palinsestra` folder:

```sh
(cd server && docker compose stop)
sudo tar -czpf ~/palinsestra-$(date +%F).tar.gz --exclude=server/data/recordings --exclude=server/data/cache server
(cd server && docker compose start)
```

✅ **It worked if** `ls -lh ~/palinsestra-*.tar.gz` shows the file with today's date. **Copy it to another disk.**

This copy leaves out the recordings, which are huge: remove `--exclude=server/data/recordings` if you want those too. If you put them in another folder with `docker-compose.override.yml`, **they are not here**: they have to be saved separately.

### Restoring, on another computer too

1. Install Docker and download Palinsestra: [the first steps](install-server.md#-way-a-docker).
2. If the server has already started there, stop it: `(cd ~/Palinsestra/server && docker compose down)`. If there is something you need in `server/data`, move it.
3. From the `Palinsestra` folder, with the name of your file:

   ```sh
   sudo tar -xzpf ~/palinsestra-2026-12-29.tar.gz server/data server/secrets server/.env
   install/server-docker.sh
   ```

✅ **It worked if** the page opens with the token from before and the playlists are there.

If the server complains about permissions, the folders must belong to the numbers written in `server/.env` (`PUID` and `PGID`): `sudo chown -R 1000:1000 server/data server/secrets`.

---

## 🐧 Without Docker and without Proxmox

For a mini PC, an old computer or a VM elsewhere.

```sh
sudo systemctl stop palinsestra
sudo tar -czpf ~/palinsestra-$(date +%F).tar.gz -C /var/lib --exclude=palinsestra/recordings --exclude=palinsestra/cache palinsestra
sudo systemctl start palinsestra
```

✅ **It worked if** `ls -lh ~/palinsestra-*.tar.gz` shows today's file. **Copy it to another disk.**

To restore, [install the server](server-from-scratch.md#3-install-the-server) and then:

```sh
sudo systemctl stop palinsestra
sudo tar -xzpf ~/palinsestra-2026-12-29.tar.gz -C /var/lib
sudo chown -R palinsestra: /var/lib/palinsestra
sudo systemctl start palinsestra
```

✅ **It worked if** the page opens with the token from before and the playlists are there.

---

**Next:** [Using the server →](using-the-server.md) · [Troubleshooting →](troubleshooting.md)
