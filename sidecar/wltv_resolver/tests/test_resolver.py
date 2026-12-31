# SPDX-License-Identifier: GPL-3.0-or-later
import tempfile
import threading
import time
import unittest
from pathlib import Path
from unittest import mock

from tests.support import write_repo
from wltv_resolver.resolver import ResolveError, Resolver
from wltv_resolver.updater import AddonStore

P = "plugin://plugin.video.wltvhelper/play/"


class ResolverTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = Path(tempfile.mkdtemp())
        cls.store = AddonStore(cls.tmp / "store", repo=write_repo(cls.tmp / "repo"))
        cls.store.update()

    def resolver(self, **kw):
        kw.setdefault("timeout", 10)
        kw.setdefault("deny", set())
        return Resolver(self.store, Path(tempfile.mkdtemp()), **kw)

    def assertCode(self, code, fn):
        with self.assertRaises(ResolveError) as ctx:
            fn()
        self.assertEqual(ctx.exception.code, code, ctx.exception.message)
        return ctx.exception

    def test_resolves_with_kodi_shim(self):
        s = self.resolver().resolve(P + "fake/Rai 1|X-Link=1")
        self.assertEqual(s.url, "https://cdn.example/Rai_1/0/index.m3u8")
        self.assertEqual(
            s.headers,
            {
                "Origin": "https://example",
                "Referer": "https://example",
                "X-Link": "1",
                "User-Agent": "UA-Finto",
            },
        )
        self.assertEqual((s.manifest, s.title, s.drm), ("hls", "Rai 1", None))

    def test_drm_is_reported(self):
        s = self.resolver().resolve(P + "drm/x")
        self.assertEqual((s.drm.system, s.manifest), ("widevine", "dash"))

    def test_unprotected_broadcasters(self):
        free = self.resolver().unprotected()
        self.assertIn("fake", free)
        self.assertNotIn("drm", free)
        # It imports a broadcaster that uses a licence: only opening it tells.
        self.assertNotIn("viadrm", free)

    def test_youtube_and_player_fallback(self):
        r = self.resolver()
        self.assertEqual(
            r.resolve(P + "yt/video/abc/Nome").url, "https://yt.example/video/abc/Nome"
        )
        self.assertEqual(r.resolve(P + "player/x").url, "https://cdn.example/p.ts")

    def test_errors(self):
        r = self.resolver(timeout=2)
        self.assertCode("invalid_url", lambda: r.resolve("https://example.com"))
        e = self.assertCode("not_found", lambda: r.resolve(P + "empty/x"))
        self.assertIn("Canale non disponibile", e.details)
        self.assertCode("not_found", lambda: r.resolve(P + "inesistente/x"))
        e = self.assertCode("broadcaster_error", lambda: r.resolve(P + "boom/x"))
        self.assertIn("sito cambiato", e.message)
        self.assertCode("crash", lambda: r.resolve(P + "hard/x"))
        self.assertCode("timeout", lambda: r.resolve(P + "slow/x"))

    def test_in_process(self):
        """As on Android: no separate process, and every request starts clean."""
        import os
        import sys

        r = self.resolver(in_process=True, cache_ttl=0)
        before = (dict(os.environ), list(sys.path), list(sys.argv), os.getcwd())
        s = r.resolve(P + "fake/Rai 1|X-Link=1")
        self.assertEqual(s.url, "https://cdn.example/Rai_1/0/index.m3u8")
        self.assertEqual(r.resolve(P + "count/x").url, "https://cdn.example/1.m3u8")
        self.assertEqual(r.resolve(P + "count/x").url, "https://cdn.example/2.m3u8")
        self.assertCode("broadcaster_error", lambda: r.resolve(P + "boom/x"))
        self.assertCode("not_found", lambda: r.resolve(P + "empty/x"))
        self.assertEqual([x["id"] for x in r.lists()], ["tv", "radio"])
        self.assertTrue(r.list_url({"tv": []}).endswith("/tv/list.m3u8?"))
        # Proxy only for that request, then the environment goes back to what it was.
        s = r.resolve(P + "proxy/x", "10.0.0.1:8080")
        self.assertIn("http://10.0.0.1:8080", s.url)
        self.assertEqual(before, (dict(os.environ), list(sys.path), list(sys.argv), os.getcwd()))
        self.assertFalse([m for m in sys.modules if m in ("_kodi", "xbmc", "lib", "broadcaster")])
        slow = self.resolver(in_process=True, timeout=0.5)
        self.assertCode("timeout", lambda: slow.resolve(P + "slow/x"))

    def test_other_addon(self):
        exc = self.assertCode("other_addon", lambda: self.resolver().resolve(P + "other/x"))
        self.assertIn("plugin.video.altro", exc.message)

    def test_official_player(self):
        stream = self.resolver().resolve(P + "tube/x")
        self.assertEqual(stream.url, "plugin://plugin.video.youtube/play/?video_id=M7lc1UVf-VE")

    def test_deny_list(self):
        r = self.resolver(deny={"fake"})
        self.assertCode("not_allowed", lambda: r.resolve(P + "fake/x"))

    def test_not_installed(self):
        r = Resolver(AddonStore(self.tmp / "vuoto"), self.tmp / "p", deny=set())
        self.assertCode("not_installed", lambda: r.resolve(P + "fake/x"))

    def test_cache_and_single_flight(self):
        r = self.resolver(cache_ttl=60)
        results = []
        threads = [
            threading.Thread(target=lambda: results.append(r.resolve(P + "count/x").url))
            for _ in range(4)
        ]
        for t in threads:
            t.start()
        for t in threads:
            t.join()
        self.assertEqual(results, ["https://cdn.example/1.m3u8"] * 4)
        r.clear_cache()
        self.assertEqual(r.resolve(P + "count/x").url, "https://cdn.example/2.m3u8")

    def test_proxy_per_request(self):
        r = self.resolver(cache_ttl=60)
        with mock.patch.dict("os.environ", {"HTTPS_PROXY": "http://casa:1", "NO_PROXY": "x"}):

            def ask(proxy):
                return r.resolve(P + "proxy/x", proxy).url.split("?")[1]

            vpn = "http://127.0.0.1:7"
            self.assertEqual(ask("127.0.0.1:7"), f"{vpn};{vpn};localhost,127.0.0.1")
            self.assertEqual(ask(None).split(";")[1:], ["http://casa:1", "x"])
            self.assertEqual(ask(""), "-;-;*")
        self.assertCode("invalid_url", lambda: r.resolve(P + "proxy/x", "http://a b"))

    def test_retries_a_hiccup_once(self):
        r = self.resolver()
        hiccup = ResolveError("broadcaster_error", "JSONDecodeError: Expecting value")
        with mock.patch.object(r, "_run_worker") as run:
            run.side_effect = [hiccup, ({"Url": "https://cdn.example/a.m3u8"}, [])]
            self.assertEqual(r.resolve(P + "fake/a").url, "https://cdn.example/a.m3u8")
            run.side_effect = hiccup
            self.assertCode("broadcaster_error", lambda: r.resolve(P + "fake/b"))
            self.assertEqual(run.call_count, 4)
            run.side_effect = ResolveError("broadcaster_error", "KeyError: 'x'")
            self.assertCode("broadcaster_error", lambda: r.resolve(P + "fake/c"))
            self.assertEqual(run.call_count, 5)

    def test_cache_ends_before_the_address(self):
        r = self.resolver(cache_ttl=600)
        with mock.patch.object(r, "_run_worker") as run:
            for left, calls in ((20, 2), (300, 1)):
                run.reset_mock()
                url = f"https://cdn.example/a.m3u8?hdnts=st=1~exp={int(time.time()) + left}~hmac=0"
                run.return_value = ({"Url": url}, [])
                r.resolve(P + f"fake/{left}")
                r.resolve(P + f"fake/{left}")
                self.assertEqual(run.call_count, calls)

    def test_no_cache(self):
        r = self.resolver(cache_ttl=0)
        self.assertNotEqual(r.resolve(P + "count/x").url, r.resolve(P + "count/x").url)


if __name__ == "__main__":
    unittest.main()
