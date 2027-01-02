// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:library_core/library_core.dart';
import 'package:storage_core/language.dart';

import 'library_controller.dart';
import 'reminders.dart';
import 'server_recorder.dart';

/// Keeps favourites and reminders equal across the devices linked to the same
/// Palinsestra Server. It only concerns the channels that come from there: the
/// others stay where they are. Without a server work goes on; when it comes
/// back, the changes of both sides are merged.
class DeviceSync extends ChangeNotifier {
  /// [repaired]: the library comes from a copy, or starts again empty. What it
  /// lacks (and the reminders, if [Reminders.lost]) was not removed by the user,
  /// and must not go away from the other devices: it is merged as the first time.
  DeviceSync({
    required this.library,
    required this.reminders,
    this.file,
    bool repaired = false,
    this.every = const Duration(minutes: 5),
    this.settle = const Duration(seconds: 3),
  }) {
    _load();
    if (repaired || reminders.lost) {
      _base = const SyncState();
      _save();
    }
    library.addListener(_onChange);
    reminders.addListener(_onChange);
    _timer = Timer.periodic(every, (_) => _soon());
    _soon();
  }

  final LibraryController library;
  final Reminders reminders;

  /// The user's choice and the last shared state (`null`: in memory only).
  final File? file;

  /// How often to look for news from the other devices.
  final Duration every;

  /// Wait after a change, to send several together.
  final Duration settle;

  bool _enabled = true;
  SyncState _base = const SyncState();

  /// Revision of [_base] on the server.
  int? _rev;

  /// Whom [_base] belongs to: server and token (only the token's fingerprint).
  String? _owner;
  late final Timer _timer;
  Timer? _pending;
  Future<void>? _running;
  bool _applying = false;
  bool _closed = false;
  String? _status;

  /// On until switched off: it merges without removing anything.
  bool get enabled => _enabled;
  set enabled(bool v) {
    if (v == _enabled) return;
    _enabled = v;
    _status = null;
    _save();
    notifyListeners();
    if (v) unawaited(syncNow());
  }

  /// Is there a server to sync with?
  bool get available => _channels().target != null;

  /// How it went last time, to be shown.
  String? get status => _status;

  void _onChange() {
    if (_applying || !_enabled) return;
    _soon();
  }

  void _soon() {
    if (_closed || !_enabled) return;
    _pending?.cancel();
    _pending = Timer(settle, () => unawaited(syncNow()));
  }

  /// Syncs now (one at a time).
  Future<void> syncNow() =>
      _running ??= _sync().whenComplete(() => _running = null);

  /// Channels of the first server found, by identifier.
  ({({Uri base, String token})? target, Map<String, ChannelNode> nodes})
  _channels() {
    ({Uri base, String token})? target;
    final nodes = <String, ChannelNode>{};
    for (final n in library.library?.allChannels ?? const <ChannelNode>[]) {
      final c = ServerRecorder.channelOf(n);
      if (c == null || (target != null && c.base != target.base)) continue;
      target ??= (base: c.base, token: _tokenOf(n));
      nodes.putIfAbsent(c.channelId, () => n);
    }
    return (target: target, nodes: nodes);
  }

  static String _tokenOf(ChannelNode n) {
    for (final v in [n.primary, ...n.failoverCandidates(n.primary)]) {
      final url = v.entry.streamUrl;
      if (ServerAdmin.parseStream(url) != null) {
        return Uri.parse(url).queryParameters['token'] ?? '';
      }
    }
    return '';
  }

  /// What is here. For what cannot be shown here (channels hidden or not
  /// arrived yet) what [base] says is kept: it has not been removed.
  SyncState _local(Map<String, ChannelNode> nodes, SyncState base) {
    final ids = {for (final e in nodes.entries) e.value.key: e.key};
    final favorites = <String, List<String>>{};
    for (final l in library.favoriteLists) {
      if (favorites.containsKey(l.name)) continue;
      final known = [
        for (final k in library.favoriteKeys(l.id)) ?ids[k],
        for (final id in base.favorites[l.name] ?? const <String>[])
          if (!nodes.containsKey(id)) id,
      ];
      // A list without server channels concerns this device only.
      if (known.isEmpty && !base.favorites.containsKey(l.name)) continue;
      favorites[l.name] = known;
    }
    final byKey = {for (final e in ids.entries) e.key.value: e.value};
    Map<String, Map<String, Object?>> unknown(
      Map<String, Map<String, Object?>> all,
    ) => {
      for (final MapEntry(:key, :value) in all.entries)
        if (!nodes.containsKey(value['channel']) && !_past(value)) key: value,
    };
    return SyncState(
      favorites: favorites,
      reminders: {
        ...unknown(base.reminders),
        for (final r in reminders.upcoming)
          if (byKey[r.channelKey] case final id?)
            '$id@${r.start.toUtc().toIso8601String()}': {
              ...r.toJson()..remove('channelKey'),
              'channel': id,
            },
      },
      series: {
        ...unknown(base.series),
        for (final s in reminders.series)
          if (byKey[s.channelKey] case final id?)
            '$id|${ReminderSeries.normalizeTitle(s.title)}': {
              ...s.toJson()..remove('channelKey'),
              'channel': id,
            },
      },
    );
  }

  static bool _past(Map<String, Object?> reminder) {
    final start = reminder['start'];
    final at = start is String ? DateTime.tryParse(start) : null;
    return at != null &&
        at.isBefore(DateTime.now().subtract(const Duration(minutes: 30)));
  }

  Future<void> _sync() async {
    final (:target, :nodes) = _channels();
    if (_closed || !_enabled || target == null || target.token.isEmpty) return;
    // The token is not written to disk: recognising it is enough.
    final owner = '${target.base}#${_fingerprint(target.token)}';
    if (owner != _owner) {
      _owner = owner;
      _base = const SyncState();
      _rev = null;
    }
    final base = _base;
    final local = _local(nodes, base);
    var rev = 0;
    try {
      final result = await ServerSync(target.base, target.token).update((
        remote,
      ) {
        // A server that has lost its state (0 = it never had one) did not
        // delete anything: what is here goes back there.
        final reborn = rev < (_rev ?? 1);
        final merged = SyncState.merge(
          reborn ? const SyncState() : base,
          local,
          remote,
        );
        return SyncState(
          favorites: merged.favorites,
          reminders: {
            for (final e in merged.reminders.entries)
              if (!_past(e.value)) e.key: e.value,
          },
          series: merged.series,
        );
      }, revision: (r) => rev = r);
      // If something changed here in the meantime, the next round starts from
      // there.
      if (_closed || !_enabled) return;
      final changed = !_local(nodes, base).sameAs(local);
      if (!changed) {
        await _apply(nodes, local, result);
        _base = result;
        _rev = rev;
        _save();
      } else {
        _soon();
      }
      final now = DateTime.now();
      _status = tr(
        'Last synchronised at ${now.hour}:${now.minute.toString().padLeft(2, '0')}',
        'Ultimo allineamento alle '
            '${now.hour}:${now.minute.toString().padLeft(2, '0')}',
      );
    } on ServerLinkException catch (e) {
      _status = e.message;
    } on Object catch (e) {
      debugPrint(
        tr(
          'Synchronisation failed: ${e.runtimeType}',
          'Sincronizzazione non riuscita: ${e.runtimeType}',
        ),
      );
      _status = tr(
        'Synchronisation failed: it will try again later',
        'Sincronizzazione non riuscita: riprovo più tardi',
      );
    }
    if (!_closed) notifyListeners();
  }

  Future<void> _apply(
    Map<String, ChannelNode> nodes,
    SyncState local,
    SyncState next,
  ) async {
    if (next.sameAs(local)) return;
    _applying = true;
    try {
      final serverKeys = {for (final n in nodes.values) n.key};
      for (final MapEntry(key: name, value: ids) in next.favorites.entries) {
        final listed = library.favoriteLists.where((l) => l.name == name);
        final listId =
            listed.firstOrNull?.id ?? await library.createFavoriteList(name);
        await library.setFavoriteKeys(
          listId,
          _arrange(library.favoriteKeys(listId), serverKeys, [
            for (final id in ids) ?nodes[id]?.key,
          ]),
        );
      }
      for (final l in library.favoriteLists.toList()) {
        if (next.favorites.containsKey(l.name) ||
            !local.favorites.containsKey(l.name)) {
          continue;
        }
        // Deleted elsewhere: only the channels that are not the server's stay
        // here.
        final own = library
            .favoriteKeys(l.id)
            .where((k) => !serverKeys.contains(k))
            .toList();
        if (own.isEmpty) {
          await library.deleteFavoriteList(l.id);
        } else {
          await library.setFavoriteKeys(l.id, own);
        }
      }
      _applyReminders(nodes, local, next);
    } finally {
      _applying = false;
    }
  }

  /// Channels from other sources keep their place; the server's are arranged as
  /// in [wanted].
  static List<ChannelKey> _arrange(
    List<ChannelKey> current,
    Set<ChannelKey> server,
    List<ChannelKey> wanted,
  ) {
    final next = [...wanted];
    return [
      for (final k in current)
        if (!server.contains(k))
          k
        else if (wanted.contains(k) && next.isNotEmpty)
          next.removeAt(0),
      ...next,
    ];
  }

  void _applyReminders(
    Map<String, ChannelNode> nodes,
    SyncState local,
    SyncState next,
  ) {
    ReminderSeries? seriesOf(Map<String, Object?> v) =>
        switch (nodes[v['channel']]) {
          final n? => ReminderSeries.fromJson({
            ...v,
            'channelKey': n.key.value,
          }),
          _ => null,
        };
    Reminder? reminderOf(Map<String, Object?> v) =>
        switch (nodes[v['channel']]) {
          final n? => Reminder.fromJson({...v, 'channelKey': n.key.value}),
          _ => null,
        };
    for (final e in local.series.entries) {
      if (next.series.containsKey(e.key)) continue;
      if (seriesOf(e.value) case final s?) reminders.removeSeries(s);
    }
    for (final e in next.series.entries) {
      if (local.series.containsKey(e.key)) continue;
      if (seriesOf(e.value) case final s?) reminders.addSeries(s);
    }
    for (final e in local.reminders.entries) {
      if (next.reminders.containsKey(e.key)) continue;
      if (reminderOf(e.value) case final r?) reminders.remove(r);
    }
    for (final e in next.reminders.entries) {
      if (local.reminders.containsKey(e.key)) continue;
      if (reminderOf(e.value) case final r?) reminders.add(r);
    }
  }

  /// Fingerprint (FNV-1a) to notice that the token has changed.
  static String _fingerprint(String s) {
    var h = 0x811c9dc5;
    for (final c in s.codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0xffffffff;
    }
    return h.toRadixString(16);
  }

  /// After a restore the data here is older: without the shared state it merges
  /// with the other devices instead of taking away from them what the backup
  /// lacked.
  static void forgetBase(File file) {
    if (!file.existsSync()) return;
    var enabled = true;
    try {
      enabled =
          (jsonDecode(file.readAsStringSync()) as Map)['enabled'] != false;
    } on Object {
      // Broken file: it stays on.
    }
    file.writeAsStringSync(jsonEncode({'enabled': enabled}));
  }

  void _load() {
    try {
      if (file case final f? when f.existsSync()) {
        final data = jsonDecode(f.readAsStringSync());
        if (data is! Map<String, Object?>) return;
        _enabled = data['enabled'] != false;
        _owner = data['owner'] as String?;
        _base = SyncState.fromJson(data['base']);
        _rev = data['rev'] as int?;
      }
    } on Object {
      // Start over by merging everything: nothing gets lost.
    }
  }

  void _save() {
    final f = file;
    if (f == null) return;
    try {
      f.parent.createSync(recursive: true);
      File('${f.path}.tmp')
        ..writeAsStringSync(
          jsonEncode({
            'enabled': _enabled,
            'owner': ?_owner,
            // Reminders in memory only will be the old ones next time: compared
            // with this base, the new ones would look removed.
            if (!reminders.lost || reminders.file != null) ...{
              'base': _base.toJson(),
              'rev': ?_rev,
            },
          }),
          flush: true,
        )
        ..renameSync(f.path);
    } on FileSystemException {
      // Holds for this session.
    }
  }

  @override
  void dispose() {
    _closed = true;
    _timer.cancel();
    _pending?.cancel();
    library.removeListener(_onChange);
    reminders.removeListener(_onChange);
    super.dispose();
  }
}
