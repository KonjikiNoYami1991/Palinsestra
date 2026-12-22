# SPDX-License-Identifier: GPL-3.0-or-later
"""Cartelle del sidecar, coerenti con `storage_core` (variabili `PALINSESTRA_*_DIR`).

Il codice dell'addon è ricreabile (si riscarica), quindi sta nella cache:
`<cache>/wltv/`. Le impostazioni dell'addon stanno invece fra i dati: `<dati>/wltv/`.
"""

from __future__ import annotations

import os
import sys
from pathlib import Path


def data_dir(env: dict[str, str] | None = None, platform: str | None = None) -> Path:
    """Radice dei dati, come `DataDirs.platformDefault` di `storage_core`."""
    env = dict(os.environ) if env is None else env
    explicit = env.get("PALINSESTRA_DATA_DIR")
    if explicit:
        return Path(explicit)
    platform = platform or sys.platform
    home = Path(env.get("HOME") or env.get("USERPROFILE") or ".")
    if platform.startswith("win"):
        appdata = env.get("APPDATA")
        return (Path(appdata) if appdata else home / "AppData" / "Roaming") / "Palinsestra"
    if platform == "darwin":
        return home / "Library" / "Application Support" / "Palinsestra"
    xdg = env.get("XDG_DATA_HOME")
    return (Path(xdg) if xdg else home / ".local" / "share") / "palinsestra"


def cache_dir(env: dict[str, str] | None = None, platform: str | None = None) -> Path:
    env = dict(os.environ) if env is None else env
    explicit = env.get("PALINSESTRA_CACHE_DIR")
    return Path(explicit) if explicit else data_dir(env, platform) / "cache"


def addon_store_dir(env: dict[str, str] | None = None) -> Path:
    """Dove vengono installate le copie dell'addon (`<cache>/wltv`)."""
    return cache_dir(env) / "wltv"


def profile_dir(env: dict[str, str] | None = None) -> Path:
    """Profilo dell'addon (impostazioni, file temporanei): `<dati>/wltv/profile`."""
    return data_dir(env) / "wltv" / "profile"
