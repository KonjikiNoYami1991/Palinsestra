// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:backend_core/backend_core.dart';
import 'package:library_core/library_core.dart';
import 'package:storage_core/language.dart';

import 'parental.dart';

/// The destination already has a PIN, and it is another one.
final class OtherPin implements Exception {
  const OtherPin();
}

/// What is blocked at the destination after [ParentalShare].
typedef SharedBlocks = ({int groups, int channels});

/// Takes the app's PIN and blocks to a linked server or TV, where they are
/// enforced without the app. It only adds: what is already blocked there stays,
/// and a PIN that is already there is not changed.
final class ParentalShare {
  const ParentalShare(this.parental, this.library);

  final ParentalControl parental;
  final ChannelLibrary? library;

  /// To the server: [admin] has the administration token, [pin] is the app's.
  Future<SharedBlocks> toServer(ServerAdmin admin, String pin) async {
    final locks = ServerLocks.shared;
    final state = await locks.state(admin.base, admin.token);
    if (state != null && state.locked) {
      try {
        await locks.unlock(
          admin.base,
          admin.token,
          pin,
          length: const Duration(minutes: 15),
        );
      } on PinNotAccepted catch (e) {
        if (e.wait != null) rethrow;
        throw const OtherPin();
      }
    }
    return _send(
      admin.parental,
      pin,
      itemOf: (v) => switch (ServerAdmin.parseStream(v.entry.streamUrl)) {
        final s? when s.base == admin.base => {
          'kind': 'channel',
          'id': s.channelId,
        },
        _ => null,
      },
      // The server writes the group of its playlist this way.
      groupName: (title) => title.split(' | ').join(' › '),
    );
  }

  /// To a TV linked to the app.
  Future<SharedBlocks> toDevice(
    DeviceService devices,
    ManagedDevice device,
    String pin,
  ) async {
    final state = (await devices.call(device, 'api/state'))['parental'];
    if (state is! Map) {
      throw DeviceException(
        tr(
          'That device does not receive blocks from here: set the PIN in its '
              'own settings, or update Palinsestra there',
          'Quel dispositivo non riceve i blocchi da qui: imposta il PIN nelle '
              'sue impostazioni, oppure aggiorna Palinsestra lì',
        ),
      );
    }
    if (state['locked'] == true) {
      try {
        await devices.call(device, 'api/unlock', {'pin': pin, 'minutes': 15});
      } on DeviceException catch (e) {
        if (e.unreachable) rethrow;
        // Too many attempts, or another PIN: the TV says which.
        throw DeviceException('${device.name}: ${e.message}');
      }
    }
    return _send(
      (change) => devices.call(device, 'api/parental', change ?? const {}),
      pin,
      itemOf: (v) => {'kind': 'url', 'id': v.entry.streamUrl},
      groupName: (title) => title,
    );
  }

  Future<SharedBlocks> _send(
    Future<Map<String, Object?>> Function(Map<String, Object?>? change) talk,
    String pin, {
    required Map<String, Object?>? Function(ChannelVariant) itemOf,
    required String Function(String title) groupName,
  }) async {
    final there = await talk(null);
    final (:titles, :single) = _blocked(itemOf);
    var now = await talk({
      if (there['enabled'] != true) 'pin': pin,
      if (parental.hideAdult) 'hideAdult': true,
      'extraKeywords': {
        if (there['extraKeywords'] case final List<Object?> l)
          ...l.whereType<String>(),
        ...parental.extraKeywords,
      }.toList(),
      'items': [
        for (final t in titles.keys) {'kind': 'title', 'id': t, 'on': true},
        for (final i in single) {...i, 'on': true},
      ],
    });
    // Groups that have another name there: their channels, one by one.
    final known = {
      for (final g in _list(now, 'groups'))
        if (g['locked'] == true) '${g['name']}',
    };
    final rest = [
      for (final MapEntry(key: title, value: items) in titles.entries)
        if (!known.contains(groupName(title)))
          for (final i in items) {...i, 'on': true},
    ];
    if (rest.isNotEmpty) now = await talk({'items': rest});
    return (
      groups: _list(now, 'groups').where((g) => g['locked'] == true).length,
      channels: _list(now, 'channels').length,
    );
  }

  static Iterable<Map<String, Object?>> _list(
    Map<String, Object?> data,
    String key,
  ) => switch (data[key]) {
    final List<Object?> l => l.whereType<Map<String, Object?>>(),
    _ => const [],
  };

  /// What is blocked here and concerns the destination ([itemOf] not `null`).
  /// Blocked groups go whole, so their new channels will be blocked too; the
  /// adult ones are recognised there by the same words.
  ({
    Map<String, List<Map<String, Object?>>> titles,
    List<Map<String, Object?>> single,
  })
  _blocked(Map<String, Object?>? Function(ChannelVariant) itemOf) {
    final rules = parental.rules;
    final titles = <String, List<Map<String, Object?>>>{};
    final single = <Map<String, Object?>>[];
    final open = <String>{}, byGroup = <String>{};
    final lib = library;
    if (lib == null) return (titles: titles, single: single);
    final view = rules.on(lib);
    for (final c in lib.allChannels) {
      final blocked = view.blocks(c.key);
      for (final v in c.variants) {
        final item = itemOf(v);
        if (item == null) continue;
        final title = v.entry.group ?? '';
        if (!blocked) {
          open.add(title);
          continue;
        }
        if (!rules.channels.contains(c.key.value)) byGroup.add(title);
        (titles[title] ??= []).add(item);
      }
    }
    for (final title in titles.keys.toList()) {
      if (title.isEmpty || open.contains(title) || !byGroup.contains(title)) {
        single.addAll(titles.remove(title)!);
      }
    }
    return (titles: titles, single: single);
  }
}
