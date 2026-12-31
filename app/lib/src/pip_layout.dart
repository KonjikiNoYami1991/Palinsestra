// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:math';
import 'dart:ui';

/// Corner of the video where the tiles are.
enum PipCorner {
  topLeft('In alto a sinistra', left: true, top: true),
  topRight('In alto a destra', left: false, top: true),
  bottomLeft('In basso a sinistra', left: true, top: false),
  bottomRight('In basso a destra', left: false, top: false);

  const PipCorner(this.label, {required this.left, required this.top});

  final String label;
  final bool left;
  final bool top;

  /// The one closest to [at] in a video of [size].
  static PipCorner nearest(Offset at, Size size) => values.firstWhere(
    (c) => c.left == at.dx < size.width / 2 && c.top == at.dy < size.height / 2,
  );
}

/// Width of the tiles, as a fraction of the video's.
enum PipSize {
  small('Piccoli', 0.18),
  medium('Medi', 0.25),
  large('Grandi', 0.33);

  const PipSize(this.label, this.share);

  final String label;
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
