// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:isolate';
import 'dart:math';

import 'package:crypto/crypto.dart';

import 'model.dart';

/// What parental control blocks: groups, channels, playlists and the groups for
/// adults. The same rules apply in the app, on the server and on the TV.
final class ParentalRules {
  ParentalRules({
    this.hideAdult = true,
    Iterable<String> groups = const [],
    Iterable<String> channels = const [],
    Iterable<String> sources = const [],
    Iterable<String> extraKeywords = const [],
  }) : groups = {...groups},
       channels = {...channels},
       sources = {...sources} {
    this.extraKeywords = extraKeywords;
  }

  factory ParentalRules.fromJson(Map<String, Object?> data) {
    Iterable<String> strings(String key) => switch (data[key]) {
      final List<Object?> l => l.whereType<String>(),
      _ => const [],
    };
    return ParentalRules(
      hideAdult: data['hideAdult'] as bool? ?? true,
      groups: strings('lockedGroups'),
      channels: strings('lockedChannels'),
      sources: strings('lockedSources'),
      extraKeywords: strings('extraKeywords'),
    );
  }

  /// Words that identify an adult group (lower case, whole words: "Hotel" is
  /// not "hot", "Sussex" is not "sex"). `tv/webos/service/parental.js` has the same ones.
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

  /// Adult groups do not even appear (`false`: they appear, with the padlock).
  bool hideAdult;

  /// `GroupNode.pathKey`, `ChannelKey.value` and ids of the playlists.
  final Set<String> groups;
  final Set<String> channels;
  final Set<String> sources;

  /// Words added by hand to the fixed ones ([adultKeywords]).
  List<String> get extraKeywords => _extra;
  List<String> _extra = const [];
  set extraKeywords(Iterable<String> words) {
    final clean = <String>{
      for (final w in words)
        if (w.trim().toLowerCase() case final v when v.isNotEmpty) v,
    }..removeAll(adultKeywords);
    _extra = List.unmodifiable(clean);
    _adult = RegExp(
      '(^|[^\\p{L}\\p{N}])'
      '(${[...adultKeywords, ..._extra].map(RegExp.escape).join('|')})'
      '(?=\$|[^\\p{L}\\p{N}])',
      caseSensitive: false,
      unicode: true,
    );
  }

  late RegExp _adult;

  bool isAdult(String name) => _adult.hasMatch(name);

  /// Is the group [pathKey] itself blocked? Top-level groups are named after
  /// their playlist only when there are several: adding or removing a playlist
  /// must not open what was blocked.
  bool blocksGroup(String pathKey) =>
      groups.contains(pathKey) ||
      groups.isNotEmpty && groups.any((g) => _sameGroup(g, pathKey));

  void blockGroup(String pathKey, bool blocked) {
    if (blocked) {
      if (!blocksGroup(pathKey)) groups.add(pathKey);
    } else {
      groups.removeWhere((g) => g == pathKey || _sameGroup(g, pathKey));
    }
  }

  static bool _sameGroup(String a, String b) {
    final ua = a.startsWith(GroupNode.unitKeyPrefix);
    return ua != b.startsWith(GroupNode.unitKeyPrefix) &&
        (ua ? _inside(a) == b : a == _inside(b));
  }

  /// Without the playlist (`null` = it is the playlist itself).
  static String? _inside(String key) {
    final i = key.indexOf(GroupNode.pathKeySeparator);
    return i < 0 ? null : key.substring(i + 1);
  }

  Map<String, Object?> toJson() => {
    'hideAdult': hideAdult,
    'lockedGroups': [...groups],
    'lockedChannels': [...channels],
    'lockedSources': [...sources],
    'extraKeywords': extraKeywords,
  };

  /// The rules applied to the channels of [library].
  ParentalView on(ChannelLibrary library) {
    final blocked = <ChannelKey>{}, adult = <ChannelKey>{};
    void walk(GroupNode g, bool blockedAbove, bool adultAbove) {
      final isBlocked = blockedAbove || !g.isRoot && blocksGroup(g.pathKey);
      final isAdultGroup = adultAbove || !g.isRoot && g.path.any(isAdult);
      for (final c in g.channels) {
        if (isBlocked ||
            channels.contains(c.key.value) ||
            c.variants.any(
              (v) =>
                  sources.contains(v.source.id) ||
                  // Blocked as a group, when there were several playlists.
                  groups.contains('${GroupNode.unitKeyPrefix}${v.source.id}'),
            )) {
          blocked.add(c.key);
        }
        if (isAdultGroup) adult.add(c.key);
      }
      for (final s in g.groups) {
        walk(s, isBlocked, isAdultGroup);
      }
    }

    walk(library.root, false, false);
    return ParentalView._(this, blocked, adult);
  }
}

/// The channels of a library blocked by [rules].
final class ParentalView {
  const ParentalView._(this.rules, this._blocked, this._adult);

  /// No channel is known yet.
  const ParentalView.empty(this.rules) : _blocked = const {}, _adult = const {};

  /// The M3U of the server marks with it the channels that take the PIN there.
  static const attribute = 'x-palinsestra-pin';

  final ParentalRules rules;
  final Set<ChannelKey> _blocked;
  final Set<ChannelKey> _adult;

  /// Does it take the PIN to watch it?
  bool locks(ChannelKey c) => _blocked.contains(c) || _adult.contains(c);

  /// Blocked by choice, and not (only) because it is in an adult group.
  bool blocks(ChannelKey c) => _blocked.contains(c);

  /// Must it not even appear?
  bool hides(ChannelKey c) => rules.hideAdult && _adult.contains(c);
}

/// A parental control PIN, kept only as a costly salted fingerprint: never in
/// clear, neither on disk nor in the backups.
final class ParentalPin {
  const ParentalPin._(this._hash, this._salt, this._rounds);

  /// PBKDF2-HMAC-SHA256 iterations: the PIN is short, so the hash must be
  /// costly.
  static const iterations = 120000;

  final String _hash;
  final String _salt;
  final int _rounds;

  /// 4 to 8 digits.
  static bool valid(String pin) => RegExp(r'^\d{4,8}$').hasMatch(pin);

  static Future<ParentalPin> create(String pin) async {
    final salt = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    return ParentalPin._(
      base64.encode(await _derive(pin, salt, iterations)),
      base64.encode(salt),
      iterations,
    );
  }

  static ParentalPin? fromJson(Map<String, Object?> data) {
    if (data case {
      'pinHash': final String hash,
      'pinSalt': final String salt,
    }) {
      final kdf = '${data['kdf']}';
      final rounds = int.tryParse(kdf.substring(kdf.lastIndexOf(':') + 1));
      return ParentalPin._(hash, salt, rounds ?? iterations);
    }
    return null;
  }

  Map<String, Object?> toJson() => {
    'pinHash': _hash,
    'pinSalt': _salt,
    'kdf': 'pbkdf2-hmac-sha256:$_rounds',
  };

  Future<bool> matches(String pin) async {
    if (!valid(pin)) return false;
    final got = await _derive(pin, base64.decode(_salt), _rounds);
    final want = base64.decode(_hash);
    if (got.length != want.length) return false;
    var diff = 0;
    for (var i = 0; i < got.length; i++) {
      diff |= got[i] ^ want[i];
    }
    return diff == 0; // constant time
  }

  /// In another isolate: neither the interface nor the streams stop.
  static Future<List<int>> _derive(String pin, List<int> salt, int rounds) =>
      Isolate.run(() => pbkdf2(utf8.encode(pin), salt, rounds, 32));
}

/// Wrong PINs: after [free] of them one must wait, longer and longer. It is
/// saved, so restarting does not start the count again.
final class PinAttempts {
  PinAttempts({this.failures = 0, this.until});

  factory PinAttempts.fromJson(Object? data) => data is Map<String, Object?>
      ? PinAttempts(
          failures: switch (data['failures']) {
            final int n when n > 0 => n,
            _ => 0,
          },
          until: DateTime.tryParse('${data['until']}'),
        )
      : PinAttempts();

  static const free = 5;
  static const waits = [
    Duration(minutes: 1),
    Duration(minutes: 2),
    Duration(minutes: 5),
    Duration(minutes: 15),
  ];

  int failures;
  DateTime? until;

  /// How long before trying again (`null` = now). Never more than the longest
  /// wait, even if the clock of the device has been moved.
  Duration? wait(DateTime now) {
    final left = until?.difference(now);
    if (left == null || left <= Duration.zero) return null;
    return left > waits.last ? waits.last : left;
  }

  /// To be called **before** checking: several attempts sent together count.
  void begin(DateTime now) {
    failures++;
    if (failures >= free) {
      until = now.add(waits[min(failures - free, waits.length - 1)]);
    }
  }

  void succeeded() {
    failures = 0;
    until = null;
  }

  Map<String, Object?> toJson() => {
    'failures': failures,
    'until': ?until?.toUtc().toIso8601String(),
  };
}

/// PBKDF2 with HMAC-SHA256 (RFC 8018).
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
