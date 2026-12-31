// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:m3u_core/m3u_core.dart';

/// What an automatic rule does.
enum RuleAction {
  /// Hides the entries whose group matches.
  hideGroup,

  /// Hides the entries whose name matches.
  hideChannel,

  /// Renames the group (e.g. `ITA | SPORT` → `Sport`).
  renameGroup,

  /// Moves the entries whose name matches to the given group.
  moveChannel;

  /// The rule looks at the group (otherwise at the channel's name).
  bool get onGroup => this == hideGroup || this == renameGroup;

  /// The rule needs a destination.
  bool get needsTarget => this == renameGroup || this == moveChannel;
}

/// How the rule's text is compared (always ignoring case).
enum MatchMode { contains, equals, regex }

/// Automatic rule of a source: it is reapplied at every update,
/// **on top of** the original playlist (which is never modified).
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

  /// New name of the group ([RuleAction.renameGroup]) or destination group
  /// ([RuleAction.moveChannel]); empty = no group.
  final String target;
  final bool enabled;

  /// Invalid expression or empty text: the rule does nothing.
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

  /// `null` if the JSON does not describe a known rule.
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

/// Result of the rules on an entry: hidden, or the group to use.
typedef RuleOutcome = ({bool hidden, String? group});

/// Applies [rules] in order to entry [entry]: each rule sees the group left by
/// the previous ones.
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
