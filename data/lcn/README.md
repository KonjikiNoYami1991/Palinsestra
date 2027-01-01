<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# Channel numbers (LCN)

One file per country, listed in `index.json` with date, origin (`auto` or `manual`) and SHA-256 checksum. The apps use the included copy and, when they can, download from `main` the countries with a more recent date, checking the checksum: the numbers update without a new version. The repository is public, so downloading works without signing in; without a network the included copy applies.
Never a token in the apps.

## Updating

```sh
python3 tools/lcn/feed.py            # downloads the sources, checks, rewrites the changed files and the index
python3 tools/lcn/feed.py --check    # only says what would change
python3 tools/lcn/feed.py fr us      # only some countries
dart tools/embed_tv.dart             # then: the copy included in the apps
```

`pdftotext` (poppler-utils) is needed. Before writing, the program rejects the data if the channels are too few, if more than a fifth of the numbers or a whole region disappeared, or if the source does not answer: the previous data stays and it says so (exit 1). Sources read by hand (Italy) have a checksum: when the document changes the program warns, and after reading it again you confirm with
`--accept`. On GitHub there is the `lcn` check, started only by hand.

## Countries

| File | What is there | Source | Reading |
|---|---|---|---|
| `it.json` | national ones and 19 regional areas | [MIMIT](https://www.mimit.gov.it/it/comunicazioni/televisione/fornitori-di-servizi-di-media-audiovisivi-fsma/banda-700-fsma-nazionali): national list and, for the areas, the `LCN_AT…` PDFs | national automatic, areas by hand |
| `fr.json` | TNT: national, local ones of metropolitan France, 11 overseas territories | [Arcom](https://www.csa.fr/Informer/PAF-le-paysage-audiovisuel-francais/Les-chaines-de-la-TNT/) | automatic |
| `hk.json` | digital terrestrial | [OFCA, open data](https://data.gov.hk/en-data/dataset/hk-ofca-ofca-ofca-dataset-20) | automatic |
| `us.json` | virtual channels of the licensed stations, state by state; no national number | [FCC](https://transition.fcc.gov/fcc-bin/tvq?list=4&status=LIC) | automatic |

Without numbers (in `index.json`, `unnumbered`, with reason and source):

- **the source does not allow republishing them without consent**: United Kingdom, Ireland, Australia, New Zealand, Hungary;
- **the source does not say whether it is allowed**: Austria, Sweden;
- **they do not exist or were not found** (the notes tell the two cases apart): Switzerland, Spain, Germany, Greece, Poland, Romania, Latvia, South Africa, Canada, Brazil, Japan, Portugal, Finland, Russia, Ukraine, Czech Republic, Mexico, Argentina, Malaysia.

**Terms of the sources** (`sources.json`). Only numbers and names taken from public sources that allow their reuse come in here, always cited with the date; never the documents, the logos or the pages:

| Country | Terms |
|---|---|
| Italy | MIMIT data, [CC BY 3.0 IT](https://www.mimit.gov.it/it/note): the source is cited |
| France | public information of Arcom, reusable by citing source and date ([art. L321-1](https://www.legifrance.gouv.fr/codes/article_lc/LEGIARTI000033219044) and [L322-1](https://www.legifrance.gouv.fr/codes/article_lc/LEGIARTI000032255220) CRPA) |
| Hong Kong | [terms of data.gov.hk](https://data.gov.hk/en/terms-and-conditions): free reuse, the source is cited |
| United States | FCC data, a work of the federal government: public domain |

A new source is added only after reading its terms. If they forbid republishing, or say nothing, the numbers stay out. To ask for a removal: [`docs/LEGAL_NOTES.md`](../../docs/LEGAL_NOTES.md).

## Format

- `channels`: number → names the channel appears with in the playlists. Case, accents, spaces between letters and digits and markers such as “HD” do not count. A final `*` stands for any continuation (`Rai 3 TGR*` = all the regional editions). The names added to those of the source are in `tools/lcn/aliases/<country>.json`.
- `regions`: the local numbers, which are added to the national ones and win. With `only: true` the region has a numbering all of its own (French overseas). Where the same number changes from province to province all the channels are there.
- `regional`: why there are no regions, where there are none.
- `prefixes`: country codes to ignore in front of the name (`IT: Rai 1`).
- `ids`: other countries of the `tvg-id`s that have a number here. A channel the playlist says is from another country does not take the number of its namesake.
- `updated`: date of the file; the program writes it.

A country is added only with verifiable numbers: never from memory.
