// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';

import 'xtream.dart';

/// Playlist as told by the devices that keep themselves equal: `id` for whoever
/// owns it and the fields of [listFields]. A missing (or `null`) field is "I do
/// not know", never "empty":
///
/// - `name`, `enabled`, `guide`;
/// - `link`: `{type: m3u, url}` or `{type: xtream, server, username,
///   password}`;
/// - `sort`: `list` or an LCN order (`lcn:it/lazio`);
/// - `hidden`: `group-title`s of the hidden groups;
/// - `groups`: `group-title`s brought to the front;
/// - `channels`: `group-title` → channels brought to the front, as `name\nN` (N
///   = how many equal entries come before, in the same group).
typedef ListRecord = Map<String, Object?>;

const listFields = [
  'link',
  'name',
  'enabled',
  'guide',
  'sort',
  'hidden',
  'groups',
  'channels',
];

/// Recognises the same playlist on two devices: same Xtream server and user,
/// however the login is written, or same address.
String? listLinkKey(Object? link) {
  if (link is! Map) return null;
  final XtreamLogin? login;
  if (link['type'] == 'xtream') {
    final base = XtreamLogin.parse('${link['server']}');
    if (base == null) return null;
    login = XtreamLogin(base.base, '${link['username']}', '');
  } else {
    login = XtreamLogin.fromLink('${link['url']}');
  }
  if (login != null) {
    final b = login.base;
    return 'xtream ${b.host}:${b.port}${b.path} ${login.username}';
  }
  final u = Uri.tryParse('${link['url']}'.trim());
  return u == null || !u.hasAuthority ? null : 'm3u ${u.removeFragment()}';
}

/// A playlist present on both devices, with what each said about it the last
/// time they were equal. The two versions stay separate because each device
/// tells it in its own way: a device is always compared with itself.
class SyncPair {
  SyncPair(
    this.here,
    this.there, [
    this.hereBase = const {},
    this.thereBase = const {},
  ]);

  static SyncPair? fromJson(Object? data) => switch (data) {
    {
      'here': final String here,
      'there': final String there,
      'hereBase': final Map<String, Object?> hereBase,
      'thereBase': final Map<String, Object?> thereBase,
    } =>
      SyncPair(here, there, hereBase, thereBase),
    _ => null,
  };

  final String here;
  final String there;
  ListRecord hereBase;
  ListRecord thereBase;

  Map<String, Object?> toJson() => {
    'here': here,
    'there': there,
    'hereBase': hereBase,
    'thereBase': thereBase,
  };
}

/// What is remembered between one sync and the next with a device.
class SyncMemory {
  SyncMemory();

  factory SyncMemory.fromJson(Object? data) {
    final out = SyncMemory();
    if (data is! Map<String, Object?>) return out;
    List<Object?> all(String key) => switch (data[key]) {
      final List<Object?> l => l,
      _ => const [],
    };
    out
      ..pairs.addAll([for (final p in all('pairs')) ?SyncPair.fromJson(p)])
      ..apart.addAll(all('apart').whereType<String>())
      ..hereOrder = all('hereOrder').whereType<String>().toList()
      ..thereOrder = all('thereOrder').whereType<String>().toList();
    return out;
  }

  final List<SyncPair> pairs = [];

  /// Playlists the user wants on one side only.
  final Set<String> apart = {};
  List<String> hereOrder = const [];
  List<String> thereOrder = const [];

  /// The `id`s contain at most a source name: the credentials in the `link`s
  /// are removed, their fingerprint is enough to know whether they changed.
  Map<String, Object?> toJson() => {
    'pairs': [for (final p in pairs) p.toJson()],
    'apart': [...apart],
    'hereOrder': hereOrder,
    'thereOrder': thereOrder,
  };

  /// Takes note that [here] and [there] are now equal.
  ///
  /// While [plan], made on [hereSeen] and [thereSeen], was being carried out,
  /// someone else may have changed something else: of that it remembers how it
  /// was before, so the next comparison notices. True if this happened.
  /// Likewise for what one of the two refused ([SyncPlan.undone]): it stays to
  /// be done, without keeping back the rest.
  bool settle(
    List<ListRecord> here,
    List<ListRecord> there,
    String Function(String) seal, {
    SyncPlan? plan,
    List<ListRecord> hereSeen = const [],
    List<ListRecord> thereSeen = const [],
  }) {
    var missed = false;
    Map<Object?, ListRecord> byId(List<ListRecord> all) => {
      for (final r in all) r['id']: r,
    };
    final h = byId(here), t = byId(there);
    final hSeen = byId(hereSeen), tSeen = byId(thereSeen);
    ListRecord base(
      ListRecord old,
      ListRecord now,
      ListRecord? seen,
      ListRecord? put,
      Set<String>? undone,
    ) {
      Object? of(String f) {
        if (undone?.contains(f) ?? false) return old[f];
        final v = _value(f, now[f], seal);
        if (v == null) return old[f];
        final before = _value(f, seen?[f], seal);
        if (before == null ||
            _same(v, before) ||
            (put?.containsKey(f) ?? false)) {
          return v;
        }
        missed = true;
        return before;
      }

      return {for (final f in listFields) f: ?of(f)};
    }

    for (final p in pairs) {
      if ((h[p.here], t[p.there]) case (final a?, final b?)) {
        final undone = plan?.undone[p.here];
        p
          ..hereBase = base(
            p.hereBase,
            a,
            hSeen[p.here],
            plan?.putHere[p.here],
            undone,
          )
          ..thereBase = base(
            p.thereBase,
            b,
            tSeen[p.there],
            plan?.putThere[p.there],
            undone,
          );
      }
    }
    List<String> order(
      List<ListRecord> now,
      List<ListRecord> seen,
      Set<String> ids,
      List<String>? put,
    ) {
      final all = _order(now, ids);
      final before = _order(seen, ids);
      final same = [...all.where(before.contains)];
      if (put != null || _same(same, before)) return all;
      missed = true;
      return before;
    }

    if (plan?.orderUndone ?? false) return missed;
    hereOrder = order(here, hereSeen, {
      for (final p in pairs) p.here,
    }, plan?.orderHere);
    thereOrder = order(there, thereSeen, {
      for (final p in pairs) p.there,
    }, plan?.orderThere);
    return missed;
  }
}

/// A playlist removed on one of the two sides: it is never removed from the
/// other by itself, the user is asked.
class SyncMissing {
  const SyncMissing(this.pair, this.name, {required this.goneHere});

  final SyncPair pair;
  final String name;

  /// Removed from here (otherwise from the other device).
  final bool goneHere;
}

/// What to do for the two devices to become equal again.
class SyncPlan {
  /// `id` on the other device → fields to change there.
  final Map<String, ListRecord> putThere = {};

  /// `id` here → fields to change here.
  final Map<String, ListRecord> putHere = {};
  final List<ListRecord> createThere = [];
  final List<ListRecord> createHere = [];
  final List<SyncMissing> missing = [];

  /// New order of all the playlists, if it changes.
  List<String>? orderThere;
  List<String>? orderHere;

  /// What could not be written while carrying it out: `id` here → fields, and
  /// the order of the playlists.
  final Map<String, Set<String>> undone = {};
  bool orderUndone = false;

  bool get isEmpty =>
      putThere.isEmpty &&
      putHere.isEmpty &&
      createThere.isEmpty &&
      createHere.isEmpty &&
      orderThere == null &&
      orderHere == null;
}

/// Compares the playlists here and on the other device with the last time they
/// were equal ([memory], which takes note of new pairs).
///
/// An edit made on one side goes to the other. If the same thing changed on
/// both, here wins, where someone is watching. [seal] turns credentials into a
/// fingerprint: they are never written in [memory].
SyncPlan planSync(
  SyncMemory memory,
  List<ListRecord> here,
  List<ListRecord> there,
  String Function(String) seal,
) {
  final plan = SyncPlan();
  final h = {for (final r in here) '${r['id']}': r};
  final t = {for (final r in there) '${r['id']}': r};
  memory.pairs.removeWhere(
    (p) => !h.containsKey(p.here) && !t.containsKey(p.there),
  );
  memory.apart.removeWhere((id) => !h.containsKey(id) && !t.containsKey(id));
  final newHere = {...h.keys}
    ..removeAll(memory.pairs.map((p) => p.here))
    ..removeAll(memory.apart);
  final newThere = {...t.keys}
    ..removeAll(memory.pairs.map((p) => p.there))
    ..removeAll(memory.apart);

  // Never seen together: the same playlist on both sides is a single one.
  final byLink = <String, String>{
    for (final id in newThere.toList().reversed)
      ?listLinkKey(t[id]!['link']): id,
  };
  for (final id in newHere.toList()) {
    final other = byLink.remove(listLinkKey(h[id]!['link']));
    if (other == null) continue;
    memory.pairs.add(SyncPair(id, other));
    newHere.remove(id);
    newThere.remove(other);
  }
  plan.createThere.addAll([for (final id in newHere) h[id]!]);
  plan.createHere.addAll([for (final id in newThere) t[id]!]);

  for (final p in memory.pairs) {
    final a = h[p.here], b = t[p.there];
    if (a == null || b == null) {
      plan.missing.add(
        SyncMissing(p, '${(a ?? b)!['name']}', goneHere: a == null),
      );
      continue;
    }
    for (final f in listFields) {
      final va = _value(f, a[f], seal), vb = _value(f, b[f], seal);
      if (va == null || vb == null || _same(va, vb)) continue;
      final ba = p.hereBase[f], bb = p.thereBase[f];
      final bool push;
      if (ba == null || bb == null) {
        // First time: whoever has already chosen something wins over whoever
        // has not.
        push = !_isDefault(a[f]) || _isDefault(b[f]);
      } else if (!_same(va, ba)) {
        push = true;
      } else if (!_same(vb, bb)) {
        push = false;
      } else {
        continue; // Different only in how they say it.
      }
      final to = push
          ? plan.putThere.putIfAbsent(p.there, () => {})
          : plan.putHere.putIfAbsent(p.here, () => {});
      to[f] = push ? a[f] : b[f];
    }
  }

  // Order of the playlists that are on both sides.
  final live = [
    for (final p in memory.pairs)
      if (h.containsKey(p.here) && t.containsKey(p.there)) p,
  ];
  final toThere = {for (final p in live) p.here: p.there};
  final toHere = {for (final p in live) p.there: p.here};
  final hereNow = _order(here, {...toThere.keys});
  final thereNow = _order(there, {...toHere.keys});
  if (!_same([for (final id in hereNow) toThere[id]], thereNow)) {
    List<String> kept(List<String> base, Map<String, String> known) => [
      for (final id in base)
        if (known.containsKey(id)) id,
    ];
    final baseHere = kept(memory.hereOrder, toThere);
    final baseThere = kept(memory.thereOrder, toHere);
    bool moved(List<String> now, List<String> base) =>
        !_same([...now.where(base.contains)], base);
    if (baseThere.length > 1 &&
        !moved(hereNow, baseHere) &&
        moved(thereNow, baseThere)) {
      plan.orderHere = _reordered(h.keys, [
        for (final id in thereNow) toHere[id]!,
      ]);
    } else {
      plan.orderThere = _reordered(t.keys, [
        for (final id in hereNow) toThere[id]!,
      ]);
    }
  }
  return plan;
}

/// [all] with the entries of [wanted] in that order, in the places they
/// occupied.
List<String> _reordered(Iterable<String> all, List<String> wanted) {
  final set = {...wanted};
  final next = wanted.iterator;
  return [
    for (final id in all)
      if (set.contains(id)) (next..moveNext()).current else id,
  ];
}

List<String> _order(List<ListRecord> all, Set<String> ids) => [
  for (final r in all)
    if (ids.contains(r['id'])) '${r['id']}',
];

bool _isDefault(Object? v) => switch (v) {
  '' || 'list' || true || null => true,
  final List<Object?> l => l.isEmpty,
  final Map<Object?, Object?> m => m.isEmpty,
  _ => false,
};

/// Value to compare and remember: only a fingerprint of the link.
Object? _value(String field, Object? v, String Function(String) seal) {
  if (field != 'link' || v is! Map) return v;
  final key = listLinkKey(v);
  final password = v['type'] == 'xtream'
      ? v['password']
      : XtreamLogin.fromLink('${v['url']}')?.password;
  return seal('$key\n${password ?? ''}');
}

bool _same(Object? a, Object? b) =>
    jsonEncode(_sorted(a)) == jsonEncode(_sorted(b));

/// The order of a map's keys does not count.
Object? _sorted(Object? v) => switch (v) {
  final Map<Object?, Object?> m => {
    for (final k in [...m.keys.cast<String>()]..sort()) k: _sorted(m[k]),
  },
  final List<Object?> l => [for (final x in l) _sorted(x)],
  _ => v,
};
