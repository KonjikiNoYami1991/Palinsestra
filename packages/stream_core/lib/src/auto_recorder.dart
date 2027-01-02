// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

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

  /// Questions waiting for an answer, and those left without one: a panel that
  /// is silent is not asked again for every programme.
  final _asking = <String, Future<int?>>{};
  final _silent = <String, DateTime>{};
  static const _patience = Duration(minutes: 10);

  Future<ProviderLimit?> call(ServedChannel c) async {
    final v = c.chosen ?? c.node.primary;
    final login = XtreamLogin.fromStream(v.entry.streamUrl);
    if (login == null || !XtreamLogin.isSource(v.source.location)) return null;
    final id = '${login.base.host}:${login.base.port}/${login.username}';
    if (!_known.containsKey(id)) {
      final since = _silent[id];
      if (since != null && DateTime.now().difference(since).abs() < _patience) {
        return null;
      }
      try {
        _known[id] = await (_asking[id] ??= NetworkOptions.via(
          v.route,
          () async =>
              (await login.check(timeout: const Duration(seconds: 4)))
                  .maxConnections,
        ));
        _silent.remove(id);
      } on Object {
        _silent[id] = DateTime.now();
        return null; // unknown for now: asked again later
      } finally {
        _asking.remove(id);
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
/// library that airs it. Times take `tvg-shift` into account. Of those that
/// pass [accepts] the first [limit] come back. An end further away than
/// [longest] is a mistake of the guide: as if it were not written.
Future<List<FoundProgramme>> findProgrammes(
  Backend backend,
  ChannelIndex index,
  ProgrammeQuery query, {
  required DateTime from,
  required DateTime to,
  String? channelId,
  bool Function(ServedChannel channel)? where,
  bool Function(FoundProgramme found)? accepts,
  Duration? longest,
  int limit = 5000,
}) async {
  final byGuide = <String, ({ServedChannel channel, Duration shift, int at})>{};
  // tvg-shift moves the times: as much is looked at on each side.
  var later = Duration.zero, earlier = Duration.zero;
  for (final c in index.channels) {
    if (channelId != null && c.id != channelId) continue;
    if (where != null && !where(c)) continue;
    final id = c.node.primary.epgId;
    if (id == null || byGuide.containsKey(id)) continue;
    final shift = _shiftOf(c);
    byGuide[id] = (channel: c, shift: shift, at: byGuide.length);
    if (shift > later) later = shift;
    if (-shift > earlier) earlier = -shift;
  }
  final out = <FoundProgramme>[];
  void cut() {
    int place(FoundProgramme f) => byGuide[f.channel.node.primary.epgId]!.at;
    out.sort((a, b) {
      final time = a.start.compareTo(b.start);
      return time != 0 ? time : place(a) - place(b);
    });
    if (out.length > limit) out.length = limit;
  }

  // A common word is found in tens of thousands of programmes: a few channels
  // at a time, or the limit of a search would leave out those the filters want.
  const most = 5000;
  Future<void> look(List<String> ids) async {
    final found = await backend.searchProgrammes(
      query,
      from.subtract(later),
      to.add(earlier),
      limit: most,
      // The guide may spell the ids in another way: with the library's ones the
      // programmes come back under those.
      guideIds: ids.toSet(),
    );
    if (found.length >= most && ids.length > 1) {
      final half = ids.length ~/ 2;
      await look(ids.sublist(0, half));
      return look(ids.sublist(half));
    }
    for (final p in found) {
      final c = byGuide[p.channelId.toLowerCase()];
      if (c == null) continue;
      final start = p.start.add(c.shift);
      var stop = (p.stop ?? p.start.add(EpgStore.fallbackDuration)).add(
        c.shift,
      );
      if (longest != null && stop.difference(start) > longest) {
        stop = start.add(EpgStore.fallbackDuration);
      }
      if (!stop.isAfter(from) || !start.isBefore(to)) continue;
      final f = (channel: c.channel, programme: p, start: start, stop: stop);
      if (accepts == null || accepts(f)) out.add(f);
    }
    if (out.length > 4 * limit) cut();
  }

  final ids = byGuide.keys.toList();
  for (var i = 0; i < ids.length; i += 200) {
    await look(ids.sublist(i, min(i + 200, ids.length)));
  }
  cut();
  return out;
}

Duration _shiftOf(ServedChannel c) =>
    parseTvgShift(c.node.primary.entry.attribute('tvg-shift'));

/// Applies the rules to the guide and schedules the recordings.
///
/// An episode is recorded only once, even if it is repeated or if the recording
/// is later cancelled or deleted; if nothing could be recorded, the next airing
/// is tried. If the guide moves it before the start, the recording moves too.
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

  /// Something to save since the last time.
  bool _changed = false;

  /// Episodes taken so far by a rule (what [RecordRule.limit] counts).
  int madeBy(String rule) => _seen.entries
      .where((e) => e.key.startsWith('$rule\n') && !_failed(e.value.recording))
      .length;

  bool _failed(String id) => recorder[id]?.state == RecordingState.failed;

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
    if (!changed) return;
    _store();
    // Whoever is going over the rules has the old ones in hand.
    if (_running != null) _again = true;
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

  Future<void> _dropScheduled(String rule) => _drop(_scheduledBy(rule));

  List<Recording> _scheduledBy(String rule) => [
    for (final r in recorder.unsorted)
      if (r.rule == rule && r.state == RecordingState.scheduled) r,
  ];

  /// Takes away recordings still to be made, as if never found.
  Future<void> _drop(List<Recording> which) => recorder.together(() async {
    final gone = <String>{};
    final pace = Pace();
    try {
      for (final r in which) {
        if (r.state != RecordingState.scheduled) continue;
        await recorder.remove(r);
        gone.add(r.id);
        await pace.rest();
      }
    } finally {
      if (gone.isNotEmpty) {
        _seen.removeWhere((_, s) => gone.contains(s.recording));
        _changed = true;
      }
    }
  });

  /// What [rule] would record, repeats excluded.
  Future<List<FoundProgramme>> preview(
    RecordRule rule, {
    Map<String, String>? blocked,
  }) async {
    final channels = index();
    if (channels == null) return const [];
    final episodes = await _episodes(
      rule.followed(channels.groups),
      channels,
      blocked: blocked,
    );
    return [for (final airings in episodes.values) airings.first];
  }

  /// What the guide has for [rule]: each episode with its airings still to come,
  /// the first one first.
  Future<Map<String, List<FoundProgramme>>> _episodes(
    RecordRule rule,
    ChannelIndex channels, {
    Map<String, String>? blocked,
  }) async {
    final now = _now();
    final found = await findProgrammes(
      backend,
      channels,
      rule.query,
      from: now,
      to: now.add(horizon),
      where: rule.everyChannel ? null : rule.wants,
      longest: Recorder.maxLength,
      accepts: (f) {
        if (!f.start.isAfter(now) ||
            !rule.accepts(f.programme, f.start, f.stop)) {
          return false;
        }
        // Never scheduled to fail at its hour: left out now, with the reason.
        final problem = problemOf?.call(f.channel, rule);
        if (problem != null) blocked?[f.channel.node.name] = problem;
        return problem == null;
      },
    );
    final daily = _dailyPlots(rule, found);
    final episodes = <String, List<FoundProgramme>>{}, taken = <String>{};
    final pace = Pace();
    for (final f in found) {
      await pace.rest();
      // Copies of a channel recorded from the same place: once is enough.
      if (sourceOf != null &&
          !taken.add(
            '${_sourceId(f.channel, rule.owner)}\n${_minute(f.start)}',
          )) {
        continue;
      }
      final key = episodeKey(f, rule.repeats);
      (episodes[daily.contains('${f.channel.id}\n$key')
                  ? episodeKey(f, Repeats.all)
                  : key] ??=
              [])
          .add(f);
    }
    return episodes;
  }

  static int _minute(DateTime t) => t.millisecondsSinceEpoch ~/ 60000;

  /// Channels and episodes whose plot says nothing: many guides give the news
  /// the same one every day. The same programme at the same hour on three days
  /// or more is a new one each time.
  Set<String> _dailyPlots(RecordRule rule, List<FoundProgramme> found) {
    final days = <String, Map<int, Set<int>>>{};
    void note(String id, DateTime at) {
      final t = at.toLocal();
      ((days[id] ??= {})[(t.hour * 60 + t.minute) ~/ 10] ??= {}).add(
        DateTime.utc(t.year, t.month, t.day).millisecondsSinceEpoch,
      );
    }

    for (final f in found) {
      if (!_onlyPlot(f.programme)) continue;
      final key = episodeKey(f, rule.repeats), id = '${f.channel.id}\n$key';
      // The one already taken is a day too.
      if (!days.containsKey(id)) {
        if (_seen['${rule.id}\n$key'] case final s?
            when recorder[s.recording]?.channelId == f.channel.id) {
          note(id, s.at);
        }
      }
      note(id, f.start);
    }
    return {
      for (final MapEntry(:key, value: hours) in days.entries)
        if (hours.entries.any(
          (h) => {...h.value, ...?hours[(h.key + 1) % 144]}.length > 2,
        ))
          key,
    };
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
    followGroups();
    _again = false;
    for (final rule in _rules.toList()) {
      if (_closed) break;
      try {
        await recorder.together(() => _applyOne(rule));
      } on Object catch (e) {
        // The others go on.
        log(
          tr(
            'Automatic recordings: “${rule.name}” failed ($e)',
            'Registrazioni automatiche: "${rule.name}" non riuscita ($e)',
          ),
        );
      }
    }
    final old = _now().subtract(const Duration(days: 400));
    final before = _seen.length;
    _seen.removeWhere((_, s) => s.at.isBefore(old));
    if (_changed || _seen.length != before) _store();
  }

  Future<void> _applyOne(RecordRule rule) async {
    // Deleted or changed while it was being applied.
    bool gone() => _closed || !_rules.any((r) => identical(r, rule));
    if (!rule.enabled) return _dropScheduled(rule.id);
    final channels = index();
    if (channels == null) return;
    // A channel that became protected since the last round: what was
    // scheduled there would only fail.
    await _drop([
      for (final r in _scheduledBy(rule.id))
        if (channels[r.channelId] case final c?
            when problemOf?.call(c, rule) != null)
          r,
    ]);
    final blocked = <String, String>{};
    final episodes = await _episodes(rule, channels, blocked: blocked);
    if (gone()) return;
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
    await _followGuide(rule, channels, episodes, gone);
    final pace = Pace();
    var made = madeBy(rule.id), skipped = 0;
    for (final MapEntry(key: episode, value: airings) in episodes.entries) {
      await pace.rest();
      if (gone()) return;
      final key = '${rule.id}\n$episode';
      if (_seen[key] case final old?) {
        if (!_failed(old.recording)) continue;
        // Nothing came out of it: another airing is as good as the first.
        _seen.remove(key);
        _changed = true;
      }
      if (airings.any((f) => _alreadyPlanned(f, rule.owner))) continue;
      // Those already scheduled go on following the guide.
      if (rule.limit > 0 && made >= rule.limit) continue;
      var found = false;
      for (final f in airings) {
        if (!await _makeRoom(rule, f)) continue;
        if (gone()) return;
        found = await _schedule(rule, key, f, gone);
        break;
      }
      // Not marked as seen: a rerun at a free hour is taken.
      found ? made++ : skipped++;
    }
    if (gone()) return;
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

  Future<bool> _schedule(
    RecordRule rule,
    String key,
    FoundProgramme f,
    bool Function() gone,
  ) async {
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
    if (gone()) {
      await recorder.remove(r);
      return false;
    }
    _seen[key] = (recording: r.id, at: f.start);
    _changed = true;
    log(
      tr(
        'Automatic recording scheduled: ${r.title}',
        'Registrazione automatica in programma: ${r.title}',
      ),
    );
    return true;
  }

  /// What [rule] has scheduled and the guide no longer shows at that hour: moved
  /// or longer, it follows; replaced by something else, it is taken away.
  Future<void> _followGuide(
    RecordRule rule,
    ChannelIndex channels,
    Map<String, List<FoundProgramme>> episodes,
    bool Function() gone,
  ) async {
    final scheduled = _scheduledBy(rule.id);
    if (scheduled.isEmpty) return;
    final on = <String, List<({String key, FoundProgramme f})>>{};
    for (final MapEntry(key: episode, value: airings) in episodes.entries) {
      for (final f in airings) {
        (on[f.channel.id] ??= []).add((key: '${rule.id}\n$episode', f: f));
      }
    }
    final keys = {
      for (final MapEntry(:key, :value) in _seen.entries)
        if (key.startsWith('${rule.id}\n')) value.recording: key,
    };
    final now = _now();
    final away = <Recording>[];
    for (final r in scheduled) {
      if (gone()) return;
      final key = keys[r.id], c = channels[r.channelId];
      if (key == null || c == null || !r.start.isAfter(now)) continue;
      final title = ProgrammeQuery.fold(r.title);
      bool same(EpgProgramme p) {
        final other = ProgrammeQuery.fold(p.title);
        return title.contains(other) || other.contains(title);
      }

      // The airing at its hour, or the nearest one of the same episode.
      ({String key, FoundProgramme f})? found;
      var exact = false;
      Duration distance(FoundProgramme f) => f.start.difference(r.start).abs();
      for (final x in on[c.id] ?? const <({String key, FoundProgramme f})>[]) {
        final f = x.f;
        if (_minute(f.start) == _minute(r.start)) {
          (found, exact) = (x, true);
          break;
        }
        final it =
            x.key == key ||
            '${rule.id}\n${episodeKey(f, rule.repeats)}' == key ||
            f.start.isBefore(r.stop) &&
                f.stop.isAfter(r.start) &&
                same(f.programme);
        if (it && (found == null || distance(f) < distance(found.f))) found = x;
      }
      if (found == null) {
        if (await _replaced(r, c, same)) away.add(r);
        continue;
      }
      final f = found.f, other = exact ? key : found.key;
      if (exact && r.stop.isAtSameMomentAs(f.stop)) continue;
      // Taken by another recording, or no connection free at the new hour: one
      // that only changed length stays as it is, the others look for a repeat.
      if (other != key && _seen.containsKey(other) ||
          !await _makeRoom(rule, f, insteadOf: r)) {
        if (!exact) away.add(r);
        continue;
      }
      if (gone()) return;
      await _drop([r]);
      await _schedule(rule, other, f, gone);
    }
    await _drop(away);
  }

  /// Whether the guide has something else in the place of [r]. A guide that says
  /// nothing changes nothing.
  Future<bool> _replaced(
    Recording r,
    ServedChannel c,
    bool Function(EpgProgramme p) same,
  ) async {
    final id = c.node.primary.epgId;
    if (id == null) return false;
    final key = (tvgId: id, shift: _shiftOf(c));
    final list = (await backend.programmes([key], r.start, r.stop))[key];
    if (list == null || list.any(same)) return false;
    final middle = r.start.add(r.stop.difference(r.start) ~/ 2);
    return list.any(
      (p) =>
          !p.start.isAfter(middle) &&
          (p.stop ?? p.start.add(EpgStore.fallbackDuration)).isAfter(middle),
    );
  }

  /// Already in the list, by hand or through another rule.
  bool _alreadyPlanned(FoundProgramme f, String? owner) {
    String? source;
    for (final r in recorder.unsorted) {
      if (r.start.difference(f.start).abs() >= const Duration(minutes: 1)) {
        continue;
      }
      if (r.channelId == f.channel.id) return true;
      final c = index()?[r.channelId];
      if (c == null) continue;
      source ??= _sourceId(f.channel, owner);
      if (_sourceId(c, r.owner) == source) return true;
    }
    return false;
  }

  /// Whether [f] can be recorded with the connections its provider allows,
  /// possibly [insteadOf] another. Recordings chosen by hand always stay;
  /// scheduled ones of rules with a lower priority give way.
  Future<bool> _makeRoom(
    RecordRule rule,
    FoundProgramme f, {
    Recording? insteadOf,
  }) async {
    final limit = await _limitOf(f.channel, rule.owner);
    if (limit == null) return true;
    final channels = index();
    final lead = Duration(minutes: rule.before ?? recorder.before.inMinutes);
    final tail = Duration(minutes: rule.after ?? recorder.after.inMinutes);
    final from = f.start.subtract(lead), to = f.stop.add(tail);
    final together = [
      for (final r in recorder.unsorted)
        if (r.state.index < RecordingState.done.index &&
            r.from.isBefore(to) &&
            r.to.isAfter(from) &&
            !identical(r, insteadOf))
          r,
    ];
    // The same channel shares one connection.
    if (together.any((r) => r.channelId == f.channel.id)) return true;
    final busy = <Recording>[];
    for (final r in together) {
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
    }
    await _drop(out);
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
      try {
        await recorder.remove(r);
        log(
          tr(
            'Deleted the oldest recording of “${rule.name}”',
            'Eliminata la registrazione più vecchia di "${rule.name}"',
          ),
        );
      } on FileSystemException catch (e) {
        log(
          tr(
            'The oldest recording of “${rule.name}” cannot be deleted: '
                '${e.osError?.message ?? e.message}',
            'La registrazione più vecchia di "${rule.name}" non si può '
                'eliminare: ${e.osError?.message ?? e.message}',
          ),
        );
      }
    }
  }

  /// Title and, if there is one, subtitle: tells the episodes apart in file
  /// names.
  static String titleOf(EpgProgramme p) {
    final sub = p.subTitles.firstOrNull?.value.trim() ?? '';
    return sub.isEmpty ? p.title : '${p.title} - $sub';
  }

  static Iterable<String> _marks(Iterable<String?> texts) =>
      texts.nonNulls.map(ProgrammeQuery.fold).where((s) => s.isNotEmpty);

  /// Nothing but the plot tells it from the other episodes.
  static bool _onlyPlot(EpgProgramme p) =>
      p.descriptions.isNotEmpty &&
      _marks([p.episodeNums.firstOrNull?.value, p.subTitles.firstOrNull?.value])
          .isEmpty;

  /// Recognises the same episode when repeated. Without number, subtitle or
  /// plot every airing counts as new.
  static String episodeKey(FoundProgramme f, [Repeats repeats = Repeats.skip]) {
    final p = f.programme;
    final airing = '${f.channel.id} ${f.start.toUtc().toIso8601String()}';
    if (repeats == Repeats.all) {
      return '${ProgrammeQuery.fold(p.title)}\n$airing';
    }
    final what = _marks([
      p.episodeNums.firstOrNull?.value,
      p.subTitles.firstOrNull?.value,
      p.descriptions.firstOrNull?.value,
    ]).firstOrNull;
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
    _changed = false;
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
      // Full disk: the rules go on from memory, and the next round saves them.
      _changed = true;
      log(
        tr(
          'The recording rules cannot be saved for now: ${e.osError?.message ?? e.message}',
          'Per ora le regole di registrazione non si possono salvare: ${e.osError?.message ?? e.message}',
        ),
      );
    }
  }
}
