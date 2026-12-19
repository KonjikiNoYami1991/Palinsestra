# SPDX-License-Identifier: GPL-3.0-or-later
import unittest

from wltv_resolver.plugin_url import InvalidPluginUrl, is_wltv_url, parse


class PluginUrlTest(unittest.TestCase):
    def test_query_form(self):
        r = parse("plugin://plugin.video.wltvhelper/?play/rai/Rai 1")
        self.assertEqual((r.kind, r.broadcaster, r.channel), ("play", "rai", "Rai 1"))

    def test_path_form_with_encoding(self):
        r = parse("plugin://plugin.video.wltvhelper/play/la7/La7%20d")
        self.assertEqual((r.broadcaster, r.channel), ("la7", "La7 d"))

    def test_case_insensitive_prefix_and_headers(self):
        r = parse("PLUGIN://plugin.video.wltvhelper/play/rai/Rai 2|User-Agent=x")
        self.assertEqual((r.channel, r.headers), ("Rai 2", "User-Agent=x"))
        self.assertNotEqual(r.key, parse("plugin://plugin.video.wltvhelper/play/rai/Rai 2").key)

    def test_youtube(self):
        r = parse("plugin://plugin.video.wltvhelper/play/yt/channel/UC123/Nome")
        self.assertEqual((r.kind, r.args, r.channel), ("youtube", ("channel", "UC123"), "Nome"))
        r = parse("plugin://plugin.video.wltvhelper/play/yt/video/abc")
        self.assertEqual((r.args, r.channel), (("video", "abc"), ""))

    def test_tvchannels(self):
        r = parse("plugin://plugin.video.wltvhelper/play/none/Canale/lista/g1/42")
        self.assertEqual((r.kind, r.args), ("tvchannels", ("lista", "g1", "42")))
        r = parse("plugin://plugin.video.wltvhelper/play/rai/Rai 3/lista/g1/42")
        self.assertEqual((r.kind, r.broadcaster, r.channel), ("play", "rai", "Rai 3"))

    def test_webcam(self):
        r = parse("plugin://plugin.video.wltvhelper/webcam/skylinewebcams/it/lazio/roma/x")
        self.assertEqual((r.broadcaster, r.channel), ("skylinewebcams", "it/lazio/roma/x"))

    def test_rejects(self):
        for bad in (
            "http://example.com/x.m3u8",
            "plugin://plugin.video.altro/play/a/b",
            "plugin://plugin.video.wltvhelper/",
            "plugin://plugin.video.wltvhelper/settings",
            "plugin://plugin.video.wltvhelper/play/../os/x",
            "plugin://plugin.video.wltvhelper/play/os.path/x",
        ):
            with self.subTest(bad=bad), self.assertRaises(InvalidPluginUrl):
                parse(bad)
        self.assertFalse(is_wltv_url("https://x"))


if __name__ == "__main__":
    unittest.main()
