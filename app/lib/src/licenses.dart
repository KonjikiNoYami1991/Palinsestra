// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:storage_core/language.dart';

import 'license_data.dart';

export 'license_data.dart';

var _registered = false;

/// Adds the native components to Flutter's license page (`showLicensePage`). It
/// can be called several times: it registers only once.
void registerNativeLicenses([AssetBundle? bundle]) {
  if (_registered) return;
  _registered = true;
  LicenseRegistry.addLicense(() async* {
    final assets = bundle ?? rootBundle;
    for (final c in nativeComponents) {
      final texts = [
        for (final f in c.files) await assets.loadString(licenseAsset(f)),
      ];
      yield LicenseEntryWithLineBreaks(
        [c.name],
        [
          tr(
            'Licence: ${c.license}. Included in: ${c.platforms}.',
            'Licenza: ${c.license}. Incluso in: ${c.platforms}.',
          ),
          ...texts,
        ].join('\n\n'),
      );
    }
  });
}
