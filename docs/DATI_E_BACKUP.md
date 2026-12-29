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

Altri file nella radice dei dati: `settings.json`, `parental.json`, `reminders.json`, `recordings.json` e `sync.json`
(app), `istanza.json` (app aperta adesso: porta e chiave locali, non serve copiarlo), `sync/` (server: preferiti e
promemoria in comune). `vpn.json` (app) tiene nomi e server delle VPN importate e che cosa ci passa: le configurazioni, con chiavi e password, sono nel
portachiavi (`palinsestra.vpn.<id>`) e nessuna delle due cose entra nel backup. Nel server `vpn.json` è uguale
e le configurazioni stanno in `vpn-keys.json` (permessi 600), accanto al file delle credenziali se c'è: anche queste fuori dal backup. Così le chiavi dei dispositivi associati al server, in `<dati>/device-keys.json`; accanto, `lists.json` (gruppi, ordine e numeri), `devices.json` e `devices-sync.json`. I loghi stanno in `<cache>/loghi`, al massimo 100 MB.

La cache si può escludere dal backup: si ricrea da sola. Unica conseguenza: dopo un ripristino senza cache, una
sorgente irraggiungibile non ha più la sua "ultima copia valida" finché non risponde di nuovo.

## Docker: bind mount consigliato
Il file pronto è [`server/docker-compose.yml`](../server/docker-compose.yml): i dati stanno in `./data`, le
credenziali in `./secrets`. Istruzioni in [`server/README.md`](../server/README.md).

Guida passo per passo, con Proxmox e senza: [`guide/backup.md`](guide/backup.md).

Con `./data:/data` tutto finisce accanto al file compose: per il backup basta quella cartella. Se il container gira con un utente non root,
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

## Credenziali sul server

Le credenziali **non** stanno in `library.db` né nei backup: il server le legge da un file JSON indicato da
`PALINSESTRA_SECRETS_FILE`. Se il file è scrivibile lo aggiorna da solo quando aggiungi una playlist (con
permessi `600`); se è in sola lettura, come un secret di Docker, si modifica a mano:

```json
{ "id-sorgente": { "username": "…", "password": "…" } }
```

```yaml
services:
  palinsestra:
    environment:
      PALINSESTRA_SECRETS_FILE: /run/secrets/palinsestra_credentials
    secrets: [palinsestra_credentials]
secrets:
  palinsestra_credentials:
    file: ./secrets/credentials.json   # fuori da ./data
```

Attenzione: con Docker Compose (senza Swarm) un secret `file:` è solo un file dell'host montato in
`/run/secrets`, **non cifrato**. Proteggilo con `chmod 600`, tienilo fuori dalla cartella che
copi nei backup "normali" (o cifra quel backup) e, se puoi, su un disco cifrato.

## Backup
- **App:** Impostazioni › Salva un backup (`app/lib/src/backup.dart`). Il ripristino si prepara in `<dati>/ripristino` e
  si applica all'avvio, prima di aprire gli archivi; i file sostituiti vanno in `<dati>/prima-del-ripristino`.
- **A caldo, coerente:** `store.backup(destinazione)` (`LibraryStore`, `EpgStore`) usa
  `VACUUM INTO` di SQLite e produce un solo file compatto, senza `-wal`/`-shm`, mentre il
  programma è in funzione ([documentazione](https://www.sqlite.org/lang_vacuum.html#vacuuminto)).
  Il server lo fa da solo ogni giorno per `library.db`, tenendo le ultime 7 copie (`server/README.md`).
- **A freddo:** a container fermo, copia la cartella `data/`. A container acceso non copiare
  solo i `.db`: senza i file `-wal`/`-shm` la copia può essere incompleta.
- `epg.db` si può sempre ricreare riscaricando la guida; `library.db` contiene invece le
  scelte dell'utente (sorgenti, regole, preferiti, ordini) ed è quello da salvare davvero.
