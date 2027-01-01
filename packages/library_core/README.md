<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# library_core

Model of Palinsestra's **channel library** (Dart only, no interface): mixed sources, group tree, variants of the same channel, playlist order and safe failover. Both the app and the server use it.

## How it works

- `PlaylistSource`: file or URL, with name, enabled, priority (the lowest value wins, as in `epg_core`) and update interval.
- `LibraryBuilder(rules).build([LoadedPlaylist(source, document), ...])` returns a `ChannelLibrary`: a tree of `GroupNode` with the `ChannelNode`s.
- **Groups:** `Italy | Sport`, `Italy/Sport` → `Italy › Sport`; groups with the same name (ignoring case and spaces) from different sources are joined.
- **Order:** always the playlist's. Sources by priority, then order of first appearance of groups, channels and variants. Never alphabetical automatically.
- **Variants (same group):** a node gathers the entries with the same `tvg-id`, or with the same normalised name (`Rai 1` / `Rai 1 HD` / `RAI 1 FHD`) if the `tvg-id`s do not conflict, or confirmed by the user. `+1`, regional ones and country prefixes remain distinct channels.
- **Safe failover:** `node.failoverCandidates(current)` proposes only variants with the same `tvg-id` or confirmed by the user; never just for a similar name, never outside the node. Empty list = stay on the channel and try again.
- **Stable keys:** `VariantKey` (source + title + ordinal, without URL) and `ChannelKey` (`tvg-id`, otherwise normalised name + source) for favourites and custom orders.
- **User rules (`LibraryRules`):** confirmations of “same channel”, manual “separate”, variants excluded from failover, preferred variant, group separators.
- **Custom order:** per group (`GroupNode.pathKey`), in `LibraryRules.customOrders`. New channels go right after their predecessor in the playlist; those that disappeared return to their place if they come back.

## WorldLiveTV (`wltv.dart`)

`WltvCatalog` is what is needed to let people choose the lists: `check()` says whether the component is ready, `lists()` gives the lists and groups offered today (`WltvList`), `listUrl(picks)` the address of the composed playlist. It is implemented by `WltvClient` (talks to the sidecar over HTTP), `WltvSidecar` (starts it on the computer) and, in the app, the version for Android.

## Database (`LibraryStore`, SQLite)

It saves sources (with the order of the list), group separators, preferred variant, “separate”, exclusions from failover, confirmations of “same channel” (merged if they overlap), lists of favourites and custom orders. `store.loadRules()` returns the `LibraryRules` to pass to `LibraryBuilder`. The channels are not saved: they are rebuilt from the playlists. Credentials do not
go here (`location` without secrets). Schema versioned with `PRAGMA user_version`.

## Reading the sources (`PlaylistLoader`)

- **URLs:** conditional download (`ETag`/`Last-Modified`, `304` = nothing to download), User-Agent per source, size limit, timeout on stalled data.
- **Files:** read from the disk; `hasChanged` compares date and size (fine on NAS and bind mounts too, where file system notifications often do not arrive).
- **Last good copy** in `cacheDir` (atomic write): if the source does not answer, gives an HTTP error or sends an HTML page/an empty playlist, the copy is used and the error goes into the status (`LibraryStore.sourceStatus`), **without credentials** (`redactUrl`).
- `loadAll`: all the enabled sources in parallel; an error in one does not block the others.
- `RequestDecorator`: hook for additional headers.

## Credentials (`CredentialVault`)

Never in the database, in the logs or in the errors:

- `extractCredentials(url)` when adding: `user:password@` → HTTP Basic, secret parameters → placeholders (`get.php?username={{username}}&password={{password}}`). Only the placeholders stay in the saved `location`; the values go into the keychain.
- `SourceCredentials`: user name, password, token (`Bearer`), headers and other placeholders; `PlaylistLoader(credentials: …)` replaces them only in the request. Placeholders without a value → `MissingCredentialsException`, no request. `401/403` → `PlaylistHttpException.isAuthError`. Secret values are masked in the errors wherever they appear (in `/live/user/password/` too).
- Implementations: `MemoryCredentialVault` (tests), `SecretsFileVault` (server, read-only JSON from `PALINSESTRA_SECRETS_FILE`), and the system keychain in `app/`.

## Updates (`RefreshScheduler`)

- `start()`: first round right away, then one every `tick` (1 minute): files cost only a read of the metadata, URLs are downloaded only when their interval expires.
- It immediately reloads sources that are new or whose address/type/User-Agent changed; name, priority and enabling change only the view, without downloads.
- Errors: the last good copy stays in use and it tries again with a growing wait (`RetryBackoff`: 1 min, 2, 4… up to 1 hour). `refreshNow()` ignores waits and intervals.
- `events` / return value: `RefreshEvent` with the playlists ready for `LibraryBuilder`, the changed sources (empty = nothing to rebuild, even after an identical download) and the errors without credentials. Rounds do not overlap.

## Current limits

- The same channel in different groups has one node per group (same `ChannelKey`).
