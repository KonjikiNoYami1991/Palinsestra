// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:backend_core/backend_core.dart' show ProgrammeQuery;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stream_core/stream_core.dart';

import '../library_controller.dart';
import 'guide_page.dart' show formatDay, formatSpan;

/// Cerca una trasmissione in tutta la guida, su tutti i canali, da adesso ai
/// prossimi 7 giorni.
class GuideSearchPage extends StatefulWidget {
  const GuideSearchPage({
    super.key,
    required this.library,
    required this.index,
    required this.onProgramme,
    this.clock = DateTime.now,
  });

  final LibraryController library;
  final ChannelIndex Function() index;

  /// Apre la scheda del programma; `true` se si è scelto di guardare.
  final Future<bool> Function(FoundProgramme) onProgramme;
  final DateTime Function() clock;

  @override
  State<GuideSearchPage> createState() => _GuideSearchPageState();
}

class _GuideSearchPageState extends State<GuideSearchPage> {
  final _text = TextEditingController();
  Timer? _wait;
  int _seq = 0;
  bool _everywhere = false;
  List<FoundProgramme>? _found;

  @override
  void dispose() {
    _wait?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _changed() {
    _wait?.cancel();
    _wait = Timer(const Duration(milliseconds: 400), _search);
  }

  Future<void> _search() async {
    final seq = ++_seq;
    final query = ProgrammeQuery(_text.text, everywhere: _everywhere);
    if (_text.text.trim().length < 2 || query.isEmpty) {
      setState(() => _found = null);
      return;
    }
    final now = widget.clock();
    final found = await findProgrammes(
      widget.library.backend,
      widget.index(),
      query,
      from: now,
      to: now.add(const Duration(days: 7)),
    );
    if (!mounted || seq != _seq) return;
    setState(
      () => _found = [
        for (final f in found)
          if (!widget.library.isHidden(f.channel.node)) f,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final found = _found;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(),
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Cerca nella guida')),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: TextField(
                key: const Key('guide-search'),
                controller: _text,
                autofocus: true,
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(
                  labelText: 'Titolo della trasmissione',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (_) => _changed(),
                onSubmitted: (_) {
                  _wait?.cancel();
                  unawaited(_search());
                },
              ),
            ),
            CheckboxListTile(
              title: const Text('Cerca anche in sottotitolo e trama'),
              value: _everywhere,
              onChanged: (v) {
                setState(() => _everywhere = v!);
                unawaited(_search());
              },
            ),
            const Divider(height: 1),
            Expanded(
              child: found == null || found.isEmpty
                  ? Center(
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          found == null
                              ? 'Scrivi almeno due lettere'
                              : 'Nessuna trasmissione nei prossimi 7 giorni',
                        ),
                      ),
                    )
                  : ListView.builder(
                      itemCount: found.length,
                      itemBuilder: (context, i) {
                        final f = found[i];
                        final sub = f.programme.subTitles.firstOrNull?.value;
                        return ListTile(
                          title: Text(
                            [
                              f.programme.title,
                              if (sub != null && sub.isNotEmpty) sub,
                            ].join(' · '),
                          ),
                          subtitle: Text(
                            '${formatDay(f.start)}, '
                            '${formatSpan(f.start, f.stop)} · '
                            '${f.channel.node.name}',
                          ),
                          onTap: () async {
                            final watching = await widget.onProgramme(f);
                            if (watching && context.mounted) {
                              Navigator.of(context).pop(true);
                            }
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
