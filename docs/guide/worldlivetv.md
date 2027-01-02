<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 🧩 Canali WorldLiveTV

[← Tutte le guide](README.it.md) · [🇬🇧 English](en/worldlivetv.md)

Hai appena installato Palinsestra e non hai una lista tua? Le liste di **WorldLiveTV** sono il modo più semplice per
vedere subito qualcosa. Questa pagina parte dal programma appena installato e arriva al primo canale aperto.

> [!NOTE]
> WorldLiveTV è un progetto **indipendente**: Palinsestra non ne fa parte, non è approvata dai suoi autori e non include né
> le sue liste né il suo componente. Li attivi tu, e il componente si scarica dai suoi autori solo quando usi quelle liste.
> Quali canali puoi guardare lo decidono le emittenti: rispetta le loro condizioni, anche sul Paese da cui guardi
> ([note legali](../LEGAL_NOTES.md#italiano)).

## Che cos'è, in due righe

[WorldLiveTV](https://worldlivetv.github.io/) è un componente gratuito per il programma **Kodi**: raccoglie canali TV e
radio, italiani e non, con la guida TV. Sul suo sito gli autori scrivono che funziona «sul territorio italiano, secondo
le regole delle emittenti», che è distribuito con licenza GPL-3.0 o successiva e che non rispondono dell'uso che se ne fa.

Le sue liste hanno una particolarità. Molti canali non hanno un indirizzo vero, ma un rimando fatto così:

```text
plugin://plugin.video.wltvhelper/?play/emittente/Nome del canale
```

Vuol dire: «chiedi al componente di WorldLiveTV dov'è questo canale adesso». Un lettore normale non sa farlo.
Palinsestra sì: scarica quel componente dai suoi autori e gli fa la domanda al posto di Kodi. **Kodi non ti serve.**

Il componente è scritto nel linguaggio **Python**, quindi sul dispositivo deve esserci Python. È l'unico pezzo in più, e
quasi sempre lo sistema l'installazione di Palinsestra.

## 1. Dove funziona

| Dove guardi | Funziona? | Che cosa devi fare |
|---|---|---|
| Computer **Windows**, app compilata sul tuo computer | ✅ | niente: l'installazione ha già preparato Python |
| Computer **Linux**, app compilata sul tuo computer | ✅ | niente |
| **Windows**, **Mac**, **Linux** col [pacchetto pronto](installare-app.md#-pacchetti-pronti) | ✅ con Python | installa Python 3.10 o successivo e il suo modulo `requests`: il pacchetto non li contiene |
| **Mac**, app compilata sul tuo computer | ✅ | niente: l'installazione prepara Python dentro l'app. Se non ci riesce: [qui sotto](#sul-mac) |
| **Android TV**, **Fire TV**, telefoni e tablet **Android** | ✅ dalla versione 0.1.0 (6) dell'app | niente: Python è dentro l'app. **In prova**, vedi sotto |
| **TV LG** | ✅ dalla versione 0.8.6 dell'app | niente: Python è dentro l'app. **In prova**, vedi sotto |
| **Kodi**, **VLC** e altri lettori | solo passando dal **server** | come sopra |

**Su Android** l'app porta con sé il suo Python (per questo pesa circa 19 MB in più, circa 64 in tutto): **Aggiungi playlist › WorldLiveTV**
funziona come sul computer, anche con il solo telecomando. Il componente di WorldLiveTV non è nell'app: si scarica dai suoi
autori la prima volta, quindi serve Internet. Questa parte è stata compilata ma **mai avviata su un dispositivo vero**: se
la provi, [raccontaci com'è andata](problemi.md#chiedere-aiuto).

**Sulla TV LG** vale lo stesso: Python è nell'app, il componente si scarica la prima volta. Si parte da **Gestisci › Aggiungi una
playlist › WorldLiveTV**, col telecomando, oppure dalla pagina che si apre dal telefono, alla voce **Tipo di lista**. I canali
protetti da DRM, per esempio La7, si aprono col [modulo ufficiale della TV](tv-lg.md#-canali-protetti-drm-e-dash). Python e componente sono partiti su una TV vera; l'app completa è
stata provata solo in un browser.

## 2. Controlla che sia tutto pronto

Sul computer, apri Palinsestra e vai in **Impostazioni › Backup e controlli**. Sotto **Canali WorldLiveTV** premi
**Controlla se funzionano**.

- ✅ Se leggi **Tutto pronto per i canali WorldLiveTV**, passa al punto 3.
- Altrimenti l'app scrive che cosa manca: la soluzione è nella tabella [in fondo](#se-un-canale-non-parte).

### Sul Mac

Se hai compilato l'app sul Mac, l'installazione prepara da sola un Python con il modulo `requests`, **dentro l'app**: non tocca il resto del
Mac. Hai installato prima del 29 dicembre 2026? Rilancia il comando d'installazione, o aggiorna dall'app: lo aggiunge.

Col pacchetto pronto, o se il controllo dice ancora che manca qualcosa: serve Python 3.10 o più recente con `requests`. Apri il
[Terminale](parole.md#aprire-il-terminale) e incolla una riga alla volta, premendo **Invio** dopo ognuna:

```sh
brew install python
python3 -m pip install --break-system-packages requests
```

Se la prima risponde «command not found», manca [Homebrew](https://brew.sh/it/): lo installa il comando di Palinsestra
per il Mac, oppure la riga in cima a quella pagina. Poi chiudi e riapri Palinsestra e rifai il controllo.

<details>
<summary><b>Se hai installato a mano, senza il comando</b></summary>

| Sistema | Che cosa fare |
|---|---|
| **Linux** | `sudo apt install python3 python3-requests` |
| **Windows** | installa [Python](https://www.python.org/downloads/), poi in un terminale nuovo: `py -3 -m pip install requests` |

Se hai spostato il programma, copia accanto anche la cartella `sidecar/wltv_resolver` di Palinsestra, con gli stessi nomi
(`sidecar`, e dentro `wltv_resolver`).

</details>

## 3. Scegli le liste

**Non devi cercare nessun link.** Le liste non sono dentro Palinsestra: l'elenco lo chiede, in quel momento, il
componente di WorldLiveTV al servizio dei suoi autori, come fa dentro Kodi alla voce «Personalizza Liste».

> [!IMPORTANT]
> Il servizio di WorldLiveTV risponde **solo dall'Italia** (lo scrivono gli autori sul loro
> [sito](https://worldlivetv.github.io/)). Dall'estero l'elenco non arriva.

1. In Palinsestra premi **Aggiungi playlist**.
2. Scegli **WorldLiveTV**, la prima voce. Non la vedi? Su quel dispositivo il componente non c'è: guarda la
   [tabella qui sopra](#1-dove-funziona).
3. Aspetta l'elenco. **La prima volta può volerci un minuto**: Palinsestra sta scaricando il componente dai suoi autori.
4. **Spunta le liste** che vuoi. Dove c'è una freccia puoi aprire la lista e spuntare solo alcuni **gruppi** di canali:
   meno gruppi, elenco più leggero.
5. Premi **Aggiungi**.

✅ **Ha funzionato se** tra le playlist compare **WorldLiveTV**, con i gruppi a sinistra e i canali al centro.

**Si aggiorna da sola.** La playlist non è una copia ferma: Palinsestra la richiede a WorldLiveTV ogni 12 ore, quindi i
canali aggiunti, tolti o spostati dai suoi autori arrivano senza fare nulla.

**Cambiare le scelte dopo.** Apri il **Gestore playlist**, fai clic con il tasto destro sulla playlist **WorldLiveTV**
(su uno schermo touch: tieni premuto) e scegli **Liste e gruppi di WorldLiveTV…**. Ritrovi le spunte di prima: cambiale
e premi **Salva**. Sul server: nella sua pagina, in **Playlist**, premi **Scegli o cambia le liste di WorldLiveTV**,
cambia le spunte e premi **Salva le scelte**. Sulla TV LG: **Gestisci**, la playlist, **Liste e gruppi di WorldLiveTV**. TV e telefoni collegati al server vedono il cambio da soli.

Leggi «Il servizio di WorldLiveTV non risponde»? Controlla la connessione, che tu sia in Italia e senza VPN verso
l'estero, poi premi **Riprova**.

## 4. Apri il primo canale

Fai clic su un canale.

- **La prima volta ci vuole un po'**, anche un minuto: Palinsestra sta scaricando il componente dai suoi autori. Se leggi
  che lo sta ancora scaricando, aspetta e riprova. Succede una volta sola.
- ✅ **Ha funzionato se** parte il video. Da lì in poi i canali si aprono in pochi secondi.
- Un canale non parte e gli altri sì? Di solito dipende dal sito dell'emittente: vedi [in fondo](#se-un-canale-non-parte).

**Come si aggiorna.** Non devi fare niente: il componente controlla da solo, all'avvio e ogni 6 ore, se gli autori ne hanno
pubblicato uno nuovo e lo scarica. Se un aggiornamento non riesce, resta in uso quello di prima e riprova dopo pochi minuti.

Per vedere che versione hai, quando ha controllato e com'è andata, apri **Addon WorldLiveTV**:

| Dove | Come ci arrivi |
|---|---|
| App sul computer | pulsante **Aggiornamenti** sopra i canali, oppure **Impostazioni › Aggiornamenti** |
| App su Android | **Impostazioni › Aggiornamenti** |
| Server | **Amministrazione › Aggiornamenti**, solo per gli amministratori |
| TV LG senza server | **Gestisci › Addon WorldLiveTV**, col telecomando o dal telefono |

- **Aggiorna adesso** controlla e installa subito, senza aspettare.
- **Torna alla versione precedente** serve se dopo un aggiornamento dei canali non vanno più. La versione appena scartata
  viene messa da parte: il controllo automatico la salta finché non ne esce una più nuova. Se la rivuoi, premi **Aggiorna
  adesso**. Il pulsante c'è solo quando una versione precedente è rimasta: la prima volta non c'è ancora.

> [!NOTE]
> **Che cosa è stato provato** (29 dicembre 2026, da una rete di casa in Italia, con il componente 1.2.14). Palinsestra ha
> ricevuto l'elenco vero: 11 liste, con gli stessi gruppi che mostra Kodi 21. Di 17 canali provati, 13 hanno dato un
> indirizzo che risponde; 2 erano spenti alla fonte, 2 passano da YouTube e Twitch: da allora si aprono col
> [lettore ufficiale](usare-app.md#️-canali-su-youtube-e-twitch), ma con quei due canali non è stato riprovato.
> È stata controllata la risposta, non la riproduzione a schermo. Su Android e sul Mac questa parte non è
> ancora stata avviata su un dispositivo vero: se la provi, [raccontaci com'è andata](problemi.md#chiedere-aiuto).

## La guida TV

Arriva da sola: non devi aggiungere niente. Una lista WorldLiveTV porta con sé due guide, scaricate dai siti di chi le fa:

1. quella che usa WorldLiveTV stesso, di [epg-guide.com](https://epg-guide.com/), gratuita e rifatta ogni mattina;
2. quella per l'Italia di **Rytec**, che riempie i buchi e resta se la prima non risponde.

- **Ne avevi già scelta una?** Resta la prima: queste riempiono solo i canali vuoti. Sulla TV LG senza server, invece, le
  guide che scegli tu valgono al posto di queste.
- **Quanti canali copre**: il 1° gennaio 2027, sulla lista DTT, 67 canali su 157 hanno programmi veri, con i
  nazionali più visti (60 con la sola Rytec); 51 su 129 di Pluto TV e 15 su 112 di Rakuten TV. Restano vuoti La7 Cinema, QVC, i
  TGR regionali, Bloomberg, France 24, i canali RaiPlay, Samsung TV e quasi tutte le radio e le TV locali: per loro le guide non
  hanno niente, o solo la scritta «EPG non disponibile», che Palinsestra scarta. Meglio vuoto che sbagliato.
- epg-guide.com permette pochi scaricamenti all'ora: Palinsestra la riprende una o due volte al giorno.
- Sul server, per farne a meno: `PALINSESTRA_WLTV_GUIDE=no`.

## I loghi dei canali

Anche questi arrivano da soli, per ogni lista. Palinsestra usa il logo scritto nella lista; se manca o non si apre più prova
quello della guida TV, poi cerca l'indirizzo nella raccolta pubblica di [iptv-org](https://github.com/iptv-org/database). Se il
canale non si riconosce con certezza restano le iniziali. Il 1° gennaio 2027, nella lista DTT, hanno un logo che si apre 141
canali su 157. Le immagini le carica il tuo dispositivo dai siti che le ospitano: dentro Palinsestra non ce n'è nessuna.

Sul server, per non usare la raccolta: `PALINSESTRA_LOGOS=no`.

## Con il server

Con il [server Palinsestra](installare-server.md) i canali WorldLiveTV funzionano su **tutti** i dispositivi: TV LG,
Android TV, Fire TV, telefoni, Kodi. Python sta sul server, e agli altri arriva un canale normale.

1. **Attiva il componente sul server.** Se il server è installato con Docker, nel suo
   [terminale](parole.md#aprire-il-terminale), dalla cartella `Palinsestra`:

   ```sh
   install/server-docker.sh --worldlivetv
   ```

   Se è installato **senza Docker**: `sudo install/server-linux.sh --worldlivetv`. Se è nel **container di Proxmox**, dalla
   Shell di Proxmox, col numero del tuo container: `pct exec 100 -- /root/Palinsestra/install/server-linux.sh --worldlivetv`

   Vale anche se il server è già installato: lo aggiorna e aggiunge il componente. Gli aggiornamenti successivi lo tengono.
2. **Scegli le liste nella pagina del server.** Aprila ([come](usare-server.md)), vai in **Playlist** e premi
   **Scegli o cambia le liste di WorldLiveTV**: spunta liste e gruppi, poi **Aggiungi le liste scelte**. Nessun link da cercare.
3. **Collega i dispositivi al server**: [come, per ognuno](collegare-tutto.md#-collegare-ogni-dispositivo).

✅ **Ha funzionato se** dalla TV apri uno di quei canali e parte.

<details>
<summary><b>Docker, a mano, senza script</b></summary>

1. Genera un token a caso: `openssl rand -hex 32`
2. In `server/.env` togli il `#` davanti alle ultime due righe e completa la seconda:

   ```ini
   PALINSESTRA_WLTV_URL=http://wltv:8765
   PALINSESTRA_WLTV_TOKEN=il-token-appena-generato
   ```

3. Dalla cartella `server`:

   ```sh
   mkdir -p data-wltv
   docker compose --profile wltv up -d --build
   ```

</details>

**A mano, senza Docker e senza script**: il componente si avvia a parte e si indica al server con `PALINSESTRA_WLTV_URL` e
`PALINSESTRA_WLTV_TOKEN`. I dettagli sono nel [riferimento tecnico](../../sidecar/wltv_resolver/README.md).

## Che cosa non può fare

- **I canali protetti da DRM** si aprono con il modulo ufficiale del sistema, se il sito dà la licenza
  ([come funziona, e che cosa vuol dire il segno **DRM?**](usare-app.md#-canali-protetti-drm)). Palinsestra non aggira nessuna
  protezione.
- Alcuni canali si vedono solo dal loro Paese.
- Se un sito cambia, il canale può fermarsi finché WorldLiveTV non aggiorna il suo componente. L'aggiornamento arriva da
  solo.
- Su iPhone e in Kodi o VLC, senza il server, questi canali non si aprono. Su Android e sulla TV LG sì: è tutto dentro l'app.

## Se un canale non parte

| Messaggio | Che cosa fare |
|---|---|
| Per i canali WorldLiveTV manca un pezzo di Python ("requests") | col pacchetto pronto installa Python e `requests` ([comandi](#2-controlla-che-sia-tutto-pronto)); se hai compilato l'app, rilancia il suo comando d'installazione. Sul Mac: [Sul Mac](#sul-mac) |
| Il Python di questo computer è troppo vecchio | come sopra |
| Python 3 non trovato | come sopra, poi riapri l'app |
| Il componente WorldLiveTV non è completo, o qui manca | il programma è stato spostato senza la sua cartella `sidecar`: rilancia il comando d'installazione |
| Sul server manca il componente WorldLiveTV | aggiungilo: [Con il server](#con-il-server), passo 1 |
| Sto ancora scaricando il componente WorldLiveTV | aspetta un minuto: succede solo la prima volta |
| Dopo un aggiornamento dell'addon più canali non vanno | **Torna alla versione precedente**: [ecco dove](#4-apri-il-primo-canale) |
| Il componente WorldLiveTV non si è scaricato | controlla la connessione a Internet, poi riapri il canale |
| Questo canale trasmette solo verso il suo Paese | risulti all'estero: spegni la VPN, o usane una di quel Paese |
| Il sito del canale non ha risposto in tempo | riprova più tardi |
| Il canale WorldLiveTV non è disponibile in questo momento | prova un'altra variante, o più tardi |
| Il sito del canale ha dato una risposta che il componente WorldLiveTV non capisce | riprova tra poco; se continua, il sito è forse cambiato: riprova tra qualche giorno |
| Canale protetto da DRM | si vede nell'app (su Linux, e su Mac se non parte dentro, in una finestra a parte) e nell'app per TV LG, non nel browser dalla pagina del server: Canale 5 e La7, per esempio |
| Link WorldLiveTV non riconosciuto | aggiorna la playlist |
| Questo canale in Kodi si apre con un altro componente | Palinsestra sa aprire quelli di YouTube e Twitch, non gli altri |

---

**Avanti:** [Problemi e soluzioni →](problemi.md)
