// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:epg_core/epg_core.dart';
import 'package:library_core/library_core.dart';
import 'package:storage_core/language.dart';

import 'json_file.dart';

/// The server's playlists, with the order of the groups and the channel
/// numbers: like the app's `LibraryController`, but without an interface.
final class ServerLists implements ListLibrary {
  ServerLists(
    this.backend,
    this._file,
    this._log, {
    required this.apply,
    required this.changed,
    required this.sourcesChanged,
  }) {
    if (readJsonFile(_file, _log) case final Map<String, Object?> data) {
      if (data['groupOrder'] case final Map<String, Object?> order) {
        _groupOrder = {
          for (final MapEntry(:key, :value) in order.entries)
            if (value is List) key: value.whereType<String>().toList(),
        };
      }
      if (data['numbers'] case final Map<String, Object?> numbers) {
        _numbers = {
          for (final MapEntry(:key, :value) in numbers.entries)
            if (value is int) key: value,
        };
      }
      view.read(data['lists']);
    }
    view.history = history;
    backend.author = 'Palinsestra Server';
  }

  @override
  final Backend backend;
  final File _file;
  final void Function(String message) _log;

  /// Brings an update to the whole server, which then calls [take].
  final void Function(LibraryUpdate update) apply;

  /// The order or the numbers have changed.
  final void Function() changed;

  /// A playlist was added, removed or edited.
  final void Function() sourcesChanged;

  late final view = RemoteView(this, Lcn(log: _log));
  late final records = ListRecords(this, view, save);
  late final manager = ListManager(
    this,
    view,
    device: 'Palinsestra Server',
    save: save,
    log: _log,
  );

  late final history = ListHistory(view, save: save, log: _log);

  LibraryUpdate? _latest;
  ChannelLibrary? _library;
  Map<String, List<String>> _groupOrder = const {};
  Map<String, int> _numbers = const {};

  void take(LibraryUpdate u) {
    _latest = u;
    if (u.library case final library?) {
      final before = _library?.only;
      _library = library;
      final order = rekeyGroups(_groupOrder, library, before: before);
      if (order.keys.toSet().difference(_groupOrder.keys.toSet()).isNotEmpty) {
        _groupOrder = order;
        unawaited(save());
      }
    }
    manager.follow();
    history.changed();
  }

  Future<void> save() async => writeJsonFile(_file, {
    'groupOrder': _groupOrder,
    'numbers': _numbers,
    'lists': view.toJson(),
  });

  @override
  ChannelLibrary? get library => _library;
  @override
  List<PlaylistSource> get sources => _latest?.sources ?? const [];
  @override
  bool get loading => _latest == null;
  @override
  Map<String, String> get errors => _latest?.errors ?? const {};
  @override
  SourceStatus? statusOf(String sourceId) => _latest?.statuses[sourceId];
  @override
  bool isPending(String sourceId) =>
      _latest?.pending.contains(sourceId) ?? false;

  @override
  Map<String, List<String>> get groupOrder => Map.unmodifiable(_groupOrder);

  @override
  void setGroupOrder(Map<String, List<String>> order) {
    if (_library case final library?) order = rekeyGroups(order, library);
    _groupOrder = {
      for (final MapEntry(:key, :value) in order.entries)
        if (value.isNotEmpty) key: List.unmodifiable(value),
    };
    unawaited(save());
    changed();
    history.changed();
  }

  @override
  Map<String, int> get numbers => Map.unmodifiable(_numbers);

  @override
  void setNumbers(Map<String, int> numbers) {
    _numbers = Map.of(numbers);
    unawaited(save());
    changed();
    history.changed();
  }

  @override
  num? numberOf(ChannelNode c) => ChannelNumbers(_numbers).of(c);

  @override
  Future<ImportPreview?> importPreview(String sourceId) =>
      backend.importPreview(sourceId);

  @override
  Future<SourceFilter> sourceFilter(String sourceId) =>
      backend.sourceFilter(sourceId);

  @override
  Future<void> applyImportChoice(String sourceId, SourceFilter filter) async =>
      apply(await backend.setSourceFilter(sourceId, filter));

  @override
  Future<void> setChannelOrders(Map<String, List<ChannelKey>> orders) async {
    if (orders.isNotEmpty) apply(await backend.setCustomOrders(orders));
  }

  /// Links only: files of the server are not opened from devices.
  Future<String> _location(String id, String raw) async {
    final text = directDownloadUrl(raw.trim());
    if (!isRemoteUrl(text)) {
      throw RemoteRefused(
        tr('Invalid playlist address', 'Indirizzo della playlist non valido'),
      );
    }
    if (SourceCredentials.placeholder.hasMatch(text)) return text;
    final extracted = extractCredentials(text);
    if (extracted.credentials case final c?) {
      await backend.credentials.write(id, c);
    }
    return extracted.template;
  }

  @override
  Future<String> addSource({
    required String name,
    required String location,
    bool choose = false,
    String? id,
  }) async {
    id ??= 's${DateTime.now().microsecondsSinceEpoch}';
    final saved = await _location(id, location);
    await backend.saveSource(
      PlaylistSource(
        id: id,
        name: name.trim().isEmpty
            ? Uri.tryParse(saved)?.host ?? 'Playlist'
            : name.trim(),
        kind: SourceKind.url,
        location: saved,
        priority: sources.length,
        refreshInterval: YoutubeChannel.isLink(saved)
            ? YoutubeChannel.refresh
            : const Duration(hours: 12),
      ),
    );
    if (choose) {
      apply(await backend.setSourceFilter(id, const SourceFilter.pending()));
    }
    await refreshNow(sourceId: id);
    sourcesChanged();
    return id;
  }

  @override
  Future<void> editSource(PlaylistSource source) async {
    if (source.kind == SourceKind.url) {
      source = source.copyWith(
        location: await _location(source.id, source.location),
      );
    }
    apply(await backend.editSource(source));
    sourcesChanged();
  }

  @override
  Future<void> removeSource(String id) async {
    apply(await backend.removeSource(id));
    sourcesChanged();
  }

  @override
  Future<void> placeSource(String id, int j) async {
    final ids = [for (final s in sources) s.id];
    if (!ids.remove(id)) return;
    ids.insert(j < 0 || j > ids.length ? ids.length : j, id);
    apply(await backend.reorderSources(ids));
  }

  @override
  Future<void> setSourceRules(String sourceId, List<SourceRule> rules) async =>
      apply(await backend.setSourceRules(sourceId, rules));

  @override
  Future<List<EpgSource>> guides() async => [
    for (final g in await backend.guides())
      if (g.feed != null) g,
  ];

  @override
  Future<String?> addGuide({
    required String name,
    required String location,
    List<String> mirrors = const [],
  }) async {
    final title = name.trim().isEmpty
        ? Uri.tryParse(location.trim())?.host ?? tr('Guide', 'Guida')
        : name.trim();
    if (title.contains('/') || AppServices.isPlaylistGuide(title)) {
      return tr('Name not allowed', 'Nome non ammesso');
    }
    if ((await backend.guides()).any((g) => g.name == title)) {
      return tr(
        'There is already a guide with this name: choose another one',
        'C\'è già una guida con questo nome: scegline un altro',
      );
    }
    await backend.saveGuide(
      EpgFeed(
        name: title,
        kind: EpgFeedKind.url,
        location: await _location(
          AppServices.epgCredentialKey(title),
          location,
        ),
        refreshInterval: const Duration(hours: 12),
        mirrors: mirrors,
      ),
    );
    return null;
  }

  @override
  Future<void> removeGuide(String name) => backend.removeGuide(name);

  @override
  Future<void> refreshNow({String? sourceId}) async =>
      apply(await backend.refreshNow(sourceId: sourceId));
}
