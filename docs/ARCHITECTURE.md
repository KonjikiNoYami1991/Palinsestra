# Architettura

## Panoramica

```
┌──────────────────────── app (Flutter) ────────────────────────┐
│  UI (TV / desktop / mobile)  ·  Player (media_kit → libmpv)    │
│  Playlist manager · Editor · Guida EPG · Cache loghi           │
└───────┬───────────────────────┬───────────────────────┬───────┘
        │                       │                       │
   m3u_core · library_core  epg_core           wltv_resolver (sidecar)
 parser lossless        XMLTV streaming        plugin:// → URL reale
                        + SQLite               (processo separato, GPL)
```

## Server (facoltativo)

`server/` (Dart, headless) usa `backend_core`, lo stesso dell'app: libreria centralizzata, playlist e guida
unificate, inoltro degli stream (una connessione per canale), sidecar WorldLiveTV, registrazioni e regole. In seguito:
sincronizzazione tra dispositivi. Gira su Proxmox (LXC/VM)
o NAS con Docker. I client funzionano anche senza server.

`packages/stream_core` contiene inoltro degli stream (`StreamHub`), registratore (`Recorder`) e regole (`AutoRecorder`),
usati da server e app. Nell'app li avvia `LocalRecorder` (`app/lib/src/local_recorder.dart`) dietro un indirizzo
`127.0.0.1` con chiave casuale: se il canale in visione è anche in registrazione, il player passa da lì e la sorgente vede
un solo collegamento.

## Principi

1. **Round-trip senza perdite.** Il modello M3U conserva *tutto* quello che non
   conosce: tag `#EXT…` sconosciuti, attributi nuovi, ordine e commenti.
   Se apri e salvi senza modifiche, il file resta identico byte per byte.
2. **Tolleranza.** BOM, CRLF/LF, virgolette mancanti, `#EXTGRP`, `#KODIPROP`,
   `#EXTVLCOPT`, header nell'URL (`url|User-Agent=…`).
3. **Due livelli.** Una vista semantica (canale, gruppo, logo, tvg-id) sopra
   una vista grezza sempre modificabile.
4. **Streaming ovunque.** EPG anche da centinaia di MB senza caricarli in RAM.
5. **Licenza unica.** Tutto il progetto è `GPL-3.0-or-later`, compatibile con
   libmpv (GPL/LGPL) e con `plugin.video.wltvhelper` (GPL-3.0-or-later). Il sidecar
   resta comunque un processo separato, per motivi tecnici (aggiornabile in modo
   indipendente, e un crash non blocca il player).
6. **Intestazione SPDX** in ogni file sorgente:
   `SPDX-License-Identifier: GPL-3.0-or-later`

## Libreria canali

- Le sorgenti sono **file locali e/o URL**, mescolabili. Ogni canale ricorda la sua sorgente.
- La lista grafica è un **albero costruito al volo**, mai una copia dei file. Le varianti dello
  stesso canale si raggruppano in un nodo; i gruppi si annidano usando i separatori; un nodo con
  un solo figlio resta piatto.
- **Ordine:** di default quello della playlist (gruppi e canali per prima apparizione); ogni altro
  ordinamento è una scelta esplicita dell'utente, stabile e persistente.
- **Failover sicuro:** si passa solo tra varianti dello stesso canale (stesso `tvg-id` o
  raggruppamento confermato). Mai su un canale diverso, nemmeno se ha un nome simile.
- L'albero è una vista: le playlist originali non vengono toccate finché non le modifichi
  nell'editor. Importazione parziale, voci nascoste, unioni, ordini e preferiti sono **regole**
  salvate a parte, applicate sopra gli originali e reversibili (verificato da test byte per byte).
- **Playlist separate di default:** ogni sorgente ha i suoi gruppi e canali; con più sorgenti
  ognuna è una cartella di primo livello. Si uniscono solo le sorgenti che l'utente sceglie.

## Playlist derivate (copie logiche) ed editor

Decisione dell'utente (dicembre 2026). Gli originali non si modificano mai: si modifica solo una
**playlist derivata** ("figlia"), creata apposta da una o più playlist ("madri").

- **Famiglie a grafo:** ogni sorgente può avere più figlie, ogni figlia più madri, ogni figlia altre
  figlie. Niente cicli (una playlist non può essere antenata di sé stessa). Le figlie sono sorgenti
  della libreria come le altre: si accendono/spengono, entrano nei profili, hanno regole e priorità.
- **Contenuto:** la figlia ha il **suo** documento M3U (senza perdite, modificabile con `m3u_core`) e,
  per ogni voce, la provenienza: madre, voce della madre e com'era al momento della copia (base).
- **Aggiornamenti dalle madri, scelta per figlia:** "segue le madri" (per ogni campo: se nella figlia
  è uguale alla base prende il nuovo valore della madre, se l'hai cambiato vince il tuo; i conflitti
  si mostrano) oppure "copia ferma" (si aggiorna solo a mano). Voce sparita dalla madre: resta nella
  figlia come copia autonoma, segnalata da rivedere; mai cancellata da sola.
- **Canali nuovi, scelta per collegamento madre→figlia:** includi, ignora, oppure da approvare.
- **Rimozione di una sorgente con figlie** (anche figlia con figlie): si chiede, figlia per figlia,
  se togliere i canali venuti da lì o tenerli come **copia autonoma** (stessi dati, URL compreso, senza
  più aggiornamenti da quella madre).
- **Visualizzazione:** nel gestore le figlie stanno sotto le madri (rientrate); una figlia con più
  madri compare sotto ognuna con "anche da: …"; scheda "Famiglia" con madri e figlie. Il passaggio tra
  originali e "mischioni" si fa coi profili.
- **"Unisci con…" viene sostituita** da "Crea una figlia da queste playlist"; le unioni esistenti si
  convertono in figlie (che seguono le madri e includono i nuovi canali).
- **Editor** solo sulle figlie (su un originale: "Crea una figlia per modificarla"); esportazione in
  file per altri programmi, credenziali inserite solo su richiesta esplicita.

## Cronologia delle versioni

Richiesta dell'utente (28 dicembre 2026): «alla googledrive, su tutta la suite, specialmente l'editor».

- **Un archivio solo:** `history.dart` in library_core, tabelle `history_version` e `history_chunk` (archivio v12). Una versione è
  lo stato **dopo** un gruppo di modifiche della stessa persona (pausa di 10 minuti, 30 al massimo). Si scrive nella stessa
  transazione della modifica: o ci sono tutt'e due, o nessuna.
- **Spazio:** i contenuti si dividono in pezzi nei punti decisi dal contenuto, compressi e salvati una volta sola: un canale
  cambiato in un listone costa pochi KB. Quella in corso non ha copia: è il contenuto vivo.
- **Tre ambiti** (`HistoryScope`): `editor` (contenuto di una figlia), `playlist` (impostazioni, filtro, regole, guide), `order`
  (ordini, numeri, LCN; uno per utente dell'app). Una modifica nuova a una playlist passa da `_tracked` in `store.dart`.
- **Chi:** `Backend.as(nome, …)` porta l'autore fino all'isolate; dalla sincronia e dalla pagina di gestione arriva il nome del
  dispositivo. Ripristinare è una modifica normale, quindi si sincronizza e si può annullare.
- **Credenziali:** quelle nel portachiavi non entrano mai in cronologia; i link delle voci dell'editor sì, come nella figlia.
  Il confronto non mostra indirizzi. Se il link di allora porta a un altro server resta quello di adesso.
- **TV LG:** stesse regole in `tv/webos/service/history.js`, liste intere compresse in IndexedDB accanto alle liste (60 per lista,
  600 KB in tutto). Le richieste sono le stesse: `history`, `compare`, `restore`, `keep`.
- **Fuori:** aggiornamenti dal fornitore (restano i riassunti in "Aggiornamenti", senza credenziali), preferiti, VPN,
  impostazioni generali (backup).

## Rete, più finestre, più dispositivi

- **Rete:** ogni client HTTP nasce da `NetworkOptions.client` (storage_core), che legge le preferenze a ogni richiesta;
  `Backend.setNetwork` le porta anche nell'isolate degli archivi, `MediaKitEngine.open` a mpv. Mai `HttpClient()` diretto.
- **FTP:** `ftpGet` (storage_core) per playlist e guide; data e dimensione fanno da `ETag`.
- **Finestre staccate:** secondo processo dell'app, senza archivi, che chiede tutto al primo su 127.0.0.1 con una chiave
  usa e getta (`detached.dart`).
- **Riquadri:** `PipSession` (`pip.dart`) tiene un `PlaybackController` per riquadro. Lo scambio non riapre i flussi:
  `EngineSlot.exchange` inverte i motori sotto i controller. Un rifiuto della sorgente ferma il riquadro senza tentativi
  automatici; se cade il grande subito dopo l'apertura di un riquadro della stessa sorgente, cede il riquadro.
- **Uscita audio:** `audio_output.dart` (matrici `pan`), scelta in `MediaKitEngine._fitAudio`. La riduzione la fa mpv; in
  automatico il riempimento serve solo con WASAPI, perché su Linux lo fanno PulseAudio e PipeWire. Su Windows e macOS la
  libmpv usata è quella completa (`third_party/README.md`); telefoni e TV hanno quella ridotta, senza `pan`, `dynaudnorm`
  e passaggio diretto: lì i comandi non si mostrano (`fullAudio`).
- **Copia unica:** `single_instance.dart`; la seconda copia passa la playlist alla prima e si chiude.
- **Sincronizzazione:** `SyncState.merge(base, locale, remoto)` in library_core, `/sync` sul server, `DeviceSync` nell'app.

## Canali protetti (DRM)

libmpv non gestisce i DRM, quindi c'è un secondo motore, usato solo per i canali che dichiarano una protezione.

- `library_core/drm.dart` legge i dati dalle proprietà di InputStream Adaptive (`license_type`/`license_key`,
  `drm_legacy`, `drm`) e dalla risposta del sidecar WorldLiveTV.
- `stream_core/drm_gateway.dart` serve su 127.0.0.1, con un codice casuale, una pagina con Shaka Player
  (`app/assets/drm/`). Fa da tramite per manifest, segmenti (ancora cifrati) e richieste di licenza, perché una pagina web
  non può mandare le intestazioni volute dalla sorgente. La pagina prende i comandi da un WebSocket.
- **La decifrazione è solo del modulo ufficiale (EME)** di chi apre la pagina: WebView2 su Windows
  (`runner/drm_view.cpp`), WebView su Android (`DrmView.kt`), su Linux e macOS una
  finestra di Chrome, Edge o Vivaldi con un profilo suo (`DrmHost.openWindow`), altrimenti il browser predefinito.
- `HybridEngine` sceglie il motore; il failover resta quello di sempre.
- Su Windows il video è una finestra di sistema sopra Flutter: la pagina gli lascia il posto (`VideoSlot`) e lo nasconde
  sotto dialoghi e menù. La finestra è disabilitata, così mouse e tasti arrivano all'app.
- Vincoli voluti: niente registrazioni né inoltro (`ServedChannel.relayable`), niente istantanee, e niente chiavi in
  chiaro se il manifest dichiara solo un DRM commerciale (`publishedKeysNotAllowed`).
- Mark next to the channel (`library_core/protection.dart`): `free`, `maybe` («DRM?»), `protected` («DRM»). For `plugin://` links the
  playlist says nothing, so `ProtectionMemory` (`protection.json`, one for the app and one for the server) remembers the outcome of each
  opening; the sidecar's `/v1/unprotected` reads the add-on's code and lists the broadcasters that never use a licence. Channels
  are never resolved in bulk, and an unknown one is never shown as free. The mark only informs: `relayable` does not look at the memory,
  so a channel that becomes free is opened, and corrected, by itself. APIs: `drm` = `yes`/`maybe`; playlist: `x-palinsestra-drm`.

## YouTube e Twitch

I due servizi permettono di mostrare i loro video altrove **solo** col loro lettore, senza niente davanti e senza toccare la
pubblicità. Quindi non si estrae mai il flusso e si riusa la strada dei canali protetti.

- `library_core/official.dart` (`OfficialVideo.of`) riconosce i link dei due siti e quelli `plugin://` dei loro addon di Kodi;
  `tv/webos/service/official.js` è lo stesso per la TV LG. Le due versioni vanno tenute uguali.
- `DrmGateway.openOfficial` serve una seconda pagina (`app/assets/drm/official.*`) con una sua politica di sicurezza: carica
  soltanto `www.youtube.com` e `player.twitch.tv`. L'app comanda pausa e volume con le API pubbliche dei due lettori.
- YouTube vuole un `Referer` e il nome dell'app (`widget_referrer`); Twitch vuole il dominio che ospita il lettore (`parent`):
  `127.0.0.1` è accettato, su qualunque porta.
- `DrmEngine.openOfficial` sceglie dove: dentro l'app (Windows, Android), nel browser (Linux, macOS), fuori (`DrmPlace.outside`:
  interfaccia TV, link che il lettore non sa aprire). Sotto la misura minima chiesta dal servizio il lettore non si mostra.
- `OfficialPane` prende il posto di tutto il riquadro del video: comandi in una striscia sopra, mai davanti.
- Il primo uso chiede conferma (`PlaybackController.askOfficial`), con i link a condizioni e privacy. Riquadri, multiview e
  finestre staccate non chiedono, quindi non li aprono.
- La VPN non vale nella pagina: con il blocco acceso il canale non si apre, e la ricerca automatica per Paese non ci prova.
- Il server non li inoltra: nella playlist resta il link di partenza, alla TV dà `official`, che si apre col telecomando.

## VPN dell'app

`vpn/` (Go) produce `palinsestra-vpn`, con wireguard-go, sing-openvpn e la pila di rete gVisor **in spazio utente**: niente
scheda di rete, driver o amministratore. Ogni configurazione in uso ha il suo processo, che offre un proxy HTTP su una porta
casuale di 127.0.0.1.

- **Dove:** `VpnService` (`backend_core`, senza Flutter) è la stessa nell'app (`VpnController`, `app/lib/src/vpn.dart`) e nel server.
- **Avvio:** gli passa configurazione, nome utente e password su stdin, mai negli
  argomenti o in un file, e ne legge lo stato in JSON da stdout. Chiuso stdin, il processo esce: non sopravvive all'app.
- **A richiesta** (`vpn/link.go`): il processo aspetta fermo; la prima richiesta al proxy collega il tunnel, 3 minuti senza
  collegamenti lo chiudono. Chi chiede aspetta fino a 12 s; poi, senza blocco, il proxy apre dalla rete normale, col blocco
  risponde 504. Così ripiego e ritorno non toccano il resto dell'app.
- **Regole:** `NetworkOptions.routes` (`NetworkRoutes`), uguali in ogni isolate e nelle finestre staccate. `NetworkOptions.via`
  esegue un lavoro per conto di `ChannelVariant.route` (canale, gruppi, playlist) con una zona di Dart: client HTTP, FTP e
  sidecar guardano da lì quale regola vale, e vince la prima. Chi apre qualcosa per un canale o una playlist **deve** usarla.
- **Cambi:** i collegamenti diretti che ora toccano a una VPN si chiudono; il player riapre solo se è cambiata la sua strada.
- **Blocco per Paese** (`packages/backend_core/lib/src/country_rescue.dart`; solo se `auto` è acceso, di partenza è spento): quando `PlaybackController` ha finito le varianti, `StreamProbe` guarda
  la risposta (451 o testo esplicito = dichiarato, 403 = possibile, altro = no, salvo i canali segnati Ⓖ nella playlist), `countriesOf` ricava il Paese del canale e
  `VpnController.through` ripete la prova dalle VPN di quel Paese (al massimo 3, regola riservata `v:<id>`). Se va, salva una
  regola del canale con `auto`; qualunque scelta dell'utente sulla sua strada vince o la cancella.
- **Processo fermo:** `proxy` nullo. Senza blocco vale la rete normale, col blocco `VpnDownException`.
- **DNS:** i nomi si risolvono nel tunnel. Fuori resta solo il nome del server VPN (e ciò che ripiega sulla rete normale).
- **mpv:** serve `httpproxy` nella lista dei protocolli di media_kit, altrimenti i segmenti HLS in https falliscono;
  `ytdl` resta spento, o un canale che non si apre verrebbe ritentato da yt-dlp fuori dalla VPN. Gli schemi non HTTP vanno
  diretti, o si rifiutano col blocco; con `no_proxy` verso nomi esterni la VPN non parte, perché mpv salterebbe il proxy.
- **Sidecar:** un processo solo; il proxy del canale va con ogni richiesta (`/v1/resolve?...&proxy=`).
- **Rete di casa:** diretta, salvo `AllowedIPs` o `route` che nominano reti private. Fuori dalle reti della VPN il proxy
  risponde 403.
- **OpenVPN** (`vpn/ovpn.go`): solo `tun`, certificati dentro il file; script, file esterni, `tap` e 2FA rifiutati o ignorati.
- **Android:** da Android 10 si eseguono solo i programmi della cartella delle librerie: il componente è dentro l'APK come
  `libpalinsestra_vpn.so` (`tools/android.sh`), estratto all'installazione (`useLegacyPackaging`). Con cgo, perché i nomi si
  cercano come fa Android. Niente `VpnService`: servirebbe solo a deviare tutto il dispositivo.
- **Server:** `VpnService` con le chiavi in `vpn-keys.json` (600). Le regole valgono per tutti; `/tv/vpn` le fa scegliere a TV e
  app collegate, `ServerVpn` (`library_core`) è il lato app.
- **TV LG** (`tv/webos/service/vpn.js`): stesse regole riscritte in JavaScript, con lo stesso componente (ARM a 32 bit, statico).
  LG vieta i moduli Node in C/C++ ma avviare un programma proprio funziona (provato su webOS con Node 20); il permesso di
  esecuzione deve essere già nell'ipk, quindi si compila da Linux o macOS. Il lettore della TV non ha un proxy: i canali da
  VPN passano da `/relay`. Stato e chiavi li salva la pagina, come le liste.
- **Dal telefono:** azione `vpn` del protocollo di gestione, uguale su TV LG (`changeVpn`) e Android (`remote_vpn.dart`). Chiavi e
  password entrano soltanto: `/api/state` non le contiene mai, e la sincronia delle playlist non porta le VPN.
- **Prove:** `tools/check.sh vpn` usa i finti server WireGuard e OpenVPN di `vpn/fake`.

## Installare su una TV
Lo stesso `palinsestra-vpn` con `{"install": true}` come prima riga diventa l'installatore (`vpn/install*.go`): così non c'è un
altro programma da distribuire. L'ipk della TV LG lo esclude (`-tags noinstaller`).

- **Android** (`install_adb.go`, `install_pair.go`): protocollo ADB riscritto quanto basta, senza il programma `adb`. Porta 5555 con
  conferma sulla TV, o debug wireless (TLS 1.3, codice, SPAKE2 su Ed25519 come BoringSSL). La chiave nasce con il processo e muore con
  lui: l'autorizzazione rimasta sulla TV non apre più niente. Alla fine `adb_enabled` a 0 e si controlla che la porta sia chiusa.
- **LG** (`install_lg.go`): chiave da `:9991`, SSH su `:9922` come `prisoner`, poi gli stessi comandi di `ares-install`.
- **Ricerca** (`install_scan.go`): porte note su ogni indirizzo della rete; il debug wireless usa porte casuali, chieste con mDNS
  anche a ogni indirizzo (telefoni e container spesso non ricevono il multicast).
- **Limiti voluti:** solo indirizzi di casa e solo i pacchetti di Palinsestra, letti dal manifesto del file.
- **Sopra:** `TvInstaller` (`backend_core`) è lo stesso per l'app (`InstallPage`) e il server (`/v1/installer`). I file stanno in
  `installers/` nella cartella dei dati; su Android c'è anche l'APK dell'app stessa. `DownloadPage` è la pagina del codice QR
  (porta 8756 nell'app, `/installa` nel server).
- **Prove:** `PALINSESTRA_TEST_ADB=/percorso/adb go test -run RealADB .` fa parlare la TV finta con il programma vero di Google.
- Negozi e download pubblico: [DISTRIBUZIONE.md](DISTRIBUZIONE.md).

## Aggiornamenti dell'app
Niente pacchetti pronti: il repository è senza release. Gli script d'installazione scrivono `install.json` (clone,
commit, data) dentro l'app; `app/lib/src/updater.dart` fa `git fetch` in quel clone e guarda se tra quel commit e il ramo
remoto cambia qualcosa che finisce nell'app. Per installare lancia lo stesso script con `PALINSESTRA_UPDATE_DIR` (stato e
messaggi) e `PALINSESTRA_UPDATE_PID`: lo script compila a priorità bassa, scrive `ready`, aspetta che l'app si chiuda,
scambia le cartelle (con ritorno indietro) e, se trova il file `restart`, la riapre. Le credenziali restano quelle di Git o
di `gh`: il controllo non apre mai finestre che le chiedono. Se la cronologia pubblicata è stata riscritta e il commit
installato non è più un antenato del ramo remoto, le novità si contano dalla data dell'installazione; lo script poi si
riallinea da solo (`install/aggiorna.sh`). Nell'interfaccia: `UpdateButton` nella barra (sempre visibile sul computer),
`UpdateNotice` sopra i canali, `UpdateSection` in Impostazioni e nella finestra dei menù; su telefoni e TV `MobileUpdateInfo`.

## Aggiornamenti del server
Gli script scrivono `install.json` accanto al programma (commit, data, `linux` o `docker`, comando per aggiornare a mano; con
Docker passa dall'argomento di build `PALINSESTRA_INSTALL`). `server/lib/src/updates.dart` chiede all'API pubblica di GitHub i
commit successivi a quella data nelle cartelle che finiscono nel server, ogni `updateHours` ore: per data e non per antenati,
quindi regge una cronologia riscritta. Il server non ha permessi per aggiornarsi: «Aggiorna adesso» scrive solo il file vuoto
`update-request` tra i dati; `palinsestra-update.path` (systemd) lo vede e avvia da amministratore `palinsestra-update.service`,
che esegue sempre e solo `install/server-linux.sh --update`. Passi ed esito stanno in `/var/lib/palinsestra-update`, che il
server può solo leggere. La richiesta è rifiutata durante una registrazione. In Docker la pagina mostra il comando.

## Limiti noti

- VPN: non su iPhone e iPad; niente UDP, RTP, RTSP o RTMP da Internet; il modulo DRM può collegarsi per conto suo.

- YouTube e Twitch: niente registrazione, riquadri, tracce, VPN; non su iPhone e iPad.
- Canali protetti: niente SmoothStreaming (Shaka Player non lo legge), niente FairPlay su iPhone e iPad.
