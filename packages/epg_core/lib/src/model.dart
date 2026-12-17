// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

/// Testo XMLTV con lingua facoltativa (attributo `lang`).
final class EpgText {
  const EpgText(this.value, {this.lang});

  final String value;
  final String? lang;

  Map<String, Object?> toJson() => {'v': value, if (lang != null) 'l': lang};

  static EpgText fromJson(Map<String, Object?> json) =>
      EpgText(json['v'] as String, lang: json['l'] as String?);

  @override
  bool operator ==(Object other) =>
      other is EpgText && other.value == value && other.lang == lang;

  @override
  int get hashCode => Object.hash(value, lang);

  @override
  String toString() => lang == null ? value : '$value [$lang]';
}

/// Elemento emesso dal lettore XMLTV: un canale o un programma.
sealed class XmltvItem {
  const XmltvItem();
}

/// Elemento `<channel>`.
final class EpgChannel extends XmltvItem {
  const EpgChannel({
    required this.id,
    this.displayNames = const [],
    this.icons = const [],
    this.urls = const [],
    this.extra = const [],
  });

  /// Attributo `id`, a cui fanno riferimento i programmi e il `tvg-id` M3U.
  final String id;
  final List<EpgText> displayNames;

  /// Attributo `src` degli elementi `<icon>`.
  final List<String> icons;
  final List<String> urls;

  /// Elementi figli non interpretati, conservati come XML grezzo.
  final List<String> extra;

  @override
  String toString() => 'EpgChannel($id, $displayNames)';
}

/// Elemento `<programme>`. Gli orari sono sempre in UTC.
final class EpgProgramme extends XmltvItem {
  const EpgProgramme({
    required this.channelId,
    required this.start,
    this.stop,
    this.titles = const [],
    this.subTitles = const [],
    this.descriptions = const [],
    this.categories = const [],
    this.episodeNums = const [],
    this.icons = const [],
    this.ratings = const [],
    this.extra = const [],
  });

  final String channelId;
  final DateTime start;

  /// Può mancare nel file; l'archivio la ricava dal programma successivo.
  final DateTime? stop;
  final List<EpgText> titles;
  final List<EpgText> subTitles;
  final List<EpgText> descriptions;
  final List<EpgText> categories;

  /// `<episode-num>`: il valore va in [EpgText.value], il `system`
  /// (es. `xmltv_ns`, `onscreen`) in [EpgText.lang].
  final List<EpgText> episodeNums;
  final List<String> icons;

  /// `<rating>`: il `system` (es. `VCHIP`, `AGCOM`) in [EpgText.lang].
  final List<EpgText> ratings;

  /// Elementi figli non interpretati, conservati come XML grezzo.
  final List<String> extra;

  /// Primo titolo disponibile (o stringa vuota).
  String get title => titles.isEmpty ? '' : titles.first.value;

  @override
  String toString() => 'EpgProgramme($channelId, $start, $title)';
}
