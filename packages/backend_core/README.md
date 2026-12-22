# backend_core

La parte di Palinsestra **senza interfaccia**, condivisa tra l'app (`app/`) e il server (`server/`).

- `AppServices`: archivi (`LibraryStore`, `EpgStore`), caricamento delle playlist e pianificatori.
- `Backend.spawn(...)`: crea `AppServices` in un isolate a parte e lo comanda a messaggi, così SQLite
  (sincrono) e le importazioni pesanti non bloccano chi chiama. Il portachiavi (`CredentialVault`) resta
  nell'isolate principale.
- `computeEpgCoverage`: copertura della guida per le voci di una playlist.

Niente dipendenze da Flutter. Verifica: `tools/check.sh backend_core`.
