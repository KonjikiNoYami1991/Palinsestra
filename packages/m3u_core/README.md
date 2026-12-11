# m3u_core

Parser e serializer M3U/M3U8 **tollerante e senza perdite** per Palinsestra.

## Garanzie

- **Round-trip byte per byte:** `M3uDocument.parse(bytes).toBytes()` restituisce
  esattamente `bytes`: BOM, CRLF/LF/CR misti, spazi, righe vuote, commenti, byte
  non UTF-8 e assenza di a capo finale inclusi. È verificato da un test fuzz su
  3000 documenti casuali.
- **Modifiche chirurgiche:** cambiare un attributo riscrive solo quel token. Il
  resto della riga e del file resta identico.
- **Resistenza alle novità:** attributi e direttive sconosciuti non vengono mai
  persi. Sono leggibili con `unknownAttributes` e `directives`.

## Tolleranza

- Virgolette doppie, singole, assenti o mai chiuse.
- Attributi attaccati (`a="1"b="2"`) e virgole nei valori tra virgolette.
- Titoli con virgole.
- `#EXTGRP` al posto di `group-title`, e viceversa: il setter `group` li tiene
  coerenti.
- `#KODIPROP`, `#EXTVLCOPT` e header in stile Kodi (`url|User-Agent=...`).
- Link `plugin://` (es. WorldLiveTV), riconosciuti da `isPluginUrl`.
- Righe `#EXTINF` orfane, esposte in `orphanLines`.
- Più intestazioni `#EXTM3U`, come nelle playlist concatenate.
- File Latin-1: si passa a UTF-8 solo se le modifiche lo richiedono.

## Esempio

```dart
final doc = M3uDocument.parse(File('lista.m3u').readAsBytesSync());
for (final ch in doc.entries) {
  print('${ch.group} · ${ch.title} → ${ch.streamUrl}');
}
doc.entries.first.setAttribute('tvg-logo', 'https://example.org/logo.png');
File('lista.m3u').writeAsBytesSync(doc.toBytes());
```

## Sviluppo

```bash
dart pub get
dart analyze
dart test
```
