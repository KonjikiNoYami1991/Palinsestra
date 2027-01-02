<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
<div align="center">

# 📺 Guide di Palinsestra

**Dall'installazione alla prima serata sul divano, un passo alla volta.**

[🇬🇧 English](README.md) · 🇮🇹 Italiano

</div>

Palinsestra è un lettore IPTV per le **tue** playlist legali: guarda i canali, mostra la guida TV e mette
ordine nelle liste. Non contiene canali e non ne fornisce: la playlist la porti tu
([uso legale](../../README.it.md#️-uso-legale-e-declinazione-di-responsabilità)).

![La finestra principale: gruppi a sinistra, canali al centro, video a destra](immagini/principale.webp)

> [!NOTE]
> Le schermate sono vere, ma canali e programmi sono inventati per queste guide.

## 🧭 Da dove comincio?

| Voglio… | Leggi |
|---|---|
| **capire che cosa mi serve e in che ordine** | **[Il percorso completo](percorso.md)** |
| capire una parola, o come si apre un terminale | [Le parole, spiegate](parole.md) |
| vedere subito qualcosa, senza una lista mia | [Canali WorldLiveTV](worldlivetv.md) |
| guardare la TV sul mio computer | [Installare l'app](installare-app.md), poi [Primi passi](primi-passi.md) |
| scoprire tutto quello che fa il lettore | [Usare l'app](usare-app.md) |
| registrare da solo ogni puntata di un programma | [Registrazioni automatiche](registrazioni-automatiche.md) |
| sistemare playlist disordinate, unirle, modificarle | [Playlist ed editor](playlist.md) |
| avere gli stessi canali su TV, telefono e Kodi | [Installare il server](installare-server.md), poi [Usare il server](usare-server.md) |
| farmi scrivere il comando dell'app o del server, scegliendo da una pagina | [La pagina dei comandi](https://konjikinoyami1991.github.io/Palinsestra/?lang=it) |
| mettere il server su Proxmox con un comando | [Il server su Proxmox](proxmox.md) |
| creare io il container o la macchina virtuale per il server | [Container o VM fatti da te](server-da-zero.md) |
| usare un NAS, un disco USB o un disco in più | [Mount point](mount-point.md) |
| non perdere niente se si rompe un disco | [Backup e ripristino](backup.md) |
| mettere Palinsestra su una TV LG, col solo telecomando | [TV LG (webOS)](tv-lg.md) |
| metterla su Android TV, Google TV o un box | [Android TV e Google TV](android-tv.md) |
| metterla su una Fire TV | [Fire TV](fire-tv.md) |
| metterla su un telefono, o un riassunto delle strade | [Installare su TV e telefoni](installare-su-tv.md) |
| far lavorare insieme server, TV, telefoni e computer | [Legare tutto insieme](collegare-tutto.md) |
| gestire le liste di TV e Android dal telefono o dal computer | [Gestire da un altro dispositivo](gestire-da-un-altro-dispositivo.md) |
| capire perché qualcosa non va | [Problemi e soluzioni](problemi.md) |

**Se hai un dubbio, parti dal [percorso completo](percorso.md)**, oppure dalla sola app sul computer. Il server è facoltativo e si può aggiungere in seguito.

## 🧩 I tre pezzi, in breve

```mermaid
flowchart LR
    P["📄 Le tue playlist<br>e guide TV"]
    subgraph casa["🏠 Casa tua"]
        A["🖥️ App<br>computer, TV, telefoni"]
        S["🗄️ Server<br>facoltativo, sempre acceso"]
        K["📺 Kodi, VLC<br>e altri lettori"]
        W["🧩 WorldLiveTV<br>facoltativo"]
    end
    P --> A
    P --> S
    S --> A
    S --> K
    W -.-> A
    W -.-> S
```

| Pezzo | A che serve | Ti serve se… |
|---|---|---|
| **App** | guardare e registrare i canali, con guida, preferiti, multiview ed editor | vuoi guardare dal computer, da una TV o da un telefono |
| **Server** | raccogliere playlist e guida in un posto solo e darle a tutti i dispositivi; registrare anche a computer spento | hai più schermi, usi Kodi, o vuoi registrare sempre |
| **WorldLiveTV** | comporre una playlist di canali gratuiti scegliendo liste e gruppi, e aprirli. È un progetto separato: Palinsestra ne scarica il componente dai suoi autori | non hai una lista tua, o vuoi quei canali accanto ai tuoi |

## 🚧 A che punto è

Palinsestra è **in sviluppo**: funziona, ma aspettati qualche spigolo.

- **Sul computer e per il server** basta [un comando](#-gli-script-dinstallazione). Sul computer installa il [pacchetto pronto](installare-app.md#-pacchetti-pronti), oppure compila un'app che poi si aggiorna da sola; per il server compila il programma e lo aggiorna.
- **Per Android, Android TV, Fire TV e TV LG** ci sono i [file da scaricare](installare-su-tv.md#-prima-il-file). Su Android e Fire TV è **sperimentale**: nessuno l'ha ancora avviata su
  un dispositivo vero. Per iPhone non c'è un file.
- Che cosa è stato provato davvero:

| | Stato |
|---|---|
| App su Linux (Ubuntu 24.04, PC a 64 bit) | ✅ compilata, installata e usata |
| App su macOS 27.3 | ✅ compilata, avviata e usata con canali veri; ⚠️ da provare registrazioni, VPN, canali protetti |
| App su Windows | ✅ compilata, installata e funzionante su un PC vero; ⚠️ da provare registrazioni, VPN, canali protetti |
| Registrazioni, pausa della diretta e ricerca nella guida dell'app | ✅ usate su Linux con flussi di prova; ⚠️ mai con canali veri, né su Mac o Windows |
| Finestre staccate e apertura dei file `.m3u` | ✅ usate su Linux |
| Riquadri, fermo del canale, uscita audio mono/stereo/5.1/7.1 | ✅ usati su Linux con flussi di prova; ⚠️ da provare su Windows e Mac, con fornitori veri e con un sintoamplificatore |
| VPN dell'app (OpenVPN e WireGuard) | ✅ usata su Linux con server di prova; ⚠️ mai con un servizio VPN vero, né su Windows o Mac |
| VPN su Android, TV LG e server | ✅ server e servizio della TV con tunnel di prova veri; ⚠️ mai su un dispositivo Android, né da vedere sulla TV |
| Gesti col dito, preferiti in comune, proxy | ⚠️ solo test automatici |
| App su Android, Android TV, Fire TV | ⚠️ compilata, mai avviata; vale anche per WorldLiveTV dentro l'app |
| App su iPhone | ⚠️ mai compilata |
| App su TV LG | ✅ installata e usata su una TV vera, 0.10.1 compresa; ⚠️ replay, film e serie senza server, e la VPN, sono in prova |
| **Installa su una TV** (TV, Fire TV, telefoni) | ⚠️ provata con TV simulate, mai con una vera |
| Gestione delle playlist da un altro dispositivo, numeri LCN | ✅ usata in un browser con 60.000 canali di prova; ⚠️ da provare su TV e telefoni veri |
| Server, avviato direttamente o in Docker | ✅ provato su PC a 64 bit |
| Costruzione completa dell'immagine Docker | ✅ provata su PC a 64 bit |
| Server in un container LXC di Proxmox | ✅ provato su un Proxmox VE 9.3 virtuale: creazione, aggiornamento, NAS, backup, ripristino, rimozione; creazione riuscita anche su un Proxmox di casa |
| Server su NAS o schede ARM | ⚠️ mai provato: l'immagine Docker ARM64 non è mai stata costruita |
| Canali WorldLiveTV | ✅ da una rete di casa in Italia, il 29/12/2026: elenco vero (11 liste, uguali a quelle di Kodi 21) e 13 canali su 17 che rispondono; ⚠️ controllata la risposta, non il video a schermo; mai su Mac, Android e server di casa |
| Canali su YouTube e Twitch | ✅ provati su Linux; su una TV LG vera Twitch funziona, ⚠️ YouTube ha chiesto l'accesso; da provare su Windows, Mac e Android |
| Pagina dei comandi e installazione guidata del server | ✅ pagina online; guidata provata su un Proxmox virtuale |

## ⬇️ Scaricare Palinsestra

**Di solito non serve:** ci pensa il comando unico di [app](installare-app.md) e [server](installare-server.md). Qui ci sono i
modi per farlo a parte. Il repository è **pubblico**: non serve un account GitHub.

**Con Git:**

```sh
git clone https://github.com/KonjikiNoYami1991/Palinsestra.git
cd Palinsestra
```

**Senza Git:** nella pagina del repository premi **Code › Download ZIP** ed estrai il file. Al primo aggiornamento lo
script dell'app ti crea una copia che si aggiorna da sola; per il server dovrai scaricarlo di nuovo.

> [!TIP]
> Tieni la cartella in un posto stabile e con un percorso corto, per esempio `C:\Palinsestra` o `~/Palinsestra`:
> servirà anche per gli aggiornamenti.

## 🧰 Gli script d'installazione

Sono **facoltativi**: ogni guida spiega anche i passi a mano. Si lanciano dalla cartella `Palinsestra`, tranne `get`, che non ha bisogno di cartelle.
La [pagina dei comandi](https://konjikinoyami1991.github.io/Palinsestra/?lang=it) scrive il comando giusto con le tue scelte, per l'app e per il server.

**Vuoi tenere le tue scelte?** Nella pagina premi **Esporta le scelte**: salva un file, per esempio `palinsestra-proxmox.json`, con tutto ciò che hai scelto
per quella destinazione, cartelle e dischi compresi. Per riprenderle, anche su un altro computer, premi **Importa** e scegli quel file. Contiene i tuoi
percorsi e indirizzi di casa, ma nessuna password: resta sul tuo computer, la pagina non lo invia a nessuno.

| Script | Per | Prima prova a vuoto |
|---|---|---|
| [`install/get.sh`](../../install/get.sh), [`get.ps1`](../../install/get.ps1) | app sul computer, [già pronta](installare-app.md#-pacchetti-pronti): non compila niente | – |
| [`install/app.sh`](../../install/app.sh) | app su Linux e macOS | `install/app.sh --dry-run` |
| [`install/app.ps1`](../../install/app.ps1) | app su Windows | `… -File install\app.ps1 -DryRun` |
| [`install/server-docker.sh`](../../install/server-docker.sh) | server con Docker | `install/server-docker.sh --dry-run` |
| [`install/server-linux.sh`](../../install/server-linux.sh) | server senza Docker (LXC, macchina virtuale) | `install/server-linux.sh --dry-run` |
| [`install/proxmox-lxc.sh`](../../install/proxmox-lxc.sh) | container LXC su Proxmox, col server già dentro | [lo stesso comando](proxmox.md) con `--dry-run` |

Parlano **italiano o inglese**: seguono la lingua del sistema, e in ogni altra lingua usano l'inglese. Per sceglierla aggiungi
`--lang it` o `--lang en` (`-Lang it` su Windows). I parametri hanno nomi inglesi, uguali per tutti:

| Parametro | Su Windows | Che cosa fa |
|---|---|---|
| `--update` | `-Update` | scarica la versione nuova e la installa |
| `--dry-run` | `-DryRun` | mostra che cosa farebbe, senza fare nulla |
| `--uninstall` | `-Uninstall` | disinstalla; i tuoi dati restano (non c'è per il server con Docker) |
| `--yes` | `-Yes` | con la disinstallazione, non chiede conferma |
| `--port 9000` | | cambia la porta (solo server) |
| `--wizard` | | installazione guidata, una domanda alla volta (solo server) |
| `--recordings /cartella` | | dove registrare (solo server) |
| `--backups /cartella` · `--playlists /cartella` | | copie di sicurezza e file di playlist (solo server) |
| `--mount DA:DOVE` | | collega [cartelle, NAS e dischi USB](mount-point.md#-container-la-strada-breve) al container (solo Proxmox) |
| `--worldlivetv` | | aggiunge i canali WorldLiveTV (solo server) |
| `--lang it` | `-Lang it` | sceglie la lingua dei messaggi |
| `--help` | | elenca i parametri |

Le loro promesse:

- **Ti dicono prima che cosa faranno**, poi vanno avanti da soli: niente conferme, al massimo la password o il permesso di
  amministratore. Le licenze dei programmi che installano le accettano a nome tuo. Chiedono conferma solo per disinstallare.
- **Usano versioni recenti e controllate** di Flutter, Dart e Go: le ultime provate con Palinsestra, verificate con la loro
  impronta (sha256) prima di usarle.
- **Non cancellano mai i tuoi dati**: playlist, preferiti e impostazioni restano anche se disinstalli.
- **La prova a vuoto** elenca i comandi senza eseguirli.
- **Sistemano da soli quello che manca** e proseguono, dove si può fare in modo sicuro.
- **Aggiornano**: l'app che compili tu [si aggiorna anche da sola](installare-app.md#-aggiornare), per quella pronta si rilancia il comando; con `--update` (`-Update` su Windows) scaricano la versione nuova e la installano.

---

Per chi sviluppa: [README del progetto](../../README.it.md) · [architettura](../ARCHITECTURE.md) ·
[riferimento tecnico del server](../../server/README.it.md)
