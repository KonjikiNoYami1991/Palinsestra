<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 🗄️ Installing the server

[← All the guides](../README.md) · [🇮🇹 Italiano](../installare-server.md)

The server gathers your playlists and gives them to all the devices in the house. It is **optional**: the app works perfectly well on its own. It is worth it if you have several screens, use Kodi or another player on the TV, or want to record.

You need a computer that is **always on**: a NAS, a mini PC, a virtual machine.

## Which way do I choose?

> [!TIP]
> **If in doubt:** do you have Proxmox? Use [the command for Proxmox](proxmox.md). Do you have a NAS or a computer with Docker? [Way A](#-way-a-docker). Do you have a computer or a virtual machine with Debian or Ubuntu? [Way B](#-way-b-without-docker).

```mermaid
flowchart TD
    Q0{"Do you have Proxmox?"}
    Q0 -->|Yes| P["🧱 One command creates<br>the container and does it all"]
    Q0 -->|"No, or I don't know"| Q1{"Is there, or can there be,<br>Docker on the computer?"}
    Q1 -->|Yes| D["🐳 Way A<br>Docker"]
    Q1 -->|No| Q2{"Is it Debian or Ubuntu?"}
    Q2 -->|Yes| L["🐧 Way B<br>without Docker"]
    Q2 -->|No| V["Create a virtual machine:<br>guide from scratch"]
```

| Way | For whom | Guide |
|---|---|---|
| 🧱 **Proxmox, with one command** | you have Proxmox VE | [The server on Proxmox](proxmox.md) |
| 🐳 **Docker** | you have a NAS or a computer with Docker, a program that runs other programs in separate boxes | [Way A](#-way-a-docker) |
| 🐧 **Without Docker** | you already have a Debian or Ubuntu system | [Way B](#-way-b-without-docker) |
| 🧰 **From scratch** | you want to create the container or the virtual machine yourself | [Container or VM of your own](server-from-scratch.md) |

> [!CAUTION]
> **Never open port 8750 on the router.** The server is made for the home network. Its filter on local addresses, behind Docker, may not be enough. To use it from outside you need a VPN: see [Away from home](using-the-server.md#-away-from-home).

For every way there is **one single command**, to paste in the terminal **of the computer that will be the server**: it downloads Palinsestra into `~/Palinsestra`, installs it and later updates it. Or you can [download it another way](../README.md#️-downloading-palinsestra) and run the scripts from its
folder.

---

## 🐳 Way A: Docker

> [!TIP]
> 🪄 **Would you rather choose from a page?** [Open the command page](https://konjikinoyami1991.github.io/Palinsestra/?lang=en#where=docker): choose the options and it writes the command or the complete `docker-compose.yml`, to copy and paste. If a value is wrong it tells you first.

You need Docker and Docker Compose v2 (`docker compose version` must answer). On a NAS they are usually installed from the maker's app centre, and the commands are given by connecting through **SSH**. If your user cannot use Docker, put `sudo` in front of the commands.

> [!NOTE]
> Tried on a 64-bit PC, building the image included. NAS with an ARM processor not yet.

### With one command

On Debian and Ubuntu:

```sh
{ command -v git >/dev/null || { $(command -v sudo) apt-get update && $(command -v sudo) apt-get install -y git; }; } &&
{ [ -d ~/Palinsestra ] || git clone https://github.com/KonjikiNoYami1991/Palinsestra.git ~/Palinsestra; } &&
~/Palinsestra/install/server-docker.sh --update
```

✅ **It worked if** it ends with **✓ Palinsestra Server is running**, the **address** to open and the **token** to sign in with. Go on to [Using the server](using-the-server.md).

**The same command updates the server.** If you already have the folder, from there `install/server-docker.sh` is enough. On a NAS without Git: [download the folder another way](../README.md#️-downloading-palinsestra).

| You want… | Command |
|---|---|
| the [WorldLiveTV](worldlivetv.md) channels too | `install/server-docker.sh --worldlivetv` |
| another port, because 8750 is taken | `install/server-docker.sh --port 8751` |
| one question at a time | `install/server-docker.sh --wizard` |

<details>
<summary><b>By hand, without the script</b></summary>

```sh
cd server
cp .env.example .env
id                                # look at the uid and gid numbers
```

Open `.env` with a text editor and write those two numbers in `PUID` and `PGID`. Then:

```sh
mkdir -p data secrets data-wltv   # create them yourself: if Docker does, the server cannot write there
docker compose up -d --build
cat data/server-token             # the token to sign in with
```

Open `http://SERVER-ADDRESS:8750`: from there you watch and, in **Administration**, run the server.

</details>

### Where the data is

In ordinary folders inside `~/Palinsestra/server` (`data` and `secrets`), **never in hidden Docker volumes**: to save everything just copy that folder with the server stopped. [How it is done, and how to restore](backup.md#-with-docker). If you used a volume before, the script copies its contents there and leaves the volume as it
was.

### Recording and backing up to another folder

Normally everything ends up in `server/data`. If the recordings have to be on a bigger disk: `install/server-docker.sh --recordings /mnt/recordings`. The script checks that it can write there and remembers the choice. The recordings already made stay in `server/data/recordings`: move them to the new folder yourself.

In the same way `--backups /mnt/backups` moves the safety copies and `--playlists /mnt/playlists` says where you keep the playlist files (the server only reads them). With `default` in place of the folder you go back to `server/data`.

To do it by hand create the file `server/docker-compose.override.yml`, which Docker reads by itself and the updates do not touch:

```yaml
services:
  palinsestra:
    volumes:
      - /path/of/the/disk/recordings:/data/recordings
      - /path/of/the/disk/backup:/data/backups
```

Replace the part **before** the colon. The folders must already exist and be writable by the user given in `PUID` and `PGID`. Then, from `server`: `docker compose up -d`.

---

## 🐧 Way B: without Docker

> [!TIP]
> 🪄 **Would you rather choose from a page?** [Open the command page](https://konjikinoyami1991.github.io/Palinsestra/?lang=en#where=linux): choose the options and it writes the command, to copy and paste. If a value is wrong it tells you first.

For Debian or Ubuntu, on a real computer, in a virtual machine or in an LXC container.

**On Proxmox** there is [a command that creates the container and does everything](proxmox.md). If you want to create the container or the virtual machine yourself, follow step by step [Container or VM of your own](server-from-scratch.md).

### With one command

```sh
{ command -v git >/dev/null || { $(command -v sudo) apt-get update && $(command -v sudo) apt-get install -y git; }; } &&
{ [ -d ~/Palinsestra ] || git clone https://github.com/KonjikiNoYami1991/Palinsestra.git ~/Palinsestra; } &&
$(command -v sudo) ~/Palinsestra/install/server-linux.sh --update
```

The script lists what it installs and goes on by itself, without asking (with ` --wizard` at the end it asks one question at a time instead). ✅ **It worked if** it ends with **✓ Palinsestra Server is running**, the **address** and the **token**. From now on the server starts by itself every time the computer is turned on. Go on to
[Using the server](using-the-server.md).

**The same command updates the server.** If you already have the folder, from there `sudo install/server-linux.sh` is enough. To have the messages in a certain language add `--lang en` or `--lang it`.

<details>
<summary><b>By hand, without the script</b></summary>

As `root`, in the `Palinsestra` folder:

```sh
apt update
apt install -y git curl unzip clang lld llvm
tools/bootstrap.sh
export PATH="/opt/dart-sdk/bin:$PATH"
cd server
dart pub get
dart build cli -o /tmp/palinsestra-build
mv /tmp/palinsestra-build/bundle /opt/palinsestra
# Optional, for the VPNs: Go is needed (https://go.dev/dl/), the version written in vpn/go.mod or newer.
(cd ../vpn && CGO_ENABLED=0 go build -trimpath -ldflags '-s -w' -o /opt/palinsestra/bin/palinsestra-vpn .)
useradd --system --home /var/lib/palinsestra palinsestra
install -m 644 palinsestra.service /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now palinsestra
cat /var/lib/palinsestra/server-token
```

</details>

### Changing port or folders

From the `Palinsestra` folder, with your values:

```sh
sudo install/server-linux.sh --port 8751
sudo install/server-linux.sh --recordings /mnt/recordings
sudo install/server-linux.sh --backups /mnt/backups
sudo install/server-linux.sh --playlists /mnt/playlists
```

`--backups` moves the safety copies, `--playlists` says where you keep the playlist files. With `default` in place of the folder you go back to the starting one.

The script checks that it can use the folder before changing anything, and the choice stays after the updates too. To connect a NAS or another disk: [Mount points](mount-points.md).

<details>
<summary><b>By hand, without the script</b></summary>

Use `systemctl edit palinsestra` and write only what changes. It wins over the choices made with the script:

```ini
[Service]
Environment=PALINSESTRA_PORT=8751
Environment=PALINSESTRA_RECORDINGS_DIR=/mnt/recordings
# To record outside /var/lib/palinsestra the permission to write there is needed:
ReadWritePaths=/mnt/recordings
```

Then `systemctl restart palinsestra`. The folder must be writable by the `palinsestra` user (`chown palinsestra: /mnt/recordings`).

</details>

### WorldLiveTV channels

`sudo install/server-linux.sh --worldlivetv` adds the component for the [WorldLiveTV channels](worldlivetv.md). Updates keep it.

> [!WARNING]
> On the NAS put recordings and backups, **not** the main data folder: its archive can get damaged on a network disk.

---

## 🔄 Updating

**From the page, without a terminal.** In **Administration › Updates** the server shows the installed version and, every 6 hours, asks GitHub whether there is a new one: when there is, it says so at the top of the **Overview** too.

- **Way B and Proxmox:** press **Update now**. The page shows the steps (1 of 5 … 5 of 5); meanwhile the server goes on working, and only at the end restarts for a few seconds. If a recording is in progress the button waits for it to finish. In the end the page reloads by itself with the new version.
- **Way A, Docker:** a container cannot rebuild itself, so the page shows you the command to copy and run on the computer that hosts it.

> [!NOTE]
> If you installed the server before this novelty (31 December 2026), update it once more with the command below: from the next time there is the button.

<details>
<summary>How the button does it, and how to remove it</summary>

The server runs without administrator permissions and does not get them: when you press the button it only leaves an empty file among its data. systemd (`palinsestra-update.path`) notices it, and starts as administrator always and only the installation script with `--update`, the one in the folder you installed from. Nothing else can be made to run
from the page. Those who can press the button are those who have the administration token.

To remove it: `sudo systemctl disable --now palinsestra-update.path`. The page goes on saying whether there is a new version and shows the command.

</details>

**With the command.** Paste the same command as the installation again. Or, from the `Palinsestra` folder:

| Way | Command |
|---|---|
| Proxmox | [the same command](proxmox.md#4-updating) that created it |
| A, Docker | `install/server-docker.sh --update` |
| B, without Docker | `sudo install/server-linux.sh --update` |

By hand: `git pull`, then `docker compose up -d --build` from the `server` folder. Playlists, token and settings stay. A recording in progress is interrupted for a moment and picks up in the same file.

**Without Git**, with the ZIP: before replacing the old folder save `server/data`, `server/data-wltv`, `server/secrets`, `server/.env` and `server/docker-compose.override.yml` if there is one, and put them back in the new one. With way B it is not needed: the data is elsewhere.

## 🗑️ Uninstalling

| | Command | The data stays in |
|---|---|---|
| **Proxmox** | [the same command with `--uninstall`](proxmox.md#6-deleting-the-container) | a file in Proxmox's `/root` |
| **Docker** | `docker compose --profile wltv down`, from `server` | `server/data` and `server/secrets` |
| **Without Docker** | `sudo install/server-linux.sh --uninstall` | `/var/lib/palinsestra` |

---

**Next:** [Using the server →](using-the-server.md) · [Backup and restore →](backup.md)
