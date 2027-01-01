// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

/// Some guides fill the channels they know nothing about with fake programmes
/// («EPG non disponibile»): kept, they would hide the real ones of the guides
/// that come after.
///
/// Only a title that is the notice and nothing else counts: «Nessuno è
/// perfetto» and «No Information Overload» are programmes. Same rule in
/// `tv/webos/service/guide.js`; cases in `test/placeholders.json`.
bool isPlaceholderTitle(String title) {
  if (title.length > 80) return false;
  final plain = title.toLowerCase().replaceAll(_signs, ' ').trim();
  return _notice.hasMatch(plain);
}

final _signs = RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true);

/// By language: English, Italian, German, French, Spanish, Portuguese, Dutch,
/// Polish.
final _notice = RegExp(
  '^(?:'
  r'no epg(?: (?:data|info|information))?(?: (?:available|found))?'
  r'|no (?:tv )?(?:guide|programme?|program|schedule|event)s? (?:data|info|information|details)(?: (?:available|found))?'
  r'|no (?:data|info|information|details|(?:tv )?guide|programme?s?|programs?|programming|schedule|listings?) (?:available|found)'
  r'|no information'
  r'|(?:epg|(?:tv )?guide|schedule|(?:programme? |program )?(?:data|info|information|details)|programming) (?:is |are )?(?:currently )?(?:not available|unavailable)'
  r'|(?:epg|guida(?: tv)?|palinsesto|programmazione|programmi|informazioni?(?: sul programma)?|dati) (?:al momento )?(?:non disponibil[ei]|assent[ei])'
  r'|nessun[ao]? (?:epg|guida|informazione|programmazione|dato)(?: disponibile)?'
  r'|keine? (?:epg|epg daten|programm|programmdaten|programminformation(?:en)?|sendungsinformation(?:en)?|informationen|daten) (?:verfügbar|vorhanden)'
  r'|kein epg|keine (?:epg daten|programmdaten|programminformation(?:en)?|sendungsinformation(?:en)?)'
  r'|(?:epg|programm|programminformation(?:en)?) nicht (?:verfügbar|vorhanden)'
  r'|(?:epg|programme|programmation|guide|grille|informations?) (?:non |in|pas )disponibles?'
  r'|(?:aucune?|pas d|pas de) (?:epg|information|programme|programmation|donnée)s?(?: disponibles?)'
  r'|aucune information|pas d epg'
  r'|(?:epg|guía|programación|información|programa) no disponible'
  r'|sin (?:epg|programación|información|datos)(?: disponibles?)?'
  r'|(?:epg|guia|programação|informação|informações|programa) (?:não disponíve(?:l|is)|indisponíve(?:l|is))'
  r'|sem (?:epg|programação|informação|informações)'
  r'|geen (?:epg|programma ?informatie|programmagegevens|informatie|gegevens)(?: beschikbaar)?'
  r'|brak (?:epg|informacji|informacji o programie|danych|danych epg|programu)'
  r')$',
  unicode: true,
);
