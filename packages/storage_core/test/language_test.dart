// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors
import 'package:storage_core/language.dart';
import 'package:test/test.dart';

void main() {
  test('language of the system, forced, or guessed from the time zone', () {
    String of(Map<String, String> env, String locale, [String? zone]) =>
        detectLanguage(env, locale, timeZone: () => zone);
    expect(of({}, 'it_IT.UTF-8'), 'it');
    expect(of({}, 'it-CH'), 'it');
    expect(of({}, 'en_GB.UTF-8', 'Europe/Rome'), 'en');
    expect(of({}, 'de_DE.UTF-8'), 'en');
    expect(of({}, 'C', 'Europe/Rome'), 'it');
    expect(of({}, 'POSIX', 'Europe/Paris'), 'en');
    expect(of({'PALINSESTRA_LANG': 'en'}, 'it_IT.UTF-8'), 'en');
    expect(of({'PALINSESTRA_LANG': 'it'}, 'C'), 'it');
  });

  test('language of a request', () {
    expect(acceptedLanguage(null), null);
    expect(acceptedLanguage('it-IT,it;q=0.9,en;q=0.8'), 'it');
    expect(acceptedLanguage('en;q=0.5, it;q=0.7'), 'it');
    expect(acceptedLanguage('fr-FR,fr;q=0.9,en;q=0.8'), 'en');
    expect(acceptedLanguage('de'), 'en');
  });

  test('each piece of work has its own language', () async {
    Future<String> later() async {
      await Future<void>.delayed(Duration.zero);
      return tr('Open', 'Apri');
    }

    expect(
      await Future.wait([withLanguage('it', later), withLanguage('en', later)]),
      ['Apri', 'Open'],
    );
  });
}
