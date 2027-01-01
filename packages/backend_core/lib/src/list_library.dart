// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:epg_core/epg_core.dart' show EpgSource;
import 'package:library_core/library_core.dart';

import 'backend.dart';

/// The playlists of whoever is managed from outside or keeps them equal with
/// other devices, with the choices that only affect the view (group order and
/// numbers): the app's `LibraryController`, or the server.
abstract interface class ListLibrary {
  Backend get backend;

  /// `null` until the playlists have been read.
  ChannelLibrary? get library;
  List<PlaylistSource> get sources;
  bool get loading;
  Map<String, String> get errors;
  SourceStatus? statusOf(String sourceId);

  /// Is it waiting for the user to choose what to import?
  bool isPending(String sourceId);

  /// Parent group (`pathKey`) → children's keys in the chosen order.
  Map<String, List<String>> get groupOrder;
  void setGroupOrder(Map<String, List<String>> order);

  /// Channel key → number given by the user.
  Map<String, int> get numbers;
  void setNumbers(Map<String, int> numbers);
  num? numberOf(ChannelNode c);

  Future<ImportPreview?> importPreview(String sourceId);
  Future<SourceFilter> sourceFilter(String sourceId);
  Future<void> applyImportChoice(String sourceId, SourceFilter filter);
  Future<void> setChannelOrders(Map<String, List<ChannelKey>> orders);

  /// Adds a playlist (the link's credentials are kept apart) and reads it. With
  /// [choose] nothing gets in until [applyImportChoice].
  Future<String> addSource({
    required String name,
    required String location,
    bool choose = false,
    String? id,
  });
  Future<void> editSource(PlaylistSource source);
  Future<void> removeSource(String id);
  Future<void> placeSource(String id, int j);
  Future<void> refreshNow({String? sourceId});
  Future<void> setSourceRules(String sourceId, List<SourceRule> rules);

  /// XMLTV guides, those of the playlists included.
  Future<List<EpgSource>> guides();

  /// The reason if it cannot (`null` = added). [mirrors]: the same guide on
  /// other servers, without credentials.
  Future<String?> addGuide({
    required String name,
    required String location,
    List<String> mirrors = const [],
  });
  Future<void> removeGuide(String name);
}
