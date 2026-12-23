// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

/// Tipo di traccia sceglibile durante la visione.
enum TrackKind { video, audio, subtitle }

/// Traccia audio o sottotitoli del flusso in riproduzione.
class MediaTrack {
  const MediaTrack({
    required this.kind,
    required this.id,
    this.title,
    this.language,
    this.codec,
    this.height,
    this.bitrate,
    this.selected = false,
  });

  final TrackKind kind;

  /// Identificativo del motore (per mpv: il numero della traccia).
  final String id;
  final String? title;

  /// Codice ISO 639 (`ita`, `en`, …) quando il flusso lo dichiara.
  final String? language;
  final String? codec;

  /// Solo per il video: qualità dichiarata dal flusso.
  final int? height;
  final int? bitrate;
  final bool selected;

  /// Nome di una qualità video: "1080p · 6,0 Mbit/s".
  String qualityLabel(int index) {
    final parts = [
      if (height case final h? when h > 0) '${h}p',
      if (bitrate case final b? when b > 0)
        '${(b / 1e6).toStringAsFixed(1).replaceAll('.', ',')} Mbit/s',
    ];
    return parts.isEmpty ? 'Qualità ${index + 1}' : parts.join(' · ');
  }

  /// Nome da mostrare: lingua per esteso, titolo e codec quando ci sono.
  String label(int index) {
    final lang = languageName(language);
    final parts = [
      ?lang,
      if (title case final t? when t.isNotEmpty && t != lang) t,
    ];
    final name = parts.isEmpty ? 'Traccia ${index + 1}' : parts.join(' · ');
    return codec == null ? name : '$name ($codec)';
  }
}

/// Lingue più comuni nei flussi, per nome (ISO 639-1 e 639-2, anche le
/// varianti bibliografiche come `ger`/`fre`). Le altre restano col codice.
const _languages = {
  'it': 'Italiano',
  'ita': 'Italiano',
  'en': 'Inglese',
  'eng': 'Inglese',
  'de': 'Tedesco',
  'deu': 'Tedesco',
  'ger': 'Tedesco',
  'fr': 'Francese',
  'fra': 'Francese',
  'fre': 'Francese',
  'es': 'Spagnolo',
  'spa': 'Spagnolo',
  'pt': 'Portoghese',
  'por': 'Portoghese',
  'nl': 'Olandese',
  'nld': 'Olandese',
  'dut': 'Olandese',
  'ru': 'Russo',
  'rus': 'Russo',
  'pl': 'Polacco',
  'pol': 'Polacco',
  'ro': 'Rumeno',
  'ron': 'Rumeno',
  'rum': 'Rumeno',
  'el': 'Greco',
  'ell': 'Greco',
  'gre': 'Greco',
  'tr': 'Turco',
  'tur': 'Turco',
  'ar': 'Arabo',
  'ara': 'Arabo',
  'zh': 'Cinese',
  'zho': 'Cinese',
  'chi': 'Cinese',
  'ja': 'Giapponese',
  'jpn': 'Giapponese',
  'sl': 'Sloveno',
  'slv': 'Sloveno',
  'hr': 'Croato',
  'hrv': 'Croato',
  'sq': 'Albanese',
  'sqi': 'Albanese',
  'alb': 'Albanese',
  'de-ch': 'Tedesco (Svizzera)',
  'lld': 'Ladino',
  'fur': 'Friulano',
  'sc': 'Sardo',
  'srd': 'Sardo',
  'qaa': 'Versione originale',
  'mul': 'Più lingue',
  'und': 'Non indicata',
};

/// Nome della lingua per [code] (maiuscole indifferenti), o il codice così
/// com'è se non è tra le comuni; `null` se manca.
String? languageName(String? code) {
  if (code == null || code.trim().isEmpty) return null;
  final c = code.trim();
  return _languages[c.toLowerCase()] ?? c;
}

/// Lingue proposte come preferite nelle impostazioni: codice ISO 639-2
/// (quello salvato) e 639-1, perché i flussi usano l'uno o l'altro.
const preferableLanguages = [
  ('ita', 'it'),
  ('eng', 'en'),
  ('deu', 'de'),
  ('fra', 'fr'),
  ('spa', 'es'),
  ('por', 'pt'),
  ('nld', 'nl'),
  ('slv', 'sl'),
];

/// Codici da passare al motore per la lingua preferita [code] (ISO 639-2),
/// comprese le varianti con cui i flussi la dichiarano.
List<String> languageCodes(String? code) {
  if (code == null) return const [];
  final pair = preferableLanguages.where((p) => p.$1 == code).firstOrNull;
  return [
    code,
    ?pair?.$2,
    ...switch (code) {
      'deu' => const ['ger'],
      'fra' => const ['fre'],
      'nld' => const ['dut'],
      _ => const <String>[],
    },
  ];
}

/// Come adattare l'immagine allo spazio disponibile.
enum VideoAspect {
  auto('Automatico'),
  wide('16:9'),
  classic('4:3'),
  fill('Riempi (ritaglia)'),
  stretch('Allarga (deforma)');

  const VideoAspect(this.label);
  final String label;
}
