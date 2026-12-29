// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:epg_core/epg_core.dart';
import 'package:library_core/library_core.dart';

/// Un canale della libreria con l'identificativo usato negli indirizzi.
final class ServedChannel {
  const ServedChannel(this.id, this.node, this.group, {this.chosen});

  final String id;
  final ChannelNode node;

  /// Percorso dei gruppi.
  final List<String> group;

  /// Variante scelta da chi guarda (`null` = quella preferita).
  final ChannelVariant? chosen;

  /// Una per ogni variante, in ordine: servono a sceglierne un'altra, e hanno
  /// un identificativo loro (`<canale>~<variante>`), stabile finché resta
  /// l'indirizzo.
  List<ServedChannel> get versions => [
    for (final v in node.variants)
      ServedChannel('$id~${_short(v)}', node, group, chosen: v),
  ];

  static String _short(ChannelVariant v) => sha256
      .convert(utf8.encode('${v.source.id}\n${v.entry.streamUrl}'))
      .toString()
      .substring(0, 10);

  /// Varianti che il server sa aprire, dalla preferita: http(s) e, con
  /// [resolver], i link `plugin://`. Solo quelle del failover sicuro, cioè
  /// dello **stesso** canale. Mai quelle protette da DRM: non si inoltrano e
  /// non si registrano.
  List<ChannelVariant> relayable(PluginResolver? resolver) => [
    for (final v in [_first, ...node.failoverCandidates(_first)])
      if (v.drm == null && _canOpen(v.entry.streamUrl, resolver)) v,
  ];

  ChannelVariant get _first => chosen ?? node.primary;

  /// Su YouTube o Twitch: non si inoltra e non si registra, chi guarda lo
  /// apre col lettore ufficiale.
  OfficialVideo? get official => OfficialVideo.of(_first.entry.streamUrl);

  /// Prima variante http(s) che dichiara il replay, con le sue informazioni
  /// (`null` = il canale non si può rivedere).
  (ChannelVariant, CatchupInfo)? get replay {
    for (final v in relayable(null)) {
      final info = catchupOf(v.entry, header: v.playlistDefaults);
      if (info != null) return (v, info);
    }
    return null;
  }

  static bool _canOpen(String url, PluginResolver? resolver) =>
      OfficialVideo.of(url) == null &&
      (isHttp(url) || (resolver?.handles(url) ?? false));

  static bool isHttp(String url) {
    final u = url.trim().toLowerCase();
    return u.startsWith('http://') || u.startsWith('https://');
  }
}

/// Canali di una libreria, nell'ordine dell'albero, con identificativi
/// stabili tra un aggiornamento e l'altro.
final class ChannelIndex {
  ChannelIndex._(this.channels, this.numbers)
    : _byId = {for (final c in channels) c.id: c};

  /// [groupOrder]: gruppo padre (`pathKey`) → chiavi dei figli da portare in
  /// testa. Non cambia gli identificativi.
  factory ChannelIndex.of(
    ChannelLibrary library, {
    Map<String, List<String>> groupOrder = const {},
    ChannelNumbers numbers = const ChannelNumbers(),
  }) {
    final own = <GroupNode, List<ServedChannel>>{};
    final seen = <ChannelKey, int>{};
    void visit(GroupNode g) {
      final out = own[g] = [];
      for (final node in g.channels) {
        // Lo stesso canale può stare in più gruppi: un numero li distingue.
        final n = seen.update(node.key, (n) => n + 1, ifAbsent: () => 0);
        final raw = n == 0 ? node.key.value : '${node.key.value}\n$n';
        final id = sha256.convert(utf8.encode(raw)).toString().substring(0, 20);
        out.add(ServedChannel(id, node, g.path));
      }
      g.groups.forEach(visit);
    }

    visit(library.root);
    Iterable<ServedChannel> inOrder(GroupNode g) sync* {
      yield* own[g]!;
      final first = groupOrder[g.pathKey] ?? const [];
      final left = {for (final c in g.groups) c.key: c};
      for (final c in [for (final k in first) ?left.remove(k)]) {
        yield* inOrder(c);
      }
      for (final c in g.groups) {
        if (left.containsKey(c.key)) yield* inOrder(c);
      }
    }

    return ChannelIndex._(inOrder(library.root).toList(), numbers);
  }

  /// Solo i canali che [test] accetta, con gli stessi identificativi.
  ChannelIndex where(bool Function(ServedChannel c) test) =>
      ChannelIndex._(channels.where(test).toList(), numbers);

  static final empty = ChannelIndex._(const [], const ChannelNumbers());

  final List<ServedChannel> channels;

  /// Numeri dei canali, con quelli dati dall'utente.
  final ChannelNumbers numbers;
  final Map<String, ServedChannel> _byId;

  /// Il canale, o una sua variante ([ServedChannel.versions]).
  ServedChannel? operator [](String id) {
    final cut = id.indexOf('~');
    if (cut < 0) return _byId[id];
    return _byId[id.substring(0, cut)]?.versions
        .where((v) => v.id == id)
        .firstOrNull;
  }
}

/// Playlist M3U unica con tutti i canali: un canale per voce (le varianti le
/// gestisce il server) e indirizzi che passano dal server.
///
/// I canali che il server non può inoltrare (udp, rtsp, `plugin://` senza
/// [resolver]) restano con il loro indirizzo originale.
String buildPlaylist(
  ChannelIndex index, {
  required String base,
  required String token,
  PluginResolver? resolver,
}) {
  final sb = StringBuffer()
    ..write('#EXTM3U url-tvg="$base/epg.xml.gz?token=$token"\n');
  for (final c in index.channels) {
    final v = c.node.primary;
    final e = v.entry;
    sb.write('#EXTINF:${e.duration ?? '-1'}');
    void attribute(String key, String? value) {
      if (value == null || value.isEmpty) return;
      sb.write(' $key="${_line(value).replaceAll('"', "'")}"');
    }

    attribute('tvg-id', v.epgId);
    attribute('tvg-name', e.tvgName);
    attribute('tvg-logo', e.tvgLogo);
    attribute(
      'tvg-chno',
      index.numbers.own[c.node.key.value]?.toString() ?? e.tvgChno,
    );
    attribute('tvg-shift', e.attribute('tvg-shift'));
    attribute('radio', e.attribute('radio'));
    attribute('group-title', c.group.join(' | '));
    if (c.replay case (_, final info)) {
      attribute('catchup', 'default');
      attribute('catchup-days', '${info.days ?? CatchupInfo.defaultDays}');
      attribute(
        'catchup-source',
        '$base/replay/${c.id}?token=$token&start={utc}&end={utcend}',
      );
    }
    sb.write(',${_line(c.node.name)}\n');
    if (c.relayable(resolver).isNotEmpty) {
      sb.write('$base/stream/${c.id}?token=$token\n');
    } else {
      sb.write('${_line(e.url)}\n');
    }
  }
  return sb.toString();
}

String _line(String s) => s.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();

/// Canali della guida da mettere nell'XMLTV: id usato dalle playlist → nome.
Map<String, ServedChannel> guideChannelsOf(ChannelIndex index) {
  final out = <String, ServedChannel>{};
  for (final c in index.channels) {
    if (c.node.primary.epgId case final id? when id.isNotEmpty) {
      out.putIfAbsent(id, () => c);
    }
  }
  return out;
}

/// Guida XMLTV unica dei canali in libreria, a pezzi: anche con migliaia di
/// canali non serve tenerla tutta in memoria.
Stream<String> buildXmltv(
  ChannelIndex index,
  Future<Map<String, List<EpgProgramme>>> Function(List<String> ids) load, {
  int batch = 50,
}) async* {
  final channels = guideChannelsOf(index);
  final head = StringBuffer()
    ..write('<?xml version="1.0" encoding="UTF-8"?>\n')
    ..write('<tv generator-info-name="Palinsestra">\n');
  for (final MapEntry(key: id, value: c) in channels.entries) {
    head
      ..write('<channel id="${xmlEscape(id)}">')
      ..write('<display-name>${xmlEscape(c.node.name)}</display-name>');
    if (c.node.primary.entry.tvgLogo case final logo?) {
      head.write('<icon src="${xmlEscape(logo)}"/>');
    }
    head.write('</channel>\n');
  }
  yield head.toString();
  final ids = channels.keys.toList();
  for (var i = 0; i < ids.length; i += batch) {
    final part = ids.skip(i).take(batch).toList();
    final programmes = await load(part);
    final sb = StringBuffer();
    for (final id in part) {
      for (final p in programmes[id] ?? const <EpgProgramme>[]) {
        _programme(sb, id, p);
      }
    }
    if (sb.isNotEmpty) yield sb.toString();
  }
  yield '</tv>\n';
}

void _programme(StringBuffer sb, String id, EpgProgramme p) {
  sb.write('<programme start="${xmltvTime(p.start)}"');
  if (p.stop case final stop?) sb.write(' stop="${xmltvTime(stop)}"');
  sb.write(' channel="${xmlEscape(id)}">');
  void texts(String tag, List<EpgText> list) {
    for (final t in list) {
      final lang = t.lang == null ? '' : ' lang="${xmlEscape(t.lang!)}"';
      sb.write('<$tag$lang>${xmlEscape(t.value)}</$tag>');
    }
  }

  texts('title', p.titles);
  texts('sub-title', p.subTitles);
  texts('desc', p.descriptions);
  texts('category', p.categories);
  for (final icon in p.icons) {
    sb.write('<icon src="${xmlEscape(icon)}"/>');
  }
  for (final n in p.episodeNums) {
    final system = n.lang == null ? '' : ' system="${xmlEscape(n.lang!)}"';
    sb.write('<episode-num$system>${xmlEscape(n.value)}</episode-num>');
  }
  for (final r in p.ratings) {
    final system = r.lang == null ? '' : ' system="${xmlEscape(r.lang!)}"';
    sb.write('<rating$system><value>${xmlEscape(r.value)}</value></rating>');
  }
  p.extra.forEach(sb.write);
  sb.write('</programme>\n');
}

/// Orario XMLTV in UTC (`20261222180000 +0000`).
String xmltvTime(DateTime t) {
  final s = t.toUtc().toIso8601String();
  return '${s.substring(0, 19).replaceAll(RegExp('[-:T]'), '')} +0000';
}

final _notXml = RegExp('[\u0000-\u0008\u000b\u000c\u000e-\u001f\ufffe\uffff]');

/// Testo per XML: caratteri speciali protetti, quelli vietati tolti.
String xmlEscape(String s) => s
    .replaceAll(_notXml, '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');
