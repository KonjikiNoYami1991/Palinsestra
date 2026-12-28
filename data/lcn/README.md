<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# Numeri dei canali (LCN)

Un file per paese. `it.json`: canali **nazionali** del digitale terrestre italiano, numeri uguali in tutta Italia. I numeri
da 10 a 19 e le emittenti locali cambiano da regione a regione e non ci sono.

- `channels`: numero → nomi con cui il canale compare nelle playlist. Maiuscole, accenti, spazi tra lettere e cifre e marcatori
  come «HD» non contano. Un `*` finale vale per qualunque seguito (`Rai 3 TGR*` = tutte le edizioni regionali).
- `updated`: data dei dati. Le app usano la copia inclusa e, quando possono, scaricano quella di `main`: vince la più recente.
- Dopo una modifica cambia `updated` e lancia `dart tools/embed_tv.dart`.

Dati del 28/12/2026, confrontati tra le due fonti indicate nel file: concordano su tutti i numeri inclusi.
