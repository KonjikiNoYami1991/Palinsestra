<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 📡 Usare il server

[← Tutte le guide](README.it.md) · [🇬🇧 English](en/using-the-server.md)

Il server si usa da una **pagina web**, che apri dal browser di un computer, di un telefono o di un tablet collegato alla
stessa rete di casa. Lì **guardi** canali, guida, film e registrazioni, senza installare nulla; in **Amministrazione** lo
governi. Intanto continua a servire TV, app e lettori. Nella barra in alto del browser scrivi:

`http://INDIRIZZO-DEL-SERVER:8750`

Al posto di `INDIRIZZO-DEL-SERVER` vanno i quattro numeri che lo script ha scritto alla fine dell'installazione, per
esempio `http://192.168.1.10:8750`. Non li hai più? [Come ritrovarli](parole.md#trovare-lindirizzo-ip-di-un-dispositivo).
Le parole che non conosci sono in [Le parole, spiegate](parole.md).

[Entrare](#-entrare) · [Guardare dal browser](#-guardare-dal-browser) · [Playlist e guide](#-playlist-e-guide) · [Collegare l'app](#️-collegare-lapp) ·
[Kodi](#-kodi) · [Altri lettori](#-vlc-e-altri-lettori) · [Utenti](#-utenti) · [Controllo parentale](#-controllo-parentale) · [Registrare](#️-registrare) ·
[Impostazioni](#️-impostazioni-generali) · [Aggiornamenti](#-aggiornamenti) · [Backup](#-backup) · [Fuori casa](#-fuori-casa)

---

## 🔑 Entrare

![La pagina d'accesso del server](immagini/server-accesso.png)

Serve il **token di amministrazione**: una riga lunga di lettere e numeri, scritta alla fine dell'installazione.
Copiala e incollala nella casella, senza spazi prima o dopo.

✅ **Ha funzionato se** compare l'elenco dei canali. La prima volta è vuoto: apri **Amministrazione** nel menù, dove trovi
**Playlist**, **Guide EPG**, **Utenti** e tutto il resto. La casella **Cerca un'impostazione** porta dritto alla voce giusta.

Per rileggere il token, nel terminale del server:

| Installazione | Comando |
|---|---|
| Docker | `cat server/data/server-token` |
| Senza Docker | `sudo cat /var/lib/palinsestra/server-token` |

È una password: chi ce l'ha controlla il server. Ai lettori ne arriva **un altro**, che permette solo di guardare ed è già
dentro gli indirizzi che copi.

## 🍿 Guardare dal browser

![La pagina per guardare](immagini/server-guardare.png)

Scegli un gruppo, poi un canale: il video parte accanto all'elenco. Nel menù ci sono anche **Guida TV**, **Film** e **Serie**
(se le tue liste li hanno) e **Registrazioni**. La ricerca in alto trova canali, programmi e film insieme.

- **Mentre guardi**: preferiti, registrazione, replay dall'inizio, schermo intero, riquadro sopra alle altre finestre. Se apri un'altra
  sezione il video resta in un angolo.
- **Timer di spegnimento** (la luna nella barra del video): tra 15, 30, 60, 90 o 120 minuti, o a fine programma se c'è la guida. Un
  minuto prima avvisa, con **Rimanda di 15 min** e **Annulla**, poi abbassa il volume piano piano e ferma il video.
- **Formato immagine** (il rettangolo con le frecce): automatico, 16:9, 4:3, riempi, allarga. Ricaricando la pagina torna automatico.
  Sui canali di YouTube e Twitch non c'è: lì l'immagine è del loro lettore.
- **Informazioni tecniche**, sotto al video (sul telefono **Informazioni**, fra i pulsanti): risoluzione, fotogrammi, codec, HDR, audio,
  bitrate, buffer, VPN, e se il server sta convertendo.
- **Con la tastiera**: frecce su e giù per cambiare canale, spazio per la pausa, **F** per lo schermo intero, **M** per il muto,
  **R** per il formato immagine, **I** per le informazioni tecniche.
- **Su un altro dispositivo** non serve il token: apri la pagina e scrivi il codice che mostra in **Amministrazione › Collega una
  TV**. Oppure manda a ogni [utente](#-utenti) **il suo indirizzo per guardare dal browser**: vede solo ciò che gli permetti, e niente
  amministrazione.

**Se il browser non conosce il formato** (Dolby, HEVC, MPEG-2 dei canali più vecchi, molti film MKV) ci pensa il server, che lo
converte al volo. L'audio non pesa quasi nulla. Il video invece impegna il processore, quindi se ne convertono al massimo due alla
volta: il numero si cambia in **Amministrazione › Impostazioni**. TV, app e lettori ricevono sempre il flusso originale.

**Che cosa non va nel browser**: i canali protetti da DRM (i browser li sbloccano solo nelle pagine
HTTPS, e il server di casa è in HTTP) e gli indirizzi `udp://` o `rtsp://`. Restano
nell'elenco, con scritto il motivo: guardali con [l'app](#️-collegare-lapp) o, quelli protetti, con l'[app per TV LG](tv-lg.md). I canali protetti hanno il segno
**DRM** accanto al nome, o **DRM?** se si scopre solo aprendoli ([che cosa vuol dire](usare-app.md#-canali-protetti-drm)).

**Da dove arriva ogni canale** lo dice un segno: **YouTube** o **Twitch** se si guarda col loro lettore e, se hai più di una playlist,
il nome di quella da cui viene. È lo stesso nell'app e sulla TV.

**I canali di YouTube** si guardano nella pagina col lettore ufficiale di YouTube, pubblicità compresa: la prima volta te lo chiede. Se
chi trasmette non lo permette, o se il link ha solo un nome (`youtube.com/@nome` o `youtube.com/c/nome`) che YouTube non lega con certezza
a un canale, trovi **Apri su YouTube**.
Un link con il codice del canale (`youtube.com/channel/UC…`) si apre sempre nella pagina. **Twitch** si lascia mostrare solo nelle
pagine HTTPS: col server di casa in HTTP si apre in una scheda a parte. In `/admin` puoi anche aggiungere un
[canale YouTube](usare-app.md#seguire-un-canale-youtube), con la diretta e gli ultimi video.

## 📥 Playlist e guide

![Le playlist sul server](immagini/server-playlist.png)

1. In **Playlist** scegli il tipo di lista (link, Xtream Codes, FTP o WebDAV, file), scrivi il
   [link](parole.md#-canali-e-liste) o l'accesso e premi **Aggiungi playlist**.
   Si apre l'elenco di gruppi e canali: [scegli che cosa importare](#scegliere-che-cosa-importare). Per prendere tutto senza
   scegliere, togli prima la spunta a **Scegli gruppi e canali prima di importare**.
2. Se la playlist non ha una guida, aggiungine una in **Guide EPG** (formato XMLTV, anche `.gz` e `.xz`).
   Senza un link, apri **Scegli una guida per Paese** ([come funziona](playlist.md#aggiungere-una-guida-tv)).
3. **Non hai una lista, o vuoi anche i canali di WorldLiveTV?** Sotto c'è **Scegli o cambia le liste di WorldLiveTV**:
   spunti liste e gruppi, senza link. Serve il suo componente sul server: [come attivarlo](worldlivetv.md#con-il-server).

✅ **Ha funzionato se** la playlist compare nell'elenco con i suoi canali. La prima lettura di una lista grande può
richiedere qualche minuto.

Per usare un **file**, copialo prima nella cartella `playlists` dentro quella dei dati (`server/data/playlists`, oppure
`/var/lib/palinsestra/playlists`): per sicurezza il server legge solo da lì.

### Scegliere che cosa importare

Come nell'app: finché non premi **Importa** non entra nessun canale.

- Spunta gruppi interi, oppure apri un gruppo con **▸** e spunta i singoli canali.
- **Cerca** tra i gruppi o tra i canali, poi **Solo questi**, **Aggiungi questi** o **Togli questi**.
- **Salta i canali già presenti** lascia fuori quelli che hai già da un'altra playlist.
- Per molti di fila: spunta il primo, poi Maiusc+clic sull'ultimo. Dal telefono, **⋯** accanto all'ultimo.
- In fondo decidi se importare da soli i gruppi che la lista aggiungerà in futuro.

**Non importare** toglie la playlist. Se chiudi la pagina a metà, la playlist resta **in attesa**: riprendi da **Scegli che cosa
importare**. Per cambiare idea più avanti premi **Gruppi e canali** accanto alla playlist.

Il server si collega alla sorgente **una volta sola** per canale: se tre TV guardano lo stesso, il fornitore vede una
connessione. Se una variante cade passa a un'altra dello stesso canale, senza che il lettore se ne accorga.

In **Altri lettori: Kodi, VLC…** trovi i due link da dare ai lettori:

![Gli indirizzi per i lettori](immagini/server-indirizzi.png)

> [!WARNING]
> Anche questi link sono riservati: chi li ha può guardare i tuoi canali.

### Togliere i doppioni

**Amministrazione › Doppioni** elenca i canali ripetuti fra le tue playlist. Quelli **certi** si nascondono in blocco con **Nascondi
tutti i certi**; gli altri, come i nomi simili, le edizioni regionali e i **+1**, si guardano uno per uno: **Nascondi** se sono lo
stesso, **Tieni separati** se non lo sono. Le playlist originali non cambiano: con **Annulla**, o da **Voci nascoste**, torna tutto.

### Unire le playlist in una sola

In **Amministrazione › Playlist derivate** crei una **figlia**: una copia di una o più playlist, le **madri**, che continua ad
aggiornarsi. Per ogni madre scegli che cosa fare dei canali nuovi: includerli, ignorarli o approvarli tu. Le madri di solito si
spengono, altrimenti vedresti i canali due volte: aggiornano la figlia anche da spente. Se poi elimini una madre, i suoi canali
restano nella figlia come copie ferme. Per cambiare i singoli canali serve ancora l'[editor dell'app](playlist.md#creare-una-figlia-e-modificarla),
che lavora sulle playlist dell'app e non su quelle del server.

### Il link di un canale solo

In **Canali e link** cerca il canale e premi **Link**. Per ogni versione trovi due indirizzi da copiare:

- **Link del server**: va bene per qualunque lettore di casa;
- **Link originale**: quello del fornitore, scritto nella tua playlist.

Utente, password e token sono coperti da `***` finché non premi **Mostra tutto**. **Copia** prende sempre il link intero.

### Gruppi, ordine e numeri

**Gruppi e ordine dei canali** apre la stessa pagina che gestisce le TV: nascondi i gruppi che non guardi, trascina per
cambiare l'ordine, metti i [numeri del televisore](gestire-da-un-altro-dispositivo.md#numeri-della-tv-lcn). Vale per tutti quelli
che usano il server.

## 🔄 Tenere uguali le TV e gli altri dispositivi

Hai Palinsestra con le **sue** playlist su una TV LG, un box Android, un telefono o un altro computer? Il server può tenerle uguali
alle proprie. È sempre acceso, quindi la modifica arriva anche a chi in quel momento è spento, appena riapre Palinsestra.

![I dispositivi associati](immagini/server-dispositivi.png)

1. Sul dispositivo fatti mostrare il codice: sulla TV LG **Gestisci dal telefono o dal computer**, altrove **Impostazioni ›
   Altri dispositivi › Collega un dispositivo**.
2. Sulla pagina del server, in **Dispositivi associati**, premi **Cerca in rete** e poi **Scegli**.
3. Scrivi il codice e premi **Associa**.

✅ **Ha funzionato se** il dispositivo compare tra quelli associati e le sue playlist sono uguali a quelle del server.

La prima volta le playlist si uniscono, senza doppioni e senza cancellare nulla. Poi ogni modifica viaggia nei due sensi. Se la
stessa cosa cambia da tutt'e due le parti, vale quella del server.

- **Gruppi e ordine li decide lui**: a quel dispositivo arrivano le liste, ma gruppi nascosti, ordine e liste spente restano i suoi.
- **Non tenere uguali**: resta associato, ma non riceve e non manda più nulla.
- Una playlist tolta da una parte non sparisce dall'altra: la pagina ti chiede che cosa fare.
- Restano fuori i file, le playlist derivate e i preferiti.

> [!NOTE]
> Non serve ai dispositivi che guardano già [dal server](#️-collegare-lapp): vedrebbero ogni canale due volte.

> [!WARNING]
> Al dispositivo arrivano anche indirizzi e password delle playlist, senza cifratura: fallo solo nella rete di casa. Chi lo usa vede
> tutto, anche i gruppi che hai nascosto a [un utente](#-utenti).

Non lo trova? Apri la pagina con l'indirizzo IP del server, non con un nome, oppure scrivi a mano quello mostrato col codice.

## 🖥️ Collegare l'app

1. Nell'app: **Aggiungi playlist › Server Palinsestra**.
2. Scrivi l'indirizzo (per esempio `192.168.1.10`; se la porta è 8750 puoi ometterla) e il token.

✅ **Ha funzionato se** nell'app compaiono i canali del server.

**Senza token, con un codice.** Comodo su Android TV, Fire TV e telefoni: scrivi solo l'indirizzo e scegli **Collega con un
codice**. L'app mostra sei cifre, che scrivi nella pagina del server, in **Amministrazione › Collega una TV**, scegliendo se vuoi un utente.
L'app riceve il permesso di guardare e di registrare, mai il token di amministrazione.

![Il collegamento dell'app al server](immagini/collega-server.png)

Va bene il token di amministrazione, che l'app usa una volta e **non conserva**: le resta solo il permesso di guardare e di
[registrare](#dalla-guida-dellapp). Puoi anche incollare l'indirizzo completo
della playlist, per esempio quello di [un utente](#-utenti). I canali si aggiornano ogni ora.

Da quel momento l'app ha tutto ciò che offre il server: canali e guida, [replay](usare-app.md#️-guida-tv-e-promemoria),
[film e serie](usare-app.md#-film-e-serie) delle sue liste Xtream Codes, registrazioni e regole. Preferiti, promemoria e film visti sono
[gli stessi su tutti i dispositivi](usare-app.md#preferiti-e-promemoria-su-più-dispositivi).

## 📺 Kodi

Serve il componente gratuito **PVR IPTV Simple Client**. I nomi dei menù possono cambiare un po' con la versione; qui è
Kodi 20 o successivo, in inglese.

1. **Settings › Add-ons › Install from repository › PVR clients › PVR IPTV Simple Client**, poi **Install**.
2. Apri **Configure**, poi **Add add-on configuration**.
3. In **General**: *Location* → **Remote path**; in *M3U play list URL* il link di **Copia playlist**.
4. In **EPG**: *Location* → **Remote path**; in *XMLTV URL* il link di **Copia guida**.
5. Conferma e riavvia Kodi.

✅ **Ha funzionato se** i canali sono nella sezione **TV** di Kodi.

Scrivere quei link con il telecomando è una penitenza: conviene l'app **Kore** o **Yatse** sul telefono, che incolla il
testo.

<sub>Fonte: [pagina del componente sul wiki di Kodi](https://kodi.wiki/view/Add-on:PVR_IPTV_Simple_Client).</sub>

## 📱 VLC e altri lettori

- **VLC**: **Media › Apri flusso di rete** e incolla il link della playlist. VLC non mostra la guida TV.
- **Altri lettori** su telefono, tablet e TV: cerca "aggiungi playlist M3U da URL" e, per la guida, "URL EPG" o "XMLTV".

## 👥 Utenti

![Le preferenze di un utente](immagini/server-utenti.png)

Facoltativi. In **Utenti › Aggiungi un utente** scrivi un nome e ottieni **indirizzi suoi**, da mettere sui suoi
dispositivi. Per ognuno scegli:

- i **gruppi da nascondere**;
- se **vede il link originale dei canali**: spento all'inizio, perché può contenere le credenziali del tuo abbonamento. Senza,
  sui suoi dispositivi compare il link del server. Lo stesso vale per chi usa l'indirizzo comune;
- se **vede le registrazioni**, se può **registrare** e se vede **film e serie**. Gli utenti a cui avevi già nascosto dei gruppi
  partono senza film e senza registrare: decidi tu se accenderli.

**Cambia i suoi indirizzi** rende inutili quelli vecchi: comodo se un link è finito nelle mani sbagliate o hai perso un
telefono.

> [!NOTE]
> Nascondere un gruppo non lo chiude a chiave: chi conosce l'indirizzo comune vede tutto. A chi deve vedere meno dai solo il suo,
> e per chiudere a chiave usa il [controllo parentale](#-controllo-parentale). Questi utenti sono anche separati da quelli dell'app.

## 🔒 Controllo parentale

**Amministrazione › Controllo parentale.** Ciò che blocchi chiede un **PIN** su TV, browser, app e ogni altro lettore collegato a
questo server: è il server che non manda il canale, quindi conoscerne l'indirizzo non basta. All'inizio è spento e non blocca niente.

1. Scegli un PIN da 4 a 8 cifre, ripetilo e accendi il controllo parentale. I **gruppi per adulti** si bloccano da soli: si
   riconoscono dal nome, e puoi aggiungere altre parole.
2. In **Cerca un canale, un gruppo o una playlist da bloccare** trova quello che vuoi e bloccalo. Più sotto c'è l'elenco di ciò
   che è bloccato adesso.
3. I gruppi per adulti non compaiono nemmeno, finché non si scrive il PIN. Per vederli nell'elenco col lucchetto togli la spunta alla
   voce apposta. Tutto il resto che blocchi si vede sempre, col lucchetto.

✅ **Ha funzionato se** sulla TV o nel browser, aprendo un canale bloccato, ti viene chiesto il PIN. Sulla TV lo scrivi col
telecomando, coi numeri o con le frecce.

- Chi scrive il PIN sblocca per il tempo che sceglie, e solo su quel dispositivo. Dopo diversi errori bisogna aspettare.
- Anche dalla TV LG e dalla pagina per guardare puoi bloccare un canale o un gruppo mentre guardi, col PIN.
- Kodi, VLC e gli altri lettori non possono chiedere il PIN: lì ciò che è bloccato non si apre. In **Utenti senza blocchi**
  scegli per chi il controllo non vale; dai il loro indirizzo solo a chi può vedere tutto.
- **PIN dimenticato?** Non si può rileggere. Sul computer del server cancella il file `parental.json` nella cartella dei dati e
  riavvia: il controllo si spegne, con tutti i suoi blocchi. Il resto non cambia. Installato con lo script o su Proxmox (dentro il
  container): `rm /var/lib/palinsestra/parental.json && systemctl restart palinsestra`. Con Docker, dalla cartella `server`:
  `rm data/parental.json && docker compose restart`.

**Usi già il controllo parentale nell'app?** Nelle sue impostazioni premi **Blocca anche lì…**: il server riceve lo stesso PIN e gli
stessi blocchi. Aprendo dall'app un canale bloccato dal server ti viene chiesto il PIN del server; se è uguale a quello dell'app lo
scrivi una volta sola. I canali per adulti nascosti dal server all'app non arrivano proprio: dalle l'indirizzo di un *utente senza
blocchi*, oppure mostrali col lucchetto.

Chi ha il token di amministrazione cambia o spegne i blocchi solo col PIN, ma chi può aprire il computer del server può cancellare
quel file. Chi ha in mano un dispositivo può sempre togliere l'app o aprire altrove la playlist originale. I dispositivi a cui il server
tiene uguali le playlist ricevono gli indirizzi veri: lì vale il [controllo parentale dell'app](usare-app.md#-controllo-parentale).

## ⏺️ Registrare

![L'elenco delle registrazioni](immagini/server-registrazioni.png)

Con le caselle ne scegli più d'una e poi le elimini, le fermi o le annulli insieme. **Seleziona tutto** lascia fuori quelle in
corso e in programma: quelle le spunti tu. Le stesse caselle ci sono nell'elenco delle **Playlist** e delle **Guide EPG**.

In **Registrazioni › Registra un canale**:

1. scegli il **canale**;
2. lascia vuoto il **titolo** per prenderlo dalla guida;
3. lascia vuoto l'**inizio** per partire subito, oppure scegli giorno e ora;
4. scrivi la **durata**, al massimo 24 ore. Ai [margini](#minuti-in-più-prima-e-dopo) pensa il server.

✅ **Ha funzionato se** la registrazione compare nell'elenco, in corso o in programma.

Nell'elenco leggi anche come sta andando il flusso: velocità, interruzioni e secondi persi. **Pausa** e **Riprendi**
lasciano fuori dal file un tratto che non ti interessa.

### Dalla guida dell'app

Nell'app collegata al server premi **G**, scegli una trasmissione e premi **Registra**. Se è già in onda, parte da quel
momento. Se hai collegato l'app con un link già pronto, la prima volta serve il **token di amministrazione**: non viene
conservato, resta solo il permesso di registrare, nel portachiavi. **Registra sempre** crea la regola per tutte le puntate.

In **Registrazioni** (tasto **H**) c'è la parte del server: guardi quelle finite, metti in pausa o fermi quelle in corso, elimini, e
crei, cambi, accendi o spegni le regole. Il pulsante **Registra** mentre guardi un canale del server fa registrare lui.

Dalla stessa scheda puoi annullarla, o fermarla tenendo la parte già registrata.

### Le serie: regole automatiche

In **Nuova regola** scrivi un titolo e, se vuoi, limitalo a un canale, ad alcuni giorni o a una fascia oraria. Il server
registra da solo ogni nuova puntata trovata nei prossimi 7 giorni e salta le repliche. Prima di salvare puoi vedere che cosa
registrerebbe; con **Da conservare** elimina da solo le più vecchie. Con **Modifica** cambi una regola già salvata.

In **Opzioni avanzate** ci sono più canali e gruppi, espressioni regolari, filtri, cartella e nome dei file per regola,
la scelta quando il fornitore dà un solo collegamento, e l'esportazione su file: tutto spiegato in
[Registrazioni automatiche](registrazioni-automatiche.md). I canali protetti (DRM) si registrano solo se ce n'è una versione libera: altrimenti lo leggi subito.

### Minuti in più prima e dopo

I programmi cominciano prima o finiscono tardi: per questo ogni registrazione parte **2 minuti prima** e finisce
**10 minuti dopo**. I due valori si cambiano in [Impostazioni generali](#️-impostazioni-generali) (0 = nessun margine) e
valgono per le registrazioni che aggiungi da quel momento.

Se registri **due programmi di fila sullo stesso canale**, i margini si sovrappongono ma non si perde niente: hai due file
interi, e il server si collega alla sorgente una volta sola. Su **canali diversi** servono per qualche minuto due
collegamenti: se il tuo abbonamento ne permette uno solo, metti i margini a 0.

### Dove finiscono

Le registrazioni finite si scaricano dalla pagina del server e compaiono in ogni lettore nel gruppo **«Registrazioni»**. I file si chiamano
così:

```text
2026.12.22-20.30.05.123-Piazza Uno-Telegiornale.ts
└──data──┘ └───ora────┘ └canale──┘ └programma─┘
```

**Se qualcosa non va te lo dice lui**: spazio che non basterà per quello che hai in programma, una registrazione fallita, venuta
male o a rischio, una playlist o una guida che non vanno. Lo leggi in cima alla **Panoramica** dell'amministrazione e, sotto
**Da sapere**, nelle registrazioni della pagina per guardare, della TV e dell'app; le cose urgenti compaiono anche da sole, una
volta. **Ho visto** toglie quelle già passate. Niente e-mail e niente servizi esterni.

Registra solo quello che la legge e il tuo contratto ti permettono, per uso personale: le registrazioni non vanno pubblicate né
condivise fuori casa.

**Lo spazio è sotto controllo.** Se resta meno di 5 GB liberi (si può cambiare) il server non comincia, e se sta
registrando si ferma **tenendo il file**. Una registrazione programmata aspetta che si liberi spazio.

Se il canale cade o il server si riavvia, riprende da solo nello stesso file. La parte persa nel frattempo manca, e
l'elenco dice quanta. Vale anche per il disco: se un NAS sparisce per un momento, la registrazione prosegue appena torna.

I canali con **audio e video separati** (i principali, di solito) finiscono in un file solo, con dentro tutte le lingue e
l'audiodescrizione: l'audio si sceglie nel lettore.

**Il canale c'è in più playlist?** Si registra sempre dalla versione non protetta, anche se hai premuto «Registra» su quella protetta o
se è una regola a sceglierla. Una versione «DRM?» si usa solo se non ce n'è una libera, oppure se quella libera non si apre. Nell'elenco
leggi da quale playlist viene. Contano come lo stesso canale quelli con lo stesso nome (Rai 1, RAI 1 HD) e `tvg-id` e Paese che non si
contraddicono: edizioni regionali e +1 restano separati. Chi ha gruppi nascosti usa solo le versioni che vede.

**Non si possono registrare** i canali protetti (DRM). Quelli cifrati in modo semplice (AES-128), con la chiave data a
qualunque lettore insieme al flusso, si registrano come gli altri. Il server dà un'occhiata al canale quando programmi e di
nuovo dieci minuti prima dell'inizio, se in quel momento non c'è altro aperto: se non si può registrare te lo dice subito, se è
solo spento lo scrive accanto alla registrazione e all'ora giusta riprova. Quelle andate male stanno a parte, in **Non riuscite**. Registra solo quello che la legge e il tuo contratto ti permettono.

## ⚙️ Impostazioni generali

![Le impostazioni generali](immagini/server-impostazioni.png)

Valgono per tutti e **subito**, senza riavviare. Svuotando un campo si torna al valore di partenza.

Prima di cambiare la **cartella delle registrazioni** il server deve poterci scrivere:
[con Docker](installare-server.md#registrare-e-fare-i-backup-su-unaltra-cartella) va collegata al container,
[senza Docker](installare-server.md#cambiare-porta-o-cartelle) va autorizzata. Quelle già fatte restano
dove sono e continuano a comparire.

## 🛡️ VPN del server

I canali arrivano a tutti dal server, quindi è lui che può farli passare da una VPN. Funziona come
[nell'app](usare-app.md#️-vpn): OpenVPN o WireGuard, solo per ciò che scegli, e si collega e scollega da sola. Docker e lo script
d'installazione preparano tutto; non servono permessi speciali per il contenitore.

1. Nella pagina del server, alla voce **VPN**, scegli il file `.ovpn` o `.conf` e, se servono, scrivi utente e password.
2. Premi **Prova**.
3. In **Scegli canali, gruppi o playlist** cerca, spunta tutto ciò che vuoi (anche con più ricerche) e premi **Salva la scelta**.
   Finché non scegli, la VPN non vale per nulla.

✅ **Ha funzionato se** apri uno di quei canali e in cima alla pagina **VPN** leggi quale VPN è collegata e per quale canale.

In cima leggi sempre **quale VPN è collegata e per quale canale**; sotto ognuna, per che cosa vale. Si scollega da sola mezzo
minuto dopo che nessuno guarda più un canale che ci passa. **Scollega subito** la chiude adesso, ma se qualcuno sta guardando da lì
si ricollega: in quel caso togli il canale dall'elenco o spegni le VPN.

**Ci passano tutti i canali?** Se c'è l'avviso **Tutti i canali passano da…**, premi **Solo per ciò che scelgo io**. Le scelte che
hai già fatto restano. Farci passare tutto si può ancora, in **Avanzate**.

Il modo più comodo è però **da dove guardi**, senza entrare nell'amministrazione:

| Dove | Come |
|---|---|
| Browser | clic destro su un canale o su un gruppo, oppure il pulsante **VPN** sotto il video |
| TV | col tasto **giallo** su un gruppo; su un canale **→**, poi **VPN**; oppure **VPN** nella barra sul video |
| App | clic destro (o pressione lunga) su un canale o un gruppo, poi **VPN del server…** |

In un passo scegli **questo canale**, **tutto il gruppo**, **tutta la playlist** o **più canali** insieme, e leggi da dove passa
adesso e perché. Accanto ai canali e ai gruppi che passano da una VPN c'è scritto **VPN**. La scelta vale per tutti quelli che
guardano, quindi un utente con i suoi limiti non può cambiarla.

**Trova da sola la VPN giusta** è spenta di partenza. Accendila solo per i canali che hai il diritto di vedere anche da dove
sei: se uno non si apre, il server prova la VPN del suo Paese e se lo ricorda. Le registrazioni seguono le stesse scelte.

Le configurazioni stanno in un file leggibile solo dal server (`vpn-keys.json`), fuori dai backup: dopo un ripristino vanno
importate di nuovo.

## 🔄 Aggiornamenti

**Amministrazione › Aggiornamenti** mostra la versione installata, dice se ce n'è una nuova con l'elenco delle modifiche
e, dove può, la installa con **Aggiorna adesso**. Con Docker mostra il comando da copiare. Ogni quante ore controllare
(di norma 6; 0 = mai) si sceglie in **Impostazioni**. I dettagli: [Aggiornare](installare-server.md#-aggiornare).

Se il server ha il componente WorldLiveTV, qui sotto c'è anche la versione del suo addon, con **Aggiorna adesso** e **Torna
alla versione precedente**: [come funziona](worldlivetv.md).

## 💾 Backup

Il server copia da solo il suo archivio ogni 24 ore e tiene le ultime 7 copie. **Fai un backup adesso** ne crea una al
volo. Le copie stanno in `backups`, dentro la cartella dei dati: tienine qualcuna anche su un altro disco.

> [!IMPORTANT]
> Queste copie **non bastano** se si rompe il disco: stanno lì accanto, e non contengono registrazioni, utenti, impostazioni, token e
> credenziali delle playlist. Per salvare proprio tutto: **[Backup e ripristino](backup.md)**, con Proxmox, con Docker e senza.

<details>
<summary><b>Ripristinare un backup</b></summary>

`DATI` è `server/data` con Docker, `/var/lib/palinsestra` senza.

1. Ferma il server: `docker compose stop` (da `server`) oppure `systemctl stop palinsestra`.
2. Metti da parte il file `DATI/db/library.db`, per sicurezza.
3. Copia al suo posto `DATI/backups/library-….db`, chiamandolo `library.db`.
4. Se ci sono, togli `library.db-wal` e `library.db-shm` dalla cartella `DATI/db`.
5. Senza Docker: `chown palinsestra: /var/lib/palinsestra/db/library.db`
6. Riavvia: `docker compose start` oppure `systemctl start palinsestra`.

</details>

## 🌍 Fuori casa

**Usa una VPN**, come WireGuard (spesso già nel router) o [Tailscale](https://tailscale.com/). Il dispositivo si comporta
come se fosse in casa e non devi aprire la porta del server.

Chi ha già un reverse proxy con HTTPS trova i dettagli nel
[riferimento tecnico](../../server/README.it.md#sicurezza).

---

**Avanti:** [Canali WorldLiveTV →](worldlivetv.md) · [Problemi e soluzioni →](problemi.md)
