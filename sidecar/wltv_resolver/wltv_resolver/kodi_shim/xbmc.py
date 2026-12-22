# SPDX-License-Identifier: GPL-3.0-or-later
"""Imitazione minima del modulo `xbmc` di Kodi (vedi `_kodi.py`)."""

import json
import time

from _kodi import KODI_MAJOR, Stub, module_getattr, translate_path
from _kodi import log as _log

LOGDEBUG, LOGINFO, LOGWARNING, LOGERROR, LOGFATAL, LOGNONE = 0, 1, 2, 3, 4, 5
PLAYLIST_MUSIC, PLAYLIST_VIDEO = 0, 1

__getattr__ = module_getattr(__name__)


def log(msg, level=LOGDEBUG):
    _log(str(msg))


def sleep(ms):
    time.sleep(max(0, int(ms)) / 1000)


def executebuiltin(*args, **kwargs):
    _log(f"executebuiltin ignorato: {args!r}")


def executeJSONRPC(request):
    """Risponde solo alla domanda sulla versione di Kodi; il resto è un risultato vuoto."""
    try:
        req = json.loads(request)
    except (TypeError, ValueError):
        req = {}
    result = {}
    if req.get("method") == "Application.GetProperties":
        result = {"version": {"major": KODI_MAJOR, "minor": 0}, "name": "Kodi"}
    elif req.get("method") == "Addons.GetAddonDetails":
        result = {"addon": {"enabled": True, "version": "0"}}
    return json.dumps({"id": req.get("id", 1), "jsonrpc": "2.0", "result": result})


def getCondVisibility(condition):
    return False


def getInfoLabel(label):
    if label == "System.BuildVersion":
        return f"{KODI_MAJOR}.0 (Palinsestra)"
    return ""


def getLanguage(*args, **kwargs):
    return "Italian"


def translatePath(path):
    return translate_path(path)


class Monitor:
    def abortRequested(self):
        return False

    def waitForAbort(self, timeout=0):
        time.sleep(min(float(timeout or 0), 1))
        return False


class Player(Stub):
    def isPlaying(self):
        return False


class PlayList(Stub):
    pass


class Keyboard(Stub):
    def isConfirmed(self):
        return False

    def getText(self):
        return ""
