<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 🚀 Primi passi

[← Tutte le guide](README.it.md) · [🇬🇧 English](en/first-steps.md)

Dalla finestra vuota al primo canale. Serve solo una lista di canali che hai il diritto di usare, per esempio quella
fornita con il tuo abbonamento: un **link**, un **file** `.m3u` / `.m3u8` o un accesso **Xtream Codes**
([che cosa sono](parole.md#-canali-e-liste)).

> [!TIP]
> **Non hai una lista tua?** Palinsestra non contiene canali, ma puoi cominciare dalle liste del progetto indipendente
> WorldLiveTV: in **Aggiungi playlist** scegli **WorldLiveTV** e spunta liste e gruppi, senza link da cercare.
> [Passo per passo](worldlivetv.md).

## 1. Aggiungi la playlist

Alla prima apertura premi **Aggiungi playlist**.

![La finestra per aggiungere una playlist](immagini/aggiungi-playlist.png)

Scegli il tipo di lista e l'app ti chiede solo quello che serve:

| Hai… | Scegli | Che cosa scrivere |
|---|---|---|
| un indirizzo web, anche condiviso da Google Drive, Dropbox, OneDrive o Nextcloud | **Link** | il link così com'è. Va bene una lista M3U, JSON o XML ([quali](playlist.md#liste-json-e-xml)) |
| server, nome utente e password | **Xtream Codes** | i tre dati, nei loro campi ([dettagli](playlist.md#accesso-xtream-codes)) |
| un file `.m3u`, `.m3u8`, `.w3u`, `.jspf`, `.json`, `.xspf` o `.xml` | **File sul dispositivo** | premi l'icona della cartella e sceglilo |
| un file su un NAS o un server | **FTP o WebDAV** | indirizzo del file, più utente e password se servono |
| un [server Palinsestra](usare-server.md#️-collegare-lapp) | **Server Palinsestra** | l'indirizzo, poi un codice di sei cifre oppure il token |
| nessuna lista | **WorldLiveTV** | niente: spunti liste e gruppi ([come](worldlivetv.md)). La voce c'è su computer e Android |

- **Nome**: facoltativo, per riconoscerla ("Casa", "Sport"…).
- **Scegli gruppi e canali prima di importare**: lascialo spuntato se la lista è lunga e te ne interessa una parte.
- **Cambia tipo** torna all'elenco.

🔐 Utente, password e token, anche quelli dentro un link, finiscono nel portachiavi del sistema.

## 2. Scegli che cosa importare

![La scelta dei gruppi da importare](immagini/importa.webp)

Togli la spunta ai gruppi che non vuoi; con la freccia apri un gruppo e scegli i singoli canali. Poi premi
**Importa**.

Con una lista enorme fai prima così:

- **Cerca** un gruppo (per esempio `italia sport`) e premi **Solo questi**: tutto il resto resta fuori. Con
  **Aggiungi questi** e **Togli questi** cambi solo i gruppi trovati, e poi puoi cercarne altri.
- **Un intervallo**: spunta il primo gruppo, poi **Maiusc+clic** sull'ultimo. Senza tastiera, dal menù a destra del gruppo.
- **Un ramo intero**: dal menù a destra del gruppo, **Solo questo gruppo**.
- **Tutti**, **Nessuno** e **Inverti** valgono per tutta la lista, o per ciò che hai cercato.

In basso decidi che cosa fare dei **gruppi nuovi** che compariranno in futuro: importarli o ignorarli. Puoi
cambiare idea quando vuoi, e il file originale non viene mai modificato.

✅ **Ha funzionato se** i gruppi che hai spuntato compaiono a sinistra e i loro canali al centro.

## 3. Guarda

![La finestra principale](immagini/principale.webp)

Tre colonne: **gruppi**, **canali**, **video**. Un clic su un canale e parte.

✅ **Ha funzionato se** vedi il video e senti l'audio. Se resta nero o compare «Canale non disponibile», prova un altro
canale: se gli altri vanno, il problema è di quel canale ([altri casi](problemi.md#video-e-audio)).

- ⭐ La stella mette il canale nei **preferiti**.
- Un **numero con la freccia** accanto al canale (per esempio `2 ⌄`) indica quante varianti esistono, come SD e HD:
  cliccalo per vederle e sceglierne una. Se una smette di
  funzionare, l'app passa all'altra: sempre lo **stesso canale**, mai uno diverso.
- In basso vedi il programma in onda e quello dopo. La barra sparisce da sola: muovi il mouse per riaverla.

Con **«** nascondi la colonna dei gruppi o quella dei canali (tasti **B** e **C**, che le riportano anche indietro).

Se la finestra è stretta, i gruppi finiscono in un cassetto: si apre con **Mostra i gruppi** o con **B**.

## 4. Apri la guida TV

Premi **G**, oppure l'icona a colonne sopra i canali.

![La guida a griglia con il canale in visione nel riquadro](immagini/guida.webp)

Il canale che stai guardando continua in un riquadro. Con un clic su un programma puoi guardarlo, registrarlo o
farti avvisare quando comincia.

La guida arriva **dalla playlist**, se questa ne indica una, e puoi
[aggiungerne altre](playlist.md#aggiungere-una-guida-tv). Se è vuota: [La guida TV non c'è](problemi.md#la-guida-tv-è-vuota).

## 5. Quattro tasti da ricordare

| Tasto | Fa |
|---|---|
| **F** | schermo intero (per uscire: **Esc**) |
| **PagSu / PagGiù** | canale precedente / successivo |
| **K** | pausa e ripresa della diretta |
| **?** | l'elenco di tutte le scorciatoie |

---

**Avanti:** [Usare l'app →](usare-app.md) · [Mettere ordine nelle playlist →](playlist.md)
