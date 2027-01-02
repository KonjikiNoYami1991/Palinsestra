// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

/// Long work in short pieces, for whoever shares an isolate (and a database
/// connection) with others: between one piece and the next, [rest] lets through
/// those who are waiting, every few hundredths of a second. With [share] 2 it also
/// rests for as long as it worked: cleaning is never urgent.
final class Pace {
  Pace({this.share = 1});

  final int share;
  final _worked = Stopwatch()..start();

  Future<void> rest() async {
    final ms = _worked.elapsedMilliseconds;
    if (ms < 20) return;
    await Future<void>.delayed(Duration(milliseconds: ms * (share - 1)));
    _worked.reset();
  }
}
