<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 📖 Le parole, spiegate

[← Tutte le guide](README.it.md) · [🇬🇧 English](en/words.md)

Le guide usano alcune parole che non tutti conoscono. Qui sono spiegate una volta per tutte, senza dare niente per
scontato. Sotto trovi anche [come si fanno](#-come-si-fa) le cose che le guide chiedono più spesso.

## 📺 Canali e liste

| Parola | Che cos'è |
|---|---|
| **Playlist**, o **lista** | L'elenco dei canali. Palinsestra non ne contiene: te la dà chi ti fornisce i canali, per esempio con un abbonamento. Arriva in una di queste tre forme |
| **Link** della playlist | Un indirizzo web che comincia con `http://` o `https://`. Si copia e si incolla così com'è, senza aprirlo |
| **File M3U** | La stessa lista salvata in un file che finisce con `.m3u` o `.m3u8` |
| **Xtream Codes** | Un altro modo di ricevere la lista: al posto di un link hai tre dati, cioè l'indirizzo di un sito, un nome utente e una password |
| **Guida TV**, **EPG** | Il palinsesto: che cosa c'è in onda adesso e dopo. Spesso arriva insieme alla playlist; altrimenti è un secondo link |
| **XMLTV** | Il formato in cui è scritta la guida TV. Ti basta sapere che «link XMLTV» vuol dire «link della guida» |
| **Gruppo** | Una cartella di canali dentro la lista, per esempio «Notizie» o «Sport» |
| **Kodi**, **VLC** | Altri programmi che riproducono video. Possono leggere i canali dal server Palinsestra |
| **Flusso**, o **stream** | Il video di un canale mentre viaggia da chi lo trasmette fino a te |
| **DRM** | Il lucchetto che alcune emittenti mettono ai loro canali. Si apre solo con una licenza ufficiale; un canale con DRM si può guardare, mai registrare |
| **Replay** | Rivedere un programma già andato in onda, quando chi fornisce i canali ne tiene una copia |

## 🏠 Rete di casa

| Parola | Che cos'è |
|---|---|
| **Router**, o **modem** | La scatola con le lucine che porta Internet in casa. Tutti i tuoi dispositivi parlano tra loro passando da lì |
| **Rete di casa** | L'insieme dei dispositivi collegati al tuo router, col cavo o col Wi-Fi. Palinsestra fa parlare tra loro **solo** dispositivi della stessa rete |
| **Rete ospiti** | Un secondo Wi-Fi che molti router offrono per gli amici. Chi è lì **non vede** gli altri dispositivi di casa: per Palinsestra non va bene |
| **Indirizzo IP** | Il «numero civico» di un dispositivo nella rete di casa: quattro numeri separati da punti, per esempio `192.168.1.50`. Ogni dispositivo ha il suo. [Come trovarlo](#trovare-lindirizzo-ip-di-un-dispositivo) |
| **Porta** | Il numero dopo i due punti in un indirizzo, per esempio `8750` in `192.168.1.10:8750`. Se l'indirizzo IP è il numero civico, la porta è l'interno: dice a quale programma di quel dispositivo stai bussando |
| **Browser** | Il programma con cui navighi: Chrome, Safari, Firefox, Edge. «Apri l'indirizzo nel browser» vuol dire scriverlo nella barra in alto, dove di solito scrivi il nome di un sito |
| **Codice QR** | Il quadrato a puntini bianchi e neri. Si inquadra con la fotocamera del telefono e apre un indirizzo senza doverlo scrivere |
| **VPN** | Un collegamento protetto verso un altro luogo: i canali che ci passano «escono» da lì. Serve un servizio VPN tuo; Palinsestra non ne fornisce |
| **Aprire una porta sul router** | Rendere un dispositivo di casa raggiungibile da tutta Internet. Con Palinsestra **non va mai fatto** |

## 🧩 I pezzi di Palinsestra

| Parola | Che cos'è |
|---|---|
| **App** | Il programma con cui guardi: sul computer, sulla TV o sul telefono |
| **Server** | Un programma che resta **sempre acceso** su un computer di casa e distribuisce i canali a tutti gli altri. È facoltativo. Non ha uno schermo suo: lo comandi da una pagina che apri nel browser |
| **Pagina del server** | Quella che si apre scrivendo nel browser `http://` + indirizzo IP del server + `:8750`, per esempio `http://192.168.1.10:8750` |
| **Token** | La password del server: una riga lunga di lettere e numeri, scritta dal server alla fine dell'installazione. Chi ce l'ha comanda il server: non darla in giro |
| **Codice di sei cifre** | Un numero che un dispositivo mostra sullo schermo e che tu scrivi su un altro, per dire «sono io, mettili in contatto». Vale pochi minuti. [Quale codice è quale](collegare-tutto.md#-quale-codice-è-quale) |
| **Aiutante** | Nelle guide per le TV: un computer, un telefono Android o il server, che fa il lavoro al posto della TV |
| **NAS** | Un piccolo computer senza schermo che tiene i file di casa (Synology, QNAP e simili). È sempre acceso, quindi è adatto a ospitare il server |

## 📦 Installare

| Parola | Che cos'è |
|---|---|
| **Installare** | Mettere un programma su un dispositivo in modo che resti lì e si possa aprire quando vuoi |
| **APK** | Il file che contiene un'app per Android. Finisce con `.apk`. Installarlo da fuori dal negozio è permesso, ma Android chiede prima un consenso |
| **IPK** | La stessa cosa per le TV LG. Finisce con `.ipk` |
| **Negozio** delle app | Play Store su Android, Appstore su Fire TV, «Apps» sulle TV LG. Palinsestra oggi non è in nessuno dei tre |
| **Release** | Una versione di Palinsestra pronta da scaricare, pubblicata sulla sua pagina GitHub |
| **Terminale** | Una finestra in cui si scrivono comandi invece di fare clic. Su Windows si chiama **PowerShell** o **Prompt dei comandi**, su Mac e Linux **Terminale**. [Come aprirlo](#aprire-il-terminale) |
| **Comando** | Una riga di testo da dare al terminale. Nelle guide non devi capirla né riscriverla: la **copi e la incolli** intera, poi premi **Invio** |
| **Script** | Un file con tanti comandi in fila, che fa da solo un lavoro lungo. Quelli di Palinsestra dicono prima che cosa faranno |
| **Compilare** | Trasformare il codice scritto dai programmatori nel programma che si apre. Serve solo se non usi i pacchetti pronti. Lo fa lo script: tu aspetti. La prima volta ci vuole parecchio |
| **Git**, **GitHub** | Git è il programma che scarica Palinsestra e la tiene aggiornata; GitHub è il sito dove sta. Non serve un account |
| **Amministratore**, **`sudo`** | Il permesso di cambiare il sistema. Quando un comando lo chiede, compare la richiesta della password del computer: mentre la scrivi è normale non vedere nulla |
| **Proxmox** | Un sistema che trasforma un computer in tanti computer separati, comandati da una pagina web. Se non sai se ce l'hai, non ce l'hai |
| **Container**, **LXC**, **CT** | Un piccolo sistema Linux separato dagli altri, dentro un computer più grande. Leggero: si accende in pochi secondi |
| **Macchina virtuale**, **VM** | Un computer finto completo dentro un computer vero, col suo sistema operativo. Più pesante di un container, più isolato |
| **Docker** | Un programma che fa girare altri programmi in scatole separate, già pronte. Molti NAS lo offrono |
| **Mount point** | Una cartella che, aperta, porta da un'altra parte: un secondo disco, un NAS. [Come si fa](mount-point.md) |
| **NFS**, **SMB** | Due modi con cui un NAS presta le sue cartelle agli altri computer. SMB è quello di Windows |
| **SSH** | Usare dal proprio computer il terminale di un altro. [Come si fa](server-da-zero.md#comandi-comodi-ssh) |
| **Backup** | Una copia, su un altro disco, da cui ripartire se qualcosa si rompe. [Come si fa](backup.md) |
| **Opzioni sviluppatore**, **debug** | Un menù nascosto di TV e telefoni che permette, tra l'altro, di installare app dalla rete di casa. Si accende per installare e si rispegne subito dopo |
| **Modalità sviluppatore** (LG) | L'equivalente sulle TV LG: si attiva con un'app gratuita di LG e un account, e va rinnovata ogni mese |

## 🎮 Il telecomando

| Parola | Che cos'è |
|---|---|
| **Frecce** | L'anello, o i quattro tasti, con cui ti sposti: **↑ ↓ ← →** |
| **OK** | Il tasto al centro delle frecce. Su alcuni telecomandi non c'è scritto niente: è il tondo in mezzo |
| **Indietro** | Il tasto con la freccia curva ↩. Torna alla schermata di prima |
| **Home** | Il tasto con la casetta ⌂. Torna alla schermata iniziale della TV |
| **Ingranaggio** ⚙ | Il simbolo delle impostazioni: è sullo schermo, e su alcuni telecomandi è anche un tasto |
| **Tenere premuto** | Premere un tasto e lasciarlo dopo circa un secondo |

## 🔧 Come si fa

### Aprire il terminale

| Sistema | Come |
|---|---|
| **Windows** | Premi il tasto **Windows** (quello col logo, in basso a sinistra sulla tastiera), scrivi `powershell` e premi **Invio**. Si apre una finestra blu o nera con del testo |
| **macOS** | Premi **⌘ + barra spaziatrice**, scrivi `terminale` e premi **Invio** |
| **Linux** | Premi **Ctrl + Alt + T**, oppure cerca «Terminale» tra le applicazioni |
| **Server, NAS** | Ci si collega da un altro computer: in Proxmox con [Shell](proxmox.md#1-lancia-il-comando), altrimenti con [SSH](server-da-zero.md#comandi-comodi-ssh) |

### Copiare e incollare un comando

1. Nella guida, porta il mouse sul riquadro grigio del comando: in alto a destra compare un'icona con **due quadratini**.
   Premila: il comando è copiato, tutto intero.
2. Fai clic dentro la finestra del terminale.
3. Incolla: **Ctrl + V** su Windows (oppure un clic col tasto destro), **⌘ + V** su Mac, **Ctrl + Maiusc + V** su Linux.
4. Premi **Invio**.

Mentre il comando lavora scorre del testo: è normale, e può durare a lungo. Ha finito quando ricompare la riga vuota in
cui si può scrivere. Gli script di Palinsestra chiudono con una riga che comincia con **✓**; se qualcosa è andato storto
comincia con **✗** e dice che cosa.

### Trovare l'indirizzo IP di un dispositivo

| Dispositivo | Dove guardare |
|---|---|
| **Server Palinsestra** | lo scrive lo script alla fine dell'installazione, insieme al token |
| **Computer Windows** | nel terminale scrivi `ipconfig` e premi Invio: è la riga **Indirizzo IPv4** |
| **Mac** | **Impostazioni di Sistema › Rete**, scegli il Wi-Fi o il cavo, poi **Dettagli** |
| **Linux** | nel terminale scrivi `hostname -I` e premi Invio: è il primo numero |
| **TV LG** | **Impostazioni › Generale › Rete**, scegli il collegamento in uso. Lo mostra anche l'app Developer Mode |
| **Android TV, Google TV** | **Impostazioni › Rete e Internet**, scegli la rete collegata |
| **Fire TV** | **Impostazioni › La mia Fire TV › Informazioni › Rete** |
| **Telefono Android** | **Impostazioni › Wi-Fi**, tocca la rete collegata |
| **Tutti insieme** | la pagina del tuo router elenca i dispositivi collegati, ognuno col suo indirizzo |

I nomi dei menù cambiano un po' da un modello all'altro. Quando Palinsestra ha bisogno che tu apra un indirizzo, di solito
**te lo mostra lei** sullo schermo: copialo da lì.

### Capire se due dispositivi sono nella stessa rete

Guarda i loro indirizzi IP. Nelle case di solito i **primi tre numeri sono uguali**: `192.168.1.50` e `192.168.1.23` sono
nella stessa rete, `192.168.1.50` e `192.168.5.23` quasi certamente no. Se sono diversi, uno dei due è probabilmente sul
Wi-Fi degli ospiti, oppure è un telefono che sta usando i dati della SIM invece del Wi-Fi.

### Dare a un dispositivo un indirizzo che non cambia

Di suo il router può dare a un dispositivo un indirizzo diverso ogni tanto, e i collegamenti salvati smettono di
funzionare. Per evitarlo si entra nella pagina del router e si «prenota» l'indirizzo per quel dispositivo: la voce si
chiama di solito **Prenotazione DHCP**, **Indirizzo riservato** o **IP statico**. Ogni router ha la sua pagina: cerca il
modello, scritto sull'etichetta sotto la scatola, insieme a «prenotazione DHCP». Conviene farlo per il server e per le TV.

### Aprire un indirizzo dal telefono

1. Controlla che il telefono sia collegato al **Wi-Fi di casa**, non alla rete del gestore telefonico.
2. Apri il browser (Chrome, Safari…).
3. Tocca la barra in alto e scrivi l'indirizzo **completo, numeri e punti compresi**, per esempio `192.168.1.50:8755`.
   Attenzione: i due punti stanno prima dell'ultimo numero.
4. Premi **Vai**. Se parte una ricerca su Internet invece della pagina, scrivi anche `http://` davanti.
