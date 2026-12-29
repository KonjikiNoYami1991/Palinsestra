// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

/// Pagina di amministrazione: tre risorse statiche, senza dipendenze né
/// richieste verso l'esterno. I dati arrivano dall'API e si scrivono sempre
/// come testo (`textContent`), mai come HTML.
library;

const adminHtml = '''
<!DOCTYPE html>
<html lang="it">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="dark light">
<title>Palinsestra Server</title>
<link rel="stylesheet" href="admin.css">
</head>
<body>
<header><h1>Palinsestra Server</h1><button id="logout" hidden>Esci</button></header>
<p id="message" role="status" aria-live="polite"></p>
<main>
<form id="login">
  <h2>Accesso</h2>
  <label for="token">Token di amministrazione</label>
  <input id="token" type="password" autocomplete="current-password" required aria-describedby="token-help">
  <p id="token-help">È nel file <code>server-token</code> della cartella dei dati, oppure in <code>PALINSESTRA_TOKEN</code>.</p>
  <button>Entra</button>
</form>
<div id="panel" hidden>
  <section aria-labelledby="h-links">
    <h2 id="h-links">Indirizzi per i player</h2>
    <p>Incollali in Kodi, VLC o in qualsiasi lettore. Chi li ha può guardare i canali, ma non cambiare le impostazioni.</p>
    <label for="playlist-url">Playlist M3U</label>
    <div class="row"><input id="playlist-url" readonly><button type="button" data-copy="playlist-url">Copia playlist</button></div>
    <label for="guide-url">Guida XMLTV</label>
    <div class="row"><input id="guide-url" readonly><button type="button" data-copy="guide-url">Copia guida</button></div>
  </section>
  <section aria-labelledby="h-users">
    <h2 id="h-users">Utenti</h2>
    <p>Facoltativi: ognuno ha i suoi indirizzi e vede solo ciò che gli interessa. Gli indirizzi qui sopra restano per tutti e mostrano tutto.</p>
    <ul id="users"></ul>
    <form id="edit-user" hidden aria-labelledby="h-edit-user">
      <h3 id="h-edit-user" tabindex="-1"></h3>
      <label for="user-playlist">La sua playlist M3U</label>
      <div class="row"><input id="user-playlist" readonly><button type="button" data-copy="user-playlist">Copia playlist</button></div>
      <label for="user-guide">La sua guida XMLTV</label>
      <div class="row"><input id="user-guide" readonly><button type="button" data-copy="user-guide">Copia guida</button></div>
      <label for="user-rename">Nome</label>
      <input id="user-rename" required maxlength="60" autocomplete="off">
      <label class="check"><input type="checkbox" id="user-recordings"> Vede le registrazioni</label>
      <label class="check"><input type="checkbox" id="user-films"> Vede film e serie</label>
      <label class="check"><input type="checkbox" id="user-record"> Può registrare, dalle TV e dalle app collegate con il suo indirizzo</label>
      <label class="check"><input type="checkbox" id="user-providerLinks"> Vede il link originale dei canali, con le credenziali del tuo abbonamento se ci sono</label>
      <fieldset>
        <legend>Gruppi da nascondere (con i loro sottogruppi)</legend>
        <div id="user-groups"></div>
      </fieldset>
      <button>Salva preferenze</button>
      <button type="button" id="user-token" class="plain">Cambia i suoi indirizzi</button>
      <button type="button" id="user-close" class="plain">Chiudi</button>
    </form>
    <form id="add-user">
      <h3>Aggiungi un utente</h3>
      <label for="user-name">Nome</label>
      <input id="user-name" required maxlength="60" autocomplete="off">
      <button>Aggiungi utente</button>
    </form>
  </section>
  <section aria-labelledby="h-tv">
    <h2 id="h-tv">Collega una TV</h2>
    <p>Sulla TV LG apri l'app Palinsestra, oppure <code id="tv-url"></code> nel browser; su Android TV, Fire TV e nelle altre app scegli «Aggiungi playlist», «Server Palinsestra» e poi «Collega con un codice». Compare un codice di sei cifre da scrivere qui. La TV potrà anche registrare (per un utente, se glielo permetti). Una TV collegata prima di questa versione va ricollegata.</p>
    <form id="pair-tv">
      <label for="tv-code">Codice mostrato dalla TV</label>
      <input id="tv-code" required inputmode="numeric" maxlength="9" autocomplete="off">
      <label for="tv-user">Chi la usa</label>
      <select id="tv-user"></select>
      <button>Collega la TV</button>
    </form>
  </section>
  <section aria-labelledby="h-devices">
    <h2 id="h-devices">Dispositivi con le stesse playlist</h2>
    <p>TV LG, Android TV, telefoni e computer dove Palinsestra ha le sue playlist: il server le tiene uguali alle proprie, nei due sensi, con gruppi e ordine dei canali. Se un dispositivo è spento, le modifiche gli arrivano quando riapre Palinsestra. Non serve a chi guarda già dal server: vedrebbe tutto doppio.</p>
    <ul id="devices"></ul>
    <button type="button" id="device-sync" class="plain" hidden>Confronta adesso</button>
    <h3>Associa un dispositivo</h3>
    <p>Lì apri Palinsestra e fatti mostrare il codice: sulla TV LG «Gestisci dal telefono o dal computer», altrove Impostazioni › Altri dispositivi › Collega un dispositivo.</p>
    <ul id="found"></ul>
    <button type="button" id="device-search">Cerca in rete</button>
    <form id="add-device">
      <label for="device-address">Indirizzo (lo riempie la ricerca, o scrivilo a mano: è quello mostrato col codice)</label>
      <input id="device-address" required autocomplete="off" autocapitalize="none" spellcheck="false" placeholder="192.168.1.50">
      <label for="device-code">Codice di sei cifre</label>
      <input id="device-code" required inputmode="numeric" maxlength="9" autocomplete="off">
      <label class="check"><input type="checkbox" id="device-keep" checked> Tieni uguali le playlist</label>
      <label class="check"><input type="checkbox" id="device-own"> Ma gruppi nascosti, ordine e playlist spente li decide il dispositivo</label>
      <p>La prima volta le playlist si uniscono, senza doppioni e senza cancellare nulla; dove le scelte sono diverse valgono quelle del server. Al dispositivo arrivano anche indirizzi e password, senza cifratura: fallo solo nella rete di casa. Chi lo usa vede tutto, anche i gruppi che hai nascosto a un utente: per lui usa «Collega una TV».</p>
      <button>Associa</button>
    </form>
  </section>
  <section aria-labelledby="h-install">
    <h2 id="h-install">Installa Palinsestra su TV e telefoni</h2>
    <p id="install-missing" class="bad" hidden>A questo server manca il componente per installare: aggiornalo.</p>
    <p>Senza chiavette. Prima dai al server i file d'installazione: <code>palinsestra-standard.apk</code> (Android 10 e successivi), <code>palinsestra-legacy.apk</code> (Android 8 e 9, Fire OS 7) e il file <code>.ipk</code> per le TV LG. Sceglie lui quello giusto.</p>
    <ul id="install-files"></ul>
    <label for="install-file">Aggiungi o sostituisci un file</label>
    <input type="file" id="install-file" accept=".apk,.ipk">
    <h3>Telefoni, tablet e app Downloader</h3>
    <p>Apri dal dispositivo, nella rete di casa: <a id="install-url" href="installa/"></a></p>
    <h3>TV</h3>
    <label for="install-kind">Che TV è</label>
    <select id="install-kind"><option value="androidTv">Android TV, Google TV o box</option><option value="fireTv">Fire TV</option><option value="lg">TV LG</option></select>
    <ol id="install-steps"></ol>
    <button type="button" id="install-search">Cerca le TV pronte</button>
    <ul id="install-targets"></ul>
    <form id="install-form">
      <label for="install-address">Indirizzo della TV (lo riempie la ricerca)</label>
      <input id="install-address" required autocomplete="off" inputmode="decimal" placeholder="192.168.1.50">
      <div id="install-code-field">
        <label for="install-code" id="install-code-label"></label>
        <input id="install-code" autocomplete="off" autocapitalize="none" spellcheck="false">
      </div>
      <div id="install-port-field">
        <label for="install-port">Porta accanto al codice (vuota: la trovo io)</label>
        <input id="install-port" inputmode="numeric" autocomplete="off">
      </div>
      <label class="check" id="install-off-field"><input type="checkbox" id="install-off" checked> Alla fine spegni il debug sulla TV</label>
      <button id="install-go">Installa</button>
    </form>
    <p id="install-state" role="status"></p>
  </section>
  <section aria-labelledby="h-sources">
    <h2 id="h-sources">Playlist</h2>
    <ul id="sources"></ul>
    <button type="button" id="refresh">Aggiorna tutte</button>
    <button type="button" id="open-lists" class="plain">Gruppi e ordine dei canali</button>
    <form id="add-source">
      <h3>Aggiungi una playlist</h3>
      <label for="source-name">Nome</label>
      <input id="source-name" maxlength="200" autocomplete="off">
      <label for="source-location">Indirizzo, o file nella cartella delle playlist</label>
      <input id="source-location" required autocomplete="off">
      <button>Aggiungi playlist</button>
    </form>
    <h3>Oppure: le liste di WorldLiveTV</h3>
    <p>Canali gratuiti, scelti per liste e gruppi: nessun link da cercare. WorldLiveTV è un progetto separato da Palinsestra e funziona dall'Italia. Serve il suo componente sul server.</p>
    <button type="button" id="wl-open" class="plain">Scegli o cambia le liste di WorldLiveTV</button>
    <form id="wl-form" hidden>
      <div id="wl-lists"></div>
      <button>Aggiungi le liste scelte</button>
    </form>
  </section>
  <section aria-labelledby="h-channels">
    <h2 id="h-channels">Canali e link</h2>
    <p>Il link del server va bene per ogni lettore di casa. Quello originale è del fornitore: può contenere utente e password, e all'inizio sono coperti.</p>
    <form id="find-channel" role="search">
      <label for="channel-text">Cerca un canale o un gruppo</label>
      <div class="row"><input id="channel-text" type="search" autocomplete="off"><button>Cerca</button></div>
    </form>
    <p id="channel-count" role="status"></p>
    <ul id="channels"></ul>
    <button type="button" id="channel-more" class="plain" hidden>Mostra altri</button>
  </section>
  <section aria-labelledby="h-vpn">
    <h2 id="h-vpn">VPN</h2>
    <p>Il server può far passare da una VPN solo ciò che scegli: vale per tutti i dispositivi collegati, TV comprese. Serve il file <code>.ovpn</code> o <code>.conf</code> del tuo servizio.</p>
    <p id="vpn-problem" class="bad" hidden></p>
    <ul id="vpns"></ul>
    <h3>Che cosa ci passa</h3>
    <label for="vpn-everything">Tutto il resto passa da</label>
    <select id="vpn-everything"></select>
    <ul id="vpn-rules"></ul>
    <form id="add-vpn-rule">
      <label for="vpn-target">Canale, gruppo o playlist</label>
      <input id="vpn-target" list="vpn-targets" required autocomplete="off">
      <datalist id="vpn-targets"></datalist>
      <label for="vpn-via">Passa da</label>
      <select id="vpn-via"></select>
      <button>Salva la scelta</button>
    </form>
    <label class="check"><input type="checkbox" id="vpn-enabled"> VPN accese</label>
    <label class="check"><input type="checkbox" id="vpn-auto" aria-describedby="vpn-auto-note"> Se un canale non è disponibile da qui, trova da sola la VPN giusta</label>
    <p id="vpn-auto-note">Usala solo per i canali che hai il diritto di vedere anche da qui, per esempio con il tuo abbonamento mentre sei in viaggio.</p>
    <form id="add-vpn">
      <h3>Aggiungi una VPN</h3>
      <label for="vpn-file">File .ovpn o .conf</label>
      <input id="vpn-file" type="file" required>
      <label for="vpn-name">Nome (vuoto = quello del file)</label>
      <input id="vpn-name" maxlength="200" autocomplete="off">
      <label for="vpn-user">Nome utente, se la VPN lo chiede (spesso non è l'email dell'abbonamento)</label>
      <input id="vpn-user" autocomplete="off">
      <label for="vpn-password">Password, se la VPN la chiede</label>
      <input id="vpn-password" type="password" autocomplete="off">
      <button>Aggiungi VPN</button>
    </form>
  </section>
  <section aria-labelledby="h-guides">
    <h2 id="h-guides">Guide EPG</h2>
    <ul id="guides"></ul>
    <form id="add-guide">
      <h3>Aggiungi una guida</h3>
      <label for="guide-name">Nome</label>
      <input id="guide-name" required maxlength="200" autocomplete="off">
      <label for="guide-location">Indirizzo XMLTV</label>
      <input id="guide-location" required autocomplete="off">
      <button>Aggiungi guida</button>
    </form>
  </section>
  <section aria-labelledby="h-streams">
    <h2 id="h-streams">In visione adesso</h2>
    <ul id="streams"></ul>
  </section>
  <section aria-labelledby="h-recordings">
    <h2 id="h-recordings">Registrazioni</h2>
    <p id="space"></p>
    <ul id="recordings"></ul>
    <form id="add-recording">
      <h3>Registra un canale</h3>
      <p id="rec-margins"></p>
      <label for="rec-channel">Canale</label>
      <input id="rec-channel" list="rec-channels" required autocomplete="off">
      <datalist id="rec-channels"></datalist>
      <label for="rec-title">Titolo (vuoto = quello della guida)</label>
      <input id="rec-title" maxlength="200" autocomplete="off">
      <label for="rec-start">Inizio (vuoto = adesso)</label>
      <input id="rec-start" type="datetime-local">
      <label for="rec-minutes">Durata in minuti</label>
      <input id="rec-minutes" type="number" min="1" max="1440" value="60" required>
      <button>Registra</button>
    </form>
  </section>
  <section aria-labelledby="h-rules">
    <h2 id="h-rules">Registrazioni automatiche</h2>
    <p>Una regola cerca un titolo nella guida e registra da sola ogni nuova puntata dei prossimi 7 giorni. Le repliche si saltano.</p>
    <ul id="rules"></ul>
    <form id="add-rule">
      <h3 id="h-add-rule">Nuova regola</h3>
      <label for="rule-text">Titolo da cercare</label>
      <input id="rule-text" required maxlength="200" autocomplete="off">
      <label for="rule-match">Il titolo</label>
      <select id="rule-match"><option value="contains">contiene queste parole</option><option value="startsWith">inizia così</option><option value="exact">è proprio questo</option></select>
      <label class="check"><input type="checkbox" id="rule-everywhere"> Cerca anche in sottotitolo e trama</label>
      <label for="rule-channel">Solo su un canale (vuoto = tutti)</label>
      <input id="rule-channel" list="rec-channels" autocomplete="off">
      <fieldset>
        <legend>Giorni (nessuno = tutti)</legend>
        <div id="rule-days" class="days"></div>
      </fieldset>
      <label for="rule-from">Inizia dalle (facoltativo)</label>
      <input id="rule-from" type="time">
      <label for="rule-to">e non oltre le (facoltativo)</label>
      <input id="rule-to" type="time">
      <label for="rule-keep">Registrazioni da tenere: le più vecchie si eliminano (0 = tutte)</label>
      <input id="rule-keep" type="number" min="0" max="1000" value="0" required>
      <button type="button" id="rule-preview" class="plain">Che cosa registrerebbe?</button>
      <button>Salva regola</button>
      <ul id="rule-found" hidden></ul>
    </form>
  </section>
  <section aria-labelledby="h-settings">
    <h2 id="h-settings">Impostazioni generali</h2>
    <p>Valgono per tutti e da subito, senza riavviare. Un campo vuoto torna al valore di partenza.</p>
    <form id="settings">
      <label for="set-recordingsDir">Cartella delle registrazioni</label>
      <input id="set-recordingsDir" autocomplete="off" aria-describedby="set-dir-help">
      <p id="set-dir-help">Percorso intero sul server. Con Docker la cartella va prima collegata al container. Le registrazioni già fatte restano dove sono e continuano a comparire.</p>
      <label for="set-minFreeGb">Spazio da lasciare sempre libero (GB)</label>
      <input id="set-minFreeGb" type="number" min="1" max="100000">
      <label for="set-marginBefore">Minuti in più prima di ogni registrazione (0 = nessuno)</label>
      <input id="set-marginBefore" type="number" min="0" max="60" aria-describedby="set-margin-help">
      <label for="set-marginAfter">Minuti in più dopo ogni registrazione (0 = nessuno)</label>
      <input id="set-marginAfter" type="number" min="0" max="180" aria-describedby="set-margin-help">
      <p id="set-margin-help">Per i programmi che cominciano prima o finiscono tardi. Valgono per le prossime registrazioni: quelle già in elenco non cambiano.</p>
      <label for="set-backupHours">Backup automatico ogni quante ore (0 = mai)</label>
      <input id="set-backupHours" type="number" min="0" max="2160">
      <label for="set-backupKeep">Copie di backup da tenere</label>
      <input id="set-backupKeep" type="number" min="1" max="365">
      <button>Salva impostazioni</button>
    </form>
  </section>
  <section aria-labelledby="h-backups">
    <h2 id="h-backups">Backup</h2>
    <ul id="backups"></ul>
    <button type="button" id="backup">Fai un backup adesso</button>
  </section>
</div>
</main>
<script src="admin.js"></script>
</body>
</html>
''';

const adminCss = '''
:root { color-scheme: dark light; --bg: #12161c; --card: #1c222b; --text: #eef1f5; --soft: #b4bdc9; --line: #7a8696; --accent: #7cc4ff; --on-accent: #06243a; --bad: #ffb0a6; }
@media (prefers-color-scheme: light) { :root { --bg: #f3f5f8; --card: #fff; --text: #171c22; --soft: #4a5564; --line: #6b7685; --accent: #0b5c99; --on-accent: #fff; --bad: #a3261a; } }
* { box-sizing: border-box; }
body { margin: 0 auto; max-width: 60rem; padding: 1rem; background: var(--bg); color: var(--text); font: 1rem/1.5 system-ui, sans-serif; }
header { display: flex; align-items: center; justify-content: space-between; gap: 1rem; }
h1 { font-size: 1.5rem; } h2 { font-size: 1.2rem; margin-top: 0; } h3 { font-size: 1rem; margin: 1.5rem 0 0; }
section, #login { background: var(--card); border-radius: .75rem; padding: 1.25rem; margin: 0 0 1rem; }
p { color: var(--soft); max-width: 65ch; } #message:empty { display: none; } #message { color: var(--text); } .bad { color: var(--bad) !important; }
label { display: block; margin: .75rem 0 .25rem; }
input, select { width: 100%; min-height: 3rem; padding: .5rem .75rem; font: inherit; color: inherit; background: var(--bg); border: 1px solid var(--line); border-radius: .5rem; }
input[type=checkbox] { width: 1.5rem; height: 1.5rem; min-height: 0; margin: 0; flex: none; accent-color: var(--accent); }
.check { display: flex; align-items: center; gap: .75rem; min-height: 3rem; margin: 0; overflow-wrap: anywhere; }
fieldset { margin: .75rem 0 0; border: 1px solid var(--line); border-radius: .5rem; } #user-groups { max-height: 20rem; overflow-y: auto; }
button { min-height: 3rem; padding: .5rem 1rem; margin-top: .75rem; font: inherit; font-weight: 600; color: var(--on-accent); background: var(--accent); border: 0; border-radius: .5rem; cursor: pointer; }
li button, .plain { color: var(--text); background: transparent; border: 1px solid var(--line); }
li button { margin: 0; }
button:disabled { opacity: .6; cursor: progress; }
:focus-visible { outline: 3px solid var(--accent); outline-offset: 2px; }
.days { display: flex; flex-wrap: wrap; gap: 0 1.25rem; }
.row { display: flex; gap: .5rem; } .row button { margin: 0; flex: none; }
ul { list-style: none; margin: 0; padding: 0; }
li { display: flex; flex-wrap: wrap; align-items: center; gap: .5rem; padding: .75rem 0; border-bottom: 1px solid color-mix(in srgb, var(--line) 40%, transparent); }
li div { flex: 1 1 16rem; min-width: 0; overflow-wrap: anywhere; } li small { display: block; color: var(--soft); font-size: .9rem; }
[hidden] { display: none !important; }
.links { flex: 1 1 100%; padding: .25rem 0 .5rem; } .links p { margin: .75rem 0 .25rem; } .links code { display: block; padding: .5rem .75rem; background: var(--bg); border: 1px solid var(--line); border-radius: .5rem; overflow-wrap: anywhere; user-select: all; }
.links button { margin: .5rem .5rem 0 0; }
@media (max-width: 32rem) { .row { flex-direction: column; } }
''';

const adminJs = r'''
'use strict';
const $ = (id) => document.getElementById(id);
const KEY = 'palinsestra-token';
let timer = null;

function say(text, bad) {
  $('message').textContent = text;
  $('message').className = bad ? 'bad' : '';
}

async function api(method, path, body) {
  const res = await fetch('v1/' + path, {
    method,
    headers: { Authorization: 'Bearer ' + (sessionStorage.getItem(KEY) || '') },
    body: body ? JSON.stringify(body) : undefined,
  });
  const data = await res.json().catch(() => ({}));
  if (res.status === 401) logout();
  if (!res.ok) throw new Error(data.message || 'Errore ' + res.status);
  return data;
}

const when = (t) => t ? new Date(t).toLocaleString('it-IT', { dateStyle: 'short', timeStyle: 'short' }) : 'mai';
const size = (n) => n > 1e9 ? (n / 1e9).toFixed(1) + ' GB' : (n / 1e6).toFixed(1) + ' MB';

function list(id, items, empty) {
  const ul = $(id);
  // Il focus resta sul pulsante appena usato anche se l'elenco si ridisegna.
  const focused = ul.contains(document.activeElement) ? document.activeElement.getAttribute('aria-label') : null;
  ul.replaceChildren(...(items.length ? items : [{ title: empty }]).map((item) => {
    const li = document.createElement('li');
    const box = document.createElement('div');
    box.append(item.title);
    for (const [text, bad] of item.lines || []) {
      const s = document.createElement('small');
      s.textContent = text;
      if (bad) s.className = 'bad';
      box.append(s);
    }
    li.append(box);
    for (const [label, action] of item.actions || []) {
      const b = document.createElement('button');
      b.type = 'button';
      b.textContent = label;
      b.setAttribute('aria-label', label + ' ' + item.title);
      b.onclick = () => run(b, action);
      li.append(b);
    }
    return li;
  }));
  if (focused) for (const b of ul.querySelectorAll('button')) if (b.getAttribute('aria-label') === focused) b.focus();
}

async function run(button, action) {
  button.disabled = true;
  say('Un momento…');
  try { say(await action() || 'Fatto.'); await load(); }
  catch (e) { say(e.message, true); }
  finally { button.disabled = false; }
}

// Stima a 8 Mbit/s, tipica di un canale HD.
function showSpace(s) {
  const spare = s.free - s.minFree;
  const hours = Math.floor(spare / 3.6e9);
  $('space').className = s.free === null || spare < 0 ? 'bad' : '';
  $('space').textContent = s.free === null ? 'Non riesco a leggere lo spazio libero: le registrazioni sono sospese.'
    : 'Spazio libero: ' + size(s.free) + '. ' + (spare < 0
      ? 'Troppo poco: le registrazioni sono sospese finché non superi ' + size(s.minFree) + '.'
      : 'Bastano per ' + (hours < 1 ? 'meno di un\'ora' : 'circa ' + hours + (hours === 1 ? ' ora' : ' ore')) + ' in HD, lasciando liberi ' + size(s.minFree) + '.');
}

function showStatus(s) {
  showSpace(s.recordingSpace);
  $('playlist-url').value = s.playlistUrl;
  $('guide-url').value = s.guideUrl;
  list('streams', s.streams.map((x) => ({
    title: x.name,
    lines: [[x.source + ' · ' + (x.clients === 1 ? '1 dispositivo' : x.clients + ' dispositivi') + ' · ' + size(x.bytes) + ' · dalle ' + when(x.since)]],
  })), 'Nessuno sta guardando.');
}

const states = { scheduled: 'In programma', recording: 'In registrazione', done: 'Finita', failed: 'Non riuscita' };
let channels = [];

function margins(before, after) {
  const parts = [...(before > 0 ? [before + ' min prima'] : []), ...(after > 0 ? [after + ' min dopo'] : [])];
  return parts.length ? 'più ' + parts.join(' e ') : '';
}

const qualities = { good: 'Flusso buono', fair: 'Flusso con qualche problema', poor: 'Flusso con molti problemi' };
const mbit = (n) => (n / 1e6).toFixed(1).replace('.', ',') + ' Mbit/s';

function health(r) {
  if (!r.quality) return [];
  return [[[
    r.paused ? 'In pausa' : qualities[r.quality],
    ...(r.state === 'recording' && r.rate ? ['adesso ' + mbit(r.rate)] : []),
    ...(r.averageRate ? ['media ' + mbit(r.averageRate)] : []),
    ...(r.holeCount ? [r.holeCount + (r.holeCount === 1 ? ' interruzione' : ' interruzioni') + ', ' + r.lostSeconds + ' s persi'] : []),
    ...(r.streamErrors ? [r.streamErrors + ' errori nel flusso'] : []),
  ].join(' · ')]];
}

function showRecordings(all) {
  list('recordings', all.map((r) => ({
    title: r.title,
    lines: [
      [states[r.state] + ' · ' + r.channel + ' · ' + when(r.start) + ' – ' + when(r.stop) + ' · ' + size(r.bytes)],
      ...(margins(Math.round(r.before / 60), Math.round(r.after / 60)) ? [[margins(Math.round(r.before / 60), Math.round(r.after / 60))]] : []),
      ...health(r),
      ...(r.error ? [[r.error, true]] : []),
    ],
    actions: [
      ...(r.url ? [['Scarica', async () => { location.href = r.url; return 'Scaricamento avviato.'; }]] : []),
      ...(r.state === 'recording' ? [[r.paused ? 'Riprendi' : 'Pausa', () => api('POST', 'recordings/' + r.id + (r.paused ? '/resume' : '/pause')).then(() => r.paused ? 'Registrazione ripresa.' : 'Registrazione in pausa: questo tratto non resta nel file.')]] : []),
      ...(r.state === 'recording' ? [['Ferma', () => api('POST', 'recordings/' + r.id + '/stop').then(() => 'Registrazione fermata.')]] : []),
      ['Elimina', () => remove('«' + r.title + '», file compreso', 'recordings/' + r.id)],
    ],
  })), 'Nessuna registrazione.');
}

// Nomi uguali distinti dal gruppo.
async function loadChannels() {
  channels = (await api('GET', 'channels')).map((c) => ({ id: c.id, name: c.name, group: c.group.join(' › '), variants: c.variants, label: c.name + ' — ' + c.group.join(' › ') }));
  $('rec-channels').replaceChildren(...channels.map((c) => { const o = document.createElement('option'); o.value = c.label; return o; }));
}

// Al massimo 50 righe per volta: una playlist può avere decine di migliaia di canali.
let shownChannels = 0;
function showChannels(more) {
  const words = $('channel-text').value.toLowerCase().split(/\s+/).filter(Boolean);
  const found = channels.filter((c) => words.every((w) => c.label.toLowerCase().includes(w)));
  if (!more) { shownChannels = 0; $('channels').replaceChildren(); }
  const rows = found.slice(shownChannels, shownChannels + 50).map(channelRow);
  $('channels').append(...rows);
  shownChannels += rows.length;
  $('channel-count').textContent = found.length ? shownChannels + ' di ' + found.length + (found.length === 1 ? ' canale' : ' canali') : 'Nessun canale trovato.';
  $('channel-more').hidden = shownChannels >= found.length;
  if (more && rows.length) rows[0].querySelector('button').focus();
}

function plainButton(text, label, action) {
  const b = document.createElement('button');
  b.type = 'button';
  b.textContent = text;
  b.setAttribute('aria-label', label);
  b.onclick = action;
  return b;
}

function channelRow(c) {
  const li = document.createElement('li'), box = document.createElement('div'), group = document.createElement('small');
  group.textContent = c.group + (c.variants > 1 ? ' · ' + c.variants + ' versioni' : '');
  box.append(c.name, group);
  const links = document.createElement('div');
  links.className = 'links';
  links.hidden = true;
  const b = plainButton('Link', 'Link di ' + c.name, async () => {
    if (links.hidden) {
      b.disabled = true;
      // Fuori da v1: lo stesso indirizzo che usano le TV e le app.
      try { drawLinks(links, c, (await api('GET', '../tv/link?channel=' + encodeURIComponent(c.id))).versions, false); }
      catch (e) { say(e.message, true); return; }
      finally { b.disabled = false; }
    }
    links.hidden = !links.hidden;
    b.setAttribute('aria-expanded', String(!links.hidden));
    if (!links.hidden) b.focus();
  });
  b.setAttribute('aria-expanded', 'false');
  li.append(box, b, links);
  return li;
}

function drawLinks(box, c, versions, open) {
  const parts = [];
  for (const v of versions) {
    const of = versions.length > 1 ? ' · ' + v.name + ' (' + v.source + ')' : '';
    for (const [what, full, hidden] of [['Link del server', v.server, v.serverHidden], ['Link originale', v.url, v.hidden]]) {
      const p = document.createElement('p');
      p.textContent = what + of;
      parts.push(p);
      if (!full) { p.textContent += ': non c\'è, il server non può inoltrare questo canale.'; continue; }
      const code = document.createElement('code');
      code.textContent = open ? full : hidden;
      parts.push(code, plainButton('Copia', 'Copia ' + what.toLowerCase() + ' di ' + c.name + of, () => copyText(full, full === hidden ? 'Copiato.' : 'Copiato per intero: contiene credenziali, dallo solo a chi ti fidi.')));
    }
  }
  if (versions.some((v) => v.url !== v.hidden || v.server !== v.serverHidden)) {
    const b = plainButton(open ? 'Copri' : 'Mostra tutto', (open ? 'Copri le credenziali di ' : 'Mostra tutto il link di ') + c.name, () => {
      drawLinks(box, c, versions, !open);
      box.lastElementChild.focus();
    });
    parts.push(b);
  }
  box.replaceChildren(...parts);
}

async function copyText(text, done) {
  try { await navigator.clipboard.writeText(text); return say(done); } catch { /* In http gli appunti moderni non ci sono. */ }
  const back = document.activeElement, field = document.createElement('textarea');
  field.value = text;
  document.body.append(field);
  field.select();
  const ok = document.execCommand('copy');
  field.remove();
  back.focus();
  say(ok ? done : 'Copia non riuscita: seleziona il link e premi Ctrl+C.', !ok);
}

$('find-channel').onsubmit = async (e) => {
  e.preventDefault();
  const b = e.submitter;
  if (b) b.disabled = true;
  try { await loadChannels(); showChannels(false); say(''); }
  catch (x) { say(x.message, true); }
  finally { if (b) b.disabled = false; }
};
$('channel-more').onclick = () => showChannels(true);

const dayNames = ['lunedì', 'martedì', 'mercoledì', 'giovedì', 'venerdì', 'sabato', 'domenica'];
$('rule-days').replaceChildren(...dayNames.map((d, i) => {
  const label = document.createElement('label');
  const box = document.createElement('input');
  label.className = 'check';
  box.type = 'checkbox';
  box.value = i + 1;
  label.append(box, d);
  return label;
}));
const hm = (m) => String(Math.floor(m / 60)).padStart(2, '0') + ':' + String(m % 60).padStart(2, '0');

function showRules(all) {
  list('rules', all.map((r) => ({
    title: r.text,
    lines: [
      [[
        { contains: 'nel titolo', startsWith: 'a inizio titolo', exact: 'titolo esatto' }[r.match] + (r.everywhere ? ' o nella trama' : ''),
        r.channel || 'tutti i canali',
        r.days.length ? r.days.map((d) => dayNames[d - 1]).join(', ') : 'tutti i giorni',
        ...(r.fromMinute !== undefined || r.toMinute !== undefined ? ['dalle ' + hm(r.fromMinute ?? 0) + ' alle ' + hm(r.toMinute ?? 1439)] : []),
        ...(r.keep ? ['tiene le ultime ' + r.keep] : []),
      ].join(' · ')],
      [r.enabled ? 'In programma: ' + r.planned : 'Spenta'],
    ],
    actions: [
      [r.enabled ? 'Spegni' : 'Accendi', () => api('PUT', 'rules/' + r.id, { ...r, enabled: !r.enabled }).then(() => 'Fatto.')],
      ['Elimina', () => remove('la regola «' + r.text + '»? Le registrazioni già fatte restano', 'rules/' + r.id)],
    ],
  })), 'Nessuna regola.');
}

function findChannel(text) {
  text = text.trim().toLowerCase();
  const c = channels.find((c) => c.label.toLowerCase() === text) || channels.find((c) => c.label.toLowerCase().startsWith(text));
  if (!c) throw new Error('Canale non trovato: sceglilo dall\'elenco.');
  return c;
}

function readRule() {
  const minutes = (id) => { const v = $(id).value; return v ? Number(v.slice(0, 2)) * 60 + Number(v.slice(3, 5)) : null; };
  return {
    text: $('rule-text').value,
    match: $('rule-match').value,
    everywhere: $('rule-everywhere').checked,
    channelId: $('rule-channel').value.trim() ? findChannel($('rule-channel').value).id : null,
    days: [...$('rule-days').querySelectorAll('input:checked')].map((b) => Number(b.value)),
    fromMinute: minutes('rule-from'),
    toMinute: minutes('rule-to'),
    keep: Number($('rule-keep').value),
  };
}

let editing = null;

function showUsers(all) {
  const chosen = $('tv-user').value;
  $('tv-user').replaceChildren(new Option('Tutti (vede ogni canale)', ''), ...all.map((u) => new Option(u.name, u.id)));
  if (all.some((u) => u.id === chosen)) $('tv-user').value = chosen;
  $('tv-url').textContent = location.origin + '/tv';
  list('users', all.map((u) => ({
    title: u.name,
    lines: [[(u.hiddenGroups.length ? (u.hiddenGroups.length === 1 ? '1 gruppo nascosto' : u.hiddenGroups.length + ' gruppi nascosti') : 'Vede tutti i canali') + (u.recordings ? '' : ' · senza registrazioni') + (u.films ? '' : ' · senza film e serie') + (u.record ? '' : ' · non può registrare') + (u.providerLinks ? ' · vede i link originali' : '')]],
    actions: [
      ['Indirizzi e preferenze', () => editUser(u)],
      ['Elimina', async () => {
        const done = await remove('l\'utente «' + u.name + '»? I suoi indirizzi smetteranno di funzionare', 'users/' + u.id);
        if (editing === u.id && done === 'Eliminata.') closeUser();
        return done;
      }],
    ],
  })), 'Nessun utente.');
}

async function editUser(u) {
  const groups = await api('GET', 'groups');
  editing = u.id;
  $('h-edit-user').textContent = 'Preferenze di ' + u.name;
  showUserLinks(u);
  $('user-rename').value = u.name;
  for (const k of ['recordings', 'films', 'record', 'providerLinks']) $('user-' + k).checked = u[k];
  // Anche i gruppi nascosti che ora non ci sono: non si perdono salvando.
  $('user-groups').replaceChildren(...[...new Set([...groups, ...u.hiddenGroups])].map((g) => {
    const label = document.createElement('label');
    const box = document.createElement('input');
    label.className = 'check';
    box.type = 'checkbox';
    box.value = g;
    box.checked = u.hiddenGroups.includes(g);
    label.append(box, g);
    return label;
  }));
  $('edit-user').hidden = false;
  $('h-edit-user').focus();
  return 'Ecco le preferenze di ' + u.name + '.';
}

function showUserLinks(u) {
  $('user-playlist').value = u.playlistUrl;
  $('user-guide').value = u.guideUrl;
}

function closeUser() {
  editing = null;
  $('edit-user').hidden = true;
}

const settingKeys = ['recordingsDir', 'minFreeGb', 'marginBefore', 'marginAfter', 'backupHours', 'backupKeep'];

function showSettings(s) {
  const m = margins(s.marginBefore, s.marginAfter);
  $('rec-margins').textContent = m ? 'All\'orario che scegli si aggiungono i margini: ' + m + '. Si cambiano in Impostazioni generali.' : '';
  for (const k of settingKeys) {
    // Mai sopra a quello che si sta scrivendo.
    if (!$('settings').contains(document.activeElement)) $('set-' + k).value = s[k];
    $('set-' + k).placeholder = s.defaults[k];
  }
}

const vpnStates = { off: 'Non ci passa ancora nulla', idle: 'Pronta: si collega quando serve', up: 'Collegata', connecting: 'Si collega…', down: 'Il server non risponde', failed: 'Non funziona' };
let vpnTargets = [];

function showVpn(v) {
  const names = Object.fromEntries(v.profiles.map((p) => [p.id, p.name]));
  $('vpn-problem').hidden = v.available && !v.problem;
  $('vpn-problem').textContent = v.available ? v.problem || '' : 'Manca il componente della VPN: rilancia lo script d\'installazione del server.';
  list('vpns', v.profiles.map((p) => ({
    title: p.name,
    lines: [
      [p.kindName + ' · ' + p.endpoint + (p.country ? ' · Paese: ' + p.country.toUpperCase() : ' · Paese non noto')],
      [(p.problem || (v.enabled ? vpnStates[p.state] : 'Spenta')) + (p.block ? ' · se cade, blocca' : ' · se cade, usa la rete normale'), v.enabled && (p.state === 'down' || p.state === 'failed')],
    ],
    actions: [
      ['Prova', () => api('POST', 'vpn/' + p.id + '/test').then((r) => { if (r.problem) throw new Error(p.name + ': ' + r.problem); return p.name + ' funziona.'; })],
      [p.block ? 'Non bloccare' : 'Se cade, blocca', () => api('PATCH', 'vpn/' + p.id, { block: !p.block }).then(() => 'Fatto.')],
      ['Paese', async () => { const c = prompt('Da che Paese esce ' + p.name + '? Due lettere, come it o ch', p.country); if (c === null) return 'Non è cambiato nulla.'; await api('PATCH', 'vpn/' + p.id, { country: c }); return 'Paese salvato.'; }],
      ['Elimina', () => remove('la VPN «' + p.name + '»? Ciò che ci passa torna alla rete normale', 'vpn/' + p.id)],
    ],
  })), 'Nessuna VPN: aggiungi la prima qui sotto.');
  list('vpn-rules', v.rules.map((r) => ({
    title: r.label,
    lines: [[(r.vpn ? 'Passa da ' + names[r.vpn] : 'Sempre dalla rete normale') + (r.auto ? ' · trovata da sola' : '')]],
    actions: [['Togli', () => api('DELETE', 'vpn/rules?target=' + encodeURIComponent(r.target)).then(() => 'Scelta tolta.')]],
  })), 'Nessuna scelta.');
  for (const [id, first, value] of [['vpn-everything', 'Rete normale', v.everything], ['vpn-via', 'Sempre dalla rete normale', $('vpn-via').value]]) {
    if (document.activeElement === $(id)) continue;
    $(id).replaceChildren(new Option(first, ''), ...v.profiles.map((p) => new Option(p.name, p.id)));
    $(id).value = value && names[value] ? value : '';
  }
  $('vpn-enabled').checked = v.enabled;
  $('vpn-auto').checked = v.auto;
}

let deviceTimer = null;

function deviceState(d) {
  if (!d.sync) return ['Collegato, ma ognuno ha le sue playlist'];
  if (d.busy) return ['Confronto le playlist…'];
  if (d.away) return ['Spento, o con Palinsestra chiusa: le modifiche gli arriveranno quando torna' + (d.last ? '. Uguali l\'ultima volta: ' + when(d.last) : '')];
  if (d.error) return [d.error, true];
  return [(d.last ? 'Uguali: ' + when(d.last) : 'In attesa') + (d.listsOnly ? ' · gruppi e ordine li decide lui' : '')];
}

function showDevices(s) {
  clearTimeout(deviceTimer);
  const patch = (d, body) => api('PATCH', 'devices/' + d.id, body).then(() => 'Fatto.');
  const answer = (d, m, choice) => api('POST', 'devices/' + d.id + '/missing', { list: m.list, choice }).then(() => 'Fatto.');
  list('devices', s.devices.flatMap((d) => [{
    title: d.name,
    lines: [[d.address], deviceState(d)],
    actions: [
      [d.sync ? 'Non tenere uguali' : 'Tieni uguali', () => d.sync || confirm('Le playlist del server e di «' + d.name + '» si uniranno, e gli arriveranno anche indirizzi e password. Continuo?') ? patch(d, { sync: !d.sync }) : 'Non è cambiato nulla.'],
      ...(d.sync ? [[d.listsOnly ? 'Uguali anche gruppi e ordine' : 'Gruppi e ordine li decide lui', () => patch(d, { listsOnly: !d.listsOnly })]] : []),
      ['Rinomina', async () => { const name = prompt('Nome del dispositivo', d.name); return name && name.trim() ? patch(d, { name }) : 'Non è cambiato nulla.'; }],
      ['Scollega', async () => { if (!confirm('Scollegare «' + d.name + '»? Le sue playlist restano come sono.')) return 'Non è cambiato nulla.'; await api('DELETE', 'devices/' + d.id); return 'Scollegato.'; }],
    ],
  }, ...d.missing.map((m) => ({
    title: m.goneHere ? '«' + m.name + '» non è più sul server. Che faccio con ' + d.name + '?' : '«' + m.name + '» non è più su ' + d.name + '. Che faccio sul server?',
    actions: [
      [m.goneHere ? 'Togli anche lì' : 'Togli anche dal server', () => answer(d, m, 'removeToo')],
      ['Rimettila', () => answer(d, m, 'restore')],
      ['Lascia così', () => answer(d, m, 'leave')],
    ],
  }))]), 'Nessun dispositivo associato.');
  $('device-sync').hidden = !s.devices.some((d) => d.sync);
  $('device-search').disabled = s.searching;
  $('device-search').textContent = s.searching ? 'Cerco in rete…' : 'Cerca in rete';
  $('found').hidden = !s.found.length;
  list('found', s.found.map((f) => ({
    title: f.name,
    lines: [[new URL(f.address).host + (f.pairing ? ' · sta mostrando un codice' : ' · fatti mostrare il codice')]],
    actions: [['Scegli', () => { $('device-address').value = new URL(f.address).host; setTimeout(() => $('device-code').focus(), 100); return 'Scrivi il codice che vedi su ' + f.name + '.'; }]],
  })), '');
  if (s.searching || s.devices.some((d) => d.busy)) deviceTimer = setTimeout(loadDevices, 2000);
  return s;
}

const installSteps = {
  androidTv: ['Impostazioni › Sistema › Informazioni: premi OK sette volte su «Build sistema operativo».', 'Torna indietro, entra in «Opzioni sviluppatore» e accendi «Debug wireless» (se non c\'è, «Debug USB» o «Debug di rete»).', 'Con «Debug wireless» entraci, scegli «Associa dispositivo con codice di accoppiamento» e lascia il codice sullo schermo.'],
  fireTv: ['Impostazioni › La mia Fire TV › Informazioni: premi OK sette volte sulla prima voce.', 'Torna indietro, entra in «Opzioni sviluppatore» e accendi «Debug ADB». Se non c\'è, è una Fire TV nuova con Vega OS: lì le app Android non vanno.'],
  lg: ['Crea un account gratuito su webostv.developer.lge.com.', 'Dal negozio della TV installa «Developer Mode», entra con l\'account e accendi «Dev Mode Status»: la TV si riavvia.', 'Riapri «Developer Mode», accendi «Key Server» e lascia l\'app aperta: il codice è la «Passphrase».'],
};
const installStages = {
  pairing: 'Abbino la TV…', connect: 'Mi collego alla TV…', authorize: 'Guarda la TV: chiede se consentire il debug. Scegli «Consenti» (o «OK»).',
  install: 'La TV la sta installando: può volerci qualche minuto…', off: 'Spengo il debug…',
};
let installer = null, installTimer = null;
const installKind = () => $('install-kind').value === 'lg' ? 'lg' : 'android';
const installTarget = () => installer && installer.targets.find((t) => t.kind === installKind() && t.address === $('install-address').value.trim());

function installFields() {
  const lg = installKind() === 'lg', t = installTarget();
  $('install-steps').replaceChildren(...installSteps[$('install-kind').value].map((s) => { const li = document.createElement('li'); li.textContent = s; return li; }));
  $('install-code-field').hidden = !lg && (!t || !t.wireless || t.paired);
  $('install-code-label').textContent = lg ? '«Passphrase» sulla TV (maiuscole comprese)' : 'Codice di sei cifre sulla TV';
  $('install-port-field').hidden = lg || !t || !t.wireless || t.paired || !!t.pair;
  $('install-off-field').hidden = lg;
}

function installDone(r) {
  const start = (r.updated ? 'Aggiornata' : 'Installata') + (r.name ? ' su ' + r.name : '') + ': versione ' + r.version + (r.opened ? ', già aperta. ' : '. ');
  if (r.kind === 'lg') return start + 'Adesso spegni «Key Server», ma lascia acceso «Dev Mode Status». Prima che passino 1000 ore premi «EXTEND» in «Developer Mode»: se scade, la TV toglie l\'app.';
  return start + (r.off ? 'Il debug sulla TV è spento.' : 'Il debug è ancora acceso: spegnilo sulla TV, in «Opzioni sviluppatore».');
}

function showInstaller(s) {
  clearTimeout(installTimer);
  installer = s;
  $('install-missing').hidden = s.available;
  $('install-url').textContent = new URL('installa/', location.href).href;
  list('install-files', s.packages.map((p) => ({ title: p.label, lines: [[p.name + ' · versione ' + p.version]] })), 'Ancora nessun file.');
  const found = s.targets.filter((t) => t.kind === installKind());
  $('install-targets').hidden = !found.length;
  list('install-targets', found.map((t) => ({
    title: t.name || 'TV trovata', lines: [[t.address + (t.kind === 'lg' && !t.keys ? ' · «Key Server» è spento' : '')]],
    actions: [['Scegli', () => { $('install-address').value = t.address; installFields(); return 'TV scelta.'; }]],
  })), '');
  $('install-search').disabled = s.searching || s.busy;
  $('install-search').textContent = s.searching ? 'Cerco…' : 'Cerca le TV pronte';
  $('install-go').disabled = s.busy || !s.available;
  $('install-state').className = s.stage === 'failed' ? 'bad' : '';
  $('install-state').textContent = s.stage === 'failed' ? s.problem : s.stage === 'done' ? installDone(s.result) : s.stage === 'send' ? 'Copio Palinsestra sulla TV: ' + s.percent + '%' : installStages[s.stage] || '';
  installFields();
  if (s.busy || s.searching) installTimer = setTimeout(loadInstaller, 1000);
  return s;
}

const loadInstaller = () => api('GET', 'installer').then(showInstaller).catch(() => {});
const installIdle = async () => {
  let s = await api('GET', 'installer');
  while (s.busy || s.searching) {
    showInstaller(s);
    await new Promise((done) => setTimeout(done, 1000));
    s = await api('GET', 'installer');
  }
  return showInstaller(s);
};

const loadDevices = () => api('GET', 'devices').then(showDevices).catch(() => {});

async function loadVpnTargets() {
  if (!channels.length) await loadChannels();
  vpnTargets = [...(await api('GET', 'vpn/targets')).map((t) => ({ label: t.label, body: { target: t.target } })), ...channels.map((c) => ({ label: c.label, body: { channel: c.id } }))];
  $('vpn-targets').replaceChildren(...vpnTargets.map((t) => { const o = document.createElement('option'); o.value = t.label; return o; }));
}

function showSources(sources) {
  list('sources', sources.map((s) => ({
    title: s.name,
    lines: [
      [s.location],
      [(s.enabled ? '' : 'Spenta · ') + (s.entries ?? 0) + ' voci · controllata: ' + when(s.checkedAt)],
      ...(s.error ? [['Errore: ' + s.error, true]] : []),
    ],
    actions: [
      ['Aggiorna', () => api('POST', 'refresh?source=' + encodeURIComponent(s.id)).then(() => 'Playlist aggiornata.')],
      [s.enabled ? 'Spegni' : 'Accendi', () => api('PATCH', 'sources/' + encodeURIComponent(s.id), { enabled: !s.enabled }).then(() => 'Fatto.')],
      ['Elimina', () => remove('la playlist «' + s.name + '»', 'sources/' + encodeURIComponent(s.id))],
    ],
  })), 'Nessuna playlist: aggiungi la prima qui sotto.');
}

async function load() {
  const [status, sources, guides, backups, recordings, users, settings, rules, vpn, devices, installing] = await Promise.all(['status', 'sources', 'guides', 'backups', 'recordings', 'users', 'settings', 'rules', 'vpn', 'devices', 'installer'].map((p) => api('GET', p)));
  showStatus(status);
  showRecordings(recordings);
  showUsers(users);
  showRules(rules);
  showVpn(vpn);
  showDevices(devices);
  showInstaller(installing);
  showSettings(settings);
  showSources(sources);
  list('guides', guides.map((g) => ({
    title: g.fromPlaylist ? 'Dichiarata da una playlist' : g.name,
    lines: [[g.location], ['Importata: ' + when(g.importedAt)], ...(g.error ? [['Errore: ' + g.error, true]] : [])],
    actions: g.fromPlaylist ? [] : [['Elimina', () => remove('la guida «' + g.name + '»', 'guides/' + encodeURIComponent(g.name))]],
  })), 'Nessuna guida.');
  list('backups', backups.map((b) => ({ title: when(b.at), lines: [[b.name + ' · ' + size(b.bytes)]] })), 'Ancora nessun backup.');
}

async function remove(what, path) {
  if (!confirm('Eliminare ' + what + (what.includes('?') ? '.' : '?'))) return 'Non è cambiato nulla.';
  await api('DELETE', path);
  return 'Eliminata.';
}

async function enter() {
  try {
    await load();
    $('login').hidden = true;
    $('panel').hidden = $('logout').hidden = false;
    say('');
    clearInterval(timer);
    timer = setInterval(() => { if (!document.hidden) { api('GET', 'status').then(showStatus).catch(() => {}); api('GET', 'recordings').then(showRecordings).catch(() => {}); api('GET', 'sources').then(showSources).catch(() => {}); loadDevices(); api('GET', 'vpn').then(showVpn).catch(() => {}); } }, 5000);
    loadChannels().catch(() => {});
  } catch (e) { say(e.message, true); }
}

function logout() {
  closeUser();
  sessionStorage.removeItem(KEY);
  clearInterval(timer);
  $('login').hidden = false;
  $('panel').hidden = $('logout').hidden = true;
}

$('login').onsubmit = (e) => {
  e.preventDefault();
  sessionStorage.setItem(KEY, $('token').value.trim());
  $('token').value = '';
  enter();
};
$('logout').onclick = () => { logout(); say('Accesso chiuso.'); $('token').focus(); };
$('rec-channel').onfocus = () => { if (!channels.length) loadChannels().catch(() => {}); };
$('add-recording').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    const c = findChannel($('rec-channel').value);
    const start = $('rec-start').value ? new Date($('rec-start').value) : new Date();
    const stop = new Date(start.getTime() + $('rec-minutes').value * 60000);
    await api('POST', 'recordings', { channel: c.id, title: $('rec-title').value, start: start.toISOString(), stop: stop.toISOString() });
    e.target.reset();
    return 'Registrazione programmata.';
  });
};
$('rule-channel').onfocus = $('rec-channel').onfocus;
$('rule-preview').onclick = (e) => {
  if (!$('add-rule').reportValidity()) return;
  run(e.target, async () => {
    const all = await api('POST', 'rules/preview', readRule());
    list('rule-found', all.map((f) => ({ title: f.title, lines: [[f.channel + ' · ' + when(f.start) + ' – ' + when(f.stop)]] })), 'Niente nei prossimi 7 giorni.');
    $('rule-found').hidden = false;
    return all.length === 1 ? 'Una trasmissione trovata.' : all.length + ' trasmissioni trovate.';
  });
};
$('add-rule').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    await api('POST', 'rules', readRule());
    e.target.reset();
    $('rule-found').hidden = true;
    return 'Regola salvata.';
  });
};
$('pair-tv').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    await api('POST', 'tv', { code: $('tv-code').value, user: $('tv-user').value || null });
    $('tv-code').value = '';
    return 'TV collegata: tra pochi secondi mostra i canali.';
  });
};
$('device-search').onclick = async () => {
  try {
    let s = showDevices(await api('POST', 'devices/search'));
    while (s && s.searching) {
      await new Promise((done) => setTimeout(done, 1500));
      s = await loadDevices();
    }
    say($('found').hidden ? 'Nessun dispositivo nuovo. Palinsestra dev\'essere aperta lì, col codice sullo schermo: se non si trova, scrivi il suo indirizzo.' : 'Scegli il dispositivo.');
  } catch (e) { say(e.message, true); }
};
$('install-kind').onchange = () => { if (installer) showInstaller(installer); };
$('install-address').oninput = installFields;
$('install-file').onchange = async (e) => {
  const file = e.target.files[0];
  if (!file) return;
  e.target.disabled = true;
  say('Carico ' + file.name + '…');
  try {
    const res = await fetch('v1/installer/files', { method: 'POST', headers: { Authorization: 'Bearer ' + (sessionStorage.getItem(KEY) || '') }, body: file });
    const data = await res.json().catch(() => ({}));
    if (!res.ok) throw new Error(data.message || 'Errore ' + res.status);
    showInstaller(data);
    say('File pronto.');
  } catch (err) { say(err.message, true); }
  e.target.disabled = false;
  e.target.value = '';
};
$('install-search').onclick = async () => {
  try {
    await api('POST', 'installer/search', {});
    await installIdle();
    const found = installer.targets.filter((t) => t.kind === installKind());
    if (found.length === 1) { $('install-address').value = found[0].address; installFields(); }
    say(found.length ? 'Trovata.' : 'Nessuna TV pronta: controlla i passi qui sopra, o scrivi il suo indirizzo.');
  } catch (e) { say(e.message, true); }
};
$('install-form').onsubmit = async (e) => {
  e.preventDefault();
  $('install-go').disabled = true;
  const body = { kind: installKind(), address: $('install-address').value.trim(), code: $('install-code').value.trim() || null, off: $('install-off').checked };
  try {
    let t = installTarget();
    if (body.kind === 'android' && (!t || !t.port || (t.wireless && !t.paired && !t.pair && !$('install-port').value))) {
      await api('POST', 'installer/search', { address: body.address });
      await installIdle();
      t = installTarget();
    }
    if (t && t.wireless && !t.paired) {
      if (!body.code) throw new Error('Scrivi il codice di sei cifre che vedi sulla TV.');
      const port = Number($('install-port').value) || t.pair;
      if (!port) throw new Error('Scrivi anche la porta: sulla TV sono le cifre dopo i due punti, accanto al codice.');
      await api('POST', 'installer/pair', { ...body, off: undefined, port });
      if ((await installIdle()).stage === 'failed') return;
    }
    await api('POST', 'installer/install', body);
    const s = await installIdle();
    if (s.stage === 'done') $('install-code').value = '';
  } catch (err) { say(err.message, true); }
  finally { if (installer) $('install-go').disabled = installer.busy; }
};
$('device-sync').onclick = (e) => run(e.target, () => api('POST', 'devices/sync').then(() => 'Confronto avviato.'));
$('device-keep').onchange = (e) => { $('device-own').disabled = !e.target.checked; };
$('add-device').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    const keep = $('device-keep').checked;
    await api('POST', 'devices', { address: $('device-address').value, code: $('device-code').value, sync: keep, listsOnly: keep && $('device-own').checked });
    e.target.reset();
    return keep ? 'Dispositivo associato: ora unisco le playlist.' : 'Dispositivo associato.';
  });
};
$('open-lists').onclick = (e) => run(e.target, async () => {
  // La pagina ha un permesso suo: il token di amministrazione resta qui.
  localStorage.setItem('palinsestra-remote', (await api('POST', 'lists')).token);
  location.href = 'lists/';
  return 'Apro…';
});
$('add-user').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    const all = await api('POST', 'users', { name: $('user-name').value });
    e.target.reset();
    return editUser(all[all.length - 1]);
  });
};
$('edit-user').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    await api('PATCH', 'users/' + editing, {
      name: $('user-rename').value,
      recordings: $('user-recordings').checked,
      films: $('user-films').checked,
      record: $('user-record').checked,
      providerLinks: $('user-providerLinks').checked,
      hiddenGroups: [...$('user-groups').querySelectorAll('input:checked')].map((b) => b.value),
    });
    closeUser();
    return 'Preferenze salvate. I player le vedono al prossimo aggiornamento della playlist.';
  });
};
$('user-token').onclick = (e) => run(e.target, async () => {
  if (!confirm('Cambiare gli indirizzi? Quelli di adesso smetteranno di funzionare.')) return 'Non è cambiato nulla.';
  showUserLinks((await api('POST', 'users/' + editing + '/token')).find((u) => u.id === editing));
  return 'Indirizzi cambiati: dai i nuovi a chi li usa.';
});
$('user-close').onclick = () => { closeUser(); $('h-users').scrollIntoView(); };
$('settings').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    const body = {};
    for (const k of settingKeys) {
      const v = $('set-' + k).value.trim();
      body[k] = v === '' ? null : k === 'recordingsDir' ? v : Number(v);
    }
    showSettings(await api('PATCH', 'settings', body));
    return 'Impostazioni salvate.';
  });
};
$('vpn-target').onfocus = () => loadVpnTargets().catch(() => {});
for (const [id, key] of [['vpn-enabled', 'enabled'], ['vpn-auto', 'auto']]) $(id).onchange = (e) => run(e.target, () => api('PATCH', 'vpn', { [key]: e.target.checked }).then(() => 'Fatto.'));
$('vpn-everything').onchange = (e) => { e.target.blur(); run(e.target, () => api('PATCH', 'vpn', { everything: e.target.value || null }).then(() => 'Fatto.')); };
$('add-vpn-rule').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    const text = $('vpn-target').value.trim().toLowerCase();
    if (!vpnTargets.length) await loadVpnTargets();
    const t = vpnTargets.find((t) => t.label.toLowerCase() === text);
    if (!t) throw new Error('Non trovato: sceglilo dall\'elenco.');
    await api('PUT', 'vpn/rules', { ...t.body, vpn: $('vpn-via').value || null });
    $('vpn-target').value = '';
    return 'Scelta salvata: vale da subito.';
  });
};
$('add-vpn').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    const file = $('vpn-file').files[0];
    if (file.size > 256 * 1024) throw new Error('Non è un file di configurazione VPN.');
    await api('POST', 'vpn', { name: $('vpn-name').value || file.name.replace(/\.(conf|ovpn)$/i, ''), config: await file.text(), username: $('vpn-user').value, password: $('vpn-password').value });
    e.target.reset();
    return 'VPN aggiunta: scegli che cosa ci passa.';
  });
};
$('refresh').onclick = (e) => run(e.target, () => api('POST', 'refresh').then(() => 'Playlist aggiornate.'));
$('backup').onclick = (e) => run(e.target, () => api('POST', 'backups').then(() => 'Backup fatto.'));
for (const [form, path, label] of [['source', 'sources', 'Playlist aggiunta.'], ['guide', 'guides', 'Guida aggiunta: si scarica in sottofondo.']]) {
  $('add-' + form).onsubmit = (e) => {
    e.preventDefault();
    run(e.submitter, async () => {
      const r = await api('POST', path, { name: $(form + '-name').value, location: $(form + '-location').value });
      e.target.reset();
      return r.error ? 'Aggiunta, ma non si carica: ' + r.error : label;
    });
  };
}
// WorldLiveTV: elenco e indirizzo li dà il suo componente, qui si spunta soltanto.
$('wl-open').onclick = async (e) => {
  e.target.disabled = true;
  say('Chiedo l\'elenco a WorldLiveTV…');
  try {
    const { lists, chosen } = await api('GET', 'worldlive');
    // Una playlist WorldLiveTV c'è già: si riaprono le sue scelte e si salva su quella.
    const [editing, had] = Object.entries(chosen)[0] || [null, {}];
    $('wl-form').dataset.id = editing || '';
    $('wl-form').querySelector('button').textContent = editing ? 'Salva le scelte' : 'Aggiungi le liste scelte';
    const box = $('wl-lists');
    box.textContent = '';
    for (const l of lists) {
      const set = document.createElement('fieldset');
      const all = document.createElement('label');
      const main = Object.assign(document.createElement('input'), { type: 'checkbox' });
      main.dataset.list = l.id;
      main.checked = l.id in had;
      all.append(main, ' ' + l.name);
      set.append(all);
      for (const g of l.groups.length > 1 ? l.groups : []) {
        const row = document.createElement('label');
        const one = Object.assign(document.createElement('input'), { type: 'checkbox' });
        one.dataset.group = g.id;
        one.dataset.of = l.id;
        one.checked = (had[l.id] || []).includes(g.id);
        one.onchange = () => { if (one.checked) main.checked = true; };
        row.style.marginLeft = '1.5em';
        row.append(one, ' ' + g.name);
        set.append(document.createElement('br'), row);
      }
      box.append(set);
    }
    $('wl-form').hidden = false;
    say(lists.length ? 'Spunta le liste; senza gruppi spuntati vale tutta la lista.' : 'WorldLiveTV non offre liste in questo momento.');
  } catch (err) { say(err.message, true); }
  finally { e.target.disabled = false; }
};
$('wl-form').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    const picks = {};
    for (const main of $('wl-lists').querySelectorAll('[data-list]')) {
      if (!main.checked) continue;
      picks[main.dataset.list] = [...$('wl-lists').querySelectorAll('[data-group]')]
        .filter((g) => g.dataset.of === main.dataset.list && g.checked).map((g) => g.dataset.group);
    }
    if (!Object.keys(picks).length) throw new Error('Spunta almeno una lista.');
    const id = $('wl-form').dataset.id;
    const r = await api('POST', 'worldlive', id ? { picks, id } : { picks });
    $('wl-form').hidden = true;
    return r.error ? 'Salvata, ma non si carica: ' + r.error : id ? 'Scelte di WorldLiveTV salvate.' : 'Liste di WorldLiveTV aggiunte.';
  });
};
for (const b of document.querySelectorAll('[data-copy]')) b.onclick = async () => {
  const field = $(b.dataset.copy);
  field.select();
  try { await navigator.clipboard.writeText(field.value); say('Copiato.'); }
  catch { say(document.execCommand('copy') ? 'Copiato.' : 'Premi Ctrl+C per copiare.'); }
};
if (sessionStorage.getItem(KEY)) enter();
''';
