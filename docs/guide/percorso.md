<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 🗺️ Il percorso completo: da zero a tutta la casa

[← Tutte le guide](README.it.md) · [🇬🇧 English](en/roadmap.md)

Questa pagina è la **mappa**: ti dice che cosa ti serve e in che ordine farlo. I passi veri stanno nelle guide collegate,
una per ogni pezzo. Se ti perdi, torna qui.

**Non serve sapere niente prima.** Se incontri una parola che non conosci (playlist, server, indirizzo IP, porta, token,
APK, terminale…) è spiegata in [Le parole, spiegate](parole.md), che dice anche **come si fanno** le cose che le guide
chiedono: aprire il terminale, incollare un comando, trovare un indirizzo.

> [!NOTE]
> Palinsestra è un lettore: **non contiene canali**. La playlist la porti tu, e devi avere il diritto di usarla
> ([note legali](../LEGAL_NOTES.md#italiano)). Negli esempi di queste guide canali e indirizzi sono inventati.

## 1. Tre domande per capire dove sei

| Domanda | Se rispondi sì |
|---|---|
| **Guardo solo dal computer?** | Ti basta l'[app](installare-app.md): vai al [percorso A](#percorso-a-solo-il-computer) |
| **Voglio guardare su una TV?** | Ti serve l'app per la TV, e una volta sola un aiutante: vai al [percorso B](#percorso-b-una-tv-col-suo-telecomando) |
| **Ho più schermi, o voglio registrare anche a tutto spento?** | Ti conviene il server: vai al [percorso C](#percorso-c-tutta-la-casa-con-il-server) |

Non devi scegliere per sempre: si parte dal percorso A o B e il server si aggiunge dopo, senza rifare nulla.

## 2. Che cosa serve per ogni dispositivo

| Dispositivo | Come ci arriva Palinsestra | Si fa tutto col telecomando? | Guida |
|---|---|---|---|
| Computer Windows, macOS, Linux | un comando da incollare | – | [Installare l'app](installare-app.md) |
| TV LG (webOS 22 o più recente) | la manda un computer, un telefono Android o il server, dalla rete di casa | quasi: una volta sola servono un account LG e un aiutante | [TV LG](tv-lg.md) |
| Android TV, Google TV, box Android | come sopra, oppure con l'app *Downloader* | quasi: serve un aiutante che abbia il file | [Android TV e Google TV](android-tv.md) |
| Fire TV con Fire OS | come sopra | quasi, come sopra | [Fire TV](fire-tv.md) |
| Fire TV con Vega OS (le chiavette più recenti) | **non si può**: lì le app Android non vanno | – | [che cosa resta](fire-tv.md#-prima-di-tutto-la-tua-fire-tv-va-bene) |
| Telefono o tablet Android | inquadri un codice QR | – | [Installare su TV e telefoni](installare-su-tv.md#-telefoni-e-tablet-android) |
| iPhone e iPad | solo da un Mac con Xcode | – | [come tentare](installare-app.md#-android-android-tv-e-iphone-sperimentale) |
| Kodi, VLC e altri lettori | non serve installare Palinsestra: leggono il link del server | – | [Usare il server](usare-server.md#-kodi) |

**Tutti questi dispositivi devono essere nella stessa [rete di casa](parole.md#-rete-di-casa)**: collegati allo stesso
router, non al Wi-Fi degli ospiti.

**L'aiutante** è un dispositivo con tastiera che fa il lavoro pesante al posto della TV: un computer con Palinsestra, un
telefono Android con Palinsestra, oppure il server. Serve per installare e, se vuoi, per scrivere le liste senza usare la
tastiera a schermo.

> [!IMPORTANT]
> **Da dove prendo i file per TV e telefoni?** Dalla [pagina dei download](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest):
> [quale file per quale dispositivo](installare-su-tv.md#-prima-il-file). Sul computer e per il server non c'è nessun file da cercare:
> basta il comando.

## 3. I percorsi

### Percorso A: solo il computer

1. [Installa l'app](installare-app.md) con il comando per il tuo sistema.
2. [Primi passi](primi-passi.md): aggiungi la playlist, scegli i gruppi, guarda. **Non hai una lista tua?** Parti da
   quelle di [WorldLiveTV](worldlivetv.md).
3. Quando vuoi di più: [Usare l'app](usare-app.md) e [Playlist ed editor](playlist.md).

Per una versione nuova rilancia lo stesso comando; se l'app l'hai compilata tu, [si aggiorna da sola](installare-app.md#-aggiornare).

### Percorso B: una TV, col suo telecomando

```mermaid
flowchart LR
    F["📦 Il file<br>(una volta)"] --> I["📲 L'aiutante lo manda<br>alla TV"]
    I --> L["📄 Aggiungi la lista<br>dal telefono"]
    L --> G["🛋️ Guardi<br>col telecomando"]
```

1. **Procurati il file** per la tua TV: [come](installare-su-tv.md#-prima-il-file).
2. **Installa**, seguendo la guida della tua TV. Ognuna dice quale tasto premere e che cosa compare sullo schermo:
   - [📺 TV LG](tv-lg.md)
   - [🤖 Android TV, Google TV e box](android-tv.md)
   - [🔥 Fire TV](fire-tv.md)
3. **Aggiungi la lista senza scriverla sulla TV**: la TV mostra un indirizzo e un codice di sei cifre, tu apri
   quell'indirizzo dal telefono e incolli lì il link. È spiegato in ognuna delle tre guide. **Non hai una lista tua?** Su
   Android TV, Fire TV e TV LG c'è **Aggiungi playlist › WorldLiveTV**: scegli liste e gruppi col telecomando, senza scrivere
   nulla ([come](worldlivetv.md)).
4. **Impara cinque tasti**: frecce, OK, Indietro. Bastano per tutto.

### Percorso C: tutta la casa, con il server

Fai i passi **in quest'ordine**: ognuno prepara il successivo.

```mermaid
flowchart TD
    S1["1️⃣ Installa il server<br>su un computer sempre acceso"] --> S2["2️⃣ Metti playlist e guide<br>nella pagina del server"]
    S2 --> S3["3️⃣ Collega il computer"]
    S3 --> S4["4️⃣ Installa e collega le TV"]
    S4 --> S5["5️⃣ Telefoni, Kodi, altri lettori"]
    S5 --> S6["6️⃣ Registrazioni, utenti, VPN, backup"]
```

| Passo | Che cosa fai | Guida |
|---|---|---|
| 1 | Installi il [server](parole.md#-i-pezzi-di-palinsestra) su un computer che resta sempre acceso (un NAS, un mini PC…): un comando, che la [pagina dei comandi](https://konjikinoyami1991.github.io/Palinsestra/?lang=it) ti scrive con le tue scelte. Alla fine ti scrive il suo **indirizzo** e il **token**: annotali | [Installare il server](installare-server.md) |
| 2 | Da un altro computer apri il browser e scrivi quell'indirizzo, per esempio `http://192.168.1.10:8750`. Entri col token e aggiungi **lì** playlist e guide (anche le liste di [WorldLiveTV](worldlivetv.md#con-il-server), da spuntare) | [Usare il server](usare-server.md#-playlist-e-guide) |
| 3 | Sul computer: **Aggiungi playlist › Server Palinsestra**, con il token o con un codice | [Collegare l'app](usare-server.md#️-collegare-lapp) |
| 4 | Metti Palinsestra sulle TV: lo fa il server stesso, dalla sua pagina. Poi le colleghi con un codice | [Legare tutto insieme](collegare-tutto.md#-collegare-ogni-dispositivo) |
| 5 | Ai telefoni mandi l'app con un codice QR; a Kodi e agli altri lettori dai il link del server | [Legare tutto insieme](collegare-tutto.md#-collegare-ogni-dispositivo) |
| 6 | Scegli dove registrare, chi vede che cosa e da dove passano i canali | [Usare il server](usare-server.md#️-registrare), e per un NAS i [mount point](mount-point.md) |
| 7 | Accendi il **backup**, prima che serva | [Backup e ripristino](backup.md) |

**Il passo che fa la differenza è il 2:** le liste si scrivono una volta sola, nella pagina del server, con la tastiera
del computer. Alle TV non si detta più nessun link.

## 4. Quando hai finito: la prova del nove

- [ ] Sul computer apri un canale e la guida TV mostra i programmi.
- [ ] Sulla TV apri lo stesso canale usando solo frecce, **OK** e **Indietro**.
- [ ] Aggiungi un gruppo ai preferiti dal computer: con il server, lo ritrovi sulla TV.
- [ ] Con il server: programma una registrazione breve, spegni il computer e controlla che sia partita lo stesso.
- [ ] Sai dove sono scritti il **token** del server e, per la TV LG, la data in cui premere **EXTEND**.

Qualcosa non torna? [Problemi e soluzioni](problemi.md) e la tabella dei guasti in fondo alla guida della tua TV.

## 5. Che cosa è stato provato davvero

Queste guide descrivono anche parti ancora giovani. Per non farti perdere tempo:

| | Stato |
|---|---|
| App su Windows, macOS e Linux | ✅ installata e usata su computer veri |
| Server, da solo o in Docker | ✅ provato su PC a 64 bit; ⚠️ NAS con processore ARM mai provati |
| Server su Proxmox, con il comando | ✅ creato su un Proxmox di casa; tutto il resto provato su un Proxmox VE 9.3 virtuale |
| TV LG | ✅ installata e usata su una TV vera (webOS, serie UT8000) |
| Android TV, Google TV, box, Fire TV | ⚠️ l'app si compila, ma **non è mai stata avviata su un dispositivo vero** |
| Canali [WorldLiveTV](worldlivetv.md) | ✅ elenco vero e canali che rispondono, da una rete di casa in Italia; ⚠️ dentro l'app Android mai avviati |
| **Installa su una TV** | ⚠️ provata con TV simulate e con il programma ufficiale di Google, **mai con una TV vera** |
| Telefoni Android | ⚠️ come sopra |

Se provi tu uno dei punti con ⚠️, [raccontaci com'è andata](problemi.md#chiedere-aiuto): è il modo più utile di aiutare.

---

**Avanti:** [Legare tutto insieme →](collegare-tutto.md)
