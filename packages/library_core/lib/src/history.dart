// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:sqlite3/sqlite3.dart';

/// Di che cosa si tiene la cronologia.
enum HistoryScope {
  /// Contenuto di una playlist modificabile (l'editor).
  editor,

  /// Nome, link, gruppi e canali scelti, regole di una playlist.
  playlist,

  /// Ordine di playlist, gruppi e canali, con i numeri: vale per tutta la
  /// lista dei canali.
  order,
}

/// Una versione della cronologia, senza il suo contenuto.
final class HistoryVersion {
  const HistoryVersion({
    required this.id,
    required this.at,
    required this.until,
    required this.labels,
    required this.edits,
    this.author,
    this.name,
    this.auto = false,
    this.current = false,
    this.entries,
  });

  final int id;

  /// Prima e ultima modifica del gruppo.
  final DateTime at;
  final DateTime until;

  /// Che cosa si è fatto, senza ripetizioni (al più [HistoryStore.maxLabels]).
  final List<String> labels;

  /// Quante modifiche contiene.
  final int edits;

  /// Dispositivo o utente (`null` = non si sa).
  final String? author;

  /// Nome dato dall'utente: una versione con un nome non si cancella da sola.
  final String? name;

  /// Fatta dal programma (per esempio seguendo la playlist di partenza).
  final bool auto;

  /// È com'è adesso.
  final bool current;

  /// Canali, se ha senso contarli.
  final int? entries;

  String get title => labels.isEmpty ? 'Modifica' : labels.first;
  int get more => edits > 1 ? edits - 1 : 0;
}

/// Cronologia delle versioni, dentro l'archivio della libreria.
///
/// Ogni versione è lo stato **dopo** un gruppo di modifiche ravvicinate della
/// stessa persona. I contenuti sono divisi in pezzi compressi, salvati una
/// volta sola: cambiare un canale in un listone costa pochi KB. Tutto avviene
/// nella transazione della modifica: o ci sono tutt'e due, o nessuna.
///
/// L'ultima versione può essere "aperta": il suo contenuto è quello in uso, e
/// si salva solo quando comincia la versione dopo.
final class HistoryStore {
  HistoryStore(this._db, this._now);

  final Database _db;
  final DateTime Function() _now;

  /// Chi sta facendo le modifiche.
  String? author;

  /// Le modifiche più vicine di così stanno nella stessa versione…
  static const pause = Duration(minutes: 10);

  /// …finché il gruppo non dura troppo.
  static const longest = Duration(minutes: 30);
  static const maxLabels = 12;

  /// Le più recenti si tengono tutte per [keepAll]; poi una al giorno per un
  /// mese, una alla settimana per un anno, una al mese.
  static const keepAll = Duration(days: 2);
  static const maxRecent = 100;

  /// Spazio massimo, se l'utente non dice altro.
  static const defaultLimitMb = 200;

  static const schema = '''
        CREATE TABLE history_version(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          scope TEXT NOT NULL,
          target TEXT NOT NULL,
          at INTEGER NOT NULL,
          until INTEGER NOT NULL,
          labels TEXT NOT NULL,
          edits INTEGER NOT NULL,
          author TEXT,
          name TEXT,
          auto INTEGER NOT NULL,
          sealed INTEGER NOT NULL,
          entries INTEGER,
          parts BLOB
        );
        CREATE INDEX history_by_target ON history_version(scope, target, id);
        CREATE TABLE history_chunk(
          hash BLOB PRIMARY KEY,
          refs INTEGER NOT NULL,
          data BLOB NOT NULL
        );
        ''';

  // --------------------------------------------------------------- scrittura

  /// Segna una modifica che sta per avvenire. [live] dà il contenuto com'è
  /// **prima** di lei: si legge solo se comincia una versione nuova. Con
  /// [alone] la modifica ha una versione tutta sua.
  void touch(
    HistoryScope scope,
    String target,
    String label, {
    required List<List<int>>? Function() live,
    int? liveEntries,
    int? entries,
    bool auto = false,
    bool alone = false,
  }) {
    final now = _now();
    final last = _last(scope, target);
    if (last != null && !alone && _goesWith(last, now, auto)) {
      _join(last, label, now, entries: entries);
      return;
    }
    if (last == null) {
      // Com'era prima che la cronologia cominciasse.
      if (live() case final parts?) {
        _insert(
          scope,
          target,
          now,
          'Com\'era prima',
          parts: parts,
          entries: liveEntries,
          sealed: true,
          auto: true,
        );
      }
    } else if (last['parts'] == null) {
      if (live() case final parts?) {
        _db.execute('UPDATE history_version SET parts = ? WHERE id = ?', [
          _store(parts),
          last['id'],
        ]);
      }
    }
    _insert(
      scope,
      target,
      now,
      label,
      entries: entries,
      auto: auto,
      sealed: alone,
    );
    _prune(scope, target, now);
  }

  /// Segna una modifica già fatta a un contenuto piccolo: da [before] ad
  /// [after] (`null` = non esisteva). Se sono uguali non fa niente.
  void record(
    HistoryScope scope,
    String target,
    String label, {
    required String? before,
    required String after,
    bool auto = false,
    bool alone = false,
  }) {
    if (before == after) return;
    final now = _now();
    final last = _last(scope, target);
    if (last == null && before != null) {
      _insert(
        scope,
        target,
        now,
        'Com\'era prima',
        parts: [utf8.encode(before)],
        sealed: true,
        auto: true,
      );
    }
    final parts = [utf8.encode(after)];
    if (last != null && !alone && _goesWith(last, now, auto)) {
      final old = last['parts'] as Uint8List?;
      _db.execute('UPDATE history_version SET parts = ? WHERE id = ?', [
        _store(parts),
        last['id'],
      ]);
      if (old != null) _release(old);
      _join(last, label, now);
      return;
    }
    _insert(scope, target, now, label, parts: parts, auto: auto, sealed: alone);
    _prune(scope, target, now);
  }

  bool _goesWith(Row last, DateTime now, bool auto) {
    if (last['sealed'] == 1 || last['name'] != null) return false;
    final since = now.difference(_time(last['until']));
    if (since.isNegative || since > pause) return false;
    if (now.difference(_time(last['at'])) > longest) return false;
    // Una playlist appena creata si riempie da sola: è la stessa cosa.
    if (auto && last['entries'] == 0) return true;
    return (last['auto'] == 1) == auto && (auto || last['author'] == author);
  }

  void _join(Row last, String label, DateTime now, {int? entries}) {
    final labels = [...(jsonDecode(last['labels'] as String) as List)];
    if (!labels.contains(label) && labels.length < maxLabels) labels.add(label);
    _db.execute(
      'UPDATE history_version SET until = ?, labels = ?, edits = edits + 1, '
      'entries = coalesce(?, entries), sealed = ? WHERE id = ?',
      [
        now.millisecondsSinceEpoch,
        jsonEncode(labels),
        entries,
        // Una playlist appena riempita resta una versione a sé: è il punto di
        // partenza a cui si vuole poter tornare.
        last['entries'] == 0 ? 1 : 0,
        last['id'],
      ],
    );
  }

  void _insert(
    HistoryScope scope,
    String target,
    DateTime now,
    String label, {
    List<List<int>>? parts,
    int? entries,
    required bool auto,
    required bool sealed,
  }) {
    final at = now.millisecondsSinceEpoch;
    _db.execute(
      'INSERT INTO history_version(scope, target, at, until, labels, edits, '
      'author, auto, sealed, entries, parts) '
      'VALUES (?, ?, ?, ?, ?, 1, ?, ?, ?, ?, ?)',
      [
        scope.name,
        target,
        at,
        at,
        jsonEncode([label]),
        auto ? null : author,
        auto ? 1 : 0,
        sealed ? 1 : 0,
        entries,
        parts == null ? null : _store(parts),
      ],
    );
  }

  /// Porta qui una versione salvata da un'edizione precedente del programma.
  void import(
    HistoryScope scope,
    String target,
    DateTime at,
    String label,
    List<List<int>> parts, {
    int? entries,
  }) => _insert(
    scope,
    target,
    at,
    label,
    parts: parts,
    entries: entries,
    auto: false,
    sealed: true,
  );

  /// Dà un nome alla versione [id], che da allora resta (`null` lo toglie).
  void rename(int id, String? name) {
    final text = name?.trim() ?? '';
    _db.execute('UPDATE history_version SET name = ? WHERE id = ?', [
      text.isEmpty
          ? null
          : text.length > 80
          ? text.substring(0, 80)
          : text,
      id,
    ]);
  }

  /// Toglie tutta la cronologia di [target].
  void forget(HistoryScope scope, String target) {
    for (final r in _db.select(
      'SELECT id, parts FROM history_version WHERE scope = ? AND target = ?',
      [scope.name, target],
    )) {
      _delete(r);
    }
  }

  // ----------------------------------------------------------------- lettura

  /// Versioni di [target], dalla più recente.
  List<HistoryVersion> versions(HistoryScope scope, String target) => [
    for (final (i, r) in _db.select(
      'SELECT id, at, until, labels, edits, author, name, auto, entries '
      'FROM history_version WHERE scope = ? AND target = ? ORDER BY id DESC',
      [scope.name, target],
    ).indexed)
      HistoryVersion(
        id: r['id'] as int,
        at: _time(r['at']),
        until: _time(r['until']),
        labels: (jsonDecode(r['labels'] as String) as List).cast<String>(),
        edits: r['edits'] as int,
        author: r['author'] as String?,
        name: r['name'] as String?,
        auto: r['auto'] == 1,
        current: i == 0,
        entries: r['entries'] as int?,
      ),
  ];

  /// Contenuto della versione [id] di [target]. `null` se non c'è più; una
  /// lista vuota se è quella in uso, che va letta da dove sta.
  List<Uint8List>? content(HistoryScope scope, String target, int id) {
    final r = _db.select(
      'SELECT parts FROM history_version '
      'WHERE id = ? AND scope = ? AND target = ?',
      [id, scope.name, target],
    );
    if (r.isEmpty) return null;
    final parts = r.first['parts'] as Uint8List?;
    return parts == null ? const [] : _load(parts);
  }

  /// Etichetta e data di una versione, per dire da dove si è ripristinato.
  DateTime? timeOf(int id) {
    final r = _db.select('SELECT until FROM history_version WHERE id = ?', [
      id,
    ]);
    return r.isEmpty ? null : _time(r.first['until']);
  }

  Row? _last(HistoryScope scope, String target) => _db.select(
    'SELECT * FROM history_version WHERE scope = ? AND target = ? '
    'ORDER BY id DESC LIMIT 1',
    [scope.name, target],
  ).firstOrNull;

  static DateTime _time(Object? v) =>
      DateTime.fromMillisecondsSinceEpoch(v! as int);

  // ------------------------------------------------------------------ spazio

  /// Spazio occupato, in byte.
  int get size =>
      _db
              .select(
                'SELECT coalesce(sum(length(data)), 0) FROM history_chunk',
              )
              .first
              .columnAt(0)
          as int;

  static const _limitKey = 'historyLimitMb';

  /// Spazio massimo in MB.
  int get limitMb {
    final r = _db.select('SELECT value FROM setting WHERE key = ?', [
      _limitKey,
    ]);
    return r.isEmpty
        ? defaultLimitMb
        : int.tryParse(r.first.columnAt(0) as String) ?? defaultLimitMb;
  }

  set limitMb(int mb) {
    _db.execute('INSERT OR REPLACE INTO setting VALUES (?, ?)', [
      _limitKey,
      '${max(1, mb)}',
    ]);
    _fit();
  }

  /// Sfoltisce le versioni vecchie di [target], poi rispetta lo spazio.
  void _prune(HistoryScope scope, String target, DateTime now) {
    final rows = _db.select(
      'SELECT id, until, name, parts FROM history_version '
      'WHERE scope = ? AND target = ? ORDER BY id DESC',
      [scope.name, target],
    );
    final seen = <String>{};
    for (final (i, r) in rows.indexed) {
      // La prima è quella in uso; quelle con un nome restano sempre.
      if (i == 0 || r['name'] != null) continue;
      final t = _time(r['until']);
      final age = now.difference(t);
      if (age <= keepAll) {
        if (i >= maxRecent) _delete(r);
        continue;
      }
      final day = DateTime.utc(t.year, t.month, t.day);
      final slot = age <= const Duration(days: 30)
          ? 'g${day.millisecondsSinceEpoch}'
          : age <= const Duration(days: 365)
          ? 's${day.millisecondsSinceEpoch ~/ Duration.millisecondsPerDay ~/ 7}'
          : 'm${t.year}-${t.month}';
      if (!seen.add(slot)) _delete(r);
    }
    _fit();
  }

  /// Oltre il limite escono le versioni più vecchie senza nome, mai quelle in
  /// uso.
  void _fit() {
    final limit = limitMb * 1024 * 1024;
    var used = size;
    if (used <= limit) return;
    final old = _db.select(
      'SELECT id, parts FROM history_version AS v WHERE name IS NULL AND '
      'parts IS NOT NULL AND id < (SELECT max(id) FROM history_version '
      'WHERE scope = v.scope AND target = v.target) ORDER BY until, id',
    );
    for (final r in old) {
      _delete(r);
      if ((used = size) <= limit) return;
    }
  }

  void _delete(Row r) {
    _db.execute('DELETE FROM history_version WHERE id = ?', [r['id']]);
    if (r['parts'] case final Uint8List parts) _release(parts);
  }

  // ------------------------------------------------------------------- pezzi

  // Una versione è: numero di parti, e per ognuna numero di pezzi e impronte.
  static const _hash = 16;

  Uint8List _store(List<List<int>> parts) {
    final out = BytesBuilder();
    final find = _db.prepare(
      'UPDATE history_chunk SET refs = refs + 1 WHERE hash = ?',
    );
    final add = _db.prepare('INSERT INTO history_chunk VALUES (?, 1, ?)');
    try {
      out.add(_int(parts.length));
      for (final part in parts) {
        final bytes = part is Uint8List ? part : Uint8List.fromList(part);
        final chunks = splitContent(bytes);
        out.add(_int(chunks.length));
        for (final c in chunks) {
          final hash = Uint8List.fromList(
            sha256.convert(c).bytes.sublist(0, _hash),
          );
          out.add(hash);
          find.execute([hash]);
          if (_db.updatedRows == 0) add.execute([hash, gzip.encode(c)]);
        }
      }
    } finally {
      find.close();
      add.close();
    }
    return out.takeBytes();
  }

  static List<int> _int(int n) =>
      Uint8List(4)..buffer.asByteData().setUint32(0, n);

  static List<List<Uint8List>> _hashes(Uint8List parts) {
    final data = ByteData.sublistView(parts);
    var at = 4;
    return [
      for (var p = data.getUint32(0); p > 0; p--)
        () {
          final n = data.getUint32(at);
          at += 4;
          return [
            for (var i = 0; i < n; i++, at += _hash)
              Uint8List.sublistView(parts, at, at + _hash),
          ];
        }(),
    ];
  }

  List<Uint8List> _load(Uint8List parts) {
    final get = _db.prepare('SELECT data FROM history_chunk WHERE hash = ?');
    try {
      return [
        for (final part in _hashes(parts))
          () {
            final out = BytesBuilder(copy: false);
            for (final h in part) {
              out.add(
                gzip.decode(get.select([h]).first.columnAt(0)! as List<int>),
              );
            }
            return out.takeBytes();
          }(),
      ];
    } finally {
      get.close();
    }
  }

  void _release(Uint8List parts) {
    final drop = _db.prepare(
      'UPDATE history_chunk SET refs = refs - 1 WHERE hash = ?',
    );
    try {
      for (final h in _hashes(parts).expand((p) => p)) {
        drop.execute([h]);
      }
    } finally {
      drop.close();
    }
    _db.execute('DELETE FROM history_chunk WHERE refs <= 0');
  }

  static final _gear = () {
    // Valori fissi: con altri, i pezzi già salvati non si ritroverebbero.
    final r = Random(20261228);
    return Uint32List.fromList([
      for (var i = 0; i < 256; i++) r.nextInt(1 << 32),
    ]);
  }();

  /// Divide [bytes] dove lo dice il contenuto e non la posizione: così una
  /// riga aggiunta in cima cambia un pezzo solo, non tutti.
  static List<Uint8List> splitContent(Uint8List bytes) {
    const least = 4 << 10, most = 64 << 10, mask = 0x3fff;
    final out = <Uint8List>[];
    var start = 0;
    while (start < bytes.length) {
      final end = min(start + most, bytes.length);
      var i = min(start + least, end), hash = 0;
      while (i < end) {
        hash = ((hash << 1) + _gear[bytes[i++]]) & 0xffffffff;
        if (hash & mask == 0) break;
      }
      out.add(Uint8List.sublistView(bytes, start, i));
      start = i;
    }
    return out;
  }
}
