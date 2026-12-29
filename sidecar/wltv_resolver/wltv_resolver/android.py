# SPDX-License-Identifier: GPL-3.0-or-later
"""Avvio dentro l'app Android (Python incorporato con Chaquopy).

L'app chiama `start` una volta: l'API HTTP parte su 127.0.0.1, in un thread, e l'addon
viene eseguito in questo stesso processo (su Android non c'è un Python da avviare a
parte). L'addon non è nell'APK: si scarica dai suoi autori al primo uso, come sul PC.
"""

from __future__ import annotations

import os
import threading
from pathlib import Path

from .resolver import Resolver
from .server import Updater, make_server
from .updater import AddonStore

_lock = threading.Lock()
_port = 0


def start(data_dir: str, cache_dir: str, token: str, update_hours: float = 6.0) -> int:
    """Avvia l'API (se non è già partita) e restituisce la porta su cui ascolta."""
    global _port
    with _lock:
        if _port:
            return _port
        # Alcune librerie cercano una cartella personale: su Android non c'è.
        os.environ.setdefault("HOME", data_dir)
        store = AddonStore(Path(cache_dir) / "wltv")
        resolver = Resolver(store, Path(data_dir) / "wltv" / "profile", in_process=True)
        updater = Updater(store, resolver, interval=max(update_hours, 0) * 3600)
        httpd = make_server(resolver, updater, token, "127.0.0.1", 0)
        updater.start()
        threading.Thread(target=httpd.serve_forever, name="wltv-http", daemon=True).start()
        _port = httpd.server_address[1]
        return _port
