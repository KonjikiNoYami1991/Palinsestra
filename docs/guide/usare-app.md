<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
[← Tutte le guide](README.md)

# 🎛️ Usare l'app

Quello che trovi oltre il primo canale. Non devi leggerla tutta: scegli l'argomento.

[Trovare un canale](#-trovare-un-canale) · [Preferiti](#-preferiti) · [Durante la visione](#️-durante-la-visione) ·
[Guida e promemoria](#️-guida-tv-e-promemoria) · [Multiview](#-multiview-fino-a-quattro-canali-insieme) ·
[Più utenti](#-più-utenti-sullo-stesso-computer) · [Controllo parentale](#-controllo-parentale) ·
[Impostazioni](#️-impostazioni) · [Scorciatoie](#️-scorciatoie) · [I miei dati](#-dove-stanno-i-miei-dati)

---

## 🔎 Trovare un canale

- **Cerca**: scrivi nome, gruppo o numero. Piccoli errori di battitura sono perdonati.
- **Filtri** (icona a imbuto): solo i preferiti, solo i canali con la guida, una sola playlist.
- **Ordina** (icona con le tre righe): ordine della playlist, alfabetico o per numero.
- **Numero**: digita le cifre sulla tastiera e l'app va a quel canale. **Invio** per non aspettare.

Con un **clic destro** su un canale trovi il suo menù: preferiti, varianti, informazioni.

![Il menù di un canale](immagini/menu-canale.webp)

## ⭐ Preferiti

Clicca la **stella** o premi **Ctrl+D** sul canale che stai guardando. Con il **+** accanto a «Preferiti» crei altre
liste ("Calcio", "Bambini"…); da **Ctrl+1** a **Ctrl+9** ci salti al volo, **Ctrl+0** torna a tutti i canali.

Per cambiare l'ordine apri una lista e premi **Modifica ordine**: trascini i canali o usi le frecce. Se il pulsante
non c'è, togli ricerca e filtri e rimetti «Ordine della playlist».

## ▶️ Durante la visione

Muovi il mouse sul video per vedere i comandi.

| Vuoi… | Fai |
|---|---|
| cambiare lingua o mettere i sottotitoli | **T** |
| cambiare le proporzioni dell'immagine | **R** |
| una finestrella sempre in primo piano | **P** |
| salvare un fotogramma | **S**: finisce nella cartella Immagini |
| controllare qualità e connessione | **I** |
| tornare al canale di prima | **Backspace** |
| spegnere da solo dopo un po' | **Timer di spegnimento**, tra i comandi del video: a tempo o a fine programma |

**Se un canale cade**, l'app riprova e poi passa a un'altra variante dello **stesso** canale, avvisandoti. Non ti
porta mai su un canale diverso.

## 🗓️ Guida TV e promemoria

Premi **G**. Con un clic su un programma si apre la sua scheda:

![La scheda di un programma nella guida](immagini/programma.webp)

- **Guarda ora** passa al canale.
- **Promemoria** ti avvisa poco prima dell'inizio; **Tutte le puntate** lo fa ogni volta che il titolo torna in guida.
- **Rivedi** e **Dall'inizio** compaiono solo se il tuo fornitore offre il replay.
- **Registra** compare solo sui canali che arrivano dal [server](usare-server.md#dalla-guida-dellapp): registra lui, anche
  se poi chiudi l'app.

Se la guida manca o è incompleta, puoi [aggiungerne una](playlist.md#aggiungere-una-guida-tv).

> [!IMPORTANT]
> I promemoria funzionano solo **finché l'app è aperta**. Le registrazioni no: le fa il [server](usare-server.md#️-registrare).

## 🔲 Multiview: fino a quattro canali insieme

Premi **V**.

![Quattro canali insieme: il bordo indica quello che si sente](immagini/multiview.webp)

Si sente un solo riquadro alla volta: cliccalo, o premi il suo numero da **1** a **4**. **Invio** ne sceglie il canale,
**PagSu/PagGiù** lo cambia, **F** lo ingrandisce, **Esc** chiude. Puoi scegliere tra quattro disposizioni.

Molti fornitori permettono **una sola connessione alla volta**: in quel caso i riquadri in più non partono. È un limite
dell'abbonamento, non un guasto.

## 👥 Più utenti sullo stesso computer

In **Impostazioni › Utente** premi **Nuovo…** e scrivi un nome. Ognuno ha il suo tema, le sue lingue, il suo
ordinamento, i suoi tasti e le sue ricerche recenti. Con più di un utente compare nella barra l'icona di una **persona**:
da lì si cambia con due clic.

![Le impostazioni, con la scelta dell'utente](immagini/impostazioni.png)

Playlist, **preferiti, promemoria e controllo parentale sono per ora in comune**, e gli utenti non hanno password:
servono alla comodità, non a proteggere qualcosa. Eliminare un utente cancella solo le sue preferenze.

## 🔒 Controllo parentale

**Impostazioni › Controllo parentale**, poi **Imposta un PIN** (da 4 a 8 cifre).

- Blocchi intere **playlist**, **gruppi** o singoli **canali**.
- I **gruppi per adulti** sono riconosciuti dal nome e bloccati da soli. Puoi aggiungere altre parole, o nasconderli
  del tutto.
- Per guardare un canale bloccato si scrive il PIN, che vale per il tempo scelto: 30 minuti, un'ora, tre ore o fino
  alla chiusura.

> [!WARNING]
> **Il PIN non si recupera.** Se lo dimentichi, chiudi l'app e cancella il file `parental.json` nella
> [cartella dei dati](#-dove-stanno-i-miei-dati): togli il PIN, ma perdi anche i blocchi. Vuol dire anche che chi sa
> usare bene quel computer può aggirarlo.

## ⚙️ Impostazioni

La finestra ha tre parti: **Utente**, **Preferenze** di chi sta guardando, **Tutto il programma** (uguale per tutti).
Le più utili quando qualcosa non ti convince:

| Se… | Prova |
|---|---|
| il video è nero o va a scatti | spegni **Decodifica hardware** |
| il canale si interrompe spesso | aumenta il **Buffer** |
| la connessione è lenta o a consumo | accendi **Risparmio dati** |
| vedi righe "a pettine" nelle scene veloci | accendi **Deinterlacciamento** |
| la pubblicità urla | accendi **Volume livellato** |
| vuoi ripartire da dov'eri | accendi **Riprendi l'ultimo canale guardato** |
| ti addormenti con la TV accesa | scegli dopo quanto chiederti **"Stai ancora guardando?"** |

Decodifica hardware, buffer, risparmio dati e deinterlacciamento riguardano tutto il programma, il resto solo te.

## ⌨️ Scorciatoie

Premi **?** nell'app per l'elenco completo. Si cambiano in **Impostazioni › Tastiera e telecomando**.

| Tasto | Fa | Tasto | Fa |
|---|---|---|---|
| **F** / **F11** | schermo intero | **G** | guida TV |
| **Esc** | esce | **V** | multiview |
| **PagSu / PagGiù** | cambia canale | **T** | audio e sottotitoli |
| **Backspace** | canale di prima | **R** | proporzioni |
| **0…9** | numero di canale | **P** | mini lettore |
| **+ / −** | volume | **S** | salva il fotogramma |
| **M** | muto | **I** | statistiche |
| **Ctrl+D** | preferito | **Ctrl+0…9** | tutti i canali, liste |

Con un telecomando: 🔴 preferiti · 🟢 guida · 🟡 canale di prima · 🔵 aiuto.

## 📁 Dove stanno i miei dati

| Sistema | Cartella |
|---|---|
| Windows | `%APPDATA%\Palinsestra` |
| macOS | `~/Library/Containers/org.palinsestra.palinsestra/Data/Library/Application Support/Palinsestra` |
| Linux | `~/.local/share/palinsestra` |

**Per fare una copia di sicurezza** chiudi l'app e copia tutta la cartella. Utenti e password delle playlist non sono lì:
restano nel portachiavi del sistema, e su un altro computer vanno riscritti.

L'app non invia statistiche né dati d'uso. Si collega solo agli indirizzi delle tue playlist, guide e loghi.

---

**Avanti:** [Playlist ed editor →](playlist.md)
