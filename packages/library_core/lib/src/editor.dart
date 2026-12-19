// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:m3u_core/m3u_core.dart';

import 'derived.dart';

/// Editor di una playlist derivata: si modifica solo la figlia, mai gli
/// originali. Ogni operazione tiene allineate voci e provenienze; una voce
/// tolta non torna dalla madre (resta tra quelle già viste).

/// Riga dell'editor (dati semplici, per l'interfaccia).
final class EditorRow {
  const EditorRow({
    required this.index,
    required this.title,
    required this.url,
    required this.fields,
    this.group,
    this.parentId,
    this.conflicts = const {},
    this.parentValues = const {},
    this.missing = false,
  });

  /// Posizione nella figlia.
  final int index;
  final String title;
  final String url;
  final String? group;

  /// Campi modificabili ([editableFields] e gli altri attributi presenti).
  final Map<String, String?> fields;

  /// Madre da cui viene (`null` = voce autonoma).
  final String? parentId;

  /// Campi cambiati sia da te sia dalla madre.
  final Set<String> conflicts;

  /// Valori della madre per i campi in conflitto.
  final Map<String, String?> parentValues;

  /// Sparita dalla madre.
  final bool missing;

  bool get autonomous => parentId == null;

  /// Vero se [query] (senza maiuscole) compare nel nome, nel gruppo, nel
  /// `tvg-id` o nell'indirizzo.
  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return [
      title,
      group,
      fields['attr:tvg-id'],
      url,
    ].any((v) => v != null && v.toLowerCase().contains(q));
  }
}

/// Campi mostrati sempre nel pannello di modifica, nell'ordine.
const editableFields = [
  'title',
  'url',
  'group',
  'attr:tvg-id',
  'attr:tvg-name',
  'attr:tvg-logo',
  'attr:tvg-chno',
];

/// Righe dell'editor di [state].
List<EditorRow> editorRows(DerivedState state) {
  final entries = state.document.entries;
  return [
    for (var i = 0; i < entries.length; i++)
      _row(i, entries[i], state.origins[i]),
  ];
}

EditorRow _row(int i, M3uEntry e, EntryOrigin? o) {
  final parent = o == null || o.conflicts.isEmpty
      ? null
      : entryFromText(o.base);
  return EditorRow(
    index: i,
    title: e.title,
    url: e.url,
    group: e.group,
    fields: {
      for (final f in editableFields) f: entryField(e, f),
      for (final k in e.attributes.keys)
        if (k.toLowerCase() != 'group-title') 'attr:$k': e.attribute(k),
    },
    parentId: o?.parentId,
    conflicts: o?.conflicts ?? const {},
    parentValues: {
      if (parent != null)
        for (final f in o!.conflicts) f: entryField(parent, f),
    },
    missing: o?.missing ?? false,
  );
}

extension DerivedEditing on DerivedState {
  /// Cambia i campi di una voce (`null` = toglilo). Se un campo torna
  /// uguale a quello della madre, il suo conflitto si chiude.
  void editEntry(int index, Map<String, String?> changes) {
    final e = document.entries[index];
    for (final MapEntry(key: f, value: v) in changes.entries) {
      if (f == 'title' && (v == null || v.trim().isEmpty)) {
        throw ArgumentError('Il nome non può essere vuoto');
      }
      if (f == 'url' && (v == null || v.trim().isEmpty)) {
        throw ArgumentError('L\'indirizzo non può essere vuoto');
      }
      if (entryField(e, f) != v) setEntryField(e, f, v);
    }
    final o = origins[index];
    if (o != null && o.conflicts.isNotEmpty) {
      final parent = entryFromText(o.base);
      origins[index] = o.copyWith(
        conflicts: {
          for (final f in o.conflicts)
            if (entryField(e, f) != entryField(parent, f)) f,
        },
      );
    }
  }

  /// Nuova voce autonoma in posizione [at] (in fondo se `null`).
  int addNewEntry({
    required String title,
    required String url,
    String? group,
    int? at,
  }) {
    if (title.trim().isEmpty || url.trim().isEmpty) {
      throw ArgumentError('Servono nome e indirizzo');
    }
    final entry = M3uEntry.create(
      title: title.trim(),
      url: url.trim(),
      attributes: {
        if (group != null && group.trim().isNotEmpty)
          'group-title': group.trim(),
      },
      eol: document.eol,
    );
    final index = (at ?? origins.length).clamp(0, origins.length);
    document.addEntry(entry, index: index);
    origins.insert(index, null);
    return index;
  }

  /// Copia autonoma della voce [index], subito dopo di lei.
  int duplicateEntry(int index) {
    final copy = entryFromText(
      entryText(document.entries[index]),
      eol: document.eol,
    );
    document.addEntry(copy, index: index + 1);
    origins.insert(index + 1, null);
    return index + 1;
  }

  /// Toglie le voci [indexes].
  void removeEntries(Set<int> indexes) {
    final entries = document.entries;
    for (final i in indexes.toList()..sort((a, b) => b.compareTo(a))) {
      if (i < 0 || i >= entries.length) continue;
      document.removeEntry(entries[i]);
      origins.removeAt(i);
    }
  }

  /// Sposta la voce [index] in posizione [to].
  void moveEntryTo(int index, int to) {
    final n = origins.length;
    to = to.clamp(0, n - 1);
    if (index == to || index < 0 || index >= n) return;
    document.moveEntry(document.entries[index], to);
    origins.insert(to, origins.removeAt(index));
  }
}

/// Annulla/ripeti senza limiti di numero per una figlia: ogni passo è una
/// copia compatta dello stato (documento e provenienze).
final class EditHistory {
  final _undo = <_Snapshot>[];
  final _redo = <_Snapshot>[];

  int get undoCount => _undo.length;
  int get redoCount => _redo.length;

  /// Da chiamare prima di ogni modifica, con lo stato com'è ora.
  void record(DerivedState state, String label) {
    _undo.add(_Snapshot.of(state, label));
    _redo.clear();
  }

  /// Etichetta del prossimo "annulla" (`null` se non c'è).
  String? get undoLabel => _undo.lastOrNull?.label;
  String? get redoLabel => _redo.lastOrNull?.label;

  /// Stato precedente, partendo da [current] (`null` se non c'è).
  DerivedState? undo(DerivedState current) => _step(_undo, _redo, current);

  DerivedState? redo(DerivedState current) => _step(_redo, _undo, current);

  DerivedState? _step(
    List<_Snapshot> from,
    List<_Snapshot> to,
    DerivedState current,
  ) {
    if (from.isEmpty) return null;
    final snap = from.removeLast();
    to.add(_Snapshot.of(current, snap.label));
    return DerivedState.decode(
      sourceId: current.sourceId,
      follow: current.follow,
      parents: current.parents,
      bytes: snap.bytes,
      meta: snap.meta,
      version: current.version,
    );
  }

  /// Se [state] è identico all'ultimo passo registrato lo scarta (la
  /// modifica non ha cambiato nulla) e restituisce `false`.
  bool keepIfChanged(DerivedState state) {
    final last = _undo.lastOrNull;
    if (last == null) return true;
    if (last.meta == state.encodeMeta() &&
        _sameBytes(last.bytes, state.document.toBytes())) {
      _undo.removeLast();
      return false;
    }
    return true;
  }

  static bool _sameBytes(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Scarta l'ultimo passo registrato (modifica non riuscita).
  void dropLast() {
    if (_undo.isNotEmpty) _undo.removeLast();
  }

  void clear() {
    _undo.clear();
    _redo.clear();
  }
}

final class _Snapshot {
  _Snapshot(this.bytes, this.meta, this.label);

  factory _Snapshot.of(DerivedState s, String label) =>
      _Snapshot(s.document.toBytes(), s.encodeMeta(), label);

  final List<int> bytes;
  final String meta;
  final String label;
}
