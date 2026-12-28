// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';

import 'xtream.dart';

/// Playlist come la raccontano i dispositivi che si tengono uguali: `id` di
/// chi la possiede e i campi di [listFields]. Un campo assente (o `null`) è
/// "non lo so", mai "vuoto":
///
/// - `name`, `enabled`, `guide`;
/// - `link`: `{type: m3u, url}` o `{type: xtream, server, username, password}`;
/// - `sort`: `list` o un ordine LCN (`lcn:it/lazio`);
/// - `hidden`: `group-title` dei gruppi nascosti;
/// - `groups`: `group-title` portati in testa;
/// - `channels`: `group-title` → canali portati in testa, come `nome\nN` (N =
///   quante voci uguali ci sono prima, nello stesso gruppo).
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

/// Riconosce la stessa playlist su due dispositivi: stesso server e utente
/// Xtream, comunque sia scritto l'accesso, o stesso indirizzo.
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

/// Una playlist presente su tutt'e due i dispositivi, con ciò che ognuno ne
/// diceva l'ultima volta che erano uguali. Le due versioni restano separate
/// perché ogni dispositivo la racconta a modo suo: si confronta sempre un
/// dispositivo con sé stesso.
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

/// Ciò che si ricorda tra una sincronia e l'altra con un dispositivo.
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

  /// Playlist che l'utente vuole da una parte sola.
  final Set<String> apart = {};
  List<String> hereOrder = const [];
  List<String> thereOrder = const [];

  /// Gli `id` contengono al più un nome di sorgente: le credenziali nei `link`
  /// si tolgono, per sapere se sono cambiate basta la loro impronta.
  Map<String, Object?> toJson() => {
    'pairs': [for (final p in pairs) p.toJson()],
    'apart': [...apart],
    'hereOrder': hereOrder,
    'thereOrder': thereOrder,
  };

  /// Prende nota che ora [here] e [there] sono uguali.
  ///
  /// Mentre si portava a termine [plan], fatto su [hereSeen] e [thereSeen],
  /// qualcun altro può aver cambiato altro: di quello si ricorda com'era prima,
  /// così il prossimo confronto se ne accorge. Vero se è successo.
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
    ) {
      Object? of(String f) {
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
        p
          ..hereBase = base(
            p.hereBase,
            a,
            hSeen[p.here],
            plan?.putHere[p.here],
          )
          ..thereBase = base(
            p.thereBase,
            b,
            tSeen[p.there],
            plan?.putThere[p.there],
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

    hereOrder = order(
      here,
      hereSeen,
      {for (final p in pairs) p.here},
      plan?.orderHere,
    );
    thereOrder = order(
      there,
      thereSeen,
      {for (final p in pairs) p.there},
      plan?.orderThere,
    );
    return missed;
  }
}

/// Una playlist tolta da una delle due parti: non si toglie mai da sola
/// dall'altra, si chiede.
class SyncMissing {
  const SyncMissing(this.pair, this.name, {required this.goneHere});

  final SyncPair pair;
  final String name;

  /// Tolta da qui (altrimenti dall'altro dispositivo).
  final bool goneHere;
}

/// Che cosa fare perché i due dispositivi tornino uguali.
class SyncPlan {
  /// `id` dell'altro dispositivo → campi da cambiare lì.
  final Map<String, ListRecord> putThere = {};

  /// `id` di qui → campi da cambiare qui.
  final Map<String, ListRecord> putHere = {};
  final List<ListRecord> createThere = [];
  final List<ListRecord> createHere = [];
  final List<SyncMissing> missing = [];

  /// Nuovo ordine di tutte le playlist, se cambia.
  List<String>? orderThere;
  List<String>? orderHere;

  bool get isEmpty =>
      putThere.isEmpty &&
      putHere.isEmpty &&
      createThere.isEmpty &&
      createHere.isEmpty &&
      orderThere == null &&
      orderHere == null;
}

/// Confronta le playlist di qui e dell'altro dispositivo con l'ultima volta
/// che erano uguali ([memory], che prende nota delle coppie nuove).
///
/// Una modifica fatta da una parte va dall'altra. Se la stessa cosa è cambiata
/// da tutt'e due vince qui, dove c'è chi sta guardando. [seal] trasforma le
/// credenziali in un'impronta: in [memory] non si scrivono mai.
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

  // Mai viste insieme: la stessa playlist da tutt'e due le parti è una sola.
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
        // Prima volta: chi ha già scelto qualcosa vince su chi non ha scelto.
        push = !_isDefault(a[f]) || _isDefault(b[f]);
      } else if (!_same(va, ba)) {
        push = true;
      } else if (!_same(vb, bb)) {
        push = false;
      } else {
        continue; // Diversi solo nel modo di dirlo.
      }
      final to = push
          ? plan.putThere.putIfAbsent(p.there, () => {})
          : plan.putHere.putIfAbsent(p.here, () => {});
      to[f] = push ? a[f] : b[f];
    }
  }

  // Ordine delle playlist che ci sono da tutt'e due le parti.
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

/// [all] con le voci di [wanted] in quell'ordine, nei posti che occupavano.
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

/// Valore da confrontare e ricordare: del link solo un'impronta.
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

/// L'ordine delle chiavi di una mappa non conta.
Object? _sorted(Object? v) => switch (v) {
  final Map<Object?, Object?> m => {
    for (final k in [...m.keys.cast<String>()]..sort()) k: _sorted(m[k]),
  },
  final List<Object?> l => [for (final x in l) _sorted(x)],
  _ => v,
};
