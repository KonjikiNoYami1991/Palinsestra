// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:backend_core/backend_core.dart';
import 'package:library_core/library_core.dart';
import 'package:storage_core/language.dart';

import 'server.dart' show ApiError;

/// Clean-up of duplicates and derived playlists, from the administration page.
/// The work is that of the app (`Backend`); here it only travels as JSON.
///
/// The original playlists are never changed: entries are hidden, and the
/// children are copies. What to hide is worked out again here from the sets the
/// page names, so an old page cannot hide anything else.
final class Tidy {
  Tidy(this.backend, this.apply);

  final Backend backend;
  final void Function(LibraryUpdate update) apply;

  static ApiError _invalid(String en, String it) =>
      ApiError(400, 'invalid', tr(en, it));

  static ApiError get _changed => ApiError(
    409,
    'changed',
    tr(
      'The playlist has changed in the meantime: look again and retry',
      'La playlist intanto è cambiata: riguarda e riprova',
    ),
  );

  // ------------------------------------------------------------- duplicates

  Future<Map<String, Object?>> duplicates() async {
    final sets = await backend.duplicates();
    return {
      'sets': [
        for (final d in sets)
          {
            'id': d.id,
            'reason': d.reason.name,
            'certain': d.isCertain,
            'members': [
              for (final m in d.members)
                {
                  'title': m.title,
                  'group': m.group.join(' › '),
                  'source': m.source,
                  // It may contain the password of a subscription.
                  'url': redactUrl(m.url),
                  'extra': m.extra,
                },
            ],
          },
      ],
      'hidden': [
        for (final h in await backend.hiddenVariants())
          {..._key(h.key), 'from': h.source},
      ],
    };
  }

  /// One of: `hide` (ids of sets), `certain: true` (all the certain ones),
  /// `separate` / `together` (id of a set), `show` (entries hidden before).
  /// Answers with the entries hidden, to undo.
  Future<Map<String, Object?>> changeDuplicates(
    Map<String, Object?> body,
  ) async {
    switch (body) {
      case {'certain': true}:
        return _hide((d) => d.isCertain);
      case {'hide': final List<Object?> ids}:
        final wanted = ids.toSet();
        return _hide((d) => wanted.contains(d.id));
      case {'separate': final String id}:
        if (!(await backend.duplicates()).any((d) => d.id == id)) {
          throw _changed;
        }
        await backend.setDuplicateDismissed(id, true);
      case {'together': final String id}:
        await backend.setDuplicateDismissed(id, false);
      case {'show': final List<Object?> keys}:
        apply(
          await backend.setHidden({for (final k in keys) _keyOf(k)}, false),
        );
      default:
        throw _invalid('Nothing to do', 'Niente da fare');
    }
    return const {'hidden': <Object?>[]};
  }

  Future<Map<String, Object?>> _hide(
    bool Function(DuplicateView set) which,
  ) async {
    final keys = {
      for (final d in await backend.duplicates())
        if (which(d)) ...d.extras,
    };
    if (keys.isEmpty) throw _changed;
    apply(await backend.setHidden(keys, true));
    return {
      'hidden': [for (final k in keys) _key(k)],
    };
  }

  static Map<String, Object?> _key(VariantKey k) => {
    'playlist': k.sourceId,
    'title': k.title,
    'ordinal': k.ordinal,
  };

  static VariantKey _keyOf(Object? v) => switch (v) {
    {
      'playlist': final String source,
      'title': final String title,
      'ordinal': final int ordinal,
    } =>
      VariantKey(source, title, ordinal),
    _ => throw _invalid('show: invalid entry', 'show: voce non valida'),
  };

  // ------------------------------------------------------ derived playlists

  Future<Map<String, Object?>> derived() async => {
    for (final MapEntry(key: id, value: d)
        in (await backend.derivedFamily()).entries)
      id: {
        'follow': d.follow,
        'parents': [
          for (final p in d.parents)
            {
              'id': p.parentId,
              'newChannels': p.newChannels.name,
              'entries': d.fromParent[p.parentId] ?? 0,
            },
        ],
        'entries': d.entries,
        'independent': d.autonomous,
        'pending': [
          for (final (i, p) in d.pending.indexed)
            {
              'index': i,
              'title': p.title,
              'group': p.group,
              'parent': p.parentId,
            },
        ],
        'missing': d.missing,
        'conflicts': [
          for (final c in d.conflicts)
            {
              'index': c.index,
              'title': c.title,
              'fields': [for (final f in c.fields) f.replaceFirst('attr:', '')],
            },
        ],
      },
  };

  Future<String> create(Map<String, Object?> body, List<SourceRow> all) async {
    final parents = _parents(body['parents']);
    if (parents == null || parents.isEmpty) {
      throw _invalid(
        'Choose at least one playlist to start from',
        'Scegli almeno una playlist di partenza',
      );
    }
    final name = switch (body['name']) {
      final String s when s.trim().isNotEmpty && s.trim().length <= 200 =>
        s.trim(),
      _ => throw _invalid('name: required field', 'name: campo obbligatorio'),
    };
    _known(parents, all);
    final id = 'd${DateTime.now().microsecondsSinceEpoch}';
    apply(
      await backend.createDerived(
        id: id,
        name: name,
        parents: parents,
        follow: body['follow'] != false,
      ),
    );
    // Parent and child both on would show every channel twice. But where the
    // channels are still to be approved, turning the parent off would leave
    // nothing to watch.
    if (body['parentsOff'] == true) {
      for (final (source, _) in all) {
        if (source.enabled &&
            parents.any(
              (p) =>
                  p.parentId == source.id &&
                  p.newChannels != NewChannels.review,
            )) {
          apply(await backend.editSource(source.copyWith(enabled: false)));
        }
      }
    }
    return id;
  }

  Future<void> change(
    String id,
    Map<String, Object?> body,
    List<SourceRow> all,
  ) async {
    final now = await _child(id);
    final parents = _parents(body['parents']);
    if (parents != null) {
      _known(parents, all);
      for (final p in parents) {
        if (!now.parentIds.contains(p.parentId) &&
            !await backend.canAddParent(id, p.parentId)) {
          throw _invalid(
            'That playlist comes from this one: it cannot be its parent',
            'Quella playlist deriva da questa: non può esserne la madre',
          );
        }
      }
    }
    final follow = body['follow'];
    apply(
      await backend.updateDerived(
        id,
        follow: follow is bool ? follow : null,
        parents: parents,
      ),
    );
    // A parent just added: its channels are expected right away.
    if (parents != null &&
        parents.any((p) => !now.parentIds.contains(p.parentId))) {
      apply(await backend.refreshNow(sourceId: id));
    }
  }

  /// `approve`, and `entries`: `index` and `title` of each, as in [derived].
  Future<Map<String, Object?>> resolvePending(
    String id,
    Map<String, Object?> body,
  ) async {
    final now = await _child(id);
    final approve = body['approve'];
    final entries = _entries(body['entries']);
    if (approve is! bool || entries.isEmpty) {
      throw _invalid('Nothing to do', 'Niente da fare');
    }
    for (final e in entries) {
      if (now.pending.elementAtOrNull(e.index)?.title != e.title) {
        throw _changed;
      }
    }
    apply(
      await backend.resolvePending(id, {
        for (final e in entries) e.index,
      }, approve: approve),
    );
    return {'done': entries.length};
  }

  /// The parent's values for entry `index` (`title`), changed on both sides.
  Future<Map<String, Object?>> takeParent(
    String id,
    Map<String, Object?> body,
  ) async {
    final now = await _child(id);
    final e = _entries([body]).single;
    if (!now.conflicts.any((c) => c.index == e.index && c.title == e.title)) {
      throw _changed;
    }
    apply(await backend.takeParentValues(id, e.index));
    return const {'done': 1};
  }

  Future<DerivedSummary> _child(String id) async =>
      (await backend.derivedFamily())[id] ??
      (throw ApiError(
        404,
        'not_found',
        tr('Derived playlist gone', 'Playlist derivata sparita'),
      ));

  static List<({int index, String title})> _entries(Object? v) => [
    if (v is List)
      for (final e in v)
        switch (e) {
          {'index': final int index, 'title': final String title}
              when index >= 0 =>
            (index: index, title: title),
          _ => throw _invalid('Invalid entry', 'Voce non valida'),
        },
  ];

  static List<ParentLink>? _parents(Object? v) => v == null
      ? null
      : v is! List
      ? throw _invalid('parents: invalid type', 'parents: tipo non valido')
      : [
          for (final p in v)
            switch (p) {
              {'id': final String id} => ParentLink(
                id,
                newChannels: NewChannels.values.firstWhere(
                  (n) => n.name == (p['newChannels'] ?? 'include'),
                  orElse: () => throw _invalid(
                    'newChannels: invalid value',
                    'newChannels: valore non valido',
                  ),
                ),
              ),
              _ => throw _invalid(
                'parents: invalid value',
                'parents: valore non valido',
              ),
            },
        ];

  static void _known(List<ParentLink> parents, List<SourceRow> all) {
    final ids = {for (final (s, _) in all) s.id};
    if (!parents.every((p) => ids.contains(p.parentId)) ||
        {for (final p in parents) p.parentId}.length != parents.length) {
      throw _invalid(
        'One of the playlists is no longer there',
        'Una delle playlist non c\'è più',
      );
    }
  }
}

typedef SourceRow = (PlaylistSource, SourceStatus?);
