<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# ⏺️ Registrazioni automatiche

[← Tutte le guide](README.it.md) · [🇬🇧 English](en/automatic-recordings.md)

Una **regola** è un ordine che dai una volta sola: «ogni volta che in guida compare questo programma, registralo». Da quel
momento Palinsestra guarda la guida TV da sola, ogni ora e ogni volta che la guida si aggiorna, e mette in programma le
registrazioni dei prossimi 7 giorni. Chi viene dai decoder con enigma2 la conosce come AutoTimer: l'idea è quella.

Serve una [guida TV](parole.md) per i canali che ti interessano: senza guida Palinsestra non sa che cosa va in onda.

- **Nell'app** (PC e Mac): le regole lavorano finché l'app è aperta.
- **Sul server**: lavorano sempre, anche a TV e computer spenti. Le regole del server, con
  tutte le opzioni, si creano e si cambiano da dove vuoi: TV, telefono, app e pagina del server.

## Creare una regola

- **Nell'app**: clicca una trasmissione nella guida e scegli **Registra sempre…**, oppure premi **H** per aprire le
  **Registrazioni** e poi il **+** in alto.
- **Sul server**: apri la pagina di amministrazione (`http://indirizzo-del-server:8750/admin`), sezione
  **Registrazioni automatiche**, e apri **Nuova regola**.
- **Dalla TV LG collegata al server**: apri **Registrazioni**; in fondo all'elenco c'è **Nuova regola automatica…**. Ogni
  opzione è una riga: OK la cambia, **Salva** è in cima. Per cambiare una regola scegli la regola e poi **Modifica…**.
- **Dal telefono o da un browser**: nella pagina per guardare (`http://indirizzo-del-server:8750`), **Registrazioni** e poi
  **Nuova regola automatica…**, oppure **Modifica** accanto alla regola.
- **Dall'app collegata al server**: in **Registrazioni**, nella parte del server, **Nuova regola automatica…** o la matita
  accanto alla regola.

Le regole sul server richiedono il permesso di registrare. Chi non amministra il server deve scegliere almeno un canale: gruppi
interi e «tutti i canali» sono per chi lo amministra.

Le cose che servono a tutti sono in vista:

| Campo | Che cosa fa |
|---|---|
| **Titolo** | Le parole da cercare. Maiuscole e accenti non contano: «perche» trova «Perché». |
| **Il titolo…** | *contiene queste parole*, *comincia così*, *è proprio questo*, oppure *espressione regolare* (vedi sotto). |
| **Cerca anche in sottotitolo e trama** | Utile per un attore, una squadra, un argomento. |
| **Canali o gruppi** | Nessuno = tutti i canali. Puoi scegliere più canali e interi gruppi della tua lista: i canali che in futuro entreranno nel gruppo sono compresi. |
| **Giorni** e **ora d'inizio** | Solo le trasmissioni che cominciano in quei giorni e in quella fascia. Una fascia come 22:00–01:00 passa la mezzanotte. |
| **Da conservare** | Tiene solo le ultime registrazioni della regola ed elimina le più vecchie. Comodo per i telegiornali. |

Prima di salvare premi **Che cosa registrerebbe?**: vedi subito le trasmissioni trovate, senza registrare nulla. Se
l'elenco è vuoto la regola resta valida per la guida che arriverà.

✅ **Ha funzionato se** la regola compare nell'elenco con il numero di trasmissioni che ha messo in programma.

## Opzioni avanzate

Sono chiuse per non affollare la finestra: si aprono con un clic su **Opzioni avanzate**. Nessuna è obbligatoria.

| Opzione | Che cosa fa |
|---|---|
| **Nome della regola** | Un nome tuo al posto del titolo cercato, per riconoscerla nell'elenco. |
| **Distingui maiuscole e minuscole** | «TG» non trova più «Tg». |
| **Deve contenere** / **Non deve contenere** | Filtri in più, uno per riga. Si cerca in titolo, sottotitolo e trama; per un posto solo comincia la riga con `titolo:`, `sottotitolo:` o `trama:`. Esempio: `trama: replica` in «Non deve contenere». |
| **Se una puntata torna in onda** | Di solito si registra una volta sola, anche se la replica è su un altro canale. Puoi chiedere una volta per canale, oppure ogni messa in onda. Se non si è potuto registrare nulla (canale spento, disco pieno) si prova con la messa in onda dopo. I programmi che la guida descrive ogni giorno con le stesse parole alla stessa ora, come i telegiornali, valgono ogni volta come nuovi. |
| **Periodo** | La regola vale solo tra due date: per un torneo, un festival, le vacanze. |
| **Durata minima e massima** | Salta le anteprime di 5 minuti o le maratone di 6 ore. |
| **Minuti in più prima e dopo** | Margini diversi da quelli generali solo per questa regola (lo sport finisce spesso tardi). |
| **Sottocartella** | Le registrazioni della regola finiscono in una cartella loro dentro quella delle registrazioni, per esempio `Serie/Montalbano`. |
| **Nome dei file** | Di solito `AAAA.mm.GG-HH.mm.SS.mmm-canale-trasmissione`. Puoi scriverne uno tuo con `{title}`, `{channel}`, `{date}` e `{time}`, per esempio `{title} {date}`. |
| **Fermati dopo** | La regola smette da sola dopo quel numero di registrazioni. |
| **Se il fornitore non ha collegamenti liberi** | Vedi «Due programmi alla stessa ora». |

Cartelle e nomi diventano sempre validi anche per Windows: i segni come `: ? * "` si tolgono da soli. Lo spazio sul disco
si controlla come per ogni altra registrazione.

### Espressioni regolari

Un'espressione regolare è un modo compatto per descrivere tanti titoli insieme. Qualche esempio:

| Scrivi | Trova |
|---|---|
| `^tg` | i titoli che cominciano con «tg» |
| `^tg ?\d$` | «Tg1», «Tg 2», «TG 3», ma non «Tgcom» |
| `film\|cinema` | i titoli con «film» oppure con «cinema» |
| `s\d{2}e\d{2}` | i titoli con la sigla di una puntata, come «S01E12» |
| `\bgiro\b` | la parola «giro» da sola, non «girone» |

Si possono usare lettere, `.`, `[a-z]`, `[^0-9]`, `\d \w \s \b`, `^`, `$`, parentesi, `|`, `* + ?` e `{2,5}`.

> **Che cosa non c'è, e perché.** Le forme `(?=…)`, `(?!…)` e i riferimenti `\1` non sono accettati. Con quelle forme
> un'espressione scritta male può tenere occupato un computer per ore, e un server deve restare sempre sveglio. Palinsestra
> usa un metodo che finisce sempre in un istante, qualunque cosa tu scriva. Per escludere qualcosa c'è **Non deve
> contenere**. Se l'espressione ha un errore, la regola non si salva e leggi subito che cosa non va.

## Due programmi alla stessa ora

Molti abbonamenti permettono un solo collegamento per volta: due registrazioni insieme su due canali diversi non
funzionerebbero. Se la lista è un accesso **Xtream Codes**, il fornitore dichiara quanti collegamenti dà e Palinsestra lo
rispetta da sola:

- le registrazioni scelte a mano non si toccano mai;
- tra due regole passa quella con la priorità più alta (**questa regola passa davanti**); a pari priorità resta chi era
  già in programma;
- la regola rimasta fuori non perde la puntata: prende la **prossima replica** a un'ora libera. Nell'elenco delle regole
  leggi quante trasmissioni sono state saltate per questo motivo.

Due trasmissioni sullo stesso canale usano un collegamento solo. Con le altre liste il numero di collegamenti non è
dichiarato da nessuna parte: lì resta l'avviso di sempre.

## Canali che non si possono registrare

I canali protetti (DRM) si possono solo guardare: Palinsestra non aggira la protezione, quindi non li registra. Lo stesso
vale per i canali di YouTube e Twitch, che si aprono col loro lettore ufficiale. Se provi a registrarli leggi subito il
motivo, e una regola li salta dicendo su quali canali non registra, invece di fallire all'ora della trasmissione. Se lo
stesso canale ha anche una versione non protetta, si registra quella, [anche se sta in un'altra
playlist](usare-server.md#️-registrare).

## Portare le regole altrove

**Esporta** salva tutte le regole in un file (`palinsestra-rules.json`); **Importa** le rilegge, nell'app o sul server.
Nell'app sono nel pulsante con le due frecce in alto nelle Registrazioni; sul server sono sopra **Nuova regola**. I canali
si riconoscono solo se la lista è la stessa: una regola va avanti con quelli che trova, e se non ce n'è nessuno viene
rifiutata con un messaggio, quelle
per gruppi o per tutti i canali funzionano ovunque.

## Se qualcosa non torna

- **La regola non trova niente**: controlla che il canale abbia la guida, e prova *contiene queste parole* con una parola
  sola.
- **Registra troppo**: restringi con canali, giorni e ore, oppure aggiungi una riga in **Non deve contenere**.
- **Una registrazione è sparita dall'elenco**: a quell'ora la guida ora dà altro su quel canale. Se il programma si è solo
  spostato, la registrazione lo segue.
- **Ha saltato una puntata**: se era una replica è voluto. Se serviva un collegamento già occupato lo leggi nell'elenco
  delle regole.
- **Le regole di prima**: continuano a funzionare come sempre, senza toccarle.
