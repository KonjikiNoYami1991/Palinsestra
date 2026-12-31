# SPDX-License-Identifier: GPL-3.0-or-later
"""Fake add-on (written here, not copied from upstream) and local repository for the tests."""

from __future__ import annotations

import hashlib
import io
import json
import zipfile
from pathlib import Path

ADDON_XML = """<?xml version="1.0" encoding="UTF-8"?>
<addon id="plugin.video.wltvhelper" name="Finto" version="{version}" provider-name="test"/>
"""

SETTINGS_XML = """<?xml version="1.0" encoding="utf-8"?>
<settings version="1"><section id="x"><category id="c"><group id="g">
<setting id="quality" type="integer"><default>720</default></setting>
<setting id="old" type="text" default="vecchio"/>
</group></category></section></settings>
"""

RESULT_PY = """
class BroadcasterResult(object):
    Url = None
    UserAgent = None
    VerifyPeer = True
    StreamHeaders = {}
    LicenseKey = ""
    LicenseType = "com.widevine.alpha"
    ManifestType = ""
    PlayableMediaItems = None

    def __getattr__(self, name):
        if name.startswith("__"):
            raise AttributeError(name)
        return ""
"""

# Like the real add-on: the service's address and the way to compose the list are here.
UTILS_PY = """
API_DOMAIN = "https://liste.example/tv"
TAG_ADDON_KODILIST = "kodi"

def apiRequester(par=""):
    assert par == "/all/groups.json", par
    return [
        {"Name": "tv", "DisplayName": "Canali TV", "Enabled": True, "Tags": ["kodi"],
         "Groups": [{"Id": "g1", "Name": "naz", "Description": "Nazionali"},
                    {"Id": "g2", "Name": "reg"}]},
        {"Name": "radio", "Enabled": True, "Tags": ["kodi"], "Groups": []},
        {"Name": "spenta", "Enabled": False, "Tags": ["kodi"]},
        {"Name": "altro", "Enabled": True, "Tags": ["web"]},
    ]

def computeListUrl(selected):
    if len(selected.Lists) == 1 and selected.TypeOfList.name == "Official":
        return f"{API_DOMAIN}/{selected.Lists[0].Id}/list.m3u8?"
    picks = "&".join(f"{l.Id}={','.join(l.Groups)}" for l in selected.Lists)
    return f"{API_DOMAIN}/all/groups/merge.m3u8?{picks}"
"""

CUSTOMLIST_PY = """
from enum import Enum

class ListType(Enum):
    Official = 1
    Personal = 2

class CustomList:
    def __init__(self, Id, Name, TypeOfList, Lists=None):
        self.Id, self.Name, self.TypeOfList, self.Lists = Id, Name, TypeOfList, Lists or []
"""

M3ULIST_PY = """
class M3UList:
    def __init__(self, Id="", Name="", Groups=None):
        self.Id, self.Name, self.Groups = Id, Name, Groups or []
"""

BROADCASTERS = {
    # It uses Kodi's APIs as the real add-on does: settings, dialogs, paths.
    "fake": """
import xbmc, xbmcaddon, xbmcgui, xbmcvfs
from lib.broadcaster_result import BroadcasterResult
from lib import const

def play(channel):
    addon = xbmcaddon.Addon()
    assert addon.getSetting("quality") == "720"
    assert addon.getSetting("old") == "vecchio"
    assert xbmcvfs.translatePath("special://home/addons/plugin.video.wltvhelper/x") \\
        .endswith("/x")
    choice = xbmcgui.Dialog().select("qualità", ["alta", "bassa"])
    xbmc.log("ciao", xbmc.LOGINFO)
    xbmc.SomethingNew().anything(1)  # API di Kodi sconosciuta: non deve fallire
    print("rumore su stdout")
    res = BroadcasterResult()
    name = channel.replace(" ", "_")
    res.Url = f"https://cdn.example/{name}/{choice}/index.m3u8|Referer=https%3A%2F%2Fexample"
    res.UserAgent = True
    res.StreamHeaders = {"Origin": "https://example"}
    res.Title = channel
    return res
""",
    "drm": """
from lib.broadcaster_result import BroadcasterResult

def play(channel):
    res = BroadcasterResult()
    res.Url = "https://cdn.example/live.mpd"
    res.LicenseKey = "https://license.example/wv||R{SSM}|"
    return res
""",
    "viadrm": """
from broadcaster import drm

def play(channel):
    return drm.play(channel)
""",
    "empty": """
import xbmcgui
def play(channel):
    xbmcgui.Dialog().ok("WLTV", "Canale non disponibile")
    return None
""",
    "slow": """
import time
def play(channel):
    time.sleep(30)
""",
    "boom": """
def play(channel):
    raise RuntimeError("sito cambiato")
""",
    "hard": """
import os
def play(channel):
    os._exit(3)
""",
    "proxy": """
import os
from lib.broadcaster_result import BroadcasterResult

def play(channel):
    names = ("http_proxy", "HTTPS_PROXY", "NO_PROXY")
    res = BroadcasterResult()
    res.Url = "https://cdn.example/?" + ";".join(os.environ.get(n, "-") for n in names)
    return res
""",
    "count": """
import os
from lib.broadcaster_result import BroadcasterResult
def play(channel):
    path = os.path.join(os.environ["PALINSESTRA_WLTV_PROFILE"], "count.txt")
    n = int(open(path).read()) + 1 if os.path.exists(path) else 1
    open(path, "w").write(str(n))
    res = BroadcasterResult()
    res.Url = f"https://cdn.example/{n}.m3u8"
    return res
""",
    "player": """
import xbmcgui, xbmcplugin
def play(channel):
    xbmcplugin.setResolvedUrl(0, True, xbmcgui.ListItem(path="https://cdn.example/p.ts"))
""",
    "other": """
def play(channel):
    return "plugin://plugin.video.altro/play/?id=abc"
""",
    "tube": """
def play(channel):
    return "plugin://plugin.video.youtube/play/?video_id=M7lc1UVf-VE"
""",
    "yt": """
from lib.broadcaster_result import BroadcasterResult
def play(chtype, chId, chName):
    res = BroadcasterResult()
    res.Url = f"https://yt.example/{chtype}/{chId}/{chName}"
    return res
""",
}


def make_addon_zip(
    version: str, top: str = "plugin.video.wltvhelper.rel", marker: str = ""
) -> bytes:
    buf = io.BytesIO()
    top = f"{top}/" if top else ""
    with zipfile.ZipFile(buf, "w") as z:
        z.writestr(f"{top}addon.xml", ADDON_XML.format(version=version))
        z.writestr(f"{top}default.py", "raise SystemExit('non va importato')\n")
        z.writestr(f"{top}resources/settings.xml", SETTINGS_XML)
        z.writestr(f"{top}lib/__init__.py", "")
        z.writestr(f"{top}lib/const.py", 'USER_AGENT = "UA-Finto"\n')
        z.writestr(f"{top}lib/broadcaster_result.py", RESULT_PY)
        z.writestr(f"{top}lib/utils.py", UTILS_PY)
        z.writestr(f"{top}lib/customlist.py", CUSTOMLIST_PY)
        z.writestr(f"{top}lib/m3u/__init__.py", "")
        z.writestr(f"{top}lib/m3u/m3ulist.py", M3ULIST_PY)
        z.writestr(f"{top}broadcaster/__init__.py", "")
        z.writestr(f"{top}marker.txt", "addon")
        for name, code in BROADCASTERS.items():
            z.writestr(f"{top}broadcaster/{name}.py", code)
    return buf.getvalue()


def make_hotfix_zip(marker: str) -> bytes:
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as z:
        z.writestr("plugin.video.wltvhelper/marker.txt", marker)
        z.writestr("plugin.video.wltvhelper/.gitconfig", "[user]\n")
    return buf.getvalue()


def write_repo(
    root: Path,
    version: str = "1.0.0",
    hotfix: int | None = 7,
    bad_md5: bool = False,
    addon_zip: bytes | None = None,
) -> str:
    """Creates a Kodi-style repository on disk and returns its `file://` URL."""
    root.mkdir(parents=True, exist_ok=True)
    xml = (
        '<?xml version="1.0"?>\n<addons>\n'
        '<addon id="repository.altro" version="9.9.9"/>\n'
        f'<addon id="plugin.video.wltvhelper" version="{version}"/>\n</addons>\n'
    ).encode()
    (root / "addons.xml").write_bytes(xml)
    (root / "addons.xml.md5").write_text(hashlib.md5(xml).hexdigest())
    zdir = root / "plugin.video.wltvhelper"
    zdir.mkdir(exist_ok=True)
    data = addon_zip if addon_zip is not None else make_addon_zip(version)
    (zdir / f"plugin.video.wltvhelper-{version}.zip").write_bytes(data)
    digest = "0" * 32 if bad_md5 else hashlib.md5(data).hexdigest()
    (zdir / f"plugin.video.wltvhelper-{version}.zip.md5").write_text(digest)
    hdir = root / "plugin.video.wltvhelper.hotfix"
    hdir.mkdir(exist_ok=True)
    entries = []
    if hotfix is not None:
        (hdir / f"hotfix-{version}.zip").write_bytes(make_hotfix_zip(f"hotfix {hotfix}"))
        entries = [
            {"destination": "0.0.1", "hotfix": 999, "filename": "vecchio.zip"},
            {"destination": version, "hotfix": hotfix, "filename": f"hotfix-{version}.zip"},
        ]
    (hdir / "hotfix.json").write_text(json.dumps(entries))
    return root.resolve().as_uri()
