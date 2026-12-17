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
- `tvg-shift`: `parseTvgShift('+1')` → `Duration`, da passare come `shift`
  alle query (gli orari restituiti sono già spostati).
- L'API di `sqlite3` è **sincrona**: nell'app va usata in un isolate separato.

## Test

`tools/check.sh epg_core`. Il test da ~250 MB è escluso di default:
`dart test -t pesante --run-skipped`.
