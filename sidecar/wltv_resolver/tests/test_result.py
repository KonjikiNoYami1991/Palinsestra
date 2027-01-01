# SPDX-License-Identifier: GPL-3.0-or-later
import unittest

from wltv_resolver.result import EmptyResult, WrongCountry, normalize, split_kodi_url


class ResultTest(unittest.TestCase):
    def test_split_kodi_url(self):
        url, headers = split_kodi_url("https://a/b.m3u8?x=1|User-Agent=Mozilla%2F5.0&Referer=r")
        self.assertEqual(url, "https://a/b.m3u8?x=1")
        self.assertEqual(headers, {"User-Agent": "Mozilla/5.0", "Referer": "r"})

    def test_headers_priority_and_manifest(self):
        s = normalize(
            {
                "Url": "https://a/live.m3u8|Referer=uno",
                "StreamHeaders": {"Referer": "due", "Origin": "o", "verifypeer": "false"},
                "UserAgent": "UA",
            },
            extra_headers="X-Extra=1",
        )
        self.assertEqual(s.url, "https://a/live.m3u8")
        self.assertEqual(
            s.headers, {"Referer": "uno", "Origin": "o", "X-Extra": "1", "User-Agent": "UA"}
        )
        self.assertFalse(s.verify_tls)
        self.assertEqual(s.manifest, "hls")
        self.assertTrue(s.kodi_url.startswith("https://a/live.m3u8|Referer=uno&"))

    def test_compression_is_not_asked_for(self):
        s = normalize(
            {"Url": "https://a/x.m3u8", "StreamHeaders": {"Accept-Encoding": "gzip", "Origin": "o"}}
        )
        self.assertEqual(s.headers, {"Origin": "o"})

    def test_drm_and_dash(self):
        s = normalize({"Url": "https://a/x.mpd", "LicenseKey": "https://lic||R{SSM}|"})
        self.assertEqual((s.manifest, s.drm.system), ("dash", "widevine"))
        s = normalize(
            {
                "Url": "https://a/x",
                "ManifestType": "mpd",
                "LicenseKey": "k",
                "LicenseType": "org.w3.clearkey",
            }
        )
        self.assertEqual((s.manifest, s.drm.system), ("dash", "clearkey"))

    def test_lists_and_playable_items(self):
        s = normalize({"Url": ["https://a/1.ts", "https://a/2.ts|Referer=x"]})
        self.assertEqual(
            (s.url, s.alternatives, s.manifest), ("https://a/1.ts", ["https://a/2.ts"], None)
        )
        s = normalize({"PlayableMediaItems": [{"Link": "https://a/p.m3u8"}]})
        self.assertEqual(s.url, "https://a/p.m3u8")

    def test_wrong_country(self):
        with self.assertRaises(WrongCountry):
            normalize({"Url": "https://rai.example/video_no_available.mp4"})

    def test_empty(self):
        for raw in (None, {}, {"Url": ""}, {"Url": "https://worldlivetv.github.io/not_found.mp4"}):
            with self.subTest(raw=raw), self.assertRaises(EmptyResult):
                normalize(raw)


if __name__ == "__main__":
    unittest.main()
