# SPDX-License-Identifier: GPL-3.0-or-later
"""Command line of the sidecar.

    python -m wltv_resolver serve [--host 127.0.0.1] [--port 0]
    python -m wltv_resolver resolve 'plugin://plugin.video.wltvhelper/?play/rai/Rai 1'
    python -m wltv_resolver update [--force]

`serve` writes a JSON line `{"event": "ready", "port": ..., ...}` to stdout as soon as it is
listening: the app reads it to know where to connect. If the token does not come from
`PALINSESTRA_WLTV_TOKEN`, it generates one and includes it in the line.
"""

from __future__ import annotations

import argparse
import json
import logging
import os
import secrets
import sys
import threading

from . import paths
from .resolver import ResolveError, Resolver
from .server import Updater, make_server
from .updater import AddonStore, UpdateError


def _build():
    store = AddonStore(paths.addon_store_dir())
    resolver = Resolver(store, paths.profile_dir())
    return store, resolver


def _leave_at_eof() -> None:
    while sys.stdin.buffer.read(4096):
        pass
    os._exit(0)  # an add-on waiting for a site must not hold the process


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="wltv_resolver", description=__doc__.splitlines()[0])
    parser.add_argument("--debug", action="store_true", help="detailed logs on stderr")
    sub = parser.add_subparsers(dest="cmd", required=True)
    serve = sub.add_parser("serve", help="starts the HTTP API")
    serve.add_argument("--host", default=os.environ.get("PALINSESTRA_WLTV_HOST", "127.0.0.1"))
    serve.add_argument(
        "--port", type=int, default=int(os.environ.get("PALINSESTRA_WLTV_PORT", "0"))
    )
    serve.add_argument(
        "--update-hours", type=float, default=6.0, help="interval between checks (0 = never)"
    )
    serve.add_argument(
        "--until-eof",
        action="store_true",
        help="ends when its input closes: whoever started it is no longer there",
    )
    resolve = sub.add_parser("resolve", help="resolves a link and prints the JSON")
    resolve.add_argument("url")
    update = sub.add_parser("update", help="downloads the latest version of the addon")
    update.add_argument("--force", action="store_true")
    args = parser.parse_args(argv)

    logging.basicConfig(
        level=logging.DEBUG if args.debug else logging.INFO,
        stream=sys.stderr,
        format="%(asctime)s %(levelname)s %(message)s",
    )
    if args.debug:
        os.environ["PALINSESTRA_WLTV_DEBUG"] = "1"
    store, resolver = _build()

    if args.cmd == "update":
        try:
            print(json.dumps(store.update(force=args.force, manual=True)))
            return 0
        except UpdateError as exc:
            print(json.dumps({"error": "update_failed", "message": str(exc)}))
            return 1

    if args.cmd == "resolve":
        if store.current() is None:
            try:
                store.update()
            except UpdateError as exc:
                print(json.dumps({"error": "update_failed", "message": str(exc)}))
                return 1
        try:
            print(json.dumps(resolver.resolve(args.url).to_json(), ensure_ascii=False))
            return 0
        except ResolveError as exc:
            print(json.dumps(exc.to_json(), ensure_ascii=False))
            return 2

    token = os.environ.get("PALINSESTRA_WLTV_TOKEN", "")
    generated = not token
    token = token or secrets.token_urlsafe(24)
    updater = Updater(store, resolver, interval=max(args.update_hours, 0) * 3600)
    httpd = make_server(resolver, updater, token, args.host, args.port)
    if args.update_hours > 0 or store.current() is None:
        updater.start()
    ready = {"event": "ready", "host": args.host, "port": httpd.server_address[1]}
    if generated:
        ready["token"] = token
    print(json.dumps(ready), flush=True)
    if args.until_eof:
        threading.Thread(target=_leave_at_eof, name="wltv-parent", daemon=True).start()
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        updater.stop()
        httpd.server_close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
