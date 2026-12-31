# SPDX-License-Identifier: GPL-3.0-or-later
"""Link resolution: cache, concurrency limits, isolated worker with timeout."""

from __future__ import annotations

import importlib.util
import json
import os
import re
import subprocess
import sys
import threading
import time
from dataclasses import dataclass
from pathlib import Path
from urllib.parse import unquote

from . import plugin_url
from .result import EmptyResult, ResolvedStream, WrongCountry, normalize
from .updater import AddonStore

_PROXY = re.compile(r"[\w.\-\[\]:]+:\d{1,5}")
_PROXY_NAMES = {"http_proxy", "https_proxy", "all_proxy", "no_proxy"}

_PACKAGE_DIR = Path(__file__).resolve().parent
WORKER = _PACKAGE_DIR / "worker.py"
SHIM_DIR = _PACKAGE_DIR / "kodi_shim"
MAX_REDIRECTS = 3
# Hitches that often pass by themselves: a site that now and then answers with a page instead of the
# data, a dropped connection. It retries once, if the first error was quick.
_HICCUP = re.compile(r"^(JSONDecodeError|ConnectionError|ChunkedEncodingError|SSLError)\b")
_HICCUP_WITHIN = 8.0
# Expiry written in the address, in seconds since 1970 (Akamai: `exp=`; others: `expires=`).
_EXPIRES = re.compile(r"\b(?:exp|expires?|e)=(\d{10})(?!\d)", re.IGNORECASE)
_EXPIRES_MARGIN = 30.0
# Code that may ask for a licence, or that reading alone cannot settle.
_LICENSED = re.compile(r"licen[sc]e|setattr|__dict__|importlib|__import__", re.IGNORECASE)
# YouTube and Twitch channels: whoever asks for the link opens them with their official player.
_OFFICIAL = re.compile(r"plugin://plugin\.video\.(youtube|twitch)/", re.IGNORECASE)


def _seconds_left(url: str) -> float:
    """How long the address can still be reused: many sites write the expiry in it.

    An expired address gives 403, and every new attempt would keep returning the same one.
    """
    ends = [int(t) for t in _EXPIRES.findall(unquote(url))]
    return min(ends) - time.time() - _EXPIRES_MARGIN if ends else float("inf")


def _requests_home() -> str:
    """Folder this process takes `requests` from (empty if it is not there).

    The worker starts isolated (`-I`) and does not see the modules installed only for the user.
    """
    spec = importlib.util.find_spec("requests")
    return str(Path(spec.origin).parent.parent) if spec and spec.origin else ""


class ResolveError(Exception):
    """Error with a stable code, used by the HTTP API and by the app."""

    STATUS = {
        "invalid_url": 400,
        "not_allowed": 403,
        "not_found": 404,
        "timeout": 504,
        "broadcaster_error": 502,
        "other_addon": 422,
        "crash": 502,
        "wrong_country": 451,
        "not_installed": 503,
        "update_failed": 503,
        "busy": 503,
    }

    def __init__(self, code: str, message: str, details: list[str] | None = None):
        super().__init__(message)
        self.code, self.message, self.details = code, message, details or []

    @property
    def http_status(self) -> int:
        return self.STATUS.get(self.code, 500)

    def to_json(self) -> dict:
        return {"error": self.code, "message": self.message, "details": self.details}


@dataclass
class _CacheEntry:
    stream: ResolvedStream
    expires: float


class Resolver:
    def __init__(
        self,
        store: AddonStore,
        profile: Path,
        timeout: float | None = None,
        cache_ttl: float | None = None,
        max_workers: int = 4,
        deny: set[str] | None = None,
        in_process: bool | None = None,
    ):
        env = os.environ
        # On Android there is no Python to start separately: the add-on runs in here.
        self.in_process = (
            env.get("PALINSESTRA_WLTV_INPROCESS") == "1" if in_process is None else in_process
        )
        self.store = store
        self.profile = Path(profile)
        self.timeout = timeout or float(env.get("PALINSESTRA_WLTV_TIMEOUT", "25"))
        self.cache_ttl = (
            cache_ttl
            if cache_ttl is not None
            else float(env.get("PALINSESTRA_WLTV_CACHE_TTL", "60"))
        )
        # Broadcasters excluded by the user (e.g. sources whose rights they are not sure about).
        if deny is None:
            deny = {n.strip().lower() for n in env.get("PALINSESTRA_WLTV_DENY", "").split(",")}
        self.deny = {d for d in deny if d}
        self._cache: dict[tuple[str, str | None], _CacheEntry] = {}
        self._cache_lock = threading.Lock()
        self._key_locks: dict[tuple[str, str | None], threading.Lock] = {}
        self._slots = threading.BoundedSemaphore(max_workers)

    def clear_cache(self) -> None:
        with self._cache_lock:
            self._cache.clear()

    def resolve(self, url: str, proxy: str | None = None) -> ResolvedStream:
        """[proxy] `host:port` only for this request (the channel's VPN); empty = none; `None` =
        the one the sidecar started with."""
        if proxy and not _PROXY.fullmatch(proxy):
            raise ResolveError("invalid_url", "proxy non valido")
        try:
            route = plugin_url.parse(url)
        except plugin_url.InvalidPluginUrl as exc:
            raise ResolveError("invalid_url", str(exc)) from exc
        return self._resolve_route(route, proxy, depth=0)

    def _resolve_route(
        self, route: plugin_url.Route, proxy: str | None, depth: int
    ) -> ResolvedStream:
        if route.broadcaster.lower() in self.deny:
            raise ResolveError("not_allowed", f"broadcaster '{route.broadcaster}' escluso")
        # Seen from another country a channel may have a different address.
        key = (route.key, proxy)
        now = time.monotonic()
        with self._cache_lock:
            entry = self._cache.get(key)
            if entry and entry.expires > now:
                return entry.stream
            lock = self._key_locks.setdefault(key, threading.Lock())
        # Two equal requests at the same time (fast zapping) run a single worker.
        with lock:
            with self._cache_lock:
                entry = self._cache.get(key)
                if entry and entry.expires > time.monotonic():
                    return entry.stream
            started = time.monotonic()
            try:
                raw, messages = self._run_worker(route, proxy)
            except ResolveError as exc:
                if not _HICCUP.match(exc.message) or time.monotonic() - started > _HICCUP_WITHIN:
                    raise
                raw, messages = self._run_worker(route, proxy)
            redirect = (raw or {}).get("RedirectPlugin")
            if redirect:
                if depth >= MAX_REDIRECTS:
                    raise ResolveError("broadcaster_error", "troppi rimandi tra link plugin://")
                try:
                    target = plugin_url.parse(redirect)
                except plugin_url.InvalidPluginUrl as exc:
                    raise ResolveError("broadcaster_error", str(exc)) from exc
                stream = self._resolve_route(target, proxy, depth + 1)
            else:
                try:
                    stream = normalize(raw, route.headers)
                except EmptyResult as exc:
                    raise ResolveError("not_found", str(exc), messages) from exc
                except WrongCountry as exc:
                    raise ResolveError("wrong_country", str(exc), messages) from exc
                if stream.url.lower().startswith("plugin://") and not _OFFICIAL.match(stream.url):
                    # In Kodi another add-on would open it, here nobody does.
                    addon = stream.url[9:].split("/", 1)[0]
                    raise ResolveError(
                        "other_addon",
                        f"il canale si apre solo con un altro addon di Kodi ({addon})",
                    )
            ttl = min(self.cache_ttl, _seconds_left(stream.url))
            if ttl > 0:
                with self._cache_lock:
                    self._cache[key] = _CacheEntry(stream, time.monotonic() + ttl)
            return stream

    def lists(self) -> list[dict]:
        """Lists and groups offered today by WorldLiveTV (the add-on asks its service for
        them)."""
        raw, _ = self._run_worker(plugin_url.Route("lists", "none"), None)
        return list((raw or {}).get("lists") or [])

    def unprotected(self) -> list[str]:
        """Broadcasters whose code never touches a licence: their channels are surely without DRM.

        It only reads the add-on's files: no site is contacted. When in doubt a broadcaster is left
        out, because its channels are only known once opened.
        """
        installed = self.store.current()
        if installed is None:
            raise ResolveError("not_installed", "addon WorldLiveTV non ancora scaricato")
        sources = {
            path.stem: path.read_text(encoding="utf-8", errors="replace")
            for path in (Path(installed.path) / "broadcaster").glob("*.py")
        }
        doubtful = {name for name, text in sources.items() if _LICENSED.search(text)}
        # Those that lean on a doubtful one are doubtful too.
        while more := {
            name
            for name, text in sources.items()
            if name not in doubtful
            and any(re.search(rf"\bimport\b.*\b{other}\b", text) for other in doubtful)
        }:
            doubtful |= more
        return sorted(name for name in sources.keys() - doubtful if not name.startswith("_"))

    def list_url(self, picks: dict[str, list[str]]) -> str:
        """Address of the list with the chosen lists and groups (the add-on composes it)."""
        if not picks:
            raise ResolveError("invalid_url", "nessuna lista scelta")
        raw, _ = self._run_worker(plugin_url.Route("listurl", "none"), None, picks)
        url = (raw or {}).get("url") or ""
        if not url.startswith(("https://", "http://")):
            raise ResolveError("broadcaster_error", "l'addon non ha dato un indirizzo valido")
        return url

    def _run_worker(
        self, route: plugin_url.Route, proxy: str | None, picks: dict | None = None
    ) -> tuple[dict | None, list[str]]:
        installed = self.store.current()
        if installed is None:
            raise ResolveError("not_installed", "addon WorldLiveTV non ancora scaricato")
        if not self._slots.acquire(timeout=self.timeout):
            raise ResolveError("busy", "troppe risoluzioni in corso")
        try:
            return self._spawn(installed.path, route, proxy, picks)
        finally:
            self._slots.release()

    def _spawn(
        self, addon_path: str, route: plugin_url.Route, proxy: str | None, picks: dict | None = None
    ) -> tuple[dict | None, list[str]]:
        self.profile.mkdir(parents=True, exist_ok=True)
        env = dict(os.environ)
        env.update(
            PALINSESTRA_WLTV_PROFILE=str(self.profile),
            PALINSESTRA_WLTV_HOME=str(self.profile / "home"),
            PYTHONIOENCODING="utf-8",
            PALINSESTRA_WLTV_REQUESTS=_requests_home(),
        )
        if proxy is not None:
            for name in [n for n in env if n.lower() in _PROXY_NAMES]:
                del env[name]
            # Without `no_proxy` requests would ask the system (Windows, macOS).
            env["NO_PROXY"] = "localhost,127.0.0.1" if proxy else "*"
            if proxy:
                env["HTTP_PROXY"] = env["HTTPS_PROXY"] = f"http://{proxy}"
                env["http_proxy"] = env["https_proxy"] = f"http://{proxy}"
        payload = {
            "kind": route.kind,
            "broadcaster": route.broadcaster,
            "channel": route.channel,
            "args": list(route.args),
            "headers": route.headers,
            "picks": picks or {},
        }
        if self.in_process:
            return self._reply(self._inside(addon_path, payload, env))
        request = json.dumps(payload)
        cmd = [sys.executable, "-I", str(WORKER), addon_path, str(SHIM_DIR)]
        try:
            proc = subprocess.run(
                cmd,
                input=request,
                capture_output=True,
                text=True,
                encoding="utf-8",
                errors="replace",
                timeout=self.timeout,
                env=env,
                cwd=addon_path,
            )
        except subprocess.TimeoutExpired as exc:
            raise ResolveError("timeout", f"nessuna risposta entro {self.timeout:g} s") from exc
        lines = [line for line in proc.stdout.splitlines() if line.strip()]
        try:
            reply = json.loads(lines[-1])
        except (IndexError, ValueError):
            tail = proc.stderr.strip().splitlines()[-5:]
            raise ResolveError(
                "crash", f"il worker è terminato senza risposta (codice {proc.returncode})", tail
            ) from None
        return self._reply(reply)

    def _inside(self, addon_path: str, payload: dict, env: dict) -> dict:
        """Runs the add-on in this process, in a thread, and waits at most `timeout`.

        A thread cannot be stopped: if a site does not answer it stays waiting on its own, and
        until then the other requests wait their turn.
        """
        from . import worker

        box: list[dict] = []
        thread = threading.Thread(
            target=lambda: box.append(worker.run_inside(addon_path, SHIM_DIR, payload, env)),
            name="wltv-inside",
            daemon=True,
        )
        thread.start()
        thread.join(self.timeout)
        if not box:
            raise ResolveError("timeout", f"nessuna risposta entro {self.timeout:g} s")
        return box[0]

    @staticmethod
    def _reply(reply: dict) -> tuple[dict | None, list[str]]:
        messages = [str(m) for m in reply.get("messages", []) if m]
        if not reply.get("ok"):
            text = f"{reply.get('error', 'Errore')}: {reply.get('message', '')}".strip(": ")
            if reply.get("error") == "LookupError":
                raise ResolveError("not_found", text, messages)
            raise ResolveError("broadcaster_error", text, messages)
        return reply.get("result"), messages
