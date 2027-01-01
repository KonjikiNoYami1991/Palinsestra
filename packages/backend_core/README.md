<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# backend_core

The part of Palinsestra **without an interface**, shared by the app (`app/`) and the server (`server/`).

- `AppServices`: databases (`LibraryStore`, `EpgStore`), loading of the playlists and schedulers.
- `Backend.spawn(...)`: creates `AppServices` in a separate isolate and drives it with messages, so that SQLite (synchronous) and heavy imports do not block the caller. The keychain (`CredentialVault`) stays in the main isolate.
- `computeEpgCoverage`: guide coverage for the entries of a playlist.

No Flutter dependencies. Check: `tools/check.sh backend_core`.
