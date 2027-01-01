<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 🗄️ Installare il server

[← Tutte le guide](README.it.md) · [🇬🇧 English](en/install-server.md)

Il server raccoglie le tue playlist e le dà a tutti i dispositivi di casa. È **facoltativo**: l'app funziona benissimo da
sola. Ti conviene se hai più schermi, usi Kodi o un altro lettore sulla TV, o vuoi registrare.

Serve un computer **sempre acceso**: un NAS, un mini PC, una macchina virtuale.

## Quale strada scelgo?

> [!TIP]
> **Se hai dubbi:** hai Proxmox? Usa [il comando per Proxmox](proxmox.md). Hai un NAS o un computer con Docker? [Strada A](#-strada-a-docker).
> Hai un computer o una macchina virtuale con Debian o Ubuntu? [Strada B](#-strada-b-senza-docker).

```mermaid
flowchart TD
    Q0{"Hai Proxmox?"}
    Q0 -->|Sì| P["🧱 Un comando crea<br>il container e fa tutto"]
    Q0 -->|"No, o non so"| Q1{"Sul computer c'è,<br>o può esserci, Docker?"}
    Q1 -->|Sì| D["🐳 Strada A<br>Docker"]
    Q1 -->|No| Q2{"È Debian o Ubuntu?"}
    Q2 -->|Sì| L["🐧 Strada B<br>senza Docker"]
    Q2 -->|No| V["Crea una macchina virtuale:<br>guida da zero"]
```

| Strada | Per chi | Guida |
|---|---|---|
| 🧱 **Proxmox, con un comando** | hai Proxmox VE | [Il server su Proxmox](proxmox.md) |
| 🐳 **Docker** | hai un NAS o un computer con Docker, un programma che fa girare altri programmi in scatole separate | [Strada A](#-strada-a-docker) |
| 🐧 **Senza Docker** | hai già un sistema Debian o Ubuntu | [Strada B](#-strada-b-senza-docker) |
| 🧰 **Da zero** | vuoi creare tu il container o la macchina virtuale | [Container o VM fatti da te](server-da-zero.md) |

> [!CAUTION]
> **Non aprire mai la porta 8750 sul router.** Il server è pensato per la rete di casa. Il suo filtro sugli indirizzi
> locali, dietro Docker, può non bastare. Per usarlo da fuori serve una VPN: vedi
> [Fuori casa](usare-server.md#-fuori-casa).

Per ogni strada c'è **un solo comando**, da incollare nel terminale **del computer che farà da server**: scarica Palinsestra in
`~/Palinsestra`, la installa e in seguito la aggiorna. In alternativa puoi [scaricarla in altro modo](README.it.md#️-scaricare-palinsestra)
e lanciare gli script dalla sua cartella.

---

## 🐳 Strada A: Docker

> [!TIP]
> 🪄 **Preferisci scegliere da una pagina?** [Apri la pagina dei comandi](https://konjikinoyami1991.github.io/Palinsestra/?lang=it#where=docker): scegli le opzioni e lei scrive il comando o il `docker-compose.yml` completo, da copiare e incollare.
> Se un valore è sbagliato te lo dice prima.

Servono Docker e Docker Compose v2 (`docker compose version` deve rispondere). Su un NAS si installano di solito dal centro
applicazioni del produttore, e i comandi si danno collegandosi in **SSH**. Se il tuo utente non può usare Docker, metti
`sudo` davanti ai comandi.

> [!NOTE]
> Provato su un PC a 64 bit, costruzione dell'immagine compresa. I NAS con processore ARM non ancora: l'immagine ARM64 non è mai stata costruita.

### Con un comando

Su Debian e Ubuntu:

```sh
{ command -v git >/dev/null || { $(command -v sudo) apt-get update && $(command -v sudo) apt-get install -y git; }; } &&
{ [ -d ~/Palinsestra ] || git clone https://github.com/KonjikiNoYami1991/Palinsestra.git ~/Palinsestra; } &&
~/Palinsestra/install/server-docker.sh --update
```

**Lo stesso comando aggiorna il server.** Se hai già la cartella, da lì basta `install/server-docker.sh`.
Sui NAS senza Git: [scarica la cartella in altro modo](README.it.md#️-scaricare-palinsestra).

Con i canali [WorldLiveTV](worldlivetv.md): `install/server-docker.sh --worldlivetv`
Con un'altra porta, se la 8750 è occupata: `install/server-docker.sh --port 8751`
Con una domanda alla volta: `install/server-docker.sh --wizard`

✅ **Ha funzionato se** finisce con **✓ Palinsestra Server è acceso**, l'**indirizzo** da aprire e il **token** per entrare. Passa a
[Usare il server](usare-server.md).

<details>
<summary><b>A mano, senza script</b></summary>

```sh
cd server
cp .env.example .env
id                                # guarda i numeri uid e gid
```

Apri `.env` con un editor di testo e scrivi quei due numeri in `PUID` e `PGID`. Poi:

```sh
mkdir -p data secrets data-wltv   # creale tu: se lo fa Docker, il server non può scriverci
docker compose up -d --build
cat data/server-token             # il token per entrare
```

Apri `http://INDIRIZZO-DEL-SERVER:8750`: da lì si guarda e, in **Amministrazione**, si gestisce il server.

</details>

### Dove stanno i dati

In cartelle normali dentro `~/Palinsestra/server` (`data` e `secrets`), **mai in volumi nascosti di Docker**: per salvare tutto basta copiare quella cartella a
server fermo. [Come si fa, e come si ripristina](backup.md#-con-docker). Se prima usavi un volume, lo script ne copia il contenuto lì e lascia
il volume com'era.

### Registrare e fare i backup su un'altra cartella

Di norma tutto finisce in `server/data`. Se le registrazioni devono stare su un disco più grande:
`install/server-docker.sh --recordings /mnt/recordings`. Lo script controlla di poterci scrivere e ricorda la scelta. Le registrazioni
già fatte restano in `server/data/recordings`: spostale tu nella cartella nuova.

Allo stesso modo `--backups /mnt/backups` sposta le copie di sicurezza e `--playlists /mnt/playlists` indica dove tieni i file di playlist
(il server li legge soltanto). Con `default` al posto della cartella si torna a `server/data`.

Per fare a mano crea il file
`server/docker-compose.override.yml`, che Docker legge da solo e che gli aggiornamenti non toccano:

```yaml
services:
  palinsestra:
    volumes:
      - /percorso/del/disco/recordings:/data/recordings
      - /percorso/del/disco/backup:/data/backups
```

Sostituisci la parte **prima** dei due punti. Le cartelle devono già esistere ed essere scrivibili dall'utente indicato in
`PUID` e `PGID`. Poi, da `server`: `docker compose up -d`.

---

## 🐧 Strada B: senza Docker

> [!TIP]
> 🪄 **Preferisci scegliere da una pagina?** [Apri la pagina dei comandi](https://konjikinoyami1991.github.io/Palinsestra/?lang=it#where=linux): scegli le opzioni e lei scrive il comando, da copiare e incollare.
> Se un valore è sbagliato te lo dice prima.

Per Debian o Ubuntu, su un computer vero, in una macchina virtuale o in un container LXC.

**Su Proxmox** c'è [un comando che crea il container e fa tutto](proxmox.md). Se container o macchina virtuale vuoi crearli tu, segui passo passo
[Container o VM fatti da te](server-da-zero.md).

### Con un comando

```sh
{ command -v git >/dev/null || { $(command -v sudo) apt-get update && $(command -v sudo) apt-get install -y git; }; } &&
{ [ -d ~/Palinsestra ] || git clone https://github.com/KonjikiNoYami1991/Palinsestra.git ~/Palinsestra; } &&
$(command -v sudo) ~/Palinsestra/install/server-linux.sh --update
```

**Lo stesso comando aggiorna il server.** Se hai già la cartella, da lì basta `sudo install/server-linux.sh`.

Se i messaggi escono in inglese (sui server la lingua di sistema spesso non è impostata), aggiungi `--lang it`.

Lo script elenca che cosa installa e va avanti da solo, senza conferme (con ` --wizard` in fondo fa invece una domanda alla volta). ✅ **Ha funzionato se** finisce
con **✓ Palinsestra Server è acceso**, l'**indirizzo** e il **token**. Da lì in poi il server parte da solo a ogni accensione. Passa a [Usare il server](usare-server.md).

<details>
<summary><b>A mano, senza script</b></summary>

Da `root`, nella cartella `Palinsestra`:

```sh
apt update
apt install -y git curl unzip clang lld llvm
tools/bootstrap.sh
export PATH="/opt/dart-sdk/bin:$PATH"
cd server
dart pub get
dart build cli -o /tmp/palinsestra-build
mv /tmp/palinsestra-build/bundle /opt/palinsestra
# Facoltativo, per le VPN: serve Go (https://go.dev/dl/), la versione scritta in vpn/go.mod o più nuova.
(cd ../vpn && CGO_ENABLED=0 go build -trimpath -ldflags '-s -w' -o /opt/palinsestra/bin/palinsestra-vpn .)
useradd --system --home /var/lib/palinsestra palinsestra
install -m 644 palinsestra.service /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now palinsestra
cat /var/lib/palinsestra/server-token
```

</details>

### Cambiare porta o cartelle

Dalla cartella `Palinsestra`, con i tuoi valori:

```sh
sudo install/server-linux.sh --port 8751
sudo install/server-linux.sh --recordings /mnt/recordings
sudo install/server-linux.sh --backups /mnt/backups
sudo install/server-linux.sh --playlists /mnt/playlists
```

`--backups` sposta le copie di sicurezza, `--playlists` dice dove tieni i file di playlist. Con `default` al posto della cartella si torna a quella di
partenza.

Lo script controlla di poter usare la cartella prima di cambiare qualcosa, e la scelta resta anche dopo gli aggiornamenti. Per collegare un NAS o un
altro disco: [Mount point](mount-point.md).

<details>
<summary><b>A mano, senza script</b></summary>

Usa `systemctl edit palinsestra` e scrivi solo quello che cambia. Vince sulle scelte fatte con lo script:

```ini
[Service]
Environment=PALINSESTRA_PORT=8751
Environment=PALINSESTRA_RECORDINGS_DIR=/mnt/recordings
# Per registrare fuori da /var/lib/palinsestra serve il permesso di scrivere lì:
ReadWritePaths=/mnt/recordings
```

Poi `systemctl restart palinsestra`. La cartella deve essere scrivibile dall'utente `palinsestra`
(`chown palinsestra: /mnt/recordings`).

</details>

### Canali WorldLiveTV

`sudo install/server-linux.sh --worldlivetv` aggiunge il componente per i [canali WorldLiveTV](worldlivetv.md). Gli aggiornamenti lo tengono.

> [!WARNING]
> Sul NAS metti registrazioni e backup, **non** la cartella principale dei dati: il suo archivio può rovinarsi su un disco
> di rete.

---

## 🔄 Aggiornare

**Dalla pagina, senza terminale.** In **Amministrazione › Aggiornamenti** il server mostra la versione installata e, ogni
6 ore, chiede a GitHub se ce n'è una nuova: quando c'è lo dice anche in cima alla **Panoramica**.

- **Strada B e Proxmox:** premi **Aggiorna adesso**. La pagina mostra i passi (1 di 5 … 5 di 5); intanto il server
  continua a funzionare, e solo alla fine si riavvia per qualche secondo. Se c'è una registrazione in corso il pulsante
  aspetta che finisca. Alla fine la pagina si ricarica da sola con la versione nuova.
- **Strada A, Docker:** un container non può ricostruire se stesso, quindi la pagina ti mostra il comando da copiare e
  lanciare sul computer che lo ospita.

> [!NOTE]
> Se hai installato il server prima di questa novità (31 dicembre 2026), aggiornalo ancora una volta col comando qui
> sotto: dalla volta dopo c'è il pulsante.

<details>
<summary>Come fa il pulsante, e come toglierlo</summary>

Il server gira senza permessi di amministratore e non li ottiene: quando premi il pulsante lascia soltanto un file vuoto
tra i suoi dati. Se ne accorge systemd (`palinsestra-update.path`), che avvia come amministratore sempre e solo lo
script d'installazione con `--update`, quello della cartella da cui hai installato. Dalla pagina non si può far eseguire
nient'altro. Chi può premere il pulsante è chi ha il token di amministrazione.

Per toglierlo: `sudo systemctl disable --now palinsestra-update.path`. La pagina continua a dire se c'è una versione
nuova e mostra il comando.

</details>

**Col comando.** Incolla di nuovo lo stesso comando dell'installazione. Oppure, dalla cartella `Palinsestra`:

| Strada | Comando |
|---|---|
| Proxmox | [lo stesso comando](proxmox.md#4-aggiornare) che lo ha creato |
| A, Docker | `install/server-docker.sh --update` |
| B, senza Docker | `sudo install/server-linux.sh --update` |

A mano: `git pull`, poi `docker compose up -d --build` dalla cartella `server`. Playlist, token e impostazioni restano. Una registrazione in corso si interrompe per qualche istante e riprende nello stesso file.

**Senza Git**, con lo ZIP: prima di sostituire la vecchia cartella salva `server/data`, `server/data-wltv`,
`server/secrets`, `server/.env` e l'eventuale `server/docker-compose.override.yml`, e rimettili in quella nuova. Con la
strada B non serve: i dati stanno altrove.

## 🗑️ Disinstallare

| | Comando | I dati restano in |
|---|---|---|
| **Proxmox** | [lo stesso comando con `--uninstall`](proxmox.md#6-eliminare-il-container) | un file in `/root` di Proxmox |
| **Docker** | `docker compose --profile wltv down`, da `server` | `server/data` e `server/secrets` |
| **Senza Docker** | `install/server-linux.sh --uninstall` | `/var/lib/palinsestra` |

---

**Avanti:** [Usare il server →](usare-server.md) · [Backup e ripristino →](backup.md)
