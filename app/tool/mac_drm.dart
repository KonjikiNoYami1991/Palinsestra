// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// By hand, on a Mac: the protected channels' frame alone (the real view, page
// and go-between, without libmpv, which virtual Macs cannot start). First La7
// with Apple's module, then a clear stream through the same route; the red box
// must stay above the video and count the clicks.
//   flutter build macos -t tool/mac_drm.dart
import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:library_core/library_core.dart';
import 'package:palinsestra/src/drm_engine.dart';
import 'package:palinsestra/src/ui/drm_surface.dart';
import 'package:stream_core/stream_core.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final log = File(Platform.environment['PROBE_LOG'] ?? '/tmp/probe.log')
      .openWrite();
  void say(Object? what) => log.writeln('$what');
  final engine = DrmEngine();
  engine.failures.listen((f) => say('failure: ${f.message}'));
  engine.buffering.listen((b) => say(b ? 'buffering' : 'playing'));
  final clicks = ValueNotifier(0);
  runApp(
    MaterialApp(
      home: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => say('clicks: ${++clicks.value}'),
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: Colors.black),
            DrmSurface(engine: engine),
            Align(
              child: Container(
                color: Colors.red,
                padding: const EdgeInsets.all(20),
                child: ValueListenableBuilder(
                  valueListenable: clicks,
                  builder: (_, n, _) => Text('above, $n'),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  Future<void> watch(String name, int times) async {
    for (var i = 0; i < times; i++) {
      await Future<void>.delayed(const Duration(seconds: 5));
      final t = await engine.timeline(), s = await engine.stats();
      await log.flush();
      say('$name: ${t?.position} ${s.width}x${s.height} ${s.drm}');
    }
  }

  const la7 = 'plugin://plugin.video.wltvhelper/?play/la7/La7';
  final own = await engine.ownStream(la7, title: 'La7');
  say('la7: ${own?.url}');
  if (own != null) {
    await engine.openProtected(
      own.withOtherwise(() => say('la7: the other route')),
    );
    await watch('la7', 3);
    await engine.stop();
  }
  await DrmEngineProbe(engine).clear(
    'https://devstreaming-cdn.apple.com/videos/streaming/examples/'
    'bipbop_16x9/bipbop_16x9_variant.m3u8',
  );
  await watch('clear', 9);
  await log.flush();
  exit(0);
}

extension type DrmEngineProbe(DrmEngine engine) {
  Future<void> clear(String url) => engine.openProtected(
    DrmSession(
      url: url,
      drm: const DrmInfo([DrmConfig(DrmSystem.fairplay)], manifest: 'hls'),
    ),
  );
}
