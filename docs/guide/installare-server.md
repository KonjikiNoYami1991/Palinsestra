<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
[← Tutte le guide](README.md)

# 🗄️ Installare il server

Il server raccoglie le tue playlist e le dà a tutti i dispositivi di casa. È **facoltativo**: l'app funziona benissimo da
sola. Ti conviene se hai più schermi, usi Kodi o un altro lettore sulla TV, o vuoi registrare.

Serve un computer **sempre acceso**: un NAS, un mini PC, una macchina virtuale.

## Quale strada scelgo?

```mermaid
flowchart TD
    Q1{"Sul computer c'è,<br>o può esserci, Docker?"}
    Q1 -->|Sì| D["🐳 Strada A<br>Docker"]
    Q1 -->|No| Q2{"È Debian o Ubuntu?<br>Anche un container LXC"}
    Q2 -->|Sì| L["🐧 Strada B<br>senza Docker"]
    Q2 -->|No| V["Crea un container o una VM<br>Debian, poi strada B"]
```

> [!CAUTION]
> **Non aprire mai la porta 8750 sul router.** Il server è pensato per la rete di casa. Il suo filtro sugli indirizzi
> locali, dietro Docker, può non bastare. Per usarlo da fuori serve una VPN: vedi
> [Fuori casa](usare-server.md#-fuori-casa).

Per ogni strada c'è **un solo comando**, da incollare nel terminale **del computer che farà da server**: scarica Palinsestra in
`~/Palinsestra`, la installa e in seguito la aggiorna. In alternativa puoi [scaricarla in altro modo](README.md#️-scaricare-palinsestra)
e lanciare gli script dalla sua cartella.

> [!NOTE]
> L'accesso a GitHub resta salvato su quel computer, a volte in un file leggibile dal tuo utente, e vale per tutti i tuoi
> repository. Se il server lo usano anche altri, dopo l'installazione esegui `gh auth logout`: il prossimo aggiornamento te lo
> richiederà.

---

## 🐳 Strada A: Docker

Servono Docker e Docker Compose v2 (`docker compose version` deve rispondere). Su un NAS si installano di solito dal centro
applicazioni del produttore, e i comandi si danno collegandosi in **SSH**. Se il tuo utente non può usare Docker, metti
`sudo` davanti ai comandi.

> [!NOTE]
> La costruzione completa dell'immagine e i NAS con processore ARM non sono ancora stati provati. Il server dentro Docker,
> invece, sì.

### Con un comando

Su Debian e Ubuntu:

```sh
{ command -v gh >/dev/null || { $(command -v sudo) apt-get update && $(command -v sudo) apt-get install -y git gh; }; } &&
{ gh auth status >/dev/null 2>&1 || gh auth login -h github.com -p https -w; } &&
{ [ -d ~/Palinsestra ] || gh repo clone KonjikiNoYami1991/Palinsestra ~/Palinsestra; } &&
~/Palinsestra/install/server-docker.sh --update
```

La prima volta `gh`, il programma ufficiale di GitHub, ti dà un codice da scrivere nel browser, anche sul telefono o su un altro
computer. **Lo stesso comando aggiorna il server.** Se hai già la cartella, da lì basta `install/server-docker.sh`.
Sui NAS `gh` di solito non c'è: scarica la cartella in altro modo.

Con i canali [WorldLiveTV](worldlivetv.md): `install/server-docker.sh --worldlivetv`
Con un'altra porta, se la 8750 è occupata: `install/server-docker.sh --port 8751`

Alla fine lo script scrive l'**indirizzo** da aprire e il **token** per entrare. Passa a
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

Apri `http://INDIRIZZO-DEL-SERVER:8750`.

</details>

### Registrare e fare i backup su un'altra cartella

Di norma tutto finisce in `server/data`. Se le registrazioni devono stare su un disco più grande, crea il file
`server/docker-compose.override.yml`, che Docker legge da solo e che gli aggiornamenti non toccano:

```yaml
services:
  palinsestra:
    volumes:
      - /percorso/del/disco/registrazioni:/data/recordings
      - /percorso/del/disco/backup:/data/backups
```

Sostituisci la parte **prima** dei due punti. Le cartelle devono già esistere ed essere scrivibili dall'utente indicato in
`PUID` e `PGID`. Poi, da `server`: `docker compose up -d`.

---

## 🐧 Strada B: senza Docker

Per Debian o Ubuntu, su un computer vero, in una macchina virtuale o in un container LXC.

<details>
<summary><b>Su Proxmox: creare il container LXC</b></summary>

1. Scarica il modello **Debian 13**: nello spazio di archiviazione, **CT Templates › Templates**.
2. **Create CT**, lasciando spuntati **Unprivileged container** e **Nesting**. Bastano 2 core, 2 GB di memoria e 8 GB di
   disco, più lo spazio per le registrazioni.
3. Dagli un indirizzo fisso, qui o dal router: servirà sempre.
4. Avvialo, apri **Console** ed entra come `root`.

Le misure sono una nostra stima, e un vero container LXC non è ancora stato provato.

</details>

### Con un comando

```sh
{ command -v gh >/dev/null || { $(command -v sudo) apt-get update && $(command -v sudo) apt-get install -y git gh; }; } &&
{ gh auth status >/dev/null 2>&1 || gh auth login -h github.com -p https -w; } &&
{ [ -d ~/Palinsestra ] || gh repo clone KonjikiNoYami1991/Palinsestra ~/Palinsestra; } &&
$(command -v sudo) ~/Palinsestra/install/server-linux.sh --update
```

La prima volta `gh`, il programma ufficiale di GitHub, ti dà un codice da scrivere nel browser, anche sul telefono o su un altro
computer. **Lo stesso comando aggiorna il server.** Se hai già la cartella, da lì basta `sudo install/server-linux.sh`.

Se i messaggi escono in inglese (sui server la lingua di sistema spesso non è impostata), aggiungi `--lang it`.

Lo script elenca che cosa installa e va avanti da solo, senza conferme. Alla fine il server parte da solo a ogni accensione, e trovi
scritti **indirizzo** e **token**. Passa a [Usare il server](usare-server.md).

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

### Cambiare porta o cartella delle registrazioni

Usa `systemctl edit palinsestra` e scrivi solo quello che cambia. Il file originale resta intatto, anche dopo gli
aggiornamenti:

```ini
[Service]
Environment=PALINSESTRA_PORT=8751
# Per registrare fuori da /var/lib/palinsestra serve il permesso di scrivere lì:
ReadWritePaths=/mnt/registrazioni
```

Poi `systemctl restart palinsestra`. La cartella deve essere scrivibile dall'utente `palinsestra`
(`chown palinsestra /mnt/registrazioni`) e si sceglie dalla
[pagina del server](usare-server.md#️-impostazioni-generali).

> [!WARNING]
> Sul NAS metti registrazioni e backup, **non** la cartella principale dei dati: il suo archivio può rovinarsi su un disco
> di rete.

---

## 🔄 Aggiornare

Incolla di nuovo lo stesso comando dell'installazione. Oppure, dalla cartella `Palinsestra`:

| Strada | Comando |
|---|---|
| A, Docker | `install/server-docker.sh --update` |
| B, senza Docker | `sudo install/server-linux.sh --update` |

A mano: `git pull`, poi `docker compose up -d --build` dalla cartella `server`. Playlist, token e impostazioni restano. Una registrazione in corso si interrompe per qualche istante e riprende nello stesso file.

**Senza Git**, con lo ZIP: prima di sostituire la vecchia cartella salva `server/data`, `server/data-wltv`,
`server/secrets`, `server/.env` e l'eventuale `server/docker-compose.override.yml`, e rimettili in quella nuova. Con la
strada B non serve: i dati stanno altrove.

## 🗑️ Disinstallare

| | Comando | I dati restano in |
|---|---|---|
| **Docker** | `docker compose --profile wltv down`, da `server` | `server/data` e `server/secrets` |
| **Senza Docker** | `install/server-linux.sh --uninstall` | `/var/lib/palinsestra` |

---

**Avanti:** [Usare il server →](usare-server.md)
