# SPDX-License-Identifier: GPL-3.0-or-later
"""Risoluzione dei link: cache, limiti di concorrenza, worker isolato con timeout."""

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
# Intoppi che spesso passano da soli: un sito che ogni tanto risponde con una pagina invece
# dei dati, un collegamento caduto. Si riprova una volta, se il primo errore è stato rapido.
_HICCUP = re.compile(r"^(JSONDecodeError|ConnectionError|ChunkedEncodingError|SSLError)\b")
_HICCUP_WITHIN = 8.0
# Scadenza scritta nell'indirizzo, in secondi dal 1970 (Akamai: `exp=`; altri: `expires=`).
_EXPIRES = re.compile(r"\b(?:exp|expires?|e)=(\d{10})(?!\d)", re.IGNORECASE)
_EXPIRES_MARGIN = 30.0
# Canali di YouTube e Twitch: chi chiede il link li apre col loro lettore ufficiale.
_OFFICIAL = re.compile(r"plugin://plugin\.video\.(youtube|twitch)/", re.IGNORECASE)


def _seconds_left(url: str) -> float:
    """Per quanto l'indirizzo si può ancora riusare: molti siti ci scrivono la scadenza.

    Un indirizzo scaduto dà 403, e a ogni nuovo tentativo tornerebbe sempre lo stesso.
    """
    ends = [int(t) for t in _EXPIRES.findall(unquote(url))]
    return min(ends) - time.time() - _EXPIRES_MARGIN if ends else float("inf")


def _requests_home() -> str:
    """Cartella da cui questo processo prende `requests` (vuota se non c'è).

    Il worker parte isolato (`-I`) e non vede i moduli installati solo per l'utente.
    """
    spec = importlib.util.find_spec("requests")
    return str(Path(spec.origin).parent.parent) if spec and spec.origin else ""


class ResolveError(Exception):
    """Errore con un codice stabile, usato dall'API HTTP e dall'app."""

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
        # Su Android non c'è un Python da avviare a parte: l'addon gira qui dentro.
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
        # Broadcaster esclusi dall'utente (es. fonti di cui non è sicuro dei diritti).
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
        """[proxy] `host:porta` solo per questa richiesta (la VPN del canale);
        vuoto = nessuno; `None` = quello con cui è partito il sidecar."""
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
        # Visto da un altro Paese un canale può avere un altro indirizzo.
        key = (route.key, proxy)
        now = time.monotonic()
        with self._cache_lock:
            entry = self._cache.get(key)
            if entry and entry.expires > now:
                return entry.stream
            lock = self._key_locks.setdefault(key, threading.Lock())
        # Due richieste uguali in contemporanea (zapping rapido) eseguono un solo worker.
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
                    # In Kodi lo aprirebbe un altro addon, qui nessuno.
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
        """Liste e gruppi offerti oggi da WorldLiveTV (li chiede l'addon al suo servizio)."""
        raw, _ = self._run_worker(plugin_url.Route("lists", "none"), None)
        return list((raw or {}).get("lists") or [])

    def list_url(self, picks: dict[str, list[str]]) -> str:
        """Indirizzo della lista con le liste e i gruppi scelti (lo compone l'addon)."""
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
            # Senza `no_proxy` requests chiederebbe al sistema (Windows, macOS).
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
        """Esegue l'addon in questo processo, in un thread, e aspetta al più `timeout`.

        Un thread non si può fermare: se un sito non risponde resta in attesa da solo, e
        fino ad allora le altre richieste aspettano il loro turno.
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
