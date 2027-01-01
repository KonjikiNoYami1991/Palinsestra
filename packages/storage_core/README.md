<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# storage_core

Data folder and opening of Palinsestra's SQLite databases.

- `DataDir.resolve()`: paths from `PALINSESTRA_DATA_DIR`, `PALINSESTRA_DB_DIR`, `PALINSESTRA_CACHE_DIR` (Docker volumes and bind mounts) or the system's defaults; `ensure()` creates the folders and explains permission problems.
- `openDatabase(path)`: creates the folder, WAL on a local disk and classic journal on network file systems or those shared with a VM (`PALINSESTRA_DB_JOURNAL`), waiting on locks.
- `backupDatabase(db, dest)`: consistent hot backup (`VACUUM INTO`).

Details and reasons: [`docs/DATA_AND_BACKUP.md`](../../docs/DATA_AND_BACKUP.md).
