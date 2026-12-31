<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# Numeri dei canali (LCN)

Un file per paese, elencati in `index.json` con data, origine (`auto` o `manual`) e impronta SHA-256. Le app usano la copia
inclusa e, quando possono, scaricano da `main` i paesi con una data più recente, controllando l'impronta: i numeri si
aggiornano senza una versione nuova. Il repository è pubblico, quindi lo
scaricamento funziona senza accesso; senza rete vale la copia inclusa. Mai un token nelle app.

## Aggiornare

```sh
python3 tools/lcn/feed.py            # scarica le fonti, controlla, riscrive i file cambiati e l'indice
python3 tools/lcn/feed.py --check    # dice solo che cosa cambierebbe
python3 tools/lcn/feed.py fr us      # solo alcuni paesi
dart tools/embed_tv.dart             # poi: la copia inclusa nelle app
```

Serve `pdftotext` (poppler-utils). Prima di scrivere, il programma rifiuta i dati se i canali sono troppo pochi, se è sparito
più di un quinto dei numeri o una regione intera, o se la fonte non risponde: restano i dati di prima e lo dice (uscita 1).
Le fonti lette a mano (Italia) hanno un'impronta: quando il documento cambia il programma avvisa, e dopo averlo riletto si
conferma con `--accept`. Su GitHub c'è il controllo `lcn`, solo ad avvio manuale.

## Paesi

| File | Che cosa c'è | Fonte | Lettura |
|---|---|---|---|
| `it.json` | nazionali e 19 aree regionali | [MIMIT](https://www.mimit.gov.it/it/comunicazioni/televisione/fornitori-di-servizi-di-media-audiovisivi-fsma/banda-700-fsma-nazionali): elenco nazionale e, per le aree, i PDF `LCN_AT…` | nazionali automatica, aree a mano |
| `fr.json` | TNT: nazionali, locali della metropoli, 11 territori d'oltremare | [Arcom](https://www.csa.fr/Informer/PAF-le-paysage-audiovisuel-francais/Les-chaines-de-la-TNT/) | automatica |
| `hk.json` | digitale terrestre | [OFCA, dati aperti](https://data.gov.hk/en-data/dataset/hk-ofca-ofca-ofca-dataset-20) | automatica |
| `us.json` | canali virtuali delle stazioni con licenza, stato per stato; nessun numero nazionale | [FCC](https://transition.fcc.gov/fcc-bin/tvq?list=4&status=LIC) | automatica |

Senza numeri (in `index.json`, `unnumbered`, con motivo e fonte):

- **la fonte non permette di ripubblicarli senza consenso**: Regno Unito, Irlanda, Australia, Nuova Zelanda, Ungheria;
- **la fonte non dice se si può**: Austria, Svezia;
- **non esistono o non si sono trovati** (le note distinguono i due casi): Svizzera, Spagna, Germania, Grecia, Polonia,
  Romania, Lettonia, Sudafrica, Canada, Brasile, Giappone, Portogallo, Finlandia, Russia, Ucraina, Repubblica Ceca, Messico,
  Argentina, Malesia.

**Condizioni delle fonti** (`sources.json`). Qui entrano solo numeri e nomi presi da fonti pubbliche che ne permettono il
riuso, citate sempre con la data; mai i documenti, i loghi o le pagine:

| Paese | Condizioni |
|---|---|
| Italia | dati del MIMIT, [CC BY 3.0 IT](https://www.mimit.gov.it/it/note): si cita la fonte |
| Francia | informazioni pubbliche dell'Arcom, riusabili citando fonte e data ([art. L321-1](https://www.legifrance.gouv.fr/codes/article_lc/LEGIARTI000033219044) e [L322-1](https://www.legifrance.gouv.fr/codes/article_lc/LEGIARTI000032255220) CRPA) |
| Hong Kong | [condizioni di data.gov.hk](https://data.gov.hk/en/terms-and-conditions): riuso libero, si cita la fonte |
| Stati Uniti | dati della FCC, opera del governo federale: pubblico dominio |

Una fonte nuova si aggiunge solo dopo averne letto le condizioni. Se vietano di ripubblicare, o non dicono nulla, i numeri
restano fuori. Per chiedere una rimozione: [`docs/LEGAL_NOTES.md`](../../docs/LEGAL_NOTES.md#italiano).

## Formato

- `channels`: numero → nomi con cui il canale compare nelle playlist. Maiuscole, accenti, spazi tra lettere e cifre e marcatori
  come «HD» non contano. Un `*` finale vale per qualunque seguito (`Rai 3 TGR*` = tutte le edizioni regionali). I nomi in più
  rispetto alla fonte stanno in `tools/lcn/aliases/<paese>.json`.
- `regions`: i numeri locali, che si aggiungono a quelli nazionali e vincono. Con `only: true` la regione ha una numerazione
  tutta sua (oltremare francese). Dove lo stesso numero cambia da provincia a provincia ci sono tutti i canali.
- `regional`: perché non ci sono regioni, dove non ci sono.
- `prefixes`: sigle del paese da ignorare davanti al nome (`IT: Rai 1`).
- `ids`: altri paesi dei `tvg-id` che qui hanno un numero. Un canale che la playlist dice di un altro
  paese non prende il numero dell'omonimo.
- `updated`: data del file; la mette il programma.

Un paese si aggiunge solo con numeri verificabili: mai a memoria.
