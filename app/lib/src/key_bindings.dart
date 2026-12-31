// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:storage_core/language.dart';

/// Main screen actions with customisable keys (keyboard, remote control, media
/// keypads).
enum AppAction {
  channelUp(('Next channel', 'Canale successivo')),
  channelDown(('Previous channel', 'Canale precedente')),
  variantNext((
    'Next variant of the channel',
    'Variante successiva del canale',
  )),
  variantPrevious((
    'Previous variant of the channel',
    'Variante precedente del canale',
  )),
  lastChannel((
    'Last channel watched (and back)',
    'Ultimo canale guardato (e ritorno)',
  )),
  playPause((
    'Pause and resume, or resume the last channel',
    "Pausa e ripresa, o riprendi l'ultimo canale",
  )),
  rewind(('Back 10 seconds', 'Indietro di 10 secondi')),
  forward(('Forward 10 seconds', 'Avanti di 10 secondi')),
  live(('Back to live', 'Torna in diretta')),
  record((
    'Record the channel, or stop the recording',
    'Registra il canale, o ferma la registrazione',
  )),
  recordings(('Recordings', 'Registrazioni')),
  movies(('Films and series', 'Film e serie')),
  stop(('Stop the channel', 'Ferma il canale')),
  guide(('Grid guide', 'Guida a griglia')),
  favorite((
    'Current channel in/out of the favourites',
    'Canale in visione nei/fuori dai preferiti',
  )),
  fullscreen(('Full screen', 'Schermo intero')),
  miniPlayer((
    'Mini player always on top',
    'Mini lettore sempre in primo piano',
  )),
  stats(('Technical info of the channel', 'Info tecniche del canale')),
  tracks(('Audio, subtitles and picture', 'Audio, sottotitoli e immagine')),
  aspect(('Picture fit', "Adattamento dell'immagine")),
  mute(('Mute', 'Muto')),
  volumeUp(('Volume up', 'Volume su')),
  volumeDown(('Volume down', 'Volume giù')),
  info((
    'Show or hide the channel bar',
    'Mostra o nascondi la barra del canale',
  )),
  screenshot((
    'Save the frame as an image',
    'Salva il fotogramma come immagine',
  )),
  multiview((
    'Multiview: several channels together',
    'Multiview: più canali insieme',
  )),
  pip((
    'Shrink the channel into a tile (PiP)',
    'Riduci il canale in un riquadro (PiP)',
  )),
  pipSwap((
    'Swap the main channel with the tile',
    'Scambia il canale grande con il riquadro',
  )),
  pipClose(('Close the last tile', "Chiudi l'ultimo riquadro")),
  alwaysOnTop((
    'Window always on top, on or off',
    'Finestra sempre in primo piano, sì o no',
  )),
  detach((
    'Open the channel in a separate window (and back)',
    'Apri il canale in una finestra a parte (e ritorno)',
  )),
  groupsColumn((
    'Show or hide the groups column',
    'Mostra o nascondi la colonna dei gruppi',
  )),
  channelsColumn((
    'Show or hide the channels column',
    'Mostra o nascondi la colonna dei canali',
  )),
  quickMenu(('Quick menu', 'Menù rapido')),
  help(('List of shortcuts', 'Elenco delle scorciatoie'));

  const AppAction(this._label);
  final (String, String) _label;
  String get label => trPair(_label);
}

/// Default keys of each action.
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
  // Variants go round in a circle: the first key is enough to go back.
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

/// On Android the volume keys stay with the system: that way they also work for
/// the TV, the soundbar and the headphones, and not only for the app.
final bool _systemVolume = Platform.isAndroid;

/// Keys that open the options of the highlighted entry.
final Set<LogicalKeyboardKey> optionKeys = {
  LogicalKeyboardKey.contextMenu,
  LogicalKeyboardKey.tvContentsMenu,
};

/// Remote control OK, Enter, gamepad A button.
final Set<LogicalKeyboardKey> okKeys = {
  LogicalKeyboardKey.select,
  LogicalKeyboardKey.enter,
  LogicalKeyboardKey.numpadEnter,
  LogicalKeyboardKey.gameButtonA,
};

/// Where keys that Android cannot name end up.
const int _namelessPlane = 0x2F00000000;

/// The pressed key, distinguishable from the others even when the remote
/// control only sends an unknown code (`KEYCODE_UNKNOWN`): then the physical
/// key's number counts.
LogicalKeyboardKey remoteKey(KeyEvent e) => isNamelessKey(e.logicalKey)
    ? LogicalKeyboardKey(
        _namelessPlane | (e.physicalKey.usbHidUsage & 0xFFFFFFFF),
      )
    : e.logicalKey;

/// Android sent the key without saying which one it is.
bool isNamelessKey(LogicalKeyboardKey k) =>
    k.keyId == LogicalKeyboardKey.androidPlane;

/// Keys that cannot be assigned: digits (channel number), Enter, Esc, Tab and
/// arrows (navigation), modifier keys.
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

/// The key types a character: it only counts outside text fields.
bool isTypingKey(LogicalKeyboardKey key) =>
    key == LogicalKeyboardKey.backspace ||
    (key.keyLabel.length == 1 && key.keyLabel.trim().isNotEmpty) ||
    key.keyLabel.startsWith('Numpad ');

/// Name of the key to show (in Italian for those on remote controls).
String keyName(LogicalKeyboardKey key) =>
    _names[key] ??
    (key.keyId & ~0xFFFFFFFF == _namelessPlane
        ? tr('Key ${key.keyId & 0xFFFFFFFF}', 'Tasto ${key.keyId & 0xFFFFFFFF}')
        : key.keyLabel.isEmpty
        ? (key.debugName ?? '?')
        : key.keyLabel);

final _names = {
  LogicalKeyboardKey.pageDown: tr('PgDn', 'PagGiù'),
  LogicalKeyboardKey.pageUp: tr('PgUp', 'PagSu'),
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
  LogicalKeyboardKey.colorF0Red: tr('Red', 'Rosso'),
  LogicalKeyboardKey.colorF1Green: tr('Green', 'Verde'),
  LogicalKeyboardKey.colorF2Yellow: tr('Yellow', 'Giallo'),
  LogicalKeyboardKey.colorF3Blue: tr('Blue', 'Blu'),
  LogicalKeyboardKey.guide: tr('Guide', 'Guida'),
  LogicalKeyboardKey.info: 'Info',
  LogicalKeyboardKey.contextMenu: tr('☰ Menu', '☰ Menù'),
  LogicalKeyboardKey.tvContentsMenu: tr('Contents menu', 'Menù dei contenuti'),
  LogicalKeyboardKey.mediaTopMenu: tr('Main menu', 'Menù principale'),
  LogicalKeyboardKey.gameButtonStart: 'Start',
  LogicalKeyboardKey.mediaLast: tr('Previous channel', 'Canale di prima'),
  LogicalKeyboardKey.mediaSkipForward: tr('Skip forward', 'Salta avanti'),
  LogicalKeyboardKey.mediaSkipBackward: tr('Skip back', 'Salta indietro'),
  LogicalKeyboardKey.mediaAudioTrack: 'Audio',
  LogicalKeyboardKey.browserFavorites: tr('Favourites', 'Preferiti'),
  LogicalKeyboardKey.dvr: tr('Recordings', 'Registrazioni'),
  LogicalKeyboardKey.tv: 'TV',
  LogicalKeyboardKey.goBack: tr('Back', 'Indietro'),
  LogicalKeyboardKey.select: 'OK',
  LogicalKeyboardKey.lastNumberRedial: tr('Recall', 'Richiama'),
  LogicalKeyboardKey.zoomToggle: 'Zoom',
  LogicalKeyboardKey.closedCaptionToggle: tr('Subtitles', 'Sottotitoli'),
  LogicalKeyboardKey.subtitle: tr('Subtitles', 'Sottotitoli'),
  LogicalKeyboardKey.audioVolumeMute: tr('Mute', 'Muto'),
  LogicalKeyboardKey.audioVolumeUp: 'Vol+',
  LogicalKeyboardKey.audioVolumeDown: 'Vol−',
  LogicalKeyboardKey.add: '+',
  LogicalKeyboardKey.numpadAdd: tr('Keypad +', 'Tastierino +'),
  LogicalKeyboardKey.minus: '−',
  LogicalKeyboardKey.numpadSubtract: tr('Keypad −', 'Tastierino −'),
};
