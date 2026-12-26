// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../playback.dart';
import 'settings_entries.dart';

/// Larghezza delle impostazioni quando stanno accanto al canale in visione;
/// `null` se occupano tutta la finestra (è stretta o non si guarda niente).
double? settingsPanelWidth(double window, PlaybackController playback) =>
    window < 1100 || playback.channel == null
    ? null
    : (window * 0.55).clamp(700, 860);

/// Apre le impostazioni, volendo già sulla sezione [section]. A sinistra le
/// sezioni e la ricerca, a destra le voci; nelle finestre strette prima le une
/// poi le altre. Se c'è posto, il canale continua a vedersi di fianco.
Future<void> showSettings(
  BuildContext context,
  SettingsScope scope, {
  required PlaybackController playback,
  SettingsSection? section,
}) => Navigator.of(context).push(
  PageRouteBuilder<void>(
    opaque: false,
    barrierDismissible: true,
    barrierLabel: 'Chiudi le impostazioni',
    transitionDuration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 150),
    transitionsBuilder: (_, animation, _, child) =>
        FadeTransition(opacity: animation, child: child),
    pageBuilder: (_, _, _) => ListenableBuilder(
      listenable: Listenable.merge([scope.changes, playback]),
      builder: (context, _) {
        final width = MediaQuery.sizeOf(context).width;
        return Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: settingsPanelWidth(width, playback) ?? width,
            // I messaggi restano qui, senza doppioni nella pagina sotto.
            child: ScaffoldMessenger(
              child: SettingsPage(scope: scope, initial: section),
            ),
          ),
        );
      },
    ),
  ),
);

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.scope, this.initial});

  final SettingsScope scope;
  final SettingsSection? initial;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late SettingsSection? _section = widget.initial;

  /// Voce trovata con la ricerca, da mettere in evidenza.
  String? _found;
  final _foundKey = GlobalKey();
  final _foundFocus = FocusNode(
    debugLabel: 'voce trovata',
    canRequestFocus: false,
    skipTraversal: true,
  );

  final _query = TextEditingController();
  final _search = FocusNode(debugLabel: 'Cerca nelle impostazioni');

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(_closedMenuEsc);
  }

  /// Un menù a tendina si tiene Esc anche da chiuso: allora vale per la
  /// pagina.
  KeyEventResult _closedMenuEsc(KeyEvent e) {
    final focused = FocusManager.instance.primaryFocus?.context;
    if (e is! KeyDownEvent ||
        e.logicalKey != LogicalKeyboardKey.escape ||
        focused == null ||
        MenuController.maybeIsOpenOf(focused) != false ||
        !(ModalRoute.of(context)?.isCurrent ?? false)) {
      return KeyEventResult.ignored;
    }
    Navigator.maybePop(context);
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_closedMenuEsc);
    _foundFocus.dispose();
    _query.dispose();
    _search.dispose();
    super.dispose();
  }

  void _open(SettingsSection section, [String? entry]) {
    setState(() {
      _section = section;
      _found = entry;
    });
    if (entry == null) return;
    // Alla voce ci si arriva anche con la tastiera e gli screen reader.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _foundKey.currentContext;
      if (target == null) return;
      Scrollable.ensureVisible(target, alignment: 0.2);
      _foundFocus.traversalDescendants.firstOrNull?.requestFocus();
    });
  }

  /// Un passo indietro: la ricerca, poi la sezione, poi la pagina.
  void _back(bool wide) {
    if (_query.text.isNotEmpty) {
      setState(_query.clear);
    } else if (!wide && _section != null) {
      setState(() => _section = null);
    } else {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide = box.maxWidth >= 640;
      final entries = settingsEntries(widget.scope);
      final sections = [
        for (final s in SettingsSection.values)
          if (entries.any((e) => e.section == s)) s,
      ];
      // La sezione chiesta può non esserci: su questo dispositivo manca.
      final section = sections.contains(_section)
          ? _section
          : wide
          ? sections.first
          : null;
      final inSection = !wide && section != null;
      final nav = _nav(entries, sections, wide ? section : null);
      return PopScope(
        canPop: _query.text.isEmpty && !inSection,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _back(wide);
        },
        child: CallbackShortcuts(
          bindings: {
            // Lo Scaffold tiene Esc per il suo cassetto: qui si chiede.
            const SingleActivator(LogicalKeyboardKey.escape): () =>
                Navigator.maybePop(context),
            for (final mac in [false, true])
              SingleActivator(
                LogicalKeyboardKey.keyF,
                control: !mac,
                meta: mac,
              ): () {
                if (inSection) setState(() => _section = null);
                WidgetsBinding.instance.addPostFrameCallback(
                  (_) => _search.requestFocus(),
                );
              },
          },
          child: Scaffold(
            key: const Key('settings-page'),
            appBar: AppBar(
              automaticallyImplyLeading: false,
              leading: inSection
                  ? IconButton(
                      tooltip: 'Tutte le sezioni',
                      onPressed: () => setState(() => _section = null),
                      icon: const Icon(Icons.arrow_back),
                    )
                  : IconButton(
                      tooltip: 'Chiudi',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
              title: Text(inSection ? section.label : 'Impostazioni'),
            ),
            body: wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(width: 270, child: nav),
                      const VerticalDivider(width: 1),
                      Expanded(child: _content(entries, section!, true)),
                    ],
                  )
                : inSection
                ? _content(entries, section, false)
                : nav,
          ),
        ),
      );
    },
  );

  Widget _nav(
    List<SettingEntry> entries,
    List<SettingsSection> sections,
    SettingsSection? selected,
  ) {
    final query = _query.text.trim();
    final results = query.isEmpty
        ? const <SettingEntry>[]
        : [
            // Prima quelle che lo dicono nel nome.
            for (final byName in [true, false])
              for (final e in entries)
                if (e.matches(query) && e.named(query) == byName) e,
          ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                  _search.focusInDirection(TraversalDirection.down),
            },
            child: TextField(
              key: const Key('settings-search'),
              controller: _query,
              focusNode: _search,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) {
                if (results.firstOrNull case final e?) {
                  _open(e.section, e.title);
                }
              },
              decoration: InputDecoration(
                labelText: 'Cerca',
                isDense: true,
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _query.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Cancella la ricerca',
                        onPressed: () => setState(_query.clear),
                        icon: const Icon(Icons.clear),
                      ),
              ),
            ),
          ),
        ),
        Expanded(
          // Tutte costruite subito: ci si arriva anche con le frecce.
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (query.isEmpty)
                  for (final (i, s) in sections.indexed)
                    ListTile(
                      key: Key('settings-section-${s.name}'),
                      autofocus: selected == null ? i == 0 : s == selected,
                      // Accanto alle voci serve vederle tutte insieme.
                      visualDensity: selected == null
                          ? null
                          : VisualDensity.compact,
                      titleTextStyle: selected == null
                          ? null
                          : Theme.of(context).textTheme.bodyMedium,
                      selected: s == selected,
                      leading: Icon(s.icon),
                      title: Text(s.label),
                      onTap: () => _open(s),
                    )
                else ...[
                  for (final e in results)
                    ListTile(
                      title: Text(e.title),
                      subtitle: Text(e.section.label),
                      onTap: () => _open(e.section, e.title),
                    ),
                  if (results.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Semantics(
                        liveRegion: true,
                        child: Text('Nessuna impostazione per "$query"'),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _content(
    List<SettingEntry> entries,
    SettingsSection section,
    bool title,
  ) {
    final t = Theme.of(context);
    final mine = [
      for (final e in entries)
        if (e.section == section) e,
    ];
    final user = widget.scope.settings.user.name;
    final allShared = mine.every((e) => e.shared);
    return SingleChildScrollView(
      key: ValueKey(section),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                // Allineato alle voci, che hanno posto per il bordo.
                padding: const EdgeInsets.fromLTRB(9, 0, 9, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (title)
                      Semantics(
                        header: true,
                        child: Text(
                          section.label,
                          style: t.textTheme.titleLarge,
                        ),
                      ),
                    Text(
                      allShared
                          ? 'Uguale per ogni utente'
                          : 'Preferenze di $user',
                      style: t.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              for (final e in mine) _entry(e, note: e.shared && !allShared),
            ],
          ),
        ),
      ),
    );
  }

  Widget _entry(SettingEntry e, {required bool note}) {
    final t = Theme.of(context);
    final found = e.title == _found;
    return Container(
      key: found ? _foundKey : ValueKey(e.title),
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: found ? t.colorScheme.primary : Colors.transparent,
        ),
      ),
      // Le voci dell'elenco colorano il Material più vicino.
      child: Material(
        type: MaterialType.transparency,
        child: Focus(
          focusNode: found ? _foundFocus : null,
          canRequestFocus: false,
          skipTraversal: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (e.heading)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Semantics(
                    header: true,
                    child: Text(e.title, style: t.textTheme.titleSmall),
                  ),
                ),
              e.build(context),
              if (note)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Uguale per ogni utente',
                    style: t.textTheme.bodySmall,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
