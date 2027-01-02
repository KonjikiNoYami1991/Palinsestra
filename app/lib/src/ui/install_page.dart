// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:backend_core/backend_core.dart' show DownloadServer;
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../folders.dart';
import '../remote_lists.dart';
import '../tv_install.dart';
import 'channel_link_dialog.dart' show LinkCode;
import 'page_scaffold.dart';
import 'pick_file.dart';

/// Where to install Palinsestra.
enum InstallWhere {
  androidTv(
    ('Android TV, Google TV or box', 'Android TV, Google TV o box'),
    Icons.tv,
    'android',
  ),
  fireTv(('Fire TV', 'Fire TV'), Icons.cast, 'android'),
  lg(('LG TV', 'TV LG'), Icons.connected_tv, 'lg'),
  phone(
    ('Android phone or tablet', 'Telefono o tablet Android'),
    Icons.smartphone,
    'android',
  );

  const InstallWhere(this._label, this.icon, this.kind);

  final (String, String) _label;
  String get label => trPair(_label);
  final IconData icon;

  /// Kind of file and device ([InstallPackage.kind]).
  final String kind;

  /// What to do on the TV before starting.
  List<String> get steps => switch (this) {
    androidTv => [
      tr(
        'On the TV open Settings › System › About and press OK seven times '
            'on “Android TV OS build”.',
        'Sulla TV apri Impostazioni › Sistema › Informazioni e premi OK sette '
            'volte su «Build sistema operativo».',
      ),
      tr(
        'Go back and enter “Developer options”.',
        'Torna indietro ed entra in «Opzioni sviluppatore».',
      ),
      tr(
        'Turn on “Wireless debugging” and enter it. If it is not there, '
            'turn on “USB debugging” (or “Network debugging”).',
        'Accendi «Debug wireless» ed entraci. Se non c\'è, accendi «Debug USB» '
            '(o «Debug di rete»).',
      ),
      tr(
        'With “Wireless debugging” choose “Pair device with pairing code” '
            'and leave the code on the screen.',
        'Con «Debug wireless» scegli «Associa dispositivo con codice di '
            'accoppiamento» e lascia il codice sullo schermo.',
      ),
    ],
    fireTv => [
      tr(
        'On the Fire TV open Settings › My Fire TV › About and press OK '
            'seven times on the first entry, the name of the device.',
        'Sulla Fire TV apri Impostazioni › La mia Fire TV › Informazioni e premi '
            'OK sette volte sulla prima voce, il nome del dispositivo.',
      ),
      tr(
        'Go back and enter “Developer options”.',
        'Torna indietro ed entra in «Opzioni sviluppatore».',
      ),
      tr(
        'Turn on “ADB debugging”. If “Developer options” does not have '
            'this entry, it is a new Fire TV with Vega OS: Android apps do '
            'not work there.',
        'Accendi «Debug ADB». Se «Opzioni sviluppatore» non ha questa voce, è '
            'una Fire TV nuova con Vega OS: lì le app Android non vanno.',
      ),
    ],
    lg => [
      tr(
        'Create a free account on webostv.developer.lge.com.',
        'Crea un account gratuito su webostv.developer.lge.com.',
      ),
      tr(
        'On the TV open the app store, install “Developer Mode” and sign '
            'in with that account.',
        'Sulla TV apri il negozio delle app, installa «Developer Mode» ed entra '
            'con quell\'account.',
      ),
      tr(
        'Turn on “Dev Mode Status”: the TV restarts.',
        'Accendi «Dev Mode Status»: la TV si riavvia.',
      ),
      tr(
        'Reopen “Developer Mode”, turn on “Key Server” and leave the app open.',
        'Riapri «Developer Mode», accendi «Key Server» e lascia l\'app aperta.',
      ),
    ],
    phone => const [],
  };
}

Future<void> openInstallPage(
  BuildContext context,
  InstallController installer,
) => Navigator.of(context).push(
  MaterialPageRoute<void>(builder: (_) => InstallPage(installer: installer)),
);

/// "Install on a TV": what to turn on, which TV, and the rest by itself.
class InstallPage extends StatefulWidget {
  const InstallPage({
    super.key,
    required this.installer,
    this.pause = const Duration(seconds: 3),
  });

  final InstallController installer;

  /// Between one search and the next, while waiting for the TV.
  final Duration pause;

  @override
  State<InstallPage> createState() => _InstallPageState();
}

class _InstallPageState extends State<InstallPage> {
  InstallWhere? _where;

  /// Address of the chosen TV.
  String? _chosen;
  bool _off = true;
  bool _byHand = false;
  String? _fileProblem;
  final _code = TextEditingController();
  final _address = TextEditingController();
  final _pairPort = TextEditingController();
  Timer? _next;

  InstallController get _installer => widget.installer;

  @override
  void initState() {
    super.initState();
    unawaited(_installer.open());
  }

  @override
  void dispose() {
    _next?.cancel();
    _code.dispose();
    _address.dispose();
    _pairPort.dispose();
    // With it goes the key used to introduce ourselves to the TV.
    unawaited(_installer.close());
    super.dispose();
  }

  void _pick(InstallWhere? where) {
    _next?.cancel();
    _installer.reset();
    setState(() {
      _where = where;
      _chosen = null;
      _byHand = false;
      _code.clear();
      _pairPort.clear();
    });
    if (where != null && where != InstallWhere.phone) unawaited(_look());
  }

  /// Searches as long as needed: as soon as the right option is turned on, the
  /// TV appears.
  Future<void> _look() async {
    if (!_installer.stage.busy &&
        _installer.stage != InstallStage.done &&
        _installer.has(_where!.kind)) {
      await _installer.search(host: _chosen);
    }
    if (!mounted || _where == null) return;
    _next?.cancel();
    _next = Timer(widget.pause, () => unawaited(_look()));
  }

  List<InstallTarget> get _targets => [
    for (final t in _installer.targets)
      if (t.kind == _where!.kind) t,
  ];

  /// The chosen one or, if there is only one, the one found.
  InstallTarget? get _target {
    final all = _targets;
    return all.where((t) => t.address == _chosen).firstOrNull ??
        (_chosen == null && all.length == 1 ? all.single : null);
  }

  Future<void> _addFile() async {
    final String? path;
    try {
      path = await pickFile('Palinsestra (.apk, .ipk)', ['apk', 'ipk']);
    } on Object catch (e) {
      if (mounted) setState(() => _fileProblem = pickProblem(e));
      return;
    }
    if (path == null) return;
    final problem = await _installer.add(File(path));
    // There it is a copy made for us, and the installer has its own.
    if (AppFolders.mobile) {
      try {
        File(path).deleteSync();
      } on FileSystemException {
        // Already removed.
      }
    }
    if (mounted) setState(() => _fileProblem = problem);
  }

  Future<void> _install(InstallTarget t) async {
    if (t.wireless && !_installer.isPaired(t)) {
      final port = int.tryParse(_pairPort.text.trim()) ?? t.pairPort;
      if (!await _installer.pair(t.address, port, _code.text)) return;
      if (!mounted) return;
    }
    // The connection port may arrive with the next search.
    var target = t;
    if (t.kind == 'android' && t.port == 0) {
      await _installer.search(host: t.address);
      // Meanwhile the user may have gone back.
      if (!mounted || _where == null) return;
      target = _target ?? t;
    }
    if (!mounted) return;
    await _installer.install(target, code: _code.text.trim(), off: _off);
  }

  Future<void> _back() async {
    if (_installer.stage.busy) {
      final stop = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            tr('Stop the installation?', 'Interrompere l\'installazione?'),
          ),
          content: Text(
            tr(
              'Next time it starts again from the beginning. What you turned '
                  'on on the TV stays on.',
              'La prossima volta ricomincia da capo. Quello che hai acceso '
                  'sulla TV resta acceso.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr('Stop', 'Interrompi')),
            ),
            FilledButton(
              autofocus: true,
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('Continue', 'Continua')),
            ),
          ],
        ),
      );
      // It may have ended meanwhile: how it went stays on screen.
      if (stop != true || !mounted || !_installer.stage.busy) return;
      await _installer.cancel();
      if (!mounted) return;
    }
    _pick(null);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _where == null,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) unawaited(_back());
    },
    child: PageScaffold(
      appBar: AppBar(
        title: Text(
          _where?.label ?? tr('Install on a TV', 'Installa su una TV'),
        ),
      ),
      body: ListenableBuilder(
        listenable: _installer,
        builder: (context, _) => Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: _where == null ? _choices() : _guide(context),
            ),
          ),
        ),
      ),
    ),
  );

  List<Widget> _choices() => [
    Text(
      tr(
        'It puts Palinsestra on a TV or a phone through the home network: '
            'no USB sticks and no commands to type. Where do you want it?',
        'Mette Palinsestra su una TV o su un telefono attraverso la rete di '
            'casa: niente chiavette e niente comandi da scrivere. Dove la vuoi?',
      ),
    ),
    const SizedBox(height: 12),
    for (final w in InstallWhere.values)
      Card(
        child: ListTile(
          key: Key('install-${w.name}'),
          autofocus: w == InstallWhere.androidTv,
          leading: Icon(w.icon),
          title: Text(w.label),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _pick(w),
        ),
      ),
  ];

  List<Widget> _guide(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final where = _where!;
    final stage = _installer.stage;
    if (stage == InstallStage.done) return _done(context);
    if (!_installer.has(where.kind)) return _file(context);
    if (where == InstallWhere.phone) {
      return [_PhonePart(installer: _installer), _files(context)];
    }
    final target = _target;
    return [
      Text(
        tr('1. Prepare the TV', '1. Prepara la TV'),
        style: text.titleMedium,
      ),
      const SizedBox(height: 8),
      Text(
        tr(
          'The TV must be on and on the same network. The names of the entries '
              'change a little from one brand to another.',
          'La TV dev\'essere accesa e nella stessa rete. I nomi delle voci '
              'cambiano un po\' da una marca all\'altra.',
        ),
      ),
      for (final (i, s) in where.steps.indexed)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('${String.fromCharCode(97 + i)}) $s'),
        ),
      const SizedBox(height: 20),
      Text(tr('2. Choose the TV', '2. Scegli la TV'), style: text.titleMedium),
      const SizedBox(height: 8),
      for (final t in _targets)
        ListTile(
          key: Key('target-${t.address}'),
          selected: t.address == target?.address,
          leading: Icon(
            t.address == target?.address
                ? Icons.radio_button_checked
                : Icons.radio_button_unchecked,
          ),
          title: Text(t.name.isEmpty ? tr('TV found', 'TV trovata') : t.name),
          subtitle: Text(t.address),
          enabled: !stage.busy,
          onTap: () => setState(() => _chosen = t.address),
        ),
      if (_targets.isEmpty)
        Row(
          spacing: 12,
          children: [
            const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            Expanded(
              child: Text(
                tr(
                  'Waiting for the TV: it appears here by itself as soon as you '
                      'finish the steps above.',
                  'Aspetto la TV: compare qui da sola appena finisci i passi '
                      'qui sopra.',
                ),
              ),
            ),
          ],
        ),
      _manual(),
      if (target != null) ...[
        const SizedBox(height: 20),
        Text(tr('3. Install', '3. Installa'), style: text.titleMedium),
        const SizedBox(height: 8),
        ..._last(context, target),
      ],
      if (_installer.problem case final problem?)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Semantics(
            liveRegion: true,
            child: Text(
              problem,
              key: const Key('install-problem'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ),
      if (stage.busy) _progress(),
      _files(context),
    ];
  }

  /// Which files there are, and how to change them.
  Widget _files(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr(
            'Files ready: ${[for (final p in _installer.packages)
              if (p.kind == _where!.kind) '${p.label} (${p.version})'].join(', ')}',
            'File pronti: ${[for (final p in _installer.packages)
              if (p.kind == _where!.kind) '${p.label} (${p.version})'].join(', ')}',
          ),
        ),
        TextButton.icon(
          key: const Key('install-file'),
          onPressed: _installer.stage.busy ? null : _addFile,
          icon: const Icon(Icons.folder_open),
          label: Text(
            tr('Add or replace a file…', 'Aggiungi o sostituisci un file…'),
          ),
        ),
        if (_fileProblem case final problem?)
          Semantics(liveRegion: true, child: Text(problem)),
      ],
    ),
  );

  Widget _manual() => _byHand
      ? Padding(
          padding: const EdgeInsets.only(top: 8),
          child: TextField(
            key: const Key('install-address'),
            controller: _address,
            decoration: InputDecoration(
              labelText: tr('IP address of the TV', 'Indirizzo IP della TV'),
              helperText: tr(
                'You find it in the TV\'s network settings',
                'Lo trovi nelle impostazioni di rete della TV',
              ),
              hintText: '192.168.1.50',
            ),
            onSubmitted: (value) {
              final address = InternetAddress.tryParse(value.trim());
              if (address == null) return;
              setState(() => _chosen = address.address);
              unawaited(_installer.search(host: address.address));
            },
          ),
        )
      : Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            onPressed: () => setState(() => _byHand = true),
            child: Text(
              tr(
                'Not found? Type the address',
                'Non la trova? Scrivi l\'indirizzo',
              ),
            ),
          ),
        );

  List<Widget> _last(BuildContext context, InstallTarget t) {
    final busy = _installer.stage.busy;
    final pairing = t.wireless && !_installer.isPaired(t);
    final lg = t.kind == 'lg';
    return [
      if (lg && !t.keys)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            tr(
              'The TV is there, but “Key Server” is off: turn it on in “Developer '
                  'Mode” and leave the app open.',
              'La TV c\'è, ma «Key Server» è spento: accendilo in «Developer '
                  'Mode» e lascia l\'app aperta.',
            ),
          ),
        ),
      if (pairing || lg)
        TextField(
          key: const Key('install-code'),
          controller: _code,
          enabled: !busy,
          autocorrect: false,
          keyboardType: lg
              ? TextInputType.visiblePassword
              : TextInputType.number,
          decoration: InputDecoration(
            labelText: lg
                ? tr('“Passphrase” on the TV', '«Passphrase» sulla TV')
                : tr('Code on the TV', 'Codice sulla TV'),
            helperText: lg
                ? tr(
                    'Six characters: upper and lower case matter',
                    'Sei caratteri: maiuscole e minuscole contano',
                  )
                : tr(
                    'The six digits of the pairing box',
                    'Le sei cifre del riquadro di accoppiamento',
                  ),
          ),
          onSubmitted: (_) => busy ? null : _install(t),
        ),
      if (pairing && t.pairPort == 0)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: TextField(
            key: const Key('install-port'),
            controller: _pairPort,
            enabled: !busy,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: tr('Port', 'Porta'),
              helperText: tr(
                'In the box with the code, the digits after the colon of the address. '
                    'If the box is open, it is usually found by itself',
                'Nel riquadro con il codice, le cifre dopo i due punti '
                    'dell\'indirizzo. Se il riquadro è aperto, di solito la '
                    'trovo da sola',
              ),
            ),
          ),
        ),
      if (!lg)
        SwitchListTile(
          key: const Key('install-off'),
          contentPadding: EdgeInsets.zero,
          title: Text(
            tr(
              'At the end turn debugging off on the TV',
              'Alla fine spegni il debug sulla TV',
            ),
          ),
          subtitle: Text(
            tr(
              'While it is on, anyone on your network could try to get in.',
              'Acceso, chiunque sia nella tua rete potrebbe provare a entrarci.',
            ),
          ),
          value: _off,
          onChanged: busy ? null : (on) => setState(() => _off = on),
        ),
      const SizedBox(height: 12),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: FilledButton.icon(
          key: const Key('install-go'),
          onPressed: busy ? null : () => _install(t),
          icon: const Icon(Icons.download),
          label: Text(tr('Install Palinsestra', 'Installa Palinsestra')),
        ),
      ),
    ];
  }

  Widget _progress() {
    final (message, value) = switch (_installer.stage) {
      InstallStage.pairing => (tr('Pairing the TV…', 'Abbino la TV…'), null),
      InstallStage.authorize => (
        tr(
          'Look at the TV: it asks whether to allow debugging. Choose “Allow” '
              '(or “OK”).',
          'Guarda la TV: chiede se consentire il debug. Scegli «Consenti» (o '
              '«OK»).',
        ),
        null,
      ),
      InstallStage.send => (
        tr(
          'Copying Palinsestra to the TV: ${_installer.percent}%',
          'Copio Palinsestra sulla TV: ${_installer.percent}%',
        ),
        _installer.percent / 100,
      ),
      InstallStage.install => (
        tr(
          'The TV is installing it: it may take a few minutes…',
          'La TV la sta installando: può volerci qualche minuto…',
        ),
        null,
      ),
      InstallStage.off => (
        tr('Turning debugging off…', 'Spengo il debug…'),
        null,
      ),
      _ => (tr('Connecting to the TV…', 'Mi collego alla TV…'), null),
    };
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          LinearProgressIndicator(value: value),
          Semantics(
            liveRegion: _installer.stage != InstallStage.send,
            child: Text(message, key: const Key('install-progress')),
          ),
          TextButton.icon(
            key: const Key('install-cancel'),
            onPressed: () => unawaited(_installer.cancel()),
            icon: const Icon(Icons.close),
            label: Text(tr('Cancel', 'Annulla')),
          ),
        ],
      ),
    );
  }

  List<Widget> _done(BuildContext context) {
    final r = _installer.result!;
    final text = Theme.of(context).textTheme;
    final lg = r.kind == 'lg';
    return [
      Semantics(
        liveRegion: true,
        child: Text(
          '${r.updated ? tr('Updated', 'Aggiornata') : tr('Installed', 'Installata')}! 🎉',
          key: const Key('install-done'),
          style: text.headlineSmall,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        tr(
          '${r.name.isEmpty ? 'The TV' : r.name} has Palinsestra ${r.version}${r.opened ? ', already open on the screen' : ': you find it among the apps'}.${r.updated ? ' Lists and preferences are still there.' : ''}',
          '${r.name.isEmpty ? 'La TV' : r.name} ha Palinsestra ${r.version}'
              '${r.opened ? ', già aperta sullo schermo' : ': la trovi tra le app'}.'
              '${r.updated ? ' Liste e preferenze sono rimaste.' : ''}',
        ),
      ),
      const SizedBox(height: 16),
      if (lg)
        Text(
          tr(
            'Now in “Developer Mode” turn “Key Server” off, but leave “Dev '
                'Mode Status” on: if you turn it off, the TV removes Palinsestra.\n\nLG '
                'makes this mode last 1000 hours, about 41 days. Before it expires '
                'open “Developer Mode” and press “EXTEND”: if it expires, the '
                'TV removes the app and it must be installed again.',
            'Adesso in «Developer Mode» spegni «Key Server», ma lascia acceso '
                '«Dev Mode Status»: se lo spegni, la TV toglie Palinsestra.\n\n'
                'LG fa durare questa modalità 1000 ore, circa 41 giorni. Prima che '
                'scada apri «Developer Mode» e premi «EXTEND»: se scade, la TV '
                'toglie l\'app e va installata di nuovo.',
          ),
        )
      else if (r.off)
        Text(
          tr(
            'Debugging on the TV is off: it was checked that it no longer answers.',
            'Il debug sulla TV è spento: ho controllato che non risponda più.',
          ),
        )
      else
        Text(
          tr(
            '${_off ? 'Debugging could not be turned off. ' : ''}On the TV '
                'go back to “Developer options” and turn off “Wireless debugging” '
                '(or “USB debugging”, “ADB debugging”): leaving it on is a risk.',
            '${_off ? 'Non sono riuscita a spegnere il debug. ' : ''}'
                'Sulla TV torna in «Opzioni sviluppatore» e spegni «Debug wireless» '
                '(o «Debug USB», «Debug ADB»): lasciarlo acceso è un rischio.',
          ),
          key: const Key('install-turn-off'),
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      const SizedBox(height: 16),
      Wrap(
        spacing: 12,
        runSpacing: 8,
        children: [
          FilledButton(
            autofocus: true,
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('Done', 'Fine')),
          ),
          OutlinedButton(
            onPressed: () => _pick(null),
            child: Text(
              tr(
                'Install on another device',
                'Installa su un altro dispositivo',
              ),
            ),
          ),
        ],
      ),
    ];
  }

  List<Widget> _file(BuildContext context) => [
    Text(
      tr('The Palinsestra file is needed', 'Serve il file di Palinsestra'),
      style: Theme.of(context).textTheme.titleMedium,
    ),
    const SizedBox(height: 8),
    Text(
      _where!.kind == 'lg'
          ? tr(
              'For LG TVs it is the .ipk file. You choose it only once: then '
                  'it is kept here.',
              'Per le TV LG è il file .ipk. Lo scegli una volta sola: poi lo '
                  'tengo io.',
            )
          : tr(
              'For Android and Fire TV it is the .apk file. palinsestra-standard.apk '
                  '(from Android 10) and palinsestra-legacy.apk (Android 8 and 9) '
                  'are fine: add them both and the right one is chosen for you.',
              'Per Android e Fire TV è il file .apk. Vanno bene '
                  'palinsestra-standard.apk (da Android 10) e '
                  'palinsestra-legacy.apk (Android 8 e 9): aggiungili tutti e '
                  'due e scelgo io quello giusto.',
            ),
    ),
    const SizedBox(height: 12),
    Align(
      alignment: AlignmentDirectional.centerStart,
      child: FilledButton.icon(
        key: const Key('install-file'),
        onPressed: _addFile,
        icon: const Icon(Icons.folder_open),
        label: Text(tr('Choose the file…', 'Scegli il file…')),
      ),
    ),
    if (_fileProblem ?? _installer.problem case final problem?)
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Semantics(
          liveRegion: true,
          child: Text(
            problem,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      ),
  ];
}

/// The QR code a phone downloads Palinsestra from, for as long as it is shown.
class _PhonePart extends StatefulWidget {
  const _PhonePart({required this.installer});

  final InstallController installer;

  @override
  State<_PhonePart> createState() => _PhonePartState();
}

class _PhonePartState extends State<_PhonePart> {
  DownloadServer? _server;
  List<String>? _urls;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      final server = await DownloadPage.open(() => widget.installer.packages);
      if (!mounted) return await server.close();
      _server = server;
      final urls = await homeUrls(server.port);
      if (mounted) setState(() => _urls = urls);
    } on SocketException {
      if (mounted) setState(() => _urls = const []);
    }
  }

  @override
  void dispose() {
    unawaited(_server?.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final urls = _urls;
    if (urls == null) return const LinearProgressIndicator();
    if (urls.isEmpty) {
      return Text(
        tr(
          'This device is not connected to a network.',
          'Questo dispositivo non è collegato a una rete.',
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 16,
      children: [
        Text(
          tr(
            'On the phone or tablet, connected to the same network, point '
                'the camera at the code. Then follow the page that opens.',
            'Sul telefono o sul tablet, collegato alla stessa rete, inquadra il '
                'codice con la fotocamera. Poi segui la pagina che si apre.',
          ),
        ),
        LinkCode(urls.first),
        Text(tr('Or type in the browser:', 'Oppure scrivi nel browser:')),
        SelectableText(
          urls.join('  o  '),
          key: const Key('install-url'),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        Text(
          tr(
            'The same address also works in the “Downloader” app of a Fire '
                'TV or a box, without turning debugging on: it only needs the '
                'permission to install apps from “Downloader”.\n\nKeep this page '
                'open until the file has arrived.',
            'Lo stesso indirizzo funziona anche nell\'app «Downloader» di una '
                'Fire TV o di un box, senza accendere il debug: serve solo il '
                'permesso di installare app da «Downloader».\n\n'
                'Tieni aperta questa pagina finché il file non è arrivato.',
          ),
        ),
        if (AppFolders.mobile)
          Text(
            tr(
              'Do not lock the screen in the meantime.',
              'Non bloccare lo schermo nel frattempo.',
            ),
          ),
      ],
    );
  }
}
