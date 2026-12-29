// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io' show Platform;

import 'package:flutter/services.dart';

/// Azioni della schermata principale con tasti personalizzabili (tastiera,
/// telecomando, tastierine multimediali).
enum AppAction {
  channelUp('Canale successivo'),
  channelDown('Canale precedente'),
  variantNext('Variante successiva del canale'),
  variantPrevious('Variante precedente del canale'),
  lastChannel('Ultimo canale guardato (e ritorno)'),
  playPause("Pausa e ripresa, o riprendi l'ultimo canale"),
  rewind('Indietro di 10 secondi'),
  forward('Avanti di 10 secondi'),
  live('Torna in diretta'),
  record('Registra il canale, o ferma la registrazione'),
  recordings('Registrazioni'),
  movies('Film e serie'),
  stop('Ferma il canale'),
  guide('Guida a griglia'),
  favorite('Canale in visione nei/fuori dai preferiti'),
  fullscreen('Schermo intero'),
  miniPlayer('Mini lettore sempre in primo piano'),
  stats('Info tecniche del canale'),
  tracks('Audio, sottotitoli e immagine'),
  aspect("Adattamento dell'immagine"),
  mute('Muto'),
  volumeUp('Volume su'),
  volumeDown('Volume giù'),
  info('Mostra o nascondi la barra del canale'),
  screenshot('Salva il fotogramma come immagine'),
  multiview('Multiview: più canali insieme'),
  pip('Riduci il canale in un riquadro (PiP)'),
  pipSwap('Scambia il canale grande con il riquadro'),
  pipClose("Chiudi l'ultimo riquadro"),
  alwaysOnTop('Finestra sempre in primo piano, sì o no'),
  detach('Apri il canale in una finestra a parte (e ritorno)'),
  groupsColumn('Mostra o nascondi la colonna dei gruppi'),
  channelsColumn('Mostra o nascondi la colonna dei canali'),
  quickMenu('Menù rapido'),
  help('Elenco delle scorciatoie');

  const AppAction(this.label);
  final String label;
}

/// Tasti predefiniti di ogni azione.
final Map<AppAction, List<LogicalKeyboardKey>> defaultKeyBindings = {
  AppAction.channelUp: [
    LogicalKeyboardKey.pageDown,
    LogicalKeyboardKey.channelUp,
    LogicalKeyboardKey.mediaTrackNext,
  ],
  AppAction.channelDown: [
    LogicalKeyboardKey.pageUp,
    LogicalKeyboardKey.channelDown,
    LogicalKeyboardKey.mediaTrackPrevious,
  ],
  AppAction.variantNext: [LogicalKeyboardKey.keyQ],
  // Le varianti girano in tondo: per tornare indietro basta il primo tasto.
  AppAction.variantPrevious: [],
  AppAction.lastChannel: [
    LogicalKeyboardKey.backspace,
    LogicalKeyboardKey.colorF2Yellow,
    LogicalKeyboardKey.lastNumberRedial,
    LogicalKeyboardKey.mediaLast,
  ],
  AppAction.playPause: [
    LogicalKeyboardKey.keyK,
    LogicalKeyboardKey.mediaPlayPause,
    LogicalKeyboardKey.mediaPause,
    LogicalKeyboardKey.mediaPlay,
  ],
  AppAction.rewind: [
    LogicalKeyboardKey.keyJ,
    LogicalKeyboardKey.mediaRewind,
    LogicalKeyboardKey.mediaSkipBackward,
  ],
  AppAction.forward: [
    LogicalKeyboardKey.keyL,
    LogicalKeyboardKey.mediaFastForward,
    LogicalKeyboardKey.mediaSkipForward,
  ],
  AppAction.live: [LogicalKeyboardKey.keyD],
  AppAction.record: [LogicalKeyboardKey.keyE, LogicalKeyboardKey.mediaRecord],
  AppAction.recordings: [LogicalKeyboardKey.keyH, LogicalKeyboardKey.dvr],
  AppAction.movies: [LogicalKeyboardKey.keyN],
  AppAction.stop: [LogicalKeyboardKey.period, LogicalKeyboardKey.mediaStop],
  AppAction.guide: [
    LogicalKeyboardKey.keyG,
    LogicalKeyboardKey.guide,
    LogicalKeyboardKey.colorF1Green,
  ],
  AppAction.favorite: [
    LogicalKeyboardKey.colorF0Red,
    LogicalKeyboardKey.browserFavorites,
  ],
  AppAction.fullscreen: [
    LogicalKeyboardKey.keyF,
    LogicalKeyboardKey.f11,
    LogicalKeyboardKey.zoomToggle,
  ],
  AppAction.stats: [LogicalKeyboardKey.keyI],
  AppAction.tracks: [
    LogicalKeyboardKey.keyT,
    LogicalKeyboardKey.closedCaptionToggle,
    LogicalKeyboardKey.subtitle,
    LogicalKeyboardKey.mediaAudioTrack,
  ],
  AppAction.aspect: [LogicalKeyboardKey.keyR],
  AppAction.mute: [
    LogicalKeyboardKey.keyM,
    if (!_systemVolume) LogicalKeyboardKey.audioVolumeMute,
  ],
  AppAction.volumeUp: [
    LogicalKeyboardKey.equal,
    LogicalKeyboardKey.add,
    LogicalKeyboardKey.numpadAdd,
    if (!_systemVolume) LogicalKeyboardKey.audioVolumeUp,
  ],
  AppAction.volumeDown: [
    LogicalKeyboardKey.minus,
    LogicalKeyboardKey.numpadSubtract,
    if (!_systemVolume) LogicalKeyboardKey.audioVolumeDown,
  ],
  AppAction.info: [LogicalKeyboardKey.keyO, LogicalKeyboardKey.info],
  AppAction.screenshot: [LogicalKeyboardKey.keyS],
  AppAction.multiview: [LogicalKeyboardKey.keyV],
  AppAction.miniPlayer: [LogicalKeyboardKey.keyP],
  AppAction.pip: [LogicalKeyboardKey.keyY],
  AppAction.pipSwap: [LogicalKeyboardKey.keyX],
  AppAction.pipClose: [LogicalKeyboardKey.keyZ],
  AppAction.alwaysOnTop: [LogicalKeyboardKey.keyA],
  AppAction.detach: [LogicalKeyboardKey.keyW],
  AppAction.groupsColumn: [LogicalKeyboardKey.keyB],
  AppAction.channelsColumn: [LogicalKeyboardKey.keyC, LogicalKeyboardKey.tv],
  AppAction.quickMenu: [
    LogicalKeyboardKey.contextMenu,
    LogicalKeyboardKey.mediaTopMenu,
    LogicalKeyboardKey.gameButtonStart,
  ],
  AppAction.help: [LogicalKeyboardKey.colorF3Blue],
};

/// Su Android i tasti del volume restano al sistema: così valgono anche per la
/// TV, la soundbar e le cuffie, e non solo per l'app.
final bool _systemVolume = Platform.isAndroid;

/// Tasti che aprono le opzioni della voce evidenziata.
final Set<LogicalKeyboardKey> optionKeys = {
  LogicalKeyboardKey.contextMenu,
  LogicalKeyboardKey.tvContentsMenu,
};

/// OK del telecomando, Invio, tasto A dei gamepad.
final Set<LogicalKeyboardKey> okKeys = {
  LogicalKeyboardKey.select,
  LogicalKeyboardKey.enter,
  LogicalKeyboardKey.numpadEnter,
  LogicalKeyboardKey.gameButtonA,
};

/// Dove finiscono i tasti che Android non sa chiamare per nome.
const int _namelessPlane = 0x2F00000000;

/// Il tasto premuto, distinguibile dagli altri anche quando il telecomando
/// manda solo un codice sconosciuto (`KEYCODE_UNKNOWN`): allora vale il numero
/// del tasto fisico.
LogicalKeyboardKey remoteKey(KeyEvent e) => isNamelessKey(e.logicalKey)
    ? LogicalKeyboardKey(
        _namelessPlane | (e.physicalKey.usbHidUsage & 0xFFFFFFFF),
      )
    : e.logicalKey;

/// Android ha mandato il tasto senza dire quale sia.
bool isNamelessKey(LogicalKeyboardKey k) =>
    k.keyId == LogicalKeyboardKey.androidPlane;

/// Tasti che non si possono assegnare: cifre (numero del canale), Invio,
/// Esc, Tab e frecce (navigazione), tasti modificatori.
bool isReservedKey(LogicalKeyboardKey key) {
  final fixed = {
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
    LogicalKeyboardKey.escape,
    LogicalKeyboardKey.tab,
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
    LogicalKeyboardKey.select,
    LogicalKeyboardKey.space,
    LogicalKeyboardKey.goBack,
    LogicalKeyboardKey.gameButtonA,
    LogicalKeyboardKey.gameButtonB,
  };
  if (fixed.contains(key)) return true;
  if (LogicalKeyboardKey.collapseSynonyms({key}).any(
    (k) => {
      LogicalKeyboardKey.shift,
      LogicalKeyboardKey.control,
      LogicalKeyboardKey.alt,
      LogicalKeyboardKey.meta,
    }.contains(k),
  )) {
    return true;
  }
  final label = key.keyLabel;
  return RegExp(r'^(Numpad )?[0-9]$').hasMatch(label);
}

/// Il tasto scrive un carattere: vale solo fuori dai campi di testo.
bool isTypingKey(LogicalKeyboardKey key) =>
    key == LogicalKeyboardKey.backspace ||
    (key.keyLabel.length == 1 && key.keyLabel.trim().isNotEmpty) ||
    key.keyLabel.startsWith('Numpad ');

/// Nome del tasto da mostrare (in italiano per quelli dei telecomandi).
String keyName(LogicalKeyboardKey key) =>
    _names[key] ??
    (key.keyId & ~0xFFFFFFFF == _namelessPlane
        ? 'Tasto ${key.keyId & 0xFFFFFFFF}'
        : key.keyLabel.isEmpty
        ? (key.debugName ?? '?')
        : key.keyLabel);

final _names = {
  LogicalKeyboardKey.pageDown: 'PagGiù',
  LogicalKeyboardKey.pageUp: 'PagSu',
  LogicalKeyboardKey.channelUp: 'CH+',
  LogicalKeyboardKey.channelDown: 'CH−',
  LogicalKeyboardKey.mediaTrackNext: '⏭',
  LogicalKeyboardKey.mediaTrackPrevious: '⏮',
  LogicalKeyboardKey.mediaPlayPause: '⏯',
  LogicalKeyboardKey.mediaStop: '⏹',
  LogicalKeyboardKey.mediaPause: '⏸',
  LogicalKeyboardKey.mediaPlay: '▶',
  LogicalKeyboardKey.mediaRewind: '⏪',
  LogicalKeyboardKey.mediaFastForward: '⏩',
  LogicalKeyboardKey.mediaRecord: '⏺',
  LogicalKeyboardKey.backspace: 'Backspace',
  LogicalKeyboardKey.colorF0Red: 'Rosso',
  LogicalKeyboardKey.colorF1Green: 'Verde',
  LogicalKeyboardKey.colorF2Yellow: 'Giallo',
  LogicalKeyboardKey.colorF3Blue: 'Blu',
  LogicalKeyboardKey.guide: 'Guida',
  LogicalKeyboardKey.info: 'Info',
  LogicalKeyboardKey.contextMenu: '☰ Menù',
  LogicalKeyboardKey.tvContentsMenu: 'Menù dei contenuti',
  LogicalKeyboardKey.mediaTopMenu: 'Menù principale',
  LogicalKeyboardKey.gameButtonStart: 'Start',
  LogicalKeyboardKey.mediaLast: 'Canale di prima',
  LogicalKeyboardKey.mediaSkipForward: 'Salta avanti',
  LogicalKeyboardKey.mediaSkipBackward: 'Salta indietro',
  LogicalKeyboardKey.mediaAudioTrack: 'Audio',
  LogicalKeyboardKey.browserFavorites: 'Preferiti',
  LogicalKeyboardKey.dvr: 'Registrazioni',
  LogicalKeyboardKey.tv: 'TV',
  LogicalKeyboardKey.goBack: 'Indietro',
  LogicalKeyboardKey.select: 'OK',
  LogicalKeyboardKey.lastNumberRedial: 'Richiama',
  LogicalKeyboardKey.zoomToggle: 'Zoom',
  LogicalKeyboardKey.closedCaptionToggle: 'Sottotitoli',
  LogicalKeyboardKey.subtitle: 'Sottotitoli',
  LogicalKeyboardKey.audioVolumeMute: 'Muto',
  LogicalKeyboardKey.audioVolumeUp: 'Vol+',
  LogicalKeyboardKey.audioVolumeDown: 'Vol−',
  LogicalKeyboardKey.add: '+',
  LogicalKeyboardKey.numpadAdd: 'Tastierino +',
  LogicalKeyboardKey.minus: '−',
  LogicalKeyboardKey.numpadSubtract: 'Tastierino −',
};
