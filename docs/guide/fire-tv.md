<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 🔥 Palinsestra su Fire TV, passo per passo

[← Tutte le guide](README.it.md) · [🇬🇧 English](en/fire-tv.md) · [Il percorso completo](percorso.md)

Una Fire TV ha solo il telecomando: niente tastiera, niente mouse. Questa guida è scritta per quello. Ogni passo dice
**quale tasto premere** e **che cosa compare**, e il lavoro pesante lo fa un altro dispositivo.

> [!WARNING]
> **Mai provata su una Fire TV vera.** L'app per Android si compila e l'installazione dalla rete è stata provata con TV
> simulate, ma nessuno l'ha ancora avviata su una Fire TV. I nomi dei menù vengono dalla documentazione di Amazon e possono
> cambiare un po' con la versione. Se qualcosa è diverso da come è scritto qui, [diccelo](problemi.md#chiedere-aiuto).

## 🔎 Prima di tutto: la tua Fire TV va bene?

Amazon vende due famiglie di Fire TV che da fuori sembrano uguali. Su una Palinsestra si può installare, sull'altra no.

1. Dalla schermata iniziale vai sull'**ingranaggio** ⚙ (a destra) e premi **OK**.
2. Scegli **La mia Fire TV**, poi **Informazioni**. Sulle TV con Fire TV integrato si chiama **Dispositivo e software**.
3. Guarda la riga **Versione software**, in basso a destra.

| Che cosa leggi | Che cos'è | Palinsestra |
|---|---|---|
| **Fire OS 8** o **Fire OS 14** | Fire OS recente | ✅ file `palinsestra-standard.apk` |
| **Fire OS 7** | Fire OS un po' più vecchio | ✅ file `palinsestra-legacy.apk` |
| **Fire OS 5** o **6** | troppo vecchio | ❌ non supportato |
| **OS 1.…**, senza la parola «Fire» | **Vega OS** | ❌ le app Android non si installano |

Al momento hanno Vega OS la Fire TV Stick HD di seconda generazione, la Fire TV Stick 4K Select e la Fire TV Stick 4K di
terza generazione; le altre, comprese 4K Plus, 4K Max, Cube e le TV con Fire TV integrato, hanno Fire OS
([elenco di AFTVnews, ottobre 2026](https://www.aftvnews.com/these-are-the-fire-tvs-that-dont-support-sideloading-or-downloader-due-to-vega-os-replacing-fire-os/)).
Conta comunque quello che leggi sulla tua.

**Hai Vega OS?** Non è colpa tua e non c'è un trucco: su quel sistema si installa solo ciò che sta nel negozio di Amazon.
Se hai il [server Palinsestra](installare-server.md) puoi provare ad aprire `http://indirizzo-del-server:8750/tv` nel
browser della chiavetta, se ne ha uno: è la stessa interfaccia della TV LG. Non l'abbiamo mai provato lì.

## 🧰 Che cosa ti serve

Parole nuove? **Aiutante**, **APK**, **indirizzo**, **rete ospiti** e i tasti del telecomando sono spiegati in
[Le parole, spiegate](parole.md).

- La Fire TV accesa e collegata al **Wi-Fi di casa** (non alla rete ospiti).
- Un **aiutante** nella stessa rete, uno qualsiasi di questi:
  - un computer con [Palinsestra](installare-app.md);
  - un telefono Android con Palinsestra;
  - il [server Palinsestra](installare-server.md).
- I **file** `palinsestra-standard.apk` e `palinsestra-legacy.apk`: [da dove si scaricano](installare-su-tv.md#-prima-il-file).
  Dalli tutti e due all'aiutante: quello giusto lo sceglie lui.

Ci sono due strade. La **strada 1** fa tutto dall'aiutante e sulla TV premi pochi tasti. La **strada 2** usa un'app del
negozio di Amazon e non chiede di accendere il debug, ma sulla TV devi scrivere un indirizzo fatto di numeri.

## Strada 1: la manda l'aiutante

### Sulla Fire TV, col telecomando

1. **Ingranaggio** ⚙ → **La mia Fire TV** → **Informazioni**.
2. Resta sulla **prima voce**, quella col nome del dispositivo, e premi **OK sette volte**. In basso compare un conto alla
   rovescia, poi la scritta che ora sei uno sviluppatore. Dal 2022 Amazon nasconde così il menù del passo dopo
   ([come funziona](https://www.howtogeek.com/813766/fire-tv-developer-options/)).
3. Premi **Indietro** una volta: nell'elenco è comparsa **Opzioni sviluppatore**. Entraci.
4. Vai su **Debug ADB** e premi **OK**: deve diventare **Attivato**
   ([documentazione di Amazon](https://developer.amazon.com/docs/fire-tv/connecting-adb-to-device)).

> [!NOTE]
> Manca **Opzioni sviluppatore**, o dentro non c'è **Debug ADB**? Ricontrolla la [versione](#-prima-di-tutto-la-tua-fire-tv-va-bene):
> è quasi di sicuro Vega OS.

### Sull'aiutante

1. Apri **TV e altri dispositivi… → Installa su una TV o un telefono…** e scegli **Fire TV**. Con il server: apri la sua
   pagina, sezione **Amministrazione › Installa su TV e telefoni**.
2. La prima volta premi **Scegli il file…** e indica i due `.apk`. Restano in memoria per le volte dopo.
3. Aspetta: la Fire TV **compare da sola** nell'elenco. Sceglila e premi **Installa Palinsestra**.

### Di nuovo sulla Fire TV

4. Sullo schermo compare una finestra che chiede se **consentire il debug**. Con le frecce vai su **Consenti** (o **OK**)
   e premi **OK**. Se c'è la casella **Consenti sempre da questo computer**, puoi lasciarla vuota.
5. Sull'aiutante vedi la percentuale di copia, poi «La TV la sta installando». Può volerci qualche minuto.
6. Alla fine **Palinsestra si apre da sola** sulla TV.

✅ **Ha funzionato se** la TV mostra Palinsestra con **Nessuna playlist** e tre pulsanti.

### Spegni il debug

L'aiutante prova a spegnere da solo il debug e te lo dice. Sulle Fire TV questo passo non è mai stato verificato, quindi
**controlla tu**: ⚙ → **La mia Fire TV** → **Opzioni sviluppatore** → **Debug ADB** deve essere **Disattivato**. Acceso,
chiunque sia nella tua rete potrebbe provare a entrare nella TV.

## Strada 2: con l'app Downloader

*Downloader* è un'app gratuita di AFTVnews che sta nel negozio di Amazon: scarica un file da un indirizzo e lo installa.

### Sulla Fire TV

1. Dalla schermata iniziale vai su **Trova** (la lente) → **Cerca**, scrivi `Downloader` e installala. Puoi anche tenere
   premuto il tasto del **microfono** e dire «Downloader».
2. Dalle il permesso di installare: ⚙ → **La mia Fire TV** → **Opzioni sviluppatore** → **Installa applicazioni sconosciute**
   → **Downloader** → **Attivato**. Se non vedi **Opzioni sviluppatore**, fai prima i passi 1 e 2 della
   [strada 1](#sulla-fire-tv-col-telecomando). Sulle versioni più vecchie la voce è una sola, **Applicazioni da fonti
   sconosciute**.

### Sull'aiutante

3. Apri **Installa su una TV o un telefono…** e scegli **Telefono o tablet Android**. Compare un indirizzo, per esempio
   `http://192.168.1.20:8756`. Con il server è `http://indirizzo-del-server:8750/installa`.
4. **Tieni aperta quella pagina** finché non hai finito, e non lasciare che il computer vada in sospensione.

### Di nuovo sulla Fire TV

5. Apri **Downloader**, vai sulla casella dell'indirizzo e scrivi quello mostrato dall'aiutante. Sono quasi solo numeri e
   punti: `http://` di solito si può saltare. Premi **Go**.
6. Nella pagina che si apre scegli **Scarica Palinsestra**.
7. Quando Fire TV chiede conferma scegli **Installa**, poi **Fine**. Downloader propone di cancellare il file scaricato:
   accetta, non serve più.
8. Togli il permesso dato al passo 2 e apri Palinsestra da **Le mie app**.

✅ **Ha funzionato se** Palinsestra si apre e mostra **Nessuna playlist**.

## 📄 Il primo avvio: la lista senza scriverla

Alla prima apertura Palinsestra mostra **Nessuna playlist** e tre pulsanti. Qui serve un telefono collegato **allo stesso
Wi-Fi della TV**: sul telefono controlla che il Wi-Fi sia acceso e che il nome della rete sia quello di casa.

1. Con **↓** vai su **Usa un altro dispositivo** e premi **OK**.
2. Sulla TV compaiono un **indirizzo**, per esempio `http://192.168.1.60:8755`, e un **codice di sei cifre**.
3. Sul telefono, collegato allo stesso Wi-Fi, apri il browser e scrivi quell'indirizzo.
4. Scrivi il codice. Serve solo la prima volta: salva la pagina tra i preferiti del telefono.
5. Scegli **Link (M3U, JSON o XML)** oppure **Xtream Codes**, incolla i dati della tua lista e conferma. Il link conviene
   averlo già sul telefono, per esempio in un messaggio mandato a te stesso, così lo copi e lo incolli.
6. Spunta i gruppi e i canali che vuoi, poi premi **Importa**. Finché non lo fai, non entra nulla.
7. Sulla TV i canali compaiono da soli. Premi **Indietro** per chiudere il riquadro e **OK** su un canale per guardarlo.

✅ **Ha funzionato se** il canale parte sulla TV.

Dalla stessa pagina nascondi i gruppi che non ti servono, cambi l'ordine e metti i numeri dei canali:
[tutte le possibilità](gestire-da-un-altro-dispositivo.md). Risponde solo mentre Palinsestra è aperta sulla TV.

**Non hai una lista tua?** Scegli **Aggiungi playlist**, poi **WorldLiveTV**: è la prima voce. Dopo un'attesa (la prima
volta anche un minuto, serve Internet) compare un elenco di liste: con **↑ ↓** ti sposti, con **OK** metti o togli la
spunta, poi vai su **Aggiungi** e premi **OK**. Non c'è niente da scrivere. Funziona dall'Italia; i dettagli e come
cambiare le scelte dopo sono in [Canali WorldLiveTV](worldlivetv.md). Come tutto il resto su questa pagina, non è ancora
stato provato su un dispositivo vero.

**Preferisci scrivere sulla TV?** Scegli **Aggiungi playlist**. Per non impazzire con la tastiera a schermo usa
l'app **Fire TV** di Amazon sul telefono: fa da telecomando e
[ha una tastiera](https://digprjsurvey.amazon.co.uk/csad/help/node/GGKS6F6YNYGHK6YG).

## 🗄️ Se hai il server Palinsestra

Non devi scrivere il token: la TV mostra un codice e lo scrivi tu sulla pagina del server, come sulla TV LG.

1. Sulla TV scegli **Aggiungi playlist**, poi **Server Palinsestra**.
2. Scrivi l'**indirizzo del server**: bastano i numeri, per esempio `192.168.1.10`. Lascia vuoto il token.
3. Vai su **Collega con un codice** e premi **OK**. Compare un **codice di sei cifre**, che vale dieci minuti.
4. Dal telefono o dal computer apri la pagina del server, vai in **Amministrazione › Collega una TV**, scrivi il codice e, se vuoi, scegli
   per quale utente.
5. Sulla TV la finestra si chiude da sola e arrivano canali e guida.

Da quel momento la TV guarda dal server, con preferiti in comune e registrazioni. Ti serve un server aggiornato a fine
dicembre 2026 o dopo. Non mescolare questa strada con le liste tenute uguali:
[perché](collegare-tutto.md#-due-modi-di-avere-i-canali).

> [!NOTE]
> Il collegamento con il codice è provato con test automatici, non ancora su una TV vera.

## 🎮 I tasti che bastano

| Tasto | Mentre guardi | Nell'elenco |
|---|---|---|
| **↑ ↓** | canale dopo / prima | scorre |
| **OK** | apre l'elenco | guarda |
| **OK tenuto premuto**, o **☰** | menù rapido: guida TV, registrazioni, audio, tutto il resto | opzioni del canale |
| **←** | apre l'elenco | passa ai gruppi |
| **→** | barra dei comandi, con **Guida TV** per prima | opzioni del canale |
| **Indietro** | due volte per uscire | torna al video |
| **⏪ ⏩** | 10 secondi indietro / avanti | |

Home, microfono, volume e i tasti con i nomi dei servizi restano di Fire TV:
[il sistema non li passa alle app](https://developer.amazon.com/docs/fire-tv/remote-input). Tutti i dettagli sono in
[Dal divano, col telecomando](usare-app.md#-dal-divano-col-telecomando).

### Gruppi e canali mentre guardi

Mentre guardi un canale premi **OK** (o **←**): sulla sinistra si apre l'elenco, e il video continua accanto.

1. Si apre sul **gruppo e sul canale che stai guardando**. Con **↑ ↓** scorri i canali: di ognuno vedi che cosa va in onda e a che
   punto è.
2. Con **←** passi ai **gruppi**: mentre scorri, accanto cambiano i canali. Con **→** o **OK** torni ai canali.
3. **OK** sul canale e si cambia. **Indietro**: torni al video, e non è cambiato niente.

Con liste molto lunghe tieni premuta la freccia: più la tieni, più corre.

## 🔄 Aggiornare

Rifai la stessa strada con i file nuovi: liste, preferiti e impostazioni restano. L'app sulla Fire TV non si aggiorna da
sola.

## 🩹 Se qualcosa va storto

| Che cosa vedi | Che cosa fare |
|---|---|
| Premo OK sette volte e non succede niente | devi essere sulla **prima** voce di **Informazioni**, quella col nome del dispositivo |
| Non c'è **Opzioni sviluppatore** nemmeno dopo | è quasi di sicuro Vega OS: [controlla](#-prima-di-tutto-la-tua-fire-tv-va-bene) |
| L'aiutante non trova la Fire TV | stessa rete per tutti e due, non la rete ospiti; poi **Non la trova? Scrivi l'indirizzo**. L'indirizzo è in ⚙ → **La mia Fire TV** → **Informazioni** → **Rete** |
| Sulla TV non compare la richiesta di consentire | spegni e riaccendi **Debug ADB**, poi premi di nuovo **Installa Palinsestra** |
| «Firmato con un'altra chiave» | c'è già una Palinsestra creata su un altro computer: va disinstallata, e lì si perdono liste e preferenze |
| «App non installata» | controlla di aver dato tutti e due i file: con Fire OS 7 serve `palinsestra-legacy.apk` |
| Downloader dice che non può installare | manca il permesso del passo 2 della [strada 2](#sulla-fire-tv) |
| La pagina `:8755` non si apre dal telefono | Palinsestra deve essere aperta sulla TV, e il telefono nello stesso Wi-Fi |
| Manca **Installa su una TV** nell'app | l'app del computer è stata compilata senza Go: aggiornala con lo [script](installare-app.md) |

Altro: [Problemi e soluzioni](problemi.md).

---

**Avanti:** [Legare tutto insieme →](collegare-tutto.md)
