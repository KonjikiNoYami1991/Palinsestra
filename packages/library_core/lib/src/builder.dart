// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'filter.dart';
import 'model.dart';
import 'normalize.dart';
import 'rules.dart';
import 'source.dart';
import 'source_rules.dart';

/// Costruisce la [ChannelLibrary] a partire dalle playlist già lette.
///
/// Principi:
/// - **ordine della playlist**: sorgenti per priorità (poi ordine di elenco),
///   dentro ogni sorgente l'ordine delle voci; gruppi, canali e varianti
///   compaiono nell'ordine della loro prima apparizione. Mai riordinare;
/// - **playlist separate**: ogni sorgente ha i suoi gruppi e canali; se le
///   unità sono più d'una, ciascuna diventa un gruppo di primo livello col
///   nome della playlist. Per mischiare più playlist si crea una playlist
///   derivata (`derived.dart`): è una sorgente come le altre;
/// - dentro un'unità, i gruppi con lo stesso nome vengono uniti;
/// - nello stesso gruppo, le voci dello stesso canale diventano un nodo:
///   stesso `tvg-id`, oppure stesso nome normalizzato se i `tvg-id` non sono
///   in conflitto, oppure conferma dell'utente;
/// - lo stesso canale in gruppi diversi resta in ognuno (stessa chiave).
class LibraryBuilder {
  const LibraryBuilder([this.rules = const LibraryRules()]);

  final LibraryRules rules;

  ChannelLibrary build(List<LoadedPlaylist> playlists) {
    final norm = rules.normalizer;
    final root = GroupNode('', '', const [], '');
    final buckets = <GroupNode, List<ChannelVariant>>{root: []};

    final ordered =
        [for (var i = 0; i < playlists.length; i++) (i, playlists[i])]
          ..sort((a, b) {
            final p = a.$2.source.priority.compareTo(b.$2.source.priority);
            return p != 0 ? p : a.$1.compareTo(b.$1);
          });

    // Unità (sorgente singola o unione scelta dall'utente) in ordine di
    // priorità; con più unità ognuna ha il suo gruppo di primo livello.
    final unitNames = <String, List<String>>{};
    for (final (_, pl) in ordered) {
      if (!pl.source.enabled) continue;
      unitNames.putIfAbsent(pl.source.id, () => []).add(pl.source.name);
    }
    final unitRoots = <String, GroupNode>{};
    if (unitNames.length > 1) {
      final used = <String, int>{};
      for (final MapEntry(key: unit, value: names) in unitNames.entries) {
        var name = names.join(' + ');
        final n = used[name] = (used[name] ?? 0) + 1;
        if (n > 1) name = '$name ($n)';
        final key = '${GroupNode.unitKeyPrefix}$unit';
        final g = GroupNode(name, key, [name], key, unit: unit);
        root.groups.add(g);
        buckets[g] = [];
        unitRoots[unit] = g;
      }
    }

    // Sottogruppi per chiave: con migliaia di gruppi non si scorre l'elenco.
    final children = <GroupNode, Map<String, GroupNode>>{};
    var order = 0;
    for (final (_, pl) in ordered) {
      if (!pl.source.enabled) continue;
      final top = unitRoots[pl.source.id] ?? root;
      final seen = <String, int>{};
      final filter = rules.sourceFilters[pl.source.id] ?? SourceFilter.none;
      final auto = rules.sourceRules[pl.source.id] ?? const <SourceRule>[];
      final defaults = pl.document.headerAttributes;
      for (final entry in pl.document.entries) {
        final title = entry.title;
        final ordinal = seen[title] ?? 0;
        seen[title] = ordinal + 1;
        final key = VariantKey(pl.source.id, title, ordinal);
        if (!filter.isEmpty &&
            filter.excludes(key, groupPathKeyOf(entry.group))) {
          continue;
        }
        var group = entry.group;
        if (auto.isNotEmpty) {
          final out = applyRules(auto, entry);
          if (out.hidden) continue;
          group = out.group;
        }
        final variant = ChannelVariant(
          source: pl.source,
          entry: entry,
          key: key,
          order: order++,
          nameKey: norm.channelKey(title),
          excludedFromFailover: rules.excludedFromFailover.contains(key),
          epgIdOverride: rules.epgLinks[key],
          playlistDefaults: defaults,
        );
        var g = top;
        for (final seg in splitGroupPathFor(group)) {
          final k = norm.groupKey(seg);
          var child = (children[g] ??= {for (final c in g.groups) c.key: c})[k];
          if (child == null) {
            child = GroupNode(seg, k, [
              ...g.path,
              seg,
            ], g.isRoot ? k : '${g.pathKey}${GroupNode.pathKeySeparator}$k');
            g.groups.add(child);
            children[g]![k] = child;
            buckets[child] = [];
          }
          g = child;
        }
        buckets[g]!.add(variant);
      }
    }

    for (final MapEntry(key: group, value: variants) in buckets.entries) {
      final nodes = _groupVariants(variants);
      final chains = <String, List<String>>{};
      for (final n in nodes) {
        for (final v in n.variants) {
          v
            ..routeChannel = RouteTarget.channel(n.key)
            ..routeGroups = chains[v.source.id] ??= RouteTarget.chain(
              v.source.id,
              group.pathKey,
            );
        }
      }
      final saved =
          rules.customOrders[group.pathKey] ??
          rules.customOrders[_legacyOrderKey(group.pathKey, unitNames.keys)];
      group.channels.addAll(
        saved == null ? nodes : applyCustomOrder(nodes, saved),
      );
    }
    // Playlist in attesa di scelta o tutta esclusa: niente cartella vuota.
    root.groups.removeWhere(
      (g) => g.unit != null && g.groups.isEmpty && g.channels.isEmpty,
    );
    return ChannelLibrary(root, norm);
  }

  /// Ordini salvati quando le unità erano diverse (una sola playlist ↔ più
  /// playlist): stessa chiave con o senza il prefisso dell'unità.
  static String _legacyOrderKey(String pathKey, Iterable<String> units) {
    const sep = GroupNode.pathKeySeparator;
    if (pathKey.startsWith(GroupNode.unitKeyPrefix)) {
      final i = pathKey.indexOf(sep);
      return i < 0 ? '' : pathKey.substring(i + 1);
    }
    return units.length == 1
        ? '${GroupNode.unitKeyPrefix}${units.first}$sep$pathKey'
        : pathKey;
  }

  List<String> splitGroupPathFor(String? raw) =>
      splitGroupPath(raw, rules.groupSeparators);

  /// `GroupNode.pathKey` del gruppo in cui finisce una voce con `group-title`
  /// [raw] (la radice ha chiave vuota).
  String groupPathKeyOf(String? raw) =>
      splitGroupPathFor(raw)
          .map(rules.normalizer.groupKey)
          .join(GroupNode.pathKeySeparator);

  /// Unisce le varianti di un gruppo in nodi (in ordine di prima apparizione).
  List<ChannelNode> _groupVariants(List<ChannelVariant> vs) {
    final uf = _UnionFind(vs.length, [for (final v in vs) v.tvgId]);
    final split = [for (final v in vs) rules.splitVariants.contains(v.key)];
    final byId = <String, int>{};
    final byName = <String, int>{};
    for (var i = 0; i < vs.length; i++) {
      if (split[i]) continue;
      final id = vs[i].tvgId;
      if (id != null) {
        // Lo stesso id su nomi diversi (`Sports 1` e `Sports 2`) è un errore
        // della lista: sono canali diversi.
        final same = '$id\n${rules.normalizer.identityKey(vs[i].title)}';
        final j = byId[same];
        if (j == null) {
          byId[same] = i;
        } else {
          uf.union(i, j, force: true);
        }
      }
      final j = byName[vs[i].nameKey];
      if (j == null) {
        byName[vs[i].nameKey] = i;
      } else {
        // Stesso nome ma `tvg-id` diversi = canali diversi (es. regionali).
        uf.union(i, j);
      }
    }
    _applyLinks(vs, uf, (i) => !split[i]);

    final members = <int, List<ChannelVariant>>{};
    for (var i = 0; i < vs.length; i++) {
      members.putIfAbsent(uf.find(i), () => []).add(vs[i]);
    }
    final ids = <String>{};
    return [for (final list in members.values) _makeNode(list, ids)];
  }

  /// [ids]: `tvg-id` già usati come chiave nel gruppo; il secondo canale con lo
  /// stesso id si riconosce dal nome.
  ChannelNode _makeNode(List<ChannelVariant> vs, Set<String> ids) {
    final first = vs.first;
    final ChannelKey key;
    if (vs.length == 1 && rules.splitVariants.contains(first.key)) {
      key = ChannelKey.variant(first.key);
    } else {
      final id = vs.map((v) => v.tvgId).nonNulls.firstOrNull;
      key = id != null && ids.add(id)
          ? ChannelKey.tvgId(id)
          : ChannelKey.name(first.nameKey, first.source.id);
    }
    // Prima le varianti che si vedono da ovunque.
    if (vs.length > 1 && vs.any((v) => v.geoBlocked)) {
      vs = [
        ...vs.where((v) => !v.geoBlocked),
        ...vs.where((v) => v.geoBlocked),
      ];
    }
    final preferred = rules.preferredVariants[key];
    if (preferred != null) {
      final i = vs.indexWhere((v) => v.key == preferred);
      if (i > 0) vs.insert(0, vs.removeAt(i));
    }
    // Classi di failover: solo `tvg-id` uguale o conferma dell'utente.
    final uf = _UnionFind(vs.length, const []);
    final byId = <String, int>{};
    for (var i = 0; i < vs.length; i++) {
      final id = vs[i].tvgId;
      if (id == null) continue;
      final j = byId.putIfAbsent(id, () => i);
      if (j != i) uf.union(i, j, force: true);
    }
    _applyLinks(vs, uf, (_) => true);
    for (var i = 0; i < vs.length; i++) {
      vs[i].failoverClass = uf.find(i);
    }
    return ChannelNode(key, vs);
  }

  void _applyLinks(
    List<ChannelVariant> vs,
    _UnionFind uf,
    bool Function(int) allowed,
  ) {
    for (final link in rules.confirmedLinks) {
      int? first;
      for (var i = 0; i < vs.length; i++) {
        if (!allowed(i) || !link.contains(vs[i].key)) continue;
        if (first == null) {
          first = i;
        } else {
          uf.union(i, first, force: true);
        }
      }
    }
  }
}

/// Applica un ordine personalizzato salvato ([saved], chiavi dei canali) ai
/// nodi di un gruppo in ordine di playlist ([nodes]).
///
/// I canali presenti in [saved] seguono quell'ordine; quelli nuovi (comparsi
/// dopo il salvataggio) si inseriscono subito dopo il canale che li precede
/// nella playlist, cioè vicino ai loro "vicini" originali, e non in fondo.
/// Le chiavi salvate di canali spariti vengono ignorate (e tornano a valere
/// se il canale ricompare).
List<ChannelNode> applyCustomOrder(
  List<ChannelNode> nodes,
  List<ChannelKey> saved,
) {
  final byKey = <ChannelKey, List<ChannelNode>>{};
  for (final n in nodes) {
    byKey.putIfAbsent(n.key, () => []).add(n);
  }
  final result = <ChannelNode>[];
  final placed = <ChannelNode>{};
  for (final k in saved) {
    final queue = byKey[k];
    if (queue == null || queue.isEmpty) continue;
    final n = queue.removeAt(0);
    result.add(n);
    placed.add(n);
  }
  var head = 0; // un canale nuovo in testa alla playlist va in testa
  for (var i = 0; i < nodes.length; i++) {
    final n = nodes[i];
    if (placed.contains(n)) continue;
    if (i == 0) {
      result.insert(head++, n);
    } else {
      result.insert(result.indexOf(nodes[i - 1]) + 1, n);
    }
    placed.add(n);
  }
  return result;
}

/// Union-find che tiene traccia dei `tvg-id` di ogni insieme, per rifiutare
/// le unioni (non forzate) tra canali con `tvg-id` diversi.
class _UnionFind {
  _UnionFind(int n, List<String?> ids)
    : _parent = List.generate(n, (i) => i),
      _ids = List.generate(
        n,
        (i) => {if (i < ids.length && ids[i] != null) ids[i]!},
      );

  final List<int> _parent;
  final List<Set<String>> _ids;

  int find(int i) {
    while (_parent[i] != i) {
      _parent[i] = _parent[_parent[i]];
      i = _parent[i];
    }
    return i;
  }

  /// Unisce; la radice resta quella con l'indice minore (prima apparizione).
  bool union(int a, int b, {bool force = false}) {
    var ra = find(a), rb = find(b);
    if (ra == rb) return true;
    final merged = {..._ids[ra], ..._ids[rb]};
    if (!force && merged.length > 1) return false;
    if (rb > ra) (ra, rb) = (rb, ra);
    _parent[ra] = rb;
    _ids[rb] = merged;
    return true;
  }
}
