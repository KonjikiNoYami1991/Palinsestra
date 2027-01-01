# SPDX-License-Identifier: GPL-3.0-or-later
import json
import os
import subprocess
import sys
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
from pathlib import Path
from urllib.parse import quote

from tests.support import write_repo
from wltv_resolver.resolver import Resolver
from wltv_resolver.server import Updater, make_server
from wltv_resolver.updater import AddonStore, UpdateError

TOKEN = "segreto"
P = "plugin://plugin.video.wltvhelper/play/"


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


class ServerTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        tmp = Path(tempfile.mkdtemp())
        cls.repo_dir = tmp / "repo"
        store = AddonStore(tmp / "store", repo=write_repo(cls.repo_dir))
        resolver = Resolver(store, tmp / "profile", timeout=10, deny=set())
        cls.updater = Updater(store, resolver, interval=0)
        cls.httpd = make_server(resolver, cls.updater, TOKEN)
        cls.base = f"http://127.0.0.1:{cls.httpd.server_address[1]}"
        threading.Thread(target=cls.httpd.serve_forever, daemon=True).start()
        cls.opener = urllib.request.build_opener(_NoRedirect)

    @classmethod
    def tearDownClass(cls):
        cls.httpd.shutdown()
        cls.httpd.server_close()

    def call(self, path, method="GET", auth=True):
        req = urllib.request.Request(self.base + path, method=method)
        if auth:
            req.add_header("Authorization", f"Bearer {TOKEN}")
        try:
            with self.opener.open(req, timeout=20) as resp:
                return resp.status, json.loads(resp.read() or b"{}"), resp.headers
        except urllib.error.HTTPError as err:
            return err.code, json.loads(err.read() or b"{}"), err.headers

    def test_flow(self):
        status, body, _ = self.call("/health", auth=False)
        self.assertEqual((status, body["addon"]), (200, None))
        self.assertEqual(self.call("/v1/resolve?url=" + quote(P + "fake/x"))[0], 503)
        self.assertEqual(self.call("/v1/update", "POST", auth=False)[0], 401)
        status, body, _ = self.call("/v1/update", "POST")
        self.assertEqual((status, body["status"]), (200, "updated"))
        self.assertEqual(
            self.call("/health", auth=False)[1]["addon"], {"version": "1.0.0", "hotfix": 7}
        )

        self.assertEqual(self.call("/v1/resolve?url=x", auth=False)[0], 401)
        self.assertEqual(self.call("/v1/resolve?url=x&token=sbagliato", auth=False)[0], 401)
        status, body, _ = self.call("/v1/resolve?url=" + quote(P + "fake/Rai 1"))
        self.assertEqual(status, 200)
        self.assertEqual(body["url"], "https://cdn.example/Rai_1/0/index.m3u8")
        self.assertIn("|", body["kodi_url"])
        self.assertEqual(self.call("/v1/resolve?url=" + quote("http://x"))[0], 400)

        # /play: redirect only if the stream needs neither headers nor DRM.
        status, _, headers = self.call(
            f"/v1/play?token={TOKEN}&url=" + quote(P + "player/x"), auth=False
        )
        self.assertEqual((status, headers["Location"]), (302, "https://cdn.example/p.ts"))
        status, body, _ = self.call("/v1/play?url=" + quote(P + "fake/x"))
        self.assertEqual((status, body["error"]), (409, "needs_resolve"))
        self.assertEqual(self.call("/altro")[0], 404)

        self.assertEqual(self.call("/v1/unprotected", auth=False)[0], 401)
        self.assertIn("fake", self.call("/v1/unprotected")[1]["broadcasters"])
        # WorldLiveTV lists: the add-on gives the list and the addresses, not Palinsestra.
        self.assertEqual(self.call("/v1/lists", auth=False)[0], 401)
        status, body, _ = self.call("/v1/lists")
        self.assertEqual(status, 200)
        self.assertEqual([x["id"] for x in body["lists"]], ["tv", "radio"])
        self.assertEqual(body["lists"][0]["name"], "Canali TV")
        self.assertEqual(
            body["lists"][0]["groups"],
            [{"id": "g1", "name": "Nazionali"}, {"id": "g2", "name": "reg"}],
        )
        self.assertEqual(
            self.call("/v1/lists/url?pick=tv")[1]["url"], "https://liste.example/tv/tv/list.m3u8?"
        )
        self.assertEqual(
            self.call("/v1/lists/url?pick=tv:g1,g2&pick=radio")[1]["url"],
            "https://liste.example/tv/all/groups/merge.m3u8?tv=g1,g2&radio=*",
        )
        self.assertEqual(self.call("/v1/lists/url")[0], 400)


class AddonTest(ServerTest):
    """Version, update and going back, from the API."""

    def test_flow(self):
        for method, path in [("GET", "/v1/addon"), ("POST", "/v1/rollback")]:
            self.assertEqual(self.call(path, method, auth=False)[0], 401)
        self.assertIsNone(self.call("/v1/addon")[1]["installed"])
        self.assertEqual(self.call("/v1/rollback", "POST")[0], 502)
        self.call("/v1/update", "POST")
        write_repo(self.repo_dir, hotfix=8)
        status, body, _ = self.call("/v1/update", "POST")
        self.assertEqual((status, body["status"]), (200, "updated"))
        self.assertEqual(body["installed"]["hotfix"], 8)
        self.assertEqual(body["previous"], {"version": "1.0.0", "hotfix": 7})
        self.assertNotIn("path", body["installed"])

        link = "/v1/resolve?url=" + quote(P + "count/x")
        self.assertEqual(self.call(link)[1]["url"], self.call(link)[1]["url"])  # cached
        before = self.call(link)[1]["url"]
        status, body, _ = self.call("/v1/rollback", "POST")
        self.assertEqual((status, body["installed"]["hotfix"]), (200, 7))
        self.assertEqual(body["skipped"], {"version": "1.0.0", "hotfix": 8})
        self.assertNotEqual(self.call(link)[1]["url"], before)
        self.assertEqual(self.updater.run_once()["status"], "skipped")
        self.assertEqual(self.call("/v1/update", "POST")[1]["installed"]["hotfix"], 8)
        self.assertFalse(self.call("/v1/addon")[1]["updating"])

    def test_tries_again_sooner_after_a_failure(self):
        store = AddonStore(Path(tempfile.mkdtemp()), repo="file:///missing")
        updater = Updater(store, Resolver(store, store.root / "p"), interval=3600)
        self.assertEqual(updater.wait_time(), 3600)
        waits = []
        for _ in range(5):
            with self.assertRaises(UpdateError):
                updater.run_once()
            waits.append(updater.wait_time() / 60)
        self.assertEqual(waits, [5, 10, 20, 40, 60])
        updater.interval = 0  # never, but without an add-on no channel opens
        self.assertEqual(updater.wait_time() / 60, 80)


class ParentTest(unittest.TestCase):
    def test_ends_when_its_input_closes(self):
        with tempfile.TemporaryDirectory() as tmp:
            env = dict(os.environ, PALINSESTRA_DATA_DIR=tmp, PALINSESTRA_CACHE_DIR=tmp)
            env.update(HTTPS_PROXY="http://127.0.0.1:9", https_proxy="http://127.0.0.1:9")
            child = subprocess.Popen(
                [sys.executable, "-m", "wltv_resolver", "serve", "--until-eof"],
                stdin=subprocess.PIPE,
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                env=env,
                cwd=Path(__file__).parent.parent,
                text=True,
            )
            self.assertEqual(json.loads(child.stdout.readline())["event"], "ready")
            self.assertIsNone(child.poll())
            child.stdin.close()
            self.assertEqual(child.wait(timeout=10), 0)
            child.stdout.close()


if __name__ == "__main__":
    unittest.main()
