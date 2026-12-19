// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:test/test.dart';

import 'import_test.dart' show src, titles, U;

List<String> groupNames(ChannelLibrary l) => [
  for (final g in l.root.groups) g.name,
];

List<EntrySummary> summary(List<U> entries) =>
    EntrySummary.ofDocument(src('a', entries).document);

void main() {
  group('regole automatiche', () {
    final a = src('a', [
      ('Rai 1', 'ITA | Generali', null, 'http://x/1'),
      ('Rai Sport', 'ITA | SPORT', null, 'http://x/2'),
      ('Film XXX', 'ADULTI', null, 'http://x/3'),
      ('TG Locale', 'ITA | Generali', null, 'http://x/4'),
    ]);

    LibraryBuilder with_(List<SourceRule> rules) =>
        LibraryBuilder(LibraryRules(sourceRules: {'a': rules}));

    test('nascondi gruppo e canale (senza maiuscole)', () {
      final lib = with_(const [
        SourceRule(action: RuleAction.hideGroup, pattern: 'adulti'),
        SourceRule(action: RuleAction.hideChannel, pattern: 'locale'),
      ]).build([a]);
      expect(titles(lib), ['Rai 1', 'Rai Sport']);
    });

    test('rinomina gruppo e sposta canale', () {
      final lib = with_(const [
        SourceRule(
          action: RuleAction.renameGroup,
          pattern: 'ITA | SPORT',
          mode: MatchMode.equals,
          target: 'Sport',
        ),
        SourceRule(
          action: RuleAction.moveChannel,
          pattern: r'^tg\b',
          mode: MatchMode.regex,
          target: 'Notizie',
        ),
      ]).build([a]);
      expect(
        groupNames(lib),
        containsAll(['ITA', 'ADULTI', 'Sport', 'Notizie']),
      );
      expect(lib.group(['Notizie'])!.channels.single.name, 'TG Locale');
      expect(lib.group(['Sport'])!.channels.single.name, 'Rai Sport');
    });

    test('le regole vedono il gruppo lasciato dalle precedenti', () {
      final lib = with_(const [
        SourceRule(
          action: RuleAction.renameGroup,
          pattern: 'adulti',
          target: 'Da nascondere',
        ),
        SourceRule(action: RuleAction.hideGroup, pattern: 'nascondere'),
      ]).build([a]);
      expect(titles(lib), isNot(contains('Film XXX')));
    });

    test('regole disattivate, vuote o non valide non fanno nulla', () {
      final lib = with_(const [
        SourceRule(
          action: RuleAction.hideGroup,
          pattern: 'ita',
          enabled: false,
        ),
        SourceRule(action: RuleAction.hideChannel, pattern: '  '),
        SourceRule(
          action: RuleAction.hideChannel,
          pattern: '(',
          mode: MatchMode.regex,
        ),
      ]).build([a]);
      expect(titles(lib), hasLength(4));
    });

    test('JSON andata e ritorno; voci sconosciute scartate', () {
      const r = SourceRule(
        action: RuleAction.moveChannel,
        pattern: 'x',
        mode: MatchMode.regex,
        target: 'Y',
        enabled: false,
      );
      expect(SourceRule.fromJson(r.toJson()), r);
      expect(SourceRule.fromJson({'action': 'boh', 'pattern': 'x'}), isNull);
    });
  });

  group('cambiamenti tra aggiornamenti', () {
    test('aggiunti, tolti, URL e gruppo cambiati', () {
      final before = summary([
        ('A', 'G1', null, 'http://x/a'),
        ('B', 'G1', null, 'http://x/b'),
        ('C', 'G1', null, 'http://x/c'),
      ]);
      final after = summary([
        ('A', 'G1', null, 'http://x/a'),
        ('B', 'G2', null, 'http://x/b2'),
        ('D', 'G1', null, 'http://x/d'),
      ]);
      final c = PlaylistChanges.between(before, after);
      expect((c.added, c.removed, c.urlChanged, c.groupChanged), (1, 1, 1, 1));
      expect(
        c.details,
        contains(
          const ChannelChange(ChangeKind.group, 'B', before: 'G1', after: 'G2'),
        ),
      );
    });

    test("l'impronta ignora frammento e maiuscole dell'host", () {
      expect(
        urlFingerprint('http://HOST/x#frag'),
        urlFingerprint('http://host/x'),
      );
      expect(
        urlFingerprint('http://host/x'),
        isNot(urlFingerprint('http://host/y')),
      );
    });

    test('archivio: prima volta niente, poi le differenze', () {
      final store = LibraryStore.inMemory();
      final v1 = summary([('A', 'G', null, 'http://x/a')]);
      final v2 = summary([
        ('A', 'G', null, 'http://x/a'),
        ('B', 'G', null, 'http://x/b'),
      ]);
      expect(store.recordUpdate('a', v1), isNull);
      expect(store.recordUpdate('a', v1), isNull, reason: 'nulla di nuovo');
      final c = store.recordUpdate('a', v2, at: DateTime(2026, 12, 1))!;
      expect(c.added, 1);
      final h = store.changeHistory('a');
      expect(h.single.at, DateTime(2026, 12, 1));
      expect(h.single.changes.details.single.title, 'B');
      store.removeSource('a');
      expect(store.changeHistory('a'), isEmpty);
      store.close();
    });
  });

  group('cronologia delle scelte', () {
    test('ogni modifica salva lo stato precedente; ripristino annullabile', () {
      final store = LibraryStore.inMemory();
      var now = DateTime(2026, 12, 1);
      store.clock = () => now;
      store.setSourceFilter('a', SourceFilter(excludedGroups: const {'x'}));
      now = DateTime(2026, 12, 2);
      const rule = SourceRule(action: RuleAction.hideGroup, pattern: 'y');
      store.setSourceRules('a', const [rule]);
      store.setHidden({const VariantKey('a', 'T')}, true);

      final h = store.choiceHistory('a');
      expect(h.map((s) => s.label), [
        'Voci nascoste',
        'Regole automatiche',
        'Scelta di gruppi e canali',
      ]);
      expect(h[1].choices.filter.excludedGroups, {'x'});
      expect(h[1].choices.rules, isEmpty);
      expect(h.last.choices.isEmpty, isTrue);

      // "Com'era ieri": torna a prima delle regole.
      store.setChoices('a', h[1].choices);
      expect(store.sourceRules('a'), isEmpty);
      expect(store.sourceFilter('a').excludedVariants, isEmpty);
      // ... e il ripristino stesso si può annullare.
      final undo = store.choiceHistory('a').first;
      expect(undo.label, 'Ripristino');
      expect(undo.choices.rules, [rule]);
      expect(undo.choices.filter.excludedVariants, {
        const VariantKey('a', 'T'),
      });
      expect(store.loadRules().sourceRules, isEmpty);
      store.setChoices('a', undo.choices);
      expect(store.loadRules().sourceRules['a'], [rule]);
      store.close();
    });

    test('stato uguale all\'ultimo salvato: niente doppione', () {
      final store = LibraryStore.inMemory();
      store.setSourceRules('a', const []);
      store.setSourceRules('a', const []);
      expect(store.choiceHistory('a'), hasLength(1));
      store.close();
    });

    test('esportazione e importazione su un\'altra sorgente', () {
      final choices = SourceChoices(
        filter: SourceFilter(
          excludedGroups: const {'g'},
          excludedVariants: {const VariantKey('a', 'T', 1)},
          knownGroups: const {'g', 'h'},
          newGroups: NewGroupPolicy.exclude,
        ),
        rules: const [
          SourceRule(action: RuleAction.renameGroup, pattern: 'a', target: 'B'),
        ],
      );
      final back = SourceChoices.decode('b', choices.encode());
      expect(back.rules, choices.rules);
      expect(back.filter.excludedVariants, {const VariantKey('b', 'T', 1)});
      expect(back.filter.newGroups, NewGroupPolicy.exclude);
      expect(back.filter.knownGroups, {'g', 'h'});
      expect(() => SourceChoices.decode('b', '{"x":1}'), throwsFormatException);
      expect(
        () => SourceChoices.decode('b', 'non json'),
        throwsFormatException,
      );
    });
  });

  test('abbinamenti alla guida: solo EPG, mai failover; in cronologia', () {
    final store = LibraryStore.inMemory();
    const k = VariantKey('a', 'Canale X');
    store.setEpgLinks({k: 'Rai1.it'});
    final rules = store.loadRules();
    expect(rules.epgLinks, {k: 'Rai1.it'});
    final lib = LibraryBuilder(rules).build([
      src('a', [
        ('Canale X', null, null, 'http://x'),
        ('Rai 1', null, 'rai1.it', 'http://r'),
      ]),
    ]);
    final x = lib.allChannels.firstWhere((c) => c.name == 'Canale X');
    expect(x.variants.single.epgId, 'rai1.it');
    expect(x.variants.single.epgLinked, isTrue);
    expect(x.variants.single.tvgId, isNull);
    expect(lib.allChannels, hasLength(2), reason: 'niente unione per la guida');

    final h = store.choiceHistory('a');
    expect(h.first.label, 'Abbinamenti alla guida');
    final exported = SourceChoices.decode('b', store.choices('a').encode());
    expect(exported.epgLinks, {const VariantKey('b', 'Canale X'): 'Rai1.it'});

    store.setChoices('a', h.first.choices);
    expect(store.epgLinks(), isEmpty);
    store.setEpgLinks({k: 'x'});
    store.setEpgLinks({k: null});
    expect(store.epgLinks(), isEmpty);
    store.close();
  });

  test('regole caricate dal builder tramite archivio', () {
    final store = LibraryStore.inMemory();
    store.setSourceRules('a', const [
      SourceRule(action: RuleAction.hideChannel, pattern: 'b'),
    ]);
    final lib = LibraryBuilder(store.loadRules()).build([
      src('a', [('A', null, null, 'http://a'), ('B', null, null, 'http://b')]),
    ]);
    expect(titles(lib), ['A']);
    store.close();
  });
}
