<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# epg_core

XMLTV programme guide for Palinsestra: **streaming** reader and indexed **SQLite** database.

## Reading (`XmltvReader`)

- `.xml` and `.xml.gz`: gzip is recognised by its **magic bytes** (`1F 8B`), not by the extension nor by the `Content-Type`.
- **Limited memory:** only one `<channel>`/`<programme>` at a time is in memory. A synthetic XMLTV of ~250 MB (1.2 million programmes) is imported with the RSS growing by about 50-100 MB.
- BOM and `encoding` declaration (e.g. ISO-8859-1) handled; entities and CDATA decoded correctly even when split between two network chunks.
- Times converted to **UTC** (`20261217200000 +0100`, truncated forms, `Z`/`UTC`). Without an explicit zone `defaultOffset` is used (the standard says UTC).
- **Nothing is lost:** children that are not interpreted (`<credits>`, `<date>`, ...) stay in `extra` as raw XML.
- Invalid elements (without `id`/`channel`/`start`) are discarded and reported with `onSkip`. A truncated document ends the stream with a `FormatException`.

## Database (`EpgStore`)

- One **source** per name. `import` replaces it **in a single transaction**: if the download is interrupted the previous version stays.
- Unique index `(channel_id, start, source)`: fast queries and duplicate programmes discarded.
- Missing `stop` → worked out from the start of the next programme. The last one of a channel without an end counts as `fallbackDuration` (1 hour) only in queries.
- `programmes(channel, from:, to:)`, `nowNext(channel, instant)`, `pruneBefore(date)`, `channels()`, `sources()`, `removeSource()`.
- **Priority among sources** (lowest value wins): a new source goes last, `setPriorities([...])` reorders. Without `source:` the queries **merge**: for each channel the programmes of the best source count, those of the others fill only the free slots (never overlapping). `channels()` returns one channel per `id`, with the data of the best source.
- `sourceInfos()` / `sourceInfo(name)`: priority, URL, `ETag`, `Last-Modified`, last check and last import. Schema v2 (automatic migration from v1).
- `tvg-shift`: `parseTvgShift('+1')` → `Duration`, to be passed as `shift` to the queries (the times returned are already shifted).
- The `sqlite3` API is **synchronous**: in the app it has to be used in a separate isolate.

## Download (`EpgUpdater`)

- `update(source, url)`: **conditional** GET with `If-None-Match` / `If-Modified-Since` (validators saved with the last import from the same URL). `304` → no download, only the time of the check is updated. `force: true` downloads anyway.
- The file is downloaded into a temporary folder and then imported in a single transaction: with HTTP errors (`EpgHttpException`), timeouts or a truncated XMLTV the previous copy stays, validators included.
- Gzip both as `Content-Encoding` and as an `.xml.gz` file.
- `savedUrl`/`headers`: with credentials in the address the version with the placeholders (`{{password}}`) is saved, never the real one.
- `importFile(source, path)`: imports again only if the file's date or size has changed (fine on NAS and bind mounts too).

## Scheduling (`EpgScheduler`)

- Sources configured in the database: `store.saveFeed(EpgFeed(...))` (URL or file, interval; default 12 h, `null` = by hand only). Schema v3.
- At every round (`tick`, default 1 min) it updates only what is needed: URLs never downloaded, changed or with an expired interval (conditional request); changed files.
- Errors: the previous data stays, the message (without credentials) goes into `sourceInfo(...).error`, new attempt with a growing wait (`RetryBackoff` of storage_core, from 5 min to 1 h). `refreshNow()` ignores intervals and waits.
- `resolve`: prepares the real request (credentials from the keychain, headers, values to mask). Imports one at a time, rounds never overlapping.
- `keepPast` (default 1 day): deletes programmes that ended longer ago than that.

## Tests

`tools/check.sh epg_core`. The ~250 MB test is excluded by default: `dart test -t pesante --run-skipped`.
