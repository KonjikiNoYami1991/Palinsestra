// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'model.dart';

/// Paesi riconosciuti: codice ISO in minuscolo → nomi in minuscolo, il primo
/// in italiano.
const _countries = {
  'al': ['albania', 'shqiperia'],
  'at': ['austria', 'osterreich'],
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
  'se': ['svezia', 'sweden', 'sverige'],
  'si': ['slovenia'],
  'sk': ['slovacchia', 'slovakia'],
  'sm': ['san marino'],
  'tr': ['turchia', 'turkey', 'turkiye'],
  'ua': ['ucraina', 'ukraine'],
  'us': ['stati uniti', 'united states', 'usa'],
};

/// Sigle che nei link non sono quasi mai il Paese (`.is`, `.in`…).
const _doubtfulDomains = {'in', 'is', 'md', 'sm'};

/// Broadcaster dei link WorldLiveTV, che non portano altri indizi.
const _broadcasters = {'rai': 'it', 'mediaset': 'it', 'la7': 'it', 'rsi': 'ch'};

/// Codici dei Paesi che l'app conosce.
Iterable<String> get knownCountries => _countries.keys;

/// Nome in italiano, per l'interfaccia.
String countryName(String code) =>
    (_countries[code]?.first ?? code.toUpperCase())
        .split(' ')
        .map((w) => w[0].toUpperCase() + w.substring(1))
        .join(' ');

String? _code(String text) {
  final t = text.trim().toLowerCase();
  final c = t == 'uk' ? 'gb' : t;
  return _countries.containsKey(c) ? c : null;
}

/// Paesi nominati per intero in [text].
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

/// Di che Paese è un canale, dagli indizi della playlist: `tvg-country`, la
/// fine del `tvg-id` (`Rai1.it`), il broadcaster WorldLiveTV, una sigla
/// davanti al nome (`IT: Rai 1`), il gruppo e infine il dominio. Vuoto = non
/// si sa.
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

/// Di che Paese è una VPN, dal nome e dal server (`ch305.esempio.com`,
/// `it-mil.esempio.com`). È un'ipotesi: l'utente la può correggere.
String? countryOfVpn(String name, String endpoint) {
  final short = RegExp(r'^([a-z]{2})(?=\d|[-_. ]|$)', caseSensitive: false);
  for (final text in [endpoint, name]) {
    if (_code(short.firstMatch(text.trim())?[1] ?? '') case final c?) return c;
  }
  final found = _named('$name $endpoint');
  return found.length == 1 ? found.first : null;
}
