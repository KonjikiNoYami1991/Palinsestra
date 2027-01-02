// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:backend_core/backend_core.dart' show ProgrammeQuery;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stream_core/stream_core.dart';
import 'package:storage_core/language.dart';

import '../library_controller.dart';
import 'guide_page.dart' show formatDay, formatSpan;
import 'page_scaffold.dart';

/// Searches for a programme in the whole guide, on all channels, from now to
/// the next 7 days.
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

  /// Opens the programme's card. If watching was chosen: what to do once this
  /// page is closed.
  final Future<VoidCallback?> Function(FoundProgramme) onProgramme;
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
  bool _searching = false;
  bool _failed = false;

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
      setState(() {
        _found = null;
        _searching = _failed = false;
      });
      return;
    }
    setState(() {
      _searching = true;
      _failed = false;
    });
    final now = widget.clock();
    List<FoundProgramme>? found;
    try {
      found = await findProgrammes(
        widget.library.backend,
        widget.index(),
        query,
        from: now,
        to: now.add(const Duration(days: 7)),
      );
    } on Object catch (e) {
      debugPrint('$e');
    }
    if (!mounted || seq != _seq) return;
    setState(() {
      _searching = false;
      _failed = found == null;
      _found = found == null
          ? null
          : [
              for (final f in found)
                if (!widget.library.isHidden(f.channel.node)) f,
            ];
    });
  }

  String _said() {
    if (_found != null) {
      return tr(
        'No programmes in the next 7 days',
        'Nessuna trasmissione nei prossimi 7 giorni',
      );
    }
    if (_searching) return tr('Searching…', 'Cerco…');
    if (_failed) {
      return tr('Search failed: try again', 'Ricerca non riuscita: riprova');
    }
    return tr('Type at least two letters', 'Scrivi almeno due lettere');
  }

  @override
  Widget build(BuildContext context) {
    final found = _found;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(),
      },
      child: PageScaffold(
        appBar: AppBar(
          title: Text(tr('Search the guide', 'Cerca nella guida')),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: TextField(
                key: const Key('guide-search'),
                controller: _text,
                autofocus: true,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  labelText: tr(
                    'Title of the programme',
                    'Titolo della trasmissione',
                  ),
                  prefixIcon: const Icon(Icons.search),
                ),
                onChanged: (_) => _changed(),
                onSubmitted: (_) {
                  _wait?.cancel();
                  unawaited(_search());
                },
              ),
            ),
            CheckboxListTile(
              title: Text(
                tr(
                  'Search subtitle and plot too',
                  'Cerca anche in sottotitolo e trama',
                ),
              ),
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
                      child: Semantics(liveRegion: true, child: Text(_said())),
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
                            final watch = await widget.onProgramme(f);
                            if (watch != null && context.mounted) {
                              Navigator.of(context).pop(watch);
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
