// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';

import 'filter.dart';
import 'model.dart';
import 'source_rules.dart';

import 'package:storage_core/language.dart';

/// All the user's choices about a source: what to import, hidden entries and
/// automatic rules. It is what the version history saves and restores, and what
/// gets exported.
class SourceChoices {
  const SourceChoices({
    this.filter = SourceFilter.none,
    this.rules = const [],
    this.epgLinks = const {},
  });

  final SourceFilter filter;
  final List<SourceRule> rules;

  /// Matches to the EPG guide chosen by hand (entry → channel id).
  final Map<VariantKey, String> epgLinks;

  bool get isEmpty => filter.isEmpty && rules.isEmpty && epgLinks.isEmpty;

  /// Export format (to recognise it when importing).
  static const format = 'palinsestra-regole';
  static const version = 1;

  Map<String, Object?> toJson() => {
    'format': format,
    'version': version,
    'filter': filter.toJson(),
    'rules': [for (final r in rules) r.toJson()],
    if (epgLinks.isNotEmpty)
      'epg': [
        for (final MapEntry(key: k, value: id) in epgLinks.entries)
          [k.title, k.ordinal, id],
      ],
  };

  String encode() => const JsonEncoder.withIndent('  ').convert(toJson());

  /// From [toJson] (or from the exported text), for source [sourceId]. Throws
  /// [FormatException] if the text is not a valid export.
  factory SourceChoices.fromJson(String sourceId, Object? j) {
    if (j is! Map || j['format'] != format) {
      throw FormatException(
        tr('These are not Palinsestra rules', 'Non sono regole di Palinsestra'),
      );
    }
    if ((j['version'] as num? ?? 0) > version) {
      throw FormatException(
        tr('Rules from a newer version', 'Regole di una versione più recente'),
      );
    }
    final f = j['filter'];
    return SourceChoices(
      filter: f is Map
          ? SourceFilter.fromJson(sourceId, f.cast<String, Object?>())
          : SourceFilter.none,
      rules: [
        for (final r in j['rules'] as List? ?? const [])
          ?SourceRule.fromJson(r),
      ],
      epgLinks: {
        for (final e in j['epg'] as List? ?? const [])
          if (e case [final String t, final int o, final String id])
            VariantKey(sourceId, t, o): id,
      },
    );
  }

  factory SourceChoices.decode(String sourceId, String text) {
    try {
      return SourceChoices.fromJson(sourceId, jsonDecode(text));
    } on FormatException {
      rethrow;
    } catch (_) {
      throw FormatException(
        tr('These are not Palinsestra rules', 'Non sono regole di Palinsestra'),
      );
    }
  }

  @override
  bool operator ==(Object other) =>
      other is SourceChoices &&
      other.filter == filter &&
      _listEq(other.rules, rules) &&
      _mapEq(other.epgLinks, epgLinks);

  @override
  int get hashCode =>
      Object.hash(filter, Object.hashAll(rules), epgLinks.length);

  static bool _mapEq(Map<Object?, Object?> a, Map<Object?, Object?> b) =>
      a.length == b.length &&
      a.entries.every((e) => b.containsKey(e.key) && b[e.key] == e.value);

  static bool _listEq(List<Object?> a, List<Object?> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
