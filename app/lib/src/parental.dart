// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:library_core/library_core.dart';
import 'package:storage_core/language.dart';
import 'package:storage_core/storage_core.dart';

import 'local_recorder.dart' show isRecording, recordedFrom;
import 'media_library.dart';

/// Parental control: PIN (saved only as a salted PBKDF2 hash, never in clear),
/// blocked groups and channels, hidden adult groups.
///
/// A blocked channel can only be watched after the PIN; unlocking holds for a
/// chosen time (or until closing), then everything locks again by itself.
/// Without a PIN the control is off and blocks nothing.
class ParentalControl extends ChangeNotifier {
  ParentalControl({this.file, DateTime Function()? now})
    : _now = now ?? DateTime.now;

  /// Where it is saved (`null`: in memory only).
  final File? file;
  final DateTime Function() _now;

  ParentalPin? _pin;
  ParentalRules _rules = ParentalRules();
  PinAttempts _attempts = PinAttempts();
  DateTime? _unlockedUntil;
  Timer? _relock;
  ChannelLibrary? _cachedFor;
  ParentalView? _view;

  /// Reads [file]; if it is missing or broken the control stays off: locking
  /// everything would leave no PIN to unlock it with. That must be said with
  /// [log]; see [readDataFile].
  static Future<ParentalControl> load(
    File file, {
    void Function(String message)? log,
  }) async {
    final read = await readDataFile(
      file,
      (json) {
        final data = json! as Map<String, Object?>;
        return ParentalControl(file: file)
          .._pin = ParentalPin.fromJson(data)
          .._rules = ParentalRules.fromJson(data)
          .._attempts = PinAttempts.fromJson(data['attempts']);
      },
      name: tr('Parental control is OFF', 'Il controllo parentale è SPENTO'),
      redo: tr(
        'Set the PIN and the blocks again, or restore a backup',
        'Imposta di nuovo il PIN e i blocchi, o ripristina un backup',
      ),
      log: log ?? debugPrint,
    );
    return read.data ?? ParentalControl(file: read.file);
  }

  /// `true` if there is a PIN: only then do blocks and hidden groups apply.
  bool get enabled => _pin != null;

  /// Unlocked with the PIN and not expired yet.
  bool get unlocked {
    final until = _unlockedUntil;
    return until != null && _now().isBefore(until);
  }

  /// End of the temporary unlock (`null`: locked).
  DateTime? get unlockedUntil => unlocked ? _unlockedUntil : null;

  /// Blocks active at this moment.
  bool get active => enabled && !unlocked;

  /// What is blocked, to be read only: changes go through the methods here.
  ParentalRules get rules => _rules;

  bool get hideAdult => _rules.hideAdult;
  set hideAdult(bool v) {
    if (v == _rules.hideAdult) return;
    _rules.hideAdult = v;
    _changed();
  }

  Set<String> get lockedGroups => Set.unmodifiable(_rules.groups);
  Set<String> get lockedChannels => Set.unmodifiable(_rules.channels);
  Set<String> get lockedSources => Set.unmodifiable(_rules.sources);

  /// Words added by hand to the fixed ones ([ParentalRules.adultKeywords]).
  List<String> get extraKeywords => _rules.extraKeywords;
  set extraKeywords(List<String> words) {
    final before = _rules.extraKeywords;
    _rules.extraKeywords = words;
    if (before.join('\n') != _rules.extraKeywords.join('\n')) _changed();
  }

  // ------------------------------------------------------------------ PIN

  /// Valid PIN: 4 to 8 digits.
  static bool validPin(String pin) => ParentalPin.valid(pin);

  /// After too many wrong PINs, how long before trying again (`null` = now).
  Duration? get wait => _attempts.wait(_now());

  /// Is it the PIN? Wrong ones are counted: see [wait].
  Future<bool> checkPin(String pin) async {
    final right = _pin;
    if (right == null || !validPin(pin) || wait != null) return false;
    _attempts.begin(_now());
    final ok = await right.matches(pin);
    if (ok) _attempts.succeeded();
    _saving = _saving.then((_) => _save());
    return ok;
  }

  /// Sets or changes the PIN; changing it takes the current one.
  Future<bool> setPin(String pin, {String? current}) async {
    if (!validPin(pin)) return false;
    if (enabled && (current == null || !await checkPin(current))) return false;
    _pin = await ParentalPin.create(pin);
    _unlockedUntil = null;
    _changed();
    return true;
  }

  /// Removes the PIN (given the PIN): the control turns off and the blocks
  /// disappear.
  Future<bool> removePin(String pin) async {
    if (!await checkPin(pin)) return false;
    _pin = null;
    _rules
      ..groups.clear()
      ..channels.clear()
      ..sources.clear();
    _unlockedUntil = null;
    _changed();
    return true;
  }

  /// Unlocks for [duration] (`null`: until the app closes).
  Future<bool> unlock(String pin, {Duration? duration}) async {
    if (!await checkPin(pin)) return false;
    _relock?.cancel();
    if (duration == null) {
      _unlockedUntil = DateTime(9999);
    } else {
      _unlockedUntil = _now().add(duration);
      // When it expires it locks by itself (and listeners know right away).
      _waitForEnd();
    }
    _changed(save: false);
    return true;
  }

  /// In steps, looking at the clock each time: timers stop while the device
  /// sleeps, and on waking the unlock may have expired hours ago.
  void _waitForEnd() {
    final left = _unlockedUntil!.difference(_now());
    _relock = Timer(
      left > const Duration(seconds: 30) ? const Duration(seconds: 30) : left,
      () => unlocked ? _waitForEnd() : lockNow(),
    );
  }

  /// Locks again right away.
  void lockNow() {
    _relock?.cancel();
    _relock = null;
    _unlockedUntil = null;
    _changed(save: false);
  }

  @override
  void dispose() {
    _relock?.cancel();
    super.dispose();
  }

  // --------------------------------------------------------------- blocks

  void setGroupLocked(GroupNode g, bool locked) {
    if (locked == isGroupLocked(g)) return;
    _rules.blockGroup(g.pathKey, locked);
    _changed();
  }

  void setChannelLocked(ChannelNode c, bool locked) =>
      _toggle(_rules.channels, c.key.value, locked);

  /// Whole playlist blocked: all the channels that have a variant of it.
  void setSourceLocked(String sourceId, bool locked) =>
      _toggle(_rules.sources, sourceId, locked);

  void _toggle(Set<String> all, String id, bool locked) {
    if (locked ? all.add(id) : all.remove(id)) _changed();
  }

  bool isSourceLocked(String sourceId) => _rules.sources.contains(sourceId);

  bool isGroupLocked(GroupNode g) => _rules.blocksGroup(g.pathKey);
  bool isChannelLocked(ChannelNode c) => _rules.channels.contains(c.key.value);

  /// Adult group: some segment of the path contains one of the adult words (or
  /// of the [extraKeywords]) as a whole word.
  bool isAdultGroup(GroupNode g) => g.path.any(_rules.isAdult);

  /// Adult category to hide now? (films and series)
  bool hidesName(String category) =>
      active && hideAdult && _rules.isAdult(category);

  /// Does the channel require the PIN now? (blocked by itself, by its group or
  /// by an adult group.) Without the channels of [lib] only films and
  /// recordings can.
  bool requiresPin(ChannelNode c, ChannelLibrary? lib) {
    if (!active) return false;
    if (MediaLibrary.isMedia(c)) {
      // Films and episodes are not in the channel tree.
      return isSourceLocked(c.primary.source.id) ||
          _rules.isAdult(c.primary.entry.group ?? '');
    }
    if (isRecording(c)) {
      // Blocked live, blocked when recorded too. If its channel is no longer
      // there, nobody can tell: better to ask.
      final from = recordedFrom[c];
      return from == null ||
          lib == null ||
          lib.findAll(from).isEmpty ||
          _on(lib).locks(from);
    }
    return lib != null && _on(lib).locks(c.key);
  }

  /// Must the channel be hidden now? (adult groups with [hideAdult].)
  bool hides(ChannelNode c, ChannelLibrary lib) {
    return active && _on(lib).hides(c.key);
  }

  /// Must the group be hidden now?
  bool hidesGroup(GroupNode g) => active && hideAdult && isAdultGroup(g);

  ParentalView _on(ChannelLibrary lib) {
    if (!identical(lib, _cachedFor) || _view == null) {
      _cachedFor = lib;
      _view = _rules.on(lib);
    }
    return _view!;
  }

  // ---------------------------------------------------------- internals

  void _changed({bool save = true}) {
    _cachedFor = null;
    notifyListeners();
    if (save) _saving = _saving.then((_) => _save());
  }

  Future<void> _saving = Future.value();

  /// Waits for the saves in progress to finish.
  Future<void> flush() => _saving;

  Future<void> _save() async {
    final f = file;
    if (f == null) return;
    try {
      await f.parent.create(recursive: true);
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(
        const JsonEncoder.withIndent('  ').convert({
          ...?_pin?.toJson(),
          ..._rules.toJson(),
          if (_attempts.failures > 0) 'attempts': _attempts.toJson(),
        }),
        flush: true,
      );
      await tmp.rename(f.path);
    } on FileSystemException {
      // Not saved: it holds for this session.
    }
  }
}
