// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:storage_core/language.dart';

/// Kind of track that can be chosen while watching.
enum TrackKind { video, audio, subtitle }

/// Audio or subtitle track of the stream being played.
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

  /// The engine's identifier (for mpv: the track number).
  final String id;
  final String? title;

  /// ISO 639 code (`ita`, `en`, …) when the stream declares it.
  final String? language;
  final String? codec;

  /// For video only: quality declared by the stream.
  final int? height;
  final int? bitrate;
  final bool selected;

  /// Name of a video quality: "1080p · 6.0 Mbit/s".
  String qualityLabel(int index) {
    final parts = [
      if (height case final h? when h > 0) '${h}p',
      if (bitrate case final b? when b > 0)
        tr(
          '${(b / 1e6).toStringAsFixed(1)} Mbit/s',
          '${(b / 1e6).toStringAsFixed(1).replaceAll('.', ',')} Mbit/s',
        ),
    ];
    return parts.isEmpty
        ? tr('Quality ${index + 1}', 'Qualità ${index + 1}')
        : parts.join(' · ');
  }

  /// Name to show: full language name, title and codec when available.
  String label(int index) {
    final lang = languageName(language);
    final parts = [
      ?lang,
      if (title case final t? when t.isNotEmpty && t != lang) t,
    ];
    final name = parts.isEmpty
        ? tr('Track ${index + 1}', 'Traccia ${index + 1}')
        : parts.join(' · ');
    return codec == null ? name : '$name ($codec)';
  }
}

/// Most common languages in streams, by name (ISO 639-1 and 639-2, including
/// bibliographic variants such as `ger`/`fre`). The others keep their code.
const _languages = {
  'it': ('Italian', 'Italiano'),
  'ita': ('Italian', 'Italiano'),
  'en': ('English', 'Inglese'),
  'eng': ('English', 'Inglese'),
  'de': ('German', 'Tedesco'),
  'deu': ('German', 'Tedesco'),
  'ger': ('German', 'Tedesco'),
  'fr': ('French', 'Francese'),
  'fra': ('French', 'Francese'),
  'fre': ('French', 'Francese'),
  'es': ('Spanish', 'Spagnolo'),
  'spa': ('Spanish', 'Spagnolo'),
  'pt': ('Portuguese', 'Portoghese'),
  'por': ('Portuguese', 'Portoghese'),
  'nl': ('Dutch', 'Olandese'),
  'nld': ('Dutch', 'Olandese'),
  'dut': ('Dutch', 'Olandese'),
  'ru': ('Russian', 'Russo'),
  'rus': ('Russian', 'Russo'),
  'pl': ('Polish', 'Polacco'),
  'pol': ('Polish', 'Polacco'),
  'ro': ('Romanian', 'Rumeno'),
  'ron': ('Romanian', 'Rumeno'),
  'rum': ('Romanian', 'Rumeno'),
  'el': ('Greek', 'Greco'),
  'ell': ('Greek', 'Greco'),
  'gre': ('Greek', 'Greco'),
  'tr': ('Turkish', 'Turco'),
  'tur': ('Turkish', 'Turco'),
  'ar': ('Arabic', 'Arabo'),
  'ara': ('Arabic', 'Arabo'),
  'zh': ('Chinese', 'Cinese'),
  'zho': ('Chinese', 'Cinese'),
  'chi': ('Chinese', 'Cinese'),
  'ja': ('Japanese', 'Giapponese'),
  'jpn': ('Japanese', 'Giapponese'),
  'sl': ('Slovenian', 'Sloveno'),
  'slv': ('Slovenian', 'Sloveno'),
  'hr': ('Croatian', 'Croato'),
  'hrv': ('Croatian', 'Croato'),
  'sq': ('Albanian', 'Albanese'),
  'sqi': ('Albanian', 'Albanese'),
  'alb': ('Albanian', 'Albanese'),
  'de-ch': ('German (Switzerland)', 'Tedesco (Svizzera)'),
  'lld': ('Ladin', 'Ladino'),
  'fur': ('Friulian', 'Friulano'),
  'sc': ('Sardinian', 'Sardo'),
  'srd': ('Sardinian', 'Sardo'),
  'qaa': ('Original version', 'Versione originale'),
  'mul': ('Several languages', 'Più lingue'),
  'und': ('Not stated', 'Non indicata'),
};

/// Name of the language for [code] (case-insensitive), or the code as is if it
/// is not a common one; `null` if missing.
String? languageName(String? code) {
  if (code == null || code.trim().isEmpty) return null;
  final c = code.trim();
  final name = _languages[c.toLowerCase()];
  return name == null ? c : tr(name.$1, name.$2);
}

/// Languages offered as preferred in the settings: ISO 639-2 code (the one
/// saved) and 639-1, because streams use one or the other.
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

/// Codes to pass to the engine for the preferred language [code] (ISO 639-2),
/// including the variants streams use to declare it.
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

/// How to fit the picture to the available space.
enum VideoAspect {
  auto(('Automatic', 'Automatico')),
  wide(('16:9', '16:9')),
  classic(('4:3', '4:3')),
  fill(('Fill (crop)', 'Riempi (ritaglia)')),
  stretch(('Stretch (distort)', 'Allarga (deforma)'));

  const VideoAspect(this._label);
  final (String, String) _label;
  String get label => trPair(_label);
}
