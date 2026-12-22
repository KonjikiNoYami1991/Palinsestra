# SPDX-License-Identifier: GPL-3.0-or-later
"""Base comune dell'imitazione di Kodi usata dal worker.

Il codice dell'addon importa i moduli di Kodi (`xbmc`, `xbmcaddon`, ...). Qui ne
offriamo una versione minima, scritta da zero: le funzioni che servono a risolvere
un canale si comportano in modo sensato, tutto il resto è un `Stub` innocuo, così
una funzione nuova dell'API di Kodi non fa fallire l'importazione.
Il contesto (cartelle, impostazioni) arriva dalle variabili `PALINSESTRA_WLTV_*`.
"""

from __future__ import annotations

import json
import os
import sys
import xml.etree.ElementTree as ET

ADDON_ID = "plugin.video.wltvhelper"
# Versione di Kodi dichiarata all'addon (Omega).
KODI_MAJOR = 21


class Stub:
    """Oggetto neutro: si può chiamare, leggere, iterare; vale falso, zero, stringa vuota."""

    def __init__(self, *args, **kwargs):
        pass

    def __call__(self, *args, **kwargs):
        return Stub()

    def __getattr__(self, name):
        if name.startswith("__"):
            raise AttributeError(name)
        return Stub()

    def __bool__(self):
        return False

    def __iter__(self):
        return iter(())

    def __len__(self):
        return 0

    def __int__(self):
        return 0

    def __index__(self):
        return 0

    def __str__(self):
        return ""

    def __eq__(self, other):
        return isinstance(other, Stub)

    def __hash__(self):
        return 0


def module_getattr(module_name: str):
    """`__getattr__` di modulo: nomi sconosciuti diventano `Stub`."""

    def __getattr__(name):
        # `KodiStub` è il segnale che l'addon usa per la propria modalità di test.
        if name.startswith("__") or name == "KodiStub":
            raise AttributeError(f"module {module_name!r} has no attribute {name!r}")
        return Stub()

    return __getattr__


def env_path(name: str, default: str) -> str:
    return os.environ.get(name) or default


def addon_dir() -> str:
    return env_path("PALINSESTRA_WLTV_ADDON", os.getcwd())


def profile_dir() -> str:
    path = env_path("PALINSESTRA_WLTV_PROFILE", os.path.join(addon_dir(), "..", "profile"))
    os.makedirs(path, exist_ok=True)
    return path


def home_dir() -> str:
    path = env_path("PALINSESTRA_WLTV_HOME", os.path.join(profile_dir(), "home"))
    os.makedirs(path, exist_ok=True)
    return path


def debug_enabled() -> bool:
    return os.environ.get("PALINSESTRA_WLTV_DEBUG") == "1"


def log(message: str) -> None:
    """I messaggi vanno su stderr: stdout è riservato al risultato del worker."""
    if debug_enabled():
        print(f"[wltv] {message}", file=sys.stderr, flush=True)


# Avvisi che l'addon mostrerebbe all'utente (MessageBox, notifiche): il worker li restituisce.
messages: list[str] = []


class Settings:
    """Impostazioni dell'addon: predefiniti da `resources/settings.xml` + modifiche salvate."""

    def __init__(self):
        self._values: dict[str, str] = {}
        self._file = os.path.join(profile_dir(), "settings.json")
        self._load_defaults(os.path.join(addon_dir(), "resources", "settings.xml"))
        try:
            with open(self._file, encoding="utf-8") as f:
                saved = json.load(f)
            self._values.update({str(k): str(v) for k, v in saved.items()})
        except (OSError, ValueError):
            pass

    def _load_defaults(self, path: str) -> None:
        try:
            root = ET.parse(path).getroot()
        except (OSError, ET.ParseError):
            return
        for node in root.iter("setting"):
            sid = node.get("id")
            if not sid:
                continue
            # Formato nuovo (`<default>`) o vecchio (attributo `default`).
            child = node.find("default")
            value = child.text if child is not None else node.get("default")
            self._values[sid] = value or ""

    def get(self, sid: str) -> str:
        return self._values.get(sid, "")

    def set(self, sid: str, value: str) -> None:
        self._values[sid] = value
        try:
            tmp = self._file + ".tmp"
            with open(tmp, "w", encoding="utf-8") as f:
                json.dump(self._values, f)
            os.replace(tmp, self._file)
        except OSError:
            pass


_settings: Settings | None = None


def settings() -> Settings:
    global _settings
    if _settings is None:
        _settings = Settings()
    return _settings


def addon_version() -> str:
    try:
        return ET.parse(os.path.join(addon_dir(), "addon.xml")).getroot().get("version", "0")
    except (OSError, ET.ParseError):
        return "0"


def translate_path(path: str) -> str:
    """`special://...` → cartelle reali del sidecar."""
    if not isinstance(path, str) or not path.startswith("special://"):
        return path
    rest = path[len("special://") :]
    root, _, tail = rest.partition("/")
    tail_parts = [p for p in tail.split("/") if p]
    addon_prefix = ["addons", ADDON_ID]
    if root == "home" and tail_parts[:2] == addon_prefix:
        return os.path.join(addon_dir(), *tail_parts[2:]) + ("/" if path.endswith("/") else "")
    if root in ("profile", "masterprofile", "userdata"):
        base = profile_dir()
        prefix = ["addon_data", ADDON_ID]
        if tail_parts[:2] == prefix:
            tail_parts = tail_parts[2:]
    elif root == "temp":
        base = os.path.join(profile_dir(), "temp")
    else:
        base = home_dir()
    result = os.path.join(base, *tail_parts)
    return result + ("/" if path.endswith("/") and not result.endswith("/") else "")
