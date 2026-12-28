// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:epg_core/epg_core.dart' show EpgSource;
import 'package:library_core/library_core.dart';

import 'backend.dart';

/// Le playlist di chi si fa gestire da fuori o le tiene uguali con altri
/// dispositivi, con le scelte che valgono solo per la vista (ordine dei gruppi
/// e numeri): il `LibraryController` dell'app, o il server.
abstract interface class ListLibrary {
  Backend get backend;

  /// `null` finché le playlist non sono state lette.
  ChannelLibrary? get library;
  List<PlaylistSource> get sources;
  bool get loading;
  Map<String, String> get errors;
  SourceStatus? statusOf(String sourceId);

  /// Gruppo padre (`pathKey`) → chiavi dei figli nell'ordine scelto.
  Map<String, List<String>> get groupOrder;
  void setGroupOrder(Map<String, List<String>> order);

  /// Chiave del canale → numero dato dall'utente.
  Map<String, int> get numbers;
  void setNumbers(Map<String, int> numbers);
  num? numberOf(ChannelNode c);

  Future<ImportPreview?> importPreview(String sourceId);
  Future<SourceFilter> sourceFilter(String sourceId);
  Future<void> applyImportChoice(String sourceId, SourceFilter filter);
  Future<void> setChannelOrders(Map<String, List<ChannelKey>> orders);

  /// Aggiunge una playlist (le credenziali del link vanno a parte) e la legge.
  Future<String> addSource({
    required String name,
    required String location,
    String? id,
  });
  Future<void> editSource(PlaylistSource source);
  Future<void> removeSource(String id);
  Future<void> placeSource(String id, int j);
  Future<void> refreshNow({String? sourceId});
  Future<void> setSourceRules(String sourceId, List<SourceRule> rules);

  /// Guide XMLTV, quelle delle playlist comprese.
  Future<List<EpgSource>> guides();

  /// Il motivo se non si può (`null` = aggiunta).
  Future<String?> addGuide({required String name, required String location});
  Future<void> removeGuide(String name);
}
