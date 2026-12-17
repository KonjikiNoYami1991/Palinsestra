// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:xml/xml.dart';
import 'package:xml/xml_events.dart';

import 'model.dart';
import 'time.dart';

/// Decomprime al volo [input] se i primi due byte sono il magic number gzip
/// (`1F 8B`), indipendentemente dall'estensione o dal `Content-Type`.
Stream<List<int>> decompressIfGzip(Stream<List<int>> input) async* {
  final it = StreamIterator(input);
  try {
    final head = BytesBuilder(copy: false);
    while (head.length < 2 && await it.moveNext()) {
      head.add(it.current);
    }
    final first = head.takeBytes();
    Stream<List<int>> rest() async* {
      if (first.isNotEmpty) yield first;
      while (await it.moveNext()) {
        yield it.current;
      }
    }

    final isGzip = first.length >= 2 && first[0] == 0x1f && first[1] == 0x8b;
    yield* isGzip ? rest().transform(gzip.decoder) : rest();
  } finally {
    await it.cancel();
  }
}

/// Lettore XMLTV in streaming: tiene in memoria un solo elemento
/// `<channel>`/`<programme>` alla volta, quindi l'uso di memoria non dipende
/// dalla dimensione del file.
final class XmltvReader {
  const XmltvReader({this.defaultOffset = Duration.zero, this.onSkip});

  /// Fuso da usare per gli orari senza fuso esplicito.
  final Duration defaultOffset;

  /// Chiamata per ogni elemento scartato perché non valido.
  final void Function(String reason)? onSkip;

  /// Legge un file `.xml` o `.xml.gz`.
  Stream<XmltvItem> readFile(String path) => read(File(path).openRead());

  /// Legge byte XMLTV (gzip riconosciuto automaticamente; BOM e
  /// dichiarazione `encoding` gestiti dal decoder).
  ///
  /// Se il documento finisce prima della chiusura dell'elemento radice
  /// (download interrotto) il flusso termina con una [FormatException], dopo
  /// aver emesso gli elementi completi già letti.
  Stream<XmltvItem> read(Stream<List<int>> bytes) async* {
    final stack = <XmlElement>[];
    // Il decoder spezza il testo ai confini dei blocchi, anche a metà di
    // un'entità (`&am` + `p;`): le entità si decodificano solo a testo
    // completo, quindi gli eventi arrivano grezzi (XmlNullEntityMapping).
    final pending = StringBuffer();
    var depth = 0;
    var sawRoot = false;

    void flushText() {
      if (pending.isEmpty) return;
      if (stack.isNotEmpty) {
        stack.last.children.add(
          XmlText(defaultEntityMapping.decode(pending.toString())),
        );
      }
      pending.clear();
    }

    final events = decompressIfGzip(bytes)
        .toXmlEvents(entityMapping: const XmlNullEntityMapping());
    await for (final list in events) {
      for (final event in list) {
        if (event is XmlTextEvent) {
          if (stack.isNotEmpty) pending.write(event.value);
          continue;
        }
        flushText();
        switch (event) {
          case XmlStartElementEvent():
            sawRoot = true;
            if (!event.isSelfClosing) depth++;
            if (stack.isEmpty &&
                event.name != 'channel' &&
                event.name != 'programme') {
              continue; // <tv> e altri contenitori
            }
            final element = XmlElement(
              XmlName(event.name),
              [
                for (final a in event.attributes)
                  XmlAttribute(
                    XmlName(a.name),
                    defaultEntityMapping.decode(a.value),
                  ),
              ],
              const [],
              event.isSelfClosing,
            );
            if (stack.isNotEmpty) stack.last.children.add(element);
            if (!event.isSelfClosing) {
              stack.add(element);
            } else if (stack.isEmpty) {
              final item = _toItem(element);
              if (item != null) yield item;
            }
          case XmlEndElementEvent():
            depth--;
            if (stack.isEmpty) continue;
            final element = stack.removeLast();
            if (stack.isEmpty) {
              final item = _toItem(element);
              if (item != null) yield item;
            }
          case XmlCDATAEvent():
            if (stack.isNotEmpty) stack.last.children.add(XmlText(event.value));
          default:
            break; // commenti, dichiarazioni, doctype, istruzioni
        }
      }
    }
    if (!sawRoot || depth > 0) {
      throw const FormatException('XMLTV incompleto o troncato');
    }
  }

  XmltvItem? _toItem(XmlElement e) =>
      e.name.local == 'channel' ? _channel(e) : _programme(e);

  EpgChannel? _channel(XmlElement e) {
    final id = e.getAttribute('id')?.trim();
    if (id == null || id.isEmpty) {
      onSkip?.call('<channel> senza id');
      return null;
    }
    final names = <EpgText>[], icons = <String>[], urls = <String>[];
    final extra = <String>[];
    for (final child in e.childElements) {
      switch (child.name.local) {
        case 'display-name':
          _addText(names, child);
        case 'icon':
          _addIcon(icons, child);
        case 'url':
          final url = child.innerText.trim();
          if (url.isNotEmpty) urls.add(url);
        default:
          extra.add(child.toXmlString());
      }
    }
    return EpgChannel(
      id: id,
      displayNames: names,
      icons: icons,
      urls: urls,
      extra: extra,
    );
  }

  EpgProgramme? _programme(XmlElement e) {
    final channel = e.getAttribute('channel')?.trim();
    final start = parseXmltvTime(
      e.getAttribute('start'),
      defaultOffset: defaultOffset,
    );
    if (channel == null || channel.isEmpty || start == null) {
      onSkip?.call(
        '<programme> senza canale o inizio valido: '
        'channel=${e.getAttribute('channel')} '
        'start=${e.getAttribute('start')}',
      );
      return null;
    }
    var stop = parseXmltvTime(
      e.getAttribute('stop'),
      defaultOffset: defaultOffset,
    );
    if (stop != null && !stop.isAfter(start)) stop = null;
    final titles = <EpgText>[], subTitles = <EpgText>[];
    final descs = <EpgText>[], categories = <EpgText>[];
    final episodes = <EpgText>[], ratings = <EpgText>[];
    final icons = <String>[], extra = <String>[];
    for (final child in e.childElements) {
      switch (child.name.local) {
        case 'title':
          _addText(titles, child);
        case 'sub-title':
          _addText(subTitles, child);
        case 'desc':
          _addText(descs, child);
        case 'category':
          _addText(categories, child);
        case 'episode-num':
          _addText(episodes, child, langAttr: 'system');
        case 'icon':
          _addIcon(icons, child);
        case 'rating':
          final value = child.getElement('value')?.innerText.trim() ?? '';
          if (value.isNotEmpty) {
            ratings.add(EpgText(value, lang: child.getAttribute('system')));
          }
        default:
          extra.add(child.toXmlString());
      }
    }
    return EpgProgramme(
      channelId: channel,
      start: start,
      stop: stop,
      titles: titles,
      subTitles: subTitles,
      descriptions: descs,
      categories: categories,
      episodeNums: episodes,
      icons: icons,
      ratings: ratings,
      extra: extra,
    );
  }

  static void _addText(
    List<EpgText> out,
    XmlElement e, {
    String langAttr = 'lang',
  }) {
    final value = e.innerText.trim();
    if (value.isNotEmpty) {
      out.add(EpgText(value, lang: e.getAttribute(langAttr)));
    }
  }

  static void _addIcon(List<String> out, XmlElement e) {
    final src = e.getAttribute('src')?.trim();
    if (src != null && src.isNotEmpty) out.add(src);
  }
}
