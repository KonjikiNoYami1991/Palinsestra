// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:xml/xml.dart';

/// Address of segments in a DASH manifest, with the parts the player fills in.
///
/// The player never sees it: it only sends the numbers ([query]), and the
/// server puts them in their place ([fill]).
final class DashTemplate {
  const DashTemplate._(this.key, this._variables);

  /// Address with a mark in place of each variable: the same for the same
  /// template, so it can identify it.
  final Uri key;

  /// Mark → variable (`n`, `t`, `s`) and number of digits.
  final Map<String, (String, int)> _variables;

  static final _identifier = RegExp(
    r'\$(?:(RepresentationID|Bandwidth|Number|Time|SubNumber)(?:%0?(\d{1,2})d)?)?\$',
  );
  static const _names = {
    'Number': ('n', r'$Number$'),
    'Time': ('t', r'$Time$'),
    'SubNumber': ('s', r'$SubNumber$'),
  };

  /// `null` if [text] does not become an http(s) address.
  static DashTemplate? parse(
    String text,
    Uri base, {
    required String id,
    required String bandwidth,
  }) {
    final variables = <String, (String, int)>{};
    final marked = text.replaceAllMapped(_identifier, (m) {
      final width = int.parse(m[2] ?? '1');
      switch (m[1]) {
        case null:
          return r'$';
        case 'RepresentationID':
          return id;
        case 'Bandwidth':
          return bandwidth.padLeft(width, '0');
        case final name:
          final letter = _names[name]!.$1;
          final mark = 'palinsestra-$letter$width-';
          variables[mark] = (letter, width);
          return mark;
      }
    });
    final uri = _http(marked, base);
    return uri == null ? null : DashTemplate._(uri, variables);
  }

  /// What the player adds to the rewritten address, filling it in by itself.
  String get query => {
    for (final (letter, _) in _variables.values)
      '$letter=${_names.values.firstWhere((v) => v.$1 == letter).$2}',
  }.join('&');

  static final _digits = RegExp(r'^\d{1,20}$');

  /// The real address, with the numbers sent by the player; `null` if they are
  /// not numbers.
  Uri? fill(Map<String, String> values) {
    var text = '$key';
    for (final MapEntry(key: mark, value: (letter, width))
        in _variables.entries) {
      final v = values[letter] ?? '';
      if (!_digits.hasMatch(v)) return null;
      text = text.replaceAll(mark, v.padLeft(width, '0'));
    }
    return Uri.parse(text);
  }
}

Uri? _http(String text, Uri base) {
  try {
    final uri = base.resolve(text.trim());
    return uri.isScheme('http') || uri.isScheme('https') ? uri : null;
  } on FormatException {
    return null;
  }
}

/// A DASH manifest, read to pass through the server.
final class DashManifest {
  DashManifest._(this._xml);

  final XmlDocument _xml;

  /// `null` if [text] is not a DASH manifest.
  static DashManifest? parse(String text) {
    try {
      final xml = XmlDocument.parse(text.replaceFirst('\ufeff', ''));
      return xml.rootElement.localName == 'MPD' ? DashManifest._(xml) : null;
    } on XmlException {
      return null;
    }
  }

  /// At least one track is encrypted.
  bool get protected =>
      _xml.descendantElements.any((e) => e.localName == 'ContentProtection');

  /// Where to ask for the manifest again, if it came from [base].
  Uri again(Uri base) {
    final text = _children(_xml.rootElement, 'Location').firstOrNull?.innerText;
    return (text == null ? null : _http(text, base)) ?? base;
  }

  /// The manifest with every address passing through the server.
  ///
  /// [link] gives the new address of a file or of a template; `nested` = it
  /// starts from the address of another file, not from the manifest's.
  /// The player asks for a live manifest again at the address it knows: with a
  /// `Location` some resolve the segments from there, others do not. [now] is the
  /// time by the source's clock: the browser's may be wrong, and the live
  /// stream's segments are computed from there.
  String rewrite(
    Uri base, {
    required String Function(DashTemplate target, {bool nested}) link,
    required DateTime now,
  }) {
    final xml = _xml.copy();
    final mpd = xml.rootElement;
    final live = mpd.getAttribute('type') == 'dynamic';
    final top = _base(mpd, base);
    for (final period in _children(mpd, 'Period').toList()) {
      final inPeriod = _base(period, top);
      for (final set in _children(period, 'AdaptationSet').toList()) {
        final inSet = _base(set, inPeriod);
        for (final r in _children(set, 'Representation').toList()) {
          _representation(r, [set, period], _base(r, inSet), link);
        }
      }
    }
    // What is left above is either already copied below or would send the
    // player straight to the source.
    for (final e in mpd.descendantElements.toList()) {
      final above = e.parentElement?.localName != 'Representation';
      switch (e.localName) {
        case 'Location' ||
            'PatchLocation' ||
            'ContentSteering' ||
            'UTCTiming' ||
            'Metrics':
          e.remove();
        case 'BaseURL' when above:
          e.remove();
        case 'SegmentList' || 'SegmentBase' when above:
          e.remove();
        case 'SegmentTemplate' when above:
          for (final name in _templateUrls) {
            e.removeAttribute(name);
          }
      }
      e.attributes.removeWhere((a) => a.name.prefix == 'xlink');
    }
    if (live) {
      mpd.children.add(
        _make(mpd, 'UTCTiming')
          ..setAttribute('schemeIdUri', 'urn:mpeg:dash:utc:direct:2014')
          ..setAttribute('value', now.toUtc().toIso8601String()),
      );
    }
    return xml.toXmlString();
  }

  static const _templateUrls = [
    'media',
    'initialization',
    'index',
    'bitstreamSwitching',
  ];
  static const _kinds = ['SegmentBase', 'SegmentList', 'SegmentTemplate'];

  /// Writes inside [r] everything it inherits from [above] that has an address:
  /// the same template leads to different places depending on the `BaseURL`.
  static void _representation(
    XmlElement r,
    List<XmlElement> above,
    Uri base,
    String Function(DashTemplate target, {bool nested}) link,
  ) {
    final id = r.getAttribute('id') ?? '';
    final bandwidth = r.getAttribute('bandwidth') ?? '0';
    String? map(String text, {bool nested = false}) {
      final t = DashTemplate.parse(text, base, id: id, bandwidth: bandwidth);
      return t == null ? null : link(t, nested: nested);
    }

    for (final b in _children(r, 'BaseURL').toList()) {
      b.remove();
    }
    XmlElement? own(String kind) => _children(r, kind).firstOrNull;
    final kind =
        _kinds.where((k) => own(k) != null).firstOrNull ??
        _kinds
            .where((k) => above.any((e) => _children(e, k).isNotEmpty))
            .firstOrNull;
    final levels = [
      for (final e in above) ?_children(e, kind ?? '').firstOrNull,
    ];
    if (kind == 'SegmentTemplate') {
      var t = own(kind!);
      if (t == null) r.children.add(t = _make(r, kind));
      for (final name in _templateUrls) {
        final text =
            t.getAttribute(name) ??
            levels.map((e) => e.getAttribute(name)).nonNulls.firstOrNull;
        t.setAttribute(name, text == null ? null : map(text));
      }
      return;
    }
    // Neither templates nor lists: the track is a single file.
    final single = kind != 'SegmentList';
    if (single) {
      final file = link(DashTemplate._(base, const {}));
      r.children.insert(0, _make(r, 'BaseURL')..children.add(XmlText(file)));
    }
    if (kind == null) return;
    var e = own(kind);
    if (e == null) r.children.add(e = _make(r, kind));
    for (final level in levels) {
      for (final a in level.attributes) {
        if (e.getAttribute(a.name.qualified) == null) {
          e.setAttribute(a.name.qualified, a.value);
        }
      }
      final has = {for (final c in e.childElements) c.localName};
      for (final c in level.childElements) {
        if (!has.contains(c.localName)) e.children.add(c.copy());
      }
    }
    for (final c in e.childElements) {
      if (c.localName == 'SegmentURL') {
        c
          ..setAttribute('media', map(c.getAttribute('media') ?? ''))
          ..setAttribute('index', switch (c.getAttribute('index')) {
            final i? => map(i),
            _ => null,
          });
      } else if (c.getAttribute('sourceURL') case final s?) {
        c.setAttribute('sourceURL', map(s, nested: single));
      } else if (!single && c.localName == 'Initialization') {
        c.setAttribute('sourceURL', map(''));
      }
    }
  }

  static Iterable<XmlElement> _children(XmlElement e, String name) =>
      e.childElements.where((c) => c.localName == name);

  /// Only the first `BaseURL`: the others are copies of the same files.
  static Uri _base(XmlElement e, Uri from) {
    final text = _children(e, 'BaseURL').firstOrNull?.innerText;
    return (text == null ? null : _http(text, from)) ?? from;
  }

  static XmlElement _make(XmlElement like, String name) =>
      XmlElement(XmlName.parts(name, prefix: like.name.prefix));
}
