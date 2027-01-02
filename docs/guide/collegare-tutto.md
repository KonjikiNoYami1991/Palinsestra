<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 🧩 Legare tutto insieme

[← Tutte le guide](README.it.md) · [🇬🇧 English](en/connect-everything.md) · [Il percorso completo](percorso.md)

Parole nuove? [Indirizzo IP, porta, token, rete di casa](parole.md) sono spiegati a parte, insieme a
[come trovare l'indirizzo di un dispositivo](parole.md#trovare-lindirizzo-ip-di-un-dispositivo).

Hai più pezzi di Palinsestra, o stai per averli: un computer, una o più TV, qualche telefono, magari il server. Qui c'è
**come farli lavorare insieme** scrivendo il meno possibile sulle TV, e a che cosa serve ognuno dei codici che incontri.

## 🏠 Il disegno

```mermaid
flowchart LR
    P["📄 Le tue playlist<br>e guide TV"]
    subgraph casa["🏠 La rete di casa"]
        S["🗄️ Server<br>sempre acceso"]
        C["🖥️ Computer"]
        L["📺 TV LG"]
        A["🤖 Android TV, Fire TV"]
        T["📱 Telefoni"]
        K["🎞️ Kodi, VLC"]
    end
    P --> S
    S --> C
    S --> L
    S --> A
    S --> T
    S --> K
```

Con il server, le liste entrano in casa **da un punto solo**. Senza server ogni dispositivo ha le sue, e tra loro si
possono comunque [tenere uguali](#-senza-server-tenere-uguali-due-dispositivi).

## 🔀 Due modi di avere i canali

Ogni dispositivo può prendere i canali in due modi. **Scegline uno per dispositivo:** con tutti e due vedresti ogni canale
due volte.

| | 🅰️ Guarda dal server | 🅱️ Ha le sue liste, tenute uguali |
|---|---|---|
| Chi si collega a chi vende i canali | solo il server, una volta per canale anche con tre schermi accesi | ogni dispositivo per conto suo |
| Se il server è spento | non si vede niente | si vede tutto lo stesso |
| Preferiti e promemoria in comune | ✅ | ❌ |
| Registrare e rivedere le registrazioni | ✅ dal server, anche a tutto spento | solo dove l'app lo sa fare da sé |
| Cercare in tutta la guida, per giorni indietro e avanti | ✅ | fin dove arriva la guida del dispositivo |
| VPN | quella del server, scelta una volta per tutti | ognuno la sua |
| Utenti che vedono solo alcuni gruppi | ✅ | ❌: al dispositivo arriva tutto |
| Chi decide gruppi e ordine | il server | ogni dispositivo, oppure il server |

**Il consiglio:** se hai un server, usa 🅰️ dappertutto. Tieni 🅱️ per il dispositivo che deve funzionare anche quando il
server è spento, per esempio una TV nella casa al mare.

## 🔌 Collegare ogni dispositivo

Per tutti vale la stessa preparazione: nella pagina del server le playlist ci sono già, come spiega
[Usare il server](usare-server.md#-playlist-e-guide).

**«Indirizzo del server»** vuol dire i quattro numeri che il server ha scritto alla fine dell'installazione, per esempio
`192.168.1.10`. La sua pagina si apre scrivendo nel browser `http://192.168.1.10:8750`, con i tuoi numeri al posto di questi.
Li hai persi? [Come ritrovarli](parole.md#trovare-lindirizzo-ip-di-un-dispositivo).

### 🖥️ Computer

**Aggiungi playlist › Server Palinsestra**, poi l'indirizzo e il token, oppure l'indirizzo e **Collega con un codice**:
[i passi](usare-server.md#️-collegare-lapp).

### 📺 TV LG

Non si scrive nessun token: la TV mostra un codice e lo scrivi tu sulla pagina del server.

1. Sulla TV apri Palinsestra e scegli **Da un server Palinsestra**. Se usa già le sue liste: **Gestisci** → **Usa un
   server Palinsestra**.
2. Scrivi l'indirizzo del server: bastano i numeri, per esempio `192.168.1.10`.
3. La TV mostra un **codice di sei cifre**.
4. Dal computer o dal telefono apri la pagina del server, vai in **Amministrazione › Collega una TV**, scrivi il codice e, se vuoi, scegli
   per quale utente.

✅ **Ha funzionato se** sulla TV il codice sparisce e compaiono i gruppi e i canali.

Dettagli e differenze: [TV LG](tv-lg.md#3-oppure-usa-il-server).

### 🤖 Android TV, Google TV e Fire TV

Come sulla TV LG, con un codice al posto del token:

1. Sulla TV: **Aggiungi playlist › Server Palinsestra**.
2. Scrivi l'indirizzo del server (bastano i numeri) e scegli **Collega con un codice**.
3. Scrivi il codice di sei cifre nella pagina del server, in **Amministrazione › Collega una TV**.

✅ **Ha funzionato se** sulla TV la finestra col codice si chiude da sola e arrivano i canali.

I passi tasto per tasto: [Android TV](android-tv.md#️-se-hai-il-server-palinsestra) · [Fire TV](fire-tv.md#️-se-hai-il-server-palinsestra).

**Senza server** una TV o un telefono Android può comunque avere i canali di [WorldLiveTV](worldlivetv.md): **Aggiungi
playlist › WorldLiveTV**, direttamente dal dispositivo.

### 📱 Telefoni e tablet Android

Come sulle TV: **Aggiungi playlist › Server Palinsestra**, l'indirizzo e poi **Collega con un codice**. Niente token da
mandarsi in giro.

### 🎞️ Kodi, VLC e altri lettori

Non serve Palinsestra: gli dai i due link di **Altri lettori: Kodi, VLC…**. [I passi per Kodi e VLC](usare-server.md#-kodi).

### 🌐 Una TV su cui non si installa niente

Se ha un browser, apri `http://indirizzo-del-server:8750/tv`: è la stessa interfaccia della TV LG, e si collega con lo
stesso codice di sei cifre. È l'unica strada per le Fire TV con Vega OS. Provata nei browser dei computer, mai su quelli
delle TV.

### 🔁 La strada 🅱️: tenere uguali le liste

Sul dispositivo fatti mostrare il codice (**Gestisci dal telefono o dal computer** sulla TV LG; altrove **Impostazioni ›
Altri dispositivi › Collega un dispositivo**). Sulla pagina del server: **Dispositivi associati** → **Cerca
in rete** → **Scegli** → codice → **Associa**. [Che cosa succede dopo](usare-server.md#-tenere-uguali-le-tv-e-gli-altri-dispositivi).

## 🔑 Quale codice è quale

Sono tanti, e si confondono. Nessuno è il PIN della TV o la password del Wi-Fi.

| Lo vedi… | Com'è fatto | Lo scrivi… | A che serve | Quanto dura |
|---|---|---|---|---|
| alla fine dell'installazione del server | lungo, lettere e numeri: il **token** | nella pagina del server; nelle app solo se vuoi | comandare il server | finché non lo cambi: custodiscilo |
| sulla TV LG scegliendo **Da un server**, nelle app con **Collega con un codice** | sei cifre | nella pagina del server, **Amministrazione › Collega una TV** | far guardare quel dispositivo dal server | dieci minuti, e si usa una volta |
| su TV e app, in **Gestisci dal telefono…** o **Collega un dispositivo** | sei cifre | nel browser del telefono, o nell'app o nel server che gestiscono quel dispositivo | gestirne le liste da fuori | una volta per dispositivo |
| su Android TV, in **Debug wireless** | sei cifre, con una **porta** accanto | nell'aiutante, in **Installa su una TV** | installare Palinsestra | cambia a ogni apertura del riquadro |
| sulla TV LG, nell'app **Developer Mode** | sei caratteri: la **Passphrase** | nell'aiutante, in **Installa su una TV** | installare Palinsestra | finché **Key Server** è acceso |
| lo scegli tu, in **Controllo parentale** | un **PIN** di cifre | dove c'è qualcosa di bloccato | aprire ciò che hai bloccato | finché non lo cambi |

E le porte, cioè il numero dopo i due punti negli indirizzi:

| Porta | Chi risponde | Quando |
|---|---|---|
| `8750` | il server: pagina, link per i lettori, `/tv`, `/installa` | sempre |
| `8755` | una TV o un'app: la pagina per gestirne le liste | mentre Palinsestra è aperta lì |
| `8756` | l'app che sta distribuendo i file d'installazione | mentre tieni aperta quella pagina |

## ⌨️ Scrivere il meno possibile sulla TV

In ordine, dal più comodo:

1. **Non scrivere sulla TV.** Metti le liste nel server, oppure apri dal telefono la pagina `:8755` che la TV ti mostra.
   Sulla TV restano da battere, al massimo, sei cifre o un indirizzo fatto di numeri.
2. **Usa il telefono come tastiera.** Le app ufficiali fanno da telecomando: **Fire TV** di Amazon
   ([ha la tastiera](https://digprjsurvey.amazon.co.uk/csad/help/node/GGKS6F6YNYGHK6YG)), **Google TV** per
   [Android TV e Google TV](https://support.google.com/androidtv/answer/6122465), **LG ThinQ** per le TV LG. Per le ultime
   due non abbiamo verificato che la tastiera compaia dentro Palinsestra.
3. **Collega una tastiera.** Molte TV e molti box accettano una tastiera USB o Bluetooth: dipende dal modello.
4. **Usa la voce.** Va bene per cercare un'app nel negozio, non per indirizzi e password.

Quando proprio devi scrivere un indirizzo sulla TV: `https://` si può saltare, e per il server bastano i numeri
(`192.168.1.10`), senza porta se è la 8750.

> [!TIP]
> Dai al server e alle TV un **indirizzo fisso** dal router (di solito la voce si chiama «prenotazione DHCP» o «IP
> statico»). Così gli indirizzi salvati tra i preferiti del telefono valgono per sempre.

## 🤝 Che cosa resta in comune

| | Con 🅰️, guardando dal server | Altrimenti |
|---|---|---|
| Playlist, gruppi, ordine, numeri | decisi nella pagina del server, uguali per tutti | per dispositivo, oppure [tenuti uguali](#-la-strada-️-tenere-uguali-le-liste) |
| Preferiti, promemoria, film visti | [gli stessi ovunque](usare-app.md#preferiti-e-promemoria-su-più-dispositivi) | per dispositivo |
| Registrazioni | le fa il server e le rivedi da ogni schermo | le fa l'app, solo mentre è aperta |
| VPN | [quella del server](usare-server.md#️-vpn-del-server), per tutti | ognuno importa la sua |
| Chi vede che cosa | gli [utenti del server](usare-server.md#-utenti), con indirizzi propri, e il suo [controllo parentale](usare-server.md#-controllo-parentale) | il [controllo parentale](usare-app.md#-controllo-parentale) di ogni app o TV |

## 🔁 Senza server: tenere uguali due dispositivi

Funziona anche tra un'app e una TV, senza server in mezzo: nell'app apri **TV e altri dispositivi…**, scegli la TV, scrivi
il codice e accendi **Tieni uguali le playlist**. Vale mentre sono accese tutte e due:
[come funziona](gestire-da-un-altro-dispositivo.md#tenere-uguali-le-playlist).

## 🔄 Tenere tutto aggiornato

| Pezzo | Come si aggiorna |
|---|---|
| App sul computer | pacchetto pronto: [si rilancia il comando](installare-app.md#-aggiornare). App compilata da te, da sola: avvisa e si installa con un clic; il pulsante **Aggiornamenti** è sempre nella barra |
| Server | [dalla pagina](installare-server.md#-aggiornare), in **Amministrazione › Aggiornamenti**: un clic, oppure (con Docker) il comando da copiare |
| TV LG con il server | l'interfaccia arriva dal server: aggiornato lui, è aggiornata lei |
| TV LG da sola, Android TV, Fire TV, telefoni | di nuovo **Installa su una TV**, con il file nuovo. Non si aggiornano da sole e non avvisano: la versione installata si legge in **Impostazioni › Aggiornamenti** (sulla TV LG in **Gestisci › Versione e aggiornamenti**) |

Aggiorna **prima il server**, poi il resto.

## 🔒 Tre regole di sicurezza

- **Non aprire porte sul router.** Per guardare da fuori casa serve una VPN verso casa:
  [Fuori casa](usare-server.md#-fuori-casa).
- **Token e link sono password.** Chi ha un link del server guarda i tuoi canali. Se uno scappa, cambialo.
- **Nella rete di casa le liste viaggiano in chiaro**, password comprese: fai tutto questo solo in una rete di cui ti fidi,
  e spegni il debug delle TV dopo l'installazione.

## 🩹 Se i pezzi non si parlano

| Che cosa succede | Che cosa controllare |
|---|---|
| Un dispositivo non trova l'altro | stessa rete per tutti e due: non la rete ospiti, non una VPN del telefono accesa |
| La pagina del server non si apre | [La pagina non si apre](problemi.md#la-pagina-non-si-apre) |
| Vedo ogni canale due volte | quel dispositivo guarda dal server **e** ha le liste tenute uguali: [togline uno](#-due-modi-di-avere-i-canali) |
| La TV ha cambiato indirizzo | spegnendo il router può succedere: dalle un indirizzo fisso |
| La TV guarda ma non registra | è stata collegata con una versione vecchia: ricollegala con un codice nuovo |
| Sul Mac la ricerca non trova niente | alla prima ricerca consenti l'accesso alla rete locale |

Altro: [Problemi e soluzioni](problemi.md).

---

**Avanti:** [Usare il server →](usare-server.md)
