// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:typed_data';

import 'package:storage_core/storage_core.dart';

/// JSON of [data], the same as `utf8.encode(jsonEncode(data))`, written a little
/// at a time: a list of 100,000 channels in one go would stop every channel
/// being watched for seconds.
Future<Uint8List> jsonInPieces(Object? data, [Pace? pace]) async {
  final rest = pace ?? Pace();
  final out = BytesBuilder(copy: false);
  final encoder = JsonUtf8Encoder();
  void plain(Object? v) => out.add(encoder.convert(v));

  Future<void> write(Object? v, int depth) async {
    switch (v) {
      case final List<Object?> list when depth < 3 && list.length > 20:
        out.addByte(0x5B);
        for (final (i, e) in list.indexed) {
          if (i > 0) out.addByte(0x2C);
          plain(e);
          if (i % 50 == 49) await rest.rest();
        }
        out.addByte(0x5D);
      case final Map<String, Object?> map when depth < 2:
        out.addByte(0x7B);
        var first = true;
        for (final MapEntry(:key, :value) in map.entries) {
          if (!first) out.addByte(0x2C);
          first = false;
          plain(key);
          out.addByte(0x3A);
          await write(value, depth + 1);
        }
        out.addByte(0x7D);
      default:
        plain(v);
    }
  }

  await write(data, 0);
  return out.takeBytes();
}
