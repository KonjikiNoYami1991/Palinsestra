# storage_core

Cartella dei dati e apertura degli archivi SQLite di Palinsestra.

- `DataDir.resolve()`: percorsi da `PALINSESTRA_DATA_DIR`, `PALINSESTRA_DB_DIR`,
  `PALINSESTRA_CACHE_DIR` (volumi e bind mount Docker) o predefiniti del sistema;
  `ensure()` crea le cartelle e spiega i problemi di permessi.
- `openDatabase(path)`: crea la cartella, WAL su disco locale e journal classico
  su filesystem di rete o condivisi con una VM (`PALINSESTRA_DB_JOURNAL`), attesa
  sui blocchi.
- `backupDatabase(db, dest)`: backup a caldo coerente (`VACUUM INTO`).

Dettagli e motivazioni: [`docs/DATA_AND_BACKUP.md`](../../docs/DATA_AND_BACKUP.md).
