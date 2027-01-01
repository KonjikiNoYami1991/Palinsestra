# SPDX-License-Identifier: GPL-3.0-or-later
"""Normalises a broadcaster's raw result into the format Palinsestra uses."""

from __future__ import annotations

from dataclasses import asdict, dataclass, field
from urllib.parse import parse_qsl, quote

# "Not found" videos the add-on shows in place of an unavailable channel.
NOT_FOUND_URLS = ("worldlivetv.github.io/not_found.mp4", "worldlivetv.github.io/unauthorized.mp4")

# Courtesy clip Rai sends to those who are not in Italy.
WRONG_COUNTRY_URLS = ("/video_no_available.mp4",)

_DRM_SYSTEMS = {
    "com.widevine.alpha": "widevine",
    "com.microsoft.playready": "playready",
    "org.w3.clearkey": "clearkey",
    "com.apple.fps": "fairplay",
}


class EmptyResult(Exception):
    """The broadcaster did not find a stream for the channel."""


class WrongCountry(Exception):
    """The broadcaster is on air, but not towards the country the request comes from."""


@dataclass
class Drm:
    # widevine, playready, clearkey, fairplay or the original name if unknown.
    system: str
    # "License key" string in InputStream Adaptive style, just as it comes from the add-on.
    license_key: str


@dataclass
class ResolvedStream:
    url: str
    headers: dict[str, str] = field(default_factory=dict)
    # hls, dash or None (file or progressive stream).
    manifest: str | None = None
    verify_tls: bool = True
    drm: Drm | None = None
    title: str = ""
    subtitles: list[str] = field(default_factory=list)
    # Other URLs offered by the broadcaster (e.g. several qualities); `url` is the first.
    alternatives: list[str] = field(default_factory=list)

    @property
    def kodi_url(self) -> str:
        """`url|Header=value&...` form understood by Kodi, VLC (in part) and M3U playlists."""
        if not self.headers:
            return self.url
        joined = "&".join(f"{k}={quote(v, safe='')}" for k, v in self.headers.items())
        return f"{self.url}|{joined}"

    def to_json(self) -> dict:
        data = asdict(self)
        data["kodi_url"] = self.kodi_url
        return data


def split_kodi_url(url: str) -> tuple[str, dict[str, str]]:
    """`url|User-Agent=x&Referer=y` → (`url`, headers)."""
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
    """From `BroadcasterResult` (serialised by the worker) to `ResolvedStream`."""
    if not raw:
        raise EmptyResult("no result from the broadcaster")

    urls = raw.get("Url")
    if not urls and raw.get("PlayableMediaItems"):
        urls = [i.get("Link") for i in raw["PlayableMediaItems"] if isinstance(i, dict)]
    if isinstance(urls, str):
        urls = [urls]
    urls = [u for u in (urls or []) if isinstance(u, str) and u.strip()]
    urls = [u for u in urls if not any(nf in u for nf in NOT_FOUND_URLS)]
    if not urls:
        raise EmptyResult("channel not available")
    if any(blocked in urls[0] for blocked in WRONG_COUNTRY_URLS):
        raise WrongCountry("the broadcaster only transmits to its own country")

    url, headers = split_kodi_url(urls[0].strip())
    alternatives = [split_kodi_url(u.strip())[0] for u in urls[1:]]
    headers = {
        **_headers(raw.get("ManifestHeaders")),
        **_headers(raw.get("StreamHeaders")),
        **headers,
        **_headers(extra_headers),
    }
    # Copied by the add-on from a browser. How to compress is up to whoever opens the stream: if it is
    # asked for in its place, the playlist arrives compressed to a player that does not expect it.
    headers = {k: v for k, v in headers.items() if k.lower() != "accept-encoding"}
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
