# SPDX-License-Identifier: GPL-3.0-or-later
"""Imitazione minima del modulo `xbmcaddon` di Kodi (vedi `_kodi.py`)."""

import os

from _kodi import (
    ADDON_ID,
    addon_dir,
    addon_version,
    module_getattr,
    profile_dir,
    settings,
)

__getattr__ = module_getattr(__name__)


class Addon:
    def __init__(self, id=None):
        self._id = id or ADDON_ID

    def getAddonInfo(self, name):
        if self._id != ADDON_ID:
            # Altri addon (es. inputstreamhelper): non installati.
            return {"id": self._id, "version": "0.0.0"}.get(name, "")
        return {
            "id": ADDON_ID,
            "name": "World Live TV",
            "path": addon_dir(),
            "profile": profile_dir() + os.sep,
            "version": addon_version(),
            "author": "WLTV Group",
            "icon": os.path.join(addon_dir(), "icon.png"),
            "fanart": os.path.join(addon_dir(), "fanart.jpg"),
        }.get(name, "")

    def getSetting(self, sid):
        return settings().get(sid)

    def getSettingBool(self, sid):
        return settings().get(sid).lower() == "true"

    def getSettingInt(self, sid):
        try:
            return int(settings().get(sid))
        except ValueError:
            return 0

    def getSettingNumber(self, sid):
        try:
            return float(settings().get(sid))
        except ValueError:
            return 0.0

    def getSettingString(self, sid):
        return settings().get(sid)

    def setSetting(self, sid, value):
        settings().set(sid, str(value))

    def setSettingBool(self, sid, value):
        settings().set(sid, "true" if value else "false")

    def setSettingInt(self, sid, value):
        settings().set(sid, str(int(value)))

    def setSettingString(self, sid, value):
        settings().set(sid, str(value))

    def getLocalizedString(self, string_id):
        return ""

    def openSettings(self):
        pass
