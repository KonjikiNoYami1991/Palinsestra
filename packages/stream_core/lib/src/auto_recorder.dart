// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:epg_core/epg_core.dart';
import 'package:library_core/library_core.dart';
import 'package:storage_core/storage_core.dart';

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
      throw const FormatException('filtri: valore non valido');
    }
    final text = (j['text']! as String).trim();
    final field = FilterField.values
        .where((f) => f.name == (j['where'] ?? FilterField.any.name))
        .firstOrNull;
    if (field == null ||
        ProgrammeQuery.fold(text).isEmpty ||
        text.length > 100) {
      throw const FormatException('filtri: valore non valido');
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
  });

  /// Reads a rule; throws [FormatException] with a message to show.
  factory RecordRule.fromJson(Map<String, Object?> j, {String? id}) {
    T? of<T>(String key) {
      final v = j[key];
      return v == null || v is T
          ? v as T?
          : throw FormatException('$key: valore non valido');
    }

    T named<T extends Enum>(String key, List<T> values, T standard) =>
        values.where((m) => m.name == (j[key] ?? standard.name)).firstOrNull ??
        (throw FormatException('$key: non valido'));

    final text = (of<String>('text') ?? '').trim();
    final match = named('match', TitleMatch.values, TitleMatch.contains);
    final caseSensitive = of<bool>('caseSensitive') ?? false;
    if (text.isEmpty || text.length > 200) {
      throw const FormatException('text: serve un titolo da cercare');
    }
    if (match == TitleMatch.regex) {
      try {
        SafePattern.parse(text, caseSensitive: caseSensitive);
      } on FormatException catch (e) {
        throw FormatException('text: ${e.message}');
      }
    } else if (ProgrammeQuery(text).isEmpty) {
      throw const FormatException('text: serve un titolo da cercare');
    }
    final days = {...?of<List<Object?>>('days')};
    if (days.any((d) => d is! int || d < 1 || d > 7)) {
      throw const FormatException('days: da 1 (lunedì) a 7 (domenica)');
    }
    int? within(String key, int lo, int hi) {
      final m = of<int>(key);
      return m == null || (m >= lo && m <= hi)
          ? m
          : throw FormatException('$key: tra $lo e $hi');
    }

    String? date(String key) {
      final d = of<String>(key)?.trim() ?? '';
      if (d.isEmpty) return null;
      return RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(d) &&
              DateTime.tryParse(d) != null
          ? d
          : throw FormatException('$key: data non valida (AAAA-MM-GG)');
    }

    List<String> texts(String key, {int max = 200}) {
      final all = of<List<Object?>>(key) ?? const [];
      if (all.length > max || all.any((x) => x is! String || x.length > 300)) {
        throw FormatException('$key: valore non valido');
      }
      return all.cast<String>();
    }

    final groups = of<List<Object?>>('groups') ?? const [];
    if (groups.length > 200 ||
        groups.any(
          (g) => g is! List<Object?> || g.isEmpty || g.any((x) => x is! String),
        )) {
      throw const FormatException('groups: valore non valido');
    }
    List<RuleFilter> filters(String key) {
      final all = of<List<Object?>>(key) ?? const [];
      if (all.length > 20) throw FormatException('$key: al massimo 20');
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
      throw const FormatException('fileName: troppo lungo');
    }
    final label = of<String>('label')?.trim() ?? '';
    if (label.length > 100) throw const FormatException('label: troppo lungo');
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

/// Trasmissione trovata da una regola o da una ricerca, con il suo canale.
typedef FoundProgramme = ({
  ServedChannel channel,
  EpgProgramme programme,
  DateTime start,
  DateTime stop,
});

/// Cerca nella guida e abbina ogni trasmissione al primo canale della
/// libreria che la dà. Gli orari tengono conto del `tvg-shift`.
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
  // Un giorno in più da ogni lato: tvg-shift sposta gli orari.
  const slack = Duration(days: 1);
  final found = await backend.searchProgrammes(
    query,
    from.subtract(slack),
    to.add(slack),
    limit: 5000,
    // With a choice of channels the rest of the guide is not even read.
    guideIds: channelId == null && where == null ? null : byGuide.keys.toSet(),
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

/// Applica le regole alla guida e programma le registrazioni.
///
/// Un episodio si registra una volta sola, anche se torna in replica o se la
/// registrazione viene poi annullata o eliminata. Se la guida lo sposta prima
/// dell'inizio, si sposta anche la registrazione.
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
    DateTime Function()? clock,
  }) : _now = clock ?? DateTime.now,
       connections = connections ?? XtreamLimits().call;

  final Backend backend;
  final Recorder recorder;

  /// Canali attuali (`null` = libreria non ancora pronta).
  final ChannelIndex? Function() index;
  final File file;
  final void Function(String message) log;

  /// Quanto avanti programmare.
  final Duration horizon;
  final Duration every;

  /// Connections of the provider of a channel: when they are all taken, the
  /// rule with the higher priority records and the other waits for a rerun.
  Future<ProviderLimit?> Function(ServedChannel channel) connections;
  final DateTime Function() _now;

  /// Programmes left out at the last round because of the connections.
  final _skipped = <String, int>{};

  final _rules = <RecordRule>[];

  /// Episodi già presi: regola e chiave dell'episodio → registrazione e ora.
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
      throw const FormatException('Non è un elenco di regole di Palinsestra');
    }
    final all = [
      for (final r in list)
        r is Map<String, Object?>
            ? RecordRule.fromJson(r)
            : throw const FormatException(
                'Non è un elenco di regole di Palinsestra',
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

  /// Aggiunge o sostituisce una regola.
  Future<void> save(RecordRule rule) async {
    final i = _rules.indexWhere((r) => r.id == rule.id);
    i < 0 ? _rules.add(rule) : _rules[i] = rule;
    // Le registrazioni ancora da fare seguono la regola nuova.
    await _dropScheduled(rule.id);
    _store();
    await run();
  }

  /// Toglie la regola e ciò che doveva ancora registrare; i file restano.
  Future<bool> remove(String id) async {
    final had = _rules.any((r) => r.id == id);
    _rules.removeWhere((r) => r.id == id);
    _skipped.remove(id);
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

  /// Che cosa registrerebbe [rule], repliche escluse.
  Future<List<FoundProgramme>> preview(RecordRule rule) async {
    final channels = index();
    if (channels == null) return const [];
    final now = _now();
    final found = await findProgrammes(
      backend,
      channels,
      rule.query,
      from: now,
      to: now.add(horizon),
      where: rule.everyChannel ? null : rule.wants,
    );
    final episodes = <String>{};
    return [
      for (final f in found)
        if (f.start.isAfter(now) &&
            rule.accepts(f.programme, f.start, f.stop) &&
            episodes.add(episodeKey(f, rule.repeats)))
          f,
    ];
  }

  /// Un giro su tutte le regole; chi arriva durante un giro ne chiede un altro.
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
      log('Registrazioni automatiche: giro non riuscito ($e)');
    } finally {
      _running = null;
      done.complete();
    }
  }

  Future<void> _apply() async {
    var changed = false;
    for (final rule in _rules.toList()) {
      if (_closed) return;
      if (!rule.enabled) {
        await _dropScheduled(rule.id);
        continue;
      }
      var skipped = 0;
      for (final f in await preview(rule)) {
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
        } else if (_alreadyPlanned(f)) {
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
        );
        _seen[key] = (recording: r.id, at: f.start);
        changed = true;
        log('Registrazione automatica in programma: ${r.title}');
      }
      if (skipped > 0 && skipped != _skipped[rule.id]) {
        log(
          'Registrazioni automatiche: "${rule.name}" ne salta $skipped, '
          'il fornitore non ha collegamenti liberi a quell\'ora',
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

  /// Già in elenco, a mano o per un'altra regola.
  bool _alreadyPlanned(FoundProgramme f) => recorder.all.any(
    (r) =>
        r.channelId == f.channel.id &&
        r.start.difference(f.start).abs() < const Duration(minutes: 1),
  );

  /// Whether [f] can be recorded with the connections its provider allows.
  /// Recordings chosen by hand always stay; scheduled ones of rules with a
  /// lower priority give way.
  Future<bool> _makeRoom(RecordRule rule, FoundProgramme f) async {
    final limit = await connections(f.channel);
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
      if ((await connections(c))?.provider == limit.provider) busy.add(r);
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
      log('Registrazione automatica rimandata per priorità: ${r.title}');
      await recorder.remove(r);
      _seen.removeWhere((_, s) => s.recording == r.id);
    }
    // Their rules look for another airing at the next round, right away.
    if (out.isNotEmpty) _again = true;
    return true;
  }

  Future<void> _trim(RecordRule rule) async {
    if (rule.keep == 0) return;
    // Dalla più recente.
    final done = recorder.all.where(
      (r) => r.rule == rule.id && r.state == RecordingState.done,
    );
    for (final r in done.skip(rule.keep).toList()) {
      log('Eliminata la registrazione più vecchia di "${rule.name}"');
      await recorder.remove(r);
    }
  }

  /// Titolo e, se c'è, sottotitolo: distingue gli episodi nei nomi dei file.
  static String titleOf(EpgProgramme p) {
    final sub = p.subTitles.firstOrNull?.value.trim() ?? '';
    return sub.isEmpty ? p.title : '${p.title} - $sub';
  }

  /// Riconosce lo stesso episodio in replica. Senza numero, sottotitolo né
  /// trama ogni messa in onda conta come nuova.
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
      // Rovinato: si mette da parte, senza impedire l'avvio.
      file.renameSync('${file.path}.rotto');
      log('Regole di registrazione illeggibili, messe da parte');
    }
  }

  void _store() {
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
  }
}
