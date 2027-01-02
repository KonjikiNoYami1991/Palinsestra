// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:typed_data';

/// The text of an XML document, from its byte order mark or the encoding it
/// declares; without either it is UTF-8.
///
/// Many guides are written by small tools: a wrong or unknown declaration, or an
/// accent in the wrong encoding, must cost a letter and not the whole guide.
/// Bytes that are not UTF-8 are read as windows-1252.
Stream<String> decodeXmlText(Stream<List<int>> input) async* {
  _Decoder? decoder;
  var head = <int>[];
  await for (final chunk in input) {
    if (decoder != null) {
      yield decoder.add(chunk);
      continue;
    }
    head = [...head, ...chunk];
    if (head.length < 200) continue;
    decoder = _decoderFor(head);
    yield decoder.add(head);
  }
  if (decoder == null) {
    decoder = _decoderFor(head);
    yield decoder.add(head);
  }
  yield decoder.close();
}

final _declared = RegExp(
  '^\\s*<\\?xml[^>]*?encoding\\s*=\\s*["\']([^"\']+)["\']',
);

_Decoder _decoderFor(List<int> head) {
  int at(int i) => i < head.length ? head[i] : -1;
  if (at(0) == 0xff && at(1) == 0xfe || at(0) == 0x3c && at(1) == 0) {
    return _Utf16(Endian.little);
  }
  if (at(0) == 0xfe && at(1) == 0xff || at(0) == 0 && at(1) == 0x3c) {
    return _Utf16(Endian.big);
  }
  if (at(0) == 0xef && at(1) == 0xbb) return _Utf8();
  final start = latin1.decode(head.sublist(0, head.length.clamp(0, 200)));
  final name = _declared.firstMatch(start)?[1]?.trim().toLowerCase() ?? '';
  final key = switch (name.replaceFirst(
    RegExp('^(x-)?cp-?(?=125)'),
    'windows-',
  )) {
    'iso-8859-1' || 'latin1' || 'us-ascii' || 'ascii' => 'windows-1252',
    'iso-8859-9' => 'windows-1254',
    final other => other,
  };
  final table = _tables[key];
  return table == null ? _Utf8() : _OneByte(table.codeUnits);
}

abstract interface class _Decoder {
  String add(List<int> bytes);

  /// What is left of a document cut in the middle of a character.
  String close();
}

final class _OneByte implements _Decoder {
  _OneByte(this.upper);

  /// The characters from 0x80 on.
  final List<int> upper;

  @override
  String add(List<int> bytes) => String.fromCharCodes([
    for (final b in bytes) b < 0x80 ? b : upper[b - 0x80],
  ]);

  @override
  String close() => '';
}

final class _Utf16 implements _Decoder {
  _Utf16(this.endian);
  final Endian endian;
  int? _left;
  var _started = false;

  @override
  String add(List<int> bytes) {
    final all = Uint8List.fromList([?_left, ...bytes]);
    _left = all.length.isOdd ? all.last : null;
    final data = ByteData.sublistView(all);
    final units = [
      for (var i = 0; i + 1 < all.length; i += 2) data.getUint16(i, endian),
    ];
    final skip = !_started && units.isNotEmpty && units.first == 0xfeff ? 1 : 0;
    _started = _started || units.isNotEmpty;
    return String.fromCharCodes(units, skip);
  }

  @override
  String close() => '';
}

final class _Utf8 implements _Decoder {
  List<int> _left = const [];
  var _started = false;

  @override
  String add(List<int> bytes) {
    final all = _left.isEmpty ? bytes : [..._left, ...bytes];
    // A character cut in two waits for the next piece.
    var end = all.length;
    for (var i = 1; i <= 3 && i <= all.length; i++) {
      final b = all[all.length - i];
      if (b & 0xc0 == 0x80) continue;
      final length = b >= 0xf0
          ? 4
          : b >= 0xe0
          ? 3
          : b >= 0xc0
          ? 2
          : 1;
      if (length > i) end = all.length - i;
      break;
    }
    _left = all.sublist(end);
    final text = _read(all, end);
    if (_started || text.isEmpty) return text;
    _started = true;
    return text.startsWith('\ufeff') ? text.substring(1) : text;
  }

  @override
  String close() => _read(_left, _left.length);

  static String _read(List<int> bytes, int end) {
    try {
      return const Utf8Decoder().convert(bytes, 0, end);
    } on FormatException {
      // The good characters as they are, the other bytes as windows-1252.
      final out = StringBuffer();
      final upper = _tables['windows-1252']!.codeUnits;
      for (var i = 0; i < end;) {
        final b = bytes[i];
        final length = b < 0x80
            ? 1
            : b >= 0xf0 && b < 0xf5
            ? 4
            : b >= 0xe0
            ? 3
            : b >= 0xc2
            ? 2
            : 0;
        if (length > 1 && i + length <= end) {
          try {
            out.write(const Utf8Decoder().convert(bytes, i, i + length));
            i += length;
            continue;
          } on FormatException {
            // Not a character: one byte at a time.
          }
        }
        out.writeCharCode(b < 0x80 ? b : upper[b - 0x80]);
        i++;
      }
      return out.toString();
    }
  }
}

/// Encodings of one byte per character: what is above 0x7f.
const _tables = {
  'windows-1250':
      '€\ufffd‚\ufffd„…†‡\ufffd‰Š‹ŚŤŽŹ\ufffd‘’“”•–—\ufffd™š›śťžź'
      '\u00a0ˇ˘Ł¤Ą¦§¨©Ş«¬\u00ad®Ż°±˛ł´µ¶·¸ąş»Ľ˝ľż'
      'ŔÁÂĂÄĹĆÇČÉĘËĚÍÎĎĐŃŇÓÔŐÖ×ŘŮÚŰÜÝŢß'
      'ŕáâăäĺćçčéęëěíîďđńňóôőö÷řůúűüýţ˙',
  'windows-1251':
      'ЂЃ‚ѓ„…†‡€‰Љ‹ЊЌЋЏђ‘’“”•–—\ufffd™љ›њќћџ'
      '\u00a0ЎўЈ¤Ґ¦§Ё©Є«¬\u00ad®Ї°±Ііґµ¶·ё№є»јЅѕї'
      'АБВГДЕЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯ'
      'абвгдежзийклмнопрстуфхцчшщъыьэюя',
  'windows-1252':
      '€\ufffd‚ƒ„…†‡ˆ‰Š‹Œ\ufffdŽ\ufffd\ufffd‘’“”•–—˜™š›œ\ufffdžŸ'
      '\u00a0¡¢£¤¥¦§¨©ª«¬\u00ad®¯°±²³´µ¶·¸¹º»¼½¾¿'
      'ÀÁÂÃÄÅÆÇÈÉÊËÌÍÎÏÐÑÒÓÔÕÖ×ØÙÚÛÜÝÞß'
      'àáâãäåæçèéêëìíîïðñòóôõö÷øùúûüýþÿ',
  'windows-1253':
      '€\ufffd‚ƒ„…†‡\ufffd‰\ufffd‹\ufffd\ufffd\ufffd\ufffd\ufffd‘’“”•–—\ufffd™\ufffd›\ufffd\ufffd\ufffd\ufffd'
      '\u00a0΅Ά£¤¥¦§¨©\ufffd«¬\u00ad®―°±²³΄µ¶·ΈΉΊ»Ό½ΎΏ'
      'ΐΑΒΓΔΕΖΗΘΙΚΛΜΝΞΟΠΡ\ufffdΣΤΥΦΧΨΩΪΫάέήί'
      'ΰαβγδεζηθικλμνξοπρςστυφχψωϊϋόύώ\ufffd',
  'windows-1254':
      '€\ufffd‚ƒ„…†‡ˆ‰Š‹Œ\ufffd\ufffd\ufffd\ufffd‘’“”•–—˜™š›œ\ufffd\ufffdŸ'
      '\u00a0¡¢£¤¥¦§¨©ª«¬\u00ad®¯°±²³´µ¶·¸¹º»¼½¾¿'
      'ÀÁÂÃÄÅÆÇÈÉÊËÌÍÎÏĞÑÒÓÔÕÖ×ØÙÚÛÜİŞß'
      'àáâãäåæçèéêëìíîïğñòóôõö÷øùúûüışÿ',
  'iso-8859-2':
      '\u0080\u0081\u0082\u0083\u0084\u0085\u0086\u0087\u0088\u0089\u008a\u008b\u008c\u008d\u008e\u008f\u0090\u0091\u0092\u0093\u0094\u0095\u0096\u0097\u0098\u0099\u009a\u009b\u009c\u009d\u009e\u009f'
      '\u00a0Ą˘Ł¤ĽŚ§¨ŠŞŤŹ\u00adŽŻ°ą˛ł´ľśˇ¸šşťź˝žż'
      'ŔÁÂĂÄĹĆÇČÉĘËĚÍÎĎĐŃŇÓÔŐÖ×ŘŮÚŰÜÝŢß'
      'ŕáâăäĺćçčéęëěíîďđńňóôőö÷řůúűüýţ˙',
  'iso-8859-5':
      '\u0080\u0081\u0082\u0083\u0084\u0085\u0086\u0087\u0088\u0089\u008a\u008b\u008c\u008d\u008e\u008f\u0090\u0091\u0092\u0093\u0094\u0095\u0096\u0097\u0098\u0099\u009a\u009b\u009c\u009d\u009e\u009f'
      '\u00a0ЁЂЃЄЅІЇЈЉЊЋЌ\u00adЎЏАБВГДЕЖЗИЙКЛМНОП'
      'РСТУФХЦЧШЩЪЫЬЭЮЯабвгдежзийклмноп'
      'рстуфхцчшщъыьэюя№ёђѓєѕіїјљњћќ§ўџ',
  'iso-8859-7':
      '\u0080\u0081\u0082\u0083\u0084\u0085\u0086\u0087\u0088\u0089\u008a\u008b\u008c\u008d\u008e\u008f\u0090\u0091\u0092\u0093\u0094\u0095\u0096\u0097\u0098\u0099\u009a\u009b\u009c\u009d\u009e\u009f'
      '\u00a0‘’£€₯¦§¨©ͺ«¬\u00ad\ufffd―°±²³΄΅Ά·ΈΉΊ»Ό½ΎΏ'
      'ΐΑΒΓΔΕΖΗΘΙΚΛΜΝΞΟΠΡ\ufffdΣΤΥΦΧΨΩΪΫάέήί'
      'ΰαβγδεζηθικλμνξοπρςστυφχψωϊϋόύώ\ufffd',
  'iso-8859-15':
      '\u0080\u0081\u0082\u0083\u0084\u0085\u0086\u0087\u0088\u0089\u008a\u008b\u008c\u008d\u008e\u008f\u0090\u0091\u0092\u0093\u0094\u0095\u0096\u0097\u0098\u0099\u009a\u009b\u009c\u009d\u009e\u009f'
      '\u00a0¡¢£€¥Š§š©ª«¬\u00ad®¯°±²³Žµ¶·ž¹º»ŒœŸ¿'
      'ÀÁÂÃÄÅÆÇÈÉÊËÌÍÎÏÐÑÒÓÔÕÖ×ØÙÚÛÜÝÞß'
      'àáâãäåæçèéêëìíîïðñòóôõö÷øùúûüýþÿ',
};
