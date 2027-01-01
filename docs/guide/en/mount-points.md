<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 🔗 Mount points: giving a container or a VM more space

[← All the guides](../README.md) · [🇮🇹 Italiano](../mount-point.md) · [The server on Proxmox](proxmox.md)

A container or a virtual machine sees only its own disk. A **mount point** is a folder that, opened from inside, leads **somewhere else**: a second disk, a Proxmox folder, a NAS. For Palinsestra it is almost always needed for one thing: putting the **recordings** where there is space.

For example: inside the container you open `/mnt/recordings`, but the files end up on the NAS.

> [!IMPORTANT]
> **What goes there and what does not.** Recordings and backup copies: yes, anywhere. The server's main folder (`/var/lib/palinsestra`): **no, never on a NAS**. It contains an archive that can get damaged on a network disk ([why](https://www.sqlite.org/useovernet.html)).

## Which one do I choose?

| You have… | And want… | Use | In Proxmox's backup? |
|---|---|---|---|
| a **container** | to use a USB disk, a NAS or a Proxmox folder | [the command page](#-container-the-short-way) ⭐ | ❌ **never** |
| a **container** not created by our command | to record on a NAS or in a Proxmox folder | [host folder](#-container-a-folder-of-proxmox-or-of-a-nas) | ❌ **never** |
| a **container** | a second disk all of its own | [volume](#-container-an-extra-disk) | ❌ **no**, unless you tick **Backup** |
| a **VM** | to record on a NAS | [network share](#️-vm-the-folder-of-a-nas) ⭐ | ❌ **never** |
| a **VM** | a second disk all of its own | [added disk](#️-vm-an-extra-disk) | ✅ yes, unless you remove it |
| a **VM** | a Proxmox folder | [virtiofs](#️-vm-a-proxmox-folder-with-virtiofs) | ❌ **never** |

⭐ = the right choice almost always. A container and a VM work in different ways: follow only the part that concerns you. If you used [the command for Proxmox](proxmox.md), you have a **container**.

> [!CAUTION]
> **“Never” means that, if that disk breaks, you have no copy**, even if Proxmox says the backup succeeded. The details and the remedies: [Backup](backup.md#-what-goes-into-proxmoxs-backup).

In the commands, `100` is the number of your container or VM: you read it on the left in Proxmox's page. The **Shell** is Proxmox's: click the name of the node, then **Shell**.

---

## ⚡ Container: the short way

It is for containers created with [our command](proxmox.md). The script does everything: it connects, checks the permissions and configures the server. It works both while you create the container and later.

**1. Open the [command page](https://konjikinoyami1991.github.io/Palinsestra/?lang=en#where=proxmox).** If Palinsestra is already installed, choose **Folders and disks**. Then press **Add a folder** or **Add a physical disk**.

**2. Fill in the row.** You can add as many as you want:

| Box | What to write |
|---|---|
| **Folder of Proxmox** | where the files really are. For a NAS [added to Proxmox](#-container-a-folder-of-proxmox-or-of-a-nas) (step 1) with the name `nas`: `/mnt/pve/nas/palinsestra` |
| **UUID of the disk** | the code of the disk: you find it [below](#finding-the-uuid-of-a-usb-disk) |
| **Where in the container** | the path the container will see: **you choose it**, for example `/mnt/video` |
| **What it is for** | recordings, safety copies, playlist files, or only to be seen |
| **Read-only** | from inside the container nobody will be able to change or delete those files |

**3. Copy the command and paste it in Proxmox's Shell.** If the container is already there it turns off and on again, and the server is updated: it takes a few minutes. ✅ **It worked if** you read **✓ The server will be able to write there** and at the end **✓ Palinsestra Server is running**.

### Finding the UUID of a USB disk

The **UUID** is a code written inside the disk. Names like `/dev/sdb` change from one start to the next, the UUID does not: that is why it is used. Plug the disk into the computer that runs Proxmox, wait a few seconds and in Proxmox's Shell type:

```sh
bash <(curl -fsSL https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main/install/proxmox-lxc.sh) --list-disks
```

It shows name, size and code of every disk, and changes nothing. Copy the `UUID=…` line of the right disk.

- **The disk is never formatted**, and the files in it stay. For recordings and safety copies the server creates a folder of its own, `palinsestra`, and writes only there.
- **ext4, xfs, btrfs, NTFS, exFAT and FAT32** are fine. With FAT32 no file can be larger than 4 GB, about an hour of high-definition recording.
- **Is it empty or new?** Prepare it in Proxmox: click the node, **Disks › Directory › Create: Directory**. ⚠️ **It deletes everything** on the disk you choose. Proxmox then shows it in `/mnt/pve/NAME`: use a folder in there, for example `/mnt/pve/NAME/palinsestra`.

### What happens if you unplug the disk

- **Proxmox still starts**, after waiting for the disk for at most 30 seconds, and so does the container.
- The server works, but does not record: the disk's folder is empty and protected, so nothing ends up on Proxmox's disk by mistake.
- **When you plug it back in, restart Proxmox.** Or, from the Shell, without restarting everything: `mount -a`, then `pct reboot 100`.
- Before unplugging it: `pct shutdown 100`, then `umount /mnt/drives/NAME`. That way you do not lose the last recording.

<details>
<summary><b>The same, writing the command by hand</b></summary>

After `--mount` go **from where**, a colon, **where**, and if needed `:ro` (read-only) and the use (`recordings`, `backups` or `playlists`). It is repeated for each folder:

```sh
bash <(curl -fsSL https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main/install/proxmox-lxc.sh) \
  --mount UUID=1234-ABCD:/mnt/usb:recordings \
  --mount /mnt/pve/nas/film:/mnt/film:ro
```

To remove a connection: `--unmount /mnt/film`. The files stay where they are. To change it, put `--unmount` and the new `--mount` together. Disks connected like this have a line in `/etc/fstab`; before writing it the script saves a copy in `/etc/fstab.palinsestra-backup`.

</details>

---

## 📁 Container: a folder of Proxmox or of a NAS

Here are the same steps done by hand, useful for a container you did not create with our command.

It is called a *bind mount*. The container does not connect to the NAS: Proxmox does, and then lends it the folder.

**1. Show the NAS to Proxmox** (if you use a Proxmox disk skip to step 2). **Datacenter › Storage › Add › NFS**, or **SMB/CIFS**. In **ID** a short name, for example `nas`; in **Content** choose **Backup**. ✅ **It worked if** on the left, under the node, `nas` appears without a question mark. Its folder is now `/mnt/pve/nas`.

**2. Create a folder just for Palinsestra.** In Proxmox's Shell:

```sh
mkdir -p /mnt/pve/nas/palinsestra
```

Always use a subfolder, never `/mnt/pve/nas` on its own: that way, if the NAS is off, the folder is not there and nobody records on Proxmox's disk by mistake.

**3. Give the permission to write there:** [The permissions](#-the-permissions), below.

**4. Connect it to the container.** This step can be done only from here, not from Proxmox's page:

```sh
pct set 100 -mp0 /mnt/pve/nas/palinsestra,mp=/mnt/recordings
pct reboot 100
```

The first part is the real folder, the one after `mp=` is the name it will have inside the container. `mp0` is the first mount point: if you have already used it, write `mp1`.

✅ **It worked if** in Proxmox's page, in the container's **Resources**, **Mount Point (mp0)** appears.

**5. Tell the server to use it:**

```sh
pct exec 100 -- /root/Palinsestra/install/server-linux.sh --recordings /mnt/recordings
```

It repeats the installation for a few minutes, without losing anything. ✅ **It worked if** you read **✓ The server can write there** and at the end **✓ Palinsestra Server is running**.

## 💽 Container: an extra disk

Proxmox creates a second virtual disk and shows it as a folder. The script takes care of the permissions.

1. In Proxmox's page: click the container, **Resources › Add › Mount Point**.
2. **Storage**: where to create it. **Disk size**: how many GB. **Path**: `/mnt/recordings`.
3. **Backup**: tick it **only** if you want the recordings to go into the backups. It makes them huge and slow; without the tick, that disk is **not** saved.
4. Press **Create**, then in Proxmox's Shell give the command of step 5 above.

The same, from the Shell: `pct set 100 -mp0 local-lvm:200,mp=/mnt/recordings,backup=0` creates a 200 GB disk.

---

## 🖥️ VM: the folder of a NAS

A VM is a computer in its own right: it connects to the NAS itself. The commands are given **inside the VM**: click the VM, then **Console**, and log in with your user.

**1. Install what is needed and create the empty folder:**

```sh
sudo apt update && sudo apt install -y nfs-common cifs-utils
sudo mkdir -p /mnt/recordings
```

**2. Add the connection to the list of the disks**, the file `/etc/fstab`. Open it with `sudo nano /etc/fstab` and add at the bottom **only one** of these lines, with the details of your NAS:

```text
# NFS: address of the NAS, colon, path of the folder
192.168.1.20:/volume1/palinsestra  /mnt/recordings  nfs   nofail,_netdev  0  0
# SMB (Windows share)
//192.168.1.20/palinsestra         /mnt/recordings  cifs  nofail,_netdev,credentials=/etc/nas-credentials,uid=8750,gid=8750  0  0
```

Save with **Ctrl + O** and **Enter**, leave with **Ctrl + X**. `nofail` is important: without it, with the NAS off the VM does not start.

Only for SMB, write user name and password of the NAS in a file that only the administrator reads (they are three commands):

```sh
printf 'username=YOUR-USER\npassword=YOUR-PASSWORD\n' | sudo tee /etc/nas-credentials >/dev/null
sudo chmod 600 /etc/nas-credentials
history -c
```

**3. Connect and check:**

```sh
sudo systemctl daemon-reload && sudo mount /mnt/recordings && df -h /mnt/recordings
```

✅ **It worked if** the last line shows the address of the NAS and the NAS's free space. If it shows the VM's disk, the connection is not there: read the line in `/etc/fstab` again.

**4. Tell the server to use it:** `sudo ~/Palinsestra/install/server-linux.sh --recordings /mnt/recordings`. If it complains about permissions: [below](#-the-permissions).

## 🖥️ VM: an extra disk

1. In Proxmox's page: click the VM, **Hardware › Add › Hard Disk**. Choose **Storage** and size. **Not** to have it in the backups untick **Backup** (it is among the advanced options).
2. Inside the VM type `lsblk`. The new disk is the one of the size you chose, **with nothing below it**: usually `sdb`.
3. Prepare it and connect it:

   ```sh
   sudo mkfs.ext4 -L recordings /dev/sdb
   sudo mkdir -p /mnt/recordings
   echo 'LABEL=recordings /mnt/recordings ext4 nofail 0 2' | sudo tee -a /etc/fstab
   sudo systemctl daemon-reload && sudo mount /mnt/recordings && df -h /mnt/recordings
   ```

4. `sudo ~/Palinsestra/install/server-linux.sh --recordings /mnt/recordings`

✅ **It worked if** `df` shows the size of the new disk and the script ends with **✓ Palinsestra Server is running**.

> [!CAUTION]
> `mkfs.ext4` **erases** the disk you point it to. Before pressing Enter check the name twice with `lsblk`.

## 🖥️ VM: a Proxmox folder, with virtiofs

*Virtiofs* lends a VM a Proxmox folder. It is handy if the folder is on a disk of the computer that runs Proxmox. For a NAS the [network share](#️-vm-the-folder-of-a-nas) is better: it is simpler.

> [!WARNING]
> A VM with virtiofs cannot be moved to another node while it is on, nor suspended, and has no snapshots with the memory ([official limits](https://pve.proxmox.com/pve-docs/pve-admin-guide.html#qm_virtiofs)).

1. In Proxmox's Shell: `apt install -y virtiofsd`, then create the folder and assign it to the server: `mkdir -p /srv/recordings && chown 8750:8750 /srv/recordings`
2. **Datacenter › Directory Mappings › Add**: in **Name** type `recordings`, in **Path** `/srv/recordings`, and choose the node.
3. Click the VM, **Hardware › Add › Virtiofs**, choose `recordings`. Then **turn the VM off and on again**: a restart from inside is not enough.
4. Inside the VM:

   ```sh
   sudo mkdir -p /mnt/recordings
   echo 'recordings /mnt/recordings virtiofs nofail 0 0' | sudo tee -a /etc/fstab
   sudo systemctl daemon-reload && sudo mount /mnt/recordings && df -h /mnt/recordings
   ```

5. `sudo ~/Palinsestra/install/server-linux.sh --recordings /mnt/recordings`

---

## 🔑 The permissions

This is where people almost always get stuck. For Linux every user is a **number**, and a folder remembers the number of who can write in it. The Palinsestra server is user **8750**.

In an **unprivileged** container (those of our command, and those Proxmox usually proposes) for safety the numbers are shifted by 100000: from outside the same user is **108750**.

| Where the server runs | Which number Proxmox and the NAS see |
|---|---|
| unprivileged container | **108750** |
| privileged container, VM, real computer | **8750** |

<sub>The numbers are for servers installed from 29 December 2026 on. To check, where the server runs: `id -u palinsestra`. If the number is another, use that one, adding 100000 if it is in an unprivileged container.</sub>

### If the folder is on a Proxmox disk

In Proxmox's Shell, for a container (for a VM with virtiofs write `8750:8750`):

```sh
chown 108750:108750 /path/of/the/folder
```

<details>
<summary><b>Does the folder already belong to someone else and you do not want to change it?</b></summary>

With Proxmox VE 9.1 or later you can tell the container to “translate” the numbers only for that folder. If for example it belongs to user 1000:

```sh
pct set 100 -mp0 "/path/of/the/folder,mp=/mnt/recordings,idmap=u:8750:1000:1;g:8750:1000:1"
pct reboot 100
```

The new files turn out to belong to user 1000. It works for Proxmox's disks, not for the folders of a NAS ([documentation](https://pve.proxmox.com/pve-docs/pct.1.html)).

</details>

### If the folder is on a NAS, with NFS

The NAS decides by itself, so the rule is put **there**: you ask it to treat whoever comes from Proxmox as a user of its own. The entry is called *squash*.

| NAS | Where | What to choose |
|---|---|---|
| **Synology** | Control Panel › Shared Folder › the folder › Edit › **NFS Permissions** | **Squash: Map all users to admin** |
| **QNAP** | Control Panel › Privilege › Shared Folders › permissions of the folder › **NFS host access** | **Squash: all users**, and in anonymous UID and GID a user that can write there |
| **Others** (UGREEN included) | the NFS settings of the shared folder | the entry “squash all” or “map all users”, if there is one |

In the same window authorise **only the address of Proxmox** (or of the VM), for reading and writing: with this setting whoever is authorised can change the files. The names of the menus change with the version and we have not checked them on every model:
[Synology](https://kb.synology.com/en-us/DSM/help/DSM/AdminCenter/file_share_privilege_nfs), [QNAP](https://www.qnap.com/en/how-to/faq/con_show.php?cid=1443).

### If the folder is on a NAS, with SMB

Here the one who connects decides. **For a container**, in Proxmox's Shell (`nas` is the name of the storage):

```sh
pvesm set nas --options uid=108750,gid=108750
umount /mnt/pve/nas
```

After a few seconds Proxmox connects it again by itself, with the right permission. **For a VM** it is already done: it is `uid=8750` in the line of `/etc/fstab`. Besides, the NAS user you connect with must be able to write in that folder.

### Checking

For a container, in Proxmox's Shell:

```sh
setpriv --reuid 108750 --regid 108750 --clear-groups touch /mnt/pve/nas/palinsestra/test && rm /mnt/pve/nas/palinsestra/test && echo works
```

✅ **It worked if** it writes **works**.

## If the NAS is off

- **While the server is running:** the recording in progress is interrupted, the rest goes on.
- **When Proxmox starts:** the container that uses a folder of the NAS does not start until the NAS answers. If the NAS is just slower to start, tell Proxmox to wait, for example two minutes, before starting containers and VMs:

  ```sh
  pvenode config set --startall-onboot-delay 120
  ```

  It applies to the whole node ([documentation](https://pve.proxmox.com/pve-docs/pve-admin-guide.html#first_guest_boot_delay)).

---

**Next:** [Backup and restore →](backup.md) · [Using the server →](using-the-server.md)
