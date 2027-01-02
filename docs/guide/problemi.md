<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 🩹 Problemi e soluzioni

[← Tutte le guide](README.it.md) · [🇬🇧 English](en/troubleshooting.md)

Cerca quello che vedi. Una parola non ti è chiara? [Le parole, spiegate](parole.md). Prima di tutto, due domande che risolvono molti casi:

1. **Capita con tutti i canali o con uno solo?** Se è uno, quasi sempre è il canale.
2. **Lo stesso link funziona in VLC?** Se no, il problema è la playlist, l'abbonamento o la connessione.

[Installazione](#installazione) · [Playlist](#playlist) · [Video e audio](#video-e-audio) · [Guida TV](#guida-tv) · [VPN](#vpn) ·
[App](#app) · [Server](#server) · [Registrazioni](#registrazioni) · [Chiedere aiuto](#chiedere-aiuto)

---

## Installazione

### GitHub dice «repository not found»

Il repository è pubblico: controlla che l'indirizzo sia scritto giusto e che la rete non blocchi GitHub. Vedi [Scaricare Palinsestra](README.it.md#️-scaricare-palinsestra).

### Windows: «Get-Command non atteso»

Il vecchio comando d'installazione valeva solo in PowerShell e nel Prompt dei comandi dava questo errore. Quello
[attuale](installare-app.md#con-un-comando) va bene in tutti e due: copialo di nuovo dalla guida.

### Windows: «l'esecuzione di script è disabilitata»

Usa il comando completo, che vale solo per quella volta:

```powershell
powershell -ExecutionPolicy Bypass -File install\app.ps1
```

### Windows: errore sui «symlink»

Lo script attiva da solo la **Modalità sviluppatore**. A mano: Win+R, `ms-settings:developers`, sposta l'interruttore.

### Windows: «Unable to find suitable Visual Studio toolchain»

In Visual Studio manca **Sviluppo di applicazioni desktop con C++**, oppure Windows aspetta un riavvio. Chiudi Visual Studio e
rilancia lo script con `-Update`: aggiunge da solo quello che manca. A mano: *Visual Studio Installer* → **Modifica** →
spunta quella voce e controlla che a destra ci siano **C++ ATL** e **Windows SDK**.

### Mac: errore su `CoreSimulator` o «xcodebuild failed to load a required plug-in»

Xcode non ha completato il primo avvio, per esempio dopo un aggiornamento. Lo script attuale se ne accorge e lo sistema da
solo; a mano: `sudo xcodebuild -runFirstLaunch`.

### «Il file scaricato non è quello atteso»

Il download si è rovinato e lo script lo ha buttato. Rilancialo. Se succede sempre, un antivirus o la rete stanno cambiando
i file.

### La compilazione si ferma

Controlla lo **spazio libero**: servono parecchi GB. Poi rilancia lo script, che riusa quello già scaricato.

A schermo lo script mostra solo i passi e, se qualcosa non riesce, le righe utili. Tutto il resto, compresi gli avvisi
innocui dei programmi che usa, è nel **registro** (`install.log`), da allegare se chiedi aiuto:

| Dove | Registro |
|---|---|
| App su Windows | `%LOCALAPPDATA%\palinsestra-build\install.log` |
| App su Linux e Mac | `~/.cache/palinsestra-build/install.log` |
| Server con Docker | `server/install.log` |
| Server senza Docker, LXC | `/var/log/palinsestra-install.log` |

## Playlist

### «File non trovato» aggiungendo una playlist

Scrivi il percorso completo **senza virgolette**: Windows le aggiunge con «Copia come percorso». Su macOS usa un link, perché
le protezioni del sistema possono impedire all'app di leggere il file.

### «Il server rifiuta le credenziali o ne mancano»

Utente o password sono cambiati o scaduti. **Gestore playlist › Panoramica › Credenziali…**

### L'app chiede le credenziali a ogni avvio

Manca il portachiavi del sistema. Su Linux installa e sblocca GNOME Keyring o KWallet, oppure attiva il servizio segreti di KeePassXC, poi riavvia l'app.

### Il Mac chiede il permesso di usare «flutter_secure_storage_service»

È il portachiavi, dove stanno le password delle tue playlist. Scrivi la password del Mac e premi **Sempre**. Dopo un aggiornamento la
richiesta torna una volta, perché per macOS l'app nuova è un altro programma. Con **Rifiuta** non si cancella niente: riavvia l'app e
scegli **Sempre**.

### Vedo i canali due volte

Hai creato una figlia e la madre è ancora accesa: [spegni la madre](playlist.md#creare-una-figlia-e-modificarla).
Altrimenti usa **Doppioni**.

### Mancano dei canali

Controlla nell'ordine: **Filtri** attivi, playlist **spenta**, scheda **Contenuto**, scheda **Nascosti**, **Regole**.

## Video e audio

### «Canale non disponibile»

- **Un canale solo**: è probabilmente fermo alla fonte. Riprova più tardi.
- **Tutti**: controlla connessione e abbonamento. Molti fornitori permettono **una connessione alla volta**: chiudi gli altri
  lettori e la multiview.
- **Tutti, su un computer senza casse né cuffie**: l'app ha bisogno di un'uscita audio.

### Un canale di WorldLiveTV non parte, o manca la voce «WorldLiveTV»

- **In «Aggiungi playlist» non c'è «WorldLiveTV»**: c'è su computer, su Android e sulla TV LG dalla versione 0.8.6. Su iPhone quei canali
  arrivano solo dal [server](worldlivetv.md#con-il-server).
- **L'elenco delle liste non compare**: serve Internet, e funziona solo dall'Italia. Sul computer guarda che cosa dice
  **Impostazioni › Backup e controlli › Canali WorldLiveTV › Controlla se funzionano**.
- **Un canale solo non parte**: può essere spento alla fonte o visibile solo da certi Paesi. Tutti i messaggi, uno per
  uno, sono nella tabella [Se un canale non parte](worldlivetv.md#se-un-canale-non-parte).

### Un canale protetto non si apre

Il motivo è scritto sotto al nome del canale:

- **«Licenza negata»**: il servizio non riconosce il tuo accesso. Controlla l'abbonamento e aggiorna la playlist.
- **«Manca il modulo … ufficiale»**: scegli Chrome, Edge o Firefox come browser predefinito. Safari non ha Widevine; in
  Firefox attiva **Impostazioni → Generale → Riproduci contenuti protetti da DRM**.
- **«Chiavi che chi trasmette non ha pubblicato»**: la playlist non è regolare e Palinsestra non la usa.
- **Il browser aspetta un clic**: premi **Avvia il video** nella pagina.

### Video nero o a scatti, ma si sente

**Impostazioni › Video › Decodifica hardware**: spegnila e cambia canale.

### Si interrompe spesso

Aumenta il **Buffer** e, se puoi, usa il cavo di rete al posto del Wi-Fi. Premi **I** per vedere che cosa succede.

### Righe "a pettine" nelle scene veloci

Sui computer: **Impostazioni › Video › Deinterlacciamento**. Su telefoni e TV la voce non c'è, perché decide il dispositivo: prova ad
accendere o spegnere **Decodifica hardware**, nella stessa sezione.

### Voci troppo basse, o audio solo da alcune casse

Premi **T** › **Uscita audio** e scegli **Stereo**, oppure **Surround 5.1** se hai le casse. Se hai acceso **Dolby e DTS al
sintoamplificatore** e non senti niente, spegnilo.

### Un riquadro non parte

Se dice che la sorgente non dà il flusso insieme agli altri, l'abbonamento ha un limite di collegamenti: chiudine uno.

### Lingua sbagliata

Premi **T**. Per una scelta fissa: **Impostazioni › Audio e sottotitoli › Lingua audio**.

## Guida TV

### La guida TV è vuota

L'app usa la guida indicata **dalla playlist**. Se non ce n'è una:

- chiedi al fornitore un link che la comprenda;
- oppure [aggiungine una a parte](playlist.md#aggiungere-una-guida-tv), dall'app o sul
  [server](usare-server.md#-playlist-e-guide).

Se l'hai aggiunta e resta vuota, riapri **Guide TV**: accanto a ogni guida c'è scritto se si è scaricata o che errore dà.

### Ce l'hanno solo alcuni canali

Gli altri non sono abbinati: **Gestore playlist › Guida**, e accetta i suggerimenti sicuri.

### Gli orari sono sbagliati

Controlla data, ora e fuso del computer. Se sono giusti, l'errore è nella guida del fornitore.

## VPN

### «Manca il componente della VPN»

Durante l'installazione Go, o qualcos'altro che serve, non si è scaricato. Rilancia il
[comando di installazione](installare-app.md): scarica solo quello che manca.

### La VPN non si collega o «non risponde»

Nella finestra della VPN premi **Prova** e leggi che cosa dice. Nell'ordine:

1. **«Nome utente o password rifiutati»?** Molti servizi vogliono credenziali **diverse da quelle del sito**, chiamate «credenziali
   di servizio». Le cambi con l'icona della **chiave**.
2. **Lo stesso file funziona nell'app ufficiale di OpenVPN o di WireGuard?** Se no, è scaduto o è sbagliato: scaricane un altro
   dal tuo servizio.
3. **La stessa chiave WireGuard è accesa altrove?** Una chiave vale per un dispositivo alla volta: creane un'altra.
4. **La rete la blocca?** Alberghi, uffici e alcuni telefoni lo fanno. Con OpenVPN prova il file **TCP** (spesso «porta 443»)
   al posto di quello UDP; WireGuard usa solo UDP.
5. **Windows ha chiesto il permesso del firewall** per `palinsestra-vpn`? Consentilo.
6. **Data e ora** del computer sono giuste?

### La VPN resta collegata, o vale per tutti i canali

Una VPN serve solo ai canali, ai gruppi e alle playlist che scegli, e si scollega mezzo minuto dopo che non serve più. Se non è così:

- **Hai scelto di farci passare tutto.** La pagina o la finestra della VPN lo scrive: **Tutti i canali passano da…**. Premi **Solo per
  ciò che scelgo io**.
- **Qualcuno sta guardando o registrando** un canale che ci passa. La pagina del server dice quale; nell'app clicca lo scudo.
- **La versione è precedente al 31 dicembre 2026.** Un difetto faceva riusare la VPN anche ad altri canali dello stesso sito, e così
  non si scollegava. Aggiorna l'app o il server.

### Il canale si vede, ma non dalla VPN

- Clic destro sul canale: **VPN** dice da dove passa adesso.
- Con **Se cade, blocca** spento, quando la VPN non funziona si usa la rete normale: lo scudo diventa rosso e lo dice.
- I canali `udp://`, `rtp://`, `rtsp://` e `rtmp://` non possono passarci.

### «Può essere un blocco per Paese»

Compare solo se hai acceso **Trova da sola la VPN giusta**, da usare per i canali che hai il diritto di vedere anche da dove sei.
La sorgente ha rifiutato il collegamento. Il resto del messaggio dice che cosa manca:

- **«Non hai una VPN di lì»**: tra quelle importate non ce n'è una di quel Paese. Se c'è, controlla **Paese** nella finestra VPN.
- **«Non so di che Paese è il canale»**: clic destro sul canale › **VPN** › la VPN giusta.
- **«Non si apre nemmeno da…»**: può essere un link scaduto, un abbonamento, o un'emittente che non
  permette le VPN: in quel caso il canale da qui non si può vedere.

Dopo una prova andata male l'app aspetta dieci minuti prima di rifarla, o riprova subito se cambi le VPN.
[Come funziona](usare-app.md#trovare-da-sola-la-vpn-giusta).

### Con la VPN un canale non si apre

- **«Non può passare dalla VPN»**: è un tipo di flusso che la VPN dell'app non porta, e hai acceso il blocco. Clic destro ›
  **VPN** › **Questo canale: rete normale**, se ti va bene.
- **Altri canali funzionano**: molte emittenti non permettono le VPN. Togli la VPN da quel canale.

### Con la VPN va a scatti

Scegli un server più vicino, poi aumenta il **Buffer**. Se la VPN del router o del computer è già accesa, non serve anche
quella dell'app.

### La VPN non parte e parla di `no_proxy`

Il computer ha una variabile d'ambiente `no_proxy` che farebbe uscire alcuni indirizzi fuori dalla VPN. Togli da lì i nomi che
non sono di casa, poi riapri l'app.

## App

### Ho dimenticato il PIN

Non si recupera. Chiudi l'app e cancella `parental.json` dalla
[cartella dei dati](usare-app.md#-dove-stanno-i-miei-dati). Perderai anche i blocchi.
Per il PIN del server: [Controllo parentale](usare-server.md#-controllo-parentale). Per quello di una TV LG senza server:
[Controllo parentale sulla TV](tv-lg.md#-controllo-parentale-sulla-tv).

### I promemoria non arrivano

Funzionano solo con l'app aperta.

### Non trovo le istantanee

Sono nella cartella **Immagini**.

## Server

### La pagina non si apre

1. È acceso? `docker compose ps` dalla cartella `server`, oppure `systemctl status palinsestra`.
2. Indirizzo e porta sono giusti? Comincia con `http://`, non `https://`.
3. Il firewall del NAS o del computer lascia passare la porta 8750 **dalla rete di casa**?
4. Che cosa dice il registro? `docker compose logs --tail 50 palinsestra` oppure `journalctl -u palinsestra -n 50`.

### La porta è già usata

Scegline un'altra: `install/server-docker.sh --port 8751`, oppure senza Docker `sudo install/server-linux.sh --port 8751`.

### Con Docker continua a riavviarsi, o parla di permessi

Le cartelle `data` e `secrets` appartengono a un altro utente. Confronta `ls -ln` con `PUID` e `PGID` in `server/.env`, poi
correggi (con i **tuoi** numeri):

```sh
sudo chown -R 1000:1000 data secrets
```

### «Token mancante o non valido»

Copia di nuovo il [token](usare-server.md#-entrare), senza spazi. Un lettore va aggiornato se hai cambiato gli indirizzi del
suo utente.

### «Il server accetta solo la rete locale»

Ti stai collegando da fuori. Usa una [VPN](usare-server.md#-fuori-casa), non aprire la porta.

### Un canale va nell'app ma non dal server

Alcuni tipi (`udp://`, `rtp://`, `rtsp://`, `rtmp://`) passano al lettore con l'indirizzo originale: deve saperli
aprire lui, e deve poterli raggiungere.

### Dopo un aggiornamento è tornata la versione di prima

Non è un errore tuo. Se la versione nuova si chiude da sola o non risponde entro dieci minuti, lo script rimette quella di
prima, con playlist e impostazioni com'erano, e scrive il motivo. Lo stesso succede se l'aggiornamento si ferma a metà, per esempio perché il disco è pieno o lo chiudi con Ctrl+C. Riprova più avanti, oppure [chiedi aiuto](#chiedere-aiuto) allegando quello che ha scritto lo script.

### «Problemi con i dati salvati»

Capita dopo un blocco improvviso o un disco pieno. Il messaggio dice che cosa era rovinato. Palinsestra ha rimesso l'ultima copia
buona, oppure ha messo da parte il file rovinato e ha ricominciato quella parte da capo: controlla playlist, preferiti e
impostazioni, perché possono mancare le ultime modifiche. La guida TV si riscarica da sola. Se succede spesso, controlla il disco.

## Registrazioni

### Nella guida dell'app non c'è «Registra»

Manca se la trasmissione è già finita, se il canale è un file o usa un tipo di flusso che non si può registrare (`udp://`,
`rtp://`, `rtsp://`, `rtmp://`).

### La registrazione programmata non è partita

Quelle dell'app partono solo se **l'app è aperta** e il computer è acceso, non sospeso. Per registrare sempre usa il
[server](usare-server.md#️-registrare).

### «Il server non accetta il token»

Per registrare serve il token di **amministrazione**, quello con cui entri nella pagina del server. Gli indirizzi degli
utenti e quello della playlist permettono solo di guardare.

### Non parte o si è fermata da sola

Leggi lo stato in **Registrazioni**, nell'app (**H**) o nella pagina del server. Le cause più comuni:

- **manca spazio**: elimina qualcosa o abbassa il minimo nelle [impostazioni](usare-server.md#️-impostazioni-generali);
- **il canale non si può registrare**: è protetto (DRM).

### «Il server non riesce a scrivere in quella cartella»

Va prima autorizzata: [con Docker](installare-server.md#registrare-e-fare-i-backup-su-unaltra-cartella) o
[senza](installare-server.md#cambiare-porta-o-cartelle).

## Chiedere aiuto

Apri una segnalazione nella scheda **Issues** del [repository](https://github.com/KonjikiNoYami1991/Palinsestra/issues). Scrivi sistema operativo, che cosa hai fatto, che cosa ti
aspettavi e che cosa è successo, con il messaggio esatto.

> [!CAUTION]
> **Prima di incollare qualcosa, togli i link delle playlist, utenti, password e token.** Coprili anche nelle schermate.
