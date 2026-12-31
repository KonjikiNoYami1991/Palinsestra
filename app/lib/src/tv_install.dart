// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:backend_core/backend_core.dart';
import 'package:flutter/foundation.dart';

export 'package:backend_core/backend_core.dart'
    show DownloadPage, InstallPackage, InstallStage, InstallTarget;

/// The installer for TVs ([TvInstaller]), for the interface to listen to.
class InstallController extends TvInstaller with ChangeNotifier {
  InstallController({required super.folder, super.helper, super.ownPackage})
    : super(log: debugPrint);
}
