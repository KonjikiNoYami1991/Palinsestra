<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# Palinsestra Server

[🇬🇧 English](README.md) · 🇮🇹 Italiano

Componente **facoltativo** per l'homelab: tiene playlist e guida in un posto solo e le dà a tutti i
dispositivi di casa, anche a Kodi, VLC e altri player. L'app funziona anche senza; per collegarla:
**Aggiungi playlist › Server Palinsestra**, con indirizzo e token. Nell'app resta solo il token
dei player, nel portachiavi (e nella copia locale della playlist). Per registrare ci vuole un permesso
in più: il server lo dà in cambio del token di amministrazione, che l'app usa una volta e non conserva.

## Cosa fa
- **Una playlist e una guida per tutti**: un canale per voce (le varianti le gestisce il server), indirizzi
  e credenziali originali mai visibili ai player.
- **Una connessione per canale**: se tre TV guardano lo stesso canale, la sorgente ne vede una.
  Per HLS ogni segmento si scarica una volta sola.
- **Failover sicuro**: se una variante cade si passa a un'altra dello **stesso** canale, senza chiudere il
  player. Mai a un canale solo simile.
- **WorldLiveTV**: i link `plugin://` funzionano su ogni dispositivo, tramite il sidecar. Dalla pagina web si scelgono liste
  e gruppi («Scegli o cambia le liste di WorldLiveTV»), senza scrivere link; le scelte stanno in `worldlive.json` nella cartella dei dati.
- **Registrazioni** (prima versione): subito o programmate, con lo stesso collegamento di chi guarda. Se il
  flusso cade si riprende nello stesso file, anche dopo un riavvio del server. Quelle finite compaiono in ogni
  player nel gruppo «Registrazioni».
  I file si chiamano `AAAA.mm.GG-HH.mm.SS.mmm-canale-trasmissione` (ora locale d'inizio della trasmissione, margini esclusi, millesimi compresi), con il titolo preso dalla guida.
  Margini regolabili dalla pagina web: 2 minuti prima e 10 dopo. Due trasmissioni di fila sullo stesso canale
  danno due file interi con un solo collegamento.
  Lo spazio libero si controlla prima di iniziare e di continuo: sotto la soglia (5 GB) non si comincia, e chi
  registra si ferma tenendo il file. Una registrazione programmata aspetta che si liberi spazio.
- **Impostazioni generali** dalla pagina web: cartella delle registrazioni, spazio da lasciare libero, margini, backup.
  Valgono subito, senza riavviare. Le variabili d'ambiente restano il valore di partenza; ciò che si sceglie
  nella pagina (salvato in `<dati>/settings.json`) ha la precedenza. Le registrazioni già fatte restano nella
  loro cartella e continuano a comparire.
- **Utenti** (facoltativi): ognuno ha i suoi indirizzi per playlist e guida, i gruppi da nascondere e la scelta se
  vedere le registrazioni. Niente password: gli indirizzi li dà chi amministra, e si possono cambiare o togliere
  uno alla volta. L'indirizzo comune resta e mostra tutto. Uno stream già aperto finisce quando si chiude il player.
- **Controllo parentale** (spento all'inizio): canali, gruppi e playlist che chiedono un PIN ovunque. Decide il server: stream, replay,
  film, registrazioni e link dei canali bloccati rispondono 423 a chi non ha sbloccato, e il loro indirizzo originale non compare da
  nessuna parte. I titoli si leggono comunque nella guida e nella ricerca; per nascondere anche quelli si nasconde il gruppo all'utente.
  Del PIN si salva solo un'impronta
  (PBKDF2), dopo cinque errori si aspetta. [Come si usa](../docs/guide/usare-server.md#-controllo-parentale).
- **Film e serie**: i cataloghi delle liste Xtream Codes del server arrivano a TV e app, che ritrovano anche il punto in cui
  si era rimasti e «La mia lista». Funzionano anche nei lettori Xtream Codes: indirizzo del server, un nome utente
  qualsiasi e il token dei player come password. Lì ci sono solo film e serie: i canali restano nella playlist.
- **Replay**: i canali che lo dichiarano si rivedono passando dal server (`catchup="default"` nella playlist).
- **TV LG** (o il browser di una TV): la pagina `/tv` mostra canali e guida e si usa col telecomando. Si collega con un
  codice di sei cifre, valido 10 minuti. Vedi [la guida](../docs/guide/tv-lg.md).
- **Dispositivi associati**: TV LG, Android, telefoni e computer dove Palinsestra ha playlist proprie ricevono dal server liste,
  gruppi, ordine e numeri, nei due sensi. Si trovano da soli in rete e si associano col codice che mostrano. Se uno è
  spento, le modifiche gli arrivano quando riapre Palinsestra (il server prova al massimo ogni minuto). Ogni
  dispositivo si può escludere, o tenersi i suoi gruppi e il suo ordine. Le cancellazioni si chiedono sempre.
- **Importazione su misura**, come nell'app: quando aggiungi una playlist, e quando vuoi dopo, scegli gruppi e singoli canali, con
  ricerca, intervalli e confronto con ciò che hai già.
- **Gruppi, ordine e numeri (LCN)** delle playlist del server, dalla pagina «Gruppi e ordine dei canali»: valgono anche nella
  playlist unificata, nella TV e nell'app.
- **Si guarda dal browser**: `/` è un'applicazione completa (canali, guida, film, serie, registrazioni, ricerca) per computer, telefono e
  tablet. Si entra col token, col codice di sei cifre o con l'indirizzo personale di un utente.
- **Amministrazione** in `/admin`, a sezioni e con ricerca: playlist, guide, registrazioni, utenti, stream in corso, backup.
  **Backup** automatico con rotazione.

TV, app e lettori ricevono i byte come arrivano, senza ricodifica. Per i **browser** si prova prima il flusso originale; se non lo leggono
il server prepara con **ffmpeg** solo la traccia che serve (`server/lib/src/convert.dart`): audio in AAC, video in H.264. ffmpeg legge dal server
stesso, quindi valgono collegamento unico, failover, VPN e rifiuto del DRM. Senza ffmpeg tutto il resto funziona.

Guide passo passo per chi lo usa: [installare il server](../docs/guide/installare-server.md) e
[usare il server](../docs/guide/usare-server.md). Qui c'è il riferimento tecnico.

## Docker (NAS, VM)
La [pagina dei comandi](https://konjikinoyami1991.github.io/Palinsestra/?lang=it) scrive il comando, o il `docker-compose.yml`, con le scelte fatte; con `--wizard` gli
script fanno una domanda alla volta.

Script facoltativo: `install/server-docker.sh`. A mano:
```sh
cd server
cp .env.example .env              # controlla PUID e PGID (comando: id)
mkdir -p data secrets data-wltv   # create da te, non da root
docker compose up -d --build
cat data/server-token             # token di amministrazione
```
Poi apri `http://indirizzo-del-server:8750`, entra col token e aggiungi le playlist.
I canali WorldLiveTV richiedono le due righe in fondo a `.env` e
`docker compose --profile wltv up -d --build`.

Per aggiornare: `git pull` e di nuovo `docker compose up -d --build`.

Provato su PC a 64 bit. L'immagine ARM64 non è mai stata costruita.

Nessun volume di Docker: i dati stanno in `data/` e `secrets/`, accanto al file compose. L'immagine non dichiara `VOLUME`, quindi con
`docker run` va collegata una cartella (`-v /percorso/data:/data`), altrimenti i dati spariscono con il contenitore. Se trova i dati di un
contenitore precedente in un volume, `install/server-docker.sh` li copia in `data/`, li confronta e lascia il volume dov'è.

## LXC su Proxmox (senza Docker)
`install/proxmox-lxc.sh`, dalla shell dell'host, crea il container e installa tutto: [guida](../docs/guide/proxmox.md).
In un container Debian 13 non privilegiato, da root, nella cartella del repository: `install/server-linux.sh`
(facoltativo, `--dry-run` mostra i comandi senza eseguirli). A mano:
```sh
apt install -y git curl unzip clang lld llvm
tools/bootstrap.sh
cd server && dart pub get && dart build cli -o /tmp/out
rm -rf /opt/palinsestra && mv /tmp/out/bundle /opt/palinsestra
(cd ../vpn && CGO_ENABLED=0 go build -trimpath -o /opt/palinsestra/bin/palinsestra-vpn .)   # con Go, per le VPN
useradd --system --home /var/lib/palinsestra palinsestra
install -m 644 palinsestra.service /etc/systemd/system/
systemctl enable --now palinsestra
cat /var/lib/palinsestra/server-token
```
Con lo script, `--port`, `--recordings`, `--backups`, `--playlists` e `--worldlivetv` scrivono le scelte in `/etc/systemd/system/palinsestra.service.d/10-*.conf`
(`systemctl edit` vince su di loro). L'utente `palinsestra` ha uid e gid 8750, se liberi. Il componente WorldLiveTV è un servizio a parte
(`palinsestra-wltv.service`) con un utente provvisorio che non vede i dati del server.

I dati vanno su un disco locale del container, non su NFS/SMB (vedi `docs/DATA_AND_BACKUP.md`).

## Variabili d'ambiente
Cartella delle registrazioni, spazio libero e backup si possono cambiare anche dalla pagina web, che ha la precedenza.

| Variabile | Predefinito | |
|---|---|---|
| `PALINSESTRA_PORT` / `_HOST` | `8750` / `0.0.0.0` | dove ascolta |
| `PALINSESTRA_TOKEN` | generato in `<dati>/server-token` | token di amministrazione, almeno 16 caratteri |
| `PALINSESTRA_PUBLIC_URL` | indirizzo usato dal client | da scrivere nelle playlist, dietro un reverse proxy |
| `PALINSESTRA_ALLOW_REMOTE` | no | `1` = accetta anche indirizzi non privati |
| `PALINSESTRA_SECRETS_FILE` | nessuno | file JSON delle credenziali; se è scrivibile lo aggiorna il server |
| `PALINSESTRA_PLAYLIST_DIR` | `<dati>/playlists` | unica cartella da cui aggiungere playlist da file |
| `PALINSESTRA_RECORDINGS_DIR` | `<dati>/recordings` | registrazioni (va bene anche il NAS) |
| `PALINSESTRA_RECORDINGS_MIN_FREE_GB` | `5` | spazio da lasciare sempre libero |
| `PALINSESTRA_BACKUP_DIR` | `<dati>/backups` | |
| `PALINSESTRA_BACKUP_HOURS` / `_KEEP` | `24` / `7` | ogni quanto (`0` = mai) e quante copie tenere |
| `PALINSESTRA_WLTV_URL` / `_TOKEN` | nessuno | sidecar WorldLiveTV già avviato |
| `PALINSESTRA_WLTV_GUIDE` | automatica | `no`: le liste WorldLiveTV non portano la loro guida TV |
| `PALINSESTRA_LOGOS` | automatica | `no`: i loghi che mancano non si cercano nella raccolta di iptv-org |
| `PALINSESTRA_DATA_DIR`, `_DB_DIR`, `_CACHE_DIR`, `_DB_JOURNAL` | | vedi `docs/DATA_AND_BACKUP.md` |

## Sicurezza
- Un token per ogni utente, che permette solo di guardare i suoi gruppi, e uno per **registrare**, ricavato da quello: viaggia
  solo nell'intestazione e vale per registrazioni e regole dei canali che l'utente vede. Cambia insieme agli indirizzi
  dell'utente. Più due comuni: quello di **amministrazione** (solo nell'intestazione `Authorization: Bearer`) e quello dei
  **player**, ricavato dal primo, che finisce negli indirizzi e permette solo di guardare. Cambiando il
  primo cambiano entrambi.
- Si accettano solo indirizzi privati (LAN, VPN tipo Tailscale). **Attenzione:** con Docker o un reverse
  proxy il server può vedere l'indirizzo di questi al posto di quello vero, e il filtro non basta: non
  aprire la porta sul router.
- Configurazioni, chiavi e password delle VPN stanno in `vpn-keys.json` (permessi 600), accanto a `PALINSESTRA_SECRETS_FILE` o,
  senza, nei dati. L'API non le restituisce mai e il backup non le copia.
- Le chiavi dei dispositivi associati stanno in `device-keys.json` (permessi 600), fuori dal backup: dopo un ripristino su un
  altro disco i dispositivi si associano di nuovo. A loro arrivano anche indirizzi e password delle playlist, **senza cifratura**:
  solo nella rete di casa. I gruppi nascosti a un utente non valgono per un dispositivo associato.
- Il server parla HTTP: per usarlo da fuori, VPN (WireGuard, Tailscale) o un reverse proxy con HTTPS.

## API
Tutte sotto `/v1`, con il token di amministrazione. Registrazioni e regole accettano anche quello per registrare; ricerca e
guida di un canale anche quello dei player. Errori: `{"error": codice, "message": testo}`.

| Richiesta | |
|---|---|
| `GET status` | stato, indirizzi per i player, stream in corso |
| `GET channels[?guide=0]` | canali con gruppo, logo, in onda e successivo (`guide=0`: senza questi due, molto più svelto) |
| `GET channels/<id>/guide?from=&to=` | programmi (date ISO 8601; predefinito: le prossime 24 ore) |
| `GET sources` · `POST sources` | elenco · aggiungi (`location`, oppure `server`, `username`, `password` per Xtream Codes; volendo `name`, `id`, `refreshHours`, `userAgent`; con `choose: true` resta in attesa, `pending`, finché non si sceglie che cosa importare) |
| `PATCH sources/<id>` · `DELETE sources/<id>` | modifica (anche `enabled`, `priority`) · elimina |
| `POST refresh[?source=<id>]` | aggiorna subito |
| `GET duplicates` · `POST duplicates` | doppioni (`sets`) e voci nascoste · `certain: true` o `hide` (id) per nascondere, `show` (voci) per rimostrare, `separate` / `together` (id) |
| `GET derived` · `POST derived` | playlist derivate, per id · crea (`name`, `parents`: `id` e `newChannels` = `include`, `ignore` o `review`; volendo `follow`, `parentsOff`) |
| `PATCH derived/<id>` | `parents`, `follow` (per il resto vale `sources/<id>`) |
| `POST derived/<id>/pending` · `POST derived/<id>/conflict` | `approve` ed `entries` (`index`, `title`) · prende il valore della madre (`index`, `title`) |
| `GET worldlive` · `POST worldlive` | liste e gruppi che WorldLiveTV offre e quelli scelti · aggiunge la playlist composta (`picks`: `[{list, groups}]`; con `id` cambia le scelte di una playlist già aggiunta). Serve il sidecar |
| `GET guides` · `POST guides` · `DELETE guides/<nome>` | guide EPG (`name`, `location`, `refreshHours`) |
| `GET recordings` · `POST recordings` | elenco · registra (`channel`, `stop`, e volendo `start`, `title`); 422 `not_recordable` col motivo se il canale è protetto (DRM) o su YouTube/Twitch e non c'è una sua versione libera in un'altra playlist; `playlist` nella risposta dice da quale viene |
| `GET alerts` · `POST alerts/seen` | che cosa richiede attenzione: spazio (anche quello che non basterà per le registrazioni in programma), registrazioni non riuscite, incomplete, venute male o a rischio, e per chi amministra playlist e guide che non vanno · con `ids` toglie quelli già visti (`dismissible`). Il server non manda niente a nessuno |
| `POST recordings/<id>/pause` · `POST recordings/<id>/resume` | sospende (il tratto non finisce nel file) · riprende |
| `POST recordings/<id>/stop` · `DELETE recordings/<id>` | ferma tenendo il file · annulla o elimina, file compreso |
| `GET rules` · `POST rules` | regole automatiche: elenco (con `planned`, `made`, `skipped`, `blocked`) · aggiungi. Serve `text`; il resto è facoltativo: `label`, `match` (`contains`, `startsWith`, `exact`, `regex`), `caseSensitive`, `everywhere`, `channelIds`, `groups` (percorsi, es. `[["Italia","Rai"]]`), `days` da 1 a 7, `fromMinute`, `toMinute`, `fromDate`, `toDate` (`AAAA-MM-GG`), `minMinutes`, `maxMinutes`, `include` ed `exclude` (`[{"where": "any"/"title"/"subtitle"/"description", "text": …}]`), `repeats` (`skip`, `perChannel`, `all`), `before`, `after` (minuti), `folder`, `fileName` (`{title}`, `{channel}`, `{date}`, `{time}`), `keep`, `limit`, `priority` (0-2), `enabled`. Il vecchio `channelId` vale ancora |
| `GET rules/export` · `POST rules/import` | tutte le regole in un file · le rilegge (stesso formato dell'app) |
| `POST rules/preview` | che cosa registrerebbe una regola, senza salvarla |
| `PUT rules/<id>` · `DELETE rules/<id>` | sostituisce · elimina (le registrazioni fatte restano) |
| `GET search?q=` | trasmissioni dei prossimi 14 giorni |
| `GET update` · `POST update/check` · `POST update/run` | versione installata (`install.json` accanto al programma), versioni nuove chieste a GitHub, e richiesta di aggiornare: un file vuoto che `palinsestra-update.path` raccoglie (solo systemd; rifiutata durante una registrazione) |
| `GET settings` · `PATCH settings` | impostazioni generali (`recordingsDir`, `minFreeGb`, `marginBefore`, `marginAfter`, `backupHours`, `backupKeep`, `updateHours`, `maxConversions`: video convertiti insieme per i browser, 0-16; `null` = valore di partenza) |
| `GET users` · `POST users` | elenco con gli indirizzi · aggiungi (`name`) |
| `PATCH users/<id>` · `DELETE users/<id>` | modifica (`name`, `hiddenGroups`, `recordings`, `films`, `record`, `providerLinks`) · elimina |
| `GET parental` · `PATCH parental` | controllo parentale; se c'è un PIN serve averlo sbloccato · `pin`, `current` (quello di adesso, per cambiarlo o spegnere), `off`, `hideAdult`, `extraKeywords`, `items` (`[{kind, id, on}]`, `kind` = `channel`, `group`, `title`, `source`, `user`) |
| `POST control` | permesso di registrare (`control`) per chi guarda con `token` |
| `POST users/<id>/token` | cambia i suoi indirizzi |
| `POST tv` | collega la TV che mostra `code`, e volendo solo con i canali di `user` |
| `GET groups` | gruppi che si possono nascondere |
| `GET vpn` · `POST vpn` | VPN, scelte e stato · aggiungi (`config`, e volendo `name`, `username`, `password`) |
| `PATCH vpn` | `enabled`, `auto` (cerca la VPN per i canali non disponibili da qui, `false` di partenza), `everything` (VPN di tutto il resto, `null` = nessuna) |
| `GET vpn/targets` · `PUT vpn/rules` · `DELETE vpn/rules` | che cosa si può scegliere · scelta (`target` o `channel`, `vpn`; `null` = rete normale; più insieme con `items`) · toglila |
| `PATCH vpn/<id>` · `DELETE vpn/<id>` · `POST vpn/<id>/test` · `POST vpn/<id>/disconnect` | modifica (`block`, `country`, `username`, `password`) · elimina · si collega davvero · si scollega subito |
| `POST lists` | indirizzo temporaneo (12 ore) della pagina `/lists/`, con importazione, gruppi, ordine e numeri |
| `GET installer` | file, TV trovate e stato dell'installazione |
| `POST installer/files` | aggiunge un `.apk` o `.ipk` di Palinsestra (il corpo è il file) |
| `POST installer/search` · `installer/pair` · `installer/install` | cerca (`address` facoltativo) · abbina (`kind`, `address`, `port`, `code`) · installa (`kind`, `address`, `code`, `off`) |
| `GET devices` · `POST devices` | associati, trovati e stato · associa (`address`, `code`, e volendo `sync`, `listsOnly`) |
| `POST devices/search` · `POST devices/sync` | cerca in rete · confronta subito |
| `PATCH devices/<id>` · `DELETE devices/<id>` | modifica (`name`, `sync`, `listsOnly`) · scollega (le sue playlist restano) |
| `POST devices/<id>/missing` | che fare di una playlist tolta da una parte (`list`, `choice`: `removeToo`, `restore`, `leave`) |
| `GET backups` · `POST backups` | copie presenti · fanne una adesso |

Fuori da `/v1`: `GET /health` (senza token) e, col token dei player, `/playlist.m3u`, `/epg.xml`,
`/epg.xml.gz`, `/stream/<id>` (o `<id>~<variante>`), `/recordings/<id>`, `/replay/<id>?start=&end=` (secondi Unix),
`/player_api.php` e `/movie|series/<nome>/<token>/<id>.<formato>` (film e serie, come un server Xtream Codes).

Per la TV: `GET /tv` (pagina), `POST /tv/pair` e `GET /tv/pair/<chiave>` (senza token: codice e ritiro del token), `GET
/tv/channels`, `GET /tv/now?ids=`, `GET /tv/guide?ids=&from=&to=`, `GET /tv/recordings` e `GET /tv/films/…` (token dei player).

Per il browser: `GET /` e `GET /admin` (pagine), `GET /web/me` (chi sono e che cosa posso), `GET /web/youtube?user=` (codice del canale di un vecchio nome utente), `GET /tv/channels?all=1` (anche i canali che il
browser non può aprire, col motivo in `blocked`: `drm`, `protocol`, `plugin`). Nei canali `drm` vale `yes` (protetto) o `maybe` (si scopre aprendolo); `from`, solo con più playlist, è quella da cui viene il canale; `recordFrom` è la playlist con la versione libera che si registra al suo posto. `POST /web/play` (`kind`: `channel`, `replay`, `movie`, `series`,
`recording`; `id`, e volendo `start`, `end`, `format`, `at`, `audio`, `caps`) prepara una conversione e risponde con `key` e `url` (HLS); la chiave è
casuale e fa da permesso, `DELETE /web/play/<chiave>` la chiude, 40 secondi senza richieste pure.

`GET /tv/channels` dà anche `playlists: [{id, name, order, channels}]`, cioè «Tutti» di ogni playlist: `order` è `lcn`, `number` o
`list`; `channels` sono posizioni nell'elenco dei canali, già ordinate e senza doppioni, oppure `{at, variants}` per chi sta in più gruppi.

`GET /tv/link?channel=<id>` dà il link di ogni versione del canale: `{versions: [{id, name, url, hidden, server, serverHidden, source}], provider}`.
`url` è quello originale (`provider: true`) solo con il token di amministrazione o per un utente con `providerLinks`; per tutti gli altri
è quello del server. `hidden` è lo stesso link con le credenziali coperte.
`GET /tv/vpn?channel=&of=` dice da dove passa un canale, il suo gruppo o la sua playlist (`of`: `channel`, `group`, `playlist`);
`PUT` lo cambia (`{"vpn": id o null}`, con `"only": true` per «solo questo», o `{"inherit": true}`), ma non con il token di un
utente. Senza `channel` elenca i canali che passano da una VPN.

`GET /sync` e `PUT /sync` (stesso token dei lettori) tengono preferiti e promemoria in comune tra le app: `{rev, state}`,
`409` se nel frattempo è cambiato qualcosa, al massimo 1 MB. Stanno in `<dati>/sync/`, un file per utente.

`GET /viewing` e `POST /viewing` fanno lo stesso con film visti e «La mia lista»: `{entries, list}`; per ogni voce vale la più
recente (`at`), e `removed` la toglie ovunque.

`GET /tv/channels?drm=1` elenca anche i canali protetti, solo per l'app della TV LG. `GET /tv/protected/<id>` apre uno di quei canali e dà
l'indirizzo del manifest, i sistemi DRM e due rotte a tempo, legate al token: `/protected/<chiave>/fetch` per i pezzi, ancora cifrati, e
`/protected/<chiave>/license` per la licenza, con intestazioni e VPN della sorgente. Gli indirizzi con le credenziali della sorgente
escono con un nome inventato, che solo il server sa rileggere. L'indirizzo della licenza non esce dal server, e un
manifest pubblico non può farlo puntare alla rete di casa.

## Dispositivi associati: la ricerca in rete
Il server prova la porta 8755 di ogni indirizzo della rete di casa (reti /24). In un container con la rete normale di Docker le
sue schede mostrano solo la rete interna: quella di casa la ricava dall'indirizzo con cui apri la pagina, da
`PALINSESTRA_PUBLIC_URL` o dal tuo dispositivo. Quindi apri la pagina con l'IP del server (`http://192.168.1.10:8750`), non con
un nome. Se la TV non compare, scrivi il suo indirizzo a mano. Il protocollo è lo stesso dell'app (`tv/remote/`, `/api/pull`,
`/api/put`, `/api/order`). File: `lists.json` (gruppi, ordine, numeri), `devices.json`, `devices-sync.json`.

## Ripristino di un backup
A server fermo: copia il file `library-….db` scelto al posto di `<dati>/db/library.db`, togli gli eventuali
`library.db-wal` e `library.db-shm` accanto, riavvia. Le credenziali non sono nel backup: stanno nel
file di `PALINSESTRA_SECRETS_FILE`.

## Limiti attuali
- DASH: manifest e segmenti passano dal server come per l'HLS. Quelli cifrati (DRM) solo verso l'app della TV LG: un browser li sblocca solo nelle pagine HTTPS.
- udp, rtp, rtsp e rtmp restano nella playlist col loro indirizzo originale, e così i canali protetti da DRM, per i player che li sanno
  aprire. Se il canale è bloccato, o se l'indirizzo di uno protetto contiene le credenziali della sorgente, nella playlist c'è invece
  l'indirizzo del server.
- Dal browser: niente DRM, udp e rtsp. La conversione del video usa il processore, non la scheda grafica.
- Film e serie arrivano solo dalle liste Xtream Codes. Il controllo sui gruppi nascosti vale per l'elenco delle serie, non per chi
  conosce già l'indirizzo di un episodio.
- Registrazioni: non si registrano stream protetti (DRM, SAMPLE-AES); l'HLS con AES-128 e chiave nel flusso sì. HLS con l'audio separato e DASH dal vivo in MP4 (segmenti numerati o con l'orario, più periodi) diventano un file solo, senza ffmpeg.
- Manca la sincronizzazione delle preferenze dell'app (vedi `TODO.md`).

Verifica: `tools/check.sh server`.
