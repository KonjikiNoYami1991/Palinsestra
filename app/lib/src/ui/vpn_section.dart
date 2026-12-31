// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';

import '../folders.dart';
import '../library_controller.dart';
import '../vpn.dart';
import 'pick_file.dart';

/// State of a VPN in one line.
String vpnProfileText(VpnController vpn, VpnProfile p) {
  final meanwhile = p.block
      ? 'ciò che ci deve passare resta fermo'
      : 'intanto si usa la rete normale';
  final problem = vpn.problemOf(p.id);
  final why = problem == null || problem.isEmpty
      ? null
      : problem[0].toUpperCase() + problem.substring(1);
  return switch (vpn.stateOf(p.id)) {
    VpnState.off when !vpn.enabled => 'Spenta',
    VpnState.off => 'Non ci passa ancora nulla',
    VpnState.idle => 'Pronta: si collega da sola quando serve',
    VpnState.connecting => why == null ? 'Si collega…' : '$why: $meanwhile',
    VpnState.up => 'Collegata',
    VpnState.down => '${why ?? 'Il server non risponde'}: $meanwhile',
    VpnState.failed => '${why ?? 'Non funziona'}: $meanwhile',
  };
}

/// State of all the VPNs in one line: the one in worst shape.
String vpnStatusText(VpnController vpn) {
  if (vpn.problem case final problem?) return problem;
  if (!vpn.enabled) return 'spenta, si usa la rete normale';
  return switch (vpn.worst) {
    final p? => '${p.name}. ${vpnProfileText(vpn, p)}',
    _ => 'non ci passa ancora nulla',
  };
}

IconData vpnIcon(VpnState state) => switch (state) {
  VpnState.off => Icons.shield_outlined,
  VpnState.idle => Icons.shield,
  VpnState.up => Icons.verified_user,
  VpnState.connecting => Icons.sync_lock,
  VpnState.down || VpnState.failed => Icons.gpp_bad_outlined,
};

bool _isBad(VpnState s) => s == VpnState.down || s == VpnState.failed;

/// Which way a channel, group or playlist goes: [route] are its targets
/// (`ChannelVariant.route`), the first being the one the rule is given to.
Future<void> showVpnChoice(
  BuildContext context,
  VpnController vpn, {
  required String label,
  required List<String> route,
}) async {
  final target = route.first;
  final rule = vpn.rule(target);
  final inherited = vpn.profileOf(route.skip(1).toList());
  const auto = '-', direct = '';
  final picked = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Da dove passa "$label"'),
      scrollable: true,
      content: RadioGroup<String>(
        groupValue: rule == null ? auto : rule.vpn ?? direct,
        onChanged: (v) => Navigator.pop(context, v),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RadioListTile(
              key: const Key('vpn-choice-auto'),
              value: auto,
              autofocus: true,
              title: const Text('Automatico'),
              subtitle: Text(
                'Come ciò che lo contiene: '
                '${inherited?.name ?? 'rete normale'}',
              ),
            ),
            for (final p in vpn.profiles)
              RadioListTile(
                key: Key('vpn-choice-${p.name}'),
                value: p.id,
                title: Text('Sempre da ${p.name}'),
                subtitle: const Text('Si collega e si scollega da sola'),
              ),
            const RadioListTile(
              key: Key('vpn-choice-direct'),
              value: direct,
              title: Text('Sempre dalla rete normale'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annulla'),
        ),
      ],
    ),
  );
  if (picked == null) return;
  if (picked == auto) return vpn.clearRule(target);
  await vpn.setRule(
    VpnRule(
      target: target,
      label: label,
      vpn: picked == direct ? null : picked,
    ),
  );
}

/// Import of the configurations and choice of what goes through them.
class VpnSection extends StatefulWidget {
  const VpnSection({
    super.key,
    required this.vpn,
    this.library,
    this.pick = _pickConfig,
  });

  final VpnController vpn;

  /// Playlists, groups and channels to choose from.
  final LibraryController? library;

  /// File choice (replaceable in tests).
  final Future<String?> Function() pick;

  static Future<String?> _pickConfig() =>
      pickFile('Configurazione OpenVPN o WireGuard', const ['ovpn', 'conf']);

  @override
  State<VpnSection> createState() => _VpnSectionState();
}

class _VpnSectionState extends State<VpnSection> {
  bool _busy = false;
  String? _message;

  /// Result of the last test, by configuration.
  final _tests = <String, String>{};

  VpnController get vpn => widget.vpn;

  /// A VPN's file from a link, if [text] is one: nobody pastes a whole file on
  /// a TV.
  static Future<String?> _download(String text) async {
    final url = Uri.tryParse(text);
    if (url == null || !(url.isScheme('http') || url.isScheme('https'))) {
      return null;
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final res = await (await client.getUrl(url)).close();
      if (res.statusCode != HttpStatus.ok) {
        throw VpnException(
          'Il link risponde con un errore (${res.statusCode})',
        );
      }
      final bytes = <int>[];
      await for (final part in res.timeout(const Duration(seconds: 20))) {
        bytes.addAll(part);
        if (bytes.length > 200000) {
          throw const VpnException('Non è un file di configurazione VPN');
        }
      }
      final config = utf8.decode(bytes, allowMalformed: true);
      if (config.trimLeft().startsWith(
        RegExp(r'<!|<html', caseSensitive: false),
      )) {
        throw const VpnException(
          'A questo indirizzo c\'è una pagina, non il file della VPN',
        );
      }
      return config;
    } on VpnException {
      rethrow;
    } on Exception {
      throw const VpnException('Il link della VPN non risponde');
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _add(String name, String config) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    String? message;
    try {
      VpnProfile p;
      try {
        config = await _download(config.trim()) ?? config;
        p = await vpn.add(name, config);
      } on VpnLoginNeeded {
        if (!mounted) return;
        final login = await showDialog<(String, String)>(
          context: context,
          builder: (_) => _LoginDialog(name: name),
        );
        if (login == null) {
          if (mounted) setState(() => _busy = false);
          return;
        }
        p = await vpn.add(name, config, username: login.$1, password: login.$2);
      }
      message = p.full
          ? '"${p.name}" aggiunta: scegli che cosa ci passa. Se il file ti è '
                'rimasto nei Download puoi cancellarlo, contiene le chiavi'
          : '"${p.name}" porta solo alcune reti: i canali che stanno altrove '
                'da qui non si aprono';
    } on VpnException catch (e) {
      message = e.message;
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _message = message;
      });
    }
  }

  Future<void> _import() async {
    final String? path;
    try {
      path = await widget.pick();
    } on Object {
      // Many TVs, and Fire TVs, have no window to choose files.
      if (mounted) {
        setState(
          () => _message =
              'Questo dispositivo non fa scegliere i file: aprilo dal telefono '
              'o dal computer, con Impostazioni › Altri dispositivi',
        );
      }
      return;
    }
    if (path == null) return;
    final String text;
    try {
      // A configuration file is small: anything else was picked by mistake.
      if (await File(path).length() > 256 * 1024) throw const FormatException();
      text = await File(path).readAsString();
    } on Object {
      if (mounted) {
        setState(() => _message = 'Non è un file di configurazione VPN');
      }
      return;
    } finally {
      // There [path] is a copy made for us: it contains the keys, it must not
      // stay.
      if (AppFolders.mobile) {
        try {
          File(path).deleteSync();
        } on FileSystemException {
          // Already removed.
        }
      }
    }
    final file = path.split(RegExp(r'[/\\]')).last;
    await _add(
      file.replaceFirst(RegExp(r'\.(conf|ovpn)$', caseSensitive: false), ''),
      text,
    );
  }

  Future<void> _paste() async {
    final entered = await showDialog<(String, String)>(
      context: context,
      builder: (_) => const _PasteDialog(),
    );
    if (entered case (final name, final config)) await _add(name, config);
  }

  Future<void> _login(VpnProfile p) async {
    final login = await showDialog<(String, String)>(
      context: context,
      builder: (_) => _LoginDialog(name: p.name),
    );
    if (login case (final user, final password)) {
      await vpn.setLogin(p.id, user, password);
    }
  }

  Future<void> _test(VpnProfile p) async {
    setState(() => _tests[p.id] = 'Mi collego…');
    final problem = await vpn.test(p.id);
    if (mounted) {
      setState(() => _tests[p.id] = problem ?? 'Funziona ✓');
    }
  }

  Future<void> _remove(VpnProfile p) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Togliere "${p.name}"?'),
        content: Text(
          '${vpn.inUse(p.id) ? 'Ciò che ci passa torna alla rete normale. ' : ''}'
          'Le chiavi vengono cancellate da questo dispositivo.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Togli'),
          ),
        ],
      ),
    );
    if (sure ?? false) await vpn.remove(p.id);
  }

  Future<void> _choose(String? id) async {
    final library = widget.library;
    if (library == null) return;
    final picked = await showDialog<(String, String)>(
      context: context,
      builder: (_) => _TargetDialog(
        library: library,
        title: id == null ? 'Sempre dalla rete normale' : 'Che cosa ci passa',
      ),
    );
    if (picked case (final target, final label)) {
      await vpn.setRule(VpnRule(target: target, label: label, vpn: id));
    }
  }

  Widget _rules(String? id, String title) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title),
      const SizedBox(height: 4),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final r in vpn.rules)
            if (r.vpn == id)
              InputChip(
                avatar: Icon(
                  r.auto != null ? Icons.auto_awesome : _iconOf(r.target),
                  size: 18,
                ),
                label: Text(r.label),
                tooltip: r.auto != null
                    ? 'Trovata da sola: da qui era bloccato'
                    : null,
                deleteButtonTooltipMessage: 'Togli ${r.label}',
                onDeleted: () => vpn.clearRule(r.target),
              ),
          if (widget.library != null)
            ActionChip(
              key: Key('vpn-choose-${vpn.profile(id)?.name ?? ''}'),
              avatar: const Icon(Icons.add, size: 18),
              label: const Text('Aggiungi…'),
              tooltip: 'Scegli una playlist, un gruppo o un canale',
              onPressed: () => _choose(id),
            ),
        ],
      ),
    ],
  );

  /// Turning it on is a conscious choice: first it says when it may be used.
  Future<void> _setAuto(BuildContext context, bool on) async {
    if (on) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Trova da sola la VPN giusta'),
          content: const Text(
            'Usala solo per i canali che hai il diritto di vedere anche da qui, '
            'per esempio con il tuo abbonamento mentre sei in viaggio.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Annulla'),
            ),
            FilledButton(
              key: const Key('vpn-auto-ok'),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Accendi'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    vpn.setAuto(on);
  }

  /// Needed to know which VPN to try a channel not available from here through.
  Widget _country(BuildContext context, VpnProfile p) =>
      PopupMenuButton<String>(
        key: Key('vpn-country-${p.name}'),
        tooltip: 'Paese di ${p.name}',
        initialValue: p.country,
        onSelected: (c) => vpn.setCountry(p.id, c),
        itemBuilder: (_) => [
          const PopupMenuItem(value: '', child: Text('Non lo so')),
          for (final c
              in knownCountries.toList()
                ..sort((a, b) => countryName(a).compareTo(countryName(b))))
            PopupMenuItem(value: c, child: Text(countryName(c))),
        ],
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                p.country.isEmpty
                    ? 'Paese: scegli'
                    : 'Paese: ${countryName(p.country)}',
              ),
              const Icon(Icons.arrow_drop_down),
            ],
          ),
        ),
      );

  static IconData _iconOf(String target) => switch (target[0]) {
    's' => Icons.playlist_play,
    'g' => Icons.folder_outlined,
    _ => Icons.live_tv,
  };

  Widget _card(BuildContext context, VpnProfile p) {
    final t = Theme.of(context);
    final state = vpn.stateOf(p.id);
    return Card(
      key: ValueKey('vpn-${p.id}'),
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  vpnIcon(state),
                  color: _isBad(state)
                      ? t.colorScheme.error
                      : state == VpnState.up
                      ? t.colorScheme.primary
                      : null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(p.name, style: t.textTheme.titleMedium),
                      Text(
                        [
                          p.kindName,
                          p.endpoint,
                          if (!p.full) 'solo alcune reti',
                        ].join(' · '),
                        style: t.textTheme.bodySmall,
                      ),
                      _country(context, p),
                    ],
                  ),
                ),
                if (p.login)
                  IconButton(
                    tooltip: 'Nome utente e password di ${p.name}',
                    icon: const Icon(Icons.key_outlined),
                    onPressed: () => _login(p),
                  ),
                IconButton(
                  tooltip: 'Togli ${p.name}',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _remove(p),
                ),
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      switch (_tests[p.id]) {
                        final test? => 'Prova: $test',
                        _ => vpnProfileText(vpn, p),
                      },
                      style: _isBad(state)
                          ? TextStyle(color: t.colorScheme.error)
                          : null,
                    ),
                  ),
                ),
                if (state == VpnState.failed)
                  TextButton(
                    onPressed: () {
                      setState(() => _tests.remove(p.id));
                      vpn.retry(p.id);
                    },
                    child: const Text('Riprova'),
                  )
                else
                  TextButton(
                    key: Key('vpn-test-${p.name}'),
                    onPressed: () => _test(p),
                    child: const Text('Prova'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            _rules(p.id, 'Ci passano sempre:'),
            CheckboxListTile(
              key: Key('vpn-all-${p.name}'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Anche tutto il resto di Palinsestra'),
              value: vpn.everything == p.id,
              onChanged: (on) => vpn.setEverything(on ?? false ? p.id : null),
            ),
            SwitchListTile(
              key: Key('vpn-block-${p.name}'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Se cade, blocca'),
              subtitle: Text(
                p.block
                    ? 'Senza VPN questi canali si fermano'
                    : 'Senza VPN si va avanti dalla rete normale',
              ),
              value: p.block,
              onChanged: (on) => vpn.setBlock(p.id, on),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: vpn,
    builder: (context, _) {
      final t = Theme.of(context);
      final empty = vpn.profiles.isEmpty;
      if (!vpn.available && empty) {
        return const Text(
          'Manca il componente della VPN: rilancia lo script '
          'd\'installazione dell\'app.',
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            empty
                ? 'Importa il file del tuo servizio VPN o del tuo router: '
                      '.ovpn (OpenVPN) o .conf (WireGuard). Poi scegli quali '
                      'playlist, gruppi o canali ci passano.'
                : 'La VPN si collega da sola quando apri qualcosa che ci '
                      'passa, e si scollega dopo tre minuti che non serve. '
                      'Gli altri programmi restano come sono.',
          ),
          if (!empty)
            SwitchListTile(
              key: const Key('vpn-switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Usa le VPN'),
              subtitle: vpn.enabled
                  ? null
                  : const Text('Spente: tutto va dalla rete normale'),
              value: vpn.enabled,
              onChanged: vpn.setEnabled,
            ),
          if (!empty)
            SwitchListTile(
              key: const Key('vpn-auto'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Trova da sola la VPN giusta'),
              subtitle: const Text(
                'Se un canale non è disponibile da qui, prova la VPN del suo '
                'Paese e, se funziona, se lo ricorda',
              ),
              value: vpn.auto,
              onChanged: vpn.enabled ? (on) => _setAuto(context, on) : null,
            ),
          if (vpn.problem case final problem?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                problem,
                style: TextStyle(color: t.colorScheme.error),
              ),
            ),
          for (final p in vpn.profiles) _card(context, p),
          if (vpn.everything != null || vpn.rules.any((r) => r.vpn == null))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: _rules(null, 'Sempre dalla rete normale:'),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                key: const Key('vpn-import'),
                onPressed: _busy ? null : _import,
                icon: const Icon(Icons.file_open_outlined),
                label: const Text('Importa file .ovpn o .conf…'),
              ),
              TextButton(
                key: const Key('vpn-paste'),
                onPressed: _busy ? null : _paste,
                child: const Text('Incolla il testo o un link…'),
              ),
            ],
          ),
          if (_message case final text?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Semantics(liveRegion: true, child: Text(text)),
            ),
          const SizedBox(height: 8),
          Text(
            'Vince la scelta più precisa: canale, poi gruppo, poi playlist. '
            'Chiavi e password stanno nel portachiavi del sistema, mai nei '
            'backup. La rete di casa resta diretta. Ciò che riceve o registra '
            'Palinsestra Server passa dalla rete del server.',
            style: t.textTheme.bodySmall,
          ),
        ],
      );
    },
  );
}

/// Choice of a playlist, group or channel: `(target, name)`.
class _TargetDialog extends StatefulWidget {
  const _TargetDialog({required this.library, required this.title});

  final String title;

  final LibraryController library;

  @override
  State<_TargetDialog> createState() => _TargetDialogState();
}

class _TargetDialogState extends State<_TargetDialog> {
  /// Beyond this one searches instead of scrolling.
  static const _max = 200;

  String _text = '';

  late final List<(String, String, IconData, String)> _all = _collect();

  List<(String, String, IconData, String)> _collect() {
    final library = widget.library;
    final out = <(String, String, IconData, String)>[
      for (final s in library.sources)
        (RouteTarget.source(s.id), s.name, Icons.playlist_play, 'Playlist'),
    ];
    final root = library.library?.root;
    if (root == null) return out;
    void groups(GroupNode g) {
      for (final child in g.groups) {
        if (child.unit == null) {
          if (RouteTarget.group(child) case final target?) {
            out.add((
              target,
              child.path.join(' › '),
              Icons.folder_outlined,
              'Gruppo, ${child.allChannels.length} canali',
            ));
          }
        }
        groups(child);
      }
    }

    groups(root);
    final seen = <ChannelKey>{};
    for (final c in root.allChannels) {
      if (!library.isHidden(c) && seen.add(c.key)) {
        out.add((
          RouteTarget.channel(c.key),
          c.name,
          Icons.live_tv,
          'Canale, ${c.primary.source.name}',
        ));
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final words = _text.toLowerCase().split(RegExp(r'\s+'));
    final found = _all
        .where((e) => words.every(e.$2.toLowerCase().contains))
        .take(_max + 1)
        .toList();
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 440,
        height: 460,
        child: Column(
          children: [
            TextField(
              key: const Key('vpn-target-search'),
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Cerca playlist, gruppo o canale',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => _text = v),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: found.isEmpty
                  ? const Center(child: Text('Non trovo nulla'))
                  : ListView.builder(
                      itemCount: found.length,
                      itemBuilder: (context, i) {
                        if (i == _max) {
                          return const ListTile(
                            dense: true,
                            title: Text('Ce ne sono altri: scrivi il nome'),
                          );
                        }
                        final (target, name, icon, about) = found[i];
                        return ListTile(
                          dense: true,
                          leading: Icon(icon),
                          title: Text(name),
                          subtitle: Text(about),
                          onTap: () => Navigator.pop(context, (target, name)),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annulla'),
        ),
      ],
    );
  }
}

class _LoginDialog extends StatefulWidget {
  const _LoginDialog({required this.name});

  final String name;

  @override
  State<_LoginDialog> createState() => _LoginDialogState();
}

class _LoginDialogState extends State<_LoginDialog> {
  final _user = TextEditingController();
  final _password = TextEditingController();
  bool _visible = false;

  @override
  void dispose() {
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  void _done() {
    if (_user.text.trim().isEmpty || _password.text.isEmpty) return;
    Navigator.pop(context, (_user.text.trim(), _password.text));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Accesso a "${widget.name}"'),
    scrollable: true,
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Spesso non sono l\'email e la password del sito: nella pagina del '
            'tuo servizio dedicata alla configurazione manuale cerca le '
            '"credenziali di servizio".',
          ),
          const SizedBox(height: 16),
          TextField(
            key: const Key('vpn-user'),
            controller: _user,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: 'Nome utente'),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('vpn-password'),
            controller: _password,
            obscureText: !_visible,
            autocorrect: false,
            enableSuggestions: false,
            onSubmitted: (_) => _done(),
            decoration: InputDecoration(
              labelText: 'Password',
              suffixIcon: IconButton(
                tooltip: _visible ? 'Nascondi' : 'Mostra',
                icon: Icon(_visible ? Icons.visibility_off : Icons.visibility),
                onPressed: () => setState(() => _visible = !_visible),
              ),
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annulla'),
      ),
      FilledButton(
        key: const Key('vpn-login-ok'),
        onPressed: _done,
        child: const Text('Continua'),
      ),
    ],
  );
}

class _PasteDialog extends StatefulWidget {
  const _PasteDialog();

  @override
  State<_PasteDialog> createState() => _PasteDialogState();
}

class _PasteDialogState extends State<_PasteDialog> {
  final _name = TextEditingController();
  final _config = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _config.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Incolla la configurazione'),
    scrollable: true,
    content: SizedBox(
      width: 440,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const Key('vpn-paste-name'),
            controller: _name,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Nome'),
          ),
          const SizedBox(height: 16),
          TextField(
            key: const Key('vpn-paste-config'),
            controller: _config,
            minLines: 8,
            maxLines: 14,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: 'Testo del file .conf o .ovpn, o il suo link https://',
              alignLabelWithHint: true,
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annulla'),
      ),
      FilledButton(
        key: const Key('vpn-paste-ok'),
        onPressed: () => Navigator.pop(context, (_name.text, _config.text)),
        child: const Text('Aggiungi'),
      ),
    ],
  );
}
