<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 🤖 Palinsestra su Android TV, Google TV e box, passo per passo

[← Tutte le guide](README.it.md) · [🇬🇧 English](en/android-tv.md) · [Il percorso completo](percorso.md)

Vale per le TV con **Android TV** o **Google TV** (Sony, Philips, TCL, Hisense e altre), per i dispositivi di Google e
per i box Android. Hai solo il telecomando: ogni passo dice **quale tasto premere** e **che cosa compare**, e il lavoro
pesante lo fa un altro dispositivo.

Hai una **Fire TV**? Ha menù diversi: c'è [la sua guida](fire-tv.md).

> [!WARNING]
> **Mai provata su un dispositivo vero.** L'app si compila e l'installazione dalla rete è stata provata con TV simulate e
> con il programma ufficiale di Google, ma nessuno l'ha ancora avviata su una TV. Ogni marca rinomina un po' i menù: se una
> voce non c'è, cerca quella che le somiglia. Se qualcosa è diverso da come è scritto qui, [diccelo](problemi.md#chiedere-aiuto).

## 🔎 Prima di tutto: che Android ha la tua TV?

1. Apri le **Impostazioni**: l'**ingranaggio** ⚙ in alto a destra. Su Google TV sta nel riquadro che si apre dal tuo
   profilo, e può chiamarsi **Tutte le impostazioni**.
2. Vai in **Sistema** → **Informazioni**. Sulle TV meno recenti è **Preferenze dispositivo** → **Informazioni**.
3. Leggi la riga **Versione** (o **Versione del sistema operativo Android TV**).

| Versione | File da usare |
|---|---|
| **10 o più recente** | `palinsestra-standard.apk` |
| **8 o 9** | `palinsestra-legacy.apk` |
| **7 o precedente** | ❌ non supportata |

Resta su questa schermata: ti serve tra un momento.

## 🧰 Che cosa ti serve

Parole nuove? **Aiutante**, **APK**, **indirizzo**, **rete ospiti** e i tasti del telecomando sono spiegati in
[Le parole, spiegate](parole.md).

- La TV accesa e collegata alla **rete di casa** (non alla rete ospiti).
- Un **aiutante** nella stessa rete, uno qualsiasi di questi:
  - un computer con [Palinsestra](installare-app.md);
  - un telefono Android con Palinsestra: se la TV ha Android 10 o più recente le passa la propria copia, senza altri file;
  - il [server Palinsestra](installare-server.md).
- I **file** `.apk`: [da dove si scaricano](installare-su-tv.md#-prima-il-file). Dalli tutti e due all'aiutante: sceglie lui.

Ci sono due strade. La **strada 1** fa tutto dall'aiutante. La **strada 2** usa un'app del negozio e non chiede di
accendere il debug, ma sulla TV devi scrivere un indirizzo fatto di numeri.

## Strada 1: la manda l'aiutante

### Sulla TV, col telecomando

1. Sei in **Impostazioni** → **Sistema** → **Informazioni**. Scendi fino in fondo, su **Build sistema operativo Android TV**
   (su alcune TV solo **Build**).
2. Premi **OK sette volte**. Compare un conto alla rovescia, poi «Ora sei uno sviluppatore»
   ([documentazione di Google](https://developer.android.com/training/tv/start/start)).
3. Premi **Indietro** una volta: in **Sistema** è comparsa **Opzioni sviluppatore**. Entraci.
4. Cerca **Debug wireless** e accendilo. Alla domanda se consentirlo su questa rete rispondi **Consenti**.
5. Entra in **Debug wireless** (premi **OK** sul nome, non sull'interruttore) e scegli **Associa dispositivo con codice di
   accoppiamento**. Sullo schermo restano un **codice di sei cifre** e un indirizzo con una **porta**, per esempio
   `192.168.1.60:37215`. **Lascia tutto così.**

> [!NOTE]
> **Non c'è «Debug wireless»?** Succede con Android 10 e precedenti, e su alcune marche. Accendi allora **Debug USB**, o
> **Debug di rete** se c'è: non ci sarà un codice, e al momento dell'installazione la TV ti chiederà di **consentire**.
> Su alcune TV senza **Debug di rete** questa strada non funziona: passa alla [strada 2](#strada-2-con-lapp-downloader).

### Sull'aiutante

1. Apri **TV e altri dispositivi… → Installa su una TV o un telefono…** e scegli **Android TV, Google TV o box**. Con il
   server: apri la sua pagina, sezione **Amministrazione › Installa su TV e telefoni**.
2. La prima volta premi **Scegli il file…** e indica i due `.apk`. Restano in memoria per le volte dopo. Dal telefono
   Android questo passo può non servire.
3. Aspetta: la TV **compare da sola** nell'elenco. Sceglila.
4. Scrivi il **codice di sei cifre** che vedi sulla TV. Se chiede anche la **porta**, sono le cifre dopo i due punti
   accanto al codice.
5. Premi **Installa Palinsestra**.

### Di nuovo sulla TV

6. Se compare una finestra che chiede di **consentire il debug**, vai su **Consenti** e premi **OK**.
7. Sull'aiutante vedi la percentuale di copia, poi «La TV la sta installando». Può volerci qualche minuto. Se Google Play
   Protect chiede se installare comunque, conferma.
8. Alla fine **Palinsestra si apre da sola** sulla TV.

✅ **Ha funzionato se** la TV mostra Palinsestra con **Nessuna playlist** e due pulsanti.

### Il debug si spegne da solo

A installazione finita l'aiutante spegne il debug e **controlla che la TV non risponda più**. Se non ci riesce te lo dice:
allora torna in **Opzioni sviluppatore** e spegni tu **Debug wireless** (o **Debug USB**). Acceso, chiunque sia nella tua
rete potrebbe provare a entrare nella TV.

## Strada 2: con l'app Downloader

*Downloader* è un'app gratuita di AFTVnews: scarica un file da un indirizzo e lo installa.

1. **Sulla TV** apri il **Play Store**, cerca `Downloader` (anche a voce, col tasto del microfono) e installala.
2. **Sull'aiutante** apri **Installa su una TV o un telefono…** e scegli **Telefono o tablet Android**. Compare un
   indirizzo, per esempio `http://192.168.1.20:8756`. Con il server è `http://indirizzo-del-server:8750/installa`.
   Tieni aperta quella pagina finché non hai finito.
3. **Sulla TV** apri Downloader, vai sulla casella dell'indirizzo e scrivi quello mostrato dall'aiutante. Premi **Go**.
4. Nella pagina che si apre scegli **Scarica Palinsestra**.
5. Android avvisa che Downloader non può installare app: scegli **Impostazioni**, accendi l'interruttore accanto a
   **Downloader** e premi **Indietro**. La voce sta in **Impostazioni** → **App** → **Sicurezza e limitazioni** →
   **Origini sconosciute**.
6. Scegli **Installa**, poi **Fine**. Cancella il file quando Downloader lo propone.
7. Rientra in **Origini sconosciute**, spegni l'interruttore di Downloader e apri Palinsestra dalle tue app.

✅ **Ha funzionato se** Palinsestra si apre e mostra **Nessuna playlist**.

## 📄 Il primo avvio: la lista senza scriverla

Alla prima apertura Palinsestra mostra **Nessuna playlist** e due pulsanti. Qui serve un telefono collegato **allo stesso
Wi-Fi della TV**: sul telefono controlla che il Wi-Fi sia acceso e che il nome della rete sia quello di casa.

1. Con **↓** vai su **Usa un altro dispositivo** e premi **OK**.
2. Sulla TV compaiono un **indirizzo**, per esempio `http://192.168.1.60:8755`, e un **codice di sei cifre**.
3. Sul telefono, collegato alla stessa rete, apri il browser e scrivi quell'indirizzo.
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

**Preferisci scrivere sulla TV?** Scegli **Aggiungi playlist**. Per non impazzire con la tastiera a schermo usa l'app
**Google TV** sul telefono, che [fa da telecomando](https://support.google.com/androidtv/answer/6122465): tocca **Connetti
TV**, scegli la TV e scrivi il codice che mostra. Quando sulla TV c'è una casella da riempire dovrebbe comparire la
tastiera del telefono; non l'abbiamo verificato con Palinsestra.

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
| **CH+ CH−** | canale dopo / prima | pagina su / giù |
| **0…9** | va al canale; lo **0** da solo torna a quello di prima | va al canale |

Se il box non viene riconosciuto come TV e vedi l'interfaccia da telefono: **Impostazioni › Comandi › Interfaccia per la
TV › Sempre**. Un tasto fa altro? Si riassegna in **Impostazioni › Tastiera e telecomando**. Tutti i dettagli sono in
[Dal divano, col telecomando](usare-app.md#-dal-divano-col-telecomando).

**La linea è lenta?** In **Impostazioni** cerca **Risparmio dati**: [come funziona](usare-app.md#risparmio-dati).

### Gruppi e canali mentre guardi

Mentre guardi un canale premi **OK** (o **←**): sulla sinistra si apre l'elenco, e il video continua accanto.

1. Si apre sul **gruppo e sul canale che stai guardando**. Con **↑ ↓** scorri i canali: di ognuno vedi che cosa va in onda e a che
   punto è.
2. Con **←** passi ai **gruppi**: mentre scorri, accanto cambiano i canali. Con **→** o **OK** torni ai canali.
3. **OK** sul canale e si cambia. **Indietro**: torni al video, e non è cambiato niente.

Con liste molto lunghe tieni premuta la freccia: più la tieni, più corre.

## 🔄 Aggiornare

Rifai la stessa strada con i file nuovi: liste, preferiti e impostazioni restano. L'app sulla TV non si aggiorna da sola.

## 🩹 Se qualcosa va storto

| Che cosa vedi | Che cosa fare |
|---|---|
| Premo OK sette volte e non succede niente | devi essere sulla riga della **build**, di solito l'ultima di **Informazioni** |
| Non trovo **Opzioni sviluppatore** | dopo i sette OK sta in **Sistema**, vicino a **Informazioni**; su alcune TV in **Preferenze dispositivo** |
| L'aiutante non trova la TV | stessa rete per tutti e due, non la rete ospiti; poi **Non la trova? Scrivi l'indirizzo**: è quello accanto al codice |
| Il codice non va | cambia ogni volta che riapri il riquadro: usa quello che vedi adesso, e non uscire da quella schermata |
| Chiede la porta | è il numero dopo i due punti, accanto al codice sulla TV |
| «Firmato con un'altra chiave» | c'è già una Palinsestra creata su un altro computer: va disinstallata, e lì si perdono liste e preferenze |
| La pagina `:8755` non si apre dal telefono | Palinsestra deve essere aperta sulla TV, e il telefono nella stessa rete |
| Manca **Installa su una TV** nell'app | l'app del computer è stata compilata senza Go: aggiornala con lo [script](installare-app.md) |

Altro: [Problemi e soluzioni](problemi.md).

<sub>Fonti per i menù: [Android TV, primi passi](https://developer.android.com/training/tv/start/start) e
[opzioni sviluppatore](https://developer.android.com/studio/debug/dev-options) di Google. Le pagine ufficiali parlano di
«Build» e di debug USB; i nomi in italiano e il debug wireless sulle TV li abbiamo ricavati dalle versioni recenti di Google TV.</sub>

---

**Avanti:** [Legare tutto insieme →](collegare-tutto.md)
