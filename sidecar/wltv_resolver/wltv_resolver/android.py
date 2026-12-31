# SPDX-License-Identifier: GPL-3.0-or-later
"""Start inside the Android app (Python embedded with Chaquopy).

The app calls `start` once: the HTTP API starts on 127.0.0.1, in a thread, and the add-on is run
in this same process (on Android there is no Python to start separately). The add-on is not in
the APK: it is downloaded from its authors at first use, as on the PC.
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
    """Starts the API (if it has not started already) and returns the port it listens on."""
    global _port
    with _lock:
        if _port:
            return _port
        # Some libraries look for a personal folder: on Android there is none.
        os.environ.setdefault("HOME", data_dir)
        store = AddonStore(Path(cache_dir) / "wltv")
        resolver = Resolver(store, Path(data_dir) / "wltv" / "profile", in_process=True)
        updater = Updater(store, resolver, interval=max(update_hours, 0) * 3600)
        httpd = make_server(resolver, updater, token, "127.0.0.1", 0)
        updater.start()
        threading.Thread(target=httpd.serve_forever, name="wltv-http", daemon=True).start()
        _port = httpd.server_address[1]
        return _port
