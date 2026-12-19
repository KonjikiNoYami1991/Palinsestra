// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:m3u_core/m3u_core.dart';

/// Cosa fa una regola automatica.
enum RuleAction {
  /// Nasconde le voci il cui gruppo corrisponde.
  hideGroup,

  /// Nasconde le voci il cui nome corrisponde.
  hideChannel,

  /// Rinomina il gruppo (es. `ITA | SPORT` → `Sport`).
  renameGroup,

  /// Sposta le voci il cui nome corrisponde nel gruppo indicato.
  moveChannel;

  /// La regola guarda il gruppo (altrimenti il nome del canale).
  bool get onGroup => this == hideGroup || this == renameGroup;

  /// La regola ha bisogno di una destinazione.
  bool get needsTarget => this == renameGroup || this == moveChannel;
}

/// Come il testo della regola si confronta (sempre senza maiuscole).
enum MatchMode { contains, equals, regex }

/// Regola automatica di una sorgente: si riapplica a ogni aggiornamento,
/// **sopra** la playlist originale (che non viene mai modificata).
class SourceRule {
  const SourceRule({
    required this.action,
    required this.pattern,
    this.mode = MatchMode.contains,
    this.target = '',
    this.enabled = true,
  });

  final RuleAction action;
  final String pattern;
  final MatchMode mode;

  /// Nuovo nome del gruppo ([RuleAction.renameGroup]) o gruppo di
  /// destinazione ([RuleAction.moveChannel]); vuoto = nessun gruppo.
  final String target;
  final bool enabled;

  /// Espressione non valida o testo vuoto: la regola non fa nulla.
  bool get isValid {
    if (pattern.trim().isEmpty) return false;
    if (mode != MatchMode.regex) return true;
    try {
      RegExp(pattern);
      return true;
    } on FormatException {
      return false;
    }
  }

  bool matches(String? text) {
    if (!enabled || text == null || !isValid) return false;
    final t = text.toLowerCase().trim();
    final p = pattern.toLowerCase().trim();
    return switch (mode) {
      MatchMode.contains => t.contains(p),
      MatchMode.equals => t == p,
      MatchMode.regex => RegExp(pattern, caseSensitive: false).hasMatch(text),
    };
  }

  SourceRule copyWith({
    RuleAction? action,
    String? pattern,
    MatchMode? mode,
    String? target,
    bool? enabled,
  }) => SourceRule(
    action: action ?? this.action,
    pattern: pattern ?? this.pattern,
    mode: mode ?? this.mode,
    target: target ?? this.target,
    enabled: enabled ?? this.enabled,
  );

  Map<String, Object?> toJson() => {
    'action': action.name,
    'pattern': pattern,
    'mode': mode.name,
    if (target.isNotEmpty) 'target': target,
    if (!enabled) 'enabled': false,
  };

  /// `null` se il JSON non descrive una regola riconosciuta.
  static SourceRule? fromJson(Object? j) {
    if (j is! Map) return null;
    final action = RuleAction.values.asNameMap()[j['action']];
    final pattern = j['pattern'];
    if (action == null || pattern is! String) return null;
    return SourceRule(
      action: action,
      pattern: pattern,
      mode: MatchMode.values.asNameMap()[j['mode']] ?? MatchMode.contains,
      target: j['target'] is String ? j['target'] as String : '',
      enabled: j['enabled'] != false,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SourceRule &&
      other.action == action &&
      other.pattern == pattern &&
      other.mode == mode &&
      other.target == target &&
      other.enabled == enabled;

  @override
  int get hashCode => Object.hash(action, pattern, mode, target, enabled);

  @override
  String toString() => 'SourceRule(${action.name} "$pattern" → "$target")';
}

/// Risultato delle regole su una voce: nascosta, oppure il gruppo da usare.
typedef RuleOutcome = ({bool hidden, String? group});

/// Applica [rules] in ordine alla voce [entry]: ogni regola vede il gruppo
/// lasciato dalle precedenti.
RuleOutcome applyRules(List<SourceRule> rules, M3uEntry entry) {
  var group = entry.group;
  for (final r in rules) {
    final hit = r.matches(r.action.onGroup ? group : entry.title);
    if (!hit) continue;
    switch (r.action) {
      case RuleAction.hideGroup:
      case RuleAction.hideChannel:
        return (hidden: true, group: group);
      case RuleAction.renameGroup:
      case RuleAction.moveChannel:
        group = r.target.trim().isEmpty ? null : r.target.trim();
    }
  }
  return (hidden: false, group: group);
}
