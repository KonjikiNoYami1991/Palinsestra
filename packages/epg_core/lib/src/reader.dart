// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:xml/xml.dart';
import 'package:xml/xml_events.dart';
import 'package:storage_core/language.dart';

import 'encoding.dart';
import 'model.dart';
import 'time.dart';
import 'xz.dart';

/// Decompresses [input] on the fly if it starts like a gzip (`1F 8B`) or xz
/// (`FD 37 7A 58 5A 00`) file, regardless of the extension or the
/// `Content-Type`.
Stream<List<int>> decompress(Stream<List<int>> input) async* {
  final it = StreamIterator(input);
  try {
    final head = BytesBuilder(copy: false);
    while (head.length < 6 && await it.moveNext()) {
      head.add(it.current);
    }
    final first = head.takeBytes();
    Stream<List<int>> rest() async* {
      if (first.isNotEmpty) yield first;
      while (await it.moveNext()) {
        yield it.current;
      }
    }

    bool startsWith(List<int> magic) {
      if (first.length < magic.length) return false;
      for (var i = 0; i < magic.length; i++) {
        if (first[i] != magic[i]) return false;
      }
      return true;
    }

    if (startsWith(const [0x1f, 0x8b])) {
      yield* rest().transform(gzip.decoder);
    } else if (startsWith(const [0xfd, 0x37, 0x7a, 0x58, 0x5a, 0])) {
      yield* unpackXz(rest());
    } else {
      yield* rest();
    }
  } finally {
    await it.cancel();
  }
}

/// Stops a file made to fill disk and memory: a few KB can unpack to gigabytes,
/// and text without tags is all kept by the XML reader.
Stream<List<int>> _limited(
  Stream<List<int>> input, {
  required int max,
  required int maxText,
}) async* {
  var total = 0, text = 0;
  await for (final chunk in input) {
    total += chunk.length;
    final tag = chunk.lastIndexOf(0x3c); // <
    text = tag < 0 ? text + chunk.length : chunk.length - tag;
    if (total > max || text > maxText) {
      throw FormatException(tr('guide too large', 'guida troppo grande'));
    }
    yield chunk;
  }
}

/// Streaming XMLTV reader: it keeps only one `<channel>`/`<programme>` element
/// in memory at a time, so memory use does not depend on the size of the file.
final class XmltvReader {
  const XmltvReader({
    this.defaultOffset = Duration.zero,
    this.onSkip,
    this.maxBytes = 2 << 30,
  });

  /// Time zone to use for times without an explicit one.
  final Duration defaultOffset;

  /// Largest guide accepted, once decompressed.
  final int maxBytes;

  /// Called for each element discarded because it is not valid.
  final void Function(String reason)? onSkip;

  /// What a guide can begin with: a web page that says the account expired is XML
  /// too. Some guides are only a list of programmes.
  static const _roots = {'tv', 'xmltv', 'channel', 'programme'};

  /// Reads a `.xml`, `.xml.gz` or `.xz` file.
  Stream<XmltvItem> readFile(String path) => read(File(path).openRead());

  /// Reads XMLTV bytes (gzip and xz recognised automatically, encodings as in
  /// [decodeXmlText]).
  ///
  /// If the document ends before the root element is closed (interrupted
  /// download) the stream ends with a [FormatException], after emitting the
  /// complete elements already read.
  Stream<XmltvItem> read(Stream<List<int>> bytes) async* {
    final stack = <XmlElement>[];
    // The decoder splits the text at chunk boundaries, even in the middle of an
    // entity (`&am` + `p;`): entities are decoded only once the text is
    // complete, so events arrive raw (XmlNullEntityMapping).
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

    final events = decodeXmlText(
      _limited(decompress(bytes), max: maxBytes, maxText: 16 << 20),
    ).toXmlEvents(entityMapping: const XmlNullEntityMapping());
    await for (final list in events) {
      for (final event in list) {
        if (event is XmlTextEvent) {
          if (stack.isNotEmpty) pending.write(event.value);
          continue;
        }
        flushText();
        switch (event) {
          case XmlStartElementEvent():
            if (!sawRoot && !_roots.contains(event.name.toLowerCase())) {
              throw FormatException(
                tr('this is not a TV guide', 'non è una guida TV'),
              );
            }
            sawRoot = true;
            if (!event.isSelfClosing) depth++;
            if (stack.isEmpty &&
                event.name != 'channel' &&
                event.name != 'programme') {
              continue; // <tv> and other containers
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
            break; // comments, declarations, doctype, instructions
        }
      }
    }
    if (!sawRoot || depth > 0) {
      throw FormatException(
        tr('XMLTV incomplete or truncated', 'XMLTV incompleto o troncato'),
      );
    }
  }

  XmltvItem? _toItem(XmlElement e) =>
      e.name.local == 'channel' ? _channel(e) : _programme(e);

  EpgChannel? _channel(XmlElement e) {
    final id = e.getAttribute('id')?.trim();
    if (id == null || id.isEmpty) {
      onSkip?.call('<channel> without id');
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
        '<programme> without a valid channel or start: channel=${e.getAttribute('channel')} '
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
