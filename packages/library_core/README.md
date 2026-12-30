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

## WorldLiveTV (`wltv.dart`)

`WltvCatalog` è ciò che serve a chi fa scegliere le liste: `check()` dice se il componente è pronto, `lists()` dà liste e
gruppi offerti oggi (`WltvList`), `listUrl(picks)` l'indirizzo della playlist composta. Lo realizzano `WltvClient` (parla
col sidecar via HTTP), `WltvSidecar` (lo avvia sul computer) e, nell'app, la versione per Android.

## Archivio (`LibraryStore`, SQLite)

Salva sorgenti (con ordine dell'elenco), separatori dei gruppi, variante
preferita, "separa", esclusioni dal failover, conferme di "stesso canale"
(fuse se si sovrappongono), liste di preferiti e ordini personalizzati.
`store.loadRules()` restituisce le `LibraryRules` da passare a `LibraryBuilder`.
I canali non si salvano: si ricostruiscono dalle playlist. Le credenziali non
vanno qui (`location` senza segreti). Schema versionato con `PRAGMA user_version`.

## Lettura delle sorgenti (`PlaylistLoader`)

- **URL:** download condizionale (`ETag`/`Last-Modified`, `304` = niente da scaricare),
  User-Agent per sorgente, limite di dimensione, timeout sui dati fermi.
- **File:** lettura dal disco; `hasChanged` confronta data e dimensione (va bene anche
  su NAS e bind mount, dove le notifiche del filesystem spesso non arrivano).
- **Ultima copia valida** in `cacheDir` (scrittura atomica): se la sorgente non risponde,
  dà un errore HTTP o manda una pagina HTML/una playlist vuota, si usa la copia e l'errore
  va nello stato (`LibraryStore.sourceStatus`), **senza credenziali** (`redactUrl`).
- `loadAll`: tutte le sorgenti abilitate in parallelo; l'errore di una non blocca le altre.
- `RequestDecorator`: aggancio per intestazioni aggiuntive.

## Credenziali (`CredentialVault`)

Mai nell'archivio, nei log o negli errori:

- `extractCredentials(url)` all'inserimento: `utente:password@` → HTTP Basic, parametri
  segreti → segnaposto (`get.php?username={{username}}&password={{password}}`). Nella
  `location` salvata restano solo i segnaposto; i valori vanno nel portachiavi.
- `SourceCredentials`: utente, password, token (`Bearer`), header e altri segnaposto;
  `PlaylistLoader(credentials: …)` li sostituisce solo nella richiesta. Segnaposto senza
  valore → `MissingCredentialsException`, nessuna richiesta. `401/403` →
  `PlaylistHttpException.isAuthError`. I valori segreti sono mascherati negli errori
  ovunque compaiano (anche in `/live/utente/password/`).
- Implementazioni: `MemoryCredentialVault` (test), `SecretsFileVault` (server, JSON in sola
  lettura da `PALINSESTRA_SECRETS_FILE`); il portachiavi del sistema arriverà in `app/`.

## Aggiornamenti (`RefreshScheduler`)

- `start()`: primo giro subito, poi uno ogni `tick` (1 minuto): i file costano solo una
  lettura dei metadati, gli URL si scaricano solo allo scadere del loro intervallo.
- Ricarica subito le sorgenti nuove o con indirizzo/tipo/User-Agent cambiati; nome,
  priorità e abilitazione cambiano solo la vista, senza download.
- Errori: resta in uso l'ultima copia valida e si ritenta con attesa crescente
  (`RetryBackoff`: 1 min, 2, 4… fino a 1 ora). `refreshNow()` ignora attese e intervalli.
- `events` / valore di ritorno: `RefreshEvent` con le playlist pronte per `LibraryBuilder`,
  le sorgenti cambiate (vuoto = niente da ricostruire, anche dopo un riscaricamento
  identico) e gli errori senza credenziali. I giri non si sovrappongono.

## Limiti attuali

- Ordine personalizzato solo per i canali, non ancora per i gruppi.
- Lo stesso canale in gruppi diversi ha un nodo per gruppo (stessa `ChannelKey`).
