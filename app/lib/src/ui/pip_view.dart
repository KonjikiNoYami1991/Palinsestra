// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kSecondaryMouseButton;
import 'package:flutter/rendering.dart' show RenderStack;
import 'package:material_ui/material_ui.dart';

import '../pip.dart';
import '../pip_layout.dart';
import '../playback.dart';
import 'touch_scope.dart';

/// Messaggio breve in fondo alla finestra (`null` = niente).
void showPipMessage(BuildContext context, String? text) {
  if (text == null || !context.mounted) return;
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

/// I riquadri con gli altri canali, in colonna nell'angolo scelto. Un clic
/// scambia; si trascinano in un altro angolo.
class PipView extends StatefulWidget {
  const PipView({
    super.key,
    required this.session,
    required this.tile,
    required this.area,
  });

  final PipSession session;

  /// Misura di un riquadro.
  final Size tile;

  /// Tutto il video, per capire in che angolo si lascia un riquadro.
  final Size area;

  @override
  State<PipView> createState() => _PipViewState();
}

class _PipViewState extends State<PipView> {
  Offset _drag = Offset.zero;

  void _drop(Offset global) {
    final box = context.findAncestorRenderObjectOfType<RenderStack>();
    setState(() => _drag = Offset.zero);
    if (box == null) return;
    widget.session.settings.pipCorner = PipCorner.nearest(
      box.globalToLocal(global),
      widget.area,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Transform.translate(
      offset: _drag,
      child: GestureDetector(
        onPanUpdate: (d) {
          setState(() => _drag += d.delta);
        },
        onPanEnd: (d) => _drop(d.globalPosition),
        onPanCancel: () => setState(() => _drag = Offset.zero),
        excludeFromSemantics: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, t) in widget.session.tiles.indexed)
              Padding(
                key: ObjectKey(t),
                padding: EdgeInsets.only(top: i == 0 ? 0 : pipGap),
                child: SizedBox.fromSize(
                  size: widget.tile,
                  child: _Tile(session: widget.session, tile: t, index: i),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Tile extends StatefulWidget {
  const _Tile({required this.session, required this.tile, required this.index});

  final PipSession session;
  final PipTile tile;
  final int index;

  @override
  State<_Tile> createState() => _TileState();
}

class _TileState extends State<_Tile> {
  bool _hover = false;
  bool _focus = false;

  PlaybackController get _player => widget.tile.playback;

  Future<void> _swap() async {
    final messenger = context;
    final text = await widget.session.swap(widget.index);
    if (messenger.mounted) showPipMessage(messenger, text);
  }

  Future<void> _menu(Offset at) async {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final settings = widget.session.settings;
    final action = await showMenu<VoidCallback>(
      context: context,
      position: RelativeRect.fromRect(
        at & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        PopupMenuItem(
          value: _swap,
          child: const Text('Scambia con il canale grande'),
        ),
        PopupMenuItem(
          value: () => widget.session.close(widget.tile),
          child: const Text('Chiudi il riquadro'),
        ),
        const PopupMenuDivider(),
        for (final c in PipCorner.values)
          CheckedPopupMenuItem(
            checked: settings.pipCorner == c,
            value: () => settings.pipCorner = c,
            child: Text(c.label),
          ),
        const PopupMenuDivider(),
        for (final s in PipSize.values)
          CheckedPopupMenuItem(
            checked: settings.pipSize == s,
            value: () => settings.pipSize = s,
            child: Text(s.label),
          ),
      ],
    );
    action?.call();
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.tile.channel?.name ?? '';
    final failed = _player.state == PlaybackState.failed;
    final active = _hover || _focus;
    // Col dito non c'è il passaggio del mouse: il pulsante si vede sempre.
    final touch = switch (Theme.of(context).platform) {
      TargetPlatform.android || TargetPlatform.iOS => true,
      _ => TouchScope.of(context),
    };
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (on) => setState(() => _focus = on),
      child: Listener(
        onPointerDown: (e) {
          if (e.kind == PointerDeviceKind.mouse &&
              e.buttons & kSecondaryMouseButton != 0) {
            unawaited(_menu(e.position));
          }
        },
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: Material(
            color: Colors.black,
            elevation: 8,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(
                color: active ? Colors.white : Colors.white38,
                width: active ? 2 : 1,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ExcludeSemantics(
                  child: ValueListenableBuilder(
                    valueListenable: widget.tile.slot.engine,
                    builder: (context, engine, _) => KeyedSubtree(
                      key: ObjectKey(engine),
                      child: IgnorePointer(
                        child: widget.session.video(context, engine),
                      ),
                    ),
                  ),
                ),
                if (_player.state == PlaybackState.opening)
                  const Center(
                    child: SizedBox.square(
                      dimension: 24,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                Material(
                  type: MaterialType.transparency,
                  child: Semantics(
                    button: true,
                    label:
                        'Riquadro ${widget.index + 1}: $name. '
                        'Scambia con il canale grande',
                    child: InkWell(
                      key: Key('pip-${widget.index}'),
                      onTap: _swap,
                      onLongPress: () {
                        final box = context.findRenderObject()! as RenderBox;
                        unawaited(
                          _menu(
                            box.localToGlobal(box.size.center(Offset.zero)),
                          ),
                        );
                      },
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
                if (failed)
                  Positioned.fill(
                    child: ColoredBox(
                      color: const Color(0xE6101418),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(10, 10, 48, 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                '$name: ${_player.message ?? 'non disponibile'}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            TextButton(
                              key: Key('pip-retry-${widget.index}'),
                              style: TextButton.styleFrom(
                                foregroundColor: Colors.white,
                                padding: EdgeInsets.zero,
                              ),
                              onPressed: () =>
                                  widget.session.retry(widget.tile),
                              child: const Text('Prova lo stesso'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else if (active || touch)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: IgnorePointer(
                      child: ExcludeSemantics(
                        child: Container(
                          color: const Color(0xD9101418),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white),
                          ),
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  top: 0,
                  right: 0,
                  child: AnimatedOpacity(
                    opacity: active || failed || touch ? 1 : 0,
                    duration: const Duration(milliseconds: 150),
                    child: IconButton(
                      key: Key('pip-close-${widget.index}'),
                      tooltip: 'Chiudi il riquadro di $name',
                      color: Colors.white,
                      onPressed: () => widget.session.close(widget.tile),
                      icon: const DecoratedBox(
                        decoration: BoxDecoration(
                          color: Color(0xD9101418),
                          shape: BoxShape.circle,
                        ),
                        child: Padding(
                          padding: EdgeInsets.all(4),
                          child: Icon(Icons.close, size: 18),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
