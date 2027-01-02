// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

import 'dart:async';

import 'package:library_core/library_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:storage_core/language.dart';

import '../server_vpn_marks.dart';
import '../vpn.dart';

/// The server [channel] comes from, to choose its VPN (`null` if the channel
/// does not come from a Palinsestra Server).
ServerVpn? serverVpnOf(ChannelNode channel) =>
    ServerVpn.ofStream(channel.primary.entry.streamUrl);

/// Name of the VPN [channel] goes through, on this device or on the server it
/// comes from.
String? vpnNameOf(ChannelNode channel, VpnController? vpn) {
  if (vpn != null && vpn.enabled) {
    if (vpn.profileOf(channel.primary.route) case final p?) return p.name;
  }
  final server = serverVpnOf(channel);
  return server == null ? null : ServerVpnMarks.instance.of(server);
}

/// Mark of what goes through a VPN; nothing if it uses the normal network.
class VpnBadge extends StatelessWidget {
  const VpnBadge.channel(ChannelNode this.channel, this.vpn, {super.key})
    : group = null;
  const VpnBadge.group(GroupNode this.group, this.vpn, {super.key})
    : channel = null;

  final ChannelNode? channel;
  final GroupNode? group;
  final VpnController? vpn;

  String? _name() {
    if (channel case final c?) return vpnNameOf(c, vpn);
    final g = group!;
    final v = vpn;
    if (v != null && v.enabled) {
      if (v.profileOf(RouteTarget.routeOf(g)) case final p?) return p.name;
    }
    // From a server: only if all its channels go through the same one.
    final all = g.allChannels;
    final first = all.firstOrNull;
    if (first == null || serverVpnOf(first) == null) return null;
    final name = vpnNameOf(first, vpn);
    return name != null && all.every((c) => vpnNameOf(c, vpn) == name)
        ? name
        : null;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([vpn, ServerVpnMarks.instance]),
    builder: (context, _) {
      final name = _name();
      if (name == null) return const SizedBox.shrink();
      final color = Theme.of(context).colorScheme.primary;
      return Padding(
        padding: const EdgeInsets.only(left: 6),
        child: Tooltip(
          message: tr('Goes through $name', 'Passa da $name'),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(
              border: Border.all(color: color),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              'VPN',
              maxLines: 1,
              style: TextStyle(
                color: color,
                fontSize: 11,
                height: 1.2,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// One of the levels a choice can be made at: channel, group, playlist.
class _Level {
  const _Level(this.kind, this.label, {required this.own, this.vpn});

  final String kind;
  final String label;

  /// A choice was made right here, and for which VPN (`null` = normal network).
  final bool own;
  final String? vpn;

  String get _named => label.isEmpty ? '' : tr(' “$label”', ' «$label»');

  String get whole => switch (kind) {
    'channel' => tr('this channel', 'questo canale'),
    'group' => tr('the whole group$_named', 'tutto il gruppo$_named'),
    _ => tr('the whole playlist$_named', 'tutta la playlist$_named'),
  };

  /// "Only the group", not "only the whole group".
  String get just => switch (kind) {
    'channel' => whole,
    'group' => tr('the group$_named', 'il gruppo$_named'),
    _ => tr('the playlist$_named', 'la playlist$_named'),
  };
}

class _State {
  const _State({
    required this.levels,
    required this.profiles,
    required this.current,
    this.reason,
    this.notes = const [],
    this.editable = true,
  });

  final List<_Level> levels;
  final List<({String id, String name})> profiles;

  /// The VPN in force (`null` = normal network), and the name of what it was
  /// chosen for if it is none of [levels].
  final String? current;
  final String? reason;
  final List<String> notes;
  final bool editable;
}

typedef _Put = Future<void> Function(
  int level,
  String? vpn, {
  bool only,
  bool inherit,
});

/// The channels one can choose together: which go through a VPN now, by id and
/// by name, and how to change them.
class _Many {
  const _Many(this.channels, this.vpnOf, this.save);

  final List<ChannelNode> channels;
  final ({String? id, String name})? Function(ChannelNode channel) vpnOf;
  final Future<void> Function(List<ChannelNode> channels, String? vpn) save;
}

String _capital(String t) => t[0].toUpperCase() + t.substring(1);

/// Which way a channel, group or playlist goes: [route] are its targets
/// (`ChannelVariant.route`), the first being [label]. [among] are the channels
/// offered for a choice of several.
Future<void> showVpnChoice(
  BuildContext context,
  VpnController vpn, {
  required String label,
  required List<String> route,
  Iterable<PlaylistSource> sources = const [],
  List<ChannelNode> among = const [],
}) async {
  final channels = [
    for (final c in among)
      if (c.primary.route.isNotEmpty) c,
  ];
  String nameOf(int i) {
    if (i == 0) return label;
    final t = route[i];
    if (t.startsWith('s:')) {
      final id = t.substring(2);
      return sources.where((s) => s.id == id).firstOrNull?.name ?? '';
    }
    return t
        .substring(t.indexOf('/') + 1)
        .split(GroupNode.pathKeySeparator)
        .last;
  }

  await _show(
    context,
    title: label,
    read: () async => _State(
      levels: [
        for (final (i, t) in route.indexed)
          _Level(
            t.startsWith('c:')
                ? 'channel'
                : t.startsWith('g:')
                ? 'group'
                : 'playlist',
            nameOf(i),
            own: vpn.rule(t) != null,
            vpn: vpn.rule(t)?.vpn,
          ),
      ],
      profiles: [for (final p in vpn.profiles) (id: p.id, name: p.name)],
      current: vpn.profileOf(route)?.id,
      notes: [
        if (!vpn.enabled)
          tr(
            'The VPNs are off: the choice applies when you turn them on again.',
            'Le VPN sono spente: la scelta vale quando le riaccendi.',
          ),
      ],
    ),
    put: (i, id, {only = false, inherit = false}) => inherit
        ? vpn.clearRule(route[i])
        : vpn.choose(route, i, nameOf(i), id, only: only),
    many: channels.length < 2
        ? null
        : _Many(
            channels,
            (c) => switch (vpn.profileOf(c.primary.route)) {
              final p? => (id: p.id, name: p.name),
              _ => null,
            },
            (all, id) => vpn.chooseAll(
              [for (final c in all) (c.primary.route, 0, c.name)],
              id,
              only: id == null,
            ),
          ),
  );
}

/// Which way a channel from a Palinsestra Server goes, or with [group] the group
/// it is in. Says whether the choice changed.
Future<bool> showServerVpnChoice(
  BuildContext context,
  ServerVpn server, {
  required String label,
  bool group = false,
  List<ChannelNode> among = const [],
}) async {
  final channels = [
    for (final c in among)
      if (serverVpnOf(c)?.base == server.base) c,
  ];
  final levels = <String>[];
  final changed = await _show(
    context,
    title: label,
    read: () async {
      final c = await server.read(group ? 'group' : 'channel');
      final scopes = [
        for (final s in c.scopes)
          if (!group || s.level != 'channel') s,
      ];
      levels
        ..clear()
        ..addAll(
          scopes.isEmpty
              ? c.levels.where((l) => !group || l != 'channel')
              : scopes.map((s) => s.level),
        );
      return _State(
        levels: [
          if (scopes.isEmpty)
            for (final l in levels)
              _Level(
                l,
                l == c.level ? c.label : '',
                own: l == c.level && c.own,
                vpn: l == c.level && c.own ? c.vpn : null,
              )
          else
            for (final s in scopes)
              _Level(s.level, s.label, own: s.own, vpn: s.vpn),
        ],
        profiles: c.profiles,
        current: c.vpn,
        reason: group ? null : c.reason,
        editable: c.editable,
        notes: [
          tr(
            'It applies to everyone who watches from the server.',
            'Vale per tutti quelli che guardano dal server.',
          ),
          if (c.profiles.isEmpty)
            tr(
              'The server has no VPNs yet: they are added from its administration '
                  'page.',
              'Il server non ha ancora VPN: si aggiungono dalla sua pagina di '
                  'amministrazione.',
            ),
          if (!c.enabled)
            tr(
              'The server\'s VPNs are off right now.',
              'Le VPN del server adesso sono spente.',
            ),
          if (!c.editable)
            tr(
              'Whoever manages the server chooses it.',
              'La sceglie chi amministra il server.',
            ),
        ],
      );
    },
    put: (i, id, {only = false, inherit = false}) => inherit
        ? server.inherit(levels[i])
        : server.choose(levels[i], id, only: only),
    many: channels.length < 2
        ? null
        : _Many(
            channels,
            // The server only says the names.
            (c) => switch (ServerVpnMarks.instance.of(serverVpnOf(c)!)) {
              final name? => (id: null, name: name),
              _ => null,
            },
            (all, id) async {
              for (final c in all) {
                await serverVpnOf(c)!.choose('channel', id, only: id == null);
              }
            },
          ),
  );
  if (changed) await ServerVpnMarks.instance.refresh(server);
  return changed;
}

Future<bool> _show(
  BuildContext context, {
  required String title,
  required Future<_State> Function() read,
  required _Put put,
  required _Many? many,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) =>
          _VpnChoiceDialog(title: title, read: read, put: put, many: many),
    ) ??
    false;

class _VpnChoiceDialog extends StatefulWidget {
  const _VpnChoiceDialog({
    required this.title,
    required this.read,
    required this.put,
    required this.many,
  });

  final String title;
  final Future<_State> Function() read;
  final _Put put;
  final _Many? many;

  @override
  State<_VpnChoiceDialog> createState() => _VpnChoiceDialogState();
}

class _VpnChoiceDialogState extends State<_VpnChoiceDialog> {
  _State? _now;
  String? _from, _problem;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    unawaited(
      _try(() async {
        final now = await widget.read();
        if (mounted) {
          setState(() {
            _now = now;
            _from = now.current ?? now.profiles.firstOrNull?.id;
          });
        }
      }),
    );
  }

  Future<bool> _try(Future<void> Function() work) async {
    setState(() {
      _busy = true;
      _problem = null;
    });
    String? problem;
    try {
      await work();
    } on ServerLinkException catch (e) {
      problem = e.message;
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _problem = problem;
      });
    }
    return problem == null;
  }

  Future<void> _put(
    int level,
    String? vpn, {
    bool only = false,
    bool inherit = false,
  }) async {
    if (await _try(
          () => widget.put(level, vpn, only: only, inherit: inherit),
        ) &&
        mounted) {
      Navigator.pop(context, true);
    }
  }

  Future<void> _several(String from, String name) async {
    final changes = await showDialog<Map<ChannelNode, bool>>(
      context: context,
      builder: (_) => _ManyDialog(id: from, name: name, many: widget.many!),
    );
    if (changes == null || !mounted) return;
    if (await _try(() async {
          final on = [
            for (final MapEntry(:key, :value) in changes.entries)
              if (value) key,
          ];
          final off = [
            for (final MapEntry(:key, :value) in changes.entries)
              if (!value) key,
          ];
          if (on.isNotEmpty) await widget.many!.save(on, from);
          if (off.isNotEmpty) await widget.many!.save(off, null);
        }) &&
        mounted) {
      Navigator.pop(context, true);
    }
  }

  String _status(_State now, String? name) {
    final way = name == null
        ? tr('Now it uses the normal network', 'Adesso usa la rete normale')
        : tr('Now it goes through $name', 'Adesso passa da $name');
    final cause = now.levels.where((l) => l.own).firstOrNull;
    final what =
        cause?.whole ??
        (now.reason == null ? null : tr('“${now.reason}”', '«${now.reason}»'));
    if (what != null) {
      return tr('$way, chosen for $what.', '$way, scelta per $what.');
    }
    return name == null
        ? '$way.'
        : tr(
            '$way, because everything goes through it.',
            '$way, perché ci passa tutto.',
          );
  }

  @override
  Widget build(BuildContext context) {
    final now = _now, theme = Theme.of(context);
    final from = _from;
    String? nameOf(String? id) =>
        now?.profiles.where((p) => p.id == id).firstOrNull?.name;
    final name = nameOf(from);

    // Where a level already goes, counting the wider choices.
    String? goes(int i) => i == 0
        ? now!.current
        : now!.levels.skip(i).where((l) => l.own).firstOrNull?.vpn;

    var first = true;
    Widget step(String key, IconData icon, String text, VoidCallback act) {
      final focus = first;
      first = false;
      return ListTile(
        key: Key(key),
        contentPadding: EdgeInsets.zero,
        autofocus: focus,
        enabled: !_busy,
        leading: Icon(icon),
        title: Text(_capital(text)),
        onTap: act,
      );
    }

    final steps = <Widget>[];
    if (now != null && name != null && now.editable) {
      final wide = [
        for (final (i, l) in now.levels.indexed)
          if (i > 0 && l.vpn != null) (i, l),
      ];
      final here = now.levels.first;
      steps.addAll([
        if (now.profiles.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Wrap(
              spacing: 8,
              children: [
                for (final p in now.profiles)
                  ChoiceChip(
                    key: Key('vpn-from-${p.id}'),
                    label: Text(p.name),
                    selected: p.id == from,
                    onSelected: (_) => setState(() => _from = p.id),
                  ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            tr('Send through $name', 'Fai passare da $name'),
            style: theme.textTheme.titleSmall,
          ),
        ),
        for (final (i, l) in now.levels.indexed)
          if (goes(i) != from)
            step(
              'vpn-step-$i',
              l.kind == 'channel'
                  ? Icons.live_tv
                  : l.kind == 'group'
                  ? Icons.folder_outlined
                  : Icons.playlist_play,
              l.whole,
              () => _put(i, from),
            ),
        if (wide.isNotEmpty)
          step(
            'vpn-only',
            Icons.filter_center_focus,
            tr(
              'only ${here.just}, and no longer '
                  '${wide.map((w) => w.$2.whole).join(' and ')}',
              'solo ${here.just}, e non più '
                  '${wide.map((w) => w.$2.whole).join(' e ')}',
            ),
            () => _put(0, from, only: true),
          ),
        if (widget.many != null)
          step(
            'vpn-many',
            Icons.checklist,
            tr('several channels…', 'più canali…'),
            () => _several(from!, name),
          ),
        if (now.current != null || now.levels.any((l) => l.own)) ...[
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              tr('Do not use the VPN', 'Non usare la VPN'),
              style: theme.textTheme.titleSmall,
            ),
          ),
          if (now.current != null)
            step(
              'vpn-direct',
              Icons.public,
              tr(
                '${here.whole}: normal network',
                '${here.whole}: rete normale',
              ),
              () => _put(0, null, only: true),
            ),
          for (final (i, l) in wide)
            step(
              'vpn-remove-$i',
              Icons.remove_circle_outline,
              tr('remove the VPN from ${l.whole}', 'togli la VPN a ${l.whole}'),
              () => _put(i, null, only: true),
            ),
          if (now.current == null && here.own)
            step(
              'vpn-follow',
              Icons.undo,
              tr(
                'follow the group and the playlist again',
                'segui di nuovo il gruppo e la playlist',
              ),
              () => _put(0, null, inherit: true),
            ),
        ],
      ]);
    }
    return AlertDialog(
      title: Text(tr('VPN for ${widget.title}', 'VPN per ${widget.title}')),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_busy) const LinearProgressIndicator(),
          if (_problem case final p?)
            Text(p, style: TextStyle(color: theme.colorScheme.error)),
          if (now != null) ...[
            Text([_status(now, nameOf(now.current)), ...now.notes].join('\n')),
            ...steps,
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(tr('Close', 'Chiudi')),
        ),
      ],
    );
  }
}

/// Several channels at once: ticked = through the VPN. Gives only what changed.
class _ManyDialog extends StatefulWidget {
  const _ManyDialog({required this.id, required this.name, required this.many});

  final String id, name;
  final _Many many;

  @override
  State<_ManyDialog> createState() => _ManyDialogState();
}

class _ManyDialogState extends State<_ManyDialog> {
  final _want = <ChannelNode, bool>{};
  String _text = '';

  bool _is(ChannelNode c) => switch (widget.many.vpnOf(c)) {
    (id: final id?, name: _) => id == widget.id,
    final vpn => vpn?.name == widget.name,
  };

  @override
  Widget build(BuildContext context) {
    final words = _text.toLowerCase().split(' ').where((w) => w.isNotEmpty);
    final found = [
      for (final c in widget.many.channels)
        if (words.every(c.name.toLowerCase().contains)) c,
    ];
    return AlertDialog(
      title: Text(
        tr(
          'Which channels go through ${widget.name}',
          'Quali canali passano da ${widget.name}',
        ),
      ),
      content: SizedBox(
        width: 420,
        height: 420,
        child: Column(
          children: [
            TextField(
              key: const Key('vpn-many-find'),
              decoration: InputDecoration(
                labelText: tr('Search', 'Cerca'),
                prefixIcon: const Icon(Icons.search),
              ),
              onChanged: (t) => setState(() => _text = t),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: found.length,
                itemBuilder: (context, i) {
                  final c = found[i];
                  final other = widget.many.vpnOf(c)?.name;
                  return CheckboxListTile(
                    key: ValueKey('vpn-many-${c.key.value}'),
                    dense: true,
                    autofocus: i == 0,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(c.name),
                    subtitle: other == null || _is(c)
                        ? null
                        : Text(tr('Now through $other', 'Adesso da $other')),
                    value: _want[c] ?? _is(c),
                    onChanged: (on) => setState(() => _want[c] = on ?? false),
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
        FilledButton(
          key: const Key('vpn-many-save'),
          onPressed: () => Navigator.pop(context, {
            for (final MapEntry(:key, :value) in _want.entries)
              if (value != _is(key)) key: value,
          }),
          child: Text(tr('Save', 'Salva')),
        ),
      ],
    );
  }
}
