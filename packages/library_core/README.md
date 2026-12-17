# library_core

Modello della **libreria canali** di Palinsestra (solo Dart, nessuna interfaccia):
sorgenti miste, albero dei gruppi, varianti dello stesso canale, ordine della
playlist e failover sicuro. Lo usano sia l'app sia il server.

## Come funziona

- `PlaylistSource`: file o URL, con nome, abilitata, priorità (il valore più
  basso vince, come in `epg_core`) e intervallo di aggiornamento.
- `LibraryBuilder(rules).build([LoadedPlaylist(source, document), ...])`
  restituisce una `ChannelLibrary`: un albero di `GroupNode` con i `ChannelNode`.
- **Gruppi:** `Italia | Sport`, `Italia/Sport` → `Italia › Sport`; gruppi con lo
  stesso nome (senza maiuscole/spazi) da sorgenti diverse vengono uniti.
- **Ordine:** sempre quello della playlist. Sorgenti per priorità, poi ordine
  di prima apparizione di gruppi, canali e varianti. Mai alfabetico in automatico.
- **Varianti (stesso gruppo):** un nodo raccoglie le voci con lo stesso `tvg-id`,
  oppure con lo stesso nome normalizzato (`Rai 1` / `Rai 1 HD` / `RAI 1 FHD`) se i
  `tvg-id` non sono in conflitto, oppure confermate dall'utente. `+1`, regionali
  e prefissi di paese restano canali distinti.
- **Failover sicuro:** `node.failoverCandidates(current)` propone solo varianti
  con lo stesso `tvg-id` o confermate dall'utente; mai solo per somiglianza del
  nome, mai fuori dal nodo. Lista vuota = si resta sul canale e si riprova.
- **Chiavi stabili:** `VariantKey` (sorgente + titolo + ordinale, senza URL) e
  `ChannelKey` (`tvg-id`, altrimenti nome normalizzato + sorgente) per preferiti
  e ordini personalizzati.
- **Regole utente (`LibraryRules`):** conferme di "stesso canale", "separa"
  manuale, varianti escluse dal failover, variante preferita, separatori dei gruppi.

- **Ordine personalizzato:** per gruppo (`GroupNode.pathKey`), in
  `LibraryRules.customOrders`. I canali nuovi vanno subito dopo il loro
  predecessore nella playlist; quelli spariti tornano al loro posto se ricompaiono.

## Archivio (`LibraryStore`, SQLite)

Salva sorgenti (con ordine dell'elenco), separatori dei gruppi, variante
preferita, "separa", esclusioni dal failover, conferme di "stesso canale"
(fuse se si sovrappongono), liste di preferiti e ordini personalizzati.
`store.loadRules()` restituisce le `LibraryRules` da passare a `LibraryBuilder`.
I canali non si salvano: si ricostruiscono dalle playlist. Le credenziali non
vanno qui (`location` senza segreti). Schema versionato con `PRAGMA user_version`.

## Limiti attuali

- Ordine personalizzato solo per i canali, non ancora per i gruppi.
- Lo stesso canale in gruppi diversi ha un nodo per gruppo (stessa `ChannelKey`).
