// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:math';
import 'dart:ui';

/// Angolo del video in cui stanno i riquadri.
enum PipCorner {
  topLeft('In alto a sinistra', left: true, top: true),
  topRight('In alto a destra', left: false, top: true),
  bottomLeft('In basso a sinistra', left: true, top: false),
  bottomRight('In basso a destra', left: false, top: false);

  const PipCorner(this.label, {required this.left, required this.top});

  final String label;
  final bool left;
  final bool top;

  /// Il più vicino a [at] in un video grande [size].
  static PipCorner nearest(Offset at, Size size) => values.firstWhere(
    (c) => c.left == at.dx < size.width / 2 && c.top == at.dy < size.height / 2,
  );
}

/// Larghezza dei riquadri, come parte di quella del video.
enum PipSize {
  small('Piccoli', 0.18),
  medium('Medi', 0.25),
  large('Grandi', 0.33);

  const PipSize(this.label, this.share);

  final String label;
  final double share;
}

/// Spazio tra i riquadri e dai bordi.
const pipGap = 12.0;

/// Misura di ognuno dei [count] riquadri 16:9 in colonna in un video largo
/// [width], con [height] punti liberi: si stringono finché ci stanno tutti.
Size pipTileSize(double width, double height, int count, PipSize size) {
  final wanted = max(width * size.share, 150.0);
  final room = (height - pipGap * (count + 1)) / count;
  final h = max(24.0, min(wanted * 9 / 16, room));
  return Size(h * 16 / 9, h);
}
