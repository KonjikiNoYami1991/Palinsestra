# SPDX-License-Identifier: GPL-3.0-or-later
"""HTTP API of the sidecar.

Endpoints (all GET except the last two):
- `/health`                 state and copy of the add-on in use (no token, no sensitive data)
- `/v1/resolve?url=<link>`  JSON with the resolved stream (`&proxy=host:port`: only for
                            this request; empty = no proxy)
- `/v1/play?url=<link>`     302 redirect to the stream (for external players and for the server);
                            409 if the stream needs headers or DRM: then use `/v1/resolve`
- `/v1/unprotected`         broadcasters whose channels are certainly without DRM (it reads the
                            add-on's code: no channel is opened)
- `/v1/lists`               lists and groups WorldLiveTV offers today (the add-on asks for them)
- `/v1/lists/url?pick=<list>:<group>,<group>`  address of the composed list; `pick` is
                            repeated for each list, without groups the whole list counts
- `/v1/addon`               installed and previous version, version set aside, last check
- `POST /v1/update`         downloads the latest version of the add-on right away (also the one the
                            person had gone back from)
- `POST /v1/rollback`       goes back to the previous version and sets the present one aside
The token goes in the `Authorization: Bearer <token>` header or in the `token` parameter (for
external players, which cannot set headers).
"""

from __future__ import annotations

import hmac
import importlib.util
import json
import logging
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

from . import __version__
from .resolver import ResolveError, Resolver
from .updater import AddonStore, UpdateError

log = logging.getLogger("wltv_resolver")


RETRY_FIRST = 5 * 60.0
RETRY_MAX = 6 * 3600.0


class Updater:
    """Update at start and then periodically, in a background thread.

    After a failure it tries again sooner: 5 minutes, then twice as long each time, up to the
    usual interval.
    """

    def __init__(self, store: AddonStore, resolver: Resolver, interval: float):
        self.store, self.resolver, self.interval = store, resolver, interval
        self.last_error: str | None = None
        self._failures = 0
        self._lock = threading.Lock()
        self._stop = threading.Event()

    def run_once(self, force: bool = False, manual: bool = False) -> dict:
        with self._lock:
            try:
                result = self.store.update(force=force, manual=manual)
            except UpdateError as exc:
                self.last_error = str(exc)
                self._failures += 1
                log.warning("addon update failed: %s", exc)
                raise
            self.last_error = None
            self._failures = 0
            if result["status"] == "updated":
                self.resolver.clear_cache()
                log.info("addon updated to %s", result["installed"]["path"])
            return result

    def rollback(self) -> None:
        with self._lock:
            self.store.rollback()
            self.resolver.clear_cache()
            log.info("went back to the previous addon")

    def status(self) -> dict:
        return {
            **self.store.status(),
            "updating": self._lock.locked(),
            "every_hours": self.interval / 3600,
        }

    def wait_time(self) -> float | None:
        """Seconds until the next check, `None` if there is none."""
        if self._failures and (self.interval > 0 or self.store.current() is None):
            retry = RETRY_FIRST * 2 ** min(self._failures - 1, 20)
            return min(retry, self.interval or RETRY_MAX)
        return self.interval if self.interval > 0 else None

    def start(self) -> None:
        def loop():
            while not self._stop.is_set():
                try:
                    self.run_once()
                except UpdateError:
                    pass
                wait = self.wait_time()
                if wait is None:
                    break  # only the initial check
                self._stop.wait(wait)

        threading.Thread(target=loop, name="wltv-updater", daemon=True).start()

    def stop(self) -> None:
        self._stop.set()


def make_server(
    resolver: Resolver,
    updater: Updater,
    token: str,
    host: str = "127.0.0.1",
    port: int = 0,
) -> ThreadingHTTPServer:
    if not token:
        raise ValueError("the token cannot be empty")

    class Handler(BaseHTTPRequestHandler):
        server_version = f"Palinsestra-wltv/{__version__}"

        def log_message(self, fmt, *args):
            # No query string in the logs: it contains the token.
            log.debug("%s %s", self.command, urlsplit(self.path).path)

        def _send(self, status: int, body: dict | None = None, headers: dict | None = None):
            data = json.dumps(body or {}, ensure_ascii=False).encode("utf-8")
            self.send_response(status)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Cache-Control", "no-store")
            for k, v in (headers or {}).items():
                self.send_header(k, v)
            self.end_headers()
            if self.command != "HEAD":
                self.wfile.write(data)

        def _failed(self, exc: ResolveError):
            # "Still downloading" is only true as long as the download has not failed.
            if exc.code == "not_installed" and updater.last_error:
                exc = ResolveError("update_failed", updater.last_error)
            self._send(exc.http_status, exc.to_json())

        def _authorized(self, query: dict) -> bool:
            given = ""
            auth = self.headers.get("Authorization", "")
            if auth.startswith("Bearer "):
                given = auth[7:].strip()
            elif query.get("token"):
                given = query["token"][0]
            return hmac.compare_digest(given.encode(), token.encode())

        def _health(self):
            current = updater.store.current()
            self._send(
                200,
                {
                    "ok": True,
                    "version": __version__,
                    # The add-on needs it: without it, no channel opens.
                    "requests": importlib.util.find_spec("requests") is not None,
                    "python_ok": sys.version_info >= (3, 10),
                    "addon": (
                        {"version": current.version, "hotfix": current.hotfix} if current else None
                    ),
                    "update_error": updater.last_error,
                },
            )

        def do_HEAD(self):
            self.do_GET()

        def do_GET(self):
            parts = urlsplit(self.path)
            query = parse_qs(parts.query, keep_blank_values=True)
            if parts.path == "/health":
                return self._health()
            if parts.path == "/v1/addon":
                if not self._authorized(query):
                    return self._send(401, {"error": "unauthorized", "message": "missing token"})
                return self._send(200, updater.status())
            if parts.path in ("/v1/lists", "/v1/lists/url", "/v1/unprotected"):
                if not self._authorized(query):
                    return self._send(401, {"error": "unauthorized", "message": "missing token"})
                try:
                    if parts.path == "/v1/lists":
                        return self._send(200, {"lists": resolver.lists()})
                    if parts.path == "/v1/unprotected":
                        return self._send(200, {"broadcasters": resolver.unprotected()})
                    picks: dict[str, list[str]] = {}
                    for pick in query.get("pick", []):
                        name, _, groups = pick.partition(":")
                        if name:
                            picks[name] = [g for g in groups.split(",") if g]
                    return self._send(200, {"url": resolver.list_url(picks)})
                except ResolveError as exc:
                    return self._failed(exc)
                except Exception:
                    log.exception("unexpected error")
                    return self._send(500, {"error": "internal", "message": "internal error"})
            if parts.path not in ("/v1/resolve", "/v1/play"):
                return self._send(404, {"error": "not_found", "message": "unknown endpoint"})
            if not self._authorized(query):
                return self._send(401, {"error": "unauthorized", "message": "missing token"})
            url = (query.get("url") or [""])[0]
            try:
                stream = resolver.resolve(url, query.get("proxy", [None])[0])
            except ResolveError as exc:
                return self._failed(exc)
            except Exception:  # an unexpected error must not bring the server down
                log.exception("unexpected error")
                return self._send(500, {"error": "internal", "message": "internal error"})
            if parts.path == "/v1/resolve":
                return self._send(200, stream.to_json())
            if stream.headers or stream.drm:
                return self._send(
                    409,
                    {
                        "error": "needs_resolve",
                        "message": "the stream needs headers or DRM: use /v1/resolve",
                    },
                )
            self._send(302, {"url": stream.url}, {"Location": stream.url})

        def do_POST(self):
            parts = urlsplit(self.path)
            if parts.path not in ("/v1/update", "/v1/rollback"):
                return self._send(404, {"error": "not_found", "message": "unknown endpoint"})
            if not self._authorized(parse_qs(parts.query)):
                return self._send(401, {"error": "unauthorized", "message": "missing token"})
            force = parse_qs(parts.query).get("force", ["0"])[0] == "1"
            try:
                if parts.path == "/v1/rollback":
                    updater.rollback()
                    return self._send(200, updater.status())
                result = updater.run_once(force=force, manual=True)
                self._send(200, {"status": result["status"], **updater.status()})
            except UpdateError as exc:
                self._send(502, {"error": "update_failed", "message": str(exc)})

    httpd = ThreadingHTTPServer((host, port), Handler)
    httpd.daemon_threads = True
    return httpd
