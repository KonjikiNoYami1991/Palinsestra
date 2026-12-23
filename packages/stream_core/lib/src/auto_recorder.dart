// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:epg_core/epg_core.dart';

import 'outputs.dart';
import 'recorder.dart';

/// Regola di registrazione automatica: che cosa cercare nella guida.
final class RecordRule {
  const RecordRule({
    required this.id,
    required this.text,
    this.match = TitleMatch.contains,
    this.everywhere = false,
    this.channelId,
    this.channel,
    this.days = const {},
    this.fromMinute,
    this.toMinute,
    this.keep = 0,
    this.enabled = true,
  });

  /// Legge una regola; lancia [FormatException] con un messaggio da mostrare.
  factory RecordRule.fromJson(Map<String, Object?> j, {String? id}) {
    T? of<T>(String key) {
      final v = j[key];
      return v == null || v is T
          ? v as T?
          : throw FormatException('$key: valore non valido');
    }

    final text = (of<String>('text') ?? '').trim();
    if (ProgrammeQuery(text).isEmpty || text.length > 200) {
      throw const FormatException('text: serve un titolo da cercare');
    }
    final match = TitleMatch.values
        .where((m) => m.name == (j['match'] ?? TitleMatch.contains.name))
        .firstOrNull;
    if (match == null) throw const FormatException('match: non valido');
    final days = {...?of<List<Object?>>('days')};
    if (days.any((d) => d is! int || d < 1 || d > 7)) {
      throw const FormatException('days: da 1 (lunedì) a 7 (domenica)');
    }
    int? minute(String key) {
      final m = of<int>(key);
      return m == null || (m >= 0 && m < 24 * 60)
          ? m
          : throw FormatException('$key: ora non valida');
    }

    final keep = of<int>('keep') ?? 0;
    if (keep < 0 || keep > 1000) {
      throw const FormatException('keep: tra 0 e 1000');
    }
    return RecordRule(
      id: id ?? of<String>('id') ?? newId(),
      text: text,
      match: match,
      everywhere: of<bool>('everywhere') ?? false,
      channelId: of<String>('channelId'),
      channel: of<String>('channel'),
      days: days.cast<int>(),
      fromMinute: minute('fromMinute'),
      toMinute: minute('toMinute'),
      keep: keep,
      enabled: of<bool>('enabled') ?? true,
    );
  }

  static String newId() => '${DateTime.now().microsecondsSinceEpoch}';

  final String id;
  final String text;
  final TitleMatch match;

  /// Anche in sottotitolo e trama.
  final bool everywhere;

  /// Solo questo canale (`null` = tutti); [channel] è il nome da mostrare.
  final String? channelId;
  final String? channel;

  /// Giorni d'inizio, da 1 (lunedì) a 7; vuoto = tutti.
  final Set<int> days;

  /// Fascia oraria d'inizio, in minuti dalla mezzanotte locale. Se la fine
  /// viene prima dell'inizio, la fascia passa la mezzanotte.
  final int? fromMinute;
  final int? toMinute;

  /// Registrazioni finite da tenere: le più vecchie si eliminano (0 = tutte).
  final int keep;
  final bool enabled;

  ProgrammeQuery get query =>
      ProgrammeQuery(text, match: match, everywhere: everywhere);

  bool acceptsStart(DateTime start) {
    final t = start.toLocal();
    if (days.isNotEmpty && !days.contains(t.weekday)) return false;
    final m = t.hour * 60 + t.minute;
    final from = fromMinute ?? 0, to = toMinute ?? 24 * 60 - 1;
    return from <= to ? m >= from && m <= to : m >= from || m <= to;
  }

  RecordRule copyWith({bool? enabled}) => RecordRule(
    id: id,
    text: text,
    match: match,
    everywhere: everywhere,
    channelId: channelId,
    channel: channel,
    days: days,
    fromMinute: fromMinute,
    toMinute: toMinute,
    keep: keep,
    enabled: enabled ?? this.enabled,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'text': text,
    'match': match.name,
    'everywhere': everywhere,
    'channelId': ?channelId,
    'channel': ?channel,
    'days': days.toList()..sort(),
    'fromMinute': ?fromMinute,
    'toMinute': ?toMinute,
    'keep': keep,
    'enabled': enabled,
  };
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
}) async {
  final byGuide = <String, ServedChannel>{};
  for (final c in index.channels) {
    if (channelId != null && c.id != channelId) continue;
    if (c.node.primary.epgId case final id?) byGuide.putIfAbsent(id, () => c);
  }
  // Un giorno in più da ogni lato: tvg-shift sposta gli orari.
  const slack = Duration(days: 1);
  final found = await backend.searchProgrammes(
    query,
    from.subtract(slack),
    to.add(slack),
    limit: 5000,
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
    DateTime Function()? clock,
  }) : _now = clock ?? DateTime.now;

  final Backend backend;
  final Recorder recorder;

  /// Canali attuali (`null` = libreria non ancora pronta).
  final ChannelIndex? Function() index;
  final File file;
  final void Function(String message) log;

  /// Quanto avanti programmare.
  final Duration horizon;
  final Duration every;
  final DateTime Function() _now;

  final _rules = <RecordRule>[];

  /// Episodi già presi: regola e chiave dell'episodio → registrazione e ora.
  final _seen = <String, ({String recording, DateTime at})>{};
  Timer? _timer;
  StreamSubscription<EpgRefreshEvent>? _guide;
  Future<void>? _running;
  bool _again = false;
  bool _closed = false;

  List<RecordRule> get rules => List.unmodifiable(_rules);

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
      channelId: rule.channelId,
    );
    final episodes = <String>{};
    return [
      for (final f in found)
        if (f.start.isAfter(now) &&
            rule.acceptsStart(f.start) &&
            episodes.add(episodeKey(f)))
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
      for (final f in await preview(rule)) {
        final key = '${rule.id}\n${episodeKey(f)}';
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
        }
        final r = await recorder.add(
          channelId: f.channel.id,
          channel: f.channel.node.name,
          title: titleOf(f.programme),
          start: f.start,
          stop: f.stop,
          rule: rule.id,
        );
        _seen[key] = (recording: r.id, at: f.start);
        changed = true;
        log('Registrazione automatica in programma: ${r.title}');
      }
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

  Future<void> _trim(RecordRule rule) async {
    if (rule.keep == 0) return;
    // Dalla più recente.
    final done = recorder.all.where(
      (r) => r.rule == rule.id && r.state == RecordingState.done,
    );
    for (final r in done.skip(rule.keep).toList()) {
      log('Eliminata la registrazione più vecchia di "${rule.text}"');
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
  static String episodeKey(FoundProgramme f) {
    final p = f.programme;
    final what = [
      p.episodeNums.firstOrNull?.value,
      p.subTitles.firstOrNull?.value,
      p.descriptions.firstOrNull?.value,
    ].nonNulls.map(ProgrammeQuery.fold).where((s) => s.isNotEmpty).firstOrNull;
    return '${ProgrammeQuery.fold(p.title)}\n'
        '${what ?? '${f.channel.id} ${f.start.toUtc().toIso8601String()}'}';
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
