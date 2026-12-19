// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';

import 'filter.dart';
import 'model.dart';
import 'source_rules.dart';

/// Tutte le scelte dell'utente su una sorgente: cosa importare, voci
/// nascoste e regole automatiche. È ciò che la cronologia delle scelte
/// salva e ripristina, e ciò che si esporta.
class SourceChoices {
  const SourceChoices({
    this.filter = SourceFilter.none,
    this.rules = const [],
    this.epgLinks = const {},
  });

  final SourceFilter filter;
  final List<SourceRule> rules;

  /// Abbinamenti alla guida EPG scelti a mano (voce → id del canale).
  final Map<VariantKey, String> epgLinks;

  bool get isEmpty => filter.isEmpty && rules.isEmpty && epgLinks.isEmpty;

  /// Formato dell'esportazione (per riconoscerla all'importazione).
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

  /// Da [toJson] (o dal testo esportato), per la sorgente [sourceId].
  /// Lancia [FormatException] se il testo non è un'esportazione valida.
  factory SourceChoices.fromJson(String sourceId, Object? j) {
    if (j is! Map || j['format'] != format) {
      throw const FormatException('Non sono regole di Palinsestra');
    }
    if ((j['version'] as num? ?? 0) > version) {
      throw const FormatException('Regole di una versione più recente');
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
      throw const FormatException('Non sono regole di Palinsestra');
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

/// Una versione salvata delle scelte ("com'era ieri").
class ChoiceSnapshot {
  const ChoiceSnapshot(
    this.id,
    this.sourceId,
    this.at,
    this.label,
    this.choices,
  );

  final int id;
  final String sourceId;
  final DateTime at;

  /// Cosa stava per cambiare quando è stata salvata.
  final String label;
  final SourceChoices choices;
}
