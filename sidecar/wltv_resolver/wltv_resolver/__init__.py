# SPDX-License-Identifier: GPL-3.0-or-later
"""Palinsestra's WorldLiveTV sidecar.

Resolves the `plugin://plugin.video.wltvhelper/...` links of the WorldLiveTV playlists into
playable URLs, running the "broadcasters" of the official add-on (downloaded from the upstream
repository) inside an isolated process with a minimal imitation of Kodi.
"""

__version__ = "0.1.0"
ADDON_ID = "plugin.video.wltvhelper"
