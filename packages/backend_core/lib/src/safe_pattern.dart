// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:storage_core/language.dart';

/// A regular expression written by the user, matched in linear time.
///
/// `RegExp` backtracks: a pattern such as `(a+)+$` can keep a whole isolate
/// busy for hours, and a running match cannot be interrupted. Here every
/// state is visited at most once per character, so the time is bounded by
/// pattern size times text length whatever the user writes.
///
/// Supported: literals, `.`, classes (`[a-z]`, `[^0-9]`), `\d \w \s` and
/// their negations, `\b`, `^`, `$`, groups, `|`, `* + ?` and `{m,n}` (lazy
/// forms are accepted: they find the same texts). Lookarounds and
/// backreferences are refused with a clear message.
final class SafePattern {
  SafePattern._(this.source, this.caseSensitive, this._nodes, this._start);

  /// Throws [FormatException] with a message for the user.
  factory SafePattern.parse(String source, {bool caseSensitive = false}) {
    if (source.length > maxLength) {
      throw FormatException(
        tr(
          'Expression too long (at most $maxLength characters)',
          'Espressione troppo lunga (al massimo $maxLength caratteri)',
        ),
      );
    }
    final p = _Parser(source, fold: !caseSensitive);
    final start = p.parse();
    return SafePattern._(source, caseSensitive, p.nodes, start);
  }

  static SafePattern? tryParse(String source, {bool caseSensitive = false}) {
    try {
      return SafePattern.parse(source, caseSensitive: caseSensitive);
    } on FormatException {
      return null;
    }
  }

  static const maxLength = 200;

  /// Longer texts are cut: a plot is never this long.
  static const maxText = 4000;
  static const _maxNodes = 3000;

  final String source;
  final bool caseSensitive;
  final List<_Node> _nodes;
  final int _start;

  /// Whether the pattern is found anywhere in [text].
  bool hasMatch(String text) {
    var s = caseSensitive ? text : text.toLowerCase();
    if (s.length > maxText) s = s.substring(0, maxText);
    final units = s.codeUnits;
    final n = _nodes.length;
    var current = <int>[], next = <int>[];
    // Generation marks: a state enters a list once per position.
    final mark = List<int>.filled(n, -1);
    var gen = 0;
    final stack = <int>[];

    bool add(List<int> list, int from, int at) {
      stack.add(from);
      while (stack.isNotEmpty) {
        final i = stack.removeLast();
        if (mark[i] == gen) continue;
        mark[i] = gen;
        final node = _nodes[i];
        switch (node.kind) {
          case _Kind.match:
            stack.clear();
            return true;
          case _Kind.split:
            stack
              ..add(node.b)
              ..add(node.a);
          case _Kind.jump:
            stack.add(node.a);
          case _Kind.lineStart:
            if (at == 0) stack.add(node.a);
          case _Kind.lineEnd:
            if (at == units.length) stack.add(node.a);
          case _Kind.wordEdge:
            final before = at > 0 && _isWord(units[at - 1]);
            final after = at < units.length && _isWord(units[at]);
            if (before != after) stack.add(node.a);
          case _Kind.set:
            list.add(i);
        }
      }
      return false;
    }

    for (var at = 0; at <= units.length; at++) {
      // The search can begin at every position.
      if (add(current, _start, at)) return true;
      if (at == units.length) break;
      final c = units[at];
      gen++;
      next.clear();
      for (final i in current) {
        final node = _nodes[i];
        if (node.accepts(c) && add(next, node.a, at + 1)) return true;
      }
      final swap = current;
      current = next;
      next = swap;
    }
    return false;
  }

  static bool _isWord(int c) =>
      (c >= 0x30 && c <= 0x39) ||
      (c >= 0x41 && c <= 0x5a) ||
      (c >= 0x61 && c <= 0x7a) ||
      c == 0x5f ||
      c > 0x7f;
}

enum _Kind { set, split, jump, match, lineStart, lineEnd, wordEdge }

final class _Node {
  _Node(this.kind, {this.ranges = const [], this.negated = false});

  final _Kind kind;

  /// Pairs of code units, inclusive.
  final List<int> ranges;
  final bool negated;
  int a = -1, b = -1;

  bool accepts(int c) {
    for (var i = 0; i < ranges.length; i += 2) {
      if (c >= ranges[i] && c <= ranges[i + 1]) return !negated;
    }
    return negated;
  }
}

/// A piece of the automaton: where it begins and the exits still open.
typedef _Frag = ({int start, List<int> outs});

final class _Parser {
  _Parser(this.src, {required this.fold, List<_Node>? nodes})
    : nodes = nodes ?? [];

  final String src;

  /// Letters of the pattern in lower case, like the text.
  final bool fold;
  final List<_Node> nodes;
  int _i = 0;

  static const _digits = [0x30, 0x39];
  static const _word = [0x30, 0x39, 0x41, 0x5a, 0x61, 0x7a, 0x5f, 0x5f];
  static const _space = [0x09, 0x0d, 0x20, 0x20, 0xa0, 0xa0];

  Never _fail(String message) => throw FormatException(message);

  int _new(_Node n) {
    if (nodes.length >= SafePattern._maxNodes) {
      _fail(
        tr(
          'Expression too complex: shorten the repetitions',
          'Espressione troppo complessa: accorcia le ripetizioni',
        ),
      );
    }
    nodes.add(n);
    return nodes.length - 1;
  }

  /// Open exits are encoded as `index * 2` (branch a) or `+ 1` (branch b).
  void _patch(List<int> outs, int to) {
    for (final o in outs) {
      o.isEven ? nodes[o ~/ 2].a = to : nodes[o ~/ 2].b = to;
    }
  }

  int parse() {
    final f = _alternation();
    if (_i < src.length) {
      _fail(tr('One closing bracket too many', 'Parentesi chiusa di troppo'));
    }
    _patch(f.outs, _new(_Node(_Kind.match)));
    return f.start;
  }

  _Frag _empty() {
    final j = _new(_Node(_Kind.jump));
    return (start: j, outs: [j * 2]);
  }

  _Frag _alternation() {
    var left = _sequence();
    while (_i < src.length && src[_i] == '|') {
      _i++;
      final right = _sequence();
      final s = _new(_Node(_Kind.split));
      nodes[s]
        ..a = left.start
        ..b = right.start;
      left = (start: s, outs: [...left.outs, ...right.outs]);
    }
    return left;
  }

  _Frag _sequence() {
    _Frag? all;
    while (_i < src.length && src[_i] != '|' && src[_i] != ')') {
      final from = _i;
      final piece = _quantified(_atom(), from);
      if (all == null) {
        all = piece;
      } else {
        _patch(all.outs, piece.start);
        all = (start: all.start, outs: piece.outs);
      }
    }
    return all ?? _empty();
  }

  _Frag _quantified(_Frag piece, int from) {
    if (_i >= src.length) return piece;
    int min, max; // max < 0 = no limit
    final atomEnd = _i;
    switch (src[_i]) {
      case '*':
        (min, max) = (0, -1);
        _i++;
      case '+':
        (min, max) = (1, -1);
        _i++;
      case '?':
        (min, max) = (0, 1);
        _i++;
      case '{':
        final m = RegExp(r'\{(\d{1,3})(,(\d{0,3}))?\}').matchAsPrefix(src, _i);
        if (m == null) return piece; // a literal brace was already an atom
        min = int.parse(m[1]!);
        max = m[2] == null ? min : (m[3]!.isEmpty ? -1 : int.parse(m[3]!));
        if (max >= 0 && max < min) {
          _fail(
            tr(
              'Repetition {$min,$max} the wrong way round',
              'Ripetizione {$min,$max} al contrario',
            ),
          );
        }
        _i = m.end;
      default:
        return piece;
    }
    // Lazy and possessive marks do not change what is found.
    if (_i < src.length && (src[_i] == '?' || src[_i] == '+')) _i++;
    if (_i < src.length &&
        ('*+'.contains(src[_i]) ||
            RegExp(r'\{\d').matchAsPrefix(src, _i) != null)) {
      _fail(tr('Two repetitions in a row', 'Due ripetizioni di fila'));
    }
    // Copies of the same piece are built by parsing it again.
    final text = src.substring(from, atomEnd);
    _Frag copy() => _Parser(text, fold: fold, nodes: nodes)._atom();

    _Frag star(_Frag f) {
      final s = _new(_Node(_Kind.split));
      nodes[s].a = f.start;
      _patch(f.outs, s);
      return (start: s, outs: [s * 2 + 1]);
    }

    _Frag optional(_Frag f) {
      final s = _new(_Node(_Kind.split));
      nodes[s].a = f.start;
      return (start: s, outs: [...f.outs, s * 2 + 1]);
    }

    _Frag join(_Frag? a, _Frag b) {
      if (a == null) return b;
      _patch(a.outs, b.start);
      return (start: a.start, outs: b.outs);
    }

    // The piece already built is the first copy.
    var used = false;
    _Frag take() {
      if (used) return copy();
      used = true;
      return piece;
    }

    _Frag? all;
    for (var k = 0; k < min; k++) {
      all = join(all, take());
    }
    if (max < 0) {
      if (min == 0) {
        all = star(take());
      } else {
        all = join(all, star(copy()));
      }
    } else {
      // Nested options: x{0,2} = (x(x)?)?
      _Frag? tail;
      for (var k = min; k < max; k++) {
        final one = take();
        tail = optional(tail == null ? one : join(one, tail));
      }
      if (tail != null) all = join(all, tail);
    }
    if (!used) {
      // x{0}: the piece stays unreachable.
      return _empty();
    }
    return all ?? _empty();
  }

  _Frag _single(_Node n) {
    final i = _new(n);
    return (start: i, outs: [i * 2]);
  }

  _Frag _atom() {
    final c = src[_i++];
    switch (c) {
      case '(':
        if (_i < src.length && src[_i] == '?') {
          if (src.startsWith('?:', _i)) {
            _i += 2;
          } else {
            _fail(
              tr(
                'The forms (?=…), (?!…), (?<…) are not supported: to leave something '
                    'out use “Must not contain”',
                'Le forme (?=…), (?!…), (?<…) non sono supportate: '
                    'per escludere qualcosa usa «Non deve contenere»',
              ),
            );
          }
        }
        final f = _alternation();
        if (_i >= src.length || src[_i] != ')') {
          _fail(tr('A bracket ) is missing', 'Manca una parentesi )'));
        }
        _i++;
        return f;
      case ')':
        _fail(tr('One closing bracket too many', 'Parentesi chiusa di troppo'));
      case '[':
        return _single(_class());
      case '.':
        return _single(
          _Node(_Kind.set, ranges: const [0x0a, 0x0a], negated: true),
        );
      case '^':
        return _single(_Node(_Kind.lineStart));
      case r'$':
        return _single(_Node(_Kind.lineEnd));
      case '*' || '+' || '?':
        _fail(
          tr('“$c” with nothing to repeat', '«$c» senza niente da ripetere'),
        );
      case r'\':
        if (_i >= src.length) _fail(tr('“\\” at the end', r'«\» alla fine'));
        final e = src[_i++];
        if (e == 'b') return _single(_Node(_Kind.wordEdge));
        if (RegExp('[1-9]').hasMatch(e)) {
          _fail(
            tr(
              'The references \\1, \\2… are not supported',
              r'I riferimenti \1, \2… non sono supportati',
            ),
          );
        }
        final (ranges, negated) = _escape(e);
        return _single(_Node(_Kind.set, ranges: ranges, negated: negated));
      default:
        final u = _unit(c);
        return _single(_Node(_Kind.set, ranges: [u, u]));
    }
  }

  (List<int>, bool) _escape(String e) => switch (e) {
    'd' => (_digits, false),
    'D' => (_digits, true),
    'w' => (_word, false),
    'W' => (_word, true),
    's' => (_space, false),
    'S' => (_space, true),
    'n' => (const [0x0a, 0x0a], false),
    't' => (const [0x09, 0x09], false),
    _ when RegExp('[a-zA-Z0-9]').hasMatch(e) => _fail(
      tr('“\\$e” is not supported', '«\\$e» non è supportato'),
    ),
    _ => ([_unit(e), _unit(e)], false),
  };

  int _unit(String c) => (fold ? c.toLowerCase() : c).codeUnitAt(0);

  _Node _class() {
    var negated = false;
    if (_i < src.length && src[_i] == '^') {
      negated = true;
      _i++;
    }
    final ranges = <int>[];
    var first = true;
    while (true) {
      if (_i >= src.length) {
        _fail(tr('A bracket ] is missing', 'Manca una parentesi ]'));
      }
      var c = src[_i++];
      if (c == ']' && !first) break;
      first = false;
      if (c == r'\') {
        if (_i >= src.length) _fail(tr('“\\” at the end', r'«\» alla fine'));
        final (r, neg) = _escape(src[_i++]);
        if (neg) {
          _fail(
            tr(
              '\\D, \\W and \\S cannot be used between [ ]',
              r'\D, \W e \S non si possono usare tra [ ]',
            ),
          );
        }
        if (r.length != 2 || r[0] != r[1]) {
          ranges.addAll(r);
          continue;
        }
        c = String.fromCharCode(r[0]);
      }
      final lo = _unit(c);
      if (_i + 1 < src.length && src[_i] == '-' && src[_i + 1] != ']') {
        _i++;
        var h = src[_i++];
        if (h == r'\' && _i < src.length) h = src[_i++];
        final hi = _unit(h);
        if (hi < lo) {
          _fail(
            tr(
              'Range $c-$h the wrong way round',
              'Intervallo $c-$h al contrario',
            ),
          );
        }
        ranges
          ..add(lo)
          ..add(hi);
      } else {
        ranges
          ..add(lo)
          ..add(lo);
      }
    }
    return _Node(_Kind.set, ranges: ranges, negated: negated);
  }
}
