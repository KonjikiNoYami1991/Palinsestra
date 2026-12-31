# SPDX-License-Identifier: GPL-3.0-or-later
import io
import json
import tempfile
import unittest
import zipfile
from pathlib import Path

from tests.support import make_addon_zip, write_repo
from wltv_resolver.updater import AddonStore, UpdateError


class UpdaterTest(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.repo_dir = self.tmp / "repo"

    def store(self, **kw):
        return AddonStore(self.tmp / "store", repo=write_repo(self.repo_dir, **kw))

    def test_install_with_hotfix_overlay(self):
        store = self.store()
        res = store.update()
        self.assertEqual(res["status"], "updated")
        cur = store.current()
        self.assertEqual((cur.version, cur.hotfix, cur.label), ("1.0.0", 7, "1.0.0+7"))
        path = Path(cur.path)
        self.assertEqual((path / "marker.txt").read_text(), "hotfix 7")
        self.assertFalse((path / ".gitconfig").exists())
        self.assertEqual(store.update()["status"], "up_to_date")
        self.assertEqual(store.update(force=True)["status"], "updated")

    def test_new_version_keeps_previous_only(self):
        store = self.store(version="1.0.0")
        store.update()
        first = store.current().path
        write_repo(self.repo_dir, version="1.1.0", hotfix=None)
        store.update()
        cur = store.current()
        self.assertEqual(cur.label, "1.1.0+0")
        self.assertTrue(Path(first).is_dir())  # the previous one stays for a rollback
        write_repo(self.repo_dir, version="1.2.0", hotfix=None)
        store.update()
        self.assertFalse(Path(first).exists())
        self.assertEqual(len(list((self.tmp / "store" / "runtime").iterdir())), 2)

    def test_bad_md5_keeps_last_good_copy(self):
        store = self.store()
        store.update()
        good = store.current()
        write_repo(self.repo_dir, version="2.0.0", bad_md5=True)
        with self.assertRaisesRegex(UpdateError, "MD5"):
            store.update()
        self.assertEqual(store.current(), good)

    def test_unreachable_repo(self):
        store = AddonStore(self.tmp / "store", repo=(self.tmp / "manca").as_uri())
        with self.assertRaises(UpdateError):
            store.update()
        self.assertIsNone(store.current())

    def test_rejects_path_traversal_and_incomplete_zip(self):
        buf = io.BytesIO()
        with zipfile.ZipFile(buf, "w") as z:
            z.writestr("plugin.video.wltvhelper/addon.xml", "<addon/>")
            z.writestr("../evil.py", "x")
        with self.assertRaisesRegex(UpdateError, "path not allowed"):
            self.store(addon_zip=buf.getvalue()).update()
        self.assertFalse((self.tmp / "store" / "evil.py").exists())

        buf = io.BytesIO()
        with zipfile.ZipFile(buf, "w") as z:
            z.writestr("x/addon.xml", "<addon/>")
        with self.assertRaisesRegex(UpdateError, "incomplete addon"):
            self.store(addon_zip=buf.getvalue()).update()
        self.assertEqual(list((self.tmp / "store" / "runtime").iterdir()), [])

    def test_zip_without_top_folder(self):
        # Some zips have the files directly at the root.
        store = self.store(addon_zip=make_addon_zip("1.0.0", top=""))
        store.update()
        self.assertTrue((Path(store.current().path) / "broadcaster" / "fake.py").is_file())

    def test_corrupted_current_json(self):
        store = self.store()
        store.update()
        (self.tmp / "store" / "current.json").write_text("{rotto")
        self.assertIsNone(store.current())
        (self.tmp / "store" / "current.json").write_text(json.dumps({"version": "x"}))
        self.assertIsNone(store.current())


if __name__ == "__main__":
    unittest.main()
