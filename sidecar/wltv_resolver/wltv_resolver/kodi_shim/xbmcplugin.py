# SPDX-License-Identifier: GPL-3.0-or-later
"""Imitazione minima del modulo `xbmcplugin` di Kodi (vedi `_kodi.py`).

`setResolvedUrl` e `addDirectoryItem` vengono registrati: il worker li usa se un
broadcaster passa direttamente dal lettore invece di restituire il risultato.
"""

from _kodi import module_getattr

__getattr__ = module_getattr(__name__)

resolved = []
directory = []


def setResolvedUrl(handle, succeeded, listitem):
    resolved.append((bool(succeeded), listitem))


def addDirectoryItem(handle, url, listitem, isFolder=False, totalItems=0):
    directory.append((url, listitem, bool(isFolder)))
    return True


def addDirectoryItems(handle, items, totalItems=0):
    for item in items:
        addDirectoryItem(handle, *item)
    return True


def endOfDirectory(*args, **kwargs):
    pass


def setContent(*args, **kwargs):
    pass


def setPluginCategory(*args, **kwargs):
    pass


def addSortMethod(*args, **kwargs):
    pass
