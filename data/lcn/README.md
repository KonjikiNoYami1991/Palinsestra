<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# Numeri dei canali (LCN)

Un file per paese, elencati in `index.json` con data, origine (`auto` o `manual`) e impronta SHA-256. Le app usano la copia
inclusa e, quando possono, scaricano da `main` i paesi con una data più recente, controllando l'impronta: i numeri si
aggiornano senza una versione nuova. Finché il repository è privato vale la copia inclusa; quando sarà pubblico lo
scaricamento parte da solo, senza cambiare codice. Mai un token nelle app.

## Aggiornare

```sh
python3 tools/lcn/feed.py            # scarica le fonti, controlla, riscrive i file cambiati e l'indice
python3 tools/lcn/feed.py --check    # dice solo che cosa cambierebbe
python3 tools/lcn/feed.py fr gb      # solo alcuni paesi
dart tools/embed_tv.dart             # poi: la copia inclusa nelle app
```

Serve `pdftotext` (poppler-utils). Prima di scrivere, il programma rifiuta i dati se i canali sono troppo pochi, se è sparito
più di un quinto dei numeri o una regione intera, o se la fonte non risponde: restano i dati di prima e lo dice (uscita 1).
Le fonti lette a mano (Italia) hanno un'impronta: quando il documento cambia il programma avvisa, e dopo averlo riletto si
conferma con `--accept`. Su GitHub c'è il controllo `lcn`, solo ad avvio manuale.

## Paesi

| File | Che cosa c'è | Fonte | Lettura |
|---|---|---|---|
| `it.json` | nazionali e 19 aree regionali | Regioni: elenchi del [MIMIT](https://www.mimit.gov.it/images/stories/documenti/allegati/lcn/LCN_AT01.pdf). Nazionali: due elenchi concordi, non ufficiali | a mano |
| `fr.json` | TNT: nazionali, locali della metropoli, 11 territori d'oltremare | [Arcom](https://www.csa.fr/Informer/PAF-le-paysage-audiovisuel-francais/Les-chaines-de-la-TNT/) | automatica |
| `gb.json` | Freeview: Inghilterra, più Scozia, Galles, Irlanda del Nord, Isole del Canale, TV locali | [Freeview](https://www.freeview.co.uk/corporate/platform-management/channel-listings) | automatica |
| `at.json` | simpliTV: nazionali e 4 zone di ORF 2 | [simpliTV](https://www.simplitv.at/) | automatica |
| `ie.json` | Saorview, una sola numerazione | rxtvinfo.com e tvchannellists.com (non ufficiali: il sito di Saorview vuole un browser) | a mano |
| `au.json` | Freeview: 49 zone, nazionali solo i numeri uguali dappertutto | [Freeview Australia](https://www.freeview.com.au/) | automatica |
| `nz.json` | Freeview, antenna UHF | [Freeview New Zealand](https://freeviewnz.tv/channels/) | automatica |

Cercati e senza numerazione da usare (in `index.json`, `unnumbered`, con il motivo): Svizzera, Spagna, Germania, Portogallo,
Stati Uniti, Canada, Messico, Brasile, Giappone.

**Condizioni delle fonti** (`sources.json`, campo `republish`): qui si riportano solo numeri e nomi, non i documenti. Però
i siti di Arcom, Freeview (Regno Unito), Freeview New Zealand chiedono un consenso per ripubblicare i loro contenuti, e le
condizioni di Freeview Australia non sono state lette: sono segnati `ask`. Da decidere prima che il repository sia pubblico.

## Formato

- `channels`: numero → nomi con cui il canale compare nelle playlist. Maiuscole, accenti, spazi tra lettere e cifre e marcatori
  come «HD» non contano. Un `*` finale vale per qualunque seguito (`Rai 3 TGR*` = tutte le edizioni regionali). I nomi in più
  rispetto alla fonte stanno in `tools/lcn/aliases/<paese>.json`.
- `regions`: i numeri locali, che si aggiungono a quelli nazionali e vincono. Con `only: true` la regione ha una numerazione
  tutta sua (oltremare francese). Dove lo stesso numero cambia da provincia a provincia ci sono tutti i canali.
- `regional`: perché non ci sono regioni, dove non ci sono.
- `prefixes`: sigle del paese da ignorare davanti al nome (`IT: Rai 1`).
- `ids`: altri paesi dei `tvg-id` che qui hanno un numero (`.de` in Austria). Un canale che la playlist dice di un altro
  paese non prende il numero dell'omonimo.
- `updated`: data del file; la mette il programma.

Un paese si aggiunge solo con numeri verificabili: mai a memoria.
