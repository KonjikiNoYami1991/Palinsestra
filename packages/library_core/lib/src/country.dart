// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:storage_core/language.dart';

import 'model.dart';

/// Recognised countries: lower-case ISO code → names in lower case, the first
/// one in Italian and the second, if there is one, in English.
const _countries = {
  'al': ['albania', 'albania', 'shqiperia'],
  'at': ['austria', 'austria', 'osterreich'],
  'au': ['australia'],
  'ba': ['bosnia'],
  'be': ['belgio', 'belgium', 'belgique'],
  'bg': ['bulgaria'],
  'br': ['brasile', 'brazil', 'brasil'],
  'ca': ['canada'],
  'ch': ['svizzera', 'switzerland', 'schweiz', 'suisse'],
  'cy': ['cipro', 'cyprus'],
  'cz': ['cechia', 'czechia', 'czech'],
  'de': ['germania', 'germany', 'deutschland'],
  'dk': ['danimarca', 'denmark', 'danmark'],
  'ee': ['estonia'],
  'es': ['spagna', 'spain', 'espana'],
  'fi': ['finlandia', 'finland', 'suomi'],
  'fr': ['francia', 'france'],
  'gb': ['regno unito', 'united kingdom', 'england', 'inghilterra'],
  'gr': ['grecia', 'greece'],
  'hr': ['croazia', 'croatia', 'hrvatska'],
  'hu': ['ungheria', 'hungary'],
  'ie': ['irlanda', 'ireland'],
  'il': ['israele', 'israel'],
  'in': ['india'],
  'is': ['islanda', 'iceland'],
  'it': ['italia', 'italy'],
  'jp': ['giappone', 'japan'],
  'lt': ['lituania', 'lithuania'],
  'lu': ['lussemburgo', 'luxembourg'],
  'lv': ['lettonia', 'latvia'],
  'md': ['moldavia', 'moldova'],
  'mt': ['malta'],
  'mx': ['messico', 'mexico'],
  'nl': ['paesi bassi', 'netherlands', 'olanda', 'nederland'],
  'no': ['norvegia', 'norway', 'norge'],
  'pl': ['polonia', 'poland', 'polska'],
  'pt': ['portogallo', 'portugal'],
  'ro': ['romania'],
  'rs': ['serbia'],
  'ru': ['russia'],
  'se': ['svezia', 'sweden', 'sverige'],
  'si': ['slovenia'],
  'sk': ['slovacchia', 'slovakia'],
  'sm': ['san marino'],
  'tr': ['turchia', 'turkey', 'turkiye'],
  'ua': ['ucraina', 'ukraine'],
  'us': ['stati uniti', 'united states', 'usa'],
};

/// Codes that in links are almost never the country (`.is`, `.in`…).
const _doubtfulDomains = {'in', 'is', 'md', 'sm'};

/// Broadcasters of WorldLiveTV links, which carry no other clues.
const _broadcasters = {'rai': 'it', 'mediaset': 'it', 'la7': 'it', 'rsi': 'ch'};

/// Codes of the countries the app knows.
Iterable<String> get knownCountries => _countries.keys;

/// Name for the interface, in its language.
String countryName(String code) => switch (_countries[code]) {
  [final it, final en, ...] => tr(en, it),
  [final only] => only,
  _ => code.toUpperCase(),
}.split(' ').map((w) => w[0].toUpperCase() + w.substring(1)).join(' ');

String? _code(String text) {
  final t = text.trim().toLowerCase();
  final c = t == 'uk' ? 'gb' : t;
  return _countries.containsKey(c) ? c : null;
}

/// Countries named in full in [text].
Set<String> _named(String text) {
  const from = 'àáâäèéêëìíòóôöùúûüçñ', to = 'aaaaeeeeiioooouuuucn';
  final plain =
      ' ${text.toLowerCase().split('').map((c) {
        final i = from.indexOf(c);
        return i < 0 ? c : to[i];
      }).join().replaceAll(RegExp('[^a-z0-9]+'), ' ')} ';
  return {
    for (final MapEntry(:key, :value) in _countries.entries)
      if (value.any((n) => plain.contains(' $n '))) key,
  };
}

/// Countries named in [text], in full (see `GuideSources`).
Set<String> countriesNamed(String text) => _named(text);

/// Which country a channel is from, from the playlist's clues: `tvg-country`,
/// the end of the `tvg-id` (`Rai1.it`), the WorldLiveTV broadcaster, a code in
/// front of the name (`IT: Rai 1`), the group and finally the domain. Empty =
/// unknown.
Set<String> countriesOf(ChannelVariant v) {
  final declared = {
    for (final c in (v.entry.attribute('tvg-country') ?? '').split(
      RegExp(r'[\s;,/|]+'),
    ))
      ?_code(c),
  };
  if (declared.isNotEmpty) return declared;
  final id = (v.tvgId ?? '').split('@').first;
  if (id.contains('.')) {
    if (_code(id.split('.').last) case final c?) return {c};
  }
  final url = v.entry.streamUrl.trim();
  if (url.toLowerCase().startsWith('plugin://')) {
    for (final part in Uri.decodeFull(url).toLowerCase().split('/')) {
      if (_broadcasters[part] case final c?) return {c};
    }
  }
  final prefix = RegExp(r'^\W*([A-Za-z]{2})\s*[:|\]]').firstMatch(v.title)?[1];
  if (_code(prefix ?? '') case final c?) return {c};
  for (final text in [v.entry.group ?? '', v.title]) {
    final found = _named(text);
    if (found.length == 1) return found;
  }
  final host = Uri.tryParse(url)?.host ?? '';
  if (host.contains(RegExp('[a-z]'))) {
    final c = _code(host.split('.').last);
    if (c != null && !_doubtfulDomains.contains(c)) return {c};
  }
  return const {};
}

/// Which country a VPN is from, from its name and server (`ch305.esempio.com`,
/// `it-mil.esempio.com`). It is a guess: the user can correct it.
String? countryOfVpn(String name, String endpoint) {
  final short = RegExp(r'^([a-z]{2})(?=\d|[-_. ]|$)', caseSensitive: false);
  for (final text in [endpoint, name]) {
    if (_code(short.firstMatch(text.trim())?[1] ?? '') case final c?) return c;
  }
  final found = _named('$name $endpoint');
  return found.length == 1 ? found.first : null;
}
