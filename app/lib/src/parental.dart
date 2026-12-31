// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:library_core/library_core.dart';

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

  /// Words that identify an adult group (lower case, whole words: "Hotel" is
  /// not "hot", "Sussex" is not "sex").
  static const adultKeywords = [
    'adult',
    'adults',
    'adulti',
    'xxx',
    '18+',
    'porn',
    'porno',
    'erotic',
    'erotico',
    'erotica',
    'for adults',
    'per adulti',
  ];

  /// Expression for [keywords]: whole words, case-insensitive.
  static RegExp _wordsRegExp(Iterable<String> words) => RegExp(
    '(^|[^\\p{L}\\p{N}])(${words.map(RegExp.escape).join('|')})'
    '(?=\$|[^\\p{L}\\p{N}])',
    caseSensitive: false,
    unicode: true,
  );

  RegExp _adult = _wordsRegExp(adultKeywords);

  /// PBKDF2-HMAC-SHA256 iterations: the PIN is short, so the hash must be
  /// costly.
  static const iterations = 120000;

  /// Where it is saved (`null`: in memory only).
  final File? file;
  final DateTime Function() _now;

  String? _hash;
  String? _salt;
  bool _hideAdult = true;
  final Set<String> _lockedGroups = {};
  final Set<String> _lockedChannels = {};
  final Set<String> _lockedSources = {};
  List<String> _extraKeywords = const [];
  DateTime? _unlockedUntil;
  Timer? _relock;
  ChannelLibrary? _cachedFor;
  Set<ChannelKey> _cachedLocked = const {};
  Set<ChannelKey> _cachedAdult = const {};

  /// Reads [file]; if it is missing or broken the control stays off.
  static Future<ParentalControl> load(File file) async {
    final p = ParentalControl(file: file);
    try {
      if (await file.exists()) {
        final data = jsonDecode(await file.readAsString());
        if (data is Map<String, Object?>) {
          p._hash = data['pinHash'] as String?;
          p._salt = data['pinSalt'] as String?;
          p._hideAdult = data['hideAdult'] as bool? ?? true;
          p._lockedGroups.addAll(
            (data['lockedGroups'] as List? ?? const []).whereType<String>(),
          );
          p._lockedChannels.addAll(
            (data['lockedChannels'] as List? ?? const []).whereType<String>(),
          );
          p._lockedSources.addAll(
            (data['lockedSources'] as List? ?? const []).whereType<String>(),
          );
          p._setKeywords(
            (data['extraKeywords'] as List? ?? const []).whereType<String>(),
          );
        }
      }
    } on Object {
      // Unreadable file: control off, as without a file.
    }
    return p;
  }

  /// `true` if there is a PIN: only then do blocks and hidden groups apply.
  bool get enabled => _hash != null && _salt != null;

  /// Unlocked with the PIN and not expired yet.
  bool get unlocked {
    final until = _unlockedUntil;
    return until != null && _now().isBefore(until);
  }

  /// End of the temporary unlock (`null`: locked).
  DateTime? get unlockedUntil => unlocked ? _unlockedUntil : null;

  /// Blocks active at this moment.
  bool get active => enabled && !unlocked;

  bool get hideAdult => _hideAdult;
  set hideAdult(bool v) {
    if (v == _hideAdult) return;
    _hideAdult = v;
    _changed();
  }

  Set<String> get lockedGroups => Set.unmodifiable(_lockedGroups);
  Set<String> get lockedChannels => Set.unmodifiable(_lockedChannels);
  Set<String> get lockedSources => Set.unmodifiable(_lockedSources);

  /// Words added by hand to the fixed ones ([adultKeywords]).
  List<String> get extraKeywords => _extraKeywords;
  set extraKeywords(List<String> words) {
    final before = _extraKeywords;
    _setKeywords(words);
    if (before.join('\n') != _extraKeywords.join('\n')) _changed();
  }

  void _setKeywords(Iterable<String> words) {
    final clean = <String>{
      for (final w in words)
        if (w.trim().toLowerCase() case final v when v.isNotEmpty) v,
    }..removeAll(adultKeywords);
    _extraKeywords = List.unmodifiable(clean);
    _adult = _wordsRegExp([...adultKeywords, ..._extraKeywords]);
  }

  // ------------------------------------------------------------------ PIN

  /// Valid PIN: 4 to 8 digits.
  static bool validPin(String pin) => RegExp(r'^\d{4,8}$').hasMatch(pin);

  Future<bool> checkPin(String pin) async {
    final hash = _hash, salt = _salt;
    if (hash == null || salt == null) return false;
    final got = await _derive(pin, base64.decode(salt));
    return _sameBytes(got, base64.decode(hash));
  }

  /// Sets or changes the PIN; changing it takes the current one.
  Future<bool> setPin(String pin, {String? current}) async {
    if (!validPin(pin)) return false;
    if (enabled && (current == null || !await checkPin(current))) return false;
    final salt = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    _hash = base64.encode(await _derive(pin, salt));
    _salt = base64.encode(salt);
    _unlockedUntil = null;
    _changed();
    return true;
  }

  /// Removes the PIN (given the PIN): the control turns off and the blocks
  /// disappear.
  Future<bool> removePin(String pin) async {
    if (!await checkPin(pin)) return false;
    _hash = null;
    _salt = null;
    _lockedGroups.clear();
    _lockedChannels.clear();
    _lockedSources.clear();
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
      _relock = Timer(duration, lockNow);
    }
    _changed(save: false);
    return true;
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
    final changed = locked
        ? _lockedGroups.add(g.pathKey)
        : _lockedGroups.remove(g.pathKey);
    if (changed) _changed();
  }

  void setChannelLocked(ChannelNode c, bool locked) {
    final changed = locked
        ? _lockedChannels.add(c.key.value)
        : _lockedChannels.remove(c.key.value);
    if (changed) _changed();
  }

  /// Whole playlist blocked: all the channels that have a variant of it.
  void setSourceLocked(String sourceId, bool locked) {
    final changed = locked
        ? _lockedSources.add(sourceId)
        : _lockedSources.remove(sourceId);
    if (changed) _changed();
  }

  bool isSourceLocked(String sourceId) => _lockedSources.contains(sourceId);

  bool isGroupLocked(GroupNode g) => _lockedGroups.contains(g.pathKey);
  bool isChannelLocked(ChannelNode c) => _lockedChannels.contains(c.key.value);

  /// Adult group: some segment of the path contains one of the [adultKeywords]
  /// (or of the [extraKeywords]) as a whole word.
  bool isAdultGroup(GroupNode g) =>
      g.path.any((segment) => _adult.hasMatch(segment));

  /// Adult category to hide now? (films and series)
  bool hidesName(String category) =>
      active && _hideAdult && _adult.hasMatch(category);

  /// Does the channel require the PIN now? (blocked by itself, by its group or
  /// by an adult group.)
  bool requiresPin(ChannelNode c, ChannelLibrary lib) {
    if (!active) return false;
    if (MediaLibrary.isMedia(c)) {
      // Films and episodes are not in the channel tree.
      return _lockedSources.contains(c.primary.source.id) ||
          _adult.hasMatch(c.primary.entry.group ?? '');
    }
    _refresh(lib);
    return _cachedLocked.contains(c.key) || _cachedAdult.contains(c.key);
  }

  /// Must the channel be hidden now? (adult groups with [hideAdult].)
  bool hides(ChannelNode c, ChannelLibrary lib) {
    if (!active || !_hideAdult) return false;
    _refresh(lib);
    return _cachedAdult.contains(c.key);
  }

  /// Must the group be hidden now?
  bool hidesGroup(GroupNode g) => active && _hideAdult && isAdultGroup(g);

  void _refresh(ChannelLibrary lib) {
    if (identical(lib, _cachedFor)) return;
    final locked = <ChannelKey>{};
    final adult = <ChannelKey>{};
    void walk(GroupNode g, bool lockedAbove, bool adultAbove) {
      final isLocked = lockedAbove || _lockedGroups.contains(g.pathKey);
      final isAdult = adultAbove || (!g.isRoot && isAdultGroup(g));
      for (final c in g.channels) {
        if (isLocked ||
            _lockedChannels.contains(c.key.value) ||
            c.variants.any((v) => _lockedSources.contains(v.source.id))) {
          locked.add(c.key);
        }
        if (isAdult) adult.add(c.key);
      }
      for (final s in g.groups) {
        walk(s, isLocked, isAdult);
      }
    }

    walk(lib.root, false, false);
    _cachedFor = lib;
    _cachedLocked = locked;
    _cachedAdult = adult;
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
          'pinHash': ?_hash,
          'pinSalt': ?_salt,
          'kdf': 'pbkdf2-hmac-sha256:$iterations',
          'hideAdult': _hideAdult,
          'lockedGroups': [..._lockedGroups],
          'lockedChannels': [..._lockedChannels],
          'lockedSources': [..._lockedSources],
          'extraKeywords': _extraKeywords,
        }),
        flush: true,
      );
      await tmp.rename(f.path);
    } on FileSystemException {
      // Not saved: it holds for this session.
    }
  }

  /// The hash is computed in another isolate: the interface does not freeze.
  static Future<List<int>> _derive(String pin, List<int> salt) =>
      Isolate.run(() => pbkdf2(utf8.encode(pin), salt, iterations, 32));

  static bool _sameBytes(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0; // constant time
  }
}

/// PBKDF2 with HMAC-SHA256 (RFC 8018).
@visibleForTesting
List<int> pbkdf2(List<int> password, List<int> salt, int rounds, int length) {
  final hmac = Hmac(sha256, password);
  final out = <int>[];
  for (var block = 1; out.length < length; block++) {
    var u = hmac.convert([
      ...salt,
      (block >> 24) & 0xFF,
      (block >> 16) & 0xFF,
      (block >> 8) & 0xFF,
      block & 0xFF,
    ]).bytes;
    final t = List<int>.of(u);
    for (var i = 1; i < rounds; i++) {
      u = hmac.convert(u).bytes;
      for (var j = 0; j < t.length; j++) {
        t[j] ^= u[j];
      }
    }
    out.addAll(t);
  }
  return out.sublist(0, length);
}
