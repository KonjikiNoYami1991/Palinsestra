<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 🗂️ Playlist ed editor

[← Tutte le guide](README.it.md) · [🇬🇧 English](en/playlists.md)

Per chi ha liste lunghe, disordinate o più di una. Si fa tutto dal **Gestore playlist**: l'icona a destra nella barra
sopra i canali.

> [!TIP]
> **Puoi provare senza paura.** Palinsestra non modifica mai la playlist originale: le tue scelte sono salvate a parte
> e sopravvivono agli aggiornamenti.

## Quale strumento mi serve?

| Voglio… | Usa |
|---|---|
| togliere gruppi o canali che non guardo | [Contenuto](#scegliere-gruppi-e-canali) |
| rinominare o spostare gruppi, sempre, anche in futuro | [Regole](#regole-automatiche) |
| rinominare, spostare o aggiungere singoli canali | [una figlia e l'editor](#creare-una-figlia-e-modificarla) |
| unire più playlist in una | [una figlia con più madri](#creare-una-figlia-e-modificarla) |
| togliere i canali ripetuti | [Doppioni](#togliere-i-doppioni) |
| scoprire quali canali non funzionano più | [Salute](#controllare-i-canali) |
| sistemare i canali senza guida | [Guida](#abbinare-la-guida) |
| usare la lista in un altro programma | [Esporta](#esportare) |

## Aggiungere e gestire

![Il gestore: a sinistra le playlist, in alto le schede](immagini/gestore.png)

Il **+** in alto a destra aggiunge una playlist. Per ognuna puoi:

- **spegnerla** con l'interruttore: i canali spariscono, ma non perdi nulla;
- **spostarla** con le frecce: tra canali uguali ha la precedenza la playlist più in alto;
- in **Impostazioni**, decidere ogni quanto aggiornarla. Di norma ogni 12 ore, più di rado se non cambia mai;
- in **Panoramica**, aggiornare subito, correggere le **Credenziali…** o eliminarla.

Se il server rifiuta il link, la finestra resta aperta come l'hai compilata e dice perché. Una playlist lasciata senza scegliere che cosa importare dice **in attesa: scegli che cosa importare**: premila per scegliere.

**Tante insieme?** L'icona con le spunte in alto, **Scegli più voci…**: le spunti, o **Seleziona tutto**, e poi **Accendi**,
**Spegni** o **Elimina**. Eliminando una playlist spariscono anche le scelte fatte su gruppi e canali e la sua cronologia.

L'icona con i livelli, in alto, salva un insieme di playlist accese come **profilo** ("Casa", "Sport"), da richiamare
con un clic.

**Da dove può arrivare.** Un file, un link `http` o `https`, un link di condivisione di Google Drive, Dropbox, OneDrive o
Nextcloud, un indirizzo `ftp://` o `ftps://`, oppure WebDAV (`webdav://` o `webdavs://`). Per una cartella del NAS basta
scegliere il file dalla condivisione. Utente e password hanno i loro campi e finiscono nel portachiavi. Attenzione: `ftp`, `http` e `webdav` li mandano in chiaro, quindi usali solo in casa.

Su Windows e Linux puoi anche aprire un file `.m3u` dal gestore dei file scegliendo Palinsestra: se è già aperta, la
proposta di aggiungerlo compare lì.

### Liste JSON e XML

Si aggiungono come le M3U, da link o da file: Palinsestra riconosce il formato dal contenuto, su ogni dispositivo.

| Formato | Che cos'è |
|---|---|
| **XSPF** (`.xspf`) | lo [standard XML di Xiph](https://www.xspf.org/spec). Si leggono anche cartelle e opzioni di VLC |
| **JSPF** (`.jspf`) | [lo stesso formato in JSON](https://xspf.org/jspf) |
| **W3U** (`.w3u`) | il JSON di Wiseplay, con i gruppi. Non ha una documentazione ufficiale: è letto come si trova in giro |
| elenchi con `channel` e `url` | un JSON con una voce per flusso |
| **JSON di Palinsestra** | quello che ottieni con [Esporta](#esportare) |
| altri elenchi | JSON o XML con un nome e un indirizzo per canale, nei campi più comuni. Senza uno standard, qualcuno può non funzionare |

- In una W3U le voci che sono **pagine web** o **link ad altre liste** si saltano: aggiungi le altre liste a parte.
- Un file XMLTV è una **guida**, non una lista di canali: l'app te lo dice e va aggiunto tra le guide.
- Sulla TV LG una lista JSON o XML può pesare al massimo 30 MB.

### Accesso Xtream Codes

È il nome comune di un tipo di accesso usato da molti fornitori: Palinsestra lo sa leggere, ma non è collegata a chi l'ha creato né
ai fornitori. Usalo solo con un servizio autorizzato a trasmettere quei canali.

Se il fornitore ti ha dato **indirizzo del server, nome utente e password**, premi **+** e scegli **Xtream Codes**. Se ti ha
dato un link lungo con `get.php`, incollalo nel campo del server: gli altri due si riempiono da soli.

- Prima di aggiungere la lista l'app controlla l'accesso, e se non va ti dice perché: password sbagliata, abbonamento
  scaduto, server che non risponde.
- Arrivano i **canali in diretta** con i loro gruppi, la **guida TV** e il **replay** dove il server lo offre. I
  **film** e le **serie** del server non finiscono tra i canali: hanno la loro pagina,
  [Film e serie](usare-app.md#-film-e-serie) (tasto **N**).
- Per film e serie serve il tipo **Xtream Codes**: con lo stesso link aggiunto come **Link** la pagina resta vuota.
- La password sta nel portachiavi, ma con Xtream Codes fa parte dell'indirizzo di ogni canale: compare quindi anche nella
  copia della lista che l'app tiene sul disco. Quando [esporti](#esportare) viene tolta.
- Se il server comincia con `http://`, utente e password viaggiano in chiaro. Se il fornitore ha un indirizzo `https://`,
  usa quello.

![I campi per un accesso Xtream Codes](immagini/xtream.png)

### Scegliere gruppi e canali

Nella scheda **Contenuto** spunta quello che vuoi vedere. La scelta si riapplica a ogni aggiornamento.

### Regole automatiche

Nella scheda **Regole** premi **Aggiungi regola**. Una regola può nascondere gruppi o canali, rinominare gruppi o
spostare canali. Qualche esempio:

- *nascondi* i gruppi che contengono `XXX`;
- *rinomina* il gruppo `ITA | SPORT` in `Sport`;
- *sposta* in `Notizie` i canali che contengono `TG`.

Si applicano dall'alto in basso, ognuna sul risultato della precedente. Con **Copia regole** e **Incolla regole** le porti
su un'altra playlist.

## Creare una figlia e modificarla

Per cambiare i singoli canali si crea una **figlia**: una copia che continua a seguire l'originale.

```mermaid
flowchart LR
    A["📄 Playlist A<br>originale, intatta"] --> F["✏️ La mia lista<br>figlia, modificabile"]
    B["📄 Playlist B<br>originale, intatta"] --> F
    A -. "canali nuovi e aggiornamenti" .-> F
```

1. Scegli la playlist, apri **Famiglia** e premi **Crea una figlia**.
2. Dalle un nome e spunta una o più **madri**: con più madri ottieni una lista sola.
3. Lascia acceso **Segue le madri** per ricevere i canali nuovi. Le tue modifiche restano.

![La creazione di una figlia](immagini/figlia.png)

4. Ora madre e figlia sono accese insieme e vedresti i canali due volte: **spegni la madre** con il suo interruttore.
   La figlia continua ad aggiornarsi.

✅ **Ha funzionato se** ogni canale è nell'elenco una volta sola, sotto il nome della figlia.

### L'editor

Scegli la figlia e apri **Editor**.

![L'editor dei canali](immagini/editor.png)

- Il menù **⋮** modifica, duplica o elimina un canale; le frecce lo spostano.
- Spunta più canali, oppure usa **Su tutti i visibili** dopo una ricerca, per **cambiare gruppo**, **trovare e
  sostituire** o **togliere i doppioni** in un colpo solo.
- **Ctrl+Z** annulla, **Ctrl+Y** ripete.
- In **Strumenti** trovi la vista del testo M3U. Se è molto lungo si salva su un file, si cambia con un altro programma e si applica da lì.
- **Cronologia** mostra tutte le versioni della playlist: ogni modifica si salva da sola. Vedi
  [Tornare a una versione di prima](#tornare-a-una-versione-di-prima).

Se tu e la playlist originale cambiate la stessa cosa, il canale compare in **Conflitti**: vale la tua versione finché non
scegli **Usa il valore della madre**.

## Pulizia

### Togliere i doppioni

Nella scheda **Doppioni**, o con l'icona della scopa per tutte le playlist insieme. Quelli **certi** (stesso indirizzo o stesso
codice, e lo stesso nome) si nascondono in blocco; quelli con un **nome simile**, le edizioni regionali e i **+1** vanno guardati uno
per uno. Si nasconde soltanto: dalla scheda
**Nascosti** recuperi tutto.

### Controllare i canali

La scheda **Salute** apre un canale alla volta, legge pochi dati e ti dice quali rispondono. È lento di proposito, per non
disturbare il fornitore. Se il tuo abbonamento permette una sola connessione, non guardare la TV nel frattempo.

### Abbinare la guida

La scheda **Guida** mostra quali canali hanno i programmi e propone gli abbinamenti per gli altri. I suggerimenti sicuri si
accettano tutti insieme.

### Aggiungere una guida TV

L'app usa da sola la guida **indicata nella playlist**, e le liste WorldLiveTV [hanno già la loro](worldlivetv.md#la-guida-tv). Per aggiungerne un'altra, in formato XMLTV (`.xml`, `.xml.gz` o `.xz`):

1. premi **Guide TV** nella scheda **Guida**, oppure l'ultima icona in alto nella guida a griglia (**G**);
2. incolla il **link**, o il percorso completo di un file sul computer;
3. dai un nome, se vuoi, e premi **Aggiungi**.

✅ **Ha funzionato se** accanto alla guida leggi quando è stata aggiornata, e i canali mostrano che cosa va in onda.

L'elenco dice quando ogni guida è stata aggiornata, o perché non si scarica. Quelle da link si riscaricano ogni 12 ore,
i file quando cambiano. Se un canale è in più guide, vale la prima dell'elenco.

**Non hai un link?** Premi **Scegli per Paese…**: trovi le guide degli elenchi di
[EPGImport](https://github.com/oe-alliance/EPGimport-Sources), quelli dei decoder Enigma2 (Rytec e altri), per più di venti
Paesi. Scegli il Paese, spunta le guide che vuoi, anche di Paesi diversi, e premi **Aggiungi**.

- L'elenco si legge da internet in quel momento. Le guide le fanno altri, non Palinsestra.
- Accanto a ogni guida c'è scritto se risponde adesso, da quale sito e quanto è grande. Quelle morte non si possono scegliere.
- Se una guida sta su più siti e uno smette di rispondere, Palinsestra passa da sola al successivo.
- C'è anche nelle impostazioni di una playlist da telefono, nell'amministrazione del server e sulla TV LG (**Gestisci**).
  Sulla TV LG le guide scelte valgono al posto di quelle della lista, fino a 6 per lista.

**Ne hai aggiunte troppe?** Premi **Togli più guide…**, spunta quelle da togliere, o **Seleziona tutto**, e conferma una volta
sola. Sul server le caselle sono già nell'elenco, in **Guide EPG**. Spariscono anche i loro programmi; playlist, abbinamenti e
guide indicate dalle playlist restano.

I canali si riconoscono dall'identificativo (`tvg-id`): se restano vuoti, [abbinali](#abbinare-la-guida).

## Tornare a una versione di prima

Funziona come la cronologia delle versioni di Google Drive: non devi salvare niente. A ogni modifica Palinsestra tiene una
versione, con data, ora, dispositivo e che cosa è cambiato.

| Che cosa vuoi recuperare | Dove |
|---|---|
| I canali cambiati nell'editor | **Editor › Cronologia** |
| Nome, link, gruppi scelti, regole e guide di una playlist | la playlist, scheda **Cronologia › Impostazioni, gruppi e regole** |
| L'ordine di playlist, gruppi e canali, e i numeri | l'icona dell'orologio in cima al gestore, o **Cronologia dell'ordine…** nei menù |

Scegli una versione e:

- **guarda che cosa è cambiato**: canali aggiunti, tolti, modificati e spostati;
- **dalle un nome**, per esempio «Prima del riordino»: una versione con un nome non si cancella mai da sola;
- **ripristinala**. Non perdi niente: il ripristino è una versione in più, e puoi tornare a quella di adesso.

> [!TIP]
> Le modifiche fatte di fila (entro dieci minuti) stanno in una versione sola. Per i passi singoli c'è **Ctrl+Z**.

**Quanto si tiene.** Tutte le versioni degli ultimi due giorni (fino a 100), poi una al giorno per un mese, una alla settimana
per un anno e una al mese dopo. Lo spazio massimo è 200 MB per tutte: lo vedi e lo cambi con l'icona in alto nella cronologia.
In pratica ne occupa pochi, perché si salva solo ciò che cambia.

**Che cosa resta fuori.** Preferiti, VPN e impostazioni dell'app: per quelle c'è il
[backup](usare-app.md). Se togli una playlist, sparisce anche la sua cronologia. Gli aggiornamenti che arrivano dal
fornitore non sono versioni: la scheda **Cronologia** elenca che cosa hanno cambiato, sotto **Aggiornamenti**.

> [!IMPORTANT]
> Le versioni di una playlist dell'editor contengono i link completi, come la playlist stessa. Restano nell'archivio di
> Palinsestra su questo dispositivo.

## Esportare

Una playlist diventa un file da tenere come copia o da aprire con un altro programma. Dove si trova:

- **computer:** menù **File › Esporta una playlist…**, oppure tasto destro sulla playlist;
- **telefono:** **Gestore playlist**, apri la playlist e premi **Esporta su file…**. Scegli tu la cartella, o un'app come
  Drive;
- **server, TV e altri dispositivi:** dalla [pagina nel browser](gestire-da-un-altro-dispositivo.md) apri la playlist e premi
  **Esporta su file**: il file si scarica sul telefono o sul computer che stai usando. Dall'app, apri il dispositivo
  collegato, la playlist e **Altre impostazioni**.

Il file contiene la playlist **come la vedi**: solo i canali visibili, nel tuo ordine, con i tuoi gruppi e i tuoi numeri. Nell'app
puoi spegnere **Come la vedo in Palinsestra** e avere tutta la playlist com'è scritta, e scegliere il formato: M3U, M3U per i
lettori comuni, M3U per Kodi, JSON o CSV per i fogli di calcolo.

> [!WARNING]
> Se negli indirizzi c'è il tuo accesso (di solito con Xtream Codes), Palinsestra te lo dice e scegli tu. **Senza accesso** al suo
> posto c'è `xxx`: il file si può dare ad altri, ma quei canali non si aprono finché non lo si rimette. **Con l'accesso**
> funziona subito, ma chi lo riceve può usare il tuo abbonamento.

- La pagina di una TV o di un telefono dà solo il file senza accesso, perché non è cifrata. Quello completo si esporta da
  un'app Palinsestra collegata. La pagina del server li dà tutti e due.
- Da una TV LG mancano i canali che la TV non sa aprire (per esempio quelli protetti).

---

**Avanti:** [Installare il server →](installare-server.md) · [Problemi e soluzioni →](problemi.md)
