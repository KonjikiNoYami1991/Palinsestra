<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 🧱 Il server su Proxmox, con un comando

[← Tutte le guide](README.it.md) · [🇬🇧 English](en/proxmox.md) · [Installare il server](installare-server.md)

**Proxmox VE** è un sistema che trasforma un computer in tanti computer separati. Si comanda da una pagina web. Se non ce
l'hai e non sai che cosa sia, questa pagina non ti serve: torna a [Installare il server](installare-server.md).

## Quale strada scelgo?

> [!TIP]
> **Se non sai che cosa scegliere, usa il comando qui sotto.** Crea lui un container, ci mette dentro il server e lo accende.

| Strada | Quando | Dove |
|---|---|---|
| **Il comando di questa pagina** | quasi sempre | continua a leggere |
| **Container o macchina virtuale fatti da te** | vuoi decidere ogni dettaglio, o ne hai già uno | [Container o VM fatti da te](server-da-zero.md) |
| **Docker** | hai già una macchina con Docker | [Installare il server](installare-server.md#-strada-a-docker) |

Due parole che incontrerai spesso:

- un **container** (in Proxmox **CT**, o **LXC**) è un piccolo sistema Linux separato dagli altri, che usa il motore di
  Proxmox: è leggero e si accende in pochi secondi. È quello che crea il comando;
- una **macchina virtuale** (**VM**) è un computer finto completo, con il suo sistema operativo: più pesante, più isolato.

## Automatica o guidata?

| | Come funziona | Come si lancia |
|---|---|---|
| **Automatica** | va avanti da sola, senza domande, con i valori consigliati o con le [opzioni](#5-tutte-le-opzioni) che aggiungi | il comando qui sotto, così com'è |
| **Guidata** | fa una domanda alla volta, dentro la Shell, con la risposta consigliata già scritta; alla fine mostra il riepilogo, e finché non confermi non cambia nulla | lo stesso comando, con ` --wizard` in fondo |

Nella guidata ci si sposta con le frecce, con **Tab** si passa ai pulsanti in basso e con **Invio** si conferma. **Indietro** torna alla domanda prima.

## 1. Lancia il comando

> [!TIP]
> 🪄 **Preferisci scegliere da una pagina?** [Apri la pagina dei comandi](https://konjikinoyami1991.github.io/Palinsestra/?lang=it#where=proxmox): scegli le opzioni e lei scrive il comando, da copiare e incollare.
> Se un valore è sbagliato te lo dice prima.

1. Dal computer apri la pagina di Proxmox nel browser: di solito è `https://INDIRIZZO-DI-PROXMOX:8006`.
2. Entra come utente **root**.
3. A sinistra fai clic sul **nome del nodo**: è la voce col simbolo di un computer, sotto **Datacenter**.
4. Nella colonna accanto scegli **Shell**. Si apre un riquadro nero: è il [terminale](parole.md#aprire-il-terminale) di
   Proxmox.
5. Copia questo comando, incollalo lì (clic destro › Incolla, oppure **Ctrl + Maiusc + V**) e premi **Invio**:

```sh
bash <(curl -fsSL https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main/install/proxmox-lxc.sh) --lang it
```

Non fa domande (se le vuoi, aggiungi `--wizard`). Prima scrive che cosa sta per fare, poi va avanti da solo per qualche minuto, mentre scorre molto testo:
è normale. Non chiudere la pagina finché non ha finito.

✅ **Ha funzionato se** le ultime righe cominciano con **✓ Il container … è pronto** e, poco sopra, trovi l'**indirizzo** e il
**token** (la password del server).

❌ **Se si ferma con ✗**, la riga dice perché. Il container lasciato a metà viene tolto da solo: sistema e rilancia lo stesso
comando. I casi più comuni sono [in fondo](#se-qualcosa-non-va).

**Vuoi solo vedere che cosa farebbe?** Aggiungi `--dry-run` alla fine: non cambia nulla.

## 2. Tre cose da fare subito

1. **Copia il token** e conservalo come una password.
2. **Apri l'indirizzo** scritto alla fine, per esempio `http://192.168.1.10:8750`, ed entra col token.
3. **Fissa l'indirizzo.** Di suo il router potrebbe cambiarlo. L'ultima parte del testo dice quale indirizzo riservare e a
   quale scheda di rete (una sigla come `BC:24:11:…`):
   [come si fa](parole.md#dare-a-un-dispositivo-un-indirizzo-che-non-cambia).

Poi continua con [Usare il server](usare-server.md): aggiungi le playlist e [colleghi TV, telefoni e
computer](collegare-tutto.md).

## 3. Usare un disco USB, un NAS o un'altra cartella

Senza altre indicazioni le registrazioni stanno nel disco del container, che è di 32 GB: bastano per poche ore di canali in alta definizione.

Nella [pagina dei comandi](https://konjikinoyami1991.github.io/Palinsestra/?lang=it#where=proxmox) premi **Aggiungi una cartella** o **Aggiungi un
disco fisico**: per ognuno scegli **che cosa** collegare, **dove** farlo comparire dentro il container e **a che cosa serve**. Se il container
c'è già, scegli prima **Cartelle e dischi**. Passo per passo, UUID del disco compreso:
[Mount point, la strada breve](mount-point.md#-container-la-strada-breve).

Per un **NAS** servono prima due cose:

1. In Proxmox apri **Datacenter › Storage › Add** e scegli **NFS** (oppure **SMB/CIFS**). In **ID** scrivi un nome corto, per esempio
   `nas`. In **Server** l'indirizzo del NAS. In **Export** (o **Share**) scegli la cartella dall'elenco. In **Content** scegli **Backup**:
   così lo stesso NAS è pronto anche per i backup. Premi **Add**.
2. Dai al server il [permesso di scriverci](mount-point.md#-i-permessi): è il passo che quasi tutti saltano.

La cartella da scrivere nella pagina è `/mnt/pve/nas/palinsestra`: `/mnt/pve/nas` è il posto in cui Proxmox mostra lo storage chiamato `nas`.
Lo script controlla di poterci scrivere **prima** di creare qualcosa.

> [!WARNING]
> **Ciò che sta su un NAS, su un disco USB o in una cartella di Proxmox non entra nel backup di Proxmox.**
> [Che cosa entra e che cosa no](backup.md#-che-cosa-entra-nel-backup-di-proxmox).

## 4. Aggiornare

Rilancia **lo stesso comando** dell'inizio. Si accorge che il container c'è già e aggiorna il server che contiene: playlist, impostazioni e
registrazioni restano.

Il sistema Debian del container si aggiorna a parte, ogni tanto. Nella Shell di Proxmox, mettendo il numero del tuo
container al posto di `100`:

```sh
pct exec 100 -- sh -c 'apt-get update && apt-get -y upgrade'
```

## 5. Tutte le opzioni

Si aggiungono in fondo al comando, una dopo l'altra. La [pagina dei comandi](https://konjikinoyami1991.github.io/Palinsestra/?lang=it#where=proxmox) lo fa al posto tuo.

| Opzione | Che cosa cambia | Se non la metti |
|---|---|---|
| `--wizard` | installazione guidata: una domanda alla volta | va avanti da solo |
| `--id 120` | numero del container | il primo libero |
| `--hostname tv` | nome | `palinsestra` |
| `--cores 4` · `--memory 4096` | processori · memoria in MB | 2 · 2048 |
| `--disk 64` | disco, in GB | 32, oppure 12 se le registrazioni vanno altrove |
| `--swap 1024` | memoria di scorta sul disco, in MB | 512 |
| `--storage NOME` | su quale storage metterlo | `local-lvm` o `local-zfs`, altrimenti quello con più spazio |
| `--template-storage NOME` | dove tenere il modello di Debian scaricato | `local` |
| `--mount DA:DOVE[:ro][:USO]` | collega una cartella di Proxmox, un NAS o un disco (`UUID=…`): [come si scrive](mount-point.md#-container-la-strada-breve). Si ripete, e vale anche per un container che c'è già | nessuna |
| `--unmount DOVE` | toglie un collegamento da un container che c'è già; i file restano | |
| `--list-disks` | elenca i dischi con il loro UUID, senza fare altro | |
| `--recordings /percorso` | scorciatoia per `--mount /percorso:/mnt/recordings:recordings`, solo quando si crea | il disco del container |
| `--port 8751` | porta del server | 8750 |
| `--worldlivetv` | aggiunge i [canali WorldLiveTV](worldlivetv.md) | non ci sono |
| `--ip 192.168.1.10/24 --gateway 192.168.1.1` | indirizzo fisso deciso da te; `gateway` è l'indirizzo del router | lo dà il router |
| `--ipv6 auto` | IPv6: `auto`, `dhcp` o un indirizzo come `fd00::10/64` (con `--gateway6`, se serve) | spento |
| `--dns 192.168.1.1` | chi traduce i nomi dei siti in indirizzi; più d'uno con le virgole | automatico |
| `--search-domain casa.lan` | dominio di ricerca | automatico |
| `--bridge vmbr1` | la «presa di rete» virtuale a cui collegarlo | la prima, di solito `vmbr0` |
| `--vlan 20` | rete separata, se le usi | nessuna |
| `--mtu 1400` · `--mac BC:24:11:0A:0B:0C` | dimensione dei pacchetti · indirizzo della scheda di rete | quella del bridge · a caso |
| `--timezone Europe/Rome` | fuso orario, conta per l'ora delle registrazioni | quello di Proxmox |
| `--tags tv,media` | altre etichette, oltre a `palinsestra` | nessun'altra |
| `--ask-password` | chiede una password per `root`, per entrare dalla **Console** | nessuna: si entra con `pct enter` |
| `--ssh-key 'ssh-ed25519 AAAA…'` | la tua chiave SSH pubblica, o il file di Proxmox che la contiene | nessuna |
| `--protection` | Proxmox rifiuta di eliminare il container per sbaglio | si può eliminare |
| `--no-onboot` | non si accende da solo con Proxmox | si accende da solo |
| `--new` | crea un secondo container | aggiorna quello che c'è |
| `--keep` | se l'installazione fallisce non toglie il container, per poterci guardare dentro | lo toglie |
| `--lang it` | messaggi in italiano; `--lang en` in inglese | la lingua del sistema, se no inglese |
| `--dry-run` | fa solo vedere | |

La password non si scrive mai nel comando: resterebbe nella cronologia di Proxmox. Per questo `--ask-password` la chiede mentre lo script lavora.

Memoria, processori e disco si cambiano anche dopo, dalla pagina di Proxmox: clic sul container, poi **Resources**. Il disco si può
solo ingrandire (**Volume Action › Resize**).

## 6. Eliminare il container

```sh
bash <(curl -fsSL https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main/install/proxmox-lxc.sh) --lang it --uninstall
```

È l'unica volta in cui chiede conferma: scrivi `s` e premi Invio. Prima di eliminare salva playlist, impostazioni, utenti e token in un file dentro
`/root` di Proxmox, e te ne dice il nome ([come rimetterli](backup.md#rimettere-i-dati-in-un-container-nuovo)). Le registrazioni **dentro** il container vanno perse,
quelle su un NAS o su un disco USB restano.

## Che cosa fa di preciso

- Crea un container **Debian 13** dal modello ufficiale di Proxmox, **senza privilegi**: anche il suo amministratore, visto da
  Proxmox, è un utente qualsiasi. È la scelta [consigliata](https://pve.proxmox.com/wiki/Linux_Container#pct_settings).
- Dentro lancia [`install/server-linux.sh`](../../install/server-linux.sh), lo stesso script di chi installa senza Proxmox.
- **Non tocca altri container, macchine virtuali o storage.** Riconosce i suoi da una riga nelle note del container
  (**Summary › Notes**): non cancellarla.
- Se qualcosa va storto toglie soltanto ciò che ha creato in quel momento. Resta il modello di Debian scaricato, utile al
  tentativo dopo.
- Non servono permessi speciali: la VPN del server non usa `/dev/net/tun`, e quando converte un video per il browser usa il processore,
  quindi non c'è nessuna scheda grafica da passare al container.

Serve Proxmox VE 8 o successivo; consigliato il 9. La versione 8 non riceve più aggiornamenti
[da agosto 2026](https://pve.proxmox.com/wiki/FAQ).

## Se qualcosa non va

| Che cosa leggi o vedi | Che cosa fare |
|---|---|
| «Questo comando va dato all'host Proxmox VE» | sei dentro un container o una VM. Clic sul **nome del nodo**, poi **Shell** |
| «Il container non ha ricevuto un indirizzo dal router» | il router non li dà da solo, o la rete è un'altra: aggiungi `--ip` e `--gateway`, oppure `--bridge` o `--vlan` |
| «ha un indirizzo ma non raggiunge Internet» | controlla che `--gateway` sia l'indirizzo del router; prova `--dns 1.1.1.1` |
| «restano … GB e ne servono …» | aggiungi `--disk 12`, oppure `--storage` con un altro nome |
| «Il disco UUID=… non c'è» | controlla che sia attaccato e acceso, poi rifai [l'elenco](mount-point.md#trovare-luuid-di-un-disco-usb) |
| «Il server non potrebbe scrivere in …» | [i permessi](mount-point.md#-i-permessi) |
| Finito bene, ma la pagina non si apre | il computer dev'essere nella [stessa rete](parole.md#capire-se-due-dispositivi-sono-nella-stessa-rete). Se usi il firewall di Proxmox: [la regola](server-da-zero.md#il-firewall-di-proxmox) |
| Dopo un riavvio di Proxmox il container resta spento | spesso il NAS si collega più tardi: [come rimediare](mount-point.md#se-il-nas-è-spento) |
| Hai perso il token | `pct exec 100 -- cat /var/lib/palinsestra/server-token`, col tuo numero al posto di 100 |

## Che cosa è stato provato

Prove del 29, 30 e 31 dicembre 2026, su un **Proxmox VE 9.3 vero ma dentro una macchina virtuale**, non su un mini PC di casa.

✅ **Provato:** creazione dall'inizio alla fine, aggiornamento con lo stesso comando, cartella delle registrazioni sull'host, su un NAS di prova via NFS e via SMB,
interruzione a metà (resta tutto come prima), backup e ripristino di Proxmox, rimozione con il salvataggio dei dati.
Cartelle e dischi: dischi USB **emulati** ext4, exFAT e NTFS collegati per UUID, aggiunti e tolti anche da un container che c'è già, sola lettura, riaccensione
con un disco staccato.

✅ **Riuscito anche su un Proxmox di casa:** la creazione automatica, con i valori di partenza.

⚠️ **Mai provato:** dischi USB veri, NAS veri (i menù cambiano secondo la marca), Proxmox VE 8, processori ARM, canali
WorldLiveTV veri. Se qualcosa non torna, [raccontaci com'è andata](problemi.md#chiedere-aiuto).

---

**Avanti:** [Usare il server →](usare-server.md) · [Mount point: dare più spazio →](mount-point.md) · [Backup →](backup.md)
