// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';
import 'package:storage_core/storage_core.dart';

import 'tv_scope.dart';

/// Link di un canale, anche senza avviarlo: quello scritto nella playlist e, a
/// richiesta, quello a cui porta. Utente, password e token restano coperti
/// finché non si chiede di vederli. Di un canale protetto si mostra solo
/// l'indirizzo, mai chiavi o licenze.
Future<void> showChannelLink(
  BuildContext context,
  ChannelNode channel, {
  ChannelVariant? variant,
  String? resolved,
}) => showDialog<void>(
  context: context,
  builder: (_) => _ChannelLinkDialog(
    channel: channel,
    variant: variant ?? channel.primary,
    resolved: resolved,
  ),
);

/// Dove porta [url] dopo i rinvii. Si aprono i collegamenti senza scaricare il
/// flusso, dalla strada (VPN o no) del canale.
Future<String> followLink(
  String url, {
  Map<String, String> headers = const {},
  List<String> route = const [],
}) => NetworkOptions.via(route, () async {
  final client = NetworkOptions.client(timeout: const Duration(seconds: 10));
  try {
    var at = Uri.parse(url);
    for (var i = 0; i < 8; i++) {
      final req = await client.getUrl(at);
      req.followRedirects = false;
      // I segreti della playlist non vanno a un altro sito.
      final same = at.host == Uri.parse(url).host;
      for (final MapEntry(:key, :value) in headers.entries) {
        final secret = const {
          'authorization',
          'cookie',
        }.contains(key.toLowerCase());
        if (same || !secret) req.headers.set(key, value);
      }
      final res = await req.close().timeout(const Duration(seconds: 15));
      final to = res.headers.value('location');
      if (!res.isRedirect || to == null) return '$at';
      at = at.resolve(to);
    }
    return '$at';
  } finally {
    client.close(force: true);
  }
});

class _ChannelLinkDialog extends StatefulWidget {
  const _ChannelLinkDialog({
    required this.channel,
    required this.variant,
    required this.resolved,
  });

  final ChannelNode channel;
  final ChannelVariant variant;
  final String? resolved;

  @override
  State<_ChannelLinkDialog> createState() => _ChannelLinkDialogState();
}

class _ChannelLinkDialogState extends State<_ChannelLinkDialog> {
  late ChannelVariant _variant = widget.variant;
  late String? _final = widget.resolved;
  bool _all = false;
  bool _busy = false;
  String? _note;

  String get _url => _variant.entry.streamUrl;

  void _choose(ChannelVariant v) => setState(() {
    _variant = v;
    _final = identical(v, widget.variant) ? widget.resolved : null;
    _note = null;
  });

  Future<void> _follow() async {
    final v = _variant;
    setState(() {
      _busy = true;
      _note = null;
    });
    String? to, note;
    try {
      to = await followLink(_url, headers: v.streamHeaders, route: v.route);
      if (to == '${Uri.parse(_url)}') {
        to = null;
        note = 'Non rimanda altrove: l\'indirizzo è questo.';
      }
    } on Object {
      note = 'Il sito non risponde.';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!identical(v, _variant)) return;
      _final = to;
      _note = note;
    });
  }

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(
      () => _note = coverLink(text) == text
          ? 'Link copiato.'
          : 'Link copiato intero: contiene la password o il token.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final tv = TvScope.of(context);
    final t = Theme.of(context).textTheme;
    final links = [
      ('Link nella playlist', _url),
      if (_final case final to?) ('Porta a', to),
    ];
    final secret = links.any((l) => coverLink(l.$2) != l.$2);
    final open = _all || !secret;
    final web = Uri.tryParse(_url)?.isScheme('http') ?? false;
    final webSafe = Uri.tryParse(_url)?.isScheme('https') ?? false;
    final all = widget.channel.variants;
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (all.length > 1 && !tv)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: DropdownButton<ChannelVariant>(
              key: const Key('link-variant'),
              isExpanded: true,
              value: _variant,
              onChanged: (v) => v == null ? null : _choose(v),
              items: [
                for (final (i, v) in all.indexed)
                  DropdownMenuItem(
                    value: v,
                    child: Text(
                      '${i + 1}. ${v.label} (${v.source.name})',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
            ),
          ),
        if (all.length > 1 && tv)
          Text(
            'Versione ${all.indexOf(_variant) + 1} di ${all.length}: '
            '${_variant.label} (${_variant.source.name})',
          ),
        for (final (label, url) in links) ...[
          Text(label, style: t.labelLarge),
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 12),
            // Sulla TV il testo non si seleziona: prenderebbe il focus.
            child: tv
                ? Text(open ? url : coverLink(url))
                : SelectableText(open ? url : coverLink(url)),
          ),
        ],
        if (!open)
          const Text('I dati d\'accesso riconosciuti sono coperti.')
        else if (secret)
          const Text(
            'Contiene la password o il token: non darlo a chi non conosci.',
          ),
        if (_variant.drm != null)
          const Text('Canale protetto: qui c\'è solo l\'indirizzo.'),
        if (_note case final note?)
          Semantics(liveRegion: true, child: Text(note)),
      ],
    );
    return AlertDialog(
      title: Text('Link di ${widget.channel.name}'),
      scrollable: true,
      content: SizedBox(
        width: tv ? 640 : 460,
        child: tv && open
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: text),
                  const SizedBox(width: 20),
                  LinkCode(_url),
                ],
              )
            : text,
      ),
      actions: [
        if (secret)
          TextButton(
            key: const Key('link-reveal'),
            autofocus: tv,
            onPressed: () => setState(() => _all = !_all),
            child: Text(_all ? 'Copri' : 'Mostra tutto'),
          ),
        if (tv && all.length > 1)
          TextButton(
            onPressed: () =>
                _choose(all[(all.indexOf(_variant) + 1) % all.length]),
            child: const Text('Versione dopo'),
          ),
        if ((web || webSafe) && _final == null)
          Tooltip(
            message: 'Segue i rinvii aprendo per un attimo il collegamento',
            child: TextButton(
              key: const Key('link-follow'),
              onPressed: _busy ? null : _follow,
              child: Text(_busy ? 'Cerco…' : 'Dove porta?'),
            ),
          ),
        if (!tv)
          TextButton(
            key: const Key('link-copy'),
            onPressed: () => _copy(_url),
            child: const Text('Copia'),
          ),
        if (!tv && _final != null)
          TextButton(
            onPressed: () => _copy(_final!),
            child: const Text('Copia quello finale'),
          ),
        TextButton(
          autofocus: tv && !secret,
          onPressed: () => Navigator.pop(context),
          child: const Text('Chiudi'),
        ),
      ],
    );
  }
}

/// Codice QR di [text], disegnato qui: il link non va a nessun servizio.
class LinkCode extends StatelessWidget {
  const LinkCode(this.text, {super.key, this.size = 200});

  final String text;
  final double size;

  @override
  Widget build(BuildContext context) {
    final QrImage image;
    try {
      image = QrImage(
        QrCode(
          payload: QrPayload.fromString(text),
          errorCorrectLevel: QrErrorCorrectLevel.low,
        ),
      );
    } on Object {
      return const SizedBox.shrink(); // troppo lungo per un codice
    }
    return Semantics(
      label: 'Codice QR del link',
      image: true,
      child: CustomPaint(size: Size.square(size), painter: _CodePainter(image)),
    );
  }
}

class _CodePainter extends CustomPainter {
  const _CodePainter(this.image);

  final QrImage image;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    // Quattro quadrati di bordo bianco, come vuole la norma.
    final n = image.moduleCount, side = size.width / (n + 8);
    final dark = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        if (!image.isDark(y, x)) continue;
        canvas.drawRect(
          Rect.fromLTWH((x + 4) * side, (y + 4) * side, side, side),
          dark,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_CodePainter old) => old.image != image;
}
