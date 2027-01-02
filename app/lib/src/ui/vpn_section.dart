// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:convert';
import 'dart:io';

import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';
import 'package:storage_core/storage_core.dart';

import '../folders.dart';
import '../library_controller.dart';
import '../vpn.dart';
import 'pick_file.dart';

/// State of a VPN in one line.
String vpnProfileText(VpnController vpn, VpnProfile p) {
  final meanwhile = p.block
      ? tr(
          'what must go through it stays blocked',
          'ciò che ci deve passare resta fermo',
        )
      : tr(
          'meanwhile the normal network is used',
          'intanto si usa la rete normale',
        );
  final problem = vpn.problemOf(p.id);
  final why = problem == null || problem.isEmpty
      ? null
      : problem[0].toUpperCase() + problem.substring(1);
  return switch (vpn.stateOf(p.id)) {
    VpnState.off when !vpn.enabled => tr('Off', 'Spenta'),
    VpnState.off => tr(
      'Nothing goes through it yet',
      'Non ci passa ancora nulla',
    ),
    VpnState.idle => tr(
      'Disconnected: it connects by itself when needed',
      'Scollegata: si collega da sola quando serve',
    ),
    VpnState.connecting =>
      why == null ? tr('Connecting…', 'Si collega…') : '$why: $meanwhile',
    VpnState.up => tr('Connected', 'Collegata'),
    VpnState.down =>
      '${why ?? tr('The server does not answer', 'Il server non risponde')}: $meanwhile',
    VpnState.failed =>
      '${why ?? tr('Not working', 'Non funziona')}: $meanwhile',
  };
}

/// State of all the VPNs in one line: the one in worst shape.
String vpnStatusText(VpnController vpn) {
  if (vpn.problem case final problem?) return problem;
  if (!vpn.enabled) {
    return tr(
      'off, the normal network is used',
      'spenta, si usa la rete normale',
    );
  }
  return switch (vpn.worst) {
    final p? => '${p.name}. ${vpnProfileText(vpn, p)}',
    _ => tr('nothing goes through it yet', 'non ci passa ancora nulla'),
  };
}

IconData vpnIcon(VpnState state) => switch (state) {
  VpnState.off => Icons.shield_outlined,
  VpnState.idle => Icons.shield_outlined,
  VpnState.up => Icons.verified_user,
  VpnState.connecting => Icons.sync_lock,
  VpnState.down || VpnState.failed => Icons.gpp_bad_outlined,
};

bool _isBad(VpnState s) => s == VpnState.down || s == VpnState.failed;

/// A VPN's file from a link, if [text] is one (`null` = it is not): nobody pastes
/// a whole file on a TV. [wait] is for each step: connection, answer, data.
Future<String?> downloadVpnFile(
  String text, {
  Duration wait = const Duration(seconds: 20),
}) async {
  final url = Uri.tryParse(text);
  if (url == null || !(url.isScheme('http') || url.isScheme('https'))) {
    return null;
  }
  final client = NetworkOptions.client(timeout: wait);
  try {
    final res = await client.getUrl(url).then((r) => r.close()).timeout(wait);
    if (res.statusCode != HttpStatus.ok) {
      throw VpnException(
        tr(
          'The link answers with an error (${res.statusCode})',
          'Il link risponde con un errore (${res.statusCode})',
        ),
      );
    }
    final bytes = <int>[];
    await for (final part in res.timeout(wait)) {
      bytes.addAll(part);
      if (bytes.length > 200000) {
        throw VpnException(
          tr(
            'Not a VPN configuration file',
            'Non è un file di configurazione VPN',
          ),
        );
      }
    }
    final config = utf8.decode(bytes, allowMalformed: true);
    if (config.trimLeft().startsWith(
      RegExp(r'<!|<html', caseSensitive: false),
    )) {
      throw VpnException(
        tr(
          'At this address there is a page, not the VPN file',
          'A questo indirizzo c\'è una pagina, non il file della VPN',
        ),
      );
    }
    return config;
  } on VpnException {
    rethrow;
  } on VpnDownException catch (e) {
    throw VpnException(e.message);
  } on Exception {
    throw VpnException(
      tr('The VPN link does not answer', 'Il link della VPN non risponde'),
    );
  } finally {
    client.close(force: true);
  }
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

  static Future<String?> _pickConfig() => pickFile(
    tr(
      'OpenVPN or WireGuard configuration',
      'Configurazione OpenVPN o WireGuard',
    ),
    const ['ovpn', 'conf'],
  );

  @override
  State<VpnSection> createState() => _VpnSectionState();
}

class _VpnSectionState extends State<VpnSection> {
  bool _busy = false;
  String? _message;

  /// Result of the last test, by configuration, and those still running.
  final _tests = <String, String>{};
  final _testing = <String>{};

  VpnController get vpn => widget.vpn;

  Future<void> _add(String name, String config) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    String? message;
    try {
      VpnProfile p;
      try {
        config = await downloadVpnFile(config.trim()) ?? config;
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
          ? tr(
              '“${p.name}” added: choose what goes through it. If the file is '
                  'still in your Downloads you can delete it, it contains the keys',
              '"${p.name}" aggiunta: scegli che cosa ci passa. Se il file ti è '
                  'rimasto nei Download puoi cancellarlo, contiene le chiavi',
            )
          : tr(
              '“${p.name}” carries only some networks: channels that are elsewhere '
                  'use the normal network, or stop if you turn on “If it drops, '
                  'block”',
              '"${p.name}" porta solo alcune reti: i canali che stanno altrove '
                  'usano la rete normale, o si fermano se accendi "Se cade, '
                  'blocca"',
            );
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
          () => _message = tr(
            'This device does not let you choose files: open it from your '
                'phone or computer, with Settings › Other devices',
            'Questo dispositivo non fa scegliere i file: aprilo dal telefono '
                'o dal computer, con Impostazioni › Altri dispositivi',
          ),
        );
      }
      return;
    }
    if (path == null) return;
    final String text;
    try {
      // A configuration file is small: anything else was picked by mistake.
      if (await File(path).length() > 256 * 1024) throw const FormatException();
      // Comments may have been written with an old Windows alphabet.
      text = utf8.decode(await File(path).readAsBytes(), allowMalformed: true);
    } on Object {
      if (mounted) {
        setState(
          () => _message = tr(
            'Not a VPN configuration file',
            'Non è un file di configurazione VPN',
          ),
        );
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
    if (login == null) return;
    String? message;
    try {
      await vpn.setLogin(p.id, login.$1, login.$2);
    } on VpnException catch (e) {
      message = e.message;
    }
    if (mounted) {
      setState(() {
        _tests.remove(p.id);
        _message = message;
      });
    }
  }

  Future<void> _test(VpnProfile p) async {
    if (!_testing.add(p.id)) return;
    setState(() => _tests[p.id] = tr('Connecting…', 'Mi collego…'));
    final String? problem;
    try {
      problem = await vpn.test(p.id);
    } finally {
      _testing.remove(p.id);
    }
    if (mounted) {
      setState(() => _tests[p.id] = problem ?? tr('It works ✓', 'Funziona ✓'));
    }
  }

  Future<void> _remove(VpnProfile p) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Remove “${p.name}”?', 'Togliere "${p.name}"?')),
        content: Text(
          tr(
            '${vpn.inUse(p.id) ? 'What goes through it returns to the normal network. ' : ''}The '
                'keys are deleted from this device.',
            '${vpn.inUse(p.id) ? 'Ciò che ci passa torna alla rete normale. ' : ''}'
                'Le chiavi vengono cancellate da questo dispositivo.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel', 'Annulla')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Remove', 'Togli')),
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
        title: id == null
            ? tr('Always from the normal network', 'Sempre dalla rete normale')
            : tr('What goes through it', 'Che cosa ci passa'),
      ),
    );
    if (picked case (final target, final label)) {
      await vpn.setRule(VpnRule(target: target, label: label, vpn: id));
    }
  }

  /// It takes every channel through the VPN: never by an absent-minded click.
  Future<void> _setEverything(VpnProfile p, bool on) async {
    if (on) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            tr(
              'Send every channel through ${p.name}?',
              'Far passare ogni canale da ${p.name}?',
            ),
          ),
          content: Text(
            tr(
              'Also those that do not need it: the VPN stays connected whatever '
                  'you watch. To choose only some, use “Add…” or right click '
                  'a channel or a group.',
              'Anche quelli che non ne hanno bisogno: la VPN resta collegata '
                  'qualunque cosa guardi. Per sceglierne solo alcuni usa '
                  '"Aggiungi…" o il tasto destro su un canale o un gruppo.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('Cancel', 'Annulla')),
            ),
            FilledButton(
              key: const Key('vpn-all-ok'),
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr('Everything', 'Tutto')),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    await vpn.setEverything(on ? p.id : null);
  }

  /// Said out loud: with this choice the VPN never disconnects while watching.
  Widget _everythingWarning(BuildContext context, VpnProfile p) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      key: const Key('vpn-everything-warning'),
      color: colors.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(
                'All channels go through ${p.name}, so it stays connected '
                    'whatever you watch. If you need it only for some, press here: '
                    'the choices already made stay as they are.',
                'Tutti i canali passano da ${p.name}, quindi resta collegata '
                    'qualunque cosa guardi. Se ti serve solo per alcuni, premi '
                    'qui: le scelte già fatte restano come sono.',
              ),
              style: TextStyle(color: colors.onTertiaryContainer),
            ),
            const SizedBox(height: 8),
            FilledButton(
              key: const Key('vpn-only-chosen'),
              onPressed: () => vpn.setEverything(null),
              child: Text(
                tr('Only for what I choose', 'Solo per ciò che scelgo io'),
              ),
            ),
          ],
        ),
      ),
    );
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
                    ? tr(
                        'Found by itself: from here it was blocked',
                        'Trovata da sola: da qui era bloccato',
                      )
                    : null,
                deleteButtonTooltipMessage: tr(
                  'Remove ${r.label}',
                  'Togli ${r.label}',
                ),
                onDeleted: () => vpn.clearRule(r.target),
              ),
          if (widget.library != null)
            ActionChip(
              key: Key('vpn-choose-${vpn.profile(id)?.name ?? ''}'),
              avatar: const Icon(Icons.add, size: 18),
              label: Text(tr('Add…', 'Aggiungi…')),
              tooltip: tr(
                'Choose a playlist, a group or a channel',
                'Scegli una playlist, un gruppo o un canale',
              ),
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
          title: Text(
            tr('Find the right VPN by itself', 'Trova da sola la VPN giusta'),
          ),
          content: Text(
            tr(
              'Use it only for channels you have the right to watch from here '
                  'too, for example with your subscription while you are travelling.',
              'Usala solo per i canali che hai il diritto di vedere anche da qui, '
                  'per esempio con il tuo abbonamento mentre sei in viaggio.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('Cancel', 'Annulla')),
            ),
            FilledButton(
              key: const Key('vpn-auto-ok'),
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr('Turn on', 'Accendi')),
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
        tooltip: tr('Country of ${p.name}', 'Paese di ${p.name}'),
        initialValue: p.country,
        onSelected: (c) => vpn.setCountry(p.id, c),
        itemBuilder: (_) => [
          PopupMenuItem(
            value: '',
            child: Text(tr('I do not know', 'Non lo so')),
          ),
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
                    ? tr('Country: choose', 'Paese: scegli')
                    : tr(
                        'Country: ${countryName(p.country)}',
                        'Paese: ${countryName(p.country)}',
                      ),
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
                          if (!p.full)
                            tr('only some networks', 'solo alcune reti'),
                        ].join(' · '),
                        style: t.textTheme.bodySmall,
                      ),
                      _country(context, p),
                    ],
                  ),
                ),
                if (p.login)
                  IconButton(
                    tooltip: tr(
                      'User name and password of ${p.name}',
                      'Nome utente e password di ${p.name}',
                    ),
                    icon: const Icon(Icons.key_outlined),
                    onPressed: () => _login(p),
                  ),
                IconButton(
                  tooltip: tr('Remove ${p.name}', 'Togli ${p.name}'),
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
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          vpnProfileText(vpn, p),
                          style: _isBad(state)
                              ? TextStyle(color: t.colorScheme.error)
                              : null,
                        ),
                        // While it is down, an old result would deny it.
                        if (_tests[p.id] case final test? when !_isBad(state))
                          Text(tr('Test: $test', 'Prova: $test')),
                      ],
                    ),
                  ),
                ),
                if (state == VpnState.up || state == VpnState.connecting)
                  TextButton(
                    key: Key('vpn-off-${p.name}'),
                    onPressed: () => vpn.disconnect(p.id),
                    child: Text(tr('Disconnect now', 'Scollega subito')),
                  ),
                if (state == VpnState.failed)
                  TextButton(
                    onPressed: () {
                      setState(() => _tests.remove(p.id));
                      vpn.retry(p.id);
                    },
                    child: Text(tr('Try again', 'Riprova')),
                  )
                else
                  TextButton(
                    key: Key('vpn-test-${p.name}'),
                    onPressed: () => _test(p),
                    child: Text(tr('Test', 'Prova')),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            _rules(
              p.id,
              vpn.everything == p.id
                  ? tr('Chosen one by one:', 'Scelti uno per uno:')
                  : tr('Only these go through it:', 'Ci passano solo questi:'),
            ),
            CheckboxListTile(
              key: Key('vpn-all-${p.name}'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(
                tr(
                  'All the other channels too (rarely needed)',
                  'Anche tutti gli altri canali (serve di rado)',
                ),
              ),
              value: vpn.everything == p.id,
              onChanged: (on) => _setEverything(p, on ?? false),
            ),
            SwitchListTile(
              key: Key('vpn-block-${p.name}'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(tr('If it drops, block', 'Se cade, blocca')),
              subtitle: Text(
                p.block
                    ? tr(
                        'Without the VPN these channels stop',
                        'Senza VPN questi canali si fermano',
                      )
                    : tr(
                        'Without the VPN the normal network is used',
                        'Senza VPN si va avanti dalla rete normale',
                      ),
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
        return Text(
          tr(
            'The VPN component is missing: run the app\'s installation script '
                'again.',
            'Manca il componente della VPN: rilancia lo script '
                'd\'installazione dell\'app.',
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            empty
                ? tr(
                    'Import the file of your VPN service or your router: .ovpn (OpenVPN) '
                        'or .conf (WireGuard). Then choose which playlists, groups or '
                        'channels go through it.',
                    'Importa il file del tuo servizio VPN o del tuo router: '
                        '.ovpn (OpenVPN) o .conf (WireGuard). Poi scegli quali '
                        'playlist, gruppi o canali ci passano.',
                  )
                : tr(
                    'The VPN connects by itself when you open something that goes '
                        'through it, and disconnects half a minute after you stop using it. '
                        'Other programs stay as they are.',
                    'La VPN si collega da sola quando apri qualcosa che ci '
                        'passa, e si scollega mezzo minuto dopo che non serve più. '
                        'Gli altri programmi restano come sono.',
                  ),
          ),
          if (!empty)
            SwitchListTile(
              key: const Key('vpn-switch'),
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Use the VPNs', 'Usa le VPN')),
              subtitle: vpn.enabled
                  ? null
                  : Text(
                      tr(
                        'Off: everything uses the normal network',
                        'Spente: tutto va dalla rete normale',
                      ),
                    ),
              value: vpn.enabled,
              onChanged: vpn.setEnabled,
            ),
          if (!empty)
            SwitchListTile(
              key: const Key('vpn-auto'),
              contentPadding: EdgeInsets.zero,
              title: Text(
                tr(
                  'Find the right VPN by itself',
                  'Trova da sola la VPN giusta',
                ),
              ),
              subtitle: Text(
                tr(
                  'If a channel is not available from here, it tries the VPN of '
                      'its country and, if it works, remembers it',
                  'Se un canale non è disponibile da qui, prova la VPN del suo '
                      'Paese e, se funziona, se lo ricorda',
                ),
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
          if (vpn.profile(vpn.everything) case final all?)
            _everythingWarning(context, all),
          for (final p in vpn.profiles) _card(context, p),
          if (vpn.everything != null || vpn.rules.any((r) => r.vpn == null))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: _rules(
                null,
                tr(
                  'Always from the normal network:',
                  'Sempre dalla rete normale:',
                ),
              ),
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
                label: Text(
                  tr(
                    'Import .ovpn or .conf file…',
                    'Importa file .ovpn o .conf…',
                  ),
                ),
              ),
              TextButton(
                key: const Key('vpn-paste'),
                onPressed: _busy ? null : _paste,
                child: Text(
                  tr(
                    'Paste the text or a link…',
                    'Incolla il testo o un link…',
                  ),
                ),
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
            tr(
              'The most precise choice wins: channel, then group, then playlist. '
                  'Keys and passwords are in the system keychain, never in the backups. '
                  'The home network stays direct. What Palinsestra Server receives '
                  'or records uses the server\'s network.',
              'Vince la scelta più precisa: canale, poi gruppo, poi playlist. '
                  'Chiavi e password stanno nel portachiavi del sistema, mai nei '
                  'backup. La rete di casa resta diretta. Ciò che riceve o registra '
                  'Palinsestra Server passa dalla rete del server.',
            ),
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
              tr(
                'Group, ${child.allChannels.length} channels',
                'Gruppo, ${child.allChannels.length} canali',
              ),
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
          tr(
            'Channel, ${c.primary.source.name}',
            'Canale, ${c.primary.source.name}',
          ),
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
              decoration: InputDecoration(
                labelText: tr(
                  'Search playlist, group or channel',
                  'Cerca playlist, gruppo o canale',
                ),
                prefixIcon: const Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => _text = v),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: found.isEmpty
                  ? Center(child: Text(tr('Nothing found', 'Non trovo nulla')))
                  : ListView.builder(
                      itemCount: found.length,
                      itemBuilder: (context, i) {
                        if (i == _max) {
                          return ListTile(
                            dense: true,
                            title: Text(
                              tr(
                                'There are more: type the name',
                                'Ce ne sono altri: scrivi il nome',
                              ),
                            ),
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
          child: Text(tr('Cancel', 'Annulla')),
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
    title: Text(tr('Login to “${widget.name}”', 'Accesso a "${widget.name}"')),
    scrollable: true,
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr(
              'Often they are not the email and password of the website: in '
                  'your service\'s page about manual set-up look for the “service '
                  'credentials”.',
              'Spesso non sono l\'email e la password del sito: nella pagina del '
                  'tuo servizio dedicata alla configurazione manuale cerca le '
                  '"credenziali di servizio".',
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            key: const Key('vpn-user'),
            controller: _user,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: tr('User name', 'Nome utente'),
            ),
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
                tooltip: _visible
                    ? tr('Hide', 'Nascondi')
                    : tr('Show', 'Mostra'),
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
        child: Text(tr('Cancel', 'Annulla')),
      ),
      FilledButton(
        key: const Key('vpn-login-ok'),
        onPressed: _done,
        child: Text(tr('Continue', 'Continua')),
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
    title: Text(tr('Paste the configuration', 'Incolla la configurazione')),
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
            decoration: InputDecoration(labelText: tr('Name', 'Nome')),
          ),
          const SizedBox(height: 16),
          TextField(
            key: const Key('vpn-paste-config'),
            controller: _config,
            minLines: 8,
            maxLines: 14,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: tr(
                'Text of the .conf or .ovpn file, or its https:// link',
                'Testo del file .conf o .ovpn, o il suo link https://',
              ),
              alignLabelWithHint: true,
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr('Cancel', 'Annulla')),
      ),
      FilledButton(
        key: const Key('vpn-paste-ok'),
        onPressed: () => Navigator.pop(context, (_name.text, _config.text)),
        child: Text(tr('Add', 'Aggiungi')),
      ),
    ],
  );
}
