# SPDX-License-Identifier: GPL-3.0-or-later
import io
import json
import tempfile
import unittest
import zipfile
from pathlib import Path

from tests.support import make_addon_zip, write_repo
from wltv_resolver.updater import AddonStore, UpdateError, _newer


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

    def test_rollback_sets_the_version_aside(self):
        store = self.store(hotfix=7)
        store.update()
        self.assertIsNone(store.previous())
        with self.assertRaisesRegex(UpdateError, "no previous"):
            store.rollback()
        write_repo(self.repo_dir, hotfix=8)
        store.update()
        self.assertEqual(store.previous().label, "1.0.0+7")
        store.update(force=True)  # installing the same one again does not lose the previous
        self.assertEqual(store.previous().label, "1.0.0+7")

        store.rollback()
        self.assertEqual(store.current().label, "1.0.0+7")
        self.assertIsNone(store.previous())
        self.assertEqual(store.skipped(), ("1.0.0", 8))
        self.assertEqual(store.update()["status"], "skipped")
        self.assertEqual(store.current().label, "1.0.0+7")
        # Another instance, as after a restart, still remembers it.
        again = AddonStore(store.root, repo=store.repo)
        self.assertEqual(again.update()["status"], "skipped")

        # By hand it does come back; a newer hotfix alone is enough for the automatic check.
        self.assertEqual(store.update(manual=True)["status"], "updated")
        self.assertEqual((store.current().hotfix, store.skipped()), (8, None))
        store.rollback()
        write_repo(self.repo_dir, hotfix=9)
        self.assertEqual(store.update()["status"], "updated")
        self.assertEqual((store.current().hotfix, store.skipped()), (9, None))
        self.assertEqual(store.previous().label, "1.0.0+7")

    def test_newer(self):
        for a, b in [("1.10.0", "1.9.9"), ("1.2", "1.2~beta"), ("1.2.1", "1.2"), ("2", "1.9")]:
            self.assertTrue(_newer((a, 0), (b, 5)), (a, b))
            self.assertFalse(_newer((b, 5), (a, 0)), (a, b))
        self.assertFalse(_newer(("1.2", 3), ("1.2", 3)))

    def test_copy_installed_before_the_state_existed(self):
        store = self.store(version="1.9.0")
        store.update()
        write_repo(self.repo_dir, version="1.10.0")
        store.update()
        (store.root / "state.json").unlink()
        self.assertEqual(store.previous().label, "1.9.0+7")
        store.update()
        self.assertEqual(store.rollback().label, "1.9.0+7")
        self.assertEqual(store.update()["status"], "skipped")

    def test_last_check_is_remembered(self):
        store = self.store()
        self.assertIsNone(store.status()["checked_at"])
        store.update()
        status = store.status()
        self.assertEqual((status["installed"]["hotfix"], status["error"]), (7, None))
        self.assertGreater(status["checked_at"], 0)
        write_repo(self.repo_dir, version="2.0.0", bad_md5=True)
        with self.assertRaises(UpdateError):
            store.update()
        self.assertIn("MD5", AddonStore(store.root).status()["error"])

    def test_unreadable_hotfix_list_keeps_the_hotfix(self):
        store = self.store()
        store.update()
        (self.repo_dir / "plugin.video.wltvhelper.hotfix" / "hotfix.json").write_text("<html>")
        with self.assertRaisesRegex(UpdateError, "hotfix"):
            store.update()
        self.assertEqual(store.current().label, "1.0.0+7")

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
