// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:m3u_core/m3u_core.dart';
import 'package:storage_core/language.dart';

import 'derived.dart';

/// Editor of a derived playlist: only the child is edited, never the originals.
/// Every operation keeps entries and origins aligned; a removed entry does not
/// come back from the parent (it stays among those already seen).

/// Editor row (simple data, for the interface).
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

  /// Position in the child.
  final int index;
  final String title;
  final String url;
  final String? group;

  /// Editable fields ([editableFields] and the other attributes present).
  final Map<String, String?> fields;

  /// Parent it comes from (`null` = independent entry).
  final String? parentId;

  /// Fields changed both by you and by the parent.
  final Set<String> conflicts;

  /// The parent's values for the conflicting fields.
  final Map<String, String?> parentValues;

  /// Gone from the parent.
  final bool missing;

  bool get autonomous => parentId == null;

  /// True if [query] (case-insensitive) appears in the name, group, `tvg-id` or
  /// address.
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

/// Fields always shown in the edit panel, in order.
const editableFields = [
  'title',
  'url',
  'group',
  'attr:tvg-id',
  'attr:tvg-name',
  'attr:tvg-logo',
  'attr:tvg-chno',
];

/// Editor rows of [state].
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
  /// Changes the fields of an entry (`null` = remove it). If a field becomes
  /// equal to the parent's again, its conflict closes.
  void editEntry(int index, Map<String, String?> changes) {
    final e = document.entries[index];
    for (final MapEntry(key: f, value: v) in changes.entries) {
      if (f == 'title' && (v == null || v.trim().isEmpty)) {
        throw ArgumentError(
          tr('The name cannot be empty', 'Il nome non può essere vuoto'),
        );
      }
      if (f == 'url' && (v == null || v.trim().isEmpty)) {
        throw ArgumentError(
          tr(
            'The address cannot be empty',
            'L\'indirizzo non può essere vuoto',
          ),
        );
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

  /// New independent entry at position [at] (at the end if `null`).
  int addNewEntry({
    required String title,
    required String url,
    String? group,
    int? at,
  }) {
    if (title.trim().isEmpty || url.trim().isEmpty) {
      throw ArgumentError(
        tr('Name and address are needed', 'Servono nome e indirizzo'),
      );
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

  /// Independent copy of entry [index], right after it.
  int duplicateEntry(int index) {
    final copy = entryFromText(
      entryText(document.entries[index]),
      eol: document.eol,
    );
    document.addEntry(copy, index: index + 1);
    origins.insert(index + 1, null);
    return index + 1;
  }

  /// Removes the entries [indexes].
  void removeEntries(Set<int> indexes) => removeEntriesAt(indexes);

  /// Moves entry [index] to position [to].
  void moveEntryTo(int index, int to) {
    final n = origins.length;
    to = to.clamp(0, n - 1);
    if (index == to || index < 0 || index >= n) return;
    document.moveEntry(document.entries[index], to);
    origins.insert(to, origins.removeAt(index));
  }
}

/// Undo/redo for a child: every step is a copy of the state (document and
/// origins), compressed. The number of steps has no limit, the memory does
/// ([maxBytes]): beyond it the oldest ones go.
final class EditHistory {
  EditHistory({this.maxBytes = 48 << 20});

  final int maxBytes;
  final _undo = <_Snapshot>[];
  final _redo = <_Snapshot>[];

  /// The state before the edit in progress, not compressed yet: the edit may
  /// change nothing.
  ({List<int> bytes, String meta, String label})? _open;

  int get undoCount => _undo.length + (_open == null ? 0 : 1);
  int get redoCount => _redo.length;

  /// To be called before every edit, with the state as it is now.
  void record(DerivedState state, String label) {
    _close();
    _open = (
      bytes: state.document.toBytes(),
      meta: state.encodeMeta(),
      label: label,
    );
    _redo.clear();
  }

  void _close() {
    final open = _open;
    if (open == null) return;
    _open = null;
    _undo.add(_Snapshot(open.bytes, open.meta, open.label));
    var size = _undo.fold(0, (n, s) => n + s.size);
    while (_undo.length > 1 && size > maxBytes) {
      size -= _undo.removeAt(0).size;
    }
  }

  /// Label of the next "undo" (`null` if there is none).
  String? get undoLabel => _open?.label ?? _undo.lastOrNull?.label;
  String? get redoLabel => _redo.lastOrNull?.label;

  /// Previous state, starting from [current] (`null` if there is none).
  DerivedState? undo(DerivedState current) {
    _close();
    return _step(_undo, _redo, current);
  }

  DerivedState? redo(DerivedState current) {
    _close();
    return _step(_redo, _undo, current);
  }

  DerivedState? _step(
    List<_Snapshot> from,
    List<_Snapshot> to,
    DerivedState current,
  ) {
    if (from.isEmpty) return null;
    final snap = from.removeLast();
    to.add(
      _Snapshot(current.document.toBytes(), current.encodeMeta(), snap.label),
    );
    return DerivedState.decode(
      sourceId: current.sourceId,
      follow: current.follow,
      parents: current.parents,
      bytes: snap.bytes,
      meta: snap.meta,
      version: current.version,
    );
  }

  /// If [state] is identical to the last recorded step it discards it (the edit
  /// changed nothing) and returns `false`.
  bool keepIfChanged(DerivedState state) {
    final open = _open;
    if (open == null) return true;
    if (open.meta == state.encodeMeta() &&
        _sameBytes(open.bytes, state.document.toBytes())) {
      _open = null;
      return false;
    }
    _close();
    return true;
  }

  static bool _sameBytes(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Discards the last recorded step (failed edit).
  void dropLast() {
    if (_open != null) {
      _open = null;
    } else if (_undo.isNotEmpty) {
      _undo.removeLast();
    }
  }

  void clear() {
    _open = null;
    _undo.clear();
    _redo.clear();
  }
}

final class _Snapshot {
  _Snapshot(List<int> bytes, String meta, this.label)
    : _bytes = _codec.encode(bytes),
      _meta = _codec.encode(utf8.encode(meta));

  static final _codec = GZipCodec(level: 1);

  final List<int> _bytes;
  final List<int> _meta;
  final String label;

  int get size => _bytes.length + _meta.length;
  List<int> get bytes => _codec.decode(_bytes);
  String get meta => utf8.decode(_codec.decode(_meta));
}
