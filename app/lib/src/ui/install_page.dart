// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';
import 'dart:io';

import 'package:backend_core/backend_core.dart' show DownloadServer;
import 'package:material_ui/material_ui.dart';

import '../folders.dart';
import '../remote_lists.dart';
import '../tv_install.dart';
import 'channel_link_dialog.dart' show LinkCode;
import 'pick_file.dart';

/// Where to install Palinsestra.
enum InstallWhere {
  androidTv('Android TV, Google TV o box', Icons.tv, 'android'),
  fireTv('Fire TV', Icons.cast, 'android'),
  lg('TV LG', Icons.connected_tv, 'lg'),
  phone('Telefono o tablet Android', Icons.smartphone, 'android');

  const InstallWhere(this.label, this.icon, this.kind);

  final String label;
  final IconData icon;

  /// Kind of file and device ([InstallPackage.kind]).
  final String kind;

  /// What to do on the TV before starting.
  List<String> get steps => switch (this) {
    androidTv => const [
      'Sulla TV apri Impostazioni › Sistema › Informazioni e premi OK sette '
          'volte su «Build sistema operativo».',
      'Torna indietro ed entra in «Opzioni sviluppatore».',
      'Accendi «Debug wireless» ed entraci. Se non c\'è, accendi «Debug USB» '
          '(o «Debug di rete»).',
      'Con «Debug wireless» scegli «Associa dispositivo con codice di '
          'accoppiamento» e lascia il codice sullo schermo.',
    ],
    fireTv => const [
      'Sulla Fire TV apri Impostazioni › La mia Fire TV › Informazioni e premi '
          'OK sette volte sulla prima voce, il nome del dispositivo.',
      'Torna indietro ed entra in «Opzioni sviluppatore».',
      'Accendi «Debug ADB». Se «Opzioni sviluppatore» non ha questa voce, è '
          'una Fire TV nuova con Vega OS: lì le app Android non vanno.',
    ],
    lg => const [
      'Crea un account gratuito su webostv.developer.lge.com.',
      'Sulla TV apri il negozio delle app, installa «Developer Mode» ed entra '
          'con quell\'account.',
      'Accendi «Dev Mode Status»: la TV si riavvia.',
      'Riapri «Developer Mode», accendi «Key Server» e lascia l\'app aperta.',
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
    final path = await pickFile('Palinsestra (.apk, .ipk)', ['apk', 'ipk']);
    if (path == null) return;
    final problem = await _installer.add(File(path));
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
      target = _target ?? t;
    }
    if (!mounted) return;
    await _installer.install(target, code: _code.text.trim(), off: _off);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _where == null,
    onPopInvokedWithResult: (popped, _) {
      if (!popped && !_installer.stage.busy) _pick(null);
    },
    child: Scaffold(
      appBar: AppBar(title: Text(_where?.label ?? 'Installa su una TV')),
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
    const Text(
      'Mette Palinsestra su una TV o su un telefono attraverso la rete di '
      'casa: niente chiavette e niente comandi da scrivere. Dove la vuoi?',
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
      Text('1. Prepara la TV', style: text.titleMedium),
      const SizedBox(height: 8),
      const Text(
        'La TV dev\'essere accesa e nella stessa rete. I nomi delle voci '
        'cambiano un po\' da una marca all\'altra.',
      ),
      for (final (i, s) in where.steps.indexed)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('${String.fromCharCode(97 + i)}) $s'),
        ),
      const SizedBox(height: 20),
      Text('2. Scegli la TV', style: text.titleMedium),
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
          title: Text(t.name.isEmpty ? 'TV trovata' : t.name),
          subtitle: Text(t.address),
          enabled: !stage.busy,
          onTap: () => setState(() => _chosen = t.address),
        ),
      if (_targets.isEmpty)
        const Row(
          spacing: 12,
          children: [
            SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            Expanded(
              child: Text(
                'Aspetto la TV: compare qui da sola appena finisci i passi '
                'qui sopra.',
              ),
            ),
          ],
        ),
      _manual(),
      if (target != null) ...[
        const SizedBox(height: 20),
        Text('3. Installa', style: text.titleMedium),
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
          'File pronti: ${[for (final p in _installer.packages)
            if (p.kind == _where!.kind) '${p.label} (${p.version})'].join(', ')}',
        ),
        TextButton.icon(
          key: const Key('install-file'),
          onPressed: _installer.stage.busy ? null : _addFile,
          icon: const Icon(Icons.folder_open),
          label: const Text('Aggiungi o sostituisci un file…'),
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
            decoration: const InputDecoration(
              labelText: 'Indirizzo IP della TV',
              helperText: 'Lo trovi nelle impostazioni di rete della TV',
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
            child: const Text('Non la trova? Scrivi l\'indirizzo'),
          ),
        );

  List<Widget> _last(BuildContext context, InstallTarget t) {
    final busy = _installer.stage.busy;
    final pairing = t.wireless && !_installer.isPaired(t);
    final lg = t.kind == 'lg';
    return [
      if (lg && !t.keys)
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text(
            'La TV c\'è, ma «Key Server» è spento: accendilo in «Developer '
            'Mode» e lascia l\'app aperta.',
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
            labelText: lg ? '«Passphrase» sulla TV' : 'Codice sulla TV',
            helperText: lg
                ? 'Sei caratteri: maiuscole e minuscole contano'
                : 'Le sei cifre del riquadro di accoppiamento',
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
            decoration: const InputDecoration(
              labelText: 'Porta',
              helperText:
                  'Nel riquadro con il codice, le cifre dopo i due punti '
                  'dell\'indirizzo. Se il riquadro è aperto, di solito la '
                  'trovo da sola',
            ),
          ),
        ),
      if (!lg)
        SwitchListTile(
          key: const Key('install-off'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Alla fine spegni il debug sulla TV'),
          subtitle: const Text(
            'Acceso, chiunque sia nella tua rete potrebbe provare a entrarci.',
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
          label: const Text('Installa Palinsestra'),
        ),
      ),
    ];
  }

  Widget _progress() {
    final (message, value) = switch (_installer.stage) {
      InstallStage.pairing => ('Abbino la TV…', null),
      InstallStage.authorize => (
        'Guarda la TV: chiede se consentire il debug. Scegli «Consenti» (o '
            '«OK»).',
        null,
      ),
      InstallStage.send => (
        'Copio Palinsestra sulla TV: ${_installer.percent}%',
        _installer.percent / 100,
      ),
      InstallStage.install => (
        'La TV la sta installando: può volerci qualche minuto…',
        null,
      ),
      InstallStage.off => ('Spengo il debug…', null),
      _ => ('Mi collego alla TV…', null),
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
          '${r.updated ? 'Aggiornata' : 'Installata'}! 🎉',
          key: const Key('install-done'),
          style: text.headlineSmall,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        '${r.name.isEmpty ? 'La TV' : r.name} ha Palinsestra ${r.version}'
        '${r.opened ? ', già aperta sullo schermo' : ': la trovi tra le app'}.'
        '${r.updated ? ' Liste e preferenze sono rimaste.' : ''}',
      ),
      const SizedBox(height: 16),
      if (lg)
        const Text(
          'Adesso in «Developer Mode» spegni «Key Server», ma lascia acceso '
          '«Dev Mode Status»: se lo spegni, la TV toglie Palinsestra.\n\n'
          'LG fa durare questa modalità 1000 ore, circa 41 giorni. Prima che '
          'scada apri «Developer Mode» e premi «EXTEND»: se scade, la TV '
          'toglie l\'app e va installata di nuovo.',
        )
      else if (r.off)
        const Text(
          'Il debug sulla TV è spento: ho controllato che non risponda più.',
        )
      else
        Text(
          '${_off ? 'Non sono riuscita a spegnere il debug. ' : ''}'
          'Sulla TV torna in «Opzioni sviluppatore» e spegni «Debug wireless» '
          '(o «Debug USB», «Debug ADB»): lasciarlo acceso è un rischio.',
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
            child: const Text('Fine'),
          ),
          OutlinedButton(
            onPressed: () => _pick(null),
            child: const Text('Installa su un altro dispositivo'),
          ),
        ],
      ),
    ];
  }

  List<Widget> _file(BuildContext context) => [
    Text(
      'Serve il file di Palinsestra',
      style: Theme.of(context).textTheme.titleMedium,
    ),
    const SizedBox(height: 8),
    Text(
      _where!.kind == 'lg'
          ? 'Per le TV LG è il file .ipk. Lo scegli una volta sola: poi lo '
                'tengo io.'
          : 'Per Android e Fire TV è il file .apk. Vanno bene '
                'palinsestra-standard.apk (da Android 10) e '
                'palinsestra-legacy.apk (Android 8 e 9): aggiungili tutti e '
                'due e scelgo io quello giusto.',
    ),
    const SizedBox(height: 12),
    Align(
      alignment: AlignmentDirectional.centerStart,
      child: FilledButton.icon(
        key: const Key('install-file'),
        onPressed: _addFile,
        icon: const Icon(Icons.folder_open),
        label: const Text('Scegli il file…'),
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
      return const Text('Questo dispositivo non è collegato a una rete.');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 16,
      children: [
        const Text(
          'Sul telefono o sul tablet, collegato alla stessa rete, inquadra il '
          'codice con la fotocamera. Poi segui la pagina che si apre.',
        ),
        LinkCode(urls.first),
        const Text('Oppure scrivi nel browser:'),
        SelectableText(
          urls.join('  o  '),
          key: const Key('install-url'),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const Text(
          'Lo stesso indirizzo funziona anche nell\'app «Downloader» di una '
          'Fire TV o di un box, senza accendere il debug: serve solo il '
          'permesso di installare app da «Downloader».\n\n'
          'Tieni aperta questa pagina finché il file non è arrivato.',
        ),
        if (AppFolders.mobile)
          const Text('Non bloccare lo schermo nel frattempo.'),
      ],
    );
  }
}
