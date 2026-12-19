# SPDX-License-Identifier: GPL-3.0-or-later
"""Sidecar WorldLiveTV di Palinsestra.

Risolve i link `plugin://plugin.video.wltvhelper/...` delle playlist WorldLiveTV
in URL riproducibili, eseguendo i "broadcaster" dell'addon ufficiale (scaricato
dal repository upstream) dentro un processo isolato con un'imitazione minima di Kodi.
"""

__version__ = "0.1.0"
ADDON_ID = "plugin.video.wltvhelper"
