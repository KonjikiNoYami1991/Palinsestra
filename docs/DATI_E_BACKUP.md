# Dati, volumi e backup

Dove Palinsestra salva i suoi dati e come fare il backup, in particolare con Docker.
L'obiettivo è poter **copiare solo la cartella del progetto**, senza dati nascosti
nei volumi gestiti da Docker (`/var/lib/docker/volumes/...`).

## Cartelle e variabili d'ambiente
Gestite da `packages/storage_core` (`DataDir`). Ordine di precedenza: valore esplicito
del programma → variabile d'ambiente → predefinito del sistema operativo.

| Variabile | Contenuto | Predefinito |
|---|---|---|
| `PALINSESTRA_DATA_DIR` | radice dei dati | Linux `~/.local/share/palinsestra` (o `$XDG_DATA_HOME`), macOS `~/Library/Application Support/Palinsestra`, Windows `%APPDATA%\Palinsestra`; nell'immagine Docker `/data` |
| `PALINSESTRA_DB_DIR` | archivi SQLite (`library.db`, `epg.db`) | `<dati>/db` |
| `PALINSESTRA_CACHE_DIR` | dati ricreabili (loghi, ultima copia valida delle playlist in `playlists/`) | `<dati>/cache` |
| `PALINSESTRA_DB_JOURNAL` | `auto`, `wal` o `delete` | `auto` |

La cache si può escludere dal backup: si ricrea da sola. Unica conseguenza: dopo un ripristino senza cache, una
sorgente irraggiungibile non ha più la sua "ultima copia valida" finché non risponde di nuovo.

## Docker: bind mount consigliato
Esempio indicativo: il server e la sua immagine non esistono ancora.

```yaml
# docker-compose.yml, nella cartella del progetto (es. /srv/palinsestra)
services:
  palinsestra:
    image: palinsestra-server   # da fare
    environment:
      PALINSESTRA_DATA_DIR: /data
    volumes:
      - ./data:/data                 # DB, impostazioni: da salvare
      - ./cache:/data/cache          # facoltativo: fuori dal backup
      - /mnt/nas/registrazioni:/recordings   # registrazioni sul NAS
    restart: unless-stopped
```

Con `./data:/data` tutto finisce in `/srv/palinsestra/data` sull'host: per il backup
basta la cartella `/srv/palinsestra`. Se il container gira con un utente non root,
la cartella dell'host deve appartenere a quell'utente (`chown`); in caso contrario
`DataDir.ensure()` dà un errore che lo spiega.

## Database su NAS o condivisioni di rete: attenzione
SQLite in modalità **WAL** (la più veloce) usa memoria condivisa: funziona solo se tutti
i processi stanno sullo stesso kernel. Non funziona su filesystem di rete (NFS, SMB/CIFS)
né sulle cartelle condivise tra host e VM (Docker Desktop su macOS/Windows, 9p, virtiofs).
Fonti: [Write-Ahead Logging](https://www.sqlite.org/wal.html),
[SQLite over a network](https://www.sqlite.org/useovernet.html).

Per questo `openDatabase` (in `storage_core`), con `auto`:
- su un disco locale (ext4, xfs, btrfs, zfs, overlay…) usa **WAL**;
- su NFS, SMB/CIFS, 9p, virtiofs, FUSE (es. sshfs, grpcfuse) usa il journal classico
  **DELETE**: più lento ma corretto, purché **un solo processo** usi l'archivio.
  Il tipo di filesystem si legge da `/proc/self/mounts` (Linux, quindi anche in Docker);
- se SQLite rifiuta WAL, resta la modalità precedente.

Consiglio: **database su un disco locale dell'host** (bind mount di una cartella locale),
registrazioni e copie di backup sul NAS.

## Backup
- **A caldo, coerente:** `store.backup(destinazione)` (`LibraryStore`, `EpgStore`) usa
  `VACUUM INTO` di SQLite e produce un solo file compatto, senza `-wal`/`-shm`, mentre il
  programma è in funzione ([documentazione](https://www.sqlite.org/lang_vacuum.html#vacuuminto)).
  Da esporre nel server come comando/pianificazione (vedi `TODO.md`, server).
- **A freddo:** a container fermo, copia la cartella `data/`. A container acceso non copiare
  solo i `.db`: senza i file `-wal`/`-shm` la copia può essere incompleta.
- `epg.db` si può sempre ricreare riscaricando la guida; `library.db` contiene invece le
  scelte dell'utente (sorgenti, regole, preferiti, ordini) ed è quello da salvare davvero.
