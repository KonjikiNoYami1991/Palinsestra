// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:backend_core/backend_core.dart';
import 'package:epg_core/epg_core.dart';
import 'package:stream_core/stream_core.dart';
import 'package:test/test.dart';

void main() {
  group('SafePattern', () {
    bool has(String pattern, String text, {bool cs = false}) =>
        SafePattern.parse(pattern, caseSensitive: cs).hasMatch(text);

    test('finds what a regular expression would find', () {
      const cases = [
        ('tg', 'Il TG della sera'),
        ('^tg[123]\$', 'TG2'),
        (r'^the\s+office( \(us\))?$', 'The  Office (US)'),
        (r's\d{2}e\d{2}', 'Serie S01E12 finale'),
        (r'\bfilm\b', 'Un film.'),
        ('colou?r', 'Color'),
        ('(?:gatto|cane)s?', 'due cani e un gatto'),
        ('a{2,3}b', 'xaaab'),
        ('a{0}b', 'b'),
        ('[^a-z ]', 'abc 1'),
        (r'x\.y', 'x.y'),
        ('caf[eé]', 'CAFÉ'),
        ('.+', 'x'),
        ('', 'anything'),
        ('(a*)*b', 'aaab'),
        (r'\D\W\S', 'a-b'),
      ];
      for (final (p, t) in cases) {
        expect(has(p, t), isTrue, reason: '$p on $t');
        expect(
          RegExp(p, caseSensitive: false).hasMatch(t),
          isTrue,
          reason: 'RegExp disagrees: $p',
        );
      }
      const misses = [
        ('^tg[123]\$', 'TG24'),
        (r'\bfilm\b', 'filmato'),
        ('a{2,3}b', 'ab'),
        (r'x\.y', 'xzy'),
        ('^a.c\$', 'a\nc'),
        (r'\d+', 'no digits'),
      ];
      for (final (p, t) in misses) {
        expect(has(p, t), isFalse, reason: '$p on $t');
      }
      expect(has('TG', 'tg', cs: true), isFalse);
      expect(has('[A-C]x', 'bx'), isTrue);
    });

    test('a pattern that would freeze RegExp ends at once', () {
      final clock = Stopwatch()..start();
      for (final p in [r'(a+)+$', '(a|aa)+\$', '(a*)*c', '(.*a){12}c']) {
        expect(has(p, '${'a' * 3000}b'), isFalse, reason: p);
      }
      expect(clock.elapsed, lessThan(const Duration(seconds: 5)));
    });

    test('refuses what it cannot do, with a message', () {
      for (final p in [
        '(?=a)',
        '(?!a)b',
        r'(a)\1',
        '(a',
        'a)',
        '[a',
        '*a',
        'a**',
        'a{3,1}',
        '(a{60}){60}',
        'a{2}{3}',
        r'\p',
        'x' * 201,
      ]) {
        expect(
          () => SafePattern.parse(p),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              isNotEmpty,
            ),
          ),
          reason: p,
        );
      }
    });
  });

  group('ProgrammeQuery', () {
    final p = EpgProgramme(
      channelId: 'x',
      start: DateTime.utc(2026),
      titles: const [EpgText('Il Commissario Montalbano')],
      descriptions: const [EpgText('Replica. Un giallo a Vigàta.')],
    );
    test('regex, capitals and plot', () {
      bool q(
        String t, {
        TitleMatch m = TitleMatch.regex,
        bool cs = false,
        bool all = false,
      }) => ProgrammeQuery(
        t,
        match: m,
        caseSensitive: cs,
        everywhere: all,
      ).matches(p);
      expect(q('^il comm.*bano\$'), isTrue);
      expect(q('^il comm.*bano\$', cs: true), isFalse);
      expect(q('vig.ta'), isFalse);
      expect(q('vig.ta', all: true), isTrue);
      expect(q('montalbano', m: TitleMatch.contains, cs: true), isFalse);
      expect(q('Montalbano', m: TitleMatch.contains, cs: true), isTrue);
      expect(ProgrammeQuery('(', match: TitleMatch.regex).isEmpty, isTrue);
    });
  });

  group('RecordRule', () {
    test('a rule saved by the first version still reads the same', () {
      final old = {
        'id': '7',
        'text': 'Report',
        'match': 'exact',
        'everywhere': false,
        'channelId': 'abc',
        'channel': 'Rai 3',
        'days': [1],
        'fromMinute': 1200,
        'keep': 3,
        'enabled': true,
      };
      final r = RecordRule.fromJson(old);
      expect(r.channelId, 'abc');
      expect(r.channel, 'Rai 3');
      expect(r.channelIds, ['abc']);
      expect(r.repeats, Repeats.skip);
      expect(r.priority, 1);
      for (final MapEntry(:key, :value) in old.entries) {
        expect(r.toJson()[key], value, reason: key);
      }
    });

    test('new fields survive a round trip and are checked', () {
      final r = RecordRule.fromJson({
        'text': r'^tg\d',
        'match': 'regex',
        'label': 'Telegiornali',
        'channelIds': ['a', 'b'],
        'groups': [
          ['Italia', 'Rai'],
        ],
        'fromDate': '2027-01-01',
        'toDate': '2027-01-31',
        'minMinutes': 10,
        'maxMinutes': 90,
        'include': [
          {'where': 'description', 'text': 'prima visione'},
        ],
        'exclude': [
          {'text': 'replica'},
        ],
        'repeats': 'all',
        'before': 0,
        'after': 30,
        'folder': r'Serie/..\Tg: sera?',
        'fileName': '{title} ({date})',
        'limit': 5,
        'priority': 2,
      });
      expect(RecordRule.fromJson(r.toJson()).toJson(), r.toJson());
      expect(r.folder, isNot(contains('..')));
      expect(r.folder, isNot(contains(':')));
      expect(r.folder, isNot(contains('?')));
      expect(r.channel, 'a, b, Italia › Rai');
      expect(r.acceptsStart(DateTime(2027, 1, 31, 23)), isTrue);
      expect(r.acceptsStart(DateTime(2027, 2, 1, 0, 1)), isFalse);
      expect(r.acceptsStart(DateTime(2026, 12, 31)), isFalse);
      for (final bad in <Map<String, Object?>>[
        {'match': 'regex', 'text': '(a'},
        {'match': 'regex', 'text': '(?!x)y'},
        {'fromDate': 'domani'},
        {'repeats': 'boh'},
        {'priority': 9},
        {'before': -1},
        {
          'include': [3],
        },
        {
          'groups': ['x'],
        },
        {'fileName': 'x' * 121},
      ]) {
        expect(
          () => RecordRule.fromJson({'text': 'x', ...bad}),
          throwsFormatException,
          reason: '$bad',
        );
      }
    });

    test('filters, length and file names', () {
      final rule = RecordRule.fromJson({
        'text': 'x',
        'maxMinutes': 60,
        'include': [
          {'where': 'title', 'text': 'speciale'},
        ],
        'exclude': [
          {'text': 'REPLICA'},
        ],
      });
      EpgProgramme p(String title, [String plot = '']) => EpgProgramme(
        channelId: 'x',
        start: DateTime.utc(2026),
        titles: [EpgText(title)],
        descriptions: [EpgText(plot)],
      );
      final at = DateTime(2027, 1, 1, 21);
      DateTime end(int m) => at.add(Duration(minutes: m));
      expect(rule.accepts(p('X Speciale'), at, end(50)), isTrue);
      expect(rule.accepts(p('X Speciale'), at, end(61)), isFalse);
      expect(rule.accepts(p('X'), at, end(50)), isFalse);
      expect(rule.accepts(p('X Speciale', 'in replica'), at, end(50)), isFalse);

      final start = DateTime(2026, 12, 22, 20, 30, 5, 123);
      expect(
        recordingBaseName(start, 'Rai 1', 'Telegiornale'),
        '2026.12.22-20.30.05.123-Rai 1-Telegiornale',
      );
      expect(
        recordingBaseName(
          start,
          'Rai 1',
          'Tg: sera?',
          template: '{title} [{channel}] {date}',
        ),
        'Tg sera [Rai 1] 2026.12.22',
      );
      expect(
        recordingBaseName(start, 'Rai 1', 'T', template: ' .. '),
        '2026.12.22-20.30.05.123-Rai 1-T',
      );
      expect(recordingSubfolder(r' ../a\b/CON/ '), isNot(contains('..')));
      expect(recordingSubfolder('  '), isNull);
    });
  });
}
