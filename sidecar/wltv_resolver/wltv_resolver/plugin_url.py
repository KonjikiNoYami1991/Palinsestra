# SPDX-License-Identifier: GPL-3.0-or-later
"""Lettura dei link `plugin://plugin.video.wltvhelper/...`.

Forme viste nelle playlist (il percorso può stare anche dopo `?`):
- `plugin://plugin.video.wltvhelper/?play/rai/Rai 1`
- `plugin://plugin.video.wltvhelper/play/<broadcaster>/<canale>`
- `plugin://plugin.video.wltvhelper/play/yt/<tipo>/<id>[/<nome>]`
- `plugin://plugin.video.wltvhelper/play/<broadcaster>/<canale>/<lista>/<gruppo>/<id>`
- `plugin://plugin.video.wltvhelper/webcam/<broadcaster>/<paese>/<regione>/<città>/<parte>`
"""

from __future__ import annotations

import re
from dataclasses import dataclass
from urllib.parse import unquote

from . import ADDON_ID

_PREFIX = f"plugin://{ADDON_ID}"
_NAME = re.compile(r"^[A-Za-z0-9_]+$")


class InvalidPluginUrl(ValueError):
    """Il link non è un link WorldLiveTV riconosciuto."""


@dataclass(frozen=True)
class Route:
    """Richiesta di riproduzione già scomposta.

    `kind`: `play` (broadcaster + canale), `youtube` (args = tipo, id, nome)
    oppure `tvchannels` (canale servito dall'API di WorldLiveTV; args = lista, gruppo, id).
    """

    kind: str
    broadcaster: str
    channel: str = ""
    args: tuple[str, ...] = ()
    # Header in stile Kodi scritti dopo `|` (es. `User-Agent=...`), da applicare allo stream.
    headers: str = ""

    @property
    def key(self) -> str:
        """Chiave stabile per la cache."""
        return "\x1f".join((self.kind, self.broadcaster, self.channel, *self.args, self.headers))


def is_wltv_url(url: str) -> bool:
    return url.strip().lower().startswith(_PREFIX.lower())


def parse(url: str) -> Route:
    """Scompone un link; solleva `InvalidPluginUrl` se non è riconosciuto."""
    raw = url.strip()
    if not is_wltv_url(raw):
        raise InvalidPluginUrl("non è un link plugin://plugin.video.wltvhelper/")
    rest = raw[len(_PREFIX) :]
    # Header in stile Kodi (`...|User-Agent=...`): si tengono da parte per lo stream.
    rest, _, headers = rest.partition("|")
    # Il percorso può essere scritto dopo `?` (`/?play/rai/Rai 1`).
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
            # Canale dell'API di WorldLiveTV: lista, gruppo, id (con eventuale `|User-Agent`).
            return Route("tvchannels", "none", args[1], tuple(args[2:5]), headers)
        _check_name(broadcaster)
        return Route("play", broadcaster, args[1], headers=headers)
    if len(args) == 2:
        _check_name(broadcaster)
        return Route("play", broadcaster, args[1], headers=headers)
    raise InvalidPluginUrl(f"percorso non supportato: /{'/'.join(parts)}")


def _check_name(name: str) -> None:
    # Il nome diventa il modulo `broadcaster.<nome>`: niente punti, barre o altro.
    if not _NAME.match(name):
        raise InvalidPluginUrl(f"nome di broadcaster non valido: {name!r}")
