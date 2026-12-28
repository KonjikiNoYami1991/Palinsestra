// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:backend_core/backend_core.dart';
import 'package:flutter/foundation.dart';

import 'device_manager.dart';
import 'library_controller.dart';

export 'package:backend_core/backend_core.dart' show MissingChoice;

/// La sincronia delle playlist ([ListSyncService]), da ascoltare
/// nell'interfaccia.
class ListSync extends ListSyncService with ChangeNotifier {
  ListSync({
    required DeviceManager super.manager,
    required super.records,
    super.file,
    super.every,
  }) : super(log: debugPrint) {
    _library.addListener(libraryChanged);
  }

  static Future<ListSync> load(
    File file, {
    required DeviceManager manager,
    required ListRecords records,
  }) async {
    final sync = ListSync(manager: manager, records: records, file: file);
    await sync.read();
    return sync;
  }

  LibraryController get _library => records.library as LibraryController;

  @override
  void notifyListeners() {
    if (!closed) super.notifyListeners();
  }

  @override
  void dispose() {
    _library.removeListener(libraryChanged);
    unawaited(close());
    super.dispose();
  }
}
