# SPDX-License-Identifier: GPL-3.0-or-later
"""Reading of the `plugin://plugin.video.wltvhelper/...` links.

Forms seen in playlists (the path can also come after `?`):
- `plugin://plugin.video.wltvhelper/?play/rai/Rai 1`
- `plugin://plugin.video.wltvhelper/play/<broadcaster>/<channel>`
- `plugin://plugin.video.wltvhelper/play/yt/<type>/<id>[/<name>]`
- `plugin://plugin.video.wltvhelper/play/<broadcaster>/<channel>/<list>/<group>/<id>`
- `plugin://plugin.video.wltvhelper/webcam/<broadcaster>/<country>/<region>/<city>/<part>`
"""

from __future__ import annotations

import re
from dataclasses import dataclass
from urllib.parse import unquote

from . import ADDON_ID

_PREFIX = f"plugin://{ADDON_ID}"
_NAME = re.compile(r"^[A-Za-z0-9_]+$")


class InvalidPluginUrl(ValueError):
    """The link is not a recognised WorldLiveTV link."""


@dataclass(frozen=True)
class Route:
    """Playback request already broken down.

    `kind`: `play` (broadcaster + channel), `youtube` (args = type, id, name) or `tvchannels`
    (channel served by the WorldLiveTV API; args = list, group, id).
    """

    kind: str
    broadcaster: str
    channel: str = ""
    args: tuple[str, ...] = ()
    # Kodi-style headers written after `|` (e.g. `User-Agent=...`), to be applied to the stream.
    headers: str = ""

    @property
    def key(self) -> str:
        """Stable key for the cache."""
        return "\x1f".join((self.kind, self.broadcaster, self.channel, *self.args, self.headers))


def is_wltv_url(url: str) -> bool:
    return url.strip().lower().startswith(_PREFIX.lower())


def parse(url: str) -> Route:
    """Breaks down a link; raises `InvalidPluginUrl` if it is not recognised."""
    raw = url.strip()
    if not is_wltv_url(raw):
        raise InvalidPluginUrl("non è un link plugin://plugin.video.wltvhelper/")
    rest = raw[len(_PREFIX) :]
    # Kodi-style headers (`...|User-Agent=...`): they are kept aside for the stream.
    rest, _, headers = rest.partition("|")
    # The path may be written after `?` (`/?play/rai/Rai 1`).
    if rest.startswith("/?"):
        rest = "/" + rest[2:]
    elif rest.startswith("?"):
        rest = "/" + rest[1:]
    parts = [unquote(p) for p in rest.strip("/").split("/")]
    if not parts or not parts[0]:
        raise InvalidPluginUrl("link senza percorso")
    head, args = parts[0].lower(), parts[1:]

    if head == "webcam" and len(args) == 5:
        _check_name(args[0])
        return Route("play", args[0], "/".join(args[1:]), headers=headers)
    if head != "play" or len(args) < 2:
        raise InvalidPluginUrl(f"percorso non supportato: /{'/'.join(parts)}")

    broadcaster = args[0]
    if broadcaster == "yt" and len(args) in (3, 4):
        return Route("youtube", "yt", args[3] if len(args) == 4 else "", tuple(args[1:3]), headers)
    if len(args) == 5:
        if broadcaster in ("none", ""):
            # Channel of the WorldLiveTV API: list, group, id (with an optional `|User-Agent`).
            return Route("tvchannels", "none", args[1], tuple(args[2:5]), headers)
        _check_name(broadcaster)
        return Route("play", broadcaster, args[1], headers=headers)
    if len(args) == 2:
        _check_name(broadcaster)
        return Route("play", broadcaster, args[1], headers=headers)
    raise InvalidPluginUrl(f"percorso non supportato: /{'/'.join(parts)}")


def _check_name(name: str) -> None:
    # The name becomes the module `broadcaster.<name>`: no dots, slashes or anything else.
    if not _NAME.match(name):
        raise InvalidPluginUrl(f"nome di broadcaster non valido: {name!r}")
