// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../reminders.dart';
import 'home_page.dart' show UnlessTyping;
import 'tv_scope.dart';

/// Where the notice of a reminder is shown: on the main page or, when something
/// is open over it (guide, multiview, films, a dialog…), above that.
class ReminderNotice extends StatefulWidget {
  const ReminderNotice({
    super.key,
    required this.reminders,
    required this.listOpen,
    required this.notice,
  });

  final Reminders reminders;

  /// The TV list is open over the video.
  final bool listOpen;
  final Widget Function(Reminder) notice;

  /// The remote control must have been still this long before the notice takes
  /// the highlight: an OK already on its way must not press "Watch".
  static const still = Duration(seconds: 2);

  @override
  State<ReminderNotice> createState() => _ReminderNoticeState();
}

class _ReminderNoticeState extends State<ReminderNotice> {
  /// Something is open over the main page.
  final _covered = ValueNotifier(false);

  /// On TV, left with the arrows or Back: they wait on the main page.
  final _aside = <String>{};
  final _focus = FocusNode(canRequestFocus: false, skipTraversal: true);
  FocusNode? _before;
  Timer? _still;
  late bool _tv;
  OverlayEntry? _above;

  /// The pages over the main one use the arrows their own way: the remote
  /// control would never reach the notice, which takes the highlight itself.
  bool get _takes => _tv && (_covered.value || widget.listOpen);

  Reminder? get _due => widget.reminders.due
      .where((r) => !_takes || !_aside.contains(r.id))
      .firstOrNull;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // The routes opened later stay below it.
      Overlay.of(context, rootOverlay: true).insert(
        _above = OverlayEntry(
          builder: (_) => ListenableBuilder(
            listenable: Listenable.merge([widget.reminders, _covered]),
            builder: (context, _) => _place(context, above: true),
          ),
        ),
      );
    });
    widget.reminders.addListener(_changed);
    HardwareKeyboard.instance.addHandler(_onAnyKey);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tv = TvScope.of(context);
    final covered = !(ModalRoute.isCurrentOf(context) ?? true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _covered.value = covered;
      _changed();
    });
  }

  @override
  void didUpdateWidget(ReminderNotice old) {
    super.didUpdateWidget(old);
    if (old.reminders != widget.reminders) {
      old.reminders.removeListener(_changed);
      widget.reminders.addListener(_changed);
    }
    if (old.listOpen != widget.listOpen) _changed();
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onAnyKey);
    widget.reminders.removeListener(_changed);
    _still?.cancel();
    _above
      ?..remove()
      ..dispose();
    _focus.dispose();
    _covered.dispose();
    super.dispose();
  }

  void _changed() {
    _still?.cancel();
    if (_due == null) {
      _giveBack();
    } else if (_takes && !_focus.hasFocus) {
      _still = Timer(ReminderNotice.still, _take);
    }
  }

  bool _onAnyKey(KeyEvent _) {
    if (_still?.isActive ?? false) _changed();
    return false;
  }

  void _take() {
    if (!mounted || _due == null || !_takes) return;
    if (UnlessTyping.typing) return _changed();
    _before = FocusManager.instance.primaryFocus;
    // The last one is "Watch".
    _focus.traversalDescendants.lastOrNull?.requestFocus();
  }

  void _giveBack() {
    final before = _before;
    _before = null;
    if (before?.context?.mounted ?? false) before!.requestFocus();
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    final leaves = switch (e.logicalKey) {
      LogicalKeyboardKey.arrowUp ||
      LogicalKeyboardKey.arrowDown ||
      LogicalKeyboardKey.escape ||
      LogicalKeyboardKey.goBack => true,
      _ => false,
    };
    if (!_takes || !leaves) return KeyEventResult.ignored;
    if (_due case final r? when e is KeyDownEvent) {
      setState(() => _aside.add(r.id));
      _above?.markNeedsBuild();
      _changed();
    }
    return KeyEventResult.handled;
  }

  Widget _place(BuildContext context, {required bool above}) {
    final r = above == _covered.value ? _due : null;
    if (r == null) {
      return const Positioned(left: 0, bottom: 0, child: SizedBox.shrink());
    }
    final notice = Focus(
      focusNode: _focus,
      onKeyEvent: _onKey,
      child: widget.notice(r),
    );
    return Positioned(
      left: 16,
      right: 16,
      // Above the messages at the bottom, which would otherwise cover it.
      bottom: 72 + MediaQuery.viewInsetsOf(context).bottom,
      child: Align(
        alignment: Alignment.bottomLeft,
        child: above ? FocusScope(child: notice) : notice,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.reminders, _covered]),
    builder: (context, _) => _place(context, above: false),
  );
}
