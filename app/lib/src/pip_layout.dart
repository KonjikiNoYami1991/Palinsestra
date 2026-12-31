// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:math';
import 'dart:ui';

import 'package:storage_core/language.dart';

/// Corner of the video where the tiles are.
enum PipCorner {
  topLeft(('Top left', 'In alto a sinistra'), left: true, top: true),
  topRight(('Top right', 'In alto a destra'), left: false, top: true),
  bottomLeft(('Bottom left', 'In basso a sinistra'), left: true, top: false),
  bottomRight(('Bottom right', 'In basso a destra'), left: false, top: false);

  const PipCorner(this._label, {required this.left, required this.top});

  final (String, String) _label;
  String get label => trPair(_label);
  final bool left;
  final bool top;

  /// The one closest to [at] in a video of [size].
  static PipCorner nearest(Offset at, Size size) => values.firstWhere(
    (c) => c.left == at.dx < size.width / 2 && c.top == at.dy < size.height / 2,
  );
}

/// Width of the tiles, as a fraction of the video's.
enum PipSize {
  small(('Small', 'Piccoli'), 0.18),
  medium(('Medium', 'Medi'), 0.25),
  large(('Large', 'Grandi'), 0.33);

  const PipSize(this._label, this.share);

  final (String, String) _label;
  String get label => trPair(_label);
  final double share;
}

/// Space between the tiles and from the edges.
const pipGap = 12.0;

/// Size of each of the [count] 16:9 tiles in a column within a video [width]
/// wide, with [height] free points: they shrink until they all fit.
Size pipTileSize(double width, double height, int count, PipSize size) {
  final wanted = max(width * size.share, 150.0);
  final room = (height - pipGap * (count + 1)) / count;
  final h = max(24.0, min(wanted * 9 / 16, room));
  return Size(h * 16 / 9, h);
}
