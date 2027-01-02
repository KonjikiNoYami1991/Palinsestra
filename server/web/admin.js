// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Administration page, without dependencies or requests to the outside. The data come from the API
// and are always written as text, never as HTML.
'use strict';
// Every text in English and Italian: the page follows the browser's language.
window.T = (en, it) => (/^it\b/i.test(navigator.language || '') ? it : en);
// The fixed texts of the page, which is written in Italian.
if (T(true, false)) {
  const texts = {
    // Headings of the menu (`data-group`).
    'Playlist': 'Playlists', 'Contenuti': 'Contents', 'Sistema': 'System', 'Chi guarda': 'Who watches',
    'Amministrazione · Palinsestra': 'Administration · Palinsestra', 'Amministrazione': 'Administration',
    'Guarda i canali': 'Watch the channels', 'Esci': 'Sign out', 'Accesso': 'Sign in',
    'Token di amministrazione': 'Administration token', 'È nel file': 'It is in the file',
    'della cartella dei dati, oppure in': 'of the data folder, or in',
    'Resta collegato su questo browser': 'Stay signed in on this browser', 'Entra': 'Sign in', 'Sezioni': 'Sections',
    'Cerca tra le impostazioni': 'Search the settings', 'Cerca un\'impostazione': 'Search a setting', 'Panoramica': 'Overview',
    'In visione adesso': 'Now watching', 'Aggiorna tutte': 'Update all', 'Gruppi e ordine dei canali': 'Groups and channel order',
    'Doppioni': 'Duplicates', 'Voci nascoste': 'Hidden entries', 'Cerca tra le voci nascoste': 'Search the hidden entries',
    'Le voci ripetute si nascondono soltanto: le playlist originali non cambiano, e puoi rimostrarle quando vuoi. Vale per tutti quelli che guardano dal server.': 'Repeated entries are only hidden: the original playlists do not change, and you can show them again whenever you like. It applies to everyone who watches from the server.',
    'Ci sono anche i canali lasciati fuori quando hai scelto che cosa importare.': 'The channels left out when you chose what to import are here too.',
    'Playlist derivate': 'Derived playlists', 'Crea una figlia': 'Create a child', 'Crea la figlia': 'Create the child', 'Nome della figlia': 'Name of the child',
    'Una figlia è una copia di una o più playlist, le madri: puoi unirle in una lista sola e decidere che cosa fare dei canali nuovi. Le madri non vengono mai modificate.': 'A child is a copy of one or more playlists, its parents: you can join them in a single list and decide what to do with the new channels. The parents are never changed.',
    'Con «Scegli tu» i canali di quella madre entrano solo quando li approvi: finché non lo fai, la madre resta accesa.': 'With “You choose” the channels of that parent get in only when you approve them: until you do, the parent stays on.',
    'Segue le madri': 'Follow the parents', 'Spegni le madri': 'Turn off the parents',
    'Accesa: le modifiche delle madri arrivano qui da sole. Spenta: è una copia ferma, che si aggiorna solo quando lo chiedi.': 'On: the changes of the parents arrive here by themselves. Off: it is a frozen copy, which updates only when you ask.',
    'Con madre e figlia accese insieme ogni canale si vedrebbe due volte. Anche da spente continuano ad aggiornare la figlia.': 'With parent and child both on every channel would appear twice. Even when off, the parents keep updating the child.',
    'Aggiungi una playlist': 'Add a playlist', 'Nome': 'Name', 'Utente': 'User name',
    'Tipo di lista': 'Type of list', 'Link (M3U, JSON o XML)': 'Link (M3U, JSON or XML)',
    'Xtream Codes (server, utente, password)': 'Xtream Codes (server, user, password)',
    'Canale YouTube (diretta e ultimi video)': 'YouTube channel (live stream and latest videos)',
    'FTP o WebDAV (per esempio un NAS)': 'FTP or WebDAV (for example a NAS)',
    'File nella cartella delle playlist': 'File in the playlist folder',
    'Scegli gruppi e canali prima di importare': 'Choose groups and channels before importing',
    'Aggiungi playlist': 'Add playlist', 'Canali gratuiti di WorldLiveTV': 'Free WorldLiveTV channels',
    'Canali gratuiti, scelti per liste e gruppi: nessun link da cercare. WorldLiveTV è un progetto separato da Palinsestra e funziona dall\'Italia. Serve il suo componente sul server: se manca, il pulsante qui sotto dice come aggiungerlo.': 'Free channels, chosen by lists and groups: no links to look for. WorldLiveTV is a project separate from Palinsestra and works from Italy. Its component is needed on the server: if it is missing, the button below tells how to add it.',
    'Scegli o cambia le liste di WorldLiveTV': 'Choose or change the WorldLiveTV lists',
    'Leggi gli elenchi': 'Read the lists',
    'Scegli una guida per Paese': 'Choose a guide by country', 'Paese': 'Country', 'Aggiungi le guide scelte': 'Add the chosen guides',
    'Elenchi di EPGImport, letti adesso da GitHub: le guide le fanno altri, non Palinsestra. Quelle che non rispondono non si possono scegliere.': 'Lists of EPGImport, read now from GitHub: the guides are made by others, not by Palinsestra. Those that do not answer cannot be chosen.',
    'Aggiungi le liste scelte': 'Add the chosen lists', 'Guide EPG': 'EPG guides', 'Aggiungi una guida': 'Add a guide',
    'Indirizzo XMLTV': 'XMLTV address', 'Aggiungi guida': 'Add guide', 'Canali e link': 'Channels and links',
    'Il link del server va bene per ogni lettore di casa. Quello originale è del fornitore: può contenere utente e password, e all\'inizio sono coperti.': 'The server\'s link is fine for any player at home. The original one belongs to the provider: it may contain user and password, and at first they are covered.',
    'Cerca un canale o un gruppo': 'Search a channel or a group', 'Cerca': 'Search', 'Mostra altri': 'Show more',
    'Registrazioni': 'Recordings', 'Registra un canale': 'Record a channel', 'Canale': 'Channel',
    'Titolo (vuoto = quello della guida)': 'Title (empty = the guide\'s one)', 'Inizio (vuoto = adesso)': 'Start (empty = now)',
    'Durata in minuti': 'Length in minutes', 'Registra': 'Record', 'Registrazioni automatiche': 'Automatic recordings',
    'Una regola cerca un titolo nella guida e registra da sola ogni nuova puntata dei prossimi 7 giorni. Le repliche si saltano. Bastano il titolo e, se vuoi, il canale: il resto sta nelle opzioni avanzate.': 'A rule looks for a title in the guide and records by itself every new episode of the next 7 days. Repeats are skipped. The title is enough and, if you like, the channel: the rest is in the advanced options.',
    'Esporta le regole': 'Export the rules', 'Importa da un file…': 'Import from a file…', 'Nuova regola': 'New rule',
    'Titolo da cercare': 'Title to look for', 'Il titolo': 'The title', 'contiene queste parole': 'contains these words',
    'inizia così': 'starts like this', 'è proprio questo': 'is exactly this',
    'corrisponde a un\'espressione regolare': 'matches a regular expression', 'Esempi:': 'Examples:',
    '(inizia con «tg» e una cifra),': '(starts with “tg” and a digit),', '(uno dei due),': '(either one),', '. Niente': '. No',
    ': per escludere qualcosa usa «Non deve contenere» nelle opzioni avanzate.': ': to leave something out use “Must not contain” in the advanced options.',
    'Cerca anche in sottotitolo e trama': 'Search subtitle and plot too',
    'Solo su questi canali o gruppi (nessuno = tutti)': 'Only on these channels or groups (none = all)',
    'Scrivi il nome e scegli dall\'elenco': 'Type the name and choose from the list', 'Aggiungi': 'Add',
    'Canali e gruppi scelti': 'Chosen channels and groups', 'Giorni (nessuno = tutti)': 'Days (none = all)',
    'Inizia dalle (facoltativo)': 'Starts from (optional)', 'e non oltre le (facoltativo)': 'and no later than (optional)',
    'Registrazioni da tenere: le più vecchie si eliminano (0 = tutte)': 'Recordings to keep: the oldest are deleted (0 = all)',
    'Opzioni avanzate': 'Advanced options',
    'Nome della regola (vuoto = il titolo cercato)': 'Name of the rule (empty = the title searched)',
    'Distingui maiuscole e minuscole': 'Match case',
    'Deve contenere almeno una di queste (una per riga)': 'Must contain at least one of these (one per line)',
    'prima visione': 'first showing',
    'Non deve contenere nessuna di queste (una per riga)': 'Must not contain any of these (one per line)', 'replica': 'repeat',
    'Si cerca in titolo, sottotitolo e trama. Per cercare in un posto solo comincia la riga con': 'It searches title, subtitle and plot. To search one place only start the line with',
    'titolo:': 'title:', 'sottotitolo:': 'subtitle:', 'trama:': 'plot:',
    'Se una puntata torna in onda': 'If an episode is shown again', 'registrala una volta sola': 'record it only once',
    'una volta per ogni canale': 'once for each channel', 'registra ogni messa in onda': 'record every showing',
    'Vale dal giorno (facoltativo)': 'Valid from the day (optional)', 'fino al giorno (facoltativo)': 'until the day (optional)',
    'Durata minima in minuti (0 = qualsiasi)': 'Minimum length in minutes (0 = any)',
    'Durata massima in minuti (0 = qualsiasi)': 'Maximum length in minutes (0 = any)',
    'Minuti in più prima (vuoto = come nelle impostazioni)': 'Extra minutes before (empty = as in the settings)',
    'Minuti in più dopo (vuoto = come nelle impostazioni)': 'Extra minutes after (empty = as in the settings)',
    'Sottocartella delle registrazioni (vuoto = nessuna)': 'Subfolder of the recordings (empty = none)',
    'Serie/Montalbano': 'Series/Montalbano',
    'Nome dei file (vuoto = data-ora-canale-trasmissione)': 'File name (empty = date-time-channel-programme)',
    'Puoi usare': 'You can use',
    '. I segni che Windows non accetta si tolgono da soli.': '. The characters Windows does not accept are removed for you.',
    'Fermati dopo questo numero di registrazioni (0 = mai)': 'Stop after this number of recordings (0 = never)',
    'Se il fornitore non ha collegamenti liberi': 'If the provider has no free connections',
    'questa regola passa davanti alle altre': 'this rule goes before the others',
    'vale chi è arrivato prima': 'first come, first served', 'questa regola lascia il posto': 'this rule gives way',
    'Vale per gli abbonamenti che dichiarano quanti collegamenti danno (Xtream Codes). Chi resta fuori prende la prossima replica. Le registrazioni scelte a mano non si toccano mai.': 'It applies to subscriptions that say how many connections they give (Xtream Codes). What is left out takes the next repeat. Recordings chosen by hand are never touched.',
    'Che cosa registrerebbe?': 'What would it record?', 'Salva regola': 'Save rule', 'Annulla le modifiche': 'Discard the changes',
    'Collega una TV': 'Link a TV',
    'Per guardare da un PC, un telefono o un tablet basta aprire': 'To watch from a PC, a phone or a tablet just open',
    ': la pagina mostra un codice da scrivere qui sotto, oppure entri col token.': ': the page shows a code to type below, or sign in with the token.',
    'Sulla TV LG apri l\'app Palinsestra, oppure': 'On the LG TV open the Palinsestra app, or',
    'nel browser; su Android TV, Fire TV e nelle altre app scegli «Aggiungi playlist», «Server Palinsestra» e poi «Collega con un codice». Compare un codice di sei cifre da scrivere qui. Chi si collega potrà anche registrare (per un utente, se glielo permetti). Una TV collegata prima di questa versione va ricollegata.': 'in the browser; on Android TV, Fire TV and in the other apps choose “Add playlist”, “Palinsestra server” and then “Link with a code”. A six-digit code appears, to be typed here. Whoever links can also record (for a user, if you allow it). A TV linked before this version must be linked again.',
    'Codice mostrato dalla TV o dal browser': 'Code shown by the TV or the browser', 'Chi la usa': 'Who uses it',
    'Collega': 'Link', 'Utenti': 'Users',
    'Facoltativi: ognuno ha i suoi indirizzi e vede solo ciò che gli interessa. Gli indirizzi qui sopra restano per tutti e mostrano tutto.': 'Optional: each one has their own addresses and sees only what interests them. The addresses above stay for everyone and show everything.',
    'Il suo indirizzo per guardare dal browser': 'Their address for watching from the browser', 'Copia indirizzo': 'Copy address',
    'Lo apre una volta sul telefono, sul tablet o sul PC e resta dentro. Chi ce l\'ha entra al posto suo: dallo solo a lui.': 'They open it once on the phone, tablet or PC and stay signed in. Whoever has it gets in as them: give it only to them.',
    'La sua playlist M3U': 'Their M3U playlist', 'Copia playlist': 'Copy playlist', 'La sua guida XMLTV': 'Their XMLTV guide',
    'Copia guida': 'Copy guide', 'Vede le registrazioni': 'Sees the recordings', 'Vede film e serie': 'Sees films and series',
    'Può registrare, dalle TV e dalle app collegate con il suo indirizzo': 'Can record, from the TVs and apps linked with their address',
    'Vede il link originale dei canali, con le credenziali del tuo abbonamento se ci sono': 'Sees the original link of the channels, with the login of your subscription if there is one',
    'Gruppi da nascondere (con i loro sottogruppi)': 'Groups to hide (with their subgroups)',
    'Salva preferenze': 'Save preferences', 'Cambia i suoi indirizzi': 'Change their addresses', 'Chiudi': 'Close',
    'Aggiungi un utente': 'Add a user', 'Aggiungi utente': 'Add user', 'Altri lettori: Kodi, VLC…': 'Other players: Kodi, VLC…',
    'Incollali in Kodi, VLC o in qualsiasi lettore. Chi li ha può guardare i canali, ma non cambiare le impostazioni.': 'Paste them into Kodi, VLC or any player. Whoever has them can watch the channels, but not change the settings.',
    'Playlist M3U': 'M3U playlist', 'Guida XMLTV': 'XMLTV guide', 'Dispositivi associati': 'Linked devices',
    'TV LG, Android TV, telefoni e computer dove Palinsestra ha le sue playlist: il server le tiene uguali alle proprie, nei due sensi, con gruppi e ordine dei canali. Se un dispositivo è spento, le modifiche gli arrivano quando riapre Palinsestra. Non serve a chi guarda già dal server: vedrebbe tutto doppio.': 'LG TV, Android TV, phones and computers where Palinsestra has its own playlists: the server keeps them the same as its own, both ways, with groups and channel order. If a device is off, the changes reach it when it reopens Palinsestra. It is not for those who already watch from the server: they would see everything twice.',
    'Confronta adesso': 'Compare now', 'Associa un dispositivo': 'Link a device',
    'Lì apri Palinsestra e fatti mostrare il codice: sulla TV LG «Gestisci dal telefono o dal computer», altrove Impostazioni › Altri dispositivi › Collega un dispositivo.': 'There open Palinsestra and ask it to show the code: on the LG TV “Manage from your phone or computer”, elsewhere Settings › Other devices › Link a device.',
    'Cerca in rete': 'Search the network',
    'Indirizzo (lo riempie la ricerca, o scrivilo a mano: è quello mostrato col codice)': 'Address (the search fills it in, or type it: it is the one shown with the code)',
    'Codice di sei cifre': 'Six-digit code', 'Tieni uguali le playlist': 'Keep the playlists the same',
    'Ma gruppi nascosti, ordine e playlist spente li decide il dispositivo': 'But the device decides hidden groups, order and playlists turned off',
    'La prima volta le playlist si uniscono, senza doppioni e senza cancellare nulla; dove le scelte sono diverse valgono quelle del server. Al dispositivo arrivano anche indirizzi e password, senza cifratura: fallo solo nella rete di casa. Chi lo usa vede tutto, anche i gruppi che hai nascosto a un utente: per lui usa «Collega una TV».': 'The first time the playlists are joined, without duplicates and without deleting anything; where the choices differ the server\'s ones apply. The device also receives addresses and passwords, unencrypted: do it only on the home network. Whoever uses it sees everything, even the groups you have hidden from a user: for them use “Link a TV”.',
    'Associa': 'Link', 'Installa su TV e telefoni': 'Install on TVs and phones',
    'A questo server manca il componente per installare: aggiornalo.': 'This server lacks the component for installing: update it.',
    'Senza chiavette. Prima dai al server i file d\'installazione:': 'No USB sticks. First give the server the installation files:',
    '(Android 10 e successivi),': '(Android 10 and later),',
    '(Android 8 e 9, Fire OS 7) e il file': '(Android 8 and 9, Fire OS 7) and the',
    'per le TV LG. Sceglie lui quello giusto.': 'file for LG TVs. The right one is chosen for you.',
    'Aggiungi o sostituisci un file': 'Add or replace a file',
    'Telefoni, tablet e app Downloader': 'Phones, tablets and the Downloader app',
    'Apri dal dispositivo, nella rete di casa:': 'Open from the device, on the home network:', 'Che TV è': 'Which TV is it',
    'Android TV, Google TV o box': 'Android TV, Google TV or box', 'TV LG': 'LG TV', 'Cerca le TV pronte': 'Search for ready TVs',
    'Indirizzo della TV (lo riempie la ricerca)': 'Address of the TV (the search fills it in)',
    'Porta accanto al codice (vuota: la trovo io)': 'Port next to the code (empty: it is found for you)',
    'Alla fine spegni il debug sulla TV': 'At the end turn debugging off on the TV', 'Installa': 'Install',
    'Aggiornamenti': 'Updates', 'Aggiornamento in corso': 'Update in progress', 'Aggiorna adesso': 'Update now',
    'Addon WorldLiveTV': 'WorldLiveTV add-on', 'Torna alla versione precedente': 'Go back to the previous version',
    'È la parte che apre i canali WorldLiveTV, fatta dagli autori di WorldLiveTV. Si aggiorna da solo, all\'avvio e ogni 6 ore.': 'It is the part that opens the WorldLiveTV channels, made by the WorldLiveTV authors. It updates by itself, on start and every 6 hours.',
    'Controlla adesso': 'Check now', 'Aggiornare a mano': 'Update by hand', 'Comando per aggiornare': 'Command to update',
    'Copia comando': 'Copy command', 'Ogni quanto controllare si sceglie in': 'How often to check is chosen in',
    'Impostazioni': 'Settings',
    '. Per sapere se c\'è una versione nuova il server chiede a GitHub, dove sta Palinsestra, e nient\'altro.': '. To know if there is a new version the server asks GitHub, where Palinsestra lives, and nothing else.',
    'Valgono per tutti e da subito, senza riavviare. Un campo vuoto torna al valore di partenza.': 'They apply to everyone and right away, without restarting. An empty field returns to the initial value.',
    'Cartella delle registrazioni': 'Folder of the recordings',
    'Percorso intero sul server. Con Docker la cartella va prima collegata al container. Le registrazioni già fatte restano dove sono e continuano a comparire.': 'Full path on the server. With Docker the folder must first be linked to the container. The recordings already made stay where they are and keep appearing.',
    'Spazio da lasciare sempre libero (GB)': 'Space to always leave free (GB)',
    'Margine prima di ogni registrazione, in minuti (0 = nessuno)': 'Margin before every recording, in minutes (0 = none)',
    'Margine dopo ogni registrazione, in minuti (0 = nessuno)': 'Margin after every recording, in minutes (0 = none)',
    'Per i programmi che cominciano prima o finiscono tardi. Valgono per le prossime registrazioni: quelle già in elenco non cambiano.': 'For programmes that start early or end late. They apply to the next recordings: those already in the list do not change.',
    'Video da convertire insieme per i browser (0 = nessuno)': 'Videos to convert at the same time for the browsers (0 = none)',
    'Quasi tutti i canali arrivano al browser come sono. Quelli in un formato che non legge (MPEG-2, a volte HEVC) li converte il server: ognuno può occupare uno o più processori. L\'audio pesa pochissimo e non conta. TV, app e altri lettori ricevono sempre l\'originale.': 'Almost all channels reach the browser as they are. Those in a format it cannot read (MPEG-2, sometimes HEVC) are converted by the server: each one may take one or more processors. Audio weighs very little and does not count. TVs, apps and other players always receive the original.',
    'Controlla se c\'è una versione nuova ogni quante ore (0 = mai)': 'Check for a new version every how many hours (0 = never)',
    'Backup automatico ogni quante ore (0 = mai)': 'Automatic backup every how many hours (0 = never)',
    'Copie di backup da tenere': 'Backup copies to keep', 'Salva impostazioni': 'Save settings',
    'Il server può far passare da una VPN solo ciò che scegli: vale per tutti i dispositivi collegati, TV comprese. Serve il file': 'The server can send through a VPN only what you choose: it applies to all linked devices, TVs included. You need the',
    'del tuo servizio.': 'file of your service.', 'Che cosa passa da una VPN': 'What goes through a VPN',
    'Solo ciò che vedi qui sotto. Tutto il resto usa la rete normale.': 'Only what you see below. Everything else uses the normal network.',
    'Solo per ciò che scelgo io': 'Only for what I choose', 'Scegli canali, gruppi o playlist': 'Choose channels, groups or playlists',
    'Cerca un canale, un gruppo o una playlist': 'Search a channel, a group or a playlist',
    'Spunta tutto ciò che vuoi, anche con più ricerche': 'Tick everything you want, even across several searches',
    'Ciò che hai spuntato passa da': 'What you ticked goes through',
    'Avanzate: far passare tutto da una VPN': 'Advanced: send everything through a VPN',
    'Con una VPN qui, ci passano tutti i canali e resta collegata finché guardi qualcosa. Di solito va lasciata la rete normale.': 'With a VPN here, all channels go through it and it stays connected as long as you watch something. Usually it is best left on the normal network.',
    'Tutto il resto passa da': 'Everything else goes through', 'Salva la scelta': 'Save the choice', 'VPN accese': 'VPNs on',
    'Se un canale non è disponibile da qui, trova da sola la VPN giusta': 'If a channel is not available from here, find the right VPN by itself',
    'Usala solo per i canali che hai il diritto di vedere anche da qui, per esempio con il tuo abbonamento mentre sei in viaggio.': 'Use it only for channels you have the right to watch from here too, for example with your subscription while you are travelling.',
    'Aggiungi una VPN': 'Add a VPN', 'File .ovpn o .conf': '.ovpn or .conf file',
    'Nome (vuoto = quello del file)': 'Name (empty = the file\'s one)',
    'Nome utente, se la VPN lo chiede (spesso non è l\'email dell\'abbonamento)': 'User name, if the VPN asks for it (often it is not the email of the subscription)',
    'Password, se la VPN la chiede': 'Password, if the VPN asks for it', 'Aggiungi VPN': 'Add VPN',
    'Fai un backup adesso': 'Make a backup now',
    'Controllo parentale': 'Parental control',
    'Quello che blocchi chiede un PIN su TV, browser, app e ogni altro lettore collegato a questo server: è il server a non mandare il canale, quindi non basta conoscerne l\'indirizzo.': 'What you block takes a PIN on TVs, browsers, apps and any other player linked to this server: it is the server that does not send the channel, so knowing its address is not enough.',
    'Adesso è spento e non blocca nulla. Accendendolo si bloccano da soli i gruppi per adulti; il resto lo scegli dopo.': 'It is off now and blocks nothing. Turning it on blocks the groups for adults by itself; you choose the rest afterwards.',
    'Scegli un PIN, da 4 a 8 cifre': 'Choose a PIN, 4 to 8 digits', 'Scrivilo di nuovo': 'Type it again', 'Accendi il controllo parentale': 'Turn parental control on',
    'È acceso: scrivi il PIN per vedere e cambiare i blocchi': 'It is on: type the PIN to see and change the blocks', 'Sblocca': 'Unlock', 'Richiudi adesso': 'Lock again now',
    'Cerca un canale, un gruppo o una playlist da bloccare': 'Search a channel, a group or a playlist to block', 'Bloccati adesso': 'Blocked now', 'Gruppi per adulti': 'Groups for adults',
    'Non farli nemmeno comparire finché non c\'è il PIN': 'Do not even show them until the PIN is typed', 'Si riconoscono da queste parole nel nome:': 'They are recognised by these words in the name:',
    'Altre parole, separate da virgole': 'Other words, separated by commas', 'Salva le parole': 'Save the words', 'Utenti senza blocchi': 'Users without blocks',
    'Per loro il controllo parentale non vale: serve per chi guarda con Kodi, VLC e altri lettori, che non possono chiedere il PIN. Dai il loro indirizzo solo a chi può vedere tutto.': 'Parental control does not apply to them: it is for those who watch with Kodi, VLC and other players, which cannot ask for the PIN. Give their address only to those who may see everything.',
    'Cambia il PIN o spegni': 'Change the PIN or turn it off', 'PIN attuale': 'Current PIN', 'PIN nuovo': 'New PIN', 'Cambia il PIN': 'Change the PIN', 'Spegni il controllo parentale': 'Turn parental control off',
    'PIN dimenticato': 'Forgotten PIN', 'Il PIN non si può rileggere. Sul computer del server cancella il file': 'The PIN cannot be read back. On the server\'s computer delete the file',
    'nella cartella dei dati e riavvia il server: il controllo parentale si spegne, con tutti i suoi blocchi. Il resto non cambia.': 'in the data folder and restart the server: parental control turns off, with all its blocks. The rest does not change.',
    'Che cosa non può fare': 'What it cannot do',
    'Chi ha in mano un dispositivo può sempre togliere l\'app o aprire la playlist originale altrove. Chi amministra il server può spegnere tutto come scritto qui sopra. Ai dispositivi associati arrivano le playlist con i loro indirizzi veri: lì vale il PIN dell\'app, non questo.': 'Whoever owns a device can always remove the app or open the original playlist elsewhere. Whoever manages the server can turn everything off as written above. Linked devices receive the playlists with their real addresses: there the app\'s own PIN applies, not this one.',
  };
  const inEnglish = (t) => { const k = t.replace(/\s+/g, ' ').trim(); return texts[k] ? t.replace(/\S[^]*\S|\S/, () => texts[k]) : t; };
  document.documentElement.lang = 'en';
  const walk = (n) => {
    if (n.nodeType === 3) { const t = inEnglish(n.data); if (t !== n.data) n.data = t; return; }
    if (n.nodeName === 'SCRIPT' || n.nodeName === 'STYLE') return;
    if (n.getAttribute) for (const a of ['aria-label', 'placeholder', 'title', 'alt', 'data-group']) if (n.hasAttribute(a)) n.setAttribute(a, inEnglish(n.getAttribute(a)));
    for (const c of [...n.childNodes]) walk(c);
  };
  walk(document.documentElement);
}
const $ = (id) => document.getElementById(id);
const KEY = 'palinsestra-token';
// Until the browser is closed, or for ever if the administrator asks for it.
const memory = (kind) => { try { return window[kind].getItem(KEY); } catch { return null; } };
let admin = memory('sessionStorage') || memory('localStorage') || '';
function keep(token, always) {
  admin = token;
  try {
    for (const s of [sessionStorage, localStorage]) s.removeItem(KEY);
    if (token) (always ? localStorage : sessionStorage).setItem(KEY, token);
  } catch { /* without storage you log in again every time */ }
}
let timer = null;

function say(text, bad) {
  $('message').textContent = text;
  $('message').className = bad ? 'bad' : '';
}

async function api(method, path, body, token) {
  const res = await fetch('v1/' + path, {
    method,
    headers: { Authorization: 'Bearer ' + (token || admin) },
    body: body ? JSON.stringify(body) : undefined,
  });
  const data = await res.json().catch(() => ({}));
  if (res.status === 401 && !token) logout();
  if (!res.ok) throw new Error(data.message || T('Error ', 'Errore ') + res.status);
  return data;
}

const when = (t) => t ? new Date(t).toLocaleString(T('en-GB', 'it-IT'), { dateStyle: 'short', timeStyle: 'short' }) : T('never', 'mai');
const size = (n) => n > 1e9 ? (n / 1e9).toFixed(1) + ' GB' : (n / 1e6).toFixed(1) + ' MB';

function list(id, items, empty) {
  const ul = $(id);
  // The focus stays on the button just used even if the list is redrawn.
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
    if (item.tick) li.append(item.tick);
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
  say(T('One moment…', 'Un momento…'));
  try { say(await action() || T('Done.', 'Fatto.')); await load(); }
  catch (e) { say(e.message, true); }
  finally { button.disabled = false; }
}

// Estimate at 8 Mbit/s, typical of an HD channel.
function showSpace(s) {
  const spare = s.free - s.minFree;
  const hours = Math.floor(spare / 3.6e9);
  $('space').className = s.free === null || spare < 0 ? 'bad' : '';
  $('space').textContent = s.free === null ? T('Cannot read the free space: recordings are suspended.', 'Non riesco a leggere lo spazio libero: le registrazioni sono sospese.')
    : T('Free space: ', 'Spazio libero: ') + size(s.free) + '. ' + (spare < 0
      ? T('Too little: recordings are suspended until you have more than ', 'Troppo poco: le registrazioni sono sospese finché non superi ') + size(s.minFree) + '.'
      : T('Enough for ', 'Bastano per ') + (hours < 1 ? T('less than an hour', 'meno di un\'ora') : T('about ', 'circa ') + hours + (hours === 1 ? T(' hour', ' ora') : T(' hours', ' ore'))) + T(' in HD, leaving free ', ' in HD, lasciando liberi ') + size(s.minFree) + '.');
}

function facts(all) {
  $('overview').replaceChildren(...Object.entries(all).map(([name, value]) => {
    const box = document.createElement('div'), dt = document.createElement('dt'), dd = document.createElement('dd');
    dt.textContent = name;
    dd.textContent = value;
    box.append(dt, dd);
    return box;
  }));
}

/// What calls for attention, at the top of the overview.
const alerts = { server: [], found: [] };
const alertPlaces = { space: 'impostazioni', recording: 'registrazioni', source: 'playlist', guide: 'guide' };
function showAlerts() {
  const all = [
    ...alerts.found.map((a) => ({
      title: a.title, lines: [[a.text + (a.at ? ' · ' + when(a.at) : ''), a.urgent]],
      actions: [
        [T('Open', 'Apri'), async () => { location.hash = alertPlaces[a.kind]; return T('Done.', 'Ecco.'); }],
        ...(a.dismissible ? [[T('Seen', 'Ho visto'), async () => { alerts.found = await api('POST', 'alerts/seen', { ids: [a.id] }); showAlerts(); return T('Done.', 'Fatto.'); }]] : []),
      ],
    })),
    ...alerts.server.map(([title, text, to]) => ({ title, lines: [[text]], actions: to === 'panoramica' ? [] : [[T('Open', 'Apri'), async () => { location.hash = to; return T('Done.', 'Ecco.'); }]] })),
  ];
  $('alerts').hidden = !all.length;
  list('alerts', all, '');
}
const loadAlerts = async () => { alerts.found = await api('GET', 'alerts'); showAlerts(); };

function showStatus(s) {
  showSpace(s.recordingSpace);
  $('playlist-url').value = s.playlistUrl;
  $('guide-url').value = s.guideUrl;
  const viewers = s.streams.reduce((n, x) => n + x.clients, 0);
  facts({
    [T('Channels', 'Canali')]: s.ready ? s.channels.toLocaleString(T('en-GB', 'it-IT')) : T('loading them…', 'li sto caricando…'),
    [T('Watching', 'Stanno guardando')]: viewers === 0 ? T('none', 'nessuno') : viewers === 1 ? T('1 device', '1 dispositivo') : viewers + T(' devices', ' dispositivi'),
    [T('Free space', 'Spazio libero')]: s.recordingSpace.free === null ? T('cannot be read', 'non si legge') : size(s.recordingSpace.free),
    [T('Conversions for the browsers', 'Conversioni per i browser')]: !s.conversion.available ? T('ffmpeg is missing', 'manca ffmpeg') : s.conversion.active ? s.conversion.active + T(' in progress', ' in corso') + (s.conversion.video ? ', ' + s.conversion.video + T(' with the video', ' con il video') : T(', audio or container only', ', solo audio o contenitore')) : T('none in progress', 'nessuna in corso'),
    [T('On since', 'Acceso dalle')]: when(s.startedAt),
    [T('Version', 'Versione')]: s.update.version ? s.update.version : s.update.known ? T('of ', 'del ') + when(s.update.date) : T('unknown', 'non si sa'),
  });
  showUpdate(s.update);
  alerts.server = [
    ...(s.update.stage === 'available' ? [[T('There is a new version of the server', 'C\'è una versione nuova del server'), (s.update.newVersion || modifications(s.update.changes.length)) + (s.update.canRun ? T(': it installs with one click.', ': si installa con un clic.') : T(': here is how to install it.', ': ti dico come installarla.')), 'aggiornamenti']] : []),
    ...(s.conversion.available ? [] : [[T('ffmpeg is missing: some channels will not play in the browser', 'Manca ffmpeg: nel browser alcuni canali non si vedranno'), T('Run the server\'s installation script again: it adds it.', 'Rilancia lo script d\'installazione del server, che lo aggiunge.'), 'panoramica']]),
    ...(s.ready && !s.channels ? [[T('No channels yet', 'Ancora nessun canale'), T('Start by adding a playlist.', 'Comincia aggiungendo una playlist.'), 'playlist']] : []),
  ];
  showAlerts();
  list('streams', s.streams.map((x) => ({
    title: x.name,
    lines: [[x.source + ' · ' + (x.clients === 1 ? T('1 device', '1 dispositivo') : x.clients + T(' devices', ' dispositivi')) + ' · ' + size(x.bytes) + T(' · since ', ' · dalle ') + when(x.since)]],
  })), T('Nobody is watching.', 'Nessuno sta guardando.'));
}

// ------------------------------------------------------------------ updates

const modifications = (n) => n === 1 ? T('One change', 'Una modifica') : n + T(' changes', ' modifiche');
// The script's steps, in the order in which it reports them.
const updateSteps = { asked: [0, T('Starting the update…', 'Avvio l\'aggiornamento…')], download: [1, T('downloading what is new', 'scarico le novità')], packages: [2, T('preparing the system', 'preparo il sistema')], tools: [3, T('preparing the tools', 'preparo gli strumenti')], build: [4, T('building the server: this is the longest part', 'compilo il server: è la parte più lunga')], install: [5, T('installing and restarting: the page comes back by itself shortly', 'installo e riavvio: la pagina torna da sola tra poco')] };
let updating = false;

function showUpdate(u) {
  const job = u.job || {}, step = updateSteps[job.step];
  $('update-version').textContent = u.known
    ? T('Installed version: ', 'Versione installata: ') + (u.version ? u.version + ', ' : '') + T('of ', 'del ') + when(u.date) + ' (' + u.commit + ')'
    : T('This server does not know its version: it was installed by hand, or before the scripts wrote it down. Update it once as explained below: from then on you find it here.', 'Questo server non sa che versione è: è stato installato a mano, oppure prima che gli script lo scrivessero. Aggiornalo una volta come spiegato qui sotto: da lì in poi lo trovi scritto qui.');
  // Just finished: the page itself may have changed.
  if (updating && job.step === 'done') { location.reload(); return; }
  updating = !!step;
  const done = job.step === 'done' ? T(' The last update made from here succeeded, ', ' L\'ultimo aggiornamento fatto da qui è riuscito, ') + when(job.at) + '.' : '';
  let text, bad = false;
  if (step) text = step[0] ? T('Step ', 'Passo ') + step[0] + T(' of 5: ', ' di 5: ') + step[1] + T('. It can take a few minutes; meanwhile the server works.', '. Possono volerci alcuni minuti; intanto il server funziona.') : step[1];
  else if (job.step === 'failed') { bad = true; text = T('The update failed', 'L\'aggiornamento non è riuscito') + (job.error ? ': ' + job.error : '.') + T(' You can try again, from here or by hand.', ' Puoi riprovare, da qui o a mano.'); }
  else if (job.step === 'ignored') { bad = true; text = T('The server could not start the update by itself: do it by hand once, then the button will work.', 'Il server non è riuscito ad avviare l\'aggiornamento da solo: fallo a mano una volta, poi il pulsante funzionerà.'); }
  else if (!u.known) text = '';
  else if (u.stage === 'checking') text = T('Checking for a new version…', 'Controllo se c\'è una versione nuova…');
  else if (u.stage === 'current') text = T('✓ You already have the latest version. Last check: ', '✓ Hai già l\'ultima versione. Ultimo controllo: ') + when(u.checkedAt) + '.' + done;
  else if (u.stage === 'available') text = T('There is a new version', 'C\'è una versione nuova') + (u.newVersion ? ', ' + T('the ', 'la ') + u.newVersion : '') + (u.latest ? T(', of ', ', del ') + when(u.latest) : '') + (u.changes.length ? T(', with ', ', con ') + modifications(u.changes.length).toLowerCase() + ':' : '.');
  else if (u.stage === 'failed') { bad = true; text = u.problem; }
  else text = done ? '✓' + done + T(' Checking shortly if there is more.', ' Tra poco controllo se c\'è altro.') : T('Not checked yet.', 'Non ho ancora controllato.');
  $('update-state').textContent = text;
  $('update-state').className = bad ? 'bad' : '';
  $('update-progress').hidden = !step;
  const changes = !step && u.stage === 'available' ? u.changes : [];
  $('update-changes').hidden = !changes.length;
  $('update-changes').replaceChildren(...changes.slice(0, 8).concat(changes.length > 8 ? [T('… and more: ', '… e altre ') + (changes.length - 8)] : []).map((c) => {
    const li = document.createElement('li');
    li.textContent = '• ' + c;
    return li;
  }));
  $('update-run').hidden = !u.canRun || !!step || u.stage !== 'available';
  $('update-check').hidden = !u.known || !!step;
  // By hand: where the button is not there, or when it did not make it.
  const manual = !step && (!u.canRun || job.step === 'failed' || job.step === 'ignored');
  $('update-manual').hidden = !manual;
  $('update-how').textContent = u.kind === 'docker'
    ? T('With Docker the server cannot update itself: a container cannot rebuild itself. On the computer that hosts it open the terminal and run this command. Playlists, settings and recordings stay.', 'Con Docker il server non può aggiornarsi da solo: un container non può ricostruire se stesso. Sul computer che lo ospita apri il terminale e lancia questo comando. Playlist, impostazioni e registrazioni restano.')
    : u.command ? T('On the server\'s computer open the terminal and run this command. Playlists, settings and recordings stay.', 'Sul computer del server apri il terminale e lancia questo comando. Playlist, impostazioni e registrazioni restano.')
    : T('Run again the command you installed the server with: the same one updates it. You find it in the guide “Installing the server”, chapter “Updating”. Playlists, settings and recordings stay.', 'Rilancia il comando con cui hai installato il server: è lo stesso che lo aggiorna. Lo trovi nella guida «Installare il server», al capitolo «Aggiornare». Playlist, impostazioni e registrazioni restano.');
  $('update-command-row').hidden = !u.command;
  $('update-command').value = u.command || '';
  const link = $('menu').querySelector('a[href="#aggiornamenti"]');
  if (link) link.textContent = T('Updates', 'Aggiornamenti') + (u.stage === 'available' && !step ? ' ●' : '');
}
$('update-check').onclick = (e) => run(e.target, async () => {
  const u = await api('POST', 'update/check');
  return u.stage === 'available' ? T('There is a new version.', 'C\'è una versione nuova.') : u.stage === 'current' ? T('You already have the latest version.', 'Hai già l\'ultima versione.') : T('Check failed.', 'Controllo non riuscito.');
});
$('update-run').onclick = (e) => run(e.target, async () => {
  if (!confirm(T('Update the server now?\n\nIt can take a few minutes. At the end the server restarts: whoever is watching sees a pause of a few seconds. Playlists, settings and recordings stay.', 'Aggiornare il server adesso?\n\nPossono volerci alcuni minuti. Alla fine il server si riavvia: chi sta guardando vede una pausa di qualche secondo. Playlist, impostazioni e registrazioni restano.'))) return T('Nothing has changed.', 'Non è cambiato nulla.');
  await api('POST', 'update/run');
  return T('Update started: you can leave this page open.', 'Aggiornamento avviato: puoi lasciare aperta questa pagina.');
});

// The WorldLiveTV add-on: same texts as app/lib/src/ui/addon_section.dart. Asked for only when the
// section is opened, because the component may be on another machine.
let addon = null;
async function loadAddon() {
  try { showAddon(await api('GET', 'worldlive/addon')); } catch (e) {
    // Without the component there is nothing to update; otherwise the reason is worth showing.
    if (!addon && /--worldlivetv/.test(e.message)) return;
    $('addon').hidden = false;
    $('addon-checked').textContent = e.message;
    $('addon-checked').className = 'bad';
  }
}
function showAddon(a) {
  addon = a;
  $('addon').hidden = false;
  if (a.updating) setTimeout(() => { if (!$('aggiornamenti').hidden) loadAddon(); }, 3000);
  $('addon-version').textContent = a.installed ? T('Installed version: ', 'Versione installata: ') + a.installed : T('Not downloaded yet', 'Non ancora scaricato');
  $('addon-checked').className = a.error ? 'bad' : '';
  $('addon-checked').textContent = !a.checkedAt ? T('Not checked yet', 'Non ho ancora controllato')
    : T('Last check: ', 'Ultimo controllo: ') + when(a.checkedAt) + (a.error ? T(', failed (', ', non riuscito (') + a.error + T('). It tries again by itself.', '). Riprova da solo.') : T(', succeeded', ', riuscito'));
  $('addon-skipped').hidden = !a.skipped;
  $('addon-skipped').textContent = a.skipped ? T('You set aside version ', 'Hai messo da parte la versione ') + a.skipped + T(': the automatic check skips it until a newer one comes out. “Update now” installs it again.', ': il controllo automatico la salta finché non ne esce una più nuova. «Aggiorna adesso» la rimette.') : '';
  $('addon-rollback').hidden = !a.previous;
  $('addon-rollback').textContent = T('Go back to the previous version', 'Torna alla versione precedente') + (a.previous ? ' (' + a.previous + ')' : '');
}
$('addon-update').onclick = (e) => run(e.target, async () => {
  const before = addon && addon.installed;
  try { showAddon(await api('POST', 'worldlive/addon/update')); } catch (x) { await loadAddon(); throw x; }
  return addon.installed === before ? T('✓ You already have the latest version.', '✓ Hai già l\'ultima versione.') : T('✓ Updated: ', '✓ Aggiornato: ') + addon.installed + '.';
});
$('addon-rollback').onclick = (e) => run(e.target, async () => {
  if (!confirm(T('Go back to ', 'Tornare alla versione ') + addon.previous + '?\n\n' + T('Version ', 'La versione ') + addon.installed + T(' is set aside: the automatic check does not install it again until a newer one comes out. To have it back press “Update now”.', ' viene messa da parte: il controllo automatico non la rimette finché non ne esce una più nuova. Per riaverla premi «Aggiorna adesso».'))) return T('Nothing has changed.', 'Non è cambiato nulla.');
  showAddon(await api('POST', 'worldlive/addon/rollback'));
  return T('✓ You are now using version ', '✓ Adesso usi la versione ') + addon.installed + '.';
});

const states = { scheduled: T('Scheduled', 'In programma'), recording: T('Recording', 'In registrazione'), done: T('Finished', 'Finita'), failed: T('Failed', 'Non riuscita') };
let channels = [];

function margins(before, after) {
  const parts = [...(before > 0 ? [before + T(' min before', ' min prima')] : []), ...(after > 0 ? [after + T(' min after', ' min dopo')] : [])];
  return parts.length ? T('plus ', 'più ') + parts.join(T(' and ', ' e ')) : '';
}

const qualities = { good: T('Good stream', 'Flusso buono'), fair: T('Stream with some problems', 'Flusso con qualche problema'), poor: T('Stream with many problems', 'Flusso con molti problemi') };
const mbit = (n) => (n / 1e6).toFixed(1).replace('.', T('.', ',')) + ' Mbit/s';

function health(r) {
  if (!r.quality) return [];
  return [[[
    r.paused ? T('Paused', 'In pausa') : qualities[r.quality],
    ...(r.state === 'recording' && r.rate ? [T('now ', 'adesso ') + mbit(r.rate)] : []),
    ...(r.averageRate ? [T('average ', 'media ') + mbit(r.averageRate)] : []),
    ...(r.holeCount ? [r.holeCount + (r.holeCount === 1 ? T(' interruption', ' interruzione') : T(' interruptions', ' interruzioni')) + ', ' + r.lostSeconds + T(' s lost', ' s persi')] : []),
    ...(r.streamErrors ? [r.streamErrors + T(' errors in the stream', ' errori nel flusso')] : []),
  ].join(' · ')]];
}

function showRecordings(all) {
  tickRecordings.draw(all.map(recordingItem));
  list('recordings', all.map((r) => ({
    tick: tickRecordings.tick(recordingItem(r)),
    title: r.title,
    lines: [
      [states[r.state] + ' · ' + r.channel + (r.playlist ? T(' (from “', ' (da «') + r.playlist + T('”)', '»)') : '') + ' · ' + when(r.start) + ' – ' + when(r.stop) + ' · ' + size(r.bytes)],
      ...(margins(Math.round(r.before / 60), Math.round(r.after / 60)) ? [[margins(Math.round(r.before / 60), Math.round(r.after / 60))]] : []),
      ...health(r),
      ...(r.error ? [[r.error, true]] : []),
    ],
    actions: [
      ...(r.url ? [[T('Download', 'Scarica'), async () => { Object.assign(document.createElement('a'), { href: r.url, download: '' }).click(); return T('Download started.', 'Scaricamento avviato.'); }]] : []),
      ...(r.state === 'recording' ? [[r.paused ? T('Resume', 'Riprendi') : T('Pause', 'Pausa'), () => api('POST', 'recordings/' + r.id + (r.paused ? '/resume' : '/pause')).then(() => r.paused ? T('Recording resumed.', 'Registrazione ripresa.') : T('Recording paused: this part does not stay in the file.', 'Registrazione in pausa: questo tratto non resta nel file.'))]] : []),
      ...(r.state === 'recording' ? [[T('Stop', 'Ferma'), () => api('POST', 'recordings/' + r.id + '/stop').then(() => T('Recording stopped.', 'Registrazione fermata.'))]] : []),
      [T('Delete', 'Elimina'), () => remove(T('“', '«') + r.title + T('”, file included', '», file compreso'), 'recordings/' + r.id)],
    ],
  })), T('No recordings.', 'Nessuna registrazione.'));
}

// Equal names told apart by the group.
async function loadChannels() {
  channels = (await api('GET', 'channels?guide=0')).map((c) => ({ id: c.id, name: c.name, path: c.group, group: c.group.join(' › '), variants: c.variants, drm: c.drm, recordFrom: c.recordFrom, label: c.name + ' — ' + c.group.join(' › ') }));
  $('rec-channels').replaceChildren(...channels.map((c) => { const o = document.createElement('option'); o.value = c.label; return o; }));
  // For the rules: the groups too, with their subgroups.
  groupPlaces = new Map();
  for (const c of channels) for (let i = 1; i <= c.path.length; i++) groupPlaces.set(T('Group: ', 'Gruppo: ') + c.path.slice(0, i).join(' › '), c.path.slice(0, i));
  $('rule-places').replaceChildren(...[...groupPlaces.keys(), ...channels.map((c) => c.label)].map((v) => { const o = document.createElement('option'); o.value = v; return o; }));
}

// At most 50 rows at a time: a playlist can have tens of thousands of channels.
let shownChannels = 0;
function showChannels(more) {
  const words = $('channel-text').value.toLowerCase().split(/\s+/).filter(Boolean);
  const found = channels.filter((c) => words.every((w) => c.label.toLowerCase().includes(w)));
  if (!more) { shownChannels = 0; $('channels').replaceChildren(); }
  const rows = found.slice(shownChannels, shownChannels + 50).map(channelRow);
  $('channels').append(...rows);
  shownChannels += rows.length;
  $('channel-count').textContent = found.length ? shownChannels + T(' of ', ' di ') + found.length + (found.length === 1 ? T(' channel', ' canale') : T(' channels', ' canali')) : T('No channels found.', 'Nessun canale trovato.');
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
  group.textContent = c.group + (c.variants > 1 ? ' · ' + c.variants + T(' versions', ' versioni') : '') + (c.recordFrom ? T(' · DRM: it is recorded from the unprotected version of “', ' · DRM: si registra dalla versione non protetta di «') + c.recordFrom + T('”', '»') : c.drm === 'yes' ? T(' · DRM: protected, the server neither passes nor records it', ' · DRM: protetto, il server non lo passa né lo registra') : c.drm ? T(' · DRM? Perhaps protected: you find out by opening it', ' · DRM? Forse protetto: si scopre aprendolo') : '');
  box.append(c.name, group);
  const links = document.createElement('div');
  links.className = 'links';
  links.hidden = true;
  const b = plainButton('Link', T('Link of ', 'Link di ') + c.name, async () => {
    if (links.hidden) {
      b.disabled = true;
      // Outside v1: the same address used by TVs and apps.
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
    for (const [what, full, hidden] of [[T('Server link', 'Link del server'), v.server, v.serverHidden], [T('Original link', 'Link originale'), v.url, v.hidden]]) {
      const p = document.createElement('p');
      p.textContent = what + of;
      parts.push(p);
      if (!full) { p.textContent += T(': there is none, the server cannot relay this channel.', ': non c\'è, il server non può inoltrare questo canale.'); continue; }
      const code = document.createElement('code');
      code.textContent = open ? full : hidden;
      parts.push(code, plainButton(T('Copy', 'Copia'), T('Copy ', 'Copia ') + what.toLowerCase() + T(' of ', ' di ') + c.name + of, () => copyText(full, full === hidden ? T('Copied.', 'Copiato.') : T('Copied in full: it contains a login, give it only to people you trust.', 'Copiato per intero: contiene credenziali, dallo solo a chi ti fidi.'))));
    }
  }
  if (versions.some((v) => v.url !== v.hidden || v.server !== v.serverHidden)) {
    const b = plainButton(open ? T('Cover', 'Copri') : T('Show all', 'Mostra tutto'), (open ? T('Cover the login of ', 'Copri le credenziali di ') : T('Show the whole link of ', 'Mostra tutto il link di ')) + c.name, () => {
      drawLinks(box, c, versions, !open);
      box.lastElementChild.focus();
    });
    parts.push(b);
  }
  box.replaceChildren(...parts);
}

async function copyText(text, done) {
  try { await navigator.clipboard.writeText(text); return say(done); } catch { /* Over http the modern clipboard is not available. */ }
  const back = document.activeElement, field = document.createElement('textarea');
  field.value = text;
  document.body.append(field);
  field.select();
  const ok = document.execCommand('copy');
  field.remove();
  back.focus();
  say(ok ? done : T('Could not copy: select the link and press Ctrl+C.', 'Copia non riuscita: seleziona il link e premi Ctrl+C.'), !ok);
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

const dayNames = [T('Monday', 'lunedì'), T('Tuesday', 'martedì'), T('Wednesday', 'mercoledì'), T('Thursday', 'giovedì'), T('Friday', 'venerdì'), T('Saturday', 'sabato'), T('Sunday', 'domenica')];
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

let groupPlaces = new Map();
// Channels and groups chosen for the rule in the form: { label, id } o { label, group }.
let ruleWhere = [];
let ruleId = null;
let ruleEnabled = true;
const matchNames = { contains: T('in the title', 'nel titolo'), startsWith: T('at the start of the title', 'a inizio titolo'), exact: T('exact title', 'titolo esatto'), regex: T('regular expression', 'espressione regolare') };
const filterWords = { title: T('title', 'titolo'), subtitle: T('subtitle', 'sottotitolo'), description: T('plot', 'trama') };
// Both languages are read, whatever the page's.
const filterPlaces = { titolo: 'title', title: 'title', sottotitolo: 'subtitle', subtitle: 'subtitle', trama: 'description', plot: 'description' };

function showRules(all) {
  list('rules', all.map((r) => ({
    title: r.label || r.text,
    lines: [
      [[
        ...(r.label ? [T('looks for “', 'cerca «') + r.text + T('”', '»')] : []),
        matchNames[r.match] + (r.everywhere ? T(' or in the plot', ' o nella trama') : ''),
        r.channel || T('all channels', 'tutti i canali'),
        r.days.length ? r.days.map((d) => dayNames[d - 1]).join(', ') : T('every day', 'tutti i giorni'),
        ...(r.fromMinute !== undefined || r.toMinute !== undefined ? [T('from ', 'dalle ') + hm(r.fromMinute ?? 0) + T(' to ', ' alle ') + hm(r.toMinute ?? 1439)] : []),
        ...(r.keep ? [T('keeps the last ', 'tiene le ultime ') + r.keep] : []),
        ...(r.folder ? [T('folder ', 'cartella ') + r.folder] : []),
        ...(r.limit ? [T('made ', 'fatte ') + r.made + T(' of ', ' di ') + r.limit] : []),
      ].join(' · ')],
      [r.enabled ? T('Scheduled: ', 'In programma: ') + r.planned : T('Off', 'Spenta')],
      ...(r.blocked || []).map((b) => [T('It does not record on ', 'Non registra su ') + b.channel + ': ' + b.reason + '.', true]),
      ...(r.skipped ? [[(r.skipped === 1 ? T('One programme skipped', 'Una trasmissione saltata') : r.skipped + T(' programmes skipped', ' trasmissioni saltate')) + T(': the provider has no free connections at that time. Waiting for the repeat.', ': il fornitore non ha collegamenti liberi a quell\'ora. Si aspetta la replica.'), true]] : []),
    ],
    actions: [
      [T('Edit', 'Modifica'), async () => { await editRule(r); return T('Change what you like and save.', 'Cambia ciò che vuoi e salva.'); }],
      [r.enabled ? T('Turn off', 'Spegni') : T('Turn on', 'Accendi'), () => api('PUT', 'rules/' + r.id, { ...r, enabled: !r.enabled }).then(() => T('Done.', 'Fatto.'))],
      [T('Delete', 'Elimina'), () => remove(T('the rule “', 'la regola «') + (r.label || r.text) + T('”? The recordings already made stay', '»? Le registrazioni già fatte restano'), 'rules/' + r.id)],
    ],
  })), T('No rules.', 'Nessuna regola.'));
}

function findChannel(text) {
  text = text.trim().toLowerCase();
  const c = channels.find((c) => c.label.toLowerCase() === text) || channels.find((c) => c.label.toLowerCase().startsWith(text));
  if (!c) throw new Error(T('Channel not found: choose it from the list.', 'Canale non trovato: sceglilo dall\'elenco.'));
  return c;
}

function showRuleWhere() {
  $('rule-where').replaceChildren(...ruleWhere.map((w) => {
    const li = document.createElement('li');
    const b = document.createElement('button');
    b.type = 'button';
    b.className = 'plain';
    b.textContent = T('Remove', 'Togli');
    b.setAttribute('aria-label', T('Remove ', 'Togli ') + w.label);
    b.onclick = () => { ruleWhere = ruleWhere.filter((x) => x !== w); showRuleWhere(); $('rule-channel').focus(); };
    li.append(w.label, ' ', b);
    return li;
  }));
}

// Adds what is written in the box: a group or a channel of the list.
function addRulePlace() {
  const text = $('rule-channel').value.trim();
  if (!text) return;
  const group = groupPlaces.get(text);
  const place = group ? { label: text, group } : (() => { const c = findChannel(text); return { label: c.label, id: c.id }; })();
  if (!ruleWhere.some((w) => w.label === place.label)) ruleWhere.push(place);
  $('rule-channel').value = '';
  showRuleWhere();
}

const filterLines = (id) => $(id).value.split('\n').map((l) => l.trim()).filter(Boolean).map((l) => {
  const m = /^(titolo|sottotitolo|trama|title|subtitle|plot)\s*:\s*(.+)$/i.exec(l);
  return m ? { where: filterPlaces[m[1].toLowerCase()], text: m[2] } : { where: 'any', text: l };
});
const filterText = (all) => (all || []).map((f) => (filterWords[f.where] ? filterWords[f.where] + ': ' : '') + f.text).join('\n');

function readRule() {
  const minutes = (id) => { const v = $(id).value; return v ? Number(v.slice(0, 2)) * 60 + Number(v.slice(3, 5)) : null; };
  const number = (id) => ($(id).value === '' ? null : Number($(id).value));
  // Scritto ma non ancora aggiunto: vale lo stesso.
  addRulePlace();
  return {
    text: $('rule-text').value,
    label: $('rule-label').value,
    match: $('rule-match').value,
    caseSensitive: $('rule-case').checked,
    everywhere: $('rule-everywhere').checked,
    channelIds: ruleWhere.filter((w) => w.id).map((w) => w.id),
    groups: ruleWhere.filter((w) => w.group).map((w) => w.group),
    days: [...$('rule-days').querySelectorAll('input:checked')].map((b) => Number(b.value)),
    fromMinute: minutes('rule-from'),
    toMinute: minutes('rule-to'),
    fromDate: $('rule-date-from').value || null,
    toDate: $('rule-date-to').value || null,
    minMinutes: number('rule-min') ?? 0,
    maxMinutes: number('rule-max') ?? 0,
    include: filterLines('rule-include'),
    exclude: filterLines('rule-exclude'),
    repeats: $('rule-repeats').value,
    before: number('rule-before'),
    after: number('rule-after'),
    folder: $('rule-folder').value,
    fileName: $('rule-file').value,
    keep: Number($('rule-keep').value),
    limit: number('rule-limit') ?? 0,
    priority: Number($('rule-priority').value),
    enabled: ruleEnabled,
  };
}

// Riempie il modulo con una regola (null = modulo vuoto per una nuova).
function fillRule(r) {
  ruleId = r ? r.id : null;
  ruleEnabled = r ? r.enabled : true;
  $('add-rule').reset();
  r = r || { match: 'contains', days: [], keep: 0 };
  const time = (m) => (m === undefined || m === null ? '' : hm(m));
  $('rule-text').value = r.text || '';
  $('rule-label').value = r.label || '';
  $('rule-match').value = r.match;
  $('rule-case').checked = !!r.caseSensitive;
  $('rule-everywhere').checked = !!r.everywhere;
  ruleWhere = [
    ...(r.channelIds || []).map((id, i) => ({ id, label: (channels.find((c) => c.id === id) || {}).label || (r.channelNames || [])[i] || id })),
    ...(r.groups || []).map((group) => ({ group, label: T('Group: ', 'Gruppo: ') + group.join(' › ') })),
  ];
  showRuleWhere();
  for (const b of $('rule-days').querySelectorAll('input')) b.checked = r.days.includes(Number(b.value));
  $('rule-from').value = time(r.fromMinute);
  $('rule-to').value = time(r.toMinute);
  $('rule-date-from').value = r.fromDate || '';
  $('rule-date-to').value = r.toDate || '';
  $('rule-min').value = r.minMinutes || 0;
  $('rule-max').value = r.maxMinutes || 0;
  $('rule-include').value = filterText(r.include);
  $('rule-exclude').value = filterText(r.exclude);
  $('rule-repeats').value = r.repeats || 'skip';
  $('rule-before').value = r.before ?? '';
  $('rule-after').value = r.after ?? '';
  $('rule-folder').value = r.folder || '';
  $('rule-file').value = r.fileName || '';
  $('rule-keep').value = r.keep;
  $('rule-limit').value = r.limit || 0;
  $('rule-priority').value = r.priority ?? 1;
  // Le opzioni avanzate si aprono da sole solo se la regola ne usa.
  $('rule-more').open = !!(r.label || r.caseSensitive || r.fromDate || r.toDate || r.minMinutes || r.maxMinutes || (r.include || []).length || (r.exclude || []).length || (r.repeats && r.repeats !== 'skip') || r.before != null || r.after != null || r.folder || r.fileName || r.limit || (r.priority ?? 1) !== 1);
  $('rule-heading').textContent = ruleId ? T('Edit the rule “', 'Modifica la regola «') + (r.label || r.text) + T('”', '»') : T('New rule', 'Nuova regola');
  $('rule-cancel').hidden = !ruleId;
  $('rule-found').hidden = true;
  $('rule-regex-help').hidden = r.match !== 'regex';
}

async function editRule(r) {
  if (!channels.length) await loadChannels();
  fillRule(r);
  $('rule-box').open = true;
  $('rule-text').focus();
}

let editing = null;

// --------------------------------------------------------- parental control

// The temporary token of the unlock, valid only for this page; the blocks; the channels, to search them.
let parentalKey = null, blocks = null, blockable = [];
const parentalApi = (body) => api(body ? 'PATCH' : 'GET', 'parental', body, parentalKey).catch((e) => { if (parentalKey && !body) { parentalKey = null; openParental(); } throw e; });

async function parentalAsk(path, body) {
  const r = await fetch('parental' + path, { method: body ? 'POST' : 'GET', headers: { Authorization: 'Bearer ' + (parentalKey || admin) }, body: body && JSON.stringify(body) }), data = await r.json().catch(() => ({}));
  if (!r.ok) throw Object.assign(new Error(data.message || T('Error ', 'Errore ') + r.status), { status: r.status });
  return data;
}

async function openParental() {
  for (const id of ['parental-new', 'parental-open', 'parental-rules']) $(id).hidden = true;
  let state;
  try { ({ state } = await parentalAsk('')); } catch (e) { if (parentalKey && e.status === 401) { parentalKey = null; return openParental(); } say(e.message, true); return undefined; }
  if (state && state.locked) { parentalKey = null; $('parental-open').hidden = false; return undefined; }
  if (!state) { parentalKey = null; $('parental-new').hidden = false; return undefined; }
  $('parental-until').textContent = T('Unlocked here until ', 'Sbloccato qui fino alle ') + new Date(state.until).toLocaleTimeString(T('en-GB', 'it-IT'), { timeStyle: 'short' }) + '.';
  try { blocks = await parentalApi(); } catch (e) { say(e.message, true); return undefined; }
  $('parental-rules').hidden = false;
  drawParental();
  const res = await fetch('tv/channels?all=1', { headers: { Authorization: 'Bearer ' + parentalKey } }).catch(() => null);
  blockable = res && res.ok ? (await res.json()).channels.map((c) => ({ kind: 'channel', id: c.id, name: c.name, where: c.group.join(' › ') })) : [];
  return undefined;
}

const KINDS = { channel: T('Channel', 'Canale'), group: T('Group', 'Gruppo'), source: T('Whole playlist', 'Playlist intera') };
/** Sends a change; the answer is how the blocks are now. */
async function changeParental(body, done) {
  blocks = await parentalApi(body);
  if (blocks.token) parentalKey = blocks.token;
  if (blocks.enabled) drawParental(); else { parentalKey = null; await openParental(); }
  return done;
}
const turnBlock = (x, on) => changeParental({ items: [{ kind: x.kind, id: x.id, on }] }, T('“', '«') + x.name + (on ? T('” now takes the PIN.', '» adesso chiede il PIN.') : T('” is no longer blocked.', '» non è più bloccato.')));

function drawParental() {
  const all = [...blocks.sources.map((x) => ({ ...x, kind: 'source' })), ...blocks.groups.map((x) => ({ ...x, kind: 'group' })), ...blocks.channels.map((x) => ({ ...x, kind: 'channel', locked: true }))];
  const line = (x, on, note) => ({ title: x.name, lines: [[[KINDS[x.kind], x.where, note].filter(Boolean).join(' · ')]], actions: [[on ? T('Unblock', 'Togli il blocco') : T('Block', 'Blocca'), () => turnBlock(x, !on)]] });
  const locked = all.filter((x) => x.locked), adult = all.filter((x) => x.adult && !x.locked);
  list('parental-list', [...locked.map((x) => line(x, true)), ...adult.map((x) => ({ title: x.name, lines: [[T('Group for adults: blocked by itself', 'Gruppo per adulti: bloccato da solo')]] }))], T('Nothing yet.', 'Ancora niente.'));
  const words = flat($('parental-find').value).split(/\s+/).filter(Boolean), isLocked = (x) => locked.some((y) => y.kind === x.kind && y.id === x.id);
  const found = words.length ? [...all.filter((x) => x.kind !== 'channel'), ...blockable].filter((x) => words.every((w) => flat(x.name).includes(w))) : [];
  $('parental-found').hidden = !words.length;
  list('parental-found', found.slice(0, 50).map((x) => line(x, isLocked(x))).concat(found.length > 50 ? [{ title: T('There are more: search to narrow them down.', 'Ce ne sono altri: cerca per restringere.') }] : []), T('Nothing with these words.', 'Niente con queste parole.'));
  $('parental-hide').checked = blocks.hideAdult;
  $('parental-words').textContent = blocks.keywords.join(', ');
  if (document.activeElement !== $('parental-more')) $('parental-more').value = blocks.extraKeywords.join(', ');
  $('parental-people').hidden = !blocks.users.length;
  list('parental-users', blocks.users.map((u) => ({ title: u.name, lines: [[u.free ? T('No blocks', 'Senza blocchi') : T('With the blocks', 'Con i blocchi')]], actions: [[u.free ? T('Apply the blocks', 'Applica i blocchi') : T('Remove the blocks', 'Togli i blocchi'), () => changeParental({ items: [{ kind: 'user', id: u.id, on: !u.free }] }, T('Done.', 'Fatto.'))]] })), '');
}
$('parental-find').oninput = drawParental;
/** Two equal PINs, or the reason. */
function twoPins(one, two) {
  const pin = $(one).value.trim();
  if (!/^\d{4,8}$/.test(pin)) throw new Error(T('The PIN has 4 to 8 digits', 'Il PIN ha da 4 a 8 cifre'));
  if (pin !== $(two).value.trim()) throw new Error(T('The two PINs are different.', 'I due PIN sono diversi.'));
  return pin;
}
const parentalForm = (id, work) => { $(id).onsubmit = async (e) => { e.preventDefault(); try { say(await work()); e.target.reset(); if (blocks && !$('parental-rules').hidden) drawParental(); } catch (error) { say(error.message, true); } }; };
parentalForm('parental-new', async () => { const said = await changeParental({ pin: twoPins('parental-pin', 'parental-again') }, T('Parental control on.', 'Controllo parentale acceso.')); await openParental(); return said; });
parentalForm('parental-open', async () => { const r = await parentalAsk('/unlock', { pin: $('parental-code').value.trim(), minutes: 30 }); parentalKey = r.token || null; await openParental(); return ''; });
parentalForm('parental-extra', () => changeParental({ extraKeywords: $('parental-more').value.split(',') }, T('Saved.', 'Salvato.')));
parentalForm('parental-change', async () => { const said = await changeParental({ pin: twoPins('parental-next', 'parental-next-again'), current: $('parental-now').value.trim() }, T('PIN changed.', 'PIN cambiato.')); await openParental(); return said; });
$('parental-hide').onchange = () => changeParental({ hideAdult: $('parental-hide').checked }, T('Saved.', 'Salvato.')).then(say, (e) => say(e.message, true));
$('parental-lock').onclick = () => parentalAsk('/lock', {}).then(openParental).then(() => say(T('Locked.', 'Bloccato.')), (e) => say(e.message, true));
$('parental-off').onclick = async () => {
  if (!$('parental-change').reportValidity() || !confirm(T('Turn parental control off? The PIN and all the blocks go.', 'Spegnere il controllo parentale? Spariscono il PIN e tutti i blocchi.'))) return;
  try { const current = $('parental-now').value.trim(); $('parental-change').reset(); say(await changeParental({ off: true, current }, T('Parental control off.', 'Controllo parentale spento.'))); } catch (e) { say(e.message, true); }
};

function showUsers(all) {
  const chosen = $('tv-user').value;
  $('tv-user').replaceChildren(new Option(T('All (sees every channel)', 'Tutti (vede ogni canale)'), ''), ...all.map((u) => new Option(u.name, u.id)));
  if (all.some((u) => u.id === chosen)) $('tv-user').value = chosen;
  $('tv-url').textContent = new URL('tv', location.href).href;
  $('web-url').textContent = new URL('./', location.href).href;
  list('users', all.map((u) => ({
    title: u.name,
    lines: [[(u.hiddenGroups.length ? (u.hiddenGroups.length === 1 ? T('1 hidden group', '1 gruppo nascosto') : u.hiddenGroups.length + T(' hidden groups', ' gruppi nascosti')) : T('Sees all channels', 'Vede tutti i canali')) + (u.recordings ? '' : T(' · without recordings', ' · senza registrazioni')) + (u.films ? '' : T(' · without films and series', ' · senza film e serie')) + (u.record ? '' : T(' · cannot record', ' · non può registrare')) + (u.providerLinks ? T(' · sees the original links', ' · vede i link originali') : '')]],
    actions: [
      [T('Addresses and preferences', 'Indirizzi e preferenze'), () => editUser(u)],
      [T('Delete', 'Elimina'), async () => {
        const done = await remove(T('the user “', 'l\'utente «') + u.name + T('”? Their addresses will stop working', '»? I suoi indirizzi smetteranno di funzionare'), 'users/' + u.id);
        if (editing === u.id && done === 'Eliminata.') closeUser();
        return done;
      }],
    ],
  })), T('No users.', 'Nessun utente.'));
}

async function editUser(u) {
  const groups = await api('GET', 'groups');
  editing = u.id;
  $('h-edit-user').textContent = T('Preferences of ', 'Preferenze di ') + u.name;
  showUserLinks(u);
  $('user-rename').value = u.name;
  for (const k of ['recordings', 'films', 'record', 'providerLinks']) $('user-' + k).checked = u[k];
  // The hidden groups that do not exist now too: they are not lost when saving.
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
  return T('Here are the preferences of ', 'Ecco le preferenze di ') + u.name + '.';
}

function showUserLinks(u) {
  $('user-playlist').value = u.playlistUrl;
  $('user-guide').value = u.guideUrl;
  $('user-web').value = u.webUrl;
}

function closeUser() {
  editing = null;
  $('edit-user').hidden = true;
}

const settingKeys = ['recordingsDir', 'minFreeGb', 'marginBefore', 'marginAfter', 'maxConversions', 'updateHours', 'backupHours', 'backupKeep'];

function showSettings(s) {
  const m = margins(s.marginBefore, s.marginAfter);
  $('rec-margins').textContent = m ? T('The margins are added to the time you choose: ', 'All\'orario che scegli si aggiungono i margini: ') + m + T('. They are changed in General settings.', '. Si cambiano in Impostazioni generali.') : '';
  for (const k of settingKeys) {
    // Never on top of what is being typed.
    if (!$('settings').contains(document.activeElement)) $('set-' + k).value = s[k];
    $('set-' + k).placeholder = s.defaults[k];
  }
}

const vpnStates = { off: T('Nothing goes through it yet', 'Non ci passa ancora nulla'), idle: T('Disconnected: it connects by itself when needed', 'Scollegata: si collega da sola quando serve'), up: T('Connected', 'Collegata'), connecting: T('Connecting…', 'Si collega…'), down: T('The server does not answer', 'Il server non risponde'), failed: T('Not working', 'Non funziona') };
let vpnTargets = [];
/// What is ticked in the picker, also when another search hides it, by its key.
const vpnPicked = new Map();

/// First [some], then how many more there are.
const few = (some, max = 6) => some.slice(0, max).join(', ') + (some.length > max ? T(' and ', ' e ') + (some.length - max) + T(' more', ' altri') : '');

const ruleName = (r) => (r.target.startsWith('g:') ? T('Group ', 'Gruppo ') + r.label : r.target.startsWith('s:') && !/^playlist /i.test(r.label) ? 'Playlist ' + r.label : r.label);

function vpnApplies(v, p) {
  const own = v.rules.filter((r) => r.vpn === p.id).map(ruleName);
  if (v.everything === p.id) return T('It applies to everything, except what you chose otherwise', 'Vale per tutto, tranne ciò per cui hai scelto altro');
  return own.length ? T('Only for: ', 'Solo per: ') + few(own) : T('For nothing yet: choose channels, groups or playlists below', 'Per ora per nulla: scegli qui sotto canali, gruppi o playlist');
}

/// The sentence at the top: which VPN is connected now, and for whom.
function vpnNow(v) {
  if (!v.enabled) return T('The VPNs are off: everything uses the normal network.', 'Le VPN sono spente: tutto usa la rete normale.');
  const up = v.profiles.filter((p) => p.state === 'up' || p.state === 'connecting');
  if (!up.length) return T('No VPN is connected now.', 'Adesso nessuna VPN è collegata.');
  return up.map((p) => p.name + (p.using.length ? T(' is connected for ', ' è collegata per ') + few(p.using) + '.' : T(' is connected, but nobody is watching through it: it disconnects by itself in less than a minute.', ' è collegata, ma nessuno ci sta guardando nulla: si scollega da sola in meno di un minuto.'))).join(' ');
}

function showVpn(v) {
  const names = Object.fromEntries(v.profiles.map((p) => [p.id, p.name]));
  $('vpn-now').hidden = $('add-vpn-rule').hidden = !v.profiles.length;
  if (v.profiles.length && !vpnTargets.length && !$('vpn').hidden) loadVpnTargets().catch(() => {});
  if ($('vpn-now').textContent !== vpnNow(v)) $('vpn-now').textContent = vpnNow(v);
  $('vpn-all').hidden = !names[v.everything];
  $('vpn-all').firstElementChild.textContent = names[v.everything] ? T('All channels go through ', 'Tutti i canali passano da ') + names[v.everything] + T(', so it stays connected whatever you watch. If you need it only for some, choose them below and press here: your choices stay as they are.', ', quindi resta collegata qualunque cosa guardi. Se ti serve solo per alcuni, sceglili qui sotto e premi qui: le scelte già fatte restano come sono.') : '';
  $('vpn-problem').hidden = v.available && !v.problem;
  $('vpn-problem').textContent = v.available ? v.problem || '' : T('The VPN component is missing: run the server\'s installation script again.', 'Manca il componente della VPN: rilancia lo script d\'installazione del server.');
  list('vpns', v.profiles.map((p) => ({
    title: p.name,
    lines: [
      [p.kindName + ' · ' + p.endpoint + (p.country ? T(' · Country: ', ' · Paese: ') + p.country.toUpperCase() : T(' · Country unknown', ' · Paese non noto'))],
      [(p.problem || (v.enabled ? vpnStates[p.state] : T('Off', 'Spenta'))) + (p.block ? T(' · if it drops, block', ' · se cade, blocca') : T(' · if it drops, use the normal network', ' · se cade, usa la rete normale')), v.enabled && (p.state === 'down' || p.state === 'failed')],
      [vpnApplies(v, p), v.everything === p.id],
    ],
    actions: [
      ...(p.state === 'up' || p.state === 'connecting' ? [[T('Disconnect now', 'Scollega subito'), () => api('POST', 'vpn/' + p.id + '/disconnect').then(() => p.name + (p.using.length ? T(' disconnected. What is being watched through it will connect it again: to stop that, remove it from the list below or turn the VPNs off.', ' scollegata. Ciò che si sta guardando da lì la ricollegherà: per evitarlo, toglilo dall\'elenco qui sotto o spegni le VPN.') : T(' disconnected.', ' scollegata.')))]] : []),
      [T('Test', 'Prova'), () => api('POST', 'vpn/' + p.id + '/test').then((r) => { if (r.problem) throw new Error(p.name + ': ' + r.problem); return p.name + T(' works.', ' funziona.'); })],
      [p.block ? T('Do not block', 'Non bloccare') : T('If it drops, block', 'Se cade, blocca'), () => api('PATCH', 'vpn/' + p.id, { block: !p.block }).then(() => T('Done.', 'Fatto.'))],
      [T('Country', 'Paese'), async () => { const c = prompt(T('Which country does it come out from: ', 'Da che Paese esce ') + p.name + T('? Two letters, such as it or ch', '? Due lettere, come it o ch'), p.country); if (c === null) return T('Nothing has changed.', 'Non è cambiato nulla.'); await api('PATCH', 'vpn/' + p.id, { country: c }); return T('Country saved.', 'Paese salvato.'); }],
      [T('Delete', 'Elimina'), () => remove(T('the VPN “', 'la VPN «') + p.name + T('”? What goes through it returns to the normal network', '»? Ciò che ci passa torna alla rete normale'), 'vpn/' + p.id)],
    ],
  })), T('No VPNs: add the first one below.', 'Nessuna VPN: aggiungi la prima qui sotto.'));
  list('vpn-rules', v.rules.map((r) => ({
    title: ruleName(r),
    lines: [[(r.vpn ? T('Goes through ', 'Passa da ') + names[r.vpn] : T('Always from the normal network', 'Sempre dalla rete normale')) + (r.auto ? T(' · found by itself', ' · trovata da sola') : '')]],
    actions: [[T('Remove', 'Togli'), () => api('DELETE', 'vpn/rules?target=' + encodeURIComponent(r.target)).then(() => T('Choice removed.', 'Scelta tolta.'))]],
  })), T('Nothing: every channel uses the normal network.', 'Nulla: ogni canale usa la rete normale.'));
  const vpns = v.profiles.map((p) => [p.name, p.id]);
  // The picker starts from a VPN: that is what one comes here for.
  const via = $('vpn-via').options.length > 1 ? $('vpn-via').value : null;
  for (const [id, all, value] of [['vpn-everything', [[T('Normal network', 'Rete normale'), ''], ...vpns], v.everything || ''], ['vpn-via', [...vpns, [T('Always the normal network', 'Sempre la rete normale'), '']], via === null || (via && !names[via]) ? (vpns[0] || ['', ''])[1] : via]]) {
    if (document.activeElement === $(id)) continue;
    $(id).replaceChildren(...all.map(([text, key]) => new Option(text, key)));
    $(id).value = value && names[value] ? value : '';
  }
  $('vpn-enabled').checked = v.enabled;
  $('vpn-auto').checked = v.auto;
}

let deviceTimer = null;

function deviceState(d) {
  if (!d.sync) return [T('Linked, but each has its own playlists', 'Collegato, ma ognuno ha le sue playlist')];
  if (d.busy) return [T('Comparing the playlists…', 'Confronto le playlist…')];
  if (d.away) return [T('Off, or with Palinsestra closed: the changes will reach it when it is back', 'Spento, o con Palinsestra chiusa: le modifiche gli arriveranno quando torna') + (d.last ? T('. Last the same: ', '. Uguali l\'ultima volta: ') + when(d.last) : '')];
  if (d.error) return [d.error, true];
  return [(d.last ? T('The same: ', 'Uguali: ') + when(d.last) : T('Waiting', 'In attesa')) + (d.listsOnly ? T(' · it decides groups and order itself', ' · gruppi e ordine li decide lui') : '')];
}

function showDevices(s) {
  clearTimeout(deviceTimer);
  const patch = (d, body) => api('PATCH', 'devices/' + d.id, body).then(() => T('Done.', 'Fatto.'));
  const answer = (d, m, choice) => api('POST', 'devices/' + d.id + '/missing', { list: m.list, choice }).then(() => T('Done.', 'Fatto.'));
  list('devices', s.devices.flatMap((d) => [{
    title: d.name,
    lines: [[d.address], deviceState(d)],
    actions: [
      [d.sync ? T('Do not keep the same', 'Non tenere uguali') : T('Keep the same', 'Tieni uguali'), () => d.sync || confirm(T('The playlists of the server and of “', 'Le playlist del server e di «') + d.name + T('” will be joined, and it will also receive addresses and passwords. Continue?', '» si uniranno, e gli arriveranno anche indirizzi e password. Continuo?')) ? patch(d, { sync: !d.sync }) : T('Nothing has changed.', 'Non è cambiato nulla.')],
      ...(d.sync ? [[d.listsOnly ? T('Same groups and order too', 'Uguali anche gruppi e ordine') : T('It decides groups and order itself', 'Gruppi e ordine li decide lui'), () => patch(d, { listsOnly: !d.listsOnly })]] : []),
      [T('Rename', 'Rinomina'), async () => { const name = prompt(T('Name of the device', 'Nome del dispositivo'), d.name); return name && name.trim() ? patch(d, { name }) : T('Nothing has changed.', 'Non è cambiato nulla.'); }],
      [T('Unlink', 'Scollega'), async () => { if (!confirm(T('Unlink “', 'Scollegare «') + d.name + T('”? Its playlists stay as they are.', '»? Le sue playlist restano come sono.'))) return T('Nothing has changed.', 'Non è cambiato nulla.'); await api('DELETE', 'devices/' + d.id); return T('Unlinked.', 'Scollegato.'); }],
    ],
  }, ...d.missing.map((m) => ({
    title: m.goneHere ? T('“', '«') + m.name + T('” is no longer on the server. What should happen to it on ', '» non è più sul server. Che faccio con ') + d.name + '?' : T('“', '«') + m.name + T('” is no longer on ', '» non è più su ') + d.name + T('. What should happen to it on the server?', '. Che faccio sul server?'),
    actions: [
      [m.goneHere ? T('Remove there too', 'Togli anche lì') : T('Remove it from the server too', 'Togli anche dal server'), () => answer(d, m, 'removeToo')],
      [T('Put it back', 'Rimettila'), () => answer(d, m, 'restore')],
      [T('Leave as it is', 'Lascia così'), () => answer(d, m, 'leave')],
    ],
  }))]), T('No linked devices.', 'Nessun dispositivo associato.'));
  $('device-sync').hidden = !s.devices.some((d) => d.sync);
  $('device-search').disabled = s.searching;
  $('device-search').textContent = s.searching ? T('Searching the network…', 'Cerco in rete…') : T('Search the network', 'Cerca in rete');
  $('found').hidden = !s.found.length;
  list('found', s.found.map((f) => ({
    title: f.name,
    lines: [[new URL(f.address).host + (f.pairing ? T(' · is showing a code', ' · sta mostrando un codice') : T(' · ask it to show the code', ' · fatti mostrare il codice'))]],
    actions: [[T('Choose', 'Scegli'), () => { $('device-address').value = new URL(f.address).host; setTimeout(() => $('device-code').focus(), 100); return T('Type the code you see on ', 'Scrivi il codice che vedi su ') + f.name + '.'; }]],
  })), '');
  if (s.searching || s.devices.some((d) => d.busy)) deviceTimer = setTimeout(loadDevices, 2000);
  return s;
}

const installSteps = {
  androidTv: [T('Settings › System › About: press OK seven times on “Android TV OS build”.', 'Impostazioni › Sistema › Informazioni: premi OK sette volte su «Build sistema operativo».'), T('Go back, enter “Developer options” and turn on “Wireless debugging” (if it is not there, “USB debugging” or “Network debugging”).', 'Torna indietro, entra in «Opzioni sviluppatore» e accendi «Debug wireless» (se non c\'è, «Debug USB» o «Debug di rete»).'), T('With “Wireless debugging” enter it, choose “Pair device with pairing code” and leave the code on the screen.', 'Con «Debug wireless» entraci, scegli «Associa dispositivo con codice di accoppiamento» e lascia il codice sullo schermo.')],
  fireTv: [T('Settings › My Fire TV › About: press OK seven times on the first entry.', 'Impostazioni › La mia Fire TV › Informazioni: premi OK sette volte sulla prima voce.'), T('Go back, enter “Developer options” and turn on “ADB debugging”. If it is not there, it is a new Fire TV with Vega OS: Android apps do not work there.', 'Torna indietro, entra in «Opzioni sviluppatore» e accendi «Debug ADB». Se non c\'è, è una Fire TV nuova con Vega OS: lì le app Android non vanno.')],
  lg: [T('Create a free account on webostv.developer.lge.com.', 'Crea un account gratuito su webostv.developer.lge.com.'), T('From the TV\'s store install “Developer Mode”, sign in with the account and turn on “Dev Mode Status”: the TV restarts.', 'Dal negozio della TV installa «Developer Mode», entra con l\'account e accendi «Dev Mode Status»: la TV si riavvia.'), T('Reopen “Developer Mode”, turn on “Key Server” and leave the app open: the code is the “Passphrase”.', 'Riapri «Developer Mode», accendi «Key Server» e lascia l\'app aperta: il codice è la «Passphrase».')],
};
const installStages = {
  pairing: T('Pairing the TV…', 'Abbino la TV…'), connect: T('Connecting to the TV…', 'Mi collego alla TV…'), authorize: T('Look at the TV: it asks whether to allow debugging. Choose “Allow” (or “OK”).', 'Guarda la TV: chiede se consentire il debug. Scegli «Consenti» (o «OK»).'),
  install: T('The TV is installing it: it may take a few minutes…', 'La TV la sta installando: può volerci qualche minuto…'), off: T('Turning debugging off…', 'Spengo il debug…'),
};
let installer = null, installTimer = null;
const installKind = () => $('install-kind').value === 'lg' ? 'lg' : 'android';
const installTarget = () => installer && installer.targets.find((t) => t.kind === installKind() && t.address === $('install-address').value.trim());

function installFields() {
  const lg = installKind() === 'lg', t = installTarget();
  $('install-steps').replaceChildren(...installSteps[$('install-kind').value].map((s) => { const li = document.createElement('li'); li.textContent = s; return li; }));
  $('install-code-field').hidden = !lg && (!t || !t.wireless || t.paired);
  $('install-code-label').textContent = lg ? T('“Passphrase” on the TV (upper case matters)', '«Passphrase» sulla TV (maiuscole comprese)') : T('Six-digit code on the TV', 'Codice di sei cifre sulla TV');
  $('install-port-field').hidden = lg || !t || !t.wireless || t.paired || !!t.pair;
  $('install-off-field').hidden = lg;
}

function installDone(r) {
  const start = (r.updated ? T('Updated', 'Aggiornata') : T('Installed', 'Installata')) + (r.name ? T(' on ', ' su ') + r.name : '') + T(': version ', ': versione ') + r.version + (r.opened ? T(', already open. ', ', già aperta. ') : '. ');
  if (r.kind === 'lg') return start + T('Now turn “Key Server” off, but leave “Dev Mode Status” on. Before 1000 hours pass press “EXTEND” in “Developer Mode”: if it expires, the TV removes the app.', 'Adesso spegni «Key Server», ma lascia acceso «Dev Mode Status». Prima che passino 1000 ore premi «EXTEND» in «Developer Mode»: se scade, la TV toglie l\'app.');
  return start + (r.off ? T('Debugging on the TV is off.', 'Il debug sulla TV è spento.') : T('Debugging is still on: turn it off on the TV, in “Developer options”.', 'Il debug è ancora acceso: spegnilo sulla TV, in «Opzioni sviluppatore».'));
}

function showInstaller(s) {
  clearTimeout(installTimer);
  installer = s;
  $('install-missing').hidden = s.available;
  $('install-url').textContent = new URL('installa/', location.href).href;
  list('install-files', s.packages.map((p) => ({ title: p.label, lines: [[p.name + T(' · version ', ' · versione ') + p.version]] })), T('No files yet.', 'Ancora nessun file.'));
  const found = s.targets.filter((t) => t.kind === installKind());
  $('install-targets').hidden = !found.length;
  list('install-targets', found.map((t) => ({
    title: t.name || T('TV found', 'TV trovata'), lines: [[t.address + (t.kind === 'lg' && !t.keys ? T(' · “Key Server” is off', ' · «Key Server» è spento') : '')]],
    actions: [[T('Choose', 'Scegli'), () => { $('install-address').value = t.address; installFields(); return T('TV chosen.', 'TV scelta.'); }]],
  })), '');
  $('install-search').disabled = s.searching || s.busy;
  $('install-search').textContent = s.searching ? T('Searching…', 'Cerco…') : T('Search for ready TVs', 'Cerca le TV pronte');
  $('install-go').disabled = s.busy || !s.available;
  $('install-state').className = s.stage === 'failed' ? 'bad' : '';
  $('install-state').textContent = s.stage === 'failed' ? s.problem : s.stage === 'done' ? installDone(s.result) : s.stage === 'send' ? T('Copying Palinsestra to the TV: ', 'Copio Palinsestra sulla TV: ') + s.percent + '%' : installStages[s.stage] || '';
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
  vpnTargets = [...(await api('GET', 'vpn/targets')).map((t) => ({ key: t.target, label: t.target.startsWith('g:') ? T('Group ', 'Gruppo ') + t.label : t.label, body: { target: t.target } })), ...channels.map((c) => ({ key: c.id, label: c.label, body: { channel: c.id } }))];
  showVpnPicks();
}

/// The picker: at most 100 rows at a time, the ticked ones always first.
function showVpnPicks() {
  const words = $('vpn-find').value.toLowerCase().split(/\s+/).filter(Boolean);
  const found = vpnTargets.filter((t) => !vpnPicked.has(t.key) && words.every((w) => t.label.toLowerCase().includes(w)));
  const rows = [...vpnPicked.values(), ...found.slice(0, 100)];
  for (const old of $('vpn-picks').querySelectorAll('label')) old.remove();
  $('vpn-picks').append(...rows.map((t) => {
    const l = document.createElement('label'), c = document.createElement('input');
    l.className = 'check';
    c.type = 'checkbox';
    c.checked = vpnPicked.has(t.key);
    // The row does not move under the finger: the ticked ones go first at the next search.
    c.onchange = () => { if (c.checked) vpnPicked.set(t.key, t); else vpnPicked.delete(t.key); countVpnPicks(found.length); };
    l.append(c, t.label);
    return l;
  }));
  countVpnPicks(found.length);
}

function countVpnPicks(found) {
  $('vpn-count').textContent = vpnPicked.size + (vpnPicked.size === 1 ? T(' ticked', ' spuntato') : T(' ticked', ' spuntati')) + (found > 100 ? T(' · there are more: search to narrow them down', ' · ce ne sono altri: cerca per restringere') : found ? '' : T(' · nothing else found', ' · non trovo altro'));
}

function showSources(sources) {
  if (!sources.length) $('add-source').parentElement.open = true;
  tickSources.draw(sources);
  list('sources', sources.map((s) => ({
    tick: tickSources.tick(s),
    title: s.name,
    lines: [
      [s.kind === 'derived' ? T('Derived playlist', 'Playlist derivata') : s.location],
      [(s.enabled ? '' : T('Off · ', 'Spenta · ')) + (s.entries ?? 0) + T(' entries · checked: ', ' voci · controllata: ') + when(s.checkedAt)],
      ...(s.pending ? [[T('Waiting: no channel gets in until you choose what to import.', 'In attesa: non entra nessun canale finché non scegli che cosa importare.'), true]] : []),
      ...(s.error ? [[T('Error: ', 'Errore: ') + s.error, true]] : []),
    ],
    actions: [
      ...(s.enabled || s.pending ? [[s.pending ? T('Choose what to import', 'Scegli che cosa importare') : T('Groups and channels', 'Gruppi e canali'), () => openLists('#import=' + encodeURIComponent(s.id) + '&back')]] : []),
      [T('Update', 'Aggiorna'), () => api('POST', 'refresh?source=' + encodeURIComponent(s.id)).then(() => T('Playlist updated.', 'Playlist aggiornata.'))],
      [s.enabled ? T('Turn off', 'Spegni') : T('Turn on', 'Accendi'), () => api('PATCH', 'sources/' + encodeURIComponent(s.id), { enabled: !s.enabled }).then(() => T('Done.', 'Fatto.'))],
      [T('Delete', 'Elimina'), () => remove(T('the playlist “', 'la playlist «') + s.name + T('”', '»'), 'sources/' + encodeURIComponent(s.id))],
    ],
  })), T('No playlists: add the first one below.', 'Nessuna playlist: aggiungi la prima qui sotto.'));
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
  dispatchEvent(new Event('palinsestra-loaded'));
  await loadAlerts();
  const ownGuides = guides.filter((g) => !g.fromPlaylist).map((g) => ({ ...g, id: g.name }));
  tickGuides.draw(ownGuides);
  list('guides', guides.map((g) => ({
    tick: g.fromPlaylist ? null : tickGuides.tick({ id: g.name, name: g.name }),
    title: g.fromPlaylist ? T('Declared by a playlist', 'Dichiarata da una playlist') : g.name,
    lines: [[g.location], [T('Imported: ', 'Importata: ') + when(g.importedAt)], ...(g.error ? [[T('Error: ', 'Errore: ') + g.error, true]] : [])],
    actions: g.fromPlaylist ? [] : [[T('Delete', 'Elimina'), () => remove(T('the guide “', 'la guida «') + g.name + T('”', '»'), 'guides/' + encodeURIComponent(g.name))]],
  })), T('No guides.', 'Nessuna guida.'));
  list('backups', backups.map((b) => ({ title: when(b.at), lines: [[b.name + ' · ' + size(b.bytes)]] })), T('No backups yet.', 'Ancora nessun backup.'));
}

async function remove(what, path) {
  if (!confirm(T('Delete ', 'Eliminare ') + what + (what.includes('?') ? '.' : '?'))) return T('Nothing has changed.', 'Non è cambiato nulla.');
  await api('DELETE', path);
  return T('Deleted.', 'Eliminata.');
}

// Lists with checkboxes: see tv/remote/several.js.
const tickGuides = several($('guides-tools'), run, [{
  name: T('Delete', 'Elimina'),
  ask: (all) => T('Delete ', 'Eliminare ') + howMany(all.length, T('guide and its programmes', 'guida con i suoi programmi'), T('guides and their programmes', 'guide con i loro programmi')) + T('? Playlists and matches stay as they are.', '? Playlist e abbinamenti restano come sono.'),
  act: (all) => api('POST', 'guides/remove', { names: all.map((g) => g.name) }).then(() => T('Guides deleted: ', 'Guide eliminate: ') + all.length + '.'),
}]);
const turnSources = (on) => (all) => each(all, (s) => api('PATCH', 'sources/' + encodeURIComponent(s.id), { enabled: on }), (n) => (on ? T('Playlists on: ', 'Playlist accese: ') : T('Playlists off: ', 'Playlist spente: ')) + n + '.');
const tickSources = several($('sources-tools'), run, [
  { name: T('Turn on', 'Accendi'), on: (s) => !s.enabled, act: turnSources(true) },
  { name: T('Turn off', 'Spegni'), on: (s) => s.enabled, act: turnSources(false) },
  {
    name: T('Delete', 'Elimina'),
    ask: (all) => T('Delete ', 'Eliminare ') + howMany(all.length, 'playlist', T('playlists', 'playlist')) + T('? The choices made on groups and channels and the history go with them: they cannot be recovered.', '? Spariscono anche le scelte su gruppi e canali e la cronologia: non si recuperano.') + '\n\n' + all.map((s) => s.name).slice(0, 12).join(', ') + (all.length > 12 ? '…' : ''),
    act: (all) => each(all, (s) => api('DELETE', 'sources/' + encodeURIComponent(s.id)), (n) => T('Playlists deleted: ', 'Playlist eliminate: ') + n + '.'),
  },
]);
const tickRecordings = several($('recordings-tools'), run, recordingActions((method, path) => api(method, path), size));

async function enter() {
  try {
    await load();
    $('login').hidden = true;
    $('panel').hidden = $('logout').hidden = false;
    if (location.hash === '#parentale') openParental();
    dispatchEvent(new Event('palinsestra-loaded'));
    if (!$('aggiornamenti').hidden) loadAddon();
    say('');
    clearInterval(timer);
    timer = setInterval(() => { if (!document.hidden) { api('GET', 'status').then(showStatus).catch(() => {}); loadAlerts().catch(() => {}); api('GET', 'recordings').then(showRecordings).catch(() => {}); api('GET', 'sources').then(showSources).catch(() => {}); loadDevices(); api('GET', 'vpn').then(showVpn).catch(() => {}); } }, 5000);
    loadChannels().catch(() => {});
  } catch (e) { say(e.message, true); }
}

function logout() {
  closeUser();
  keep('');
  clearInterval(timer);
  $('login').hidden = false;
  $('panel').hidden = $('logout').hidden = true;
  parentalKey = null;
}

$('login').onsubmit = (e) => {
  e.preventDefault();
  keep($('token').value.trim(), $('remember').checked);
  $('token').value = '';
  enter();
};
$('logout').onclick = () => { logout(); say(T('Signed out.', 'Accesso chiuso.')); $('token').focus(); };
$('rec-channel').onfocus = () => { if (!channels.length) loadChannels().catch(() => {}); };
$('add-recording').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    const c = findChannel($('rec-channel').value);
    const start = $('rec-start').value ? new Date($('rec-start').value) : new Date();
    const stop = new Date(start.getTime() + $('rec-minutes').value * 60000);
    await api('POST', 'recordings', { channel: c.id, title: $('rec-title').value, start: start.toISOString(), stop: stop.toISOString() });
    e.target.reset();
    return T('Recording scheduled.', 'Registrazione programmata.');
  });
};
$('rule-channel').onfocus = $('rec-channel').onfocus;
$('rule-place-add').onclick = () => { try { addRulePlace(); say(''); } catch (x) { say(x.message, true); } };
$('rule-channel').onkeydown = (e) => { if (e.key === 'Enter') { e.preventDefault(); $('rule-place-add').click(); } };
$('rule-match').onchange = () => { $('rule-regex-help').hidden = $('rule-match').value !== 'regex'; };
$('rule-cancel').onclick = () => { fillRule(null); say(T('Nothing has changed.', 'Non è cambiato nulla.')); };
$('rules-export').onclick = (e) => run(e.target, async () => {
  const data = await api('GET', 'rules/export');
  const a = document.createElement('a');
  a.href = URL.createObjectURL(new Blob([JSON.stringify(data, null, 2)], { type: 'application/json' }));
  a.download = 'palinsestra-rules.json';
  a.click();
  URL.revokeObjectURL(a.href);
  return data.rules.length === 1 ? T('One rule saved in the file.', 'Una regola salvata nel file.') : data.rules.length + T(' rules saved in the file.', ' regole salvate nel file.');
});
$('rules-import').onclick = () => $('rules-file').click();
$('rules-file').onchange = () => run($('rules-import'), async () => {
  const file = $('rules-file').files[0];
  $('rules-file').value = '';
  if (!file) return T('Nothing has changed.', 'Non è cambiato nulla.');
  let data;
  try { data = JSON.parse(await file.text()); } catch (x) { throw new Error(T('This is not a file of Palinsestra rules.', 'Non è un file di regole di Palinsestra.')); }
  const done = await api('POST', 'rules/import', Array.isArray(data) ? { rules: data } : data);
  return done.imported === 1 ? T('One rule imported.', 'Una regola importata.') : done.imported + T(' rules imported.', ' regole importate.');
});
$('rule-preview').onclick = (e) => {
  if (!$('add-rule').reportValidity()) return;
  run(e.target, async () => {
    const all = await api('POST', 'rules/preview', readRule());
    // Le prime bastano per capire se la regola è giusta.
    list('rule-found', [...all.slice(0, 8).map((f) => ({ title: f.title, lines: [[f.channel + ' · ' + when(f.start) + ' – ' + when(f.stop)]] })), ...(all.length > 8 ? [{ title: T('… and more: ', '… e altre ') + (all.length - 8) }] : [])], T('Nothing in the next 7 days.', 'Niente nei prossimi 7 giorni.'));
    $('rule-found').hidden = false;
    if (!all.length && ruleWhere.length) return T('Nothing to record. If the chosen channels are protected (DRM) or on YouTube, they cannot be recorded.', 'Niente da registrare. Se i canali scelti sono protetti (DRM) o su YouTube, non si possono registrare.');
    return all.length === 1 ? T('One programme found.', 'Una trasmissione trovata.') : all.length + T(' programmes found.', ' trasmissioni trovate.');
  });
};
$('add-rule').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    const rule = readRule();
    await (ruleId ? api('PUT', 'rules/' + ruleId, rule) : api('POST', 'rules', rule));
    fillRule(null);
    return T('Rule saved.', 'Regola salvata.');
  });
};
$('pair-tv').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    await api('POST', 'tv', { code: $('tv-code').value, user: $('tv-user').value || null });
    $('tv-code').value = '';
    return T('Linked: in a few seconds it shows the channels.', 'Collegato: tra pochi secondi mostra i canali.');
  });
};
$('device-search').onclick = async () => {
  try {
    let s = showDevices(await api('POST', 'devices/search'));
    while (s && s.searching) {
      await new Promise((done) => setTimeout(done, 1500));
      s = await loadDevices();
    }
    say($('found').hidden ? T('No new devices. Palinsestra must be open there, with the code on the screen: if it is not found, type its address.', 'Nessun dispositivo nuovo. Palinsestra dev\'essere aperta lì, col codice sullo schermo: se non si trova, scrivi il suo indirizzo.') : T('Choose the device.', 'Scegli il dispositivo.'));
  } catch (e) { say(e.message, true); }
};
$('install-kind').onchange = () => { if (installer) showInstaller(installer); };
$('install-address').oninput = installFields;
$('install-file').onchange = async (e) => {
  const file = e.target.files[0];
  if (!file) return;
  e.target.disabled = true;
  say(T('Uploading ', 'Carico ') + file.name + '…');
  try {
    const res = await fetch('v1/installer/files', { method: 'POST', headers: { Authorization: 'Bearer ' + admin }, body: file });
    const data = await res.json().catch(() => ({}));
    if (!res.ok) throw new Error(data.message || T('Error ', 'Errore ') + res.status);
    showInstaller(data);
    say(T('File ready.', 'File pronto.'));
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
    say(found.length ? T('Found.', 'Trovata.') : T('No TV ready: check the steps above, or type its address.', 'Nessuna TV pronta: controlla i passi qui sopra, o scrivi il suo indirizzo.'));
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
      if (!body.code) throw new Error(T('Type the six-digit code you see on the TV.', 'Scrivi il codice di sei cifre che vedi sulla TV.'));
      const port = Number($('install-port').value) || t.pair;
      if (!port) throw new Error(T('Type the port too: on the TV it is the digits after the colon, next to the code.', 'Scrivi anche la porta: sulla TV sono le cifre dopo i due punti, accanto al codice.'));
      await api('POST', 'installer/pair', { ...body, off: undefined, port });
      if ((await installIdle()).stage === 'failed') return;
    }
    await api('POST', 'installer/install', body);
    const s = await installIdle();
    if (s.stage === 'done') $('install-code').value = '';
  } catch (err) { say(err.message, true); }
  finally { if (installer) $('install-go').disabled = installer.busy; }
};
$('device-sync').onclick = (e) => run(e.target, () => api('POST', 'devices/sync').then(() => T('Comparison started.', 'Confronto avviato.')));
$('device-keep').onchange = (e) => { $('device-own').disabled = !e.target.checked; };
$('add-device').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    const keep = $('device-keep').checked;
    await api('POST', 'devices', { address: $('device-address').value, code: $('device-code').value, sync: keep, listsOnly: keep && $('device-own').checked });
    e.target.reset();
    return keep ? T('Device linked: now joining the playlists.', 'Dispositivo associato: ora unisco le playlist.') : T('Device linked.', 'Dispositivo associato.');
  });
};
async function openLists(where) {
  // The page has its own permission: the administration token stays here.
  localStorage.setItem('palinsestra-remote', (await api('POST', 'lists')).token);
  location.href = 'lists/' + where;
  return T('Opening…', 'Apro…');
}
$('open-lists').onclick = (e) => run(e.target, () => openLists(''));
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
    return T('Preferences saved. The players see them at the next update of the playlist.', 'Preferenze salvate. I player le vedono al prossimo aggiornamento della playlist.');
  });
};
$('user-token').onclick = (e) => run(e.target, async () => {
  if (!confirm(T('Change the addresses? The current ones will stop working.', 'Cambiare gli indirizzi? Quelli di adesso smetteranno di funzionare.'))) return T('Nothing has changed.', 'Non è cambiato nulla.');
  showUserLinks((await api('POST', 'users/' + editing + '/token')).find((u) => u.id === editing));
  return T('Addresses changed: give the new ones to those who use them.', 'Indirizzi cambiati: dai i nuovi a chi li usa.');
});
$('user-close').onclick = () => { closeUser(); scrollTo(0, 0); };
$('settings').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    const body = {};
    for (const k of settingKeys) {
      const v = $('set-' + k).value.trim();
      body[k] = v === '' ? null : k === 'recordingsDir' ? v : Number(v);
    }
    showSettings(await api('PATCH', 'settings', body));
    return T('Settings saved.', 'Impostazioni salvate.');
  });
};
$('vpn-find').oninput = showVpnPicks;
for (const [id, key] of [['vpn-enabled', 'enabled'], ['vpn-auto', 'auto']]) $(id).onchange = (e) => run(e.target, () => api('PATCH', 'vpn', { [key]: e.target.checked }).then(() => T('Done.', 'Fatto.')));
$('vpn-everything').onchange = (e) => {
  const { value, selectedOptions: [chosen] } = e.target;
  e.target.blur();
  run(e.target, async () => {
    if (value && !confirm(T('All channels will go through ', 'Tutti i canali passeranno da ') + chosen.text + T(', also those that do not need it. Go on?', ', anche quelli che non ne hanno bisogno. Vado avanti?'))) return T('Nothing has changed.', 'Non è cambiato nulla.');
    await api('PATCH', 'vpn', { everything: value || null });
  });
};
$('vpn-all').lastElementChild.onclick = (e) => run(e.target, () => api('PATCH', 'vpn', { everything: null }).then(() => T('Done: only what is in the list goes through a VPN, the rest uses the normal network.', 'Fatto: passa da una VPN solo ciò che è nell\'elenco, il resto usa la rete normale.')));
$('add-vpn-rule').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    if (!vpnPicked.size) throw new Error(T('Tick at least one channel, group or playlist.', 'Spunta almeno un canale, un gruppo o una playlist.'));
    await api('PUT', 'vpn/rules', { items: [...vpnPicked.values()].map((t) => t.body), vpn: $('vpn-via').value || null });
    vpnPicked.clear();
    $('vpn-find').value = '';
    showVpnPicks();
    return T('Choice saved: it applies right away; if one of these channels is already open, open it again.', 'Scelta salvata: vale da subito; se uno di questi canali è già aperto, riaprilo.');
  });
};
$('add-vpn').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    const file = $('vpn-file').files[0];
    if (file.size > 256 * 1024) throw new Error(T('This is not a VPN configuration file.', 'Non è un file di configurazione VPN.'));
    await api('POST', 'vpn', { name: $('vpn-name').value || file.name.replace(/\.(conf|ovpn)$/i, ''), config: await file.text(), username: $('vpn-user').value, password: $('vpn-password').value });
    e.target.reset();
    return T('VPN added: choose what goes through it.', 'VPN aggiunta: scegli che cosa ci passa.');
  });
};
$('refresh').onclick = (e) => run(e.target, () => api('POST', 'refresh').then(() => T('Playlists updated.', 'Playlist aggiornate.')));
$('backup').onclick = (e) => run(e.target, () => api('POST', 'backups').then(() => T('Backup done.', 'Backup fatto.')));
$('add-guide').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    const r = await api('POST', 'guides', { name: $('guide-name').value, location: $('guide-location').value });
    e.target.reset();
    return r.error ? T('Added, but it does not load: ', 'Aggiunta, ma non si carica: ') + r.error : T('Guide added: it downloads in the background.', 'Guida aggiunta: si scarica in sottofondo.');
  });
};
// Adding a playlist: first the type, then its fields, as in the app.
function sourceFields() {
  const type = $('source-type').value, [label, example] = {
    link: [T('Playlist link', 'Link della playlist'), 'https://…'],
    xtream: [T('Server address', 'Indirizzo del server'), T('http://tv.example.com:8080', 'http://tv.esempio.it:8080')],
    network: [T('Address of the file', 'Indirizzo del file'), T('ftp://nas/list.m3u or webdavs://nas/list.m3u', 'ftp://nas/lista.m3u o webdavs://nas/lista.m3u')],
    youtube: [T('Link of the channel', 'Link del canale'), 'https://www.youtube.com/channel/UC…'],
    file: [T('Name of the file', 'Nome del file'), T('list.m3u', 'lista.m3u')],
  }[type];
  $('source-location-label').textContent = label;
  $('source-location').placeholder = example;
  $('source-login').hidden = type !== 'xtream' && type !== 'network';
  $('source-username').required = $('source-password').required = type === 'xtream';
}
$('source-type').onchange = sourceFields;
sourceFields();
/** A `get.php` link is an Xtream Codes: this way guide, films and series come along. */
$('source-location').oninput = () => {
  let link;
  try { link = new URL($('source-location').value.trim()); } catch { return; }
  const user = link.searchParams.get('username'), pass = link.searchParams.get('password');
  if (!/\/(get|player_api)\.php$/.test(link.pathname) || !user || !pass) return;
  $('source-type').value = 'xtream';
  $('source-location').value = link.origin;
  $('source-username').value = user;
  $('source-password').value = pass;
  sourceFields();
  say(T('It is an Xtream Codes link: the fields have been filled in for you.', 'È un link Xtream Codes: ho riempito io i campi.'));
};
$('add-source').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    const type = $('source-type').value, user = $('source-username').value.trim(), password = $('source-password').value;
    let location = $('source-location').value.trim();
    if (type === 'network') {
      const parts = /^((?:ftps?|webdavs?|https?):\/\/)(?:[^/@]*@)?(.+)$/i.exec(location);
      if (!parts) throw new Error(T('The address must start with ftp://, ftps://, webdav:// or webdavs://', 'L\'indirizzo deve iniziare con ftp://, ftps://, webdav:// o webdavs://'));
      if (user) location = parts[1] + encodeURIComponent(user) + ':' + encodeURIComponent(password) + '@' + parts[2];
    } else if ((type === 'link' || type === 'youtube') && !/^[a-z]+:\/\//i.test(location)) throw new Error(T('The link must start with http:// or https://', 'Il link deve iniziare con http:// o https://'));
    const choose = $('source-choose').checked;
    const r = await api('POST', 'sources', { name: $('source-name').value, choose, ...(type === 'xtream' ? { server: location, username: user, password } : { location }) });
    e.target.reset();
    sourceFields();
    if (r.error) return T('Added, but it does not load: ', 'Aggiunta, ma non si carica: ') + r.error;
    return choose ? openLists('#import=' + encodeURIComponent(r.id) + '&back') : T('Playlist added.', 'Playlist aggiunta.');
  });
};
// Guides by country: the server reads the lists, here you only tick.
let guideCountries = [], guideStates = {}, guidePicks = new Set();
$('gs-open').onclick = async (e) => {
  e.target.disabled = true;
  say(T('Reading the lists of guides…', 'Leggo gli elenchi delle guide…'));
  try {
    guideCountries = (await api('GET', 'guides/sources')).countries;
    guideStates = {};
    guidePicks = new Set();
    $('gs-country').replaceChildren(new Option(T('Choose…', 'Scegli…'), '-'), ...guideCountries.map((c) => new Option(c.name + ' (' + c.choices.length + ')', c.code)));
    $('gs-form').hidden = false;
    drawGuides();
    say(T('Choose the country, then tick the guides.', 'Scegli il Paese, poi spunta le guide.'));
  } catch (err) { say(err.message, true); }
  finally { e.target.disabled = false; }
};
function drawGuides() {
  const country = guideCountries.find((c) => c.code === $('gs-country').value);
  $('gs-list').replaceChildren(...(country ? country.choices : []).map((g) => {
    const row = document.createElement('p'), label = document.createElement('label'), about = document.createElement('small'), now = guideStates[g.id];
    const box = Object.assign(document.createElement('input'), { type: 'checkbox', checked: g.added || guidePicks.has(g.id), disabled: g.added || !now || !now.ok });
    box.onchange = () => { if (box.checked) guidePicks.add(g.id); else guidePicks.delete(g.id); };
    label.append(box, ' ' + g.name);
    about.textContent = g.added ? T('Already added', 'Già aggiunta') : !now ? T('Checking whether it answers…', 'Controllo se risponde…') : now.ok ? now.host + (now.bytes ? ' · ' + size(now.bytes) : '') : T('Not usable now: ', 'Ora non si può usare: ') + now.why;
    row.append(label, about);
    return row;
  }));
  return country;
}
$('gs-country').onchange = async () => {
  const country = drawGuides(), ids = country ? country.choices.map((g) => g.id).filter((x) => !(guideStates[x] || {}).ok) : [];
  if (!ids.length) return;
  try { Object.assign(guideStates, (await api('POST', 'guides/check', { ids })).states); } catch (err) { say(err.message, true); }
  drawGuides();
};
$('gs-form').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    if (!guidePicks.size) throw new Error(T('Tick at least one guide.', 'Spunta almeno una guida.'));
    await api('POST', 'guides', { pick: [...guidePicks] });
    $('gs-form').hidden = true;
    return T('Guides added: they download in the background.', 'Guide aggiunte: si scaricano in sottofondo.');
  });
};
// WorldLiveTV: its component gives the list and the address, here you only tick.
$('wl-open').onclick = async (e) => {
  e.target.disabled = true;
  say(T('Asking WorldLiveTV for the list…', 'Chiedo l\'elenco a WorldLiveTV…'));
  try {
    const { lists, chosen } = await api('GET', 'worldlive');
    // A WorldLiveTV playlist is already there: its choices are reopened and saved on it.
    const [editing, had] = Object.entries(chosen)[0] || [null, {}];
    $('wl-form').dataset.id = editing || '';
    $('wl-form').querySelector('button').textContent = editing ? T('Save the choices', 'Salva le scelte') : T('Add the chosen lists', 'Aggiungi le liste scelte');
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
    say(lists.length ? T('Tick the lists; without ticked groups the whole list applies.', 'Spunta le liste; senza gruppi spuntati vale tutta la lista.') : T('WorldLiveTV offers no lists right now.', 'WorldLiveTV non offre liste in questo momento.'));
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
    if (!Object.keys(picks).length) throw new Error(T('Tick at least one list.', 'Spunta almeno una lista.'));
    const id = $('wl-form').dataset.id;
    const r = await api('POST', 'worldlive', id ? { picks, id } : { picks });
    $('wl-form').hidden = true;
    return r.error ? T('Saved, but it does not load: ', 'Salvata, ma non si carica: ') + r.error : id ? T('WorldLiveTV choices saved.', 'Scelte di WorldLiveTV salvate.') : T('WorldLiveTV lists added.', 'Liste di WorldLiveTV aggiunte.');
  });
};
for (const b of document.querySelectorAll('[data-copy]')) b.onclick = async () => {
  const field = $(b.dataset.copy);
  field.select();
  try { await navigator.clipboard.writeText(field.value); say(T('Copied.', 'Copiato.')); }
  catch { say(document.execCommand('copy') ? T('Copied.', 'Copiato.') : T('Press Ctrl+C to copy.', 'Premi Ctrl+C per copiare.')); }
};

// ----------------------------------------------------------------- sections

// One section at a time, chosen from the menu; the name is in the address, so "back" and bookmarks
// work.
const pages = [...document.querySelectorAll('#sections > section')];
const titleOf = (s) => s.querySelector('h2').textContent;
function showSection() {
  const now = pages.find((s) => '#' + s.id === location.hash) || pages[0];
  for (const s of pages) s.hidden = s !== now;
  for (const a of $('menu').querySelectorAll('a')) if (a.hash === '#' + now.id) a.setAttribute('aria-current', 'page'); else a.removeAttribute('aria-current');
  if (now.id === 'parentale' && !$('panel').hidden) openParental();
  if (now.id === 'vpn' && !$('panel').hidden) loadVpnTargets().catch(() => {});
  if (now.id === 'aggiornamenti' && !$('panel').hidden) loadAddon();
  scrollTo(0, 0);
}
$('menu').replaceChildren(...pages.flatMap((s) => {
  const a = document.createElement('a');
  a.href = '#' + s.id;
  a.textContent = titleOf(s);
  a.onclick = () => say('');
  if (!s.dataset.group) return [a];
  const g = document.createElement('h3');
  g.textContent = s.dataset.group;
  return [g, a];
}));
addEventListener('hashchange', showSection);
showSection();

// The search looks at titles, fields and buttons of all the sections.
const flat = (t) => t.toLowerCase().normalize('NFD').replace(/\p{M}/gu, '');
const entries = pages.flatMap((s) => [...s.querySelectorAll('h2, h3, label, summary, legend, button[id], form > button, p')].map((e) => ({ s, e, text: e.textContent.trim() }))).filter((x) => x.text);
$('find').oninput = () => {
  const words = flat($('find').value).split(/\s+/).filter(Boolean), used = new Set();
  const found = !words.length ? [] : entries.filter((x) => words.every((w) => flat(titleOf(x.s) + ' ' + x.text).includes(w)))
    .sort((a, b) => (a.e.tagName === 'P') - (b.e.tagName === 'P')).filter((x) => (x.e.tagName !== 'P' || !used.has(x.s)) && used.add(x.s)).slice(0, 12);
  $('menu').hidden = !!words.length;
  $('matches').hidden = !words.length;
  $('matches').replaceChildren(...(found.length ? found : [null]).map((x) => {
    const li = document.createElement('li');
    if (!x) { li.textContent = T('Nothing with these words.', 'Niente con queste parole.'); return li; }
    const b = document.createElement('button'), small = document.createElement('small');
    b.type = 'button';
    b.textContent = x.e.tagName === 'H2' || x.e.tagName === 'P' ? titleOf(x.s) : x.text;
    small.textContent = x.e.tagName === 'P' ? x.text.slice(0, 90) + '…' : x.e.tagName === 'H2' ? '' : titleOf(x.s);
    b.append(small);
    b.onclick = () => {
      $('find').value = '';
      $('find').oninput();
      location.hash = x.s.id;
      showSection();
      for (let up = x.e.parentElement; up && up !== x.s; up = up.parentElement) if (up.tagName === 'DETAILS') up.open = true;
      x.e.scrollIntoView({ block: 'center' });
      const field = x.e.control || (x.e.tagName === 'BUTTON' || x.e.tagName === 'SUMMARY' ? x.e : null);
      if (field) field.focus();
    };
    li.append(b);
    return li;
  }));
};

if (admin) enter();
