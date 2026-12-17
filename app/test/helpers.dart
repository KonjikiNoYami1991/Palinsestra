// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:epg_core/epg_core.dart';
import 'package:library_core/library_core.dart';
import 'package:palinsestra/src/playback.dart';
import 'package:palinsestra/src/services.dart';

/// Motore finto: registra gli indirizzi aperti, gli errori si iniettano.
class FakeEngine implements PlaybackEngine {
  final opened = <String>[];
  final headers = <Map<String, String>>[];
  final _errors = StreamController<String>.broadcast(sync: true);
  final _buffering = StreamController<bool>.broadcast(sync: true);
  double volume = 100;

  void fail([String message = 'errore']) => _errors.add(message);
  void ready() => _buffering.add(false);

  @override
  Future<void> open(
    String url, {
    Map<String, String> headers = const {},
  }) async {
    opened.add(url);
    this.headers.add(headers);
  }

  @override
  Future<void> stop() async {}

  @override
  Future<void> setVolume(double percent) async => volume = percent;

  @override
  Stream<String> get errors => _errors.stream;

  @override
  Stream<bool> get buffering => _buffering.stream;

  @override
  Future<void> dispose() async {
    await _errors.close();
    await _buffering.close();
  }
}

const playlist =
    '''#EXTM3U url-tvg="http://127.0.0.1:9/xmltv.php?username=io&password=pw"
#EXTINF:-1 tvg-id="uno.it" group-title="Italia | Generalisti",Uno HD
http://flussi.example/uno-hd
#EXTINF:-1 tvg-id="uno.it" group-title="Italia | Generalisti",Uno
http://flussi.example/uno
#EXTINF:-1 tvg-id="due.it" group-title="Italia | Generalisti",Due
http://flussi.example/due
#EXTINF:-1 group-title="Musica",Radio Tre
http://flussi.example/tre
#EXTINF:-1 group-title="Musica",Plugin
plugin://plugin.video.wltvhelper/?x=1
''';

/// Servizi su archivi in memoria e una cartella temporanea.
({AppServices services, Directory dir, File playlistFile}) testServices() {
  final dir = Directory.systemTemp.createTempSync('app');
  final file = File('${dir.path}/lista.m3u')..writeAsStringSync(playlist);
  final services = AppServices.create(
    library: LibraryStore.inMemory(),
    epg: EpgStore.inMemory(),
    cacheDir: '${dir.path}/cache',
    tick: const Duration(hours: 1),
  );
  return (services: services, dir: dir, playlistFile: file);
}
