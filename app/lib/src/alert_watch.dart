// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:library_core/library_core.dart';

import 'local_recorder.dart';
import 'server_recorder.dart';

/// Looks now and then at what calls for attention, here and on the linked
/// servers, and tells each urgent thing only once until the app is closed.
final class AlertWatch {
  AlertWatch(
    this.recorder,
    this.tell, {
    Duration first = const Duration(seconds: 20),
    Duration every = const Duration(minutes: 5),
  }) {
    _timers = [Timer(first, look), Timer.periodic(every, (_) => look())];
  }

  final LocalRecorder recorder;

  /// [titles]: the new ones, never empty.
  final void Function(List<String> titles) tell;
  late final List<Timer> _timers;
  final _told = <String>{};
  bool _looking = false;
  bool _closed = false;

  Future<void> look() async {
    if (_looking || _closed) return;
    _looking = true;
    final news = <String>[];
    void add(String where, String id, String title) {
      if (_told.add('$where $id $title')) news.add(title);
    }

    try {
      for (final a in await recorder.alerts()) {
        if (a.urgent) add('', a.id, a.title);
      }
      final link = ServerRecorder(recorder.library.backend);
      for (final s in await link.servers()) {
        try {
          final admin = await link.accessTo(s.target);
          for (final a in await admin?.alerts() ?? const <ServerAlert>[]) {
            if (a.urgent) add('${s.target.base}', a.id, a.title);
          }
        } on Object {
          // Off or out of reach: the recordings page says so.
        }
      }
    } on Object {
      // The next round will do.
    } finally {
      _looking = false;
    }
    if (!_closed && news.isNotEmpty) tell(news);
  }

  void close() {
    _closed = true;
    for (final t in _timers) {
      t.cancel();
    }
  }
}
