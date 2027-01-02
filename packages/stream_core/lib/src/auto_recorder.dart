// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:epg_core/epg_core.dart';
import 'package:library_core/library_core.dart';
import 'package:storage_core/storage_core.dart';
import 'package:storage_core/language.dart';

import 'outputs.dart';
import 'recorder.dart';

/// Where a filter of a rule looks.
enum FilterField { any, title, subtitle, description }

/// What to do with an episode that is aired again.
enum Repeats {
  /// Once only, even on another channel.
  skip,

  /// Once for each channel.
  perChannel,

  /// Every airing.
  all,
}

/// One more condition of a rule: plain text, capitals and accents ignored.
final class RuleFilter {
  const RuleFilter(this.text, [this.field = FilterField.any]);

  factory RuleFilter.fromJson(Object? j) {
    if (j is! Map<String, Object?> || j['text'] is! String) {
      throw FormatException(
        tr('filters: invalid value', 'filtri: valore non valido'),
      );
    }
    final text = (j['text']! as String).trim();
    final field = FilterField.values
        .where((f) => f.name == (j['where'] ?? FilterField.any.name))
        .firstOrNull;
    if (field == null ||
        ProgrammeQuery.fold(text).isEmpty ||
        text.length > 100) {
      throw FormatException(
        tr('filters: invalid value', 'filtri: valore non valido'),
      );
    }
    return RuleFilter(text, field);
  }

  final String text;
  final FilterField field;

  bool matches(EpgProgramme p) {
    final wanted = ProgrammeQuery.fold(text);
    bool has(List<EpgText> all) =>
        all.any((t) => ProgrammeQuery.fold(t.value).contains(wanted));
    return switch (field) {
      FilterField.title => has(p.titles),
      FilterField.subtitle => has(p.subTitles),
      FilterField.description => has(p.descriptions),
      FilterField.any =>
        has(p.titles) || has(p.subTitles) || has(p.descriptions),
    };
  }

  Map<String, Object?> toJson() => {'where': field.name, 'text': text};
}

/// Automatic recording rule: what to look for in the guide.
///
/// Every field added after the first version is optional, so the rules
/// already saved are read as they were.
final class RecordRule {
  const RecordRule({
    required this.id,
    required this.text,
    this.label,
    this.match = TitleMatch.contains,
    this.caseSensitive = false,
    this.everywhere = false,
    this.channelIds = const [],
    this.channelNames = const [],
    this.groups = const [],
    this.groupKeys = const {},
    this.days = const {},
    this.fromMinute,
    this.toMinute,
    this.fromDate,
    this.toDate,
    this.minMinutes = 0,
    this.maxMinutes = 0,
    this.include = const [],
    this.exclude = const [],
    this.repeats = Repeats.skip,
    this.before,
    this.after,
    this.folder,
    this.fileName,
    this.keep = 0,
    this.limit = 0,
    this.priority = 1,
    this.enabled = true,
    this.owner,
    this.withoutPin = false,
  });

  /// Reads a rule; throws [FormatException] with a message to show.
  factory RecordRule.fromJson(Map<String, Object?> j, {String? id}) {
    T? of<T>(String key) {
      final v = j[key];
      return v == null || v is T
          ? v as T?
          : throw FormatException(
              tr('$key: invalid value', '$key: valore non valido'),
            );
    }

    T named<T extends Enum>(String key, List<T> values, T standard) =>
        values.where((m) => m.name == (j[key] ?? standard.name)).firstOrNull ??
        (throw FormatException(tr('$key: not valid', '$key: non valido')));

    final text = (of<String>('text') ?? '').trim();
    final match = named('match', TitleMatch.values, TitleMatch.contains);
    final caseSensitive = of<bool>('caseSensitive') ?? false;
    if (text.isEmpty || text.length > 200) {
      throw FormatException(
        tr(
          'text: a title to look for is needed',
          'text: serve un titolo da cercare',
        ),
      );
    }
    if (match == TitleMatch.regex) {
      try {
        SafePattern.parse(text, caseSensitive: caseSensitive);
      } on FormatException catch (e) {
        throw FormatException('text: ${e.message}');
      }
    } else if (ProgrammeQuery(text).isEmpty) {
      throw FormatException(
        tr(
          'text: a title to look for is needed',
          'text: serve un titolo da cercare',
        ),
      );
    }
    final days = {...?of<List<Object?>>('days')};
    if (days.any((d) => d is! int || d < 1 || d > 7)) {
      throw FormatException(
        tr(
          'days: from 1 (Monday) to 7 (Sunday)',
          'days: da 1 (lunedì) a 7 (domenica)',
        ),
      );
    }
    int? within(String key, int lo, int hi) {
      final m = of<int>(key);
      return m == null || (m >= lo && m <= hi)
          ? m
          : throw FormatException(
              tr('$key: between $lo and $hi', '$key: tra $lo e $hi'),
            );
    }

    String? date(String key) {
      final d = of<String>(key)?.trim() ?? '';
      if (d.isEmpty) return null;
      return RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(d) &&
              DateTime.tryParse(d) != null
          ? d
          : throw FormatException(
              tr(
                '$key: invalid date (YYYY-MM-DD)',
                '$key: data non valida (AAAA-MM-GG)',
              ),
            );
    }

    List<String> texts(String key, {int max = 200}) {
      final all = of<List<Object?>>(key) ?? const [];
      if (all.length > max || all.any((x) => x is! String || x.length > 300)) {
        throw FormatException(
          tr('$key: invalid value', '$key: valore non valido'),
        );
      }
      return all.cast<String>();
    }

    final groups = of<List<Object?>>('groups') ?? const [];
    if (groups.length > 200 ||
        groups.any(
          (g) => g is! List<Object?> || g.isEmpty || g.any((x) => x is! String),
        )) {
      throw FormatException(
        tr('groups: invalid value', 'groups: valore non valido'),
      );
    }
    List<RuleFilter> filters(String key) {
      final all = of<List<Object?>>(key) ?? const [];
      if (all.length > 20) {
        throw FormatException(tr('$key: at most 20', '$key: al massimo 20'));
      }
      return all.map(RuleFilter.fromJson).toList();
    }

    // Before groups and several channels there was one `channelId`.
    final old = of<String>('channelId');
    final ids = j['channelIds'] == null ? [?old] : texts('channelIds');
    final names = j['channelNames'] == null
        ? [if (old != null) ?of<String>('channel')]
        : texts('channelNames');
    final fileName = of<String>('fileName')?.trim() ?? '';
    if (fileName.length > 120) {
      throw FormatException(tr('fileName: too long', 'fileName: troppo lungo'));
    }
    final label = of<String>('label')?.trim() ?? '';
    if (label.length > 100) {
      throw FormatException(tr('label: too long', 'label: troppo lungo'));
    }
    return RecordRule(
      id: id ?? of<String>('id') ?? newId(),
      text: text,
      label: label.isEmpty ? null : label,
      match: match,
      caseSensitive: caseSensitive,
      everywhere: of<bool>('everywhere') ?? false,
      channelIds: ids,
      channelNames: names,
      groups: [for (final g in groups) (g! as List<Object?>).cast<String>()],
      groupKeys: {
        for (final MapEntry(:key, :value)
            in (of<Map<String, Object?>>('groupKeys') ?? const {}).entries)
          if (value is List<Object?>) key: value.whereType<String>().toSet(),
      },
      days: days.cast<int>(),
      fromMinute: within('fromMinute', 0, 24 * 60 - 1),
      toMinute: within('toMinute', 0, 24 * 60 - 1),
      fromDate: date('fromDate'),
      toDate: date('toDate'),
      minMinutes: within('minMinutes', 0, 24 * 60) ?? 0,
      maxMinutes: within('maxMinutes', 0, 24 * 60) ?? 0,
      include: filters('include'),
      exclude: filters('exclude'),
      repeats: named('repeats', Repeats.values, Repeats.skip),
      before: within('before', 0, 120),
      after: within('after', 0, 240),
      folder: recordingSubfolder(of<String>('folder')),
      fileName: fileName.isEmpty ? null : fileName,
      keep: within('keep', 0, 1000) ?? 0,
      limit: within('limit', 0, 10000) ?? 0,
      priority: within('priority', 0, 2) ?? 1,
      enabled: of<bool>('enabled') ?? true,
      owner: of<String>('owner'),
      withoutPin: of<bool>('withoutPin') ?? false,
    );
  }

  static String newId() => '${DateTime.now().microsecondsSinceEpoch}';

  final String id;
  final String text;

  /// Name chosen for the rule (`null` = [text]).
  final String? label;
  final TitleMatch match;
  final bool caseSensitive;

  /// Also in subtitle and plot.
  final bool everywhere;

  /// Only these channels and [groups] (both empty = everywhere).
  /// [channelNames] are the names to show, in the same order.
  final List<String> channelIds;
  final List<String> channelNames;

  /// Paths of groups of the library: their channels, sub-groups included.
  final List<List<String>> groups;

  /// For each of [groups], by name, how to find it again if the playlists
  /// change: see [GroupDirectory].
  final Map<String, Set<String>> groupKeys;

  /// Start days, from 1 (Monday) to 7; empty = all.
  final Set<int> days;

  /// Start time span, in minutes from local midnight. If the end comes
  /// before the beginning, the span crosses midnight.
  final int? fromMinute;
  final int? toMinute;

  /// Local dates (`AAAA-MM-GG`, inclusive) outside which nothing is
  /// recorded.
  final String? fromDate;
  final String? toDate;

  /// Length of the programme, in minutes (0 = any).
  final int minMinutes;
  final int maxMinutes;

  /// At least one of [include] (if any) and none of [exclude].
  final List<RuleFilter> include;
  final List<RuleFilter> exclude;
  final Repeats repeats;

  /// Margins in minutes (`null` = the general ones).
  final int? before;
  final int? after;

  /// Folder inside the recordings folder, already made of valid names.
  final String? folder;

  /// File name template, see `recordingBaseName` (`null` = the standard).
  final String? fileName;

  /// Finished recordings to keep: the oldest are deleted (0 = all).
  final int keep;

  /// Recordings after which the rule stops (0 = never).
  final int limit;

  /// Who wins when the provider has no connections left: 0 low, 1 normal,
  /// 2 high.
  final int priority;
  final bool enabled;

  /// User of the server who made it (`null` = who sees everything), see
  /// [Recording.owner]. Decided by the server, never by who writes the rule.
  final String? owner;

  /// Made without the PIN of parental control: what is blocked stays out. Decided
  /// by the server too.
  final bool withoutPin;

  String get name => label ?? text;

  /// The single channel of the rule, as before groups existed.
  String? get channelId =>
      channelIds.length == 1 && groups.isEmpty ? channelIds.first : null;

  bool get everyChannel => channelIds.isEmpty && groups.isEmpty;

  /// Where it records, to show (`null` = every channel).
  String? get channel {
    if (everyChannel) return null;
    final all = [
      for (final (i, id) in channelIds.indexed)
        i < channelNames.length ? channelNames[i] : id,
      for (final g in groups) g.join(' › '),
    ];
    return all.length <= 3
        ? all.join(', ')
        : '${all.take(2).join(', ')} +${all.length - 2}';
  }

  bool wants(ServedChannel c) =>
      everyChannel ||
      channelIds.contains(c.id) ||
      groups.any(
        (g) =>
            g.length <= c.group.length &&
            [for (var i = 0; i < g.length; i++) g[i] == c.group[i]]
                .every((x) => x),
      );

  ProgrammeQuery get query => ProgrammeQuery(
    text,
    match: match,
    everywhere: everywhere,
    caseSensitive: caseSensitive,
  );

  bool acceptsStart(DateTime start) {
    final t = start.toLocal();
    if (days.isNotEmpty && !days.contains(t.weekday)) return false;
    final day =
        '${t.year.toString().padLeft(4, '0')}-'
        '${t.month.toString().padLeft(2, '0')}-'
        '${t.day.toString().padLeft(2, '0')}';
    if (fromDate != null && day.compareTo(fromDate!) < 0) return false;
    if (toDate != null && day.compareTo(toDate!) > 0) return false;
    final m = t.hour * 60 + t.minute;
    final from = fromMinute ?? 0, to = toMinute ?? 24 * 60 - 1;
    return from <= to ? m >= from && m <= to : m >= from || m <= to;
  }

  /// Everything but the search of the title: time, length and filters.
  bool accepts(EpgProgramme p, DateTime start, DateTime stop) {
    if (!acceptsStart(start)) return false;
    final length = stop.difference(start).inMinutes;
    if (minMinutes > 0 && length < minMinutes) return false;
    if (maxMinutes > 0 && length > maxMinutes) return false;
    if (include.isNotEmpty && !include.any((f) => f.matches(p))) return false;
    return !exclude.any((f) => f.matches(p));
  }

  RecordRule copyWith({bool? enabled}) =>
      RecordRule.fromJson({...toJson(), 'enabled': enabled ?? this.enabled});

  /// The same rule with its [groups] called as they are today.
  RecordRule followed(GroupDirectory directory) {
    if (groups.isEmpty) return this;
    final chosen = {
      for (final g in groups)
        GroupDirectory.nameOf(g):
            groupKeys[GroupDirectory.nameOf(g)] ?? const <String>{},
    };
    final now = directory.follow(chosen);
    if (jsonEncode(_plain(now)) == jsonEncode(_plain(groupKeys)) &&
        now.keys.every(chosen.containsKey)) {
      return this;
    }
    final paths = {for (final g in groups) GroupDirectory.nameOf(g): g};
    return RecordRule.fromJson({
      ...toJson(),
      'groups': [
        for (final name in now.keys)
          directory.pathOf(name) ?? paths[name] ?? [name],
      ],
      'groupKeys': _plain(now),
    });
  }

  static Map<String, List<String>> _plain(Map<String, Set<String>> keys) => {
    for (final MapEntry(:key, :value) in keys.entries)
      if (value.isNotEmpty) key: [...value],
  };

  Map<String, Object?> toJson() => {
    'id': id,
    'text': text,
    'label': ?label,
    'match': match.name,
    if (caseSensitive) 'caseSensitive': true,
    'everywhere': everywhere,
    if (!everyChannel) ...{
      'channelIds': channelIds,
      'channelNames': channelNames,
      if (groups.isNotEmpty) 'groups': groups,
      if (groupKeys.isNotEmpty) 'groupKeys': _plain(groupKeys),
    },
    // For the clients written before several channels: one id, one name.
    'channelId': ?channelId,
    'channel': ?channel,
    'days': days.toList()..sort(),
    'fromMinute': ?fromMinute,
    'toMinute': ?toMinute,
    'fromDate': ?fromDate,
    'toDate': ?toDate,
    if (minMinutes > 0) 'minMinutes': minMinutes,
    if (maxMinutes > 0) 'maxMinutes': maxMinutes,
    if (include.isNotEmpty) 'include': [for (final f in include) f.toJson()],
    if (exclude.isNotEmpty) 'exclude': [for (final f in exclude) f.toJson()],
    if (repeats != Repeats.skip) 'repeats': repeats.name,
    'before': ?before,
    'after': ?after,
    'folder': ?folder,
    'fileName': ?fileName,
    'keep': keep,
    if (limit > 0) 'limit': limit,
    if (priority != 1) 'priority': priority,
    'enabled': enabled,
    'owner': ?owner,
    if (withoutPin) 'withoutPin': true,
  };
}

/// How many connections the provider of a channel allows together, and a
/// name that tells providers apart. `null` = unknown.
typedef ProviderLimit = ({String provider, int max});

/// Asks Xtream Codes accounts, the only ones that declare it; once each.
final class XtreamLimits {
  final _known = <String, int?>{};

  Future<ProviderLimit?> call(ServedChannel c) async {
    final v = c.chosen ?? c.node.primary;
    final login = XtreamLogin.fromStream(v.entry.streamUrl);
    if (login == null || !XtreamLogin.isSource(v.source.location)) return null;
    final id = '${login.base.host}:${login.base.port}/${login.username}';
    if (!_known.containsKey(id)) {
      try {
        final account = await NetworkOptions.via(
          v.route,
          () => login.check(timeout: const Duration(seconds: 4)),
        );
        _known[id] = account.maxConnections;
      } on Object {
        return null; // unknown for now: asked again at the next round
      }
    }
    final max = _known[id];
    return max == null || max < 1 ? null : (provider: id, max: max);
  }
}

/// Programme found by a rule or a search, with its channel.
typedef FoundProgramme = ({
  ServedChannel channel,
  EpgProgramme programme,
  DateTime start,
  DateTime stop,
});

/// Searches the guide and matches each programme to the first channel of the
/// library that airs it. Times take `tvg-shift` into account.
Future<List<FoundProgramme>> findProgrammes(
  Backend backend,
  ChannelIndex index,
  ProgrammeQuery query, {
  required DateTime from,
  required DateTime to,
  String? channelId,
  bool Function(ServedChannel channel)? where,
}) async {
  final byGuide = <String, ServedChannel>{};
  for (final c in index.channels) {
    if (channelId != null && c.id != channelId) continue;
    if (where != null && !where(c)) continue;
    if (c.node.primary.epgId case final id?) byGuide.putIfAbsent(id, () => c);
  }
  if (byGuide.isEmpty) return const [];
  // One more day on each side: tvg-shift moves the times.
  const slack = Duration(days: 1);
  final found = await backend.searchProgrammes(
    query,
    from.subtract(slack),
    to.add(slack),
    limit: 5000,
    // The guide may spell the ids in another way: with the library's ones the
    // programmes come back under those.
    guideIds: byGuide.keys.toSet(),
  );
  final out = <FoundProgramme>[];
  for (final p in found) {
    final c = byGuide[p.channelId.toLowerCase()];
    if (c == null) continue;
    final shift = parseTvgShift(c.node.primary.entry.attribute('tvg-shift'));
    final start = p.start.add(shift);
    final stop = (p.stop ?? p.start.add(EpgStore.fallbackDuration)).add(shift);
    if (stop.isAfter(from) && start.isBefore(to)) {
      out.add((channel: c, programme: p, start: start, stop: stop));
    }
  }
  return out;
}

/// Applies the rules to the guide and schedules the recordings.
///
/// An episode is recorded only once, even if it is repeated or if the recording
/// is later cancelled or deleted. If the guide moves it before the start, the
/// recording moves too.
final class AutoRecorder {
  AutoRecorder({
    required this.backend,
    required this.recorder,
    required this.index,
    required this.file,
    required this.log,
    this.horizon = const Duration(days: 7),
    this.every = const Duration(hours: 1),
    Future<ProviderLimit?> Function(ServedChannel channel)? connections,
    this.problemOf,
    this.sourceOf,
    DateTime Function()? clock,
  }) : _now = clock ?? DateTime.now,
       connections = connections ?? XtreamLimits().call;

  final Backend backend;
  final Recorder recorder;

  /// Current channels (`null` = library not ready yet).
  final ChannelIndex? Function() index;
  final File file;
  final void Function(String message) log;

  /// How far ahead to schedule.
  final Duration horizon;
  final Duration every;

  /// Connections of the provider of a channel: when they are all taken, the
  /// rule with the higher priority records and the other waits for a rerun.
  Future<ProviderLimit?> Function(ServedChannel channel) connections;
  final DateTime Function() _now;

  /// Why a channel cannot be recorded (`null` = it can): protected by DRM,
  /// on YouTube… Its programmes are left out, and the rule says so.
  /// For the user of the rule ([RecordRule.owner]).
  final String? Function(ServedChannel channel, RecordRule rule)? problemOf;

  /// Channel a recording is really taken from: the same one in another playlist
  /// has another provider (`null` = always itself).
  final ServedChannel Function(ServedChannel channel, String? owner)? sourceOf;

  String _sourceId(ServedChannel c, String? owner) =>
      (sourceOf?.call(c, owner) ?? c).id;

  Future<ProviderLimit?> _limitOf(ServedChannel c, String? owner) =>
      connections(sourceOf?.call(c, owner) ?? c);

  /// Programmes left out at the last round because of the connections.
  final _skipped = <String, int>{};

  /// Channels a rule found programmes on but cannot record, with the reason.
  final _blocked = <String, Map<String, String>>{};

  /// Channels of a rule that cannot be recorded: name and reason.
  Map<String, String> blockedBy(String rule) => _blocked[rule] ?? const {};

  final _rules = <RecordRule>[];

  /// Episodes already taken: rule and episode key → recording and time.
  final _seen = <String, ({String recording, DateTime at})>{};
  Timer? _timer;
  StreamSubscription<EpgRefreshEvent>? _guide;
  Future<void>? _running;
  bool _again = false;
  bool _closed = false;

  List<RecordRule> get rules => List.unmodifiable(_rules);

  /// Episodes taken so far by a rule (what [RecordRule.limit] counts).
  int madeBy(String rule) =>
      _seen.keys.where((k) => k.startsWith('$rule\n')).length;

  /// Programmes of a rule left out at the last round: no connection free.
  int skippedBy(String rule) => _skipped[rule] ?? 0;

  /// Adds the rules of an exported file. Those with an id already here are
  /// replaced. Returns how many were read; throws [FormatException] if the
  /// file is not a list of rules.
  Future<int> import(
    Object? data, {
    RecordRule Function(RecordRule)? check,
  }) async {
    final list = data is Map<String, Object?> ? data['rules'] : data;
    if (list is! List<Object?> || list.length > 1000) {
      throw FormatException(
        tr(
          'This is not a list of Palinsestra rules',
          'Non è un elenco di regole di Palinsestra',
        ),
      );
    }
    final all = [
      for (final r in list)
        r is Map<String, Object?>
            ? RecordRule.fromJson(r)
            : throw FormatException(
                tr(
                  'This is not a list of Palinsestra rules',
                  'Non è un elenco di regole di Palinsestra',
                ),
              ),
    ].map(check ?? (r) => r).toList();
    for (final rule in all) {
      final i = _rules.indexWhere((r) => r.id == rule.id);
      i < 0 ? _rules.add(rule) : _rules[i] = rule;
      await _dropScheduled(rule.id);
    }
    _store();
    await run();
    return all.length;
  }

  /// The rules as a file to keep or to bring to another Palinsestra.
  Map<String, Object?> export(Iterable<RecordRule> which) => {
    'palinsestra': 'record-rules',
    'version': 1,
    'rules': [for (final r in which) r.toJson()],
  };

  void start() {
    _load();
    _guide = backend.epgEvents.listen((e) {
      if (e.guideChanged) unawaited(run());
    });
    _timer = Timer.periodic(every, (_) => run());
    unawaited(run());
  }

  Future<void> close() async {
    _closed = true;
    _timer?.cancel();
    await _guide?.cancel();
    await _running;
  }

  /// To be called when the channels change: the groups chosen in the rules are
  /// still those, even if a playlist was renamed or added.
  void followGroups() {
    final directory = index()?.groups;
    if (directory == null) return;
    var changed = false;
    for (final (i, rule) in _rules.indexed) {
      final now = rule.followed(directory);
      if (identical(now, rule)) continue;
      _rules[i] = now;
      changed = true;
    }
    if (changed) _store();
  }

  /// Adds or replaces a rule.
  Future<void> save(RecordRule rule) async {
    final i = _rules.indexWhere((r) => r.id == rule.id);
    i < 0 ? _rules.add(rule) : _rules[i] = rule;
    // Recordings still to be made follow the new rule.
    await _dropScheduled(rule.id);
    _store();
    await run();
  }

  /// Removes the rule and what it still had to record; the files stay.
  Future<bool> remove(String id) async {
    final had = _rules.any((r) => r.id == id);
    _rules.removeWhere((r) => r.id == id);
    _skipped.remove(id);
    _blocked.remove(id);
    await _dropScheduled(id);
    _seen.removeWhere((k, _) => k.startsWith('$id\n'));
    _store();
    return had;
  }

  Future<void> _dropScheduled(String rule) async {
    for (final r in recorder.all) {
      if (r.rule != rule || r.state != RecordingState.scheduled) continue;
      await recorder.remove(r);
      _seen.removeWhere((_, s) => s.recording == r.id);
    }
  }

  /// What [rule] would record, repeats excluded.
  Future<List<FoundProgramme>> preview(
    RecordRule rule, {
    Map<String, String>? blocked,
  }) async {
    final channels = index();
    if (channels == null) return const [];
    rule = rule.followed(channels.groups);
    final now = _now();
    final found = await findProgrammes(
      backend,
      channels,
      rule.query,
      from: now,
      to: now.add(horizon),
      where: rule.everyChannel ? null : rule.wants,
    );
    final episodes = <String>{}, taken = <String>{};
    final out = <FoundProgramme>[];
    for (final f in found) {
      if (!f.start.isAfter(now) ||
          !rule.accepts(f.programme, f.start, f.stop)) {
        continue;
      }
      // Never scheduled to fail at its hour: left out now, with the reason.
      if (problemOf?.call(f.channel, rule) case final problem?) {
        blocked?[f.channel.node.name] = problem;
        continue;
      }
      if (!episodes.add(episodeKey(f, rule.repeats))) continue;
      // Copies of a channel recorded from the same place: once is enough.
      if (sourceOf == null ||
          taken.add(
            '${_sourceId(f.channel, rule.owner)}\n'
            '${f.start.millisecondsSinceEpoch ~/ 60000}',
          )) {
        out.add(f);
      }
    }
    return out;
  }

  /// One round over all the rules; whoever arrives during a round asks for
  /// another.
  Future<void> run() async {
    if (_running != null) {
      _again = true;
      return _running;
    }
    final done = Completer<void>();
    _running = done.future;
    try {
      do {
        _again = false;
        await _apply();
      } while (_again && !_closed);
    } on Object catch (e) {
      log(
        tr(
          'Automatic recordings: round failed ($e)',
          'Registrazioni automatiche: giro non riuscito ($e)',
        ),
      );
    } finally {
      _running = null;
      done.complete();
    }
  }

  Future<void> _apply() async {
    var changed = false;
    followGroups();
    for (final rule in _rules.toList()) {
      if (_closed) return;
      if (!rule.enabled) {
        await _dropScheduled(rule.id);
        continue;
      }
      // A channel that became protected since the last round: what was
      // scheduled there would only fail.
      final channels = index();
      for (final r in recorder.all) {
        if (r.rule != rule.id || r.state != RecordingState.scheduled) continue;
        final c = channels?[r.channelId];
        if (c == null || problemOf?.call(c, rule) == null) continue;
        await recorder.remove(r);
        _seen.removeWhere((_, s) => s.recording == r.id);
        changed = true;
      }
      var skipped = 0;
      final blocked = <String, String>{};
      final found = await preview(rule, blocked: blocked);
      if (blocked.isNotEmpty &&
          blocked.keys.join('\n') != blockedBy(rule.id).keys.join('\n')) {
        log(
          tr(
            'Automatic recordings: “${rule.name}” does not record on ${blocked.keys.join(', ')} '
                '(${blocked.values.toSet().join('; ')})',
            'Registrazioni automatiche: "${rule.name}" non registra su '
                '${blocked.keys.join(', ')} (${blocked.values.toSet().join('; ')})',
          ),
        );
      }
      _blocked[rule.id] = blocked;
      for (final f in found) {
        final key = '${rule.id}\n${episodeKey(f, rule.repeats)}';
        final old = _seen[key];
        if (old != null) {
          final r = recorder[old.recording];
          final moved =
              r != null &&
              r.state == RecordingState.scheduled &&
              (r.channelId == f.channel.id &&
                  (!r.start.isAtSameMomentAs(f.start) ||
                      !r.stop.isAtSameMomentAs(f.stop)));
          if (!moved) continue;
          await recorder.remove(r);
        } else if (_alreadyPlanned(f, rule.owner)) {
          continue;
        } else if (rule.limit > 0 && madeBy(rule.id) >= rule.limit) {
          break;
        }
        if (!await _makeRoom(rule, f)) {
          // Not marked as seen: a rerun at a free hour is taken.
          skipped++;
          continue;
        }
        Duration? minutes(int? m) => m == null ? null : Duration(minutes: m);
        final r = await recorder.add(
          channelId: f.channel.id,
          channel: f.channel.node.name,
          title: titleOf(f.programme),
          start: f.start,
          stop: f.stop,
          rule: rule.id,
          before: minutes(rule.before),
          after: minutes(rule.after),
          subfolder: rule.folder,
          nameAs: rule.fileName,
          owner: rule.owner,
        );
        _seen[key] = (recording: r.id, at: f.start);
        changed = true;
        log(
          tr(
            'Automatic recording scheduled: ${r.title}',
            'Registrazione automatica in programma: ${r.title}',
          ),
        );
      }
      if (skipped > 0 && skipped != _skipped[rule.id]) {
        log(
          tr(
            'Automatic recordings: “${rule.name}” skips $skipped, the provider '
                'has no free connections at that time',
            'Registrazioni automatiche: "${rule.name}" ne salta $skipped, '
                'il fornitore non ha collegamenti liberi a quell\'ora',
          ),
        );
      }
      _skipped[rule.id] = skipped;
      await _trim(rule);
    }
    final old = _now().subtract(const Duration(days: 400));
    final before = _seen.length;
    _seen.removeWhere((_, s) => s.at.isBefore(old));
    if (changed || _seen.length != before) _store();
  }

  /// Already in the list, by hand or through another rule.
  bool _alreadyPlanned(FoundProgramme f, String? owner) {
    final source = _sourceId(f.channel, owner);
    return recorder.all.any((r) {
      if (r.start.difference(f.start).abs() >= const Duration(minutes: 1)) {
        return false;
      }
      if (r.channelId == f.channel.id) return true;
      final c = index()?[r.channelId];
      return c != null && _sourceId(c, r.owner) == source;
    });
  }

  /// Whether [f] can be recorded with the connections its provider allows.
  /// Recordings chosen by hand always stay; scheduled ones of rules with a
  /// lower priority give way.
  Future<bool> _makeRoom(RecordRule rule, FoundProgramme f) async {
    final limit = await _limitOf(f.channel, rule.owner);
    if (limit == null) return true;
    final channels = index();
    final lead = Duration(minutes: rule.before ?? recorder.before.inMinutes);
    final tail = Duration(minutes: rule.after ?? recorder.after.inMinutes);
    final from = f.start.subtract(lead), to = f.stop.add(tail);
    final busy = <Recording>[];
    for (final r in recorder.all) {
      if (r.state.index >= RecordingState.done.index) continue;
      if (!r.from.isBefore(to) || !r.to.isAfter(from)) continue;
      // The same channel shares one connection.
      if (r.channelId == f.channel.id) return true;
      final c = channels?[r.channelId];
      if (c == null) continue;
      if ((await _limitOf(c, r.owner))?.provider == limit.provider) busy.add(r);
    }
    int used() => {for (final r in busy) r.channelId}.length;
    if (used() < limit.max) return true;
    int priorityOf(Recording r) =>
        _rules.where((x) => x.id == r.rule).firstOrNull?.priority ?? 1;
    final weaker =
        busy
            .where(
              (r) =>
                  r.rule != null &&
                  r.state == RecordingState.scheduled &&
                  priorityOf(r) < rule.priority,
            )
            .toList()
          ..sort((a, b) => priorityOf(a).compareTo(priorityOf(b)));
    final out = <Recording>[];
    for (final r in weaker) {
      if (used() < limit.max) break;
      busy.remove(r);
      out.add(r);
    }
    if (used() >= limit.max) return false;
    for (final r in out) {
      log(
        tr(
          'Automatic recording postponed by priority: ${r.title}',
          'Registrazione automatica rimandata per priorità: ${r.title}',
        ),
      );
      await recorder.remove(r);
      _seen.removeWhere((_, s) => s.recording == r.id);
    }
    // Their rules look for another airing at the next round, right away.
    if (out.isNotEmpty) _again = true;
    return true;
  }

  Future<void> _trim(RecordRule rule) async {
    if (rule.keep == 0) return;
    // Most recent first.
    final done = recorder.all.where(
      (r) => r.rule == rule.id && r.state == RecordingState.done,
    );
    for (final r in done.skip(rule.keep).toList()) {
      log(
        tr(
          'Deleted the oldest recording of “${rule.name}”',
          'Eliminata la registrazione più vecchia di "${rule.name}"',
        ),
      );
      await recorder.remove(r);
    }
  }

  /// Title and, if there is one, subtitle: tells the episodes apart in file
  /// names.
  static String titleOf(EpgProgramme p) {
    final sub = p.subTitles.firstOrNull?.value.trim() ?? '';
    return sub.isEmpty ? p.title : '${p.title} - $sub';
  }

  /// Recognises the same episode when repeated. Without number, subtitle or
  /// plot every airing counts as new.
  static String episodeKey(FoundProgramme f, [Repeats repeats = Repeats.skip]) {
    final p = f.programme;
    final airing = '${f.channel.id} ${f.start.toUtc().toIso8601String()}';
    if (repeats == Repeats.all) {
      return '${ProgrammeQuery.fold(p.title)}\n$airing';
    }
    final what = [
      p.episodeNums.firstOrNull?.value,
      p.subTitles.firstOrNull?.value,
      p.descriptions.firstOrNull?.value,
    ].nonNulls.map(ProgrammeQuery.fold).where((s) => s.isNotEmpty).firstOrNull;
    return '${ProgrammeQuery.fold(p.title)}\n'
        '${what == null
            ? airing
            : repeats == Repeats.perChannel
            ? '${f.channel.id} $what'
            : what}';
  }

  void _load() {
    if (!file.existsSync()) return;
    try {
      final data = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
      for (final r in data['rules'] as List<Object?>? ?? const []) {
        _rules.add(RecordRule.fromJson(r! as Map<String, Object?>));
      }
      for (final MapEntry(:key, :value)
          in (data['seen'] as Map<String, Object?>? ?? const {}).entries) {
        final v = value! as Map<String, Object?>;
        _seen[key] = (
          recording: v['recording']! as String,
          at: DateTime.parse(v['at']! as String),
        );
      }
    } on Object {
      // Damaged: it is set aside, without preventing the start.
      file.renameSync('${file.path}.rotto');
      log(
        tr(
          'Unreadable recording rules, set aside',
          'Regole di registrazione illeggibili, messe da parte',
        ),
      );
    }
  }

  void _store() {
    try {
      file.parent.createSync(recursive: true);
      File('${file.path}.tmp')
        ..writeAsStringSync(
          jsonEncode({
            'rules': [for (final r in _rules) r.toJson()],
            'seen': {
              for (final MapEntry(:key, :value) in _seen.entries)
                key: {
                  'recording': value.recording,
                  'at': value.at.toUtc().toIso8601String(),
                },
            },
          }),
          flush: true,
        )
        ..renameSync(file.path);
    } on FileSystemException catch (e) {
      // Full disk: the rules go on from memory, and the next change saves them.
      log(
        tr(
          'The recording rules cannot be saved for now: ${e.osError?.message ?? e.message}',
          'Per ora le regole di registrazione non si possono salvare: ${e.osError?.message ?? e.message}',
        ),
      );
    }
  }
}
