<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 💾 Backup e ripristino del server

[← Tutte le guide](README.it.md) · [🇬🇧 English](en/backup.md) · [Usare il server](usare-server.md)

Un backup è una copia da cui ripartire se un disco si rompe o si fa un pasticcio. Vale solo se sta **su un altro disco** e se
sai **che cosa contiene**. Scegli la parte che ti riguarda:
[Proxmox](#️-su-proxmox) · [Docker](#-con-docker) · [Computer o VM senza Proxmox](#-senza-docker-e-senza-proxmox).

## Che cosa c'è da salvare

| | Dove sta | Se lo perdi |
|---|---|---|
| **Playlist, impostazioni, utenti, token, preferiti** | cartella dei dati: `/var/lib/palinsestra`, oppure `server/data` con Docker | rifai tutto a mano |
| **Utenti e password delle liste, VPN** | cartella `secrets`: dentro quella dei dati, oppure `server/secrets` con Docker | li reinserisci |
| **Registrazioni** | cartella `recordings` nei dati, oppure dove hai scelto tu | non tornano |
| Il programma | si riscarica | niente |

Il server fa già da solo una copia al giorno del suo **archivio** ([dettagli](usare-server.md#-backup)), ma sullo stesso disco e
senza le password delle liste né le registrazioni. Protegge da un errore, non da un disco rotto. Non dare quelle copie ad
altri se usi le [playlist derivate](playlist.md#creare-una-figlia-e-modificarla): contengono anche gli indirizzi dei loro
canali, e quelli di Xtream Codes hanno dentro utente e password.

> [!WARNING]
> Questi backup contengono password e token. Tienili dove solo tu puoi leggerli.

---

## 🖥️ Su Proxmox

### Accendere il backup automatico

1. Serve un posto **diverso dal disco di Proxmox**: un NAS va benissimo. Se non c'è ancora: **Datacenter › Storage › Add › NFS** (o
   **SMB/CIFS**), e in **Content** scegli **Backup**.
2. **Datacenter › Backup › Add**. In **Storage** scegli il NAS; in **Schedule** l'ora, per esempio `02:30`; nell'elenco spunta il
   container o la VM di Palinsestra. In **Retention** scegli quante copie tenere, per esempio **Keep Last** 7. Premi **Create**.
3. Provalo subito: seleziona la riga appena creata e premi **Run now**. ✅ **Ha funzionato se** in basso, tra le attività, leggi **OK**.

Non serve spegnere nulla: Proxmox fa un'istantanea e copia quella.

### 📦 Che cosa entra nel backup di Proxmox

**Leggi questa tabella.** Il backup dice **OK** anche quando i tuoi file più grandi non ci sono dentro.

| Dove sono le cose | Entra? |
|---|---|
| Disco principale del container (**Root Disk**): programma, playlist, impostazioni, token | ✅ sì |
| Registrazioni rimaste sul disco principale | ✅ sì, e lo ingrossano |
| Container: disco in più (**Mount Point** creato in uno storage) | ❌ **no**, finché non spunti **Backup** su quel mount point |
| Container: cartella di Proxmox, NAS o disco USB collegati (`--mount`, `pct set … -mp0 /…`) | ❌ **mai** |
| VM: tutti i suoi dischi | ✅ sì, tranne quelli a cui hai tolto **Backup** |
| VM: cartella di un NAS (NFS, SMB) o virtiofs | ❌ **mai**: non è un disco della VM |

<sub>Fonti: [Proxmox, backup dei container](https://pve.proxmox.com/pve-docs/pve-admin-guide.html#chapter_vzdump) («Device and bind mounts are never
backed up») e [bind mount](https://pve.proxmox.com/pve-docs/pve-admin-guide.html#_bind_mount_points).</sub>

**Quindi, per le registrazioni su un NAS** ci deve pensare il NAS: usa il suo programma di backup verso un altro disco o un altro NAS. Più dischi in RAID
non sono un backup: proteggono da un disco rotto, non da una cancellazione.

**Come controllare:** apri il risultato dell'ultimo backup (doppio clic sull'attività, in basso). Per un container trovi righe come *including mount
point rootfs* e *excluding bind mount point mp0*: la seconda è una cartella che **non** è stata salvata.

### Ripristinare

1. A sinistra clic sullo storage dei backup, poi **Backups**. Scegli la copia e premi **Restore**.
2. Con **un numero nuovo** nasce un secondo container accanto a quello di prima: è il modo più sicuro di provare. Con lo stesso numero, quello di
   adesso viene **sostituito**.
3. Se fai una prova, prima di accendere la copia spegni l'originale: avrebbero lo stesso indirizzo e lo stesso token.

✅ **Ha funzionato se** apri la pagina del server e ritrovi le tue playlist.

Le cartelle di Proxmox o del NAS non sono nella copia, ma il collegamento sì: se la cartella esiste ancora, si ritrova al suo posto. Se il ripristino la rifiuta, lancialo dalla Shell come
`root`: solo lui può collegare cartelle dell'host.

### Rimettere i dati in un container nuovo

Quando elimini il container con `--uninstall`, lo script salva i dati in un file come `/root/palinsestra-data-100-20261229-153000.tar.gz`. Per rimetterli,
[crea il container nuovo](proxmox.md), poi nella Shell di Proxmox (al posto di `101` il numero nuovo, al posto di `FILE` il nome del file):

```sh
pct push 101 /root/FILE /root/dati.tar.gz
pct exec 101 -- sh -c 'systemctl stop palinsestra && tar -xzpf /root/dati.tar.gz -C /var/lib && chown -R palinsestra: /var/lib/palinsestra && rm /root/dati.tar.gz && systemctl start palinsestra'
```

✅ **Ha funzionato se** la pagina si apre con **il token di prima** e ritrovi playlist, impostazioni e utenti.

---

## 🐳 Con Docker

**Nessun volume nascosto.** Docker spesso mette i dati in *volumi*, che tiene in una cartella tutta sua: chi copia i propri file non se ne accorge e li perde. Palinsestra
**non ne usa**. È tutto in cartelle normali dentro `~/Palinsestra/server`:

| Dentro `server/` | Che cosa contiene |
|---|---|
| `data/` | playlist, impostazioni, utenti, token, registrazioni |
| `secrets/` | utenti e password delle liste, VPN |
| `data-wltv/` | componente WorldLiveTV: si ricrea da solo |
| `.env` | le tue scelte: porta e utente |
| `docker-compose.override.yml` | solo se l'hai creato tu |

> [!NOTE]
> **Prima usavi un volume?** Il file di Palinsestra non ne ha mai avuti, ma se hai avviato il server a mano può esserci. `install/server-docker.sh --update` lo riconosce, ferma il server, copia i dati in
> `server/data`, confronta ogni file e riparte da lì. Il vecchio volume **non viene toccato**: alla fine lo script ti dice come toglierlo, quando sei sicuro.

### Fare il backup

Il server va fermato per qualche secondo, altrimenti si rischia di copiare l'archivio a metà di una scrittura. Dalla cartella `Palinsestra`:

```sh
(cd server && docker compose stop)
sudo tar -czpf ~/palinsestra-$(date +%F).tar.gz --exclude=server/data/recordings --exclude=server/data/cache server
(cd server && docker compose start)
```

✅ **Ha funzionato se** `ls -lh ~/palinsestra-*.tar.gz` mostra il file con la data di oggi. **Copialo su un altro disco.**

Questa copia lascia fuori le registrazioni, che sono enormi: togli `--exclude=server/data/recordings` se vuoi anche quelle. Se le hai messe in un'altra cartella con
`docker-compose.override.yml`, **non sono qui**: vanno salvate a parte.

### Ripristinare, anche su un altro computer

1. Installa Docker e scarica Palinsestra: [i primi passi](installare-server.md#-strada-a-docker).
2. Se lì il server è già partito, fermalo: `(cd ~/Palinsestra/server && docker compose down)`. Se in `server/data` c'è qualcosa che ti serve, spostalo.
3. Dalla cartella `Palinsestra`, col nome del tuo file:

   ```sh
   sudo tar -xzpf ~/palinsestra-2026-12-29.tar.gz server/data server/secrets server/.env
   install/server-docker.sh
   ```

✅ **Ha funzionato se** la pagina si apre con il token di prima e le playlist ci sono.

Se il server si lamenta dei permessi, le cartelle devono appartenere ai numeri scritti in `server/.env` (`PUID` e `PGID`):
`sudo chown -R 1000:1000 server/data server/secrets`.

---

## 🐧 Senza Docker e senza Proxmox

Per un mini PC, un vecchio computer o una VM altrove.

```sh
sudo systemctl stop palinsestra
sudo tar -czpf ~/palinsestra-$(date +%F).tar.gz -C /var/lib --exclude=palinsestra/recordings --exclude=palinsestra/cache palinsestra
sudo systemctl start palinsestra
```

✅ **Ha funzionato se** `ls -lh ~/palinsestra-*.tar.gz` mostra il file di oggi. **Copialo su un altro disco.**

Per ripristinare, [installa il server](server-da-zero.md#3-installa-il-server) e poi:

```sh
sudo systemctl stop palinsestra
sudo tar -xzpf ~/palinsestra-2026-12-29.tar.gz -C /var/lib
sudo chown -R palinsestra: /var/lib/palinsestra
sudo systemctl start palinsestra
```

✅ **Ha funzionato se** la pagina si apre con il token di prima e le playlist ci sono.

---

**Avanti:** [Usare il server →](usare-server.md) · [Problemi e soluzioni →](problemi.md)
