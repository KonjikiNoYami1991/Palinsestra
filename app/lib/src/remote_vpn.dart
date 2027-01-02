// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:backend_core/backend_core.dart';
import 'package:library_core/library_core.dart';
import 'package:storage_core/language.dart';

import 'library_controller.dart';
import 'vpn.dart';

/// The VPNs managed from another device: files to add and what goes through
/// them. Useful above all on TVs and Fire TV, which do not let you pick files.
///
/// Same requests as the app for LG TVs (`changeVpn` in
/// tv/webos/service/server.js).
class RemoteVpn {
  RemoteVpn(this.vpn, this.library, this._view);

  final VpnController vpn;
  final LibraryController library;
  final RemoteView _view;

  static const _maxConfig = 100000;

  /// What is visible from outside: never the configuration, the user or the
  /// password.
  Map<String, Object?> about() => {
    'on': vpn.enabled,
    'auto': vpn.auto,
    'everything': vpn.everything,
    'profiles': [
      for (final p in vpn.profiles)
        {
          'id': p.id,
          'name': p.name,
          'kind': p.kindName,
          'country': p.country,
          'block': p.block,
          'login': p.login,
          'state': vpn.stateOf(p.id).name,
          'problem': vpn.problemOf(p.id),
        },
    ],
    'rules': [
      for (final r in vpn.rules)
        {
          'target': r.target,
          'label': r.label,
          'vpn': r.vpn,
          'auto': r.auto != null,
        },
    ],
  };

  static String _text(Object? v, int max) =>
      v is String ? (v.length > max ? v.substring(0, max) : v) : '';

  VpnProfile _find(Object? id) =>
      vpn.profile(id is String ? id : null) ??
      (throw RemoteRefused(
        tr('This VPN is no longer there', 'Questa VPN non c\'è più'),
      ));

  Future<void> change(Map<String, Object?> data) async {
    try {
      await _change(data);
      if (data['do'] case 'test' || 'disconnect') return;
      // Done, but only until the app closes: whoever asks from a phone does not
      // see the notice.
      await vpn.flush();
      final problem = switch (data['do']) {
        'add' || 'login' => vpn.problem,
        _ => vpn.notSaved,
      };
      if (problem != null) throw RemoteRefused(problem);
    } on VpnLoginNeeded {
      throw RemoteRefused(
        tr(
          'This VPN wants a user name and password',
          'Questa VPN vuole nome utente e password',
        ),
      );
    } on VpnException catch (e) {
      throw RemoteRefused(e.message);
    }
  }

  Future<void> _change(Map<String, Object?> data) async {
    switch (data['do']) {
      case 'add':
        final config = data['config'];
        if (config is! String || config.trim().isEmpty) {
          throw RemoteRefused(
            tr(
              'Choose the VPN file, or paste its text',
              'Scegli il file della VPN, o incolla il suo testo',
            ),
          );
        }
        if (config.length > _maxConfig) {
          throw RemoteRefused(
            tr(
              'Not a VPN configuration file',
              'Non è un file di configurazione VPN',
            ),
          );
        }
        await vpn.add(
          _text(data['name'], 60),
          config,
          username: _text(data['username'], 200).trim(),
          password: _text(data['password'], 200),
        );
      case 'remove':
        await vpn.remove(_find(data['vpn']).id);
      case 'login':
        await vpn.setLogin(
          _find(data['vpn']).id,
          _text(data['username'], 200).trim(),
          _text(data['password'], 200),
        );
      case 'set':
        final id = _find(data['vpn']).id;
        if (data['block'] case final bool block) await vpn.setBlock(id, block);
        if (data['country'] case final String country) {
          final code = country.trim().toLowerCase();
          vpn.setCountry(id, knownCountries.contains(code) ? code : '');
        }
      case 'general':
        if (data['on'] case final bool on) await vpn.setEnabled(on);
        if (data['auto'] case final bool on) vpn.setAuto(on);
        if (data.containsKey('everything')) {
          final id = data['everything'];
          await vpn.setEverything(id == null ? null : _find(id).id);
        }
      case 'disconnect':
        vpn.disconnect(_find(data['vpn']).id);
      case 'test':
        final problem = await vpn.test(_find(data['vpn']).id);
        if (problem != null) throw RemoteRefused(problem);
      case 'drop':
        await vpn.clearRule(_text(data['target'], 2000));
      case 'rule':
        final (target, label) = _target(data);
        if (data['inherit'] == true) return vpn.clearRule(target);
        final id = data['vpn'];
        await vpn.setRule(
          VpnRule(
            target: target,
            label: label,
            vpn: id == null ? null : _find(id).id,
          ),
        );
      default:
        throw RemoteRefused(tr('Invalid data', 'Dati non validi'));
    }
  }

  (String, String) _target(Map<String, Object?> data) {
    final source =
        library.sources.where((s) => s.id == data['id']).firstOrNull ??
        (throw RemoteRefused(
          tr(
            'This playlist is no longer there',
            'Questa playlist non c\'è più',
          ),
        ));
    final key = _text(data['key'], 2000);
    final found = switch (data['of']) {
      'group' => _view.groupTarget(source.id, key),
      'channel' => _view.channelTarget(
        source.id,
        _text(data['group'], 2000),
        key,
      ),
      _ => (RouteTarget.source(source.id), source.name),
    };
    return found ??
        (throw RemoteRefused(
          tr(
            'You can only choose for what is visible: show it first',
            'Si può scegliere solo per ciò che è visibile: prima mostralo',
          ),
        ));
  }

  /// Choice made specifically for [target], to add to a row.
  Map<String, Object?> ruleOf(String? target) =>
      switch (vpn.rule(target ?? '')) {
        final r? => {'vpn': r.vpn},
        _ => const {},
      };
}
