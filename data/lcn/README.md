<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# Numeri dei canali (LCN)

Un file per paese, elencati in `index.json`. Le app usano la copia inclusa e, quando possono, scaricano da `main` i paesi con
una data più recente: i numeri si aggiornano senza una versione nuova.

| File | Che cosa c'è | Fonti |
|---|---|---|
| `it.json` | Digitale terrestre: nazionali e 19 aree regionali | Nazionali: due elenchi concordi. Regioni: elenchi del [MIMIT](https://www.mimit.gov.it/images/stories/documenti/allegati/lcn/LCN_AT01.pdf), del 26/10/2026 |
| `gb.json` | Freeview: Inghilterra, più Scozia, Galles, Irlanda del Nord | [thechannellist.com](https://thechannellist.com/freeview-channel-list) e Wikipedia; le differenze delle nazioni solo da Wikipedia |
| `fr.json` | TNT, canali nazionali | [service-public.gouv.fr](https://www.service-public.gouv.fr/particuliers/actualites/A18018) e tv-direct.fr |
| `ie.json` | Saorview | [rxtvinfo.com](https://rxtvinfo.com/saorview-channels-republic-of-ireland/) e tvchannellists.com |

- `channels`: numero → nomi con cui il canale compare nelle playlist. Maiuscole, accenti, spazi tra lettere e cifre e marcatori
  come «HD» non contano. Un `*` finale vale per qualunque seguito (`Rai 3 TGR*` = tutte le edizioni regionali).
- `regions`: i numeri locali, che vincono su quelli nazionali. Dove lo stesso numero cambia da provincia a provincia ci sono
  tutti i canali.
- `prefixes`: sigle del paese da ignorare davanti al nome (`IT: Rai 1`).
- `updated`: data del file. Va cambiata a ogni modifica, qui e in `index.json`; poi `dart tools/embed_tv.dart`.

Un paese si aggiunge solo con numeri verificabili: mai a memoria. In Spagna non risulta una numerazione nazionale ufficiale.
