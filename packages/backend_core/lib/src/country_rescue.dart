// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:storage_core/storage_core.dart' show NetworkOptions;
import 'package:storage_core/language.dart';

import 'vpn.dart';

/// When a channel does not open, it checks whether it looks like a block by
/// country and, among the imported VPNs, tries those of the channel's country.
/// If it answers from there, it remembers it.
///
/// It never touches what the user has already decided, does not try VPNs at
/// random and does not repeat the same test before [again].
class CountryRescue {
  CountryRescue(
    this.vpn, {
    this.resolver,
    this.probe = _probe,
    this.again = const Duration(minutes: 10),
  });

  final VpnService vpn;
  final PluginResolver? resolver;
  final Duration again;

  /// Check of an address (replaceable in tests).
  final Future<ProbeResult> Function(String url, Map<String, String> headers)
  probe;

  static Future<ProbeResult> _probe(
    String url,
    Map<String, String> headers,
  ) async {
    final p = StreamProbe();
    try {
      return await p.probe(url, headers: headers);
    } finally {
      p.close();
    }
  }

  /// VPNs tried together for one channel, at most.
  static const _most = 3;

  final _tried = <ChannelKey, ({String vpns, DateTime at, String? text})>{};
  final _running = <ChannelKey>{};

  /// With other VPNs, or corrected countries, it is worth trying again.
  String get _vpns => [
    vpn.enabled,
    for (final p in vpn.profiles) '${p.id}=${p.country}',
  ].join(' ');

  /// Message for the user, or `null` if it does not look like a block by
  /// country (or if the right route was found: the channel restarts by itself).
  Future<String?> call(ChannelNode channel) async {
    final v = channel.primary;
    if (!vpn.auto || vpn.decided(v.route)) return null;
    final before = _tried[channel.key];
    if (before != null &&
        before.vpns == _vpns &&
        DateTime.now().difference(before.at) < again) {
      return before.text;
    }
    if (!_running.add(channel.key)) {
      return tr(
        'It seems not available from here: trying a VPN…',
        'Sembra non disponibile da qui: provo da una VPN…',
      );
    }
    final vpns = _vpns;
    try {
      final text = await _search(channel, v);
      // Found: if the rule is removed one day, the search can run again.
      if (!vpn.decided(v.route)) {
        _tried[channel.key] = (vpns: vpns, at: DateTime.now(), text: text);
      }
      return text;
    } on Object {
      return null;
    } finally {
      _running.remove(channel.key);
    }
  }

  Future<ProbeResult> _look(ChannelVariant v) async {
    var url = v.entry.streamUrl;
    var headers = v.streamHeaders;
    if (url.toLowerCase().startsWith('plugin://')) {
      final s = await resolver!.resolve(url);
      url = s.url;
      headers = {...headers, ...s.headers};
    }
    return probe(url, headers);
  }

  Future<String?> _search(ChannelNode channel, ChannelVariant v) async {
    final here = await NetworkOptions.via(v.route, () => _look(v));
    // A channel already marked like this in the playlist may also stay silent,
    // instead of refusing; if it does answer, the VPN is not needed.
    final marked = v.geoBlocked && !here.status.isAlive;
    if (here.countryBlock == CountryBlock.no && !marked) return null;
    final what = marked
        ? tr(
            'The playlist marks it as blocked by country',
            'La playlist lo segna come bloccato per Paese',
          )
        : here.countryBlock == CountryBlock.declared
        ? tr(
            'The source says it cannot be watched from this country',
            'La sorgente dice che da questo Paese non si vede',
          )
        : tr(
            'The source refuses the connection (code ${here.httpCode}): it '
                'may be a block by country or an expired link',
            'La sorgente rifiuta il collegamento (codice ${here.httpCode}): può '
                'essere un blocco per Paese o un link scaduto',
          );
    final countries = countriesOf(v);
    if (countries.isEmpty) {
      return tr(
        '$what. The channel\'s country is not known: if you have the right '
            'VPN, choose it with the right click',
        '$what. Non so di che Paese è il canale: se hai la VPN giusta, '
            'sceglila con il clic destro',
      );
    }
    final names = countries.map(countryName).join(', ');
    final right = [
      for (final p in vpn.profiles)
        if (countries.contains(p.country)) p,
    ];
    if (right.isEmpty || !vpn.enabled) {
      return right.isEmpty
          ? tr(
              '$what. The channel seems to be from: $names. You have no VPN there',
              '$what. Il canale sembra di: $names. Non hai una VPN di lì',
            )
          : tr('$what. The VPNs are off', '$what. Le VPN sono spente');
    }
    String? trouble;
    for (final p in right.take(_most)) {
      final ok = await vpn.through(p.id, (problem) async {
        if (problem != null) {
          trouble = '${p.name}: $problem';
          return false;
        }
        final there = await _look(v);
        // In the meantime the user may have decided, or the VPN may have
        // dropped.
        if (!there.status.isAlive ||
            vpn.stateOf(p.id) != VpnState.up ||
            vpn.decided(v.route)) {
          return false;
        }
        final rule = VpnRule(
          target: v.route.first,
          label: channel.name,
          vpn: p.id,
          auto: v.route,
        );
        await vpn.setRule(rule);
        vpn.foundRule(rule);
        return true;
      });
      if (ok) return null;
    }
    return trouble == null
        ? tr(
            'It does not open from ${right.take(_most).map((p) => p.name).join(', ')} '
                'either: perhaps it is not a block by country',
            'Non si apre nemmeno da ${right.take(_most).map((p) => p.name).join(', ')}: '
                'forse non è un blocco per Paese',
          )
        : tr(
            '$what. The VPN did not connect ($trouble)',
            '$what. La VPN non si è collegata ($trouble)',
          );
  }
}
