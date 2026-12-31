# SPDX-License-Identifier: GPL-3.0-or-later
"""Minimal imitation of `script.module.routing`: the decorators register and that is all."""

from urllib.parse import quote


class Plugin:
    def __init__(self, base_url=None):
        self.base_url = base_url or "plugin://plugin.video.wltvhelper"
        self.handle = 0
        self.args = {}
        self._routes = []

    def route(self, pattern):
        def decorator(func):
            self._routes.append((pattern, func))
            return func

        return decorator

    def url_for(self, func, *args, **kwargs):
        path = "/".join(quote(str(a), safe="") for a in args)
        return f"{self.base_url}/{getattr(func, '__name__', '')}/{path}".rstrip("/")

    def url_for_path(self, path):
        return f"{self.base_url}/{path.lstrip('/')}"

    def run(self, argv=None):
        pass
