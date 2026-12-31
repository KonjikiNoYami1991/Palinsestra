// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

/// XMLTV text with optional language (`lang` attribute).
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

/// Element emitted by the XMLTV reader: a channel or a programme.
sealed class XmltvItem {
  const XmltvItem();
}

/// `<channel>` element.
final class EpgChannel extends XmltvItem {
  const EpgChannel({
    required this.id,
    this.displayNames = const [],
    this.icons = const [],
    this.urls = const [],
    this.extra = const [],
  });

  /// `id` attribute, which the programmes and the M3U `tvg-id` refer to.
  final String id;
  final List<EpgText> displayNames;

  /// `src` attribute of the `<icon>` elements.
  final List<String> icons;
  final List<String> urls;

  /// Child elements not interpreted, kept as raw XML.
  final List<String> extra;

  @override
  String toString() => 'EpgChannel($id, $displayNames)';
}

/// `<programme>` element. Times are always in UTC.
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

  /// It may be missing in the file; the database derives it from the next
  /// programme.
  final DateTime? stop;
  final List<EpgText> titles;
  final List<EpgText> subTitles;
  final List<EpgText> descriptions;
  final List<EpgText> categories;

  /// `<episode-num>`: the value goes in [EpgText.value], the `system` (e.g.
  /// `xmltv_ns`, `onscreen`) in [EpgText.lang].
  final List<EpgText> episodeNums;
  final List<String> icons;

  /// `<rating>`: the `system` (e.g. `VCHIP`, `AGCOM`) in [EpgText.lang].
  final List<EpgText> ratings;

  /// Child elements not interpreted, kept as raw XML.
  final List<String> extra;

  /// First available title (or empty string).
  String get title => titles.isEmpty ? '' : titles.first.value;

  @override
  String toString() => 'EpgProgramme($channelId, $start, $title)';
}
