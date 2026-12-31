// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors
/// Language of the texts for the user: Italian or English.
///
/// Every text is written once, in both languages, where it is used:
/// `tr('Open', 'Apri')`. The language is the system's; whoever answers other people
/// (the server) sets it for each request with [withLanguage].
library;

import 'dart:async';
import 'dart:io';

/// Forces the language (`it` or `en`), whatever the system says.
const envLanguage = 'PALINSESTRA_LANG';

const _zoneKey = #palinsestraLanguage;

/// Language of this process, `it` or `en`; it can be changed (the app follows
/// the system while it is open).
String systemLanguage = detectLanguage(
  Platform.environment,
  Platform.localeName,
  timeZone: _timeZone,
);

/// Language of the texts here and now.
String get language => Zone.current[_zoneKey] as String? ?? systemLanguage;

bool get isItalian => language == 'it';

/// The text in the current language.
String tr(String en, String it) => isItalian ? it : en;

/// Like [tr], for constants (enums) that hold both languages.
String trPair((String, String) texts) => tr(texts.$1, texts.$2);

/// Runs [body] with the texts in [language] (`null` = the current one).
T withLanguage<T>(String? language, T Function() body) => language == null
    ? body()
    : runZoned(body, zoneValues: {_zoneKey: language});

/// `it` if [locale] (`it_IT.UTF-8`, `it-CH`) is Italian, otherwise `en`.
String languageOf(String locale) =>
    RegExp(r'^it(?![a-z])', caseSensitive: false).hasMatch(locale.trim())
    ? 'it'
    : 'en';

/// First choice between Italian and English in an `Accept-Language` header;
/// `null` if there is no header.
String? acceptedLanguage(String? header) {
  if (header == null || header.trim().isEmpty) return null;
  String? best;
  var top = 0.0;
  for (final part in header.split(',')) {
    final bits = part.split(';');
    final code = bits.first.trim().toLowerCase();
    if (!RegExp(r'^(it|en)(?![a-z])').hasMatch(code)) continue;
    final q = bits
        .skip(1)
        .map((b) => b.trim())
        .where((b) => b.startsWith('q='));
    final weight = q.isEmpty ? 1.0 : double.tryParse(q.first.substring(2)) ?? 0;
    if (weight > top) {
      top = weight;
      best = code.substring(0, 2);
    }
  }
  return best ?? 'en';
}

/// Services and containers often have no language (`C`, `POSIX`): there the
/// time zone of Italy stands for Italian.
String detectLanguage(
  Map<String, String> environment,
  String locale, {
  String? Function()? timeZone,
}) {
  final forced = environment[envLanguage]?.trim() ?? '';
  if (forced.isNotEmpty) return languageOf(forced);
  if (!RegExp(
    r'^(c|posix)?([._].*)?$',
    caseSensitive: false,
  ).hasMatch(locale)) {
    return languageOf(locale);
  }
  return (environment['TZ'] ?? timeZone?.call() ?? '').contains('Europe/Rome')
      ? 'it'
      : 'en';
}

String? _timeZone() {
  if (Platform.isWindows) return null;
  try {
    final link = Link('/etc/localtime');
    if (link.existsSync()) return link.targetSync();
    final file = File('/etc/timezone');
    if (file.existsSync()) return file.readAsStringSync();
  } on FileSystemException {
    // No clue: English.
  }
  return null;
}
