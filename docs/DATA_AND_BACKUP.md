# Data, volumes and backups

Where Palinsestra saves its data and how to back it up, in particular with Docker.
The goal is to be able to **copy just the project folder**, with no data hidden
in the volumes managed by Docker (`/var/lib/docker/volumes/...`).

## Folders and environment variables
Managed by `packages/storage_core` (`DataDir`). Order of precedence: explicit value
of the program → environment variable → default of the operating system.

| Variable | Contents | Default |
|---|---|---|
| `PALINSESTRA_DATA_DIR` | root of the data | Linux `~/.local/share/palinsestra` (or `$XDG_DATA_HOME`), macOS `~/Library/Application Support/Palinsestra`, Windows `%APPDATA%\Palinsestra`; in the Docker image `/data` |
| `PALINSESTRA_DB_DIR` | SQLite databases (`library.db`, `epg.db`) | `<data>/db` |
| `PALINSESTRA_CACHE_DIR` | data that can be recreated (logos, last valid copy of the playlists in `playlists/`) | `<data>/cache` |
| `PALINSESTRA_DB_JOURNAL` | `auto`, `wal` or `delete` | `auto` |

Other files in the root of the data: `settings.json`, `parental.json`, `reminders.json`, `recordings.json` and `sync.json`
(app; `parental.json` on the server too: the PIN only as a salted fingerprint, delete it to recover from a forgotten PIN), `istanza.json` and `istanza.lock` (app open right now: local port and key, no need to copy them), `sync/` (server: shared favourites and
reminders). `vpn.json` (app) holds names and servers of the imported VPNs and what goes through them: the configurations, with keys and passwords, are in the
keychain (`palinsestra.vpn.<id>`) and neither of the two goes into the backup. On the server `vpn.json` is the same
and the configurations are in `vpn-keys.json` (permissions 600), next to the credentials file if there is one: these too stay out of the backup. So do the keys of the devices linked to the server, in `<data>/device-keys.json`; next to it, `lists.json` (groups, order and numbers), `devices.json` and `devices-sync.json`. Logos are in `<cache>/loghi`, 100 MB at most.

A file ending in `.rotto` is a damaged one, set aside when the app or the server started again without it: delete it once nothing is missing.

The cache can be left out of the backup: it recreates itself. The only consequence: after a restore without the cache, an
unreachable source no longer has its "last valid copy" until it answers again.

## Docker: bind mount recommended
The ready-made file is [`server/docker-compose.yml`](../server/docker-compose.yml): the data are in `./data`, the
credentials in `./secrets`. Instructions in [`server/README.md`](../server/README.md).

Step-by-step guide, with and without Proxmox: [`guide/en/backup.md`](guide/en/backup.md).

With `./data:/data` everything ends up next to the compose file: that folder is all the backup needs. If the container runs as a non-root user,
the host folder must belong to that user (`chown`); otherwise
`DataDir.ensure()` gives an error that explains it.

## Databases on a NAS or on network shares: beware
SQLite in **WAL** mode (the fastest) uses shared memory: it works only if all
the processes are on the same kernel. It does not work on network filesystems (NFS, SMB/CIFS)
nor on folders shared between host and VM (Docker Desktop on macOS/Windows, 9p, virtiofs).
Sources: [Write-Ahead Logging](https://www.sqlite.org/wal.html),
[SQLite over a network](https://www.sqlite.org/useovernet.html).

This is why `openDatabase` (in `storage_core`), with `auto`:
- on a local disk (ext4, xfs, btrfs, zfs, overlay…) uses **WAL**;
- on NFS, SMB/CIFS, 9p, virtiofs, FUSE (e.g. sshfs, grpcfuse) uses the classic
  **DELETE** journal: slower but correct, as long as **a single process** uses the database.
  The filesystem type is read from `/proc/self/mounts` (Linux, hence in Docker too);
- if SQLite refuses WAL, the previous mode stays.

Advice: **database on a local disk of the host** (bind mount of a local folder),
recordings and backup copies on the NAS.

## Credentials on the server

Credentials are **not** in `library.db` nor in the backups: the server reads them from a JSON file given by
`PALINSESTRA_SECRETS_FILE`. If the file is writable it updates it by itself when you add a playlist (with
permissions `600`); if it is read-only, like a Docker secret, it is edited by hand:

```json
{ "source-id": { "username": "…", "password": "…" } }
```

```yaml
services:
  palinsestra:
    environment:
      PALINSESTRA_SECRETS_FILE: /run/secrets/palinsestra_credentials
    secrets: [palinsestra_credentials]
secrets:
  palinsestra_credentials:
    file: ./secrets/credentials.json   # outside ./data
```

Beware: with Docker Compose (without Swarm) a `file:` secret is just a file of the host mounted in
`/run/secrets`, **not encrypted**. Protect it with `chmod 600`, keep it out of the folder you
copy into "normal" backups (or encrypt that backup) and, if you can, on an encrypted disk.

## Backup
- **App:** Settings › Save a backup (`app/lib/src/backup.dart`). The restore is prepared in `<data>/ripristino` and
  applied at start, before opening the databases; the replaced files go to `<data>/before-restore`. All or nothing: everything is
  copied beside its place first, then swapped by renaming; an error puts back what was there, and the file `half-done` in `before-restore`
  says that a swap was cut short and must be finished. The person is told how it went in a dialog. `lists.json` is the `lists` part of
  `remote.json` (TV-number order), never its linked devices; `epg.db` is emptied, because the guides to follow are in `library.db`.
- **Hot, consistent:** `store.backup(destination)` (`LibraryStore`, `EpgStore`) uses
  SQLite's `VACUUM INTO` and produces a single compact file, without `-wal`/`-shm`, while the
  program is running ([documentation](https://www.sqlite.org/lang_vacuum.html#vacuuminto)).
  The server does it by itself every day for `library.db`, keeping the last 7 copies (`server/README.md`).
- **Cold:** with the container stopped, copy the `data/` folder. With the container running do not copy
  only the `.db` files: without the `-wal`/`-shm` files the copy may be incomplete.
- **Safe copy next to the original:** once a day, 30 seconds after the opening, app and server write `library.db.safe`; before
  a schema upgrade they keep `library.db.v<old number>`, which an older version of the program can still open.
- **Damaged databases** (`storage_core/lib/src/repair.dart`): at the opening a damaged `library.db` is set aside and replaced by the
  most recent sound copy (`library.db.safe`, then the daily backups), a damaged `epg.db` is emptied and downloaded again. The person is
  told: a dialog in the app, a line in the server's log. A damaged `recordings.json` is set aside as `.rotto`.
- The guides added by the user live in `epg.db`, but their list is mirrored in `library.db` (setting `guides`), so it is in every backup.
- `epg.db` can always be recreated by downloading the guide again; `library.db` instead contains the
  user's choices (sources, rules, favourites, orders) and is the one that really must be saved.
