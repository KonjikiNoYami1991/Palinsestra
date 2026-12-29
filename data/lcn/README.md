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
| `it.json` | nazionali e 19 aree regionali | [MIMIT](https://www.mimit.gov.it/it/comunicazioni/televisione/fornitori-di-servizi-di-media-audiovisivi-fsma/banda-700-fsma-nazionali): elenco nazionale e, per le aree, i PDF `LCN_AT…` | nazionali automatica, aree a mano |
| `fr.json` | TNT: nazionali, locali della metropoli, 11 territori d'oltremare | [Arcom](https://www.csa.fr/Informer/PAF-le-paysage-audiovisuel-francais/Les-chaines-de-la-TNT/) | automatica |
| `gb.json` | Freeview: Inghilterra, più Scozia, Galles, Irlanda del Nord, Isole del Canale, TV locali | [Freeview](https://www.freeview.co.uk/corporate/platform-management/channel-listings) | automatica |
| `at.json` | simpliTV: nazionali e 4 zone di ORF 2 | [simpliTV](https://www.simplitv.at/) | automatica |
| `ie.json` | Saorview, una sola numerazione | RTÉ, «DTT Channel Line-Up Policy» v15 (sito protetto da un controllo anti-robot) | a mano |
| `au.json` | Freeview: 49 zone, nazionali solo i numeri uguali dappertutto | [Freeview Australia](https://www.freeview.com.au/) | automatica |
| `nz.json` | Freeview, antenna UHF | [Freeview New Zealand](https://freeviewnz.tv/channels/) | automatica |
| `hu.json` | mindigTV, canali in chiaro | [mindigTV](https://mindigtv.hu/csatornakiosztas.html) | automatica |
| `se.json` | solo i canali di SVT, numeri dal 12/1/2027 | [Teracom](https://teracom.se/om-teracom/aktuellt-fran-teracom/aktuellt-fran-teracom/2026-12-09-forandringar-i-kanalplatser-for-svt-fran-12-januari-2027) | a mano |
| `hk.json` | digitale terrestre | [OFCA, dati aperti](https://data.gov.hk/en-data/dataset/hk-ofca-ofca-ofca-dataset-20) | automatica |
| `us.json` | canali virtuali delle stazioni con licenza, stato per stato; nessun numero nazionale | [FCC](https://transition.fcc.gov/fcc-bin/tvq?list=4&status=LIC) | automatica |

Cercati e senza numerazione da usare (in `index.json`, `unnumbered`, con motivo e fonte): Svizzera, Spagna, Germania, Grecia,
Polonia, Romania, Lettonia, Sudafrica, Canada, Brasile, Giappone, Portogallo, Finlandia, Russia, Ucraina, Repubblica Ceca,
Messico, Argentina, Malesia. Le note distinguono «non esiste» da «non trovato».

**Condizioni delle fonti** (`sources.json`, campo `republish`): qui si riportano solo numeri e nomi, non i documenti. Però
i siti di Arcom, Freeview (Regno Unito), Freeview New Zealand e Freeview Australia chiedono un consenso per ripubblicare
i loro contenuti: sono segnati `ask`, come mindigTV e Teracom, di cui le condizioni non sono state lette. MIMIT, RTÉ, FCC e OFCA (dati
aperti) sono segnati `facts`. Scelta del
29/12/2026, a repository pubblico: restano tutti, con la fonte citata qui sopra. Se un gestore chiede di togliere i suoi
numeri, si tolgono.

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
