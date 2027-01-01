<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 🧰 Il server da zero, in un container o in una VM fatti da te

[← Tutte le guide](README.it.md) · [🇬🇧 English](en/server-from-scratch.md) · [Installare il server](installare-server.md)

Questa guida parte da un sistema appena creato, o ancora da creare, e arriva ai dispositivi collegati. Vale per un container LXC, una macchina
virtuale (VM) o un vecchio computer con **Debian** o **Ubuntu**, che siano su Proxmox o altrove.

> [!TIP]
> **Hai Proxmox e non hai preferenze?** Non ti serve questa pagina: [un solo comando](proxmox.md) crea il container e fa tutto il
> resto.

**Container o VM?** Se non sai scegliere: **container**. Consuma meno e si accende subito. La VM conviene se vuoi il massimo
isolamento, se vuoi tenerci anche Docker, o se il tuo sistema non conosce i container LXC.

Hai già un sistema pronto? Vai al [passo 2](#2-prepara-il-sistema).

## 1. Crea il container o la VM

Le misure: **2 processori, 2 GB di memoria, 12 GB di disco**, più lo spazio per le registrazioni se vuoi tenerle lì (un canale in alta
definizione occupa all'incirca da 2 a 4 GB l'ora). Ci stanno anche gli strumenti per costruire il programma, che servono a ogni aggiornamento.

### Strada 1: un container su Proxmox

I nomi sono quelli della pagina di Proxmox in inglese, la lingua con cui parte.

1. **Scarica il modello di Debian.** A sinistra clic sullo storage **local**, poi **CT Templates › Templates**. Cerca
   `debian-13-standard`, selezionalo e premi **Download**. ✅ Ha funzionato se alla fine leggi **TASK OK**.
2. In alto a destra premi **Create CT** e compila le schede, una dopo l'altra:

   | Scheda | Che cosa mettere |
   |---|---|
   | **General** | **Hostname**: `palinsestra`. **Password**: una nuova, è quella dell'utente `root` del container. Lascia spuntati **Unprivileged container** e **Nesting** |
   | **Template** | il modello scaricato |
   | **Disks** | **Disk size**: 12, o di più se registri lì |
   | **CPU** | **Cores**: 2 |
   | **Memory** | **Memory**: 2048 |
   | **Network** | **IPv4**: **DHCP**, oppure **Static** con un indirizzo libero e `/24` in fondo (`192.168.1.10/24`) e in **Gateway** l'indirizzo del router |
   | **DNS** | lascia vuoto |
   | **Confirm** | spunta **Start after created** e premi **Finish** |

3. A sinistra clic sul container nuovo, poi **Options**: doppio clic su **Start at boot** e spuntalo, così si riaccende da solo.
4. Apri **Console** (se è nera, premi Invio) ed entra con `root` e la password di prima.

> [!NOTE]
> **Nesting** permette a Debian 13 di isolare i suoi servizi: senza, il server può non partire. **Unprivileged** significa che, anche se
> qualcuno prendesse il controllo del container, su Proxmox non sarebbe nessuno.

### Strada 2: una VM su Proxmox

1. **Scarica Debian.** Da [debian.org/distrib/netinst](https://www.debian.org/distrib/netinst) copia il link dell'immagine per **amd64**. In Proxmox: storage
   **local › ISO Images › Download from URL**, incolla, premi **Query URL** e poi **Download**.
2. In alto a destra **Create VM**:

   | Scheda | Che cosa mettere |
   |---|---|
   | **General** | **Name**: `palinsestra` |
   | **OS** | l'immagine di Debian appena scaricata |
   | **System** | spunta **Qemu Agent**, il resto com'è |
   | **Disks** | **Disk size**: 20, o di più se registri lì. Spunta **Discard** |
   | **CPU** | **Cores**: 2 |
   | **Memory** | 2048 |
   | **Network** | com'è: bridge `vmbr0` |
   | **Confirm** | spunta **Start after created**, poi **Finish** |

3. Apri **Console** e segui l'installazione di Debian. Quasi ovunque va bene la risposta proposta. Attenzione a due punti:
   - quando chiede la **password di root**, lasciala **vuota** e vai avanti: così il tuo utente potrà usare `sudo`;
   - in **Selezione del software** togli la spunta all'ambiente desktop e metti **server SSH** e **utilità di sistema standard**.
4. Alla fine la VM si riavvia. Clic sulla VM, **Options › Start at boot**: spuntalo.
5. Dalla **Console** entra col tuo utente.

### Strada 3: altrove

Un altro programma per macchine virtuali, un mini PC, un vecchio portatile: installa Debian 13 o Ubuntu 24.04, senza ambiente grafico, con le
stesse misure. Se è una VM, scegli la rete **bridge** (o «scheda con bridge»), non **NAT**: con NAT le TV non la vedono.

## 2. Prepara il sistema

I comandi si danno **dentro** il container o la VM, uno alla volta. Se sei entrato come `root` va bene così; altrimenti
scrivi `sudo` davanti e inserisci la password del tuo utente quando la chiede.

**Aggiorna:**

```sh
apt update && apt -y full-upgrade
```

✅ **Ha funzionato se** ricompare la riga in cui si scrive, senza righe che cominciano con `E:`. Se compare `Temporary failure resolving`, il sistema
non raggiunge Internet: rivedi indirizzo e gateway.

**Imposta l'ora**, che serve per la guida TV e per le registrazioni:

```sh
timedatectl set-timezone Europe/Rome && date
```

✅ **Ha funzionato se** l'ultima riga mostra l'ora giusta. Se in un container `timedatectl` si rifiuta, usa
`ln -sf /usr/share/zoneinfo/Europe/Rome /etc/localtime`.

**Solo in una VM**, per farla spegnere e salvare bene da Proxmox: `apt install -y qemu-guest-agent`, poi spegnila e riaccendila da Proxmox.

**Guarda l'indirizzo** e segnatelo:

```sh
hostname -I
```

È il primo numero, per esempio `192.168.1.10`. Fallo restare sempre quello:
[come si fa](parole.md#dare-a-un-dispositivo-un-indirizzo-che-non-cambia).

### Comandi comodi: SSH

La **Console** di Proxmox non sempre lascia incollare. **SSH** è un modo di usare il terminale di un altro computer dal tuo, dove incollare funziona.
Dal [terminale](parole.md#aprire-il-terminale) del tuo computer:

```sh
ssh TUO-UTENTE@192.168.1.10
```

La prima volta chiede se ti fidi: scrivi `yes`. Poi la password; mentre la scrivi non si vede nulla. In un container, dove c'è solo `root`, fai prima: dalla Shell **di
Proxmox** scrivi `pct enter 100`, col numero del container, e sei dentro.

## 3. Installa il server

> [!TIP]
> 🪄 **Preferisci scegliere da una pagina?** [Apri la pagina dei comandi](https://konjikinoyami1991.github.io/Palinsestra/?lang=it#where=linux): scegli le opzioni e lei scrive il comando, da copiare e incollare.
> Se un valore è sbagliato te lo dice prima.

Copia tutto il riquadro, incollalo e premi Invio:

```sh
{ command -v git >/dev/null || { $(command -v sudo) apt-get update && $(command -v sudo) apt-get install -y git; }; } &&
{ [ -d ~/Palinsestra ] || git clone https://github.com/KonjikiNoYami1991/Palinsestra.git ~/Palinsestra; } &&
$(command -v sudo) ~/Palinsestra/install/server-linux.sh --update --lang it
```

Ci mette qualche minuto e non fa domande: se preferisci scegliere un passo alla volta, aggiungi ` --wizard` in fondo all'ultima riga. ✅ **Ha funzionato se** finisce con **✓ Palinsestra Server è acceso**, l'indirizzo e il **token**. Il token è la password del
server: copialo e custodiscilo.

Da adesso il server si accende da solo insieme al sistema. Si possono aggiungere, in fondo all'ultima riga:

| Opzione | Che cosa fa |
|---|---|
| `--recordings /mnt/recordings` | registra in un'altra cartella: [prima va collegata](mount-point.md) |
| `--backups /mnt/backups` · `--playlists /mnt/playlists` | lo stesso, per le copie di sicurezza e per i file di playlist |
| `--wizard` | installazione guidata: una domanda alla volta |
| `--port 8751` | usa un'altra porta |
| `--worldlivetv` | aggiunge i [canali WorldLiveTV](worldlivetv.md) |

Le scelte restano anche dopo gli aggiornamenti, senza riscriverle.

## 4. Apri la pagina e aggiungi le liste

1. Dal tuo computer apri `http://192.168.1.10:8750`, con il **tuo** indirizzo.
2. Incolla il token. ✅ **Ha funzionato se** vedi la pagina con **Playlist**, **Guide EPG** e il resto.
3. In **Playlist** incolla il link della tua lista: [come](usare-server.md#-playlist-e-guide).

La pagina non si apre? Dal container o dalla VM scrivi `systemctl status palinsestra` (si esce con **Q**): se non c'è scritto **active (running)**, il
perché è in `journalctl -u palinsestra -n 30`. Se invece è in funzione, il problema è la rete: leggi il prossimo punto.

## 5. La rete, se non è quella semplice

In una casa con un solo router non devi fare nulla: salta al [passo 6](#6-collega-i-dispositivi).

### Più reti separate (VLAN)

Qualcuno tiene le TV in una rete diversa da quella dei computer. Funziona, ma la **ricerca automatica** guarda solo nella rete del server: le TV vanno
aggiunte **scrivendo il loro indirizzo**. Nel router o nel firewall servono questi permessi:

| Da | A | Porta (TCP) | Per |
|---|---|---|---|
| TV, telefoni, computer | server | 8750 | guardare e usare la pagina |
| server | TV e telefoni | 8755 | [tenere uguali le liste](gestire-da-un-altro-dispositivo.md) |
| server | TV LG | 9922 e 9991 | installare l'app, solo quel giorno |
| server | Android TV, Fire TV | 5555, o la porta mostrata dalla TV | installare l'app, solo quel giorno |

La più comoda, se puoi: dai al container la stessa rete delle TV (**Network › VLAN Tag** in Proxmox).

### Il firewall di Proxmox

È spento, se non l'hai acceso tu. Se è acceso: clic sul container o sulla VM, **Firewall › Add**, **Direction** `in`, **Action** `ACCEPT`,
**Protocol** `tcp`, **Dest. port** `8750`, **Source** la tua rete (`192.168.1.0/24`), spunta **Enable**.

> [!CAUTION]
> **Sul router non aprire nessuna porta.** Per guardare da fuori serve una VPN verso casa: [Fuori casa](usare-server.md#-fuori-casa).

### Che cosa **non** serve

- **`/dev/net/tun`**, spesso citato per le VPN nei container: la [VPN del server](usare-server.md#️-vpn-del-server) non lo usa.
- **La scheda grafica**: TV, app e lettori ricevono i canali così come arrivano; per i
  [browser](usare-server.md#-guardare-dal-browser), quando serve, li converte il processore.
- **Un container con privilegi**, nemmeno per il NAS: [si fa così](mount-point.md).

## 6. Collega i dispositivi

Il server è pronto. In ordine:

1. il computer, le TV, i telefoni e Kodi: [Legare tutto insieme](collegare-tutto.md#-collegare-ogni-dispositivo);
2. dove registrare: [Mount point](mount-point.md);
3. chi vede che cosa: [Utenti](usare-server.md#-utenti).

## 7. Tenerlo in ordine

| Che cosa | Come | Ogni quanto |
|---|---|---|
| Aggiornare Palinsestra | di nuovo il comando del [passo 3](#3-installa-il-server) | quando vuoi le novità |
| Aggiornare Debian | `apt update && apt -y full-upgrade` | una volta al mese |
| Fare un **backup** | [Backup e ripristino](backup.md) | da solo, ogni notte |
| Controllare che sia acceso | `systemctl status palinsestra` | se qualcosa non va |

**Fai il backup adesso**, non quando servirà: [bastano due minuti](backup.md).

## Che cosa è stato provato

Prove del 29 dicembre 2026.

✅ **Provato:** il comando del [passo 3](#3-installa-il-server) su Debian 13 in un container (installazione, porta diversa, cartella delle registrazioni, aggiornamento,
rimozione), e i container creati su un Proxmox VE 9.3 virtuale.

⚠️ **Mai provato:** i passi della **macchina virtuale** (installazione di Debian e **virtiofs**), scritti seguendo i manuali di Proxmox e Debian; NAS veri; processori
ARM. Se una schermata è diversa da come la trovi qui, [diccelo](problemi.md#chiedere-aiuto).

---

**Avanti:** [Mount point: dare più spazio →](mount-point.md) · [Backup e ripristino →](backup.md) · [Usare il server →](usare-server.md)
