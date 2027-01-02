<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 📺 Palinsestra su una TV LG (webOS)

[← Tutte le guide](README.it.md) · [🇬🇧 English](en/lg-tv.md)

L'app per la TV **funziona da sola** con le tue liste (link M3U, JSON o XML, oppure Xtream Codes). Se hai il
[server Palinsestra](installare-server.md) può usare quello. Pensata per webOS 22 e successivi.

> [!WARNING]
> In prova. Su una TV vera (webOS, serie UT8000) l'app è stata installata e usata fino alla versione 0.10.1, non in
> ogni parte: vedi le [note della versione](../releases/0.10.1.md#italiano). **Installa su una TV** verso una LG è stata provata solo con una TV simulata.

[Il percorso completo](percorso.md) dice a che punto sei; qui ci sono i passi, **tasto per tasto**.

## 1. Installa l'app

LG permette di installare app proprie con la **modalità sviluppatore**, gratuita. Non è una soluzione per sempre: dura
1000 ore e [va rinnovata](#-ogni-mese-rinnova-la-modalità-sviluppatore).

### Che cosa ti serve

Parole nuove? **Aiutante**, **ipk**, **indirizzo IP** e i tasti del telecomando sono spiegati in
[Le parole, spiegate](parole.md).

- La TV collegata alla **rete di casa**.
- Un **account LG da sviluppatore**, gratuito. Crealo **dal telefono o dal computer**, non dalla TV, su
  [webostv.developer.lge.com](https://webostv.developer.lge.com/): servono un indirizzo email e una password. Usa una
  password che non ti dispiace battere col telecomando.
- Un **aiutante** nella stessa rete: un computer con [Palinsestra](installare-app.md), un telefono Android con
  Palinsestra, oppure il [server](installare-server.md).
- Il **file `.ipk`**: [da dove si scarica](installare-su-tv.md#-prima-il-file).

### Sulla TV, col telecomando

1. Premi **Home** (la casetta) e apri **Apps**, il negozio di LG.
2. Vai sulla **lente**, scrivi `Developer Mode` e installa l'app con quel nome, di LG
   ([pagina ufficiale](https://webostv.developer.lge.com/develop/getting-started/developer-mode-app)).
3. Aprila. Chiede **email e password** dell'account: è l'unica cosa lunga da scrivere sulla TV. Con il puntatore del
   telecomando Magic si fa prima che con le frecce.
4. Vai su **Dev Mode Status** e premi **OK**: la TV avvisa che si riavvia. Lasciala fare.
5. Quando è di nuovo accesa riapri **Developer Mode**. Ora **Dev Mode Status** è **ON** e in alto leggi **Remain Session**,
   il tempo che resta.
6. Accendi **Key Server**. Sullo schermo ci sono l'**indirizzo IP** della TV e la **Passphrase**, sei caratteri.
   **Lascia l'app aperta.**

### Sull'aiutante

1. Apri **TV e altri dispositivi… → Installa su una TV o un telefono…** e scegli **TV LG**. Con il server: apri la sua
   pagina, sezione **Amministrazione › Installa su TV e telefoni**.
2. La prima volta premi **Scegli il file…** e indica l'`.ipk`. Resta in memoria per le volte dopo.
3. La TV **compare da sola** nell'elenco. Sceglila. Se dice che **Key Server** è spento, torna al passo 6.
4. Scrivi la **Passphrase** così com'è: maiuscole e minuscole contano.
5. Premi **Installa Palinsestra** e aspetta. Alla fine l'app si apre sulla TV.

✅ **Ha funzionato se** sulla TV compare Palinsestra, che ti chiede da dove prendere i canali.

### Di nuovo sulla TV

7. Torna in **Developer Mode** e **spegni Key Server**.
8. **Lascia acceso Dev Mode Status.** Se lo spegni, la TV toglie Palinsestra.

Palinsestra ora sta tra le app della TV, in fondo alla fila della schermata Home.

<details>
<summary><b>A mano, dal terminale del computer</b></summary>

Serve [Node.js](https://nodejs.org/). Fai sulla TV i passi da 1 a 6, poi:

```sh
npm install -g @webos-tools/cli
ares-setup-device --add tv --info "{'host':'192.168.1.50','port':'9922','username':'prisoner'}"   # IP della TV
ares-novacom --device tv --getkey          # chiede la passphrase
curl -fLO https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-tv-lg.ipk
ares-install --device tv palinsestra-tv-lg.ipk
ares-launch --device tv org.palinsestra.tv
```

Su Windows usa il **Prompt dei comandi** (PowerShell può bloccare i comandi installati con npm).

**Creare tu il file**, per provare codice più nuovo della release: nella cartella di Palinsestra lancia `node tv/webos/build.js`, poi installa l'`.ipk` che lascia in
`tv/webos/build/`. Per avere anche la [VPN](#️-vpn-sulla-tv) serve
**Go** (`go.dev/dl`) e va creato da Linux o macOS: Windows non conserva il permesso di avviare il componente, e l'ipk viene
senza.

</details>

### ⏰ Ogni mese: rinnova la modalità sviluppatore

> [!IMPORTANT]
> La modalità sviluppatore dura **1000 ore**, circa 41 giorni. Se scade, al primo riavvio
> [la TV toglie le app installate così](https://webostv.developer.lge.com/develop/getting-started/developer-mode-app), e
> a quel punto non si può più rinnovare: si ricomincia dal passo 3.

1. Con la TV collegata alla rete apri **Developer Mode**.
2. Vai su **EXTEND** e premi **OK**: **Remain Session** riparte da capo.

Metti un **promemoria sul telefono ogni 30 giorni**. Altre due cose la spengono: dieci riavvii senza rete, e
[lo stesso account usato su un'altra TV](https://www.webosbrew.org/devmode/). Per due TV servono due account. L'unica
strada senza scadenze sarebbe il negozio di LG, dove Palinsestra oggi non c'è.

### Se l'installazione va storta

| Che cosa vedi | Che cosa fare |
|---|---|
| Nel negozio non trovo **Developer Mode** | cerca il nome intero, in inglese; il negozio vuole che la TV abbia accettato le condizioni d'uso di LG |
| Non accetta email e password | sono quelle dell'account da **sviluppatore**: prova a entrare dal computer sul sito di LG |
| L'aiutante non trova la TV | stessa rete per tutti e due; poi **Non la trova? Scrivi l'indirizzo**: è quello mostrato da Developer Mode |
| Dice che **Key Server** è spento | accendilo e lascia aperta l'app Developer Mode |
| La Passphrase non va | maiuscole e minuscole contano; si scambiano facilmente `0` e `O`, `1`, `l` e `I` |
| Palinsestra è sparita dalla TV | la modalità sviluppatore è scaduta o è stata spenta: rifai i passi dal 3. Le liste vanno rimesse, a meno che non usi il server |

## 2. Aggiungi una lista

1. Scegli **Dalle mie liste**, poi **Aggiungi una playlist** → **Dal telefono o dal computer**.
2. Sul telefono, collegato alla stessa rete, apri l'indirizzo mostrato dalla TV (per esempio `http://192.168.1.50:8755`).
3. Scrivi il codice di sei cifre (solo la prima volta) e aggiungi la lista: incolla il link, che conviene avere già sul
   telefono.
4. Spunta i gruppi e i canali che vuoi, poi premi **Importa**. Finché non lo fai, non entra nulla.

✅ **Ha funzionato se** sulla TV compaiono i gruppi e i canali, senza toccare il telecomando.

Dalla stessa pagina scegli i gruppi, cambi l'ordine e metti i **numeri del digitale terrestre**, anche per regione:
[tutte le possibilità](gestire-da-un-altro-dispositivo.md). Resta raggiungibile finché l'app è aperta.

### Tutto col telecomando

Senza telefono né computer fai le stesse cose dalla voce **Gestisci**, in cima ai gruppi:

| Che cosa | Dove |
|---|---|
| Aggiungere una lista M3U o Xtream Codes | **Aggiungi una playlist**. `https://` si può omettere, e ciò che hai scritto resta se qualcosa va storto |
| Scegliere che cosa importare | si apre appena aggiunta la lista, e dopo da lista → **Scegli che cosa importare**: **OK** spunta, **→** apre i singoli canali e le altre scelte, in cima **Importa** |
| Aggiungere i canali di [WorldLiveTV](worldlivetv.md), senza nessun link | **Aggiungi una playlist** → **WorldLiveTV**: **OK** su una lista, poi *Tutta la lista* o i gruppi, e in fondo *Aggiungi le liste scelte* |
| Accendere, rinominare, spostare, togliere, cambiare link o password, indicare una guida | apri la lista |
| Mostrare e nascondere i gruppi | lista → **Gruppi e canali**: **OK** mostra o nasconde, in cima ci sono *Mostra tutti* e *Nascondi tutti* |
| Trovare un gruppo tra tanti | **↑** fino in cima e scrivi una parola: i comandi valgono per i trovati |
| Nascondere un canale, o dargli un numero | gruppo → canale → **Nascondi** o **Numero…** |
| Spostare un gruppo o un canale | **→** sul gruppo, o **OK** sul canale, poi *Sposta*: ↑ ↓ e **OK**. Per annullare, di nuovo **→** |
| Numeri del digitale terrestre, per Paese e regione | lista → **Ordine e numeri dei canali** |
| Tornare a com'era prima | lista → **Cronologia**: **OK** su una versione per vedere che cosa è cambiato, ripristinarla o darle un nome |
| Rileggere subito una lista | lista → **Aggiorna adesso** |
| Ogni quanto si aggiorna, gruppi nuovi, guida TV, User-Agent, utente e password, regole | lista → **Altre impostazioni** |
| VPN | **VPN**; per una lista, un gruppo o un canale c'è **Passa da** |
| Collegare e scollegare altri dispositivi | **Gestisci dal telefono o dal computer** |
| Scegliere che cosa fanno i tasti mentre guardi | **Tasti del telecomando** |
| Versione dell'addon WorldLiveTV, aggiornarlo, tornare alla precedente | **Addon WorldLiveTV** |
| Controllo parentale | **Controllo parentale**: un PIN, e gruppi, canali o intere playlist da bloccare |
| Passare a un server | **Usa un server Palinsestra** |

Due cose dal telecomando non si possono fare: leggere un file da una **chiavetta USB**, perché
[LG non lo permette alle app](https://forum.webostv.developer.lge.com/t/service-to-see-usb-storage/2820), e accendere la
**sincronia**, che si sceglie nell'app Palinsestra collegata. Il file di una VPN arriva dal telefono, dal computer o da un
indirizzo web.

La guida TV arriva dal link indicato nella lista. Se ne indica tante, la TV scarica solo le 6 dei paesi con più canali
visibili. Liste e guida si ricaricano a ogni avvio e, se non scegli altro, ogni 12 ore.

Le liste, password comprese, restano nella memoria dell'app sulla TV, senza cifratura. Dal telefono alla TV viaggiano in
chiaro nella rete di casa: usa una rete di cui ti fidi.

Il confronto voce per voce tra TV, telefono e computer è in
[Gestire le playlist](gestire-da-un-altro-dispositivo.md#-che-cosa-cè-su-ogni-dispositivo).

## 3. Oppure usa il server

1. Scegli **Da un server Palinsestra**. Se la TV usa già le sue liste: **Gestisci** → **Usa un server Palinsestra**.
2. Scrivi l'indirizzo del server: bastano i numeri, per esempio `192.168.1.10`.
3. La TV mostra un **codice di sei cifre**.
4. Dal telefono o dal computer apri la pagina del server, vai in **Amministrazione › Collega una TV** e scrivi il codice.

✅ **Ha funzionato se** il codice sparisce dalla TV e arrivano i canali del server.

 In *Chi la usa* puoi scegliere un utente: la TV vedrà solo i
suoi gruppi. Per cambiare indirizzo premi **OK** mentre si collega.

Con il server si può provare anche senza installare l'app: nel browser della TV apri `http://192.168.1.10:8750/tv`.

| | App da sola | Con il server |
|---|---|---|
| Liste M3U e Xtream Codes, numeri | ✅ | ✅ |
| Guida TV a griglia | da 4 ore fa (dai giorni di replay, per i canali che ce l'hanno) a 36 ore avanti | da 7 giorni fa a 14 avanti, se la guida li ha |
| Flussi che chiedono intestazioni proprie | ✅ | ✅ |
| Se una copia del canale cade, passa a un'altra | no | ✅ |
| Un solo collegamento per più schermi | no | ✅ |
| Canali WorldLiveTV | ✅ dalla 0.8.6, in prova; non quelli protetti | ✅, non quelli protetti |
| Preferiti e promemoria | ✅, di questa TV | ✅, uguali a quelli dell'app |
| VPN per i canali che scegli | ✅ | ✅ (quella del server) |
| Registrare, regole per le serie, rivedere le registrazioni | no | ✅ |
| Rivedere i programmi già andati in onda, se la lista lo permette | ✅ | ✅ |
| Film e serie Xtream Codes, con ripresa | ✅ | ✅ |
| Cercare canali, film, serie e programmi | ✅, nelle prossime 36 ore | ✅ |

Registrazioni, film e serie dipendono da che cosa permetti all'**utente** scelto, nella pagina del server. Una TV collegata
prima di questa versione guarda tutto ma non registra: ricollegala una volta con un codice nuovo.

Le registrazioni si fanno dal server o dal computer: LG [non lascia alle app](https://forum.webostv.developer.lge.com/t/webos-internal-storage-and-usb/27902)
le chiavette e i dischi USB, e una registrazione si fermerebbe appena chiudi Palinsestra.

### Preferiti, promemoria, replay, film e serie senza server

Dalla versione 0.10.1 bastano la TV e le tue liste. Le schermate sono le stesse di quando c'è il server.

- **Preferiti**: **giallo** su un canale, oppure **→** sul canale e la prima voce. Dal telefono: nella pagina di gestione apri il gruppo,
  tocca **⠿** accanto al canale e scegli **Aggiungi ai preferiti**. Il gruppo **★ Preferiti** compare sopra «Tutti i canali».
- **Promemoria**: **→** sul canale, **OK** su un programma che deve ancora cominciare, **Ricordamelo**. L'avviso arriva due minuti prima,
  **solo se in quel momento la TV è su Palinsestra**: LG [riserva gli avvisi](https://webostv.developer.lge.com/develop/guides/notifications)
  alle app di sistema, quindi ad app chiusa non può comparire niente.
- **Replay**: i programmi passati con scritto **Da rivedere**. Serve una lista che lo dichiari (`catchup` nell'M3U, archivio in Xtream Codes).
- **Film e serie**: compaiono in cima ai gruppi se hai una lista Xtream Codes. La prima volta la TV scarica il catalogo e può volerci un po';
  poi lo tiene da parte e lo aggiorna con la lista. **Continua a guardare** riprende da dove eri rimasto.

Restano sulla TV anche spegnendola e aggiornando l'app. **Se disinstalli l'app si perdono**, come le liste. Col controllo parentale
acceso, ciò che è bloccato resta bloccato anche tra film, replay e ricerca.
Replay, film e serie sono provati solo con sorgenti finte, mai con un abbonamento vero.

## 🔒 Controllo parentale sulla TV

Senza server: **Gestisci › Controllo parentale**, poi scegli un PIN da 4 a 8 cifre. Lo scrivi coi **numeri** del telecomando o, se non li
ha, con le **frecce** e **OK**.

- I gruppi per adulti si bloccano da soli e non compaiono nemmeno; puoi scegliere di vederli col lucchetto. Blocchi poi gruppi, canali e
  intere playlist da lì, oppure con **→** su un canale.
- Chi scrive il PIN sblocca per il tempo che sceglie. Riaprendo l'app è di nuovo tutto bloccato. Dopo cinque errori bisogna aspettare, e
  spegnere la TV non serve ad aggirarlo.
- Con i blocchi attivi anche **Gestisci** chiede il PIN, sulla TV e dalla pagina sul telefono. Dal telefono, nella stessa pagina,
  trovi **Controllo parentale** per bloccare e sbloccare; sbloccare lì non sblocca la TV.
- Hai già i blocchi nell'app del computer o del telefono? [Mandali alla TV](usare-app.md#-controllo-parentale) con lo stesso PIN.
- **PIN dimenticato?** Sulla TV non si può rileggere né togliere: l'unico modo è disinstallare e reinstallare l'app, e **si perdono anche
  le liste** della TV.

Col server vale [il controllo parentale del server](usare-server.md#-controllo-parentale), e il PIN è il suo. Il blocco riguarda Palinsestra:
le altre app della TV si bloccano dalle impostazioni della TV.

## 🛡️ VPN sulla TV

La TV non ha una VPN sua, ma l'app sì: ci passa **solo quello che scegli** (un canale, un gruppo, una lista, o tutto), e il
resto della TV non se ne accorge. Ti serve il file `.ovpn` o `.conf` del tuo servizio: vedi
[come procurartelo](usare-app.md#aggiungere-una-vpn).

Senza telefono né computer: **Gestisci** → **VPN** → **Aggiungi una VPN** → **Da un indirizzo web**, se il file si scarica da un
link. Altrimenti:

1. Collega il telefono o il computer alla TV (vedi [sopra](#2-aggiungi-una-lista)).
2. Nella pagina che si apre premi **VPN**, scegli il file e, se il servizio li chiede, scrivi utente e password.
3. Premi **Prova**: la TV si collega davvero e ti dice se funziona.
4. Scegli che cosa ci passa: **Passa da** nella pagina di una lista, oppure ⠿ accanto a un gruppo o a un canale. Sulla TV
   basta il tasto **giallo** su un gruppo; per un canale premi **→** e scegli **VPN…**.

La finestra dice da dove passa adesso e
perché, e in un passo scegli **questo canale**, **tutto il gruppo**, **tutta la playlist** o **più canali** (con **OK** li fai passare
o li togli, uno per uno). Accanto a ciò che passa da una VPN c'è scritto **VPN**. La VPN si scollega da sola mezzo minuto dopo che non
serve più; per chiuderla prima, **Gestisci** → **VPN** → la VPN → **Scollega subito**.

**Cerca da sola la VPN giusta** è spenta di partenza. Accendila solo per i canali che hai il diritto di vedere anche da dove
sei, per esempio con il tuo abbonamento in viaggio: se uno non si apre, la TV prova la VPN del suo Paese e se lo ricorda.

- **Preferisci WireGuard** per i canali in 4K: sul processore di una LG del 2024 arriva a circa 280 Mbit/s, OpenVPN (AES) a
  circa 50. Sono misure della sola cifratura: con il tuo servizio possono essere di meno.
- **File, chiavi e password** restano nella memoria dell'app sulla TV, senza cifratura, come quelle delle liste. Chi gestisce
  la TV dal telefono non può rileggerli.
- **Con il server** la VPN è quella del server: vedi [Usare il server](usare-server.md#️-vpn-del-server).

## 🎮 Telecomando

| Tasto | Mentre guardi | Nell'elenco |
|---|---|---|
| ↑ ↓ | canale dopo / prima | scorre |
| CH+ CH− (se la TV li passa) | canale dopo / prima | pagina su / giù |
| numeri | vai al canale | vai al canale |
| 0 da solo | torna al canale di prima | torna al canale di prima |
| OK | apre l'elenco | guarda |
| OK tenuto premuto | menù con tutte le funzioni e i loro tasti | – |
| ← | apre l'elenco (nei film: 30 secondi indietro) | gruppi |
| → | barra coi comandi: guida TV, canali, versione, preferiti, e col server registra (nei film: 30 secondi avanti) | canali; su un canale: la sua guida, con preferito, promemoria, replay, VPN e link |
| verde | guida TV | guida TV |
| giallo | aggiunge o toglie dai preferiti | lo stesso; su un gruppo, con almeno una VPN: la sua VPN |
| blu | cerca | cerca |
| CH+ CH− nei film | 10 minuti avanti / indietro | – |
| Indietro | ferma e torna all'elenco | torna al video, oppure esce |

Con il server c'è anche il **rosso**, che registra o ferma la registrazione; si registra pure da ogni programma della guida.

Fino alla 0.9.5, senza server, il giallo su un canale apriva la sua VPN: ora è nella barra (**→**), e puoi rimetterla sul giallo da **Cambia i tasti…**.

**CH+ e CH−**: LG [dichiara](https://forum.webostv.developer.lge.com/t/cannot-press-channel-up-down-to-trigger-an-event/18008)
che la TV non li passa alle app. Palinsestra li ascolta comunque, ma conta sulle frecce. Funzionano anche il puntatore e
la rotella del telecomando.

I numeri sono quelli del digitale terrestre se li hai scelti, altrimenti quelli della playlist (`tvg-chno`) o, se non ne ha
nessuno, la posizione nell'elenco. Se più canali hanno lo stesso numero vince quello del gruppo in cui sei. Quelli scelti a mano
nell'app sul computer non arrivano alla TV.

### Scegliere che cosa fanno i tasti

I tasti della colonna «Mentre guardi» li puoi cambiare, e la scelta resta su quella TV.

1. Mentre guardi un canale tieni premuto **OK**: a sinistra si apre **Funzioni e tasti**, con tutto ciò che puoi fare e il tasto che lo
   fa. Con **OK** lo esegui subito. Ci arrivi anche da **→** → **Tasti**.
2. In fondo scegli **Cambia i tasti…** (senza server è anche in **Gestisci** → **Tasti del telecomando**).
3. Scegli **Premi il tasto da cambiare…**, premilo sul telecomando e poi scegli la funzione. Se non succede niente, quel tasto la TV
   lo tiene per sé.

- **Tasti**: OK, ← e →, anche **a lungo** (tenuti premuti); ↑ ↓; i quattro colorati; Play, Pausa, Stop e quelli per andare avanti e
  indietro. LG [elenca](https://webostv.developer.lge.com/develop/guides/magic-remote) quelli che arrivano alle app: Home, volume e
  microfono no. Molti telecomandi non hanno i colorati o quelli di riproduzione.
- **Funzioni**: barra dei comandi, gruppi e canali, guida TV, canale successivo e precedente, ultimo canale visto, versione, info
  tecniche, audio e sottotitoli, timer di spegnimento, risparmio dati, VPN, link, pausa, chiudi, Gestisci,
  preferiti, programmi del canale e cerca. Con il server anche registra e registrazioni.
- **Tornare indietro**: in fondo alla pagina c'è **Ripristina i tasti di partenza**; se ci ripensi, **Rimetti i miei tasti**.
- **Indietro** e i numeri non si cambiano, e uno tra OK e le frecce deve sempre aprire la barra o il menù: così non resti mai bloccato.
- Nei film e nei replay i tasti restano quelli della tabella.

### Audio, sottotitoli e timer

Mentre guardi premi **→** (in un film **↑**) e scegli:

- **Audio e sottotitoli**: le tracce del canale. Con **OK** cambi e senti subito la differenza; **Indietro** torna al video. Il canale
  se lo ricorda. Compaiono solo le tracce che la TV riconosce: se ce n'è una sola te lo dice. Televideo e sottotitoli del digitale
  terrestre non li legge. Con le dirette HLS, LG [dichiara](https://webostv.developer.lge.com/develop/specifications/streaming-protocol-drm)
  un supporto solo parziale ai sottotitoli, pensato per i film.
- **Timer**: tra 15, 30, 60, 90 o 120 minuti, o a fine programma. Un minuto prima ti avvisa e puoi rimandare; poi il video si
  ferma e lo schermo diventa nero. **La TV resta accesa**: LG [non permette](https://forum.webostv.developer.lge.com/t/how-turn-on-and-off-the-tv-in-a-external-js-aplication/4385)
  alle app di spegnerla. Se vuoi che si spenga, usa il timer nelle impostazioni della TV.

Il **formato immagine** (4:3, zoom, a tutto schermo) si cambia dalle impostazioni **della TV**, alla voce dell'immagine: LG
[non lo lascia fare alle app](https://forum.webostv.developer.lge.com/t/video-playback-fullscreen-issue/9362).

### Risparmio dati: linee lente o a consumo

Se il video si blocca perché la linea non ce la fa, o paghi a consumo, scegli quanto può pesare l'immagine. Di partenza è spento.

- **Dove**: **Gestisci** → **Risparmio dati**; mentre guardi, **OK tenuto premuto** → **Risparmio dati**; dal telefono, in fondo alla
  pagina delle liste. Il canale in onda riparte subito con la scelta nuova.
- **Che cosa scegli**: fino a **720p**, fino a **480p**, oppure **la qualità più leggera**. Se il canale non ha niente entro quel limite,
  prende la più leggera che c'è.
- **Canali in più versioni** (HD, FHD, 4K…): si apre da sola la più leggera, ma se una versione l'hai scelta tu resta quella.
- **Liste e guide** si aggiornano da sole al massimo una volta al giorno. **Aggiorna adesso** funziona sempre.
- **Quando non può aiutare**: un canale che trasmette in una sola qualità pesa sempre uguale. Te lo dicono le **info tecniche**. Anche un
  server in casa non cambia le cose: quello che guardi lo scarica comunque dalla stessa linea.
- **Le registrazioni** restano alla qualità migliore.
- Se la TV usa un server, la scelta vale per quella TV.

Un esempio misurato su un filmato di prova con cinque qualità: un minuto pesa circa 54 MB in 1080p, 18 in 720p, 7 in 480p e 2 nella più
leggera.

### Gruppi e canali mentre guardi

Mentre guardi un canale premi **OK** (o **←**): sulla sinistra si apre l'elenco, e il video continua accanto.

1. Si apre sul **gruppo e sul canale che stai guardando**. Con **↑ ↓** scorri i canali: di ognuno vedi che cosa va in onda e a che
   punto è.
2. Con **←** passi ai **gruppi**: mentre scorri, accanto cambiano i canali. Con **→** o **OK** torni ai canali.
3. **OK** sul canale e si cambia. **Indietro**: torni al video, e non è cambiato niente.

Con liste molto lunghe tieni premuta la freccia: più la tieni, più corre.

### Guida TV

Si apre dalla voce **▦ Guida TV** in cima ai gruppi, o con **→** e **OK** mentre guardi un canale: i tasti colorati non
servono. C'è anche il
tasto **verde**, che mostra il gruppo in cui sei. Se la lista non ha una guida la TV lo dice: il link XMLTV si aggiunge
da **Gestisci**, aprendo la lista, in **Altre impostazioni**. Lì puoi anche sceglierne una **per Paese**, senza link.

| Tasto | Che cosa fa |
|---|---|
| ← → | programma prima / dopo |
| ↑ ↓ | un altro canale, alla stessa ora |
| ↑ dal primo canale | va ai pulsanti *Adesso*, *Stasera*, *− 1 giorno*, *+ 1 giorno* |
| ⏪ ⏩ | tre ore indietro / avanti |
| numeri | la selezione va su quel canale |
| OK | che cosa puoi farne: guarda, promemoria, replay e, col server, registra |
| Indietro | chiude |

### Se un canale cade o manca la rete

Se un canale che stavi guardando si ferma, non devi fare niente. L'app riprova subito, poi ogni mezzo minuto per mezz'ora, e appena torna la
rete; intanto resta un avviso sullo schermo. Aspetta da sola anche quando accendi la TV e il Wi-Fi o il server non sono ancora pronti. Se il sito
di una lista non risponde, intanto compaiono i canali delle altre. Per andare altrove basta cambiare canale.

### Canali doppi

Piazza Uno, Piazza Uno HD e la copia di riserva sono **un canale solo**, con scritto «3 versioni»: mentre guardi, premi **→** e
scegli **Versione**: la TV ricorda la tua scelta. Se una non parte, passa da sola a un'altra quando la lista dice che è di certo lo stesso
canale. Edizioni regionali e canali «+1» restano separati.

I loghi arrivano dai siti indicati nella lista e restano sulla TV per un mese. Se un sito non li dà, si vedono le iniziali del canale.

I segni che alcune liste mettono nei nomi, come Ⓖ o `[Geo-blocked]`, non si vedono: il canale ha scritto «bloccato per Paese», e
tra le sue versioni si parte da una libera.

## Info tecniche e link del canale

- **Info tecniche**: mentre guardi, **→** e poi **ⓘ Info tecniche** (nei film **↑**). Risoluzione, fotogrammi, codec e
  profilo, HDR, audio e lingua, bitrate, buffer, tipo di flusso e VPN restano sullo schermo finché non premi **Indietro**.
  Il lettore della TV non dice tutto: ciò che non si sa è «non disponibile», mai stimato.
- **Link**: mentre guardi, **→** e poi **Link**; dall'elenco, **→** sul canale e **Mostra link**, senza avviarlo. Utente,
  password e token sono coperti: **Mostra tutto** li scopre e disegna un **codice QR** da inquadrare col telefono. Il
  codice lo fa la TV, il link non va a nessun servizio. **Dove porta?** segue i rinvii del sito fino all'indirizzo finale.
- Se la TV usa un server, si vede il link del server. Quello del fornitore si vede solo con un utente che ne ha il permesso.

## 🔐 Canali protetti (DRM) e DASH

Si aprono come gli altri. I canali col segno **DRM** (**DRM?** se si scopre solo aprendoli) li decifra il modulo ufficiale della TV,
Widevine o PlayReady, con la licenza del tuo servizio: Palinsestra non aggira nulla e questi canali **non si registrano**.
La7, Canale 5 e TwentySeven sono partiti su una TV vera (webOS, serie UT8000).

- **VPN**: se il canale ne usa una, ci passano anche i pezzi del video e la licenza.
- **Col server di casa**: servono l'app dalla versione 0.9.1 e il server aggiornato. I browser concedono il DRM solo a pagine
  sicure, e un server di casa in HTTP non lo è: per questo la pagina passa dall'app sulla TV. Se apri la pagina del server
  dal browser della TV, i canali protetti restano chiusi. Provato in un browser, mai su una TV vera.
- **`udp` e `rtp` della rete di casa** (multicast): li riceve la TV, se è collegata alla rete dove arrivano. Mai provato su una TV vera.

## YouTube e Twitch

I canali di **YouTube** e **Twitch** si guardano dentro Palinsestra, col lettore ufficiale del servizio, pubblicità compresa. La prima
volta premi **OK** per accettarlo, poi partono da soli. I tasti restano quelli di sempre: frecce per cambiare canale, OK per l'elenco, Indietro.

- Il lettore non si può coprire: quando si apre la barra o l'elenco si stringe per fare posto, e quando la guida occupa tutto lo schermo si ferma.
- I suoi pulsanti, come «Salta annuncio», si premono col **puntatore** del telecomando (Magic Remote). Senza puntatore l'annuncio finisce da solo.
- **Twitch** senza server occupa una pagina sua: ↑ ↓ cambiano canale, OK o Indietro tornano all'elenco. Col server il video di Twitch, se resta fermo, si avvia col puntatore, e serve l'app per TV LG, non il browser.
- Lì non valgono la VPN, la registrazione e la scelta di audio e sottotitoli. Un canale con una VPN scelta chiede OK ogni volta.
- Se lo stesso canale c'è anche in versione aperta (stesso `tvg-id` e stesso nome), parte quella; l'altra è in «Versione».
- Dopo la versione 0.10.1 puoi anche **seguire un canale YouTube**, con la diretta e gli ultimi video: [come si fa](usare-app.md#seguire-un-canale-youtube).
- **Twitch** può metterci fino a un minuto per partire.
- **Se il video resta fermo**, un messaggio lo dice e OK lo avvia. Se non basta, o se YouTube chiede di accedere per confermare che non sei un bot,
  OK apre l'app di YouTube o di Twitch. L'accesso dentro Palinsestra non si può fare.
- **Quando non si riesce**, c'è scritto il motivo e con OK si apre l'app del servizio o il browser della TV. Succede se chi trasmette non lo permette,
  se non è in diretta, o se il link ha solo un nome (`youtube.com/@nome`, `youtube.com/c/nome`) che YouTube non lega con certezza a un canale:
  con il codice del canale (`youtube.com/channel/UC…`) funziona sempre.

Provato in un browser che imita la TV, con France 24 vero; non ancora su una TV vera.

## Che cosa non si vede

- Gli indirizzi `rtsp`, `rtmp`, `mms` e `srt`: la TV non li sa leggere. Restano nell'elenco e, se li apri, c'è scritto il motivo.
- I canali protetti con FairPlay (Apple) o con sistemi che la TV non ha, quelli con chiavi che chi trasmette non ha pubblicato, e
  quelli Smooth Streaming se sono protetti, hanno intestazioni proprie o passano da una VPN.
- Le registrazioni **senza server**: le app per TV LG non possono usare le chiavette né lavorare da chiuse.
- Un canale resta nero o muto? La TV non conosce quel formato (per esempio l'audio DTS). Non c'è ricodifica.
- Liste enormi: l'app da sola si ferma a 100.000 canali per lista.
