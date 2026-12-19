// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

/// Aggiornamento adattivo delle playlist da link.
///
/// L'intervallo scelto dall'utente ([base]) è il punto di partenza: a ogni
/// controllo riuscito il programma guarda se il contenuto è davvero cambiato
/// e regola il prossimo intervallo:
/// - **cambiata** → controlla più spesso (intervallo × [faster]);
/// - **uguale** (304, oppure stessi byte riscaricati) → più di rado
///   (intervallo × [slower]).
///
/// L'intervallo resta sempre tra `base / spread` e `base × spread`, e comunque
/// tra [floor] e [ceiling]: una playlist che non cambia mai non viene
/// dimenticata, una che cambia spesso non viene martellata.
///
/// Se il server dichiara per quanto tempo la risposta resta valida
/// (`Cache-Control: max-age`, `Expires`) non si controlla prima di allora
/// (sempre entro il tetto): inutile chiedere ciò che il server ha già detto.
final class AdaptiveRefresh {
  const AdaptiveRefresh({
    this.floor = const Duration(minutes: 30),
    this.ceiling = const Duration(days: 7),
    this.spread = 4,
    this.faster = 0.5,
    this.slower = 1.5,
  });

  /// Limiti assoluti, qualunque sia l'intervallo scelto.
  final Duration floor;
  final Duration ceiling;

  /// Di quanto l'intervallo può allontanarsi da quello scelto (in più e in
  /// meno).
  final num spread;
  final num faster;
  final num slower;

  /// Intervallo più breve e più lungo ammessi per [base].
  ({Duration min, Duration max}) bounds(Duration base) {
    var min = base * (1 / spread);
    var max = base * spread;
    if (min < floor) min = floor;
    if (max > ceiling) max = ceiling;
    // Un intervallo scelto fuori dai limiti assoluti resta rispettato.
    if (min > base) min = base;
    if (max < base) max = base;
    return (min: min, max: max);
  }

  /// Intervallo da usare ora: quello imparato ([learned]) riportato nei
  /// limiti di [base] (l'utente può aver cambiato l'intervallo nel frattempo).
  Duration effective(Duration base, Duration? learned) =>
      _clamp(learned ?? base, bounds(base));

  /// Prossimo intervallo dopo un controllo riuscito.
  Duration next({
    required Duration base,
    required Duration? current,
    required bool changed,
    Duration? serverFresh,
  }) {
    final b = bounds(base);
    final cur = _clamp(current ?? base, b);
    var out = _clamp(cur * (changed ? faster : slower), b);
    if (serverFresh != null && serverFresh > out) {
      out = serverFresh > b.max ? b.max : serverFresh;
    }
    return out;
  }

  static Duration _clamp(Duration d, ({Duration min, Duration max}) b) =>
      d < b.min ? b.min : (d > b.max ? b.max : d);
}

/// Per quanto il server dichiara valida la risposta: `max-age` di
/// `Cache-Control`, altrimenti `Expires` rispetto a `Date` (o a [now]).
/// `null` se non lo dice, o se chiede di non tenerla (`no-cache`,
/// `no-store`, `must-revalidate` con `max-age=0`).
Duration? serverFreshness({
  String? cacheControl,
  String? expires,
  String? date,
  required DateTime now,
}) {
  if (cacheControl != null) {
    final parts = [
      for (final p in cacheControl.split(',')) p.trim().toLowerCase(),
    ];
    if (parts.contains('no-cache') || parts.contains('no-store')) return null;
    for (final p in parts) {
      // s-maxage vale per le cache condivise, non per noi.
      if (p.startsWith('max-age=')) {
        final s = int.tryParse(p.substring(8).replaceAll('"', ''));
        if (s == null) return null;
        return s > 0 ? Duration(seconds: s) : null;
      }
    }
  }
  if (expires == null) return null;
  final exp = _httpDate(expires);
  if (exp == null) return null;
  final ref = (date == null ? null : _httpDate(date)) ?? now;
  final d = exp.difference(ref);
  return d > Duration.zero ? d : null;
}

const _months = {
  'jan': 1,
  'feb': 2,
  'mar': 3,
  'apr': 4,
  'may': 5,
  'jun': 6,
  'jul': 7,
  'aug': 8,
  'sep': 9,
  'oct': 10,
  'nov': 11,
  'dec': 12,
};

/// Data HTTP nel formato standard (`Sun, 06 Nov 1994 08:49:37 GMT`).
/// Formati vecchi o sbagliati: `null` (meglio ignorarli che indovinare).
DateTime? _httpDate(String s) {
  final m = RegExp(
    r'^\w{3}, (\d{2}) (\w{3}) (\d{4}) (\d{2}):(\d{2}):(\d{2}) GMT$',
  ).firstMatch(s.trim());
  if (m == null) return null;
  final month = _months[m[2]!.toLowerCase()];
  if (month == null) return null;
  return DateTime.utc(
    int.parse(m[3]!),
    month,
    int.parse(m[1]!),
    int.parse(m[4]!),
    int.parse(m[5]!),
    int.parse(m[6]!),
  );
}
