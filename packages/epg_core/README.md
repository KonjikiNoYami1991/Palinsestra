# epg_core

Guida dei programmi XMLTV per Palinsestra: lettura **in streaming** e archivio
**SQLite** indicizzato.

## Lettura (`XmltvReader`)

- `.xml` e `.xml.gz`: il gzip si riconosce dai **magic byte** (`1F 8B`), non
  dall'estensione né dal `Content-Type`.
- **Memoria limitata:** in memoria c'è un solo `<channel>`/`<programme>` alla
  volta. Un XMLTV sintetico da ~250 MB (1,2 milioni di programmi) si importa con
  una crescita della RSS intorno ai 50-100 MB.
- BOM e dichiarazione `encoding` (es. ISO-8859-1) gestiti; entità e CDATA
  decodificati correttamente anche se spezzati tra due blocchi di rete.
- Orari convertiti in **UTC** (`20261217200000 +0100`, forme troncate,
  `Z`/`UTC`). Senza fuso esplicito si usa `defaultOffset` (lo standard dice UTC).
- **Niente si perde:** i figli non interpretati (`<credits>`, `<date>`, ...)
  restano in `extra` come XML grezzo.
- Elementi non validi (senza `id`/`channel`/`start`) scartati e segnalati con
  `onSkip`. Un documento troncato fa terminare il flusso con `FormatException`.

## Archivio (`EpgStore`)

- Una **sorgente** per nome. `import` la sostituisce **in una sola
  transazione**: se il download si interrompe resta la versione precedente.
- Indice unico `(channel_id, start, source)`: query veloci e programmi duplicati
  scartati.
- `stop` mancante → si ricava dall'inizio del programma successivo. L'ultimo del
  canale senza fine vale `fallbackDuration` (1 ora) solo nelle query.
- `programmes(canale, from:, to:)`, `nowNext(canale, istante)`,
  `pruneBefore(data)`, `channels()`, `sources()`, `removeSource()`.
- **Priorità tra sorgenti** (valore più basso = vince): una sorgente nuova va in
  fondo, `setPriorities([...])` riordina. Senza `source:` le query **fondono**:
  per ogni canale contano i programmi della sorgente migliore, quelli delle
  altre riempiono solo le fasce libere (mai sovrapposizioni). `channels()`
  restituisce un canale per `id`, con i dati della sorgente migliore.
- `sourceInfos()` / `sourceInfo(nome)`: priorità, URL, `ETag`, `Last-Modified`,
  ultimo controllo e ultima importazione. Schema v2 (migrazione automatica
  dalla v1).
- `tvg-shift`: `parseTvgShift('+1')` → `Duration`, da passare come `shift`
  alle query (gli orari restituiti sono già spostati).
- L'API di `sqlite3` è **sincrona**: nell'app va usata in un isolate separato.

## Download (`EpgUpdater`)

- `update(sorgente, url)`: GET **condizionale** con `If-None-Match` /
  `If-Modified-Since` (validatori salvati con l'ultima importazione dallo stesso
  URL). `304` → nessun download, si aggiorna solo l'ora del controllo.
  `force: true` riscarica comunque.
- Il file si scarica in una cartella temporanea e poi si importa in una sola
  transazione: con errori HTTP (`EpgHttpException`), timeout o XMLTV troncato
  resta la copia precedente, validatori compresi.
- Gzip sia come `Content-Encoding` sia come file `.xml.gz`.
- `savedUrl`/`headers`: con credenziali nell'indirizzo si salva la versione con i
  segnaposto (`{{password}}`), mai quella vera.
- `importFile(sorgente, percorso)`: reimporta solo se data o dimensione del file sono
  cambiate (va bene anche su NAS e bind mount).

## Pianificazione (`EpgScheduler`)

- Sorgenti configurate nell'archivio: `store.saveFeed(EpgFeed(...))` (URL o file,
  intervallo; predefinito 12 h, `null` = solo a mano). Schema v3.
- A ogni giro (`tick`, predefinito 1 min) aggiorna solo ciò che serve: URL mai
  scaricati, cambiati o con intervallo scaduto (richiesta condizionale); file cambiati.
- Errori: restano i dati di prima, il messaggio (senza credenziali) va in
  `sourceInfo(...).error`, nuovo tentativo con attesa crescente (`RetryBackoff` di
  storage_core, da 5 min a 1 h). `refreshNow()` ignora intervalli e attese.
- `resolve`: prepara la richiesta vera (credenziali dal portachiavi, header, valori da
  mascherare). Importazioni una alla volta, giri mai sovrapposti.
- `keepPast` (predefinito 1 giorno): elimina i programmi finiti da più tempo.

## Test

`tools/check.sh epg_core`. Il test da ~250 MB è escluso di default:
`dart test -t pesante --run-skipped`.
