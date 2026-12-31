// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:stream_core/stream_core.dart';
import 'package:storage_core/language.dart';

/// How the stream recorded so far is doing: a written verdict (not only
/// colours), speed, lost stretches and a timeline with the gaps.
class RecordingHealthView extends StatelessWidget {
  const RecordingHealthView({super.key, required this.recording, this.free});

  final Recording recording;

  /// Free bytes on disk beyond the reserve, to say how much still fits.
  final int? free;

  static String _mbit(int bits) => tr(
    '${(bits / 1e6).toStringAsFixed(1)} Mbit/s',
    '${(bits / 1e6).toStringAsFixed(1).replaceAll('.', ',')} Mbit/s',
  );

  static String _span(Duration d) => d.inMinutes < 1
      ? '${d.inSeconds} s'
      : d.inHours < 1
      ? '${d.inMinutes} min'
      : '${d.inHours} h ${d.inMinutes % 60} min';

  @override
  Widget build(BuildContext context) {
    final r = recording, h = r.health;
    final scheme = Theme.of(context).colorScheme;
    final running = r.state == RecordingState.recording;
    final (icon, color, label) = r.paused
        ? (
            Icons.pause_circle_outline,
            scheme.onSurfaceVariant,
            tr('Paused', 'In pausa'),
          )
        : switch (h.quality) {
            RecordingQuality.good => (
              Icons.check_circle_outline,
              scheme.primary,
              tr('Good stream', 'Flusso buono'),
            ),
            RecordingQuality.fair => (
              Icons.info_outline,
              scheme.tertiary,
              tr('Some problems', 'Qualche problema'),
            ),
            RecordingQuality.poor => (
              Icons.warning_amber,
              scheme.error,
              tr('Many problems', 'Molti problemi'),
            ),
          };
    final now = running && !r.paused ? h.rate(DateTime.now()) : null;
    final average = h.averageRate;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(child: Icon(icon, size: 16, color: color)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  [
                    label,
                    if (now != null)
                      tr('now ${_mbit(now)}', 'adesso ${_mbit(now)}'),
                    if (average != null)
                      tr(
                        'average ${_mbit(average)}',
                        'media ${_mbit(average)}',
                      ),
                    if (h.holeCount > 0)
                      tr(
                        '${h.holeCount} ${h.holeCount == 1 ? 'interruption' : 'interruptions'}, '
                            '${_span(h.lost)} lost',
                        '${h.holeCount} '
                            '${h.holeCount == 1 ? 'interruzione' : 'interruzioni'}'
                            ', ${_span(h.lost)} persi',
                      ),
                    if (h.errors > 0)
                      tr(
                        '${h.errors} errors in the stream',
                        '${h.errors} errori nel flusso',
                      ),
                    if ((free, average) case (final f?, final a?)
                        when a > 0 && f > 0)
                      tr(
                        'room for about ${_span(Duration(seconds: f * 8 ~/ a))}',
                        'spazio per circa '
                            '${_span(Duration(seconds: f * 8 ~/ a))}',
                      ),
                  ].join(' · '),
                ),
              ),
            ],
          ),
          if (h.holes.isNotEmpty) ...[
            const SizedBox(height: 4),
            ExcludeSemantics(
              child: SizedBox(
                height: 6,
                width: double.infinity,
                child: CustomPaint(
                  painter: _HolesPainter(
                    from: r.from,
                    to: running ? DateTime.now() : r.to,
                    holes: h.holes,
                    ok: scheme.primary,
                    missing: scheme.error,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _HolesPainter extends CustomPainter {
  const _HolesPainter({
    required this.from,
    required this.to,
    required this.holes,
    required this.ok,
    required this.missing,
  });

  final DateTime from;
  final DateTime to;
  final List<RecordingHole> holes;
  final Color ok;
  final Color missing;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = ok);
    final total = max(1, to.difference(from).inMilliseconds);
    double x(DateTime t) =>
        (t.difference(from).inMilliseconds / total).clamp(0, 1) * size.width;
    final paint = Paint()..color = missing;
    for (final h in holes) {
      final a = x(h.at);
      // Even a short gap must be visible.
      final b = max(a + 3, x(h.at.add(h.length)));
      canvas.drawRect(Rect.fromLTRB(a, 0, b, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(_HolesPainter old) => true;
}
