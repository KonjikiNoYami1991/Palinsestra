// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:m3u_core/m3u_core.dart';

/// Modi di catch-up (replay) dichiarati con l'attributo `catchup`, con le
/// convenzioni più diffuse nelle playlist (le stesse dei client Kodi).
enum CatchupMode {
  /// `catchup-source` è l'indirizzo completo, con i segnaposto.
  standard,

  /// `catchup-source` si aggiunge in coda all'indirizzo del canale.
  append,

  /// Si aggiungono `utc` e `lutc` alla query dell'indirizzo del canale.
  shift,

  /// Server Flussonic: l'archivio sta accanto al flusso dal vivo.
  flussonic,

  /// Come [flussonic], ma sempre in MPEG-TS.
  flussonicTs,

  /// Server Xtream Codes: percorso `/timeshift/…`.
  xtream,

  /// `catchup-source` è un indirizzo a sé (video on demand).
  vod,
}

/// Catch-up di un canale, letto dalla voce (e dai valori predefiniti
/// dell'intestazione `#EXTM3U`, se passati).
final class CatchupInfo {
  const CatchupInfo({
    required this.mode,
    this.source,
    this.days,
    this.correction = Duration.zero,
  });

  final CatchupMode mode;

  /// Modello dell'indirizzo (`catchup-source`), con i segnaposto.
  final String? source;

  /// Giorni di archivio dichiarati (`catchup-days`); `null` = non detto.
  final int? days;

  /// Spostamento degli orari (`catchup-correction`, in ore).
  final Duration correction;

  /// Giorni usati quando la playlist non li dichiara.
  static const defaultDays = 7;
}

/// Il catch-up di [entry], oppure `null` se non è dichiarato o se il modo
/// non è conosciuto. [header] sono gli attributi di `#EXTM3U` (valori
/// predefiniti per tutti i canali); quelli della voce vincono.
CatchupInfo? catchupOf(
  M3uEntry entry, {
  Map<String, String> header = const {},
}) {
  String? read(String key) {
    final v = entry.attribute(key)?.trim();
    if (v != null && v.isNotEmpty) return v;
    final h = header[key]?.trim();
    return h == null || h.isEmpty ? null : h;
  }

  final source = read('catchup-source');
  final raw = read('catchup')?.toLowerCase();
  final CatchupMode mode;
  switch (raw) {
    case 'default':
      mode = CatchupMode.standard;
    case 'append':
      mode = CatchupMode.append;
    case 'shift' || 'timeshift':
      mode = CatchupMode.shift;
    case 'flussonic' || 'flussonic-hls':
      mode = CatchupMode.flussonic;
    case 'flussonic-ts' || 'fs':
      mode = CatchupMode.flussonicTs;
    case 'xc':
      mode = CatchupMode.xtream;
    case 'vod':
      mode = CatchupMode.vod;
    case null:
      // Solo il modello, senza modo: vale come "default".
      if (source == null) return null;
      mode = CatchupMode.standard;
    default:
      return null;
  }
  if (source == null &&
      (mode == CatchupMode.standard ||
          mode == CatchupMode.append ||
          mode == CatchupMode.vod)) {
    return null;
  }
  final days = int.tryParse(
    read('catchup-days') ?? read('timeshift') ?? read('tvg-rec') ?? '',
  );
  final hours = double.tryParse(read('catchup-correction') ?? '') ?? 0;
  return CatchupInfo(
    mode: mode,
    source: source,
    days: days != null && days > 0 ? days : null,
    correction: Duration(seconds: (hours * 3600).round()),
  );
}

/// `true` se il programma da [start] si può rivedere adesso: è già
/// cominciato e non è più vecchio dei giorni di archivio.
bool canReplay(CatchupInfo info, DateTime start, {required DateTime now}) {
  if (!start.isBefore(now)) return false;
  final days = info.days ?? CatchupInfo.defaultDays;
  return start.isAfter(now.subtract(Duration(days: days)));
}

/// Indirizzo del replay del programma da [start] a [end] sul canale
/// [entry], oppure `null` se la playlist non permette di costruirlo.
/// Le credenziali dell'indirizzo restano dentro l'indirizzo: non va mai
/// mostrato all'utente (usare `redactUrl`).
String? catchupUrl(
  M3uEntry entry,
  CatchupInfo info, {
  required DateTime start,
  required DateTime end,
  required DateTime now,
}) {
  final live = entry.streamUrl;
  final String template;
  switch (info.mode) {
    case CatchupMode.standard || CatchupMode.vod:
      template = info.source!;
    case CatchupMode.append:
      template = live + info.source!;
    case CatchupMode.shift:
      template = '$live${live.contains('?') ? '&' : '?'}utc={utc}&lutc={lutc}';
    case CatchupMode.flussonic || CatchupMode.flussonicTs:
      final t = _flussonic(live, ts: info.mode == CatchupMode.flussonicTs);
      if (t == null) return null;
      template = t;
    case CatchupMode.xtream:
      final t = _xtream(live);
      if (t == null) return null;
      template = t;
  }
  return fillCatchup(
    template,
    start: start.add(info.correction),
    end: end.add(info.correction),
    now: now,
  );
}

final _flussonicRe = RegExp(
  r'^(https?://[^/?#]+)/(.+)/([^/?#]*?)(mpegts|\.m3u8)(\?.*)?$',
  caseSensitive: false,
);

String? _flussonic(String url, {required bool ts}) {
  final m = _flussonicRe.firstMatch(url);
  if (m == null) return null;
  final base = '${m[1]}/${m[2]}';
  final query = m[5] ?? '';
  if (ts || m[4]!.toLowerCase() == 'mpegts') {
    return '$base/timeshift_abs-{utc}.ts$query';
  }
  final file = m[3]!.isEmpty ? 'index' : m[3]!;
  return '$base/$file-{utc}-{duration}.m3u8$query';
}

final _xtreamRe = RegExp(
  r'^(https?://[^/?#]+)/(?:live/)?([^/?#]+)/([^/?#]+)/(\d+)(\.[a-z0-9]+)?$',
  caseSensitive: false,
);

String? _xtream(String url) {
  final m = _xtreamRe.firstMatch(url);
  if (m == null) return null;
  final ext = m[5] ?? '.ts';
  return '${m[1]}/timeshift/${m[2]}/${m[3]}/{duration:60}/'
      '{Y}-{m}-{d}:{H}-{M}/${m[4]}$ext';
}

final _placeholder = RegExp(
  r'\$?\{([a-z-]+)(?::([^}]*))?\}',
  caseSensitive: false,
);

/// Sostituisce i segnaposto di un modello di catch-up. Orari in UTC:
/// `{utc}`/`${start}` e `{utcend}`/`${end}` (secondi Unix, oppure con un
/// formato come `{utc:Y-m-d H:M:S}`), `{lutc}`/`${now}`/`${timestamp}`,
/// `{duration}` e `{offset}` (secondi, `{duration:60}` = in minuti),
/// `{Y}` `{m}` `{d}` `{H}` `{M}` `{S}` dell'inizio. I segnaposto sconosciuti
/// restano come sono.
String fillCatchup(
  String template, {
  required DateTime start,
  required DateTime end,
  required DateTime now,
}) {
  final s = start.toUtc(), e = end.toUtc(), n = now.toUtc();
  int unix(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;
  String two(int v) => v.toString().padLeft(2, '0');
  String format(DateTime t, String f) => f.replaceAllMapped(
    RegExp('[YmdHMS]'),
    (m) => switch (m[0]) {
      'Y' => t.year.toString().padLeft(4, '0'),
      'm' => two(t.month),
      'd' => two(t.day),
      'H' => two(t.hour),
      'M' => two(t.minute),
      _ => two(t.second),
    },
  );
  String divided(int seconds, String? by) {
    final d = int.tryParse(by ?? '') ?? 1;
    return (seconds ~/ (d > 0 ? d : 1)).toString();
  }

  return template.replaceAllMapped(_placeholder, (m) {
    final name = m[1]!, arg = m[2];
    final time = switch (name) {
      'utc' || 'start' => s,
      'utcend' || 'end' => e,
      'lutc' || 'now' || 'timestamp' => n,
      _ => null,
    };
    if (time != null) {
      return arg == null || arg.isEmpty ? '${unix(time)}' : format(time, arg);
    }
    return switch (name) {
      'duration' => divided(unix(e) - unix(s), arg),
      'offset' => divided(unix(n) - unix(s), arg),
      'Y' ||
      'm' ||
      'd' ||
      'H' ||
      'M' ||
      'S' when arg == null => format(s, name),
      _ => m[0]!,
    };
  });
}
