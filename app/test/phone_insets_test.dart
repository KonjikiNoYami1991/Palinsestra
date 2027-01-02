// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:palinsestra/src/library_controller.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/settings.dart';
import 'package:palinsestra/src/ui/app.dart';

import 'helpers.dart';

/// The video, which says how many times it was created.
class _Video extends StatefulWidget {
  const _Video(this.created);

  final VoidCallback created;

  @override
  State<_Video> createState() => _VideoState();
}

class _VideoState extends State<_Video> {
  @override
  void initState() {
    super.initState();
    widget.created();
  }

  @override
  Widget build(BuildContext context) =>
      const ColoredBox(color: Color(0xFF000000), child: SizedBox.expand());
}

/// Android 15 and later and every iPhone draw the app under the status bar,
/// the navigation bar and the notch: what is there cannot be tapped.
void main() {
  const upright = (
    size: Size(400, 860),
    bars: FakeViewPadding(top: 48, bottom: 48),
  );
  const sideways = (
    size: Size(860, 400),
    bars: FakeViewPadding(left: 48, right: 48, top: 24, bottom: 21),
  );
  late PlaybackController playback;
  late FakeWindow window;
  late int created;

  Future<void> start(
    WidgetTester tester,
    ({Size size, FakeViewPadding bars}) phone, {
    bool empty = false,
  }) async {
    tester.view
      ..physicalSize = phone.size
      ..devicePixelRatio = 1
      ..padding = phone.bars
      ..viewPadding = phone.bars;
    addTearDown(tester.view.reset);
    final t = (await tester.runAsync(testBackend))!;
    addTearDown(
      () => tester.runAsync(() async {
        await t.backend.close();
        t.dir.deleteSync(recursive: true);
      }),
    );
    created = 0;
    final lib = LibraryController(t.backend);
    final engine = FakeEngine();
    playback = PlaybackController(engine);
    await tester.pumpWidget(
      PalinsestraApp(
        library: lib,
        playback: playback,
        settings: AppSettings(),
        video: (_) => _Video(() => created++),
        window: window = FakeWindow(),
      ),
    );
    if (empty) return;
    await tester.runAsync(
      () => lib.addSource(name: 'Prova', location: t.playlistFile.path),
    );
    await tester.pump();
    await playback.play(lib.library!.root.allChannels.first);
    engine.ready(); // no wait for the source left behind
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// Buttons and texts that end up, even in part, under the system bars.
  List<String> covered(
    WidgetTester tester,
    ({Size size, FakeViewPadding bars}) phone,
  ) {
    final free = Rect.fromLTRB(
      phone.bars.left,
      phone.bars.top,
      phone.size.width - phone.bars.right,
      phone.size.height - phone.bars.bottom,
    );
    return [
      for (final f in [
        find.byType(IconButton),
        find.byType(ButtonStyleButton),
        find.byType(Text),
      ])
        for (final e in f.hitTestable().evaluate())
          if (tester.getRect(find.byElementPredicate((x) => x == e))
              case final r
              // A row cut by the end of a list is reached by scrolling.
              when Scrollable.maybeOf(e, axis: Axis.vertical) == null
                  ? r.intersect(free) != r
                  : r.left < free.left || r.right > free.right)
            '${e.widget} $r',
    ];
  }

  for (final (name, phone) in [('upright', upright), ('sideways', sideways)]) {
    testWidgets('phone $name: nothing under the system bars', (tester) async {
      await start(tester, phone);
      expect(covered(tester, phone), isEmpty);
      // The last channel can be scrolled clear of the navigation bar.
      final rows = find.byType(ListTile).hitTestable();
      await tester.drag(rows.last, const Offset(0, -2000));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(
        tester.getRect(rows.last).bottom,
        lessThanOrEqualTo(phone.size.height - phone.bars.bottom),
      );

      // Full screen: the picture takes everything, the controls do not.
      await tester.tap(find.byKey(const Key('player-fullscreen')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(window.fullscreen, [true]);
      expect(created, 1);
      expect(tester.getRect(find.byType(_Video)), Offset.zero & phone.size);
      expect(find.byKey(const Key('player-fullscreen')), findsOneWidget);
      expect(covered(tester, phone), isEmpty);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('phone $name: the empty page too', (tester) async {
      await start(tester, phone, empty: true);
      expect(find.text('Aggiungi playlist'), findsOneWidget);
      expect(covered(tester, phone), isEmpty);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }

  testWidgets(
    'bars that change, or the phone turned, do not recreate the video',
    (tester) async {
      await start(tester, upright);
      tester.view
        ..padding = FakeViewPadding.zero
        ..viewPadding = FakeViewPadding.zero;
      await tester.pump();
      expect(tester.getTopLeft(find.byType(_Video)), Offset.zero);
      tester.view
        ..padding = upright.bars
        ..viewPadding = upright.bars;
      await tester.pump();
      expect(tester.getTopLeft(find.byType(_Video)), const Offset(0, 48));
      tester.view
        ..physicalSize = sideways.size
        ..padding = sideways.bars
        ..viewPadding = sideways.bars;
      await tester.pump();
      expect(tester.getTopRight(find.byType(_Video)), const Offset(812, 24));
      expect(created, 1);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
