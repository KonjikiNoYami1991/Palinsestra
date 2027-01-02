// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:math';

import 'package:library_core/library_core.dart';
import 'package:storage_core/language.dart';

import 'lcn.dart';
import 'list_history.dart';
import 'list_library.dart';

/// Error to show to whoever is managing the playlists: never with addresses.
class RemoteRefused implements Exception {
  const RemoteRefused(this.message);
  final String message;
}

/// [keys] with those of [first] that still exist at the front.
List<T> ordered<T>(List<T> keys, List<T> first) {
  final there = {...keys};
  return [
    for (final k in first)
      if (there.remove(k)) k,
    for (final k in keys)
      if (there.contains(k)) k,
  ];
}

/// New beginning of the order of [keys] with [key] at place [to] (-1 = at the
/// end).
///
/// An order is the list of only the entries brought to the front, up to the
/// last one touched: the others follow the playlist, and new ones end up at the
/// end by themselves. As in `tv/webos/service/view.js`.
List<T> placed<T>(List<T> keys, List<T> first, T key, int to) {
  final now = ordered(keys, first);
  final from = now.indexOf(key);
  if (from < 0) return first;
  final end = to < 0 ? now.length - 1 : min(to, now.length - 1);
  now
    ..removeAt(from)
    ..insert(end, key);
  final there = {...keys};
  final kept = first.where(there.contains).length;
  return shortest(keys, now.sublist(0, max(kept, max(from, end) + 1)));
}

/// Removes from the end of [all] what is already in the order of [keys].
List<T> shortest<T>(List<T> keys, List<T> all) {
  var n = all.length;
  while (n > 0) {
    final head = {...all.take(n - 1)};
    if (keys.firstWhere((k) => !head.contains(k)) != all[n - 1]) break;
    n--;
  }
  return all.sublist(0, n);
}

/// Groups and channels of the playlists as seen from another device: what to
/// show and in which order. It uses the same choices as the app's interface
/// (import, order of groups and channels, numbers), so edits show on both
/// sides.
class RemoteView {
  RemoteView(this.library, this.lcn);

  final ListLibrary library;
  final Lcn lcn;

  /// VPN choice to show next to a target (`{}` if there is none).
  Map<String, Object?> Function(String? target)? ruleOf;

  /// Version history; `null` if there is none here.
  ListHistory? history;

  /// Playlists in LCN order: identifier → order and groups (`pathKey` inside the
  /// playlist) later reordered by hand.
  final lists = <String, ({String sort, Set<String> manual})>{};

  static const _sep = GroupNode.pathKeySeparator;
  static const _page = 200;

  /// Last preview: with a huge list redoing it for every page would be slow.
  ({String id, DateTime? at, ImportPreview preview})? _last;

  /// Groups renamed by the automatic rules: `pathKey` in the playlist → key and
  /// name in the library. For each playlist, redone at every read.
  final _renamed = <String, Map<String, ({String key, String name})>>{};

  Future<void> _readRules(String id, ImportPreview preview) async {
    final rules = await library.backend.sourceRules(id);
    _renamed[id] = {
      if (rules.any((r) => r.enabled))
        for (final g in preview.root.allGroups) g.pathKey: ?_renaming(rules, g),
    };
  }

  /// Where most of the channels of [g] go, if it does not stay where it is.
  static ({String key, String name})? _renaming(
    List<SourceRule> rules,
    ImportGroup g,
  ) {
    const builder = LibraryBuilder();
    final count = <String?, int>{};
    for (final i in g.items) {
      final out = applyRules(rules, i.entry);
      if (!out.hidden) count[out.group] = (count[out.group] ?? 0) + 1;
    }
    if (count.isEmpty) return null;
    final group = count.entries.reduce((a, b) => b.value > a.value ? b : a).key;
    final key = builder.groupPathKeyOf(group);
    return key == g.pathKey || key.isEmpty
        ? null
        : (key: key, name: builder.splitGroupPathFor(group).last);
  }

  /// Key of [g] in the group order.
  String _slotKey(String id, ImportGroup g) =>
      (_renamed[id]?[g.pathKey]?.key ?? g.pathKey).split(_sep).last;

  void read(Object? data) {
    if (data is! Map<String, Object?>) return;
    for (final MapEntry(:key, :value) in data.entries) {
      if (value
          case {'sort': final String sort, 'manual': final List<Object?> manual}
          when Lcn.isLcn(sort)) {
        lists[key] = (
          sort: sort,
          manual: {...manual.whereType<String>().map(GroupNode.ownPath)},
        );
      }
    }
  }

  Map<String, Object?> toJson() => {
    for (final MapEntry(:key, :value) in lists.entries)
      if (library.sources.any((s) => s.id == key))
        key: {
          'sort': value.sort,
          'manual': [...value.manual],
        },
  };

  String sortOf(String id) => lists[id]?.sort ?? 'list';

  // ------------------------------------------------------------------- reads

  Future<ImportPreview> _preview(String id) async {
    final at = library.statusOf(id)?.updatedAt;
    if (_last case final last? when last.id == id && last.at == at) {
      await _readRules(id, last.preview);
      return last.preview;
    }
    final preview = await library.importPreview(id);
    if (preview == null) {
      throw RemoteRefused(
        tr(
          'This playlist cannot be read: update it or check the link',
          'Questa playlist non si legge: aggiornala o controlla il link',
        ),
      );
    }
    _last = (id: id, at: at, preview: preview);
    await _readRules(id, preview);
    return preview;
  }

  /// The library folder with the playlist's groups: the root, or the playlist's
  /// own if the sources stay separate.
  GroupNode? _base(String id) {
    final root = library.library?.root;
    if (root == null) return null;
    final units = root.groups.where((g) => g.unit != null);
    if (units.isEmpty) return root;
    return units.where((g) => g.unit == id).firstOrNull;
  }

  static String _join(String base, String key) =>
      base.isEmpty || key.isEmpty ? '$base$key' : '$base$_sep$key';

  GroupNode? _node(String id, String pathKey) {
    var g = _base(id);
    if (pathKey.isEmpty) return g;
    final now = _renamed[id]?[pathKey]?.key ?? pathKey;
    for (final key in now.split(_sep)) {
      g = g?.groups.where((c) => c.key == key).firstOrNull;
    }
    return g;
  }

  static ImportGroup _group(ImportPreview preview, String pathKey) =>
      pathKey.isEmpty
      ? preview.root
      : preview.root.allGroups.where((g) => g.pathKey == pathKey).firstOrNull ??
            (throw RemoteRefused(
              tr('This group is no longer there', 'Questo gruppo non c\'è più'),
            ));

  /// The loose channels of a group that also has subgroups are in a row apart,
  /// with its key and the separator at the end.
  static String _pathOf(String key) =>
      key.endsWith(_sep) ? key.substring(0, key.length - 1) : key;

  Future<List<_Row>> _rows(String id, String parent) async {
    final preview = await _preview(id);
    final g = _group(preview, parent);
    final selection = ImportSelection(preview, await library.sourceFilter(id));
    final own = g.items.length;
    // A rule can give several groups the same name.
    final byKey = <String, List<ImportGroup>>{};
    for (final c in g.groups) {
      (byKey[_slotKey(id, c)] ??= []).add(c);
    }
    return [
      for (final key in ordered([...byKey.keys], _groupOrder(id, parent)))
        for (final c in byKey[key]!)
          _Row(
            key: c.pathKey,
            name: switch (_renamed[id]?[c.pathKey]) {
              final now? => tr(
                '${now.name} (${c.name} in the list)',
                '${now.name} (${c.name} nella lista)',
              ),
              _ => c.name,
            },
            count: selection.totalOf(c),
            shown: selection.selectedOf(c) > 0,
            sub: c.groups.isNotEmpty,
            groups: {c.pathKey},
          ),
      if (own > 0)
        _Row(
          key: '$parent$_sep',
          name: g.isRoot
              ? tr('No group', 'Senza gruppo')
              : tr('${g.name}, loose channels', '${g.name}, canali sciolti'),
          count: own,
          shown: g.items.any((i) => selection.includes(i, g)),
          items: {for (final i in g.items) i.key},
        ),
    ];
  }

  List<String> _groupOrder(String id, String parent) {
    final base = _base(id);
    if (base == null) return const [];
    return library.groupOrder[_join(base.pathKey, parent)] ?? const [];
  }

  static String _parent(Map<String, Object?> data) => switch (data['in']) {
    final String s => s,
    _ => '',
  };

  static List<T> _matching<T>(
    List<T> all,
    Map<String, Object?> data,
    String Function(T) nameOf,
  ) {
    const norm = NameNormalizer();
    final q = data['q'];
    final words = norm
        .channelKey(q is String ? q : '')
        .split(' ')
        .where((w) => w.isNotEmpty);
    if (words.isEmpty) return all;
    return [
      for (final x in all)
        if (norm.channelKey(nameOf(x)) case final name
            when words.every(name.contains))
          x,
    ];
  }

  static Iterable<T> _slice<T>(List<T> all, Map<String, Object?> data) => all
      .skip(switch (data['from']) {
        final int n when n > 0 => n,
        _ => 0,
      })
      .take(_page);

  Future<Map<String, Object?>> groups(
    String id,
    Map<String, Object?> data,
  ) async {
    final all = await _rows(id, _parent(data));
    final found = _matching(all, data, (r) => r.name);
    return {
      'total': found.length,
      'of': all.length,
      'shown': all.where((r) => r.shown).length,
      'items': [
        for (final r in _slice(found, data))
          {
            'key': r.key,
            'name': r.name,
            'count': r.count,
            'shown': r.shown,
            if (r.sub) 'sub': true,
            ...?ruleOf?.call(groupTarget(id, r.key)?.$1),
          },
      ],
    };
  }

  /// Target and name of a group for the VPN; `null` if it is hidden.
  (String, String)? groupTarget(String id, String key) {
    final node = _node(id, _pathOf(key));
    final target = node == null ? null : RouteTarget.group(node);
    return target == null ? null : (target, node!.name);
  }

  (String, String)? channelTarget(String id, String group, String key) {
    final c = _node(
      id,
      _pathOf(group),
    )?.channels.where((c) => c.key.value == key).firstOrNull;
    return c == null ? null : (RouteTarget.channel(c.key), c.name);
  }

  Future<Map<String, Object?>> channels(
    String id,
    Map<String, Object?> data,
  ) async {
    final path = _pathOf(_text(data['group']));
    final g = _group(await _preview(id), path);
    final table = lcn.table(lists[id]?.sort);
    final all = [
      for (final c in _node(id, path)?.channels ?? const <ChannelNode>[])
        (
          key: c.key.value,
          name: c.name,
          number: library.numberOf(c),
          // In LCN order, whoever has neither a digital terrestrial number nor
          // one chosen by hand: web-only, satellite-only or not recognised.
          nolcn:
              table != null &&
              _numberOf(c, table) == null &&
              !library.numbers.containsKey(c.key.value),
          variants: c.variants.length,
          geo: c.geoBlocked,
          drm: c.protection.code,
          shown: true,
        ),
    ];
    // A hidden group is not in the library, and neither is a hidden channel: at
    // least their names are shown, at the end.
    final whole = all.isEmpty;
    final selection = whole
        ? null
        : ImportSelection(await _preview(id), await library.sourceFilter(id));
    for (final (n, i) in g.items.indexed) {
      if (selection == null || !selection.includes(i, g)) {
        all.add((
          key: '$_sep$n',
          name: NameMarks.clean(i.title),
          number: null,
          nolcn: false,
          variants: 1,
          geo: NameMarks.geoBlocked(i.title),
          drm: null,
          shown: whole,
        ));
      }
    }
    final found = _matching(all, data, (c) => c.name);
    return {
      'name': g.isRoot ? tr('No group', 'Senza gruppo') : g.name,
      'total': found.length,
      'of': all.length,
      'items': [
        for (final c in _slice(found, data))
          {
            'key': c.key,
            'name': c.name,
            'number': c.number,
            if (c.variants > 1) 'variants': c.variants,
            if (c.geo) 'geo': true,
            'drm': ?c.drm,
            if (c.nolcn) 'nolcn': true,
            'shown': c.shown,
            ...?ruleOf?.call('c:${c.key}'),
          },
      ],
    };
  }

  static String _text(Object? v) => v is String ? v : '';

  // -------------------------------------------------------------------- sync

  /// The names of the playlist's groups and channels, as written: the same ones
  /// another device sees.
  static ({
    Map<String, String> groups,
    Map<VariantKey, ({String group, String name})> channels,
  })
  _names(ImportPreview preview) {
    final groups = <String, String>{};
    final channels = <VariantKey, ({String group, String name})>{};
    final seen = <String, int>{};
    for (final g in [preview.root, ...preview.root.allGroups]) {
      for (final i in g.items) {
        final raw = i.entry.group ?? '';
        groups[raw] = g.pathKey;
        final n = seen['$raw\n${i.title}'] ?? 0;
        seen['$raw\n${i.title}'] = n + 1;
        channels[i.key] = (group: raw, name: '${i.title}\n$n');
      }
    }
    return (groups: groups, channels: channels);
  }

  /// Channels of [g] in the initial order: the playlist's, or LCN.
  static List<ChannelNode> _natural(GroupNode g, LcnTable? table) {
    int first(ChannelNode c) => c.variants.map((v) => v.order).reduce(min);
    final all = [
      for (final c in g.channels)
        (table == null ? 0 : _numberOf(c, table) ?? 1000, first(c), c),
    ]..sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2);
    return [for (final (_, _, c) in all) c];
  }

  static VariantKey _head(ChannelNode c) =>
      c.variants.reduce((a, b) => a.order <= b.order ? a : b).key;

  /// What is shown of the playlist and in which order, as fields of a
  /// `ListRecord`. What cannot be known is missing.
  Future<ListRecord> choices(String id) async {
    final out = <String, Object?>{'sort': sortOf(id)};
    final ImportPreview preview;
    try {
      preview = await _preview(id);
    } on RemoteRefused {
      return out;
    }
    final names = _names(preview);
    final selection = ImportSelection(preview, await library.sourceFilter(id));
    final shown = {
      for (final g in [preview.root, ...preview.root.allGroups])
        for (final i in g.items)
          if (selection.includes(i, g)) i.entry.group ?? '',
    };
    out['hidden'] = [
      for (final raw in names.groups.keys)
        if (!shown.contains(raw)) raw,
    ]..sort();
    final base = _base(id);
    if (base == null) return out;

    final display = <String>[];
    void walk(ImportGroup g) {
      final byKey = {for (final c in g.groups) c.pathKey.split(_sep).last: c};
      for (final k in ordered([...byKey.keys], _groupOrder(id, g.pathKey))) {
        final c = byKey[k]!;
        display.addAll(
          names.groups.entries
              .where((e) => e.value == c.pathKey)
              .map((e) => e.key),
        );
        walk(c);
      }
    }

    final custom = library.groupOrder.keys.any(
      (k) =>
          base.isRoot && !k.startsWith(GroupNode.unitKeyPrefix) ||
          k == base.pathKey ||
          k.startsWith('${base.pathKey}$_sep'),
    );
    if (custom) walk(preview.root);
    out['groups'] = shortest(
      [
        for (final raw in names.groups.keys)
          if (raw.isNotEmpty) raw,
      ],
      [...display.where((raw) => raw.isNotEmpty)],
    );

    final table = lcn.table(lists[id]?.sort);
    final channels = <String, Object?>{};
    for (final g in _all(base)) {
      final natural = _natural(g, table);
      final moved = shortest(natural, g.channels);
      if (moved.isEmpty) continue;
      final raw = names.channels[_head(natural.first)]?.group;
      if (raw != null) {
        channels[raw] = [
          for (final c in moved) ?names.channels[_head(c)]?.name,
        ];
      }
    }
    out['channels'] = channels;
    return out;
  }

  /// Applies the fields of [r] that are present: the opposite of [choices].
  Future<void> choose(String id, ListRecord r) async {
    if (r['sort'] case final String s when s != sortOf(id)) await sort(id, s);
    final preview = await _preview(id);
    final names = _names(preview);
    if (r['hidden'] case final List<Object?> hidden) {
      final old = await library.sourceFilter(id);
      final now = ImportSelection(preview, old);
      // The choices on single channels of a visible group stay.
      final all = <String, Set<VariantKey>>{}, on = <String>{};
      for (final g in [preview.root, ...preview.root.allGroups]) {
        for (final i in g.items) {
          final raw = i.entry.group ?? '';
          (all[raw] ??= {}).add(i.key);
          if (now.includes(i, g)) on.add(raw);
        }
      }
      now
        ..apply(
          PickAction.exclude,
          items: {
            for (final raw in on)
              if (hidden.contains(raw)) ...all[raw]!,
          },
        )
        ..apply(
          PickAction.include,
          items: {
            for (final raw in all.keys)
              if (!on.contains(raw) && !hidden.contains(raw)) ...all[raw]!,
          },
        );
      await library.applyImportChoice(id, now.filter(newGroups: old.newGroups));
    }
    final base = _base(id);
    if (base == null) return;
    if (r['groups'] case final List<Object?> groups) {
      final slots = <String, List<String>>{};
      for (final raw in groups) {
        final path = names.groups[raw]?.split(_sep) ?? const <String>[];
        for (var i = 0; i < path.length; i++) {
          final slot = _join(base.pathKey, path.sublist(0, i).join(_sep));
          final keys = slots[slot] ??= [];
          if (!keys.contains(path[i])) keys.add(path[i]);
        }
      }
      library.setGroupOrder({
        for (final MapEntry(:key, :value) in library.groupOrder.entries)
          // The others, even if switched off.
          if (base.isRoot
              ? key.startsWith(GroupNode.unitKeyPrefix)
              : key != base.pathKey && !key.startsWith('${base.pathKey}$_sep'))
            key: value,
        ...slots,
      });
    }
    if (r['channels'] case final Map<Object?, Object?> channels) {
      final table = lcn.table(lists[id]?.sort);
      final orders = <String, List<ChannelKey>>{};
      for (final g in _all(base)) {
        final natural = _natural(g, table);
        final byName = {
          for (final c in natural)
            for (final v in c.variants)
              if (names.channels[v.key] case final n?) n.name: c,
        };
        final raw = names.channels[_head(natural.first)]?.group;
        final first = switch (channels[raw]) {
          final List<Object?> l => {for (final n in l) ?byName[n]},
          _ => const <ChannelNode>{},
        };
        final wanted = ordered(natural, [...first]);
        final manual = lists[id]?.manual, own = GroupNode.ownPath(g.pathKey);
        first.isEmpty ? manual?.remove(own) : manual?.add(own);
        var same = true;
        for (final (i, c) in wanted.indexed) {
          same = same && identical(c, g.channels[i]);
        }
        if (same) continue;
        orders[g.pathKey] = first.isEmpty && table == null
            ? const []
            : [for (final c in wanted) c.key];
      }
      await library.setChannelOrders(orders);
    }
  }

  // ------------------------------------------------------------------- edits

  /// Do the groups the provider will add show by themselves?
  Future<void> fresh(String id, bool shown) async {
    final now = await library.sourceFilter(id);
    final policy = shown ? NewGroupPolicy.include : NewGroupPolicy.exclude;
    if (now.newGroups == policy) return;
    await library.applyImportChoice(
      id,
      ImportSelection(await _preview(id), now).filter(newGroups: policy),
    );
  }

  /// Shows or hides a channel of `group`, with its versions.
  Future<void> _showChannel(
    String id,
    String group,
    String key,
    bool on,
  ) async {
    final path = _pathOf(group);
    final preview = await _preview(id);
    final items = _group(preview, path).items;
    final Set<VariantKey> keys;
    if (key.startsWith(_sep)) {
      final n = int.tryParse(key.substring(1)) ?? -1;
      keys = {if (n >= 0 && n < items.length) items[n].key};
    } else {
      final node = _node(
        id,
        path,
      )?.channels.where((c) => c.key.value == key).firstOrNull;
      final all = {for (final i in items) i.key};
      keys = {...?node?.variants.map((v) => v.key).where(all.contains)};
    }
    if (keys.isEmpty) {
      throw RemoteRefused(
        tr('This channel is no longer there', 'Questo canale non c\'è più'),
      );
    }
    final old = await library.sourceFilter(id);
    final selection = ImportSelection(preview, old)
      ..apply(on ? PickAction.include : PickAction.exclude, items: keys);
    await library.applyImportChoice(
      id,
      selection.filter(newGroups: old.newGroups),
    );
  }

  /// Shows or hides a group, those in `keys`, all those found with `q`, or a
  /// channel of `group`.
  Future<void> show(String id, Map<String, Object?> data) async {
    if (data['group'] case final String group) {
      return _showChannel(id, group, _text(data['key']), data['shown'] == true);
    }
    final all = await _rows(id, _parent(data));
    final key = data['key'];
    final rows = key is String
        ? all.where((r) => r.key == key).toList()
        : switch (data['keys']) {
            final List<Object?> keys => () {
              final wanted = keys.toSet();
              return all.where((r) => wanted.contains(r.key)).toList();
            }(),
            _ => _matching(all, data, (r) => r.name),
          };
    final old = await library.sourceFilter(id);
    final selection = ImportSelection(await _preview(id), old)
      ..apply(
        data['shown'] == true ? PickAction.include : PickAction.exclude,
        groups: {for (final r in rows) ...r.groups},
        items: {for (final r in rows) ...r.items},
      );
    await library.applyImportChoice(
      id,
      selection.filter(newGroups: old.newGroups),
    );
  }

  /// Takes a group, or a channel of `group`, to place `to` (-1 = at the end).
  Future<void> place(String id, Map<String, Object?> data) async {
    final key = _text(data['key']);
    final reset = data['reset'] == true;
    final to = switch (data['to']) {
      final int n => n,
      _ => 0,
    };
    if (data['group'] case final String group) {
      final path = _pathOf(group);
      final node = _node(id, path);
      if (node == null || node.channels.isEmpty) {
        throw RemoteRefused(
          tr(
            'This group is hidden: show it, then sort its channels',
            'Questo gruppo è nascosto: mostralo e poi ordina i suoi canali',
          ),
        );
      }
      final list = lists[id];
      if (reset) {
        final table = lcn.table(list?.sort);
        list?.manual.remove(GroupNode.ownPath(node.pathKey));
        await library.setChannelOrders({node.pathKey: const []});
        if (table != null) {
          await library.setChannelOrders({
            node.pathKey: _byNumber(_node(id, path) ?? node, table),
          });
        }
        return;
      }
      final now = [for (final c in node.channels) c.key];
      final from = now.indexWhere((k) => k.value == key);
      if (from < 0) {
        throw RemoteRefused(
          tr('This channel is no longer there', 'Questo canale non c\'è più'),
        );
      }
      final moved = now.removeAt(from);
      now.insert(to < 0 ? now.length : min(to, now.length), moved);
      list?.manual.add(GroupNode.ownPath(node.pathKey));
      await library.setChannelOrders({node.pathKey: now});
      return;
    }
    final base = _base(id);
    if (base == null) {
      throw RemoteRefused(
        tr(
          'This playlist has no visible groups: show at least one',
          'Questa playlist non ha gruppi visibili: mostrane almeno uno',
        ),
      );
    }
    final parent = _parent(data);
    final slot = _join(base.pathKey, parent);
    if (reset) {
      library.setGroupOrder({...library.groupOrder}..remove(slot));
      return;
    }
    if (key.endsWith(_sep)) {
      throw RemoteRefused(
        tr(
          'The channels without a group stay at the bottom',
          'I canali senza gruppo restano in fondo',
        ),
      );
    }
    final groups = _group(await _preview(id), parent).groups;
    final keys = {for (final c in groups) _slotKey(id, c)}.toList();
    final moving = groups.where((c) => c.pathKey == key).firstOrNull;
    if (moving == null) {
      throw RemoteRefused(
        tr('This group is no longer there', 'Questo gruppo non c\'è più'),
      );
    }
    library.setGroupOrder({
      ...library.groupOrder,
      slot: placed(
        keys,
        library.groupOrder[slot] ?? const [],
        _slotKey(id, moving),
        to,
      ),
    });
  }

  /// Initial order of the channels: `list` or an LCN, like `lcn:it/lazio`. It
  /// removes the manual one.
  Future<void> sort(String id, String sort) async {
    if (sort != 'list' && !Lcn.isLcn(sort)) {
      throw RemoteRefused(tr('Invalid order', 'Ordine non valido'));
    }
    if (sort != 'list') await lcn.update();
    final base = _base(id);
    final old = lcn.table(lists.remove(id)?.sort);
    final now = lcn.table(sort);
    if (now != null) lists[id] = (sort: sort, manual: {});
    if (base == null) return;
    final numbers = {...library.numbers};
    if (old != null) {
      // Only the numbers set from here: those typed by hand stay.
      for (final c in base.allChannels) {
        if (numbers[c.key.value] == _numberOf(c, old)) {
          numbers.remove(c.key.value);
        }
      }
    }
    _number(base.allChannels, now, numbers);
    library.setNumbers(numbers);
    await library.setChannelOrders({
      for (final g in _all(base)) g.pathKey: const [],
    });
    // Now the groups are as in the playlist again.
    final fresh = _base(id);
    if (now == null || fresh == null) return;
    await library.setChannelOrders({
      for (final g in _all(fresh))
        if (g.channels.any((c) => _numberOf(c, now) != null))
          g.pathKey: _byNumber(g, now),
    });
  }

  /// After an update it numbers the new channels of the playlists in LCN order.
  Future<void> follow() async {
    final orders = <String, List<ChannelKey>>{};
    final numbers = {...library.numbers};
    for (final MapEntry(key: id, value: list) in lists.entries) {
      final base = _base(id), table = lcn.table(list.sort);
      if (base == null || table == null) continue;
      for (final g in _all(base)) {
        final fresh = [
          for (final c in g.channels)
            if (!numbers.containsKey(c.key.value) &&
                _numberOf(c, table) != null)
              c,
        ];
        if (fresh.isEmpty) continue;
        _number(fresh, table, numbers);
        if (!list.manual.contains(GroupNode.ownPath(g.pathKey))) {
          orders[g.pathKey] = _byNumber(g, table);
        }
      }
    }
    if (numbers.length != library.numbers.length) library.setNumbers(numbers);
    await library.setChannelOrders(orders);
  }

  static Iterable<GroupNode> _all(GroupNode g) sync* {
    if (g.channels.isNotEmpty) yield g;
    for (final c in g.groups) {
      yield* _all(c);
    }
  }

  static int? _numberOf(ChannelNode c, LcnTable table) =>
      table.of(c.name, c.variants.first.tvgId);

  static void _number(
    Iterable<ChannelNode> channels,
    LcnTable? table,
    Map<String, int> numbers,
  ) {
    if (table == null) return;
    for (final c in channels) {
      if (_numberOf(c, table) case final n?) numbers[c.key.value] = n;
    }
  }

  /// First the channels with a number, in order; then the others as they were.
  static List<ChannelKey> _byNumber(GroupNode g, LcnTable table) {
    final all = [
      for (final (i, c) in g.channels.indexed)
        (_numberOf(c, table) ?? 1000, i, c.key),
    ]..sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2);
    return [for (final (_, _, key) in all) key];
  }
}

/// Row of the page: a group, or the loose channels of the open one.
class _Row {
  const _Row({
    required this.key,
    required this.name,
    required this.count,
    required this.shown,
    this.sub = false,
    this.groups = const {},
    this.items = const {},
  });

  final String key;
  final String name;
  final int count;
  final bool shown;
  final bool sub;
  final Set<String> groups;
  final Set<VariantKey> items;
}
