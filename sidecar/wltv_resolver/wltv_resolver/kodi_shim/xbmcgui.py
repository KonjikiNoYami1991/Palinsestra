# SPDX-License-Identifier: GPL-3.0-or-later
"""Imitazione minima del modulo `xbmcgui` di Kodi (vedi `_kodi.py`).

Le finestre di dialogo non sono interattive: `select` sceglie la prima voce,
le domande rispondono "no", gli avvisi vengono raccolti in `_kodi.messages`.
"""

from _kodi import Stub, messages, module_getattr

NOTIFICATION_INFO, NOTIFICATION_WARNING, NOTIFICATION_ERROR = "info", "warning", "error"
INPUT_ALPHANUM, INPUT_NUMERIC, INPUT_DATE, INPUT_TIME, INPUT_IPADDRESS, INPUT_PASSWORD = range(6)

__getattr__ = module_getattr(__name__)


class ListItem:
    def __init__(self, label="", label2="", path="", offscreen=False):
        self._label, self._label2, self._path = label, label2, path
        self.properties, self.info, self.art = {}, {}, {}
        self.subtitles, self.mimetype = [], ""

    def getLabel(self):
        return self._label

    def setLabel(self, label):
        self._label = label

    def getLabel2(self):
        return self._label2

    def setLabel2(self, label):
        self._label2 = label

    def getPath(self):
        return self._path

    def setPath(self, path):
        self._path = path

    def setProperty(self, key, value):
        self.properties[key.lower()] = value

    def getProperty(self, key):
        return self.properties.get(key.lower(), "")

    def setInfo(self, kind, values):
        self.info.update(values or {})

    def setArt(self, values):
        self.art.update(values or {})

    def setSubtitles(self, subs):
        self.subtitles = list(subs or [])

    def setMimeType(self, mimetype):
        self.mimetype = mimetype

    def setContentLookup(self, enable):
        pass

    def getVideoInfoTag(self):
        return Stub()

    def __getattr__(self, name):
        if name.startswith("__"):
            raise AttributeError(name)
        return Stub()


class Dialog:
    def select(self, heading, items, *args, **kwargs):
        return 0 if items else -1

    def multiselect(self, heading, items, *args, **kwargs):
        return [0] if items else None

    def contextmenu(self, items):
        return 0 if items else -1

    def yesno(self, *args, **kwargs):
        return False

    def yesnocustom(self, *args, **kwargs):
        return -1

    def ok(self, heading, message="", *args, **kwargs):
        messages.append(str(message or heading))
        return True

    def notification(self, heading, message="", *args, **kwargs):
        messages.append(str(message or heading))

    def textviewer(self, heading, text, *args, **kwargs):
        pass

    def input(self, *args, **kwargs):
        return ""

    def numeric(self, *args, **kwargs):
        return ""

    def browse(self, *args, **kwargs):
        return ""

    def browseSingle(self, *args, **kwargs):
        return ""


class DialogProgress(Stub):
    def iscanceled(self):
        return False


class DialogProgressBG(Stub):
    def isFinished(self):
        return True


class Window:
    _props: dict = {}

    def __init__(self, window_id=0):
        pass

    def getProperty(self, key):
        return self._props.get(key, "")

    def setProperty(self, key, value):
        self._props[key] = value

    def clearProperty(self, key):
        self._props.pop(key, None)

    def __getattr__(self, name):
        if name.startswith("__"):
            raise AttributeError(name)
        return Stub()


class WindowDialog(Window):
    pass


class WindowXML(Window):
    def __init__(self, *args, **kwargs):
        pass


class WindowXMLDialog(WindowXML):
    pass
