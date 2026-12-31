// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:m3u_core/m3u_core.dart';
import 'package:test/test.dart';

const a1 =
    '#EXTM3U\n'
    '#EXTINF:-1 tvg-id="uno" group-title="News",IT: Uno\nhttp://a/1\n'
    '#EXTINF:-1 group-title="News",it: Due\nhttp://a/2\n'
    '#EXTINF:-1 group-title="Sport",Tre\nhttp://a/3\n';

DerivedState child([String text = a1]) {
  final s = DerivedState.empty('c', [const ParentLink('a')]);
  syncDerived(s, {'a': M3uDocument.parseString(text)});
  return s;
}

List<String> titles(DerivedState s) => [
  for (final e in s.document.entries) e.title,
];

void main() {
  test('gruppo e prefissi in massa, senza maiuscole', () {
    final s = child();
    expect(s.setGroupOf({0, 2}, 'Preferiti'), 2);
    expect(
      [for (final e in s.document.entries) e.group],
      ['Preferiti', 'News', 'Preferiti'],
    );
    expect(s.setGroupOf({0}, 'Preferiti'), 0, reason: 'già così');
    expect(s.changePrefix({0, 1, 2}, remove: 'it:', add: 'Italia | '), 3);
    expect(titles(s), ['Italia | Uno', 'Italia | Due', 'Italia | Tre']);
    expect(s.changePrefix({0}, add: 'ITALIA | '), 0);
    // The edits stay after a synchronisation with the parent.
    syncDerived(s, {'a': M3uDocument.parseString(a1)});
    expect(titles(s).first, 'Italia | Uno');
  });

  test('trova e sostituisci: testo, espressioni, campi', () {
    final s = child();
    expect(
      s.findReplace({0, 1, 2}, field: 'title', find: 'IT: ', replace: ''),
      2,
    );
    expect(titles(s), ['Uno', 'Due', 'Tre']);
    expect(
      s.findReplace(
        {0, 1, 2},
        field: 'url',
        find: r'http://a/(\d)',
        replace: r'https://b/$1.m3u8',
        regex: true,
      ),
      3,
    );
    expect(s.document.entries[2].url, 'https://b/3.m3u8');
    // A name cannot become empty; an empty attribute is removed.
    expect(s.findReplace({0}, field: 'title', find: 'uno', replace: ''), 0);
    expect(
      s.findReplace({0}, field: 'attr:tvg-id', find: 'uno', replace: ''),
      1,
    );
    expect(s.document.entries.first.tvgId, isNull);
    expect(
      () => s.findReplace(
        {0},
        field: 'title',
        find: '(',
        replace: '',
        regex: true,
      ),
      throwsArgumentError,
    );
  });

  test('header HTTP come #EXTVLCOPT', () {
    final s = child();
    expect(s.setHttpHeaders({0, 1}, userAgent: 'Lettore/1'), 2);
    expect(s.document.entries[1].httpHeaders, {'User-Agent': 'Lettore/1'});
    expect(s.setHttpHeaders({0}, userAgent: '', referrer: 'http://r/'), 1);
    expect(s.document.entries[0].httpHeaders, {'Referer': 'http://r/'});
  });

  test('annulla registra solo i passi che cambiano qualcosa', () {
    final s = child();
    final h = EditHistory()..record(s, 'nulla');
    s.setGroupOf({0}, 'News');
    expect(h.keepIfChanged(s), isFalse);
    expect(h.undoCount, 0);
    h.record(s, 'gruppo');
    s.setGroupOf({0}, 'Altro');
    expect(h.keepIfChanged(s), isTrue);
    expect(h.undoCount, 1);
  });

  test('validatore', () {
    final doc = M3uDocument.parseString(
      '#EXTM3U\n'
      '#EXTINF:-1 tvg-id="Uno.it",Uno\nhttp://a/1?user=x&pass=y\n'
      '#EXTINF:-1 tvg-id="ignoto.it",Copia\nhttp://a/1?user=x&pass=y\n'
      '#EXTINF:-1,Rotto\nnon è un indirizzo\n'
      '#KODIPROP:inputstream=inputstream.adaptive\n'
      '#EXTINF:-1,Prima\nhttp://a/4\n'
      '#EXTINF:-1,Plugin\nplugin://plugin.video.x/?id=1\n'
      '#EXTINF:-1,Sola\n'
      '#KODIPROP:a=b\n',
    );
    final issues = validateDocument(doc, guideIds: {'uno.it'});
    String k(EditorIssue i) => '${i.kind.name}@${i.index}';
    expect(issues.map(k), containsAll(['duplicate@1', 'noGuide@1']));
    expect(issues.map(k), contains('badUrl@2'));
    expect(issues.where((i) => i.index == 4), isEmpty);
    expect(issues.where((i) => i.index == 0), isEmpty);
    // The credentials after "?" never appear in the messages.
    expect(issues.join(' '), isNot(contains('pass=')));
    // Without a guide the tvg-ids are not checked.
    expect(
      validateDocument(doc).where((i) => i.kind == IssueKind.noGuide),
      isEmpty,
    );
    expect(issues.map(k), contains('directiveOrder@3'));
    expect(issues.where((i) => i.kind == IssueKind.directiveOrder).length, 1);
    final orphans = issues.where((i) => i.kind == IssueKind.orphan);
    expect(orphans.map((i) => i.detail), ['#KODIPROP:a=b', '#EXTINF:-1,Sola']);
    expect(looksPlayable('rtmp://h/app'), isTrue);
    expect(looksPlayable('http:///x'), isFalse);
  });

  test('correzioni rapide: ordine delle proprietà e doppioni', () {
    const text =
        '#EXTM3U\n'
        '#KODIPROP:inputstream=inputstream.adaptive\n'
        '#EXTINF:-1,Uno\nhttp://a/1\n'
        '#EXTINF:-1,Copia\nhttp://a/1\n'
        '#EXTINF:-1,Due\nhttp://a/2\n';
    final s = child(text);
    // The child also receives the properties written before #EXTINF.
    expect(s.document.entries.first.kodiProps, {
      'inputstream': 'inputstream.adaptive',
    });
    expect(s.fixDirectiveOrder(), 1);
    expect(s.fixDirectiveOrder(), 0);
    expect(s.document.entries.first.lines.first.directiveName, 'EXTINF');
    expect(s.removeDuplicates(), 1);
    expect(titles(s), ['Uno', 'Due']);
    // A synchronisation brings back neither the order nor the duplicate.
    syncDerived(s, {'a': M3uDocument.parseString(text)});
    expect(titles(s), ['Uno', 'Due']);
    expect(s.document.entries.first.lines.first.directiveName, 'EXTINF');
    expect(validateDocument(s.document), isEmpty);
  });
}
