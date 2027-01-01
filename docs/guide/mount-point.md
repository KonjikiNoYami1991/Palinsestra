<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 🔗 Mount point: dare più spazio a un container o a una VM

[← Tutte le guide](README.it.md) · [🇬🇧 English](en/mount-points.md) · [Il server su Proxmox](proxmox.md)

Un container o una macchina virtuale vedono solo il proprio disco. Un **mount point** («punto di montaggio») è una
cartella che, aperta da dentro, porta **da un'altra parte**: un secondo disco, una cartella di Proxmox, un NAS. Per Palinsestra
serve quasi sempre a una cosa: mettere le **registrazioni** dove c'è spazio.

Per esempio: dentro il container apri `/mnt/recordings`, ma i file finiscono sul NAS.

> [!IMPORTANT]
> **Che cosa ci va e che cosa no.** Registrazioni e copie di backup: sì, ovunque. La cartella principale del server
> (`/var/lib/palinsestra`): **no, mai su un NAS**. Contiene un archivio che su un disco di rete può rovinarsi
> ([perché](https://www.sqlite.org/useovernet.html)).

## Quale scelgo?

| Hai… | E vuoi… | Usa | Nel backup di Proxmox? |
|---|---|---|---|
| un **container** | usare un disco USB, un NAS o una cartella di Proxmox | [la pagina dei comandi](#-container-la-strada-breve) ⭐ | ❌ **mai** |
| un **container** non creato dal nostro comando | registrare su un NAS o in una cartella di Proxmox | [cartella dell'host](#-container-una-cartella-di-proxmox-o-di-un-nas) | ❌ **mai** |
| un **container** | un secondo disco tutto suo | [volume](#-container-un-disco-in-più) | ❌ **no**, se non spunti **Backup** |
| una **VM** | registrare su un NAS | [condivisione di rete](#️-vm-la-cartella-di-un-nas) ⭐ | ❌ **mai** |
| una **VM** | un secondo disco tutto suo | [disco aggiunto](#️-vm-un-disco-in-più) | ✅ sì, se non lo togli |
| una **VM** | una cartella di Proxmox | [virtiofs](#️-vm-una-cartella-di-proxmox-con-virtiofs) | ❌ **mai** |

⭐ = la scelta giusta quasi sempre. Un container e una VM funzionano in modo diverso: segui solo la parte che ti riguarda.
Se hai usato [il comando per Proxmox](proxmox.md), hai un **container**.

> [!CAUTION]
> **«Mai» vuol dire che, se quel disco si rompe, non hai nessuna copia**, anche se Proxmox dice che il backup è riuscito.
> I dettagli e i rimedi: [Backup](backup.md#-che-cosa-entra-nel-backup-di-proxmox).

Nei comandi, `100` è il numero del tuo container o della tua VM: lo leggi a sinistra nella pagina di Proxmox. La **Shell** è
quella di Proxmox: clic sul nome del nodo, poi **Shell**.

---

## ⚡ Container: la strada breve

Vale per i container creati col [nostro comando](proxmox.md). Fa tutto lo script: collega, controlla i permessi e configura il server.
Funziona sia mentre crei il container sia dopo.

**1. Apri la [pagina dei comandi](https://konjikinoyami1991.github.io/Palinsestra/?lang=it#where=proxmox).** Se Palinsestra è già installato, scegli
**Cartelle e dischi**. Poi premi **Aggiungi una cartella** oppure **Aggiungi un disco fisico**.

**2. Compila la riga.** Ne puoi aggiungere quante vuoi:

| Casella | Che cosa scrivere |
|---|---|
| **Cartella di Proxmox** | dove stanno davvero i file. Per un NAS [aggiunto a Proxmox](#-container-una-cartella-di-proxmox-o-di-un-nas) (passo 1) col nome `nas`: `/mnt/pve/nas/palinsestra` |
| **UUID del disco** | il codice del disco: lo trovi [qui sotto](#trovare-luuid-di-un-disco-usb) |
| **Dove nel container** | il percorso con cui li vedrà il container: **lo scegli tu**, per esempio `/mnt/video` |
| **A che cosa serve** | registrazioni, copie di sicurezza, file di playlist, oppure solo da vedere |
| **Sola lettura** | da dentro il container nessuno potrà cambiare o cancellare quei file |

**3. Copia il comando e incollalo nella Shell di Proxmox.** Se il container c'è già si spegne e si riaccende, e il server viene aggiornato: ci
vuole qualche minuto. ✅ **Ha funzionato se** leggi **✓ Il server ci potrà scrivere** e alla fine **✓ Palinsestra Server è acceso**.

### Trovare l'UUID di un disco USB

L'**UUID** è un codice scritto dentro il disco. I nomi come `/dev/sdb` cambiano da un'accensione all'altra, l'UUID no: per questo si usa lui.
Attacca il disco al computer che fa girare Proxmox, aspetta qualche secondo e nella Shell di Proxmox scrivi:

```sh
bash <(curl -fsSL https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main/install/proxmox-lxc.sh) --lang it --list-disks
```

Mostra nome, grandezza e codice di ogni disco, e non cambia nulla. Copia la riga `UUID=…` del disco giusto.

- **Il disco non viene mai formattato**, e i file che contiene restano. Per registrazioni e copie di sicurezza il server crea una cartella
  sua, `palinsestra`, e scrive solo lì.
- Vanno bene **ext4, xfs, btrfs, NTFS, exFAT e FAT32**. Con FAT32 nessun file può superare 4 GB, circa un'ora di registrazione in alta
  definizione.
- **È vuoto o nuovo?** Preparalo in Proxmox: clic sul nodo, **Disks › Directory › Create: Directory**. ⚠️ **Cancella tutto** ciò che c'è sul
  disco che scegli. Proxmox lo mostra poi in `/mnt/pve/NOME`: usa una cartella lì dentro, per esempio `/mnt/pve/NOME/palinsestra`.

### Che cosa succede se stacchi il disco

- **Proxmox si accende lo stesso**, dopo aver aspettato il disco al massimo 30 secondi, e il container anche.
- Il server funziona, ma non registra: la cartella del disco è vuota e protetta, così niente finisce per sbaglio sul disco di Proxmox.
- **Quando lo riattacchi, riavvia Proxmox.** Oppure, dalla Shell, senza riavviare tutto: `mount -a`, poi `pct reboot 100`.
- Prima di staccarlo: `pct shutdown 100`, poi `umount /mnt/drives/NOME`. Così non perdi l'ultima registrazione.

<details>
<summary><b>Lo stesso, scrivendo il comando a mano</b></summary>

Dopo `--mount` vanno **da dove**, due punti, **dove**, e se serve `:ro` (sola lettura) e l'uso (`recordings`, `backups` o `playlists`). Si
ripete per ogni cartella:

```sh
bash <(curl -fsSL https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main/install/proxmox-lxc.sh) --lang it \
  --mount UUID=1234-ABCD:/mnt/usb:recordings \
  --mount /mnt/pve/nas/film:/mnt/film:ro
```

Per togliere un collegamento: `--unmount /mnt/film`. I file restano dove sono. Per cambiarlo, metti insieme `--unmount` e il nuovo `--mount`.
I dischi collegati così hanno una riga in `/etc/fstab`; prima di scriverla lo script salva una copia in `/etc/fstab.palinsestra-backup`.

</details>

---

## 📁 Container: una cartella di Proxmox o di un NAS

Qui ci sono gli stessi passi fatti a mano, utili per un container che non hai creato col nostro comando.

In inglese si chiama *bind mount*. Il container non si collega al NAS: ci si collega Proxmox, e poi gli presta la cartella.

**1. Fai vedere il NAS a Proxmox** (se usi un disco di Proxmox salta al passo 2). **Datacenter › Storage › Add › NFS**, oppure
**SMB/CIFS**. In **ID** un nome corto, per esempio `nas`; in **Content** scegli **Backup**. ✅ **Ha funzionato se** a sinistra, sotto il
nodo, compare `nas` senza punto interrogativo. La sua cartella adesso è `/mnt/pve/nas`.

**2. Crea una cartella solo per Palinsestra.** Nella Shell di Proxmox:

```sh
mkdir -p /mnt/pve/nas/palinsestra
```

Usa sempre una sottocartella, mai `/mnt/pve/nas` da sola: così, se il NAS è spento, la cartella non c'è e nessuno registra
per sbaglio sul disco di Proxmox.

**3. Dai il permesso di scriverci:** [I permessi](#-i-permessi), qui sotto.

**4. Collegala al container.** Questo passo si può fare solo da qui, non dalla pagina di Proxmox:

```sh
pct set 100 -mp0 /mnt/pve/nas/palinsestra,mp=/mnt/recordings
pct reboot 100
```

La prima parte è la cartella vera, quella dopo `mp=` è il nome che avrà dentro il container. `mp0` è il primo mount point: se lo
hai già usato, scrivi `mp1`.

✅ **Ha funzionato se** nella pagina di Proxmox, in **Resources** del container, compare **Mount Point (mp0)**.

**5. Di' al server di usarla:**

```sh
pct exec 100 -- /root/Palinsestra/install/server-linux.sh --lang it --recordings /mnt/recordings
```

Rifà l'installazione per qualche minuto, senza perdere nulla. ✅ **Ha funzionato se** leggi **✓ Il server ci può scrivere** e
alla fine **✓ Palinsestra Server è acceso**.

## 💽 Container: un disco in più

Proxmox crea un secondo disco virtuale e lo mostra come cartella. Ai permessi pensa lo script.

1. Nella pagina di Proxmox: clic sul container, **Resources › Add › Mount Point**.
2. **Storage**: dove crearlo. **Disk size**: quanti GB. **Path**: `/mnt/recordings`.
3. **Backup**: spuntalo **solo** se vuoi che le registrazioni entrino nei backup. Li rende enormi e lenti; senza spunta, quel
   disco **non** viene salvato.
4. Premi **Create**, poi nella Shell di Proxmox dai il comando del passo 5 qui sopra.

Lo stesso, da Shell: `pct set 100 -mp0 local-lvm:200,mp=/mnt/recordings,backup=0` crea un disco di 200 GB.

---

## 🖥️ VM: la cartella di un NAS

Una VM è un computer vero e proprio: al NAS ci si collega lei. I comandi si danno **dentro la VM**: clic sulla VM, poi **Console**, ed
entra col tuo utente.

**1. Installa il necessario e crea la cartella vuota:**

```sh
sudo apt update && sudo apt install -y nfs-common cifs-utils
sudo mkdir -p /mnt/recordings
```

**2. Aggiungi il collegamento all'elenco dei dischi**, il file `/etc/fstab`. Aprilo con `sudo nano /etc/fstab` e aggiungi in
fondo **una sola** di queste righe, con i dati del tuo NAS:

```text
# NFS: indirizzo del NAS, due punti, percorso della cartella
192.168.1.20:/volume1/palinsestra  /mnt/recordings  nfs   nofail,_netdev  0  0
# SMB (condivisione Windows)
//192.168.1.20/palinsestra         /mnt/recordings  cifs  nofail,_netdev,credentials=/etc/nas-credentials,uid=8750,gid=8750  0  0
```

Salva con **Ctrl + O** e **Invio**, esci con **Ctrl + X**. `nofail` è importante: senza, a NAS spento la VM non si accende.

Solo per SMB, scrivi utente e password del NAS in un file che legge solo l'amministratore (sono tre comandi):

```sh
printf 'username=IL-TUO-UTENTE\npassword=LA-TUA-PASSWORD\n' | sudo tee /etc/nas-credentials >/dev/null
sudo chmod 600 /etc/nas-credentials
history -c
```

**3. Collega e controlla:**

```sh
sudo systemctl daemon-reload && sudo mount /mnt/recordings && df -h /mnt/recordings
```

✅ **Ha funzionato se** l'ultima riga mostra l'indirizzo del NAS e lo spazio libero del NAS. Se mostra il disco della VM, il
collegamento non c'è: rileggi la riga di `/etc/fstab`.

**4. Di' al server di usarla:** `sudo ~/Palinsestra/install/server-linux.sh --lang it --recordings /mnt/recordings`. Se si lamenta dei
permessi: [qui sotto](#-i-permessi).

## 🖥️ VM: un disco in più

1. Nella pagina di Proxmox: clic sulla VM, **Hardware › Add › Hard Disk**. Scegli **Storage** e grandezza. Per **non** averlo nei backup
   togli la spunta a **Backup** (è tra le opzioni avanzate).
2. Dentro la VM scrivi `lsblk`. Il disco nuovo è quello della grandezza che hai scelto, **senza niente sotto**: di solito `sdb`.
3. Preparalo e collegalo:

   ```sh
   sudo mkfs.ext4 -L recordings /dev/sdb
   sudo mkdir -p /mnt/recordings
   echo 'LABEL=recordings /mnt/recordings ext4 nofail 0 2' | sudo tee -a /etc/fstab
   sudo systemctl daemon-reload && sudo mount /mnt/recordings && df -h /mnt/recordings
   ```

4. `sudo ~/Palinsestra/install/server-linux.sh --lang it --recordings /mnt/recordings`

> [!CAUTION]
> `mkfs.ext4` **cancella** il disco che gli indichi. Prima di premere Invio controlla due volte il nome con `lsblk`.

✅ **Ha funzionato se** `df` mostra la grandezza del disco nuovo e lo script finisce con **✓ Palinsestra Server è acceso**.

## 🖥️ VM: una cartella di Proxmox, con virtiofs

*Virtiofs* presta a una VM una cartella di Proxmox. È comodo se la cartella è su un disco del computer che fa girare Proxmox. Per un NAS conviene la
[condivisione di rete](#️-vm-la-cartella-di-un-nas): è più semplice.

> [!WARNING]
> Una VM con virtiofs non si può spostare da accesa su un altro nodo, né sospendere, e non ha istantanee con la memoria
> ([limiti ufficiali](https://pve.proxmox.com/pve-docs/pve-admin-guide.html#qm_virtiofs)).

1. Nella Shell di Proxmox: `apt install -y virtiofsd`, poi crea la cartella e assegnala al server:
   `mkdir -p /srv/recordings && chown 8750:8750 /srv/recordings`
2. **Datacenter › Directory Mappings › Add**: in **Name** scrivi `recordings`, in **Path** `/srv/recordings`, e scegli il nodo.
3. Clic sulla VM, **Hardware › Add › Virtiofs**, scegli `recordings`. Poi **spegni e riaccendi** la VM: un riavvio da dentro non
   basta.
4. Dentro la VM:

   ```sh
   sudo mkdir -p /mnt/recordings
   echo 'recordings /mnt/recordings virtiofs nofail 0 0' | sudo tee -a /etc/fstab
   sudo systemctl daemon-reload && sudo mount /mnt/recordings && df -h /mnt/recordings
   ```

5. `sudo ~/Palinsestra/install/server-linux.sh --lang it --recordings /mnt/recordings`

---

## 🔑 I permessi

È il punto in cui ci si blocca quasi sempre. Per Linux ogni utente è un **numero**, e una cartella ricorda il numero di chi ci può
scrivere. Il server Palinsestra è l'utente **8750**.

In un container **senza privilegi** (quelli del nostro comando, e quelli che Proxmox propone di solito) per sicurezza i numeri sono
spostati di 100000: da fuori lo stesso utente è il **108750**.

| Dove gira il server | Che numero vedono Proxmox e il NAS |
|---|---|
| container senza privilegi | **108750** |
| container con privilegi, VM, computer vero | **8750** |

<sub>I numeri valgono per i server installati dal 29 dicembre 2026. Per controllare, dove gira il server: `id -u palinsestra`.
Se il numero è un altro, usa quello, sommando 100000 se è in un container senza privilegi.</sub>

### Se la cartella è su un disco di Proxmox

Nella Shell di Proxmox, per un container (per una VM con virtiofs scrivi `8750:8750`):

```sh
chown 108750:108750 /percorso/della/cartella
```

<details>
<summary><b>La cartella è già di qualcun altro e non vuoi cambiarla?</b></summary>

Con Proxmox VE 9.1 o successivo si può dire al container di «tradurre» i numeri solo per quella cartella. Se per esempio appartiene
all'utente 1000:

```sh
pct set 100 -mp0 "/percorso/della/cartella,mp=/mnt/recordings,idmap=u:8750:1000:1;g:8750:1000:1"
pct reboot 100
```

I file nuovi risultano dell'utente 1000. Vale per i dischi di Proxmox, non per le cartelle di un NAS
([documentazione](https://pve.proxmox.com/pve-docs/pct.1.html)).

</details>

### Se la cartella è su un NAS, con NFS

Il NAS decide da solo, quindi la regola si mette **lì**: gli si chiede di trattare chiunque arrivi da Proxmox come un suo utente. La
voce si chiama *squash*.

| NAS | Dove | Che cosa scegliere |
|---|---|---|
| **Synology** | Pannello di controllo › Cartella condivisa › la cartella › Modifica › **Autorizzazioni NFS** | **Squash: Mappa tutti gli utenti su admin** |
| **QNAP** | Pannello di controllo › Privilegi › Cartelle condivise › permessi della cartella › **Accesso host NFS** | **Squash: tutti gli utenti**, e in UID e GID anonimi un utente che può scrivere lì |
| **Altri** (UGREEN compreso) | le impostazioni NFS della cartella condivisa | la voce «squash all» o «mappa tutti gli utenti», se c'è |

Nella stessa finestra autorizza **solo l'indirizzo di Proxmox** (o della VM), in lettura e scrittura: con questa impostazione chiunque sia
autorizzato può modificare i file. I nomi dei menù cambiano con la versione e non li abbiamo verificati su ogni modello:
[Synology](https://kb.synology.com/en-us/DSM/help/DSM/AdminCenter/file_share_privilege_nfs),
[QNAP](https://www.qnap.com/en/how-to/faq/con_show.php?cid=1443).

### Se la cartella è su un NAS, con SMB

Qui decide chi si collega. **Per un container**, nella Shell di Proxmox (`nas` è il nome dello storage):

```sh
pvesm set nas --options uid=108750,gid=108750
umount /mnt/pve/nas
```

Dopo qualche secondo Proxmox lo ricollega da solo, con il permesso giusto. **Per una VM** è già fatto: è `uid=8750` nella riga di
`/etc/fstab`. In più, l'utente del NAS con cui ti colleghi deve poter scrivere in quella cartella.

### Controllare

✅ Per un container, nella Shell di Proxmox. Se scrive **funziona**, è a posto:

```sh
setpriv --reuid 108750 --regid 108750 --clear-groups touch /mnt/pve/nas/palinsestra/prova && rm /mnt/pve/nas/palinsestra/prova && echo funziona
```

## Se il NAS è spento

- **Mentre il server gira:** la registrazione in corso si interrompe, il resto continua.
- **Quando si accende Proxmox:** il container che usa una cartella del NAS non parte finché il NAS non risponde. Se il NAS è solo più lento ad
  accendersi, di' a Proxmox di aspettare, per esempio due minuti, prima di accendere container e VM:

  ```sh
  pvenode config set --startall-onboot-delay 120
  ```

  Vale per tutto il nodo ([documentazione](https://pve.proxmox.com/pve-docs/pve-admin-guide.html#first_guest_boot_delay)).

---

**Avanti:** [Backup e ripristino →](backup.md) · [Usare il server →](usare-server.md)
