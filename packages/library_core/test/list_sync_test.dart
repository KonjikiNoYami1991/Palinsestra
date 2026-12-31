// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';

import 'package:library_core/library_core.dart';
import 'package:test/test.dart';

String seal(String s) => '#${s.hashCode}';

ListRecord list(String id, String url, [ListRecord more = const {}]) => {
  'id': id,
  'name': id,
  'enabled': true,
  'link': {'type': 'm3u', 'url': url},
  'sort': 'list',
  'hidden': <String>[],
  'groups': <String>[],
  'channels': <String, Object?>{},
  ...more,
};

void main() {
  const a = 'http://x.it/a.m3u', b = 'http://x.it/b.m3u';

  test('prima volta: unione senza doppioni', () {
    final memory = SyncMemory();
    final plan = planSync(
      memory,
      [
        list('h1', a, {'name': 'Mia'}),
        list('h2', b),
      ],
      [
        list('t9', 'http://x.it/c.m3u'),
        list('t1', a, {
          'name': 'Tua',
          'hidden': ['Film'],
        }),
      ],
      seal,
    );
    expect(memory.pairs.single.there, 't1');
    expect([for (final r in plan.createThere) r['id']], ['h2']);
    expect([for (final r in plan.createHere) r['id']], ['t9']);
    // Nothing had been chosen here: the other's choice applies.
    expect(plan.putHere, {
      'h1': {
        'hidden': ['Film'],
      },
    });
    expect(plan.putThere, {
      't1': {'name': 'Mia'},
    });
  });

  test('stesso accesso Xtream scritto in due modi', () {
    expect(
      listLinkKey({
        'type': 'm3u',
        'url': 'http://X.it:80/get.php?username=u&password=p&type=m3u_plus',
      }),
      listLinkKey({
        'type': 'xtream',
        'server': 'x.it',
        'username': 'u',
        'password': 'p',
      }),
    );
  });

  group('dopo la prima volta', () {
    late SyncMemory memory;
    setUp(() {
      memory = SyncMemory();
      final here = [list('h1', a), list('h2', b)];
      // The TV says the same things in its own way.
      final there = [
        list('t1', a, {
          'groups': ['x'],
        }),
        list('t2', b),
      ];
      planSync(memory, here, there, seal);
      memory.settle(here, there, seal);
      memory = SyncMemory.fromJson(jsonDecode(jsonEncode(memory.toJson())));
    });

    SyncPlan plan(List<ListRecord> here, List<ListRecord> there) =>
        planSync(memory, here, there, seal);
    final t1 = list('t1', a, {
      'groups': ['x'],
    });

    test('niente di nuovo, niente da fare', () {
      final p = plan([list('h1', a), list('h2', b)], [t1, list('t2', b)]);
      expect(p.isEmpty, isTrue);
      expect(p.missing, isEmpty);
    });

    test('ogni modifica va dall\'altra parte; in conflitto vince qui', () {
      final p = plan(
        [
          list('h1', a, {'name': 'Qui'}),
          list('h2', b, {'sort': 'lcn:it'}),
        ],
        [
          {...t1, 'name': 'Là', 'enabled': false},
          list('t2', b, {'channels': null}),
        ],
      );
      expect(p.putThere, {
        't1': {'name': 'Qui'},
        't2': {'sort': 'lcn:it'},
      });
      expect(p.putHere, {
        'h1': {'enabled': false},
      });
    });

    test('una modifica di un altro gestore durante il confronto resta da '
        'fare', () {
      final here = [
        list('h1', a, {'name': 'Qui'}),
        list('h2', b),
      ];
      final there = [t1, list('t2', b)];
      final p = plan(here, there);
      // While the name was being written, another app changed the order.
      final after = [
        {...t1, 'name': 'Qui', 'sort': 'lcn:it'},
        list('t2', b),
      ];
      bool settle(List<ListRecord> now, List<ListRecord> seen, SyncPlan? p) =>
          memory.settle(
            here,
            now,
            seal,
            plan: p,
            hereSeen: here,
            thereSeen: seen,
          );
      expect(settle(after, there, p), isTrue);
      expect(plan(here, after).putHere, {
        'h1': {'sort': 'lcn:it'},
      });
      expect(settle(after, after, null), isFalse);
    });

    test('una playlist tolta si chiede, non si toglie', () {
      final p = plan([list('h2', b)], [t1, list('t2', b)]);
      expect(p.isEmpty, isTrue);
      expect(p.missing.single.goneHere, isTrue);
      expect(p.missing.single.name, 't1');
      // "Put it back": forgetting the pair is enough.
      memory.pairs.remove(p.missing.single.pair);
      expect(
        plan([list('h2', b)], [t1, list('t2', b)]).createHere.single['id'],
        't1',
      );
      // "Leave it like this".
      memory.apart.add('t1');
      expect(plan([list('h2', b)], [t1, list('t2', b)]).isEmpty, isTrue);
    });

    test('ordine delle playlist', () {
      expect(
        plan(
          [list('h2', b), list('h1', a)],
          [t1, list('tx', 'http://y/x'), list('t2', b)],
        ).orderThere,
        ['t2', 'tx', 't1'],
      );
      expect(
        plan([list('h1', a), list('h2', b)], [list('t2', b), t1]).orderHere,
        ['h2', 'h1'],
      );
    });

    test('la password cambiata si nota, ma non si scrive', () {
      ListRecord x(String id, String password) => list(id, '', {
        'link': {
          'type': 'xtream',
          'server': 'http://x.it',
          'username': 'u',
          'password': password,
        },
      });
      memory = SyncMemory();
      planSync(memory, [x('h', 'uno')], [x('t', 'uno')], seal);
      memory.settle([x('h', 'uno')], [x('t', 'uno')], seal);
      expect(jsonEncode(memory.toJson()), isNot(contains('uno')));
      expect(plan([x('h', 'due')], [x('t', 'uno')]).putThere['t']!.keys, [
        'link',
      ]);
    });
  });
}
