# SPDX-License-Identifier: GPL-3.0-or-later
"""Normalizza il risultato grezzo di un broadcaster nel formato che Palinsestra usa."""

from __future__ import annotations

from dataclasses import asdict, dataclass, field
from urllib.parse import parse_qsl, quote

# Video "non trovato" che l'addon mostra al posto di un canale non disponibile.
NOT_FOUND_URLS = ("worldlivetv.github.io/not_found.mp4", "worldlivetv.github.io/unauthorized.mp4")

# Filmato di cortesia che la Rai manda a chi non è in Italia.
WRONG_COUNTRY_URLS = ("/video_no_available.mp4",)

_DRM_SYSTEMS = {
    "com.widevine.alpha": "widevine",
    "com.microsoft.playready": "playready",
    "org.w3.clearkey": "clearkey",
    "com.apple.fps": "fairplay",
}


class EmptyResult(Exception):
    """Il broadcaster non ha trovato uno stream per il canale."""


class WrongCountry(Exception):
    """L'emittente trasmette, ma non verso il Paese da cui si chiede."""


@dataclass
class Drm:
    # widevine, playready, clearkey, fairplay o il nome originale se sconosciuto.
    system: str
    # Stringa "license key" in stile InputStream Adaptive, così come arriva dall'addon.
    license_key: str


@dataclass
class ResolvedStream:
    url: str
    headers: dict[str, str] = field(default_factory=dict)
    # hls, dash oppure None (file o stream progressivo).
    manifest: str | None = None
    verify_tls: bool = True
    drm: Drm | None = None
    title: str = ""
    subtitles: list[str] = field(default_factory=list)
    # Altri URL proposti dal broadcaster (es. più qualità); `url` è il primo.
    alternatives: list[str] = field(default_factory=list)

    @property
    def kodi_url(self) -> str:
        """Forma `url|Header=valore&...` capita da Kodi, VLC (in parte) e dalle playlist M3U."""
        if not self.headers:
            return self.url
        joined = "&".join(f"{k}={quote(v, safe='')}" for k, v in self.headers.items())
        return f"{self.url}|{joined}"

    def to_json(self) -> dict:
        data = asdict(self)
        data["kodi_url"] = self.kodi_url
        return data


def split_kodi_url(url: str) -> tuple[str, dict[str, str]]:
    """`url|User-Agent=x&Referer=y` → (`url`, header)."""
    base, sep, tail = url.partition("|")
    if not sep:
        return url, {}
    return base, dict(parse_qsl(tail, keep_blank_values=True))


def _manifest(declared: str, url: str) -> str | None:
    declared = (declared or "").lower()
    if declared in ("mpd", "dash"):
        return "dash"
    if declared in ("hls", "m3u8"):
        return "hls"
    path = url.split("?", 1)[0].lower()
    if path.endswith(".mpd"):
        return "dash"
    if path.endswith((".m3u8", ".m3u")):
        return "hls"
    return None


def _headers(value) -> dict[str, str]:
    if isinstance(value, dict):
        return {str(k): str(v) for k, v in value.items() if v is not None}
    if isinstance(value, str) and value:
        return dict(parse_qsl(value.lstrip("|"), keep_blank_values=True))
    return {}


def normalize(raw: dict | None, extra_headers: str = "") -> ResolvedStream:
    """Da `BroadcasterResult` (serializzato dal worker) a `ResolvedStream`."""
    if not raw:
        raise EmptyResult("nessun risultato dal broadcaster")

    urls = raw.get("Url")
    if not urls and raw.get("PlayableMediaItems"):
        urls = [i.get("Link") for i in raw["PlayableMediaItems"] if isinstance(i, dict)]
    if isinstance(urls, str):
        urls = [urls]
    urls = [u for u in (urls or []) if isinstance(u, str) and u.strip()]
    urls = [u for u in urls if not any(nf in u for nf in NOT_FOUND_URLS)]
    if not urls:
        raise EmptyResult("canale non disponibile")
    if any(blocked in urls[0] for blocked in WRONG_COUNTRY_URLS):
        raise WrongCountry("l'emittente trasmette solo verso il suo Paese")

    url, headers = split_kodi_url(urls[0].strip())
    alternatives = [split_kodi_url(u.strip())[0] for u in urls[1:]]
    headers = {
        **_headers(raw.get("ManifestHeaders")),
        **_headers(raw.get("StreamHeaders")),
        **headers,
        **_headers(extra_headers),
    }
    user_agent = raw.get("UserAgent")
    if isinstance(user_agent, str) and user_agent:
        headers["User-Agent"] = user_agent

    verify_tls = raw.get("VerifyPeer") is not False
    if str(headers.pop("verifypeer", "")).lower() == "false":
        verify_tls = False

    drm = None
    license_key = raw.get("LicenseKey") or ""
    if license_key:
        license_type = raw.get("LicenseType") or "com.widevine.alpha"
        drm = Drm(_DRM_SYSTEMS.get(license_type, license_type), license_key)

    subtitles = raw.get("Subtitles") or []
    if isinstance(subtitles, str):
        subtitles = [subtitles]
    return ResolvedStream(
        url=url,
        headers=headers,
        manifest=_manifest(raw.get("ManifestType", ""), url),
        verify_tls=verify_tls,
        drm=drm,
        title=str(raw.get("Title") or ""),
        subtitles=[str(s) for s in subtitles if s],
        alternatives=alternatives,
    )
