// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:library_core/library_core.dart';
import 'package:storage_core/storage_core.dart' show NetworkOptions;

import 'vpn.dart';

/// Quando un canale non si apre, guarda se sembra un blocco per Paese e, tra
/// le VPN importate, prova quelle del Paese del canale. Se da lì risponde, se
/// lo ricorda.
///
/// Non tocca mai ciò che l'utente ha già deciso, non prova VPN a caso e non
/// ripete la stessa prova prima di [again].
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

  /// Controllo di un indirizzo (sostituibile nei test).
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

  /// VPN provate insieme per un canale, al massimo.
  static const _most = 3;

  final _tried = <ChannelKey, ({String vpns, DateTime at, String? text})>{};
  final _running = <ChannelKey>{};

  /// Con altre VPN, o Paesi corretti, vale la pena riprovare.
  String get _vpns => [
    vpn.enabled,
    for (final p in vpn.profiles) '${p.id}=${p.country}',
  ].join(' ');

  /// Messaggio per l'utente, o `null` se non sembra un blocco per Paese (o se
  /// la strada giusta è stata trovata: il canale riparte da solo).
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
      return 'Sembra non disponibile da qui: provo da una VPN…';
    }
    final vpns = _vpns;
    try {
      final text = await _search(channel, v);
      // Trovata: se un domani la regola si toglie, si può cercare di nuovo.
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
    // Un canale già segnato così nella playlist può anche tacere, invece di
    // rifiutare; se invece risponde, la VPN non serve.
    final marked = v.geoBlocked && !here.status.isAlive;
    if (here.countryBlock == CountryBlock.no && !marked) return null;
    final what = marked
        ? 'La playlist lo segna come bloccato per Paese'
        : here.countryBlock == CountryBlock.declared
        ? 'La sorgente dice che da questo Paese non si vede'
        : 'La sorgente rifiuta il collegamento (codice ${here.httpCode}): può '
              'essere un blocco per Paese o un link scaduto';
    final countries = countriesOf(v);
    if (countries.isEmpty) {
      return '$what. Non so di che Paese è il canale: se hai la VPN giusta, '
          'sceglila con il clic destro';
    }
    final names = countries.map(countryName).join(', ');
    final right = [
      for (final p in vpn.profiles)
        if (countries.contains(p.country)) p,
    ];
    if (right.isEmpty || !vpn.enabled) {
      return right.isEmpty
          ? '$what. Il canale sembra di: $names. Non hai una VPN di lì'
          : '$what. Le VPN sono spente';
    }
    String? trouble;
    for (final p in right.take(_most)) {
      final ok = await vpn.through(p.id, (problem) async {
        if (problem != null) {
          trouble = '${p.name}: $problem';
          return false;
        }
        final there = await _look(v);
        // Nel frattempo l'utente può aver deciso, o la VPN essere caduta.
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
        ? 'Non si apre nemmeno da ${right.take(_most).map((p) => p.name).join(', ')}: '
              'forse non è un blocco per Paese'
        : '$what. La VPN non si è collegata ($trouble)';
  }
}
