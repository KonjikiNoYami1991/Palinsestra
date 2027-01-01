<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# m3u_core

**Tolerant and lossless** M3U/M3U8 parser and serializer for Palinsestra.

## Guarantees

- **Byte-for-byte round trip:** `M3uDocument.parse(bytes).toBytes()` returns exactly `bytes`: BOM, mixed CRLF/LF/CR, spaces, empty lines, comments, non-UTF-8 bytes and a missing final newline included. A fuzz test on 3000 random documents checks it.
- **Surgical edits:** changing an attribute rewrites only that token. The rest of the line and of the file stays identical.
- **Resistance to novelties:** unknown attributes and directives are never lost. They can be read with `unknownAttributes` and `directives`.

## Tolerance

- Double, single, missing or never closed quotes.
- Attributes stuck together (`a="1"b="2"`) and commas in quoted values.
- Titles with commas.
- `#EXTGRP` in place of `group-title`, and the other way round: the `group` setter keeps them consistent.
- `#KODIPROP`, `#EXTVLCOPT` and Kodi-style headers (`url|User-Agent=...`).
- `plugin://` links (e.g. WorldLiveTV), recognised by `isPluginUrl`.
- Orphan `#EXTINF` lines, exposed in `orphanLines`.
- Several `#EXTM3U` headers, as in concatenated playlists.
- Latin-1 files: it switches to UTF-8 only if the edits require it.

## Example

```dart
final doc = M3uDocument.parse(File('list.m3u').readAsBytesSync());
for (final ch in doc.entries) {
  print('${ch.group} · ${ch.title} → ${ch.streamUrl}');
}
doc.entries.first.setAttribute('tvg-logo', 'https://example.org/logo.png');
File('list.m3u').writeAsBytesSync(doc.toBytes());
```

## Development

`tools/check.sh m3u_core`.
