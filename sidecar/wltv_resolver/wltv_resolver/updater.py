# SPDX-License-Identifier: GPL-3.0-or-later
"""Downloads and installs the WorldLiveTV add-on and its hotfix from the upstream repository.

Structure of the folder (`<cache>/wltv`):
    runtime/<version>+<hotfix>/    ready copy (add-on + hotfix on top)
    current.json                   which copy to use (written atomically)
    state.json                     previous copy, version set aside, outcome of the last check
Going back to the previous copy sets the newer one aside: the automatic check skips it until
something newer comes out, or until the person asks for the update.
If an update fails, `current.json` does not change: the last valid copy stays. Checks: MD5 of
`addons.xml` and of the zip (published by the repository), zip without absolute paths, `..` or
links, size limits.
"""

from __future__ import annotations

import hashlib
import json
import os
import re
import shutil
import ssl
import stat
import tempfile
import time
import urllib.request
import xml.etree.ElementTree as ET
import zipfile
from dataclasses import asdict, dataclass
from pathlib import Path, PurePosixPath

from . import ADDON_ID

DEFAULT_REPO = "https://worldlivetv.github.io/repo"
HOTFIX_DIR = f"{ADDON_ID}.hotfix"
MAX_DOWNLOAD = 50 * 1024 * 1024
MAX_UNPACKED = 200 * 1024 * 1024
MAX_FILES = 5000
_VERSION = re.compile(r"^[0-9A-Za-z.~+-]{1,40}$")
_USER_AGENT = "Palinsestra-wltv-resolver"


class UpdateError(Exception):
    """Failed update: the installed copy stays the previous one."""


@dataclass(frozen=True)
class Installed:
    version: str
    hotfix: int
    path: str
    installed_at: float

    @property
    def label(self) -> str:
        return f"{self.version}+{self.hotfix}"


def _tls() -> ssl.SSLContext:
    """The system's certificates plus those of `requests` (certifi), if any.

    The Python from python.org on the Mac starts without certificates: with its own alone the
    add-on would never be downloaded, and no channel would open.
    """
    context = ssl.create_default_context()
    try:
        import certifi

        context.load_verify_locations(certifi.where())
    except (ImportError, OSError):
        pass
    return context


def fetch(url: str, limit: int = MAX_DOWNLOAD, timeout: float = 30) -> bytes:
    """Downloads a file (http/https/file) refusing those that are too large."""
    if not url.startswith(("https://", "http://", "file://")):
        raise UpdateError(f"scheme not supported: {url}")
    req = urllib.request.Request(url, headers={"User-Agent": _USER_AGENT})
    try:
        with urllib.request.urlopen(req, timeout=timeout, context=_tls()) as resp:
            data = resp.read(limit + 1)
    except OSError as exc:
        raise UpdateError(f"download failed: {url}: {exc}") from exc
    if len(data) > limit:
        raise UpdateError(f"file troppo grande: {url}")
    return data


def _md5_ok(data: bytes, md5_text: bytes) -> bool:
    expected = md5_text.decode("ascii", errors="replace").strip().split()[:1]
    return bool(expected) and hashlib.md5(data).hexdigest() == expected[0].lower()


def _newer(a: tuple[str, int], b: tuple[str, int]) -> bool:
    """Whether (version, hotfix) `a` comes after `b`: 1.10 > 1.9, 1.2~beta < 1.2."""

    def key(release: tuple[str, int]):
        parts = re.findall(r"\d+|[^\d.+-]+", release[0])
        return [(2, int(p), "") if p.isdigit() else (0, 0, p) for p in parts] + [(1, 0, "")]

    return (key(a), a[1]) > (key(b), b[1])


class AddonStore:
    def __init__(self, root: Path, repo: str | None = None):
        self.root = Path(root)
        self.repo = (repo or os.environ.get("PALINSESTRA_WLTV_REPO") or DEFAULT_REPO).rstrip("/")

    @property
    def _current_file(self) -> Path:
        return self.root / "current.json"

    def current(self) -> Installed | None:
        """Copy in use, or `None` if there is none (or it was deleted)."""
        try:
            data = json.loads(self._current_file.read_text(encoding="utf-8"))
            installed = Installed(
                str(data["version"]),
                int(data["hotfix"]),
                str(data["path"]),
                float(data["installed_at"]),
            )
        except (OSError, ValueError, KeyError, TypeError):
            return None
        if not (Path(installed.path) / "broadcaster").is_dir():
            return None
        return installed

    # --- State: previous copy, version set aside, last check --------------

    @property
    def _state_file(self) -> Path:
        return self.root / "state.json"

    def _state(self) -> dict:
        try:
            data = json.loads(self._state_file.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            return {}
        return data if isinstance(data, dict) else {}

    def _write(self, path: Path, data: dict) -> None:
        self.root.mkdir(parents=True, exist_ok=True)
        tmp = path.with_suffix(".tmp")
        tmp.write_text(json.dumps(data), encoding="utf-8")
        os.replace(tmp, path)

    def _remember(self, **changes) -> None:
        self._write(self._state_file, {**self._state(), **changes})

    def previous(self) -> Installed | None:
        """The copy `rollback` would go back to, or `None`."""
        current, state = self.current(), self._state()
        if current is None:
            return None
        found = None
        if "previous" in state:
            try:
                found = Installed(**state["previous"])
            except TypeError:
                return None
        else:  # installed before the state existed: it is the other folder, if older
            for path in (self.root / "runtime").iterdir():
                version, _, hotfix = path.name.rpartition("+")
                if not _VERSION.match(version) or not hotfix.isdigit():
                    continue
                release = (version, int(hotfix))
                if _newer((current.version, current.hotfix), release):
                    found = Installed(*release, str(path), path.stat().st_mtime)
        if found is None or Path(found.path) == Path(current.path):
            return None
        return found if (Path(found.path) / "broadcaster").is_dir() else None

    def skipped(self) -> tuple[str, int] | None:
        """Version the person went back from: the automatic check does not install it again."""
        try:
            version, hotfix = self._state()["skipped"]
            return str(version), int(hotfix)
        except (KeyError, TypeError, ValueError):
            return None

    def status(self) -> dict:
        """What the interfaces show (no paths)."""

        def release(version: str, hotfix: int) -> dict:
            return {"version": version, "hotfix": hotfix}

        current, previous, skipped = self.current(), self.previous(), self.skipped()
        state = self._state()
        return {
            "installed": current
            and {**release(current.version, current.hotfix), "installed_at": current.installed_at},
            "previous": previous and release(previous.version, previous.hotfix),
            "skipped": skipped and release(*skipped),
            "checked_at": state.get("checked_at"),
            "error": state.get("error"),
        }

    def rollback(self) -> Installed:
        """Goes back to the previous copy and sets the present one aside."""
        current, previous = self.current(), self.previous()
        if current is None or previous is None:
            raise UpdateError("there is no previous version to go back to")
        try:
            # First the state: if it stopped here, nothing would have changed yet.
            self._remember(previous=asdict(previous), skipped=[current.version, current.hotfix])
            self._write(self._current_file, asdict(previous))
        except OSError as exc:
            raise UpdateError(f"cannot write: {exc}") from exc
        return previous

    # --- Update -------------------------------------------------------

    def latest(self) -> tuple[str, dict | None]:
        """Published version of the add-on and most recent hotfix for that version."""
        xml_data = fetch(f"{self.repo}/addons.xml")
        md5 = fetch(f"{self.repo}/addons.xml.md5", limit=1024)
        if not _md5_ok(xml_data, md5):
            raise UpdateError("addons.xml: MD5 does not match")
        try:
            root = ET.fromstring(xml_data)
        except ET.ParseError as exc:
            raise UpdateError(f"invalid addons.xml: {exc}") from exc
        node = next((a for a in root.iter("addon") if a.get("id") == ADDON_ID), None)
        version = node.get("version", "") if node is not None else ""
        if not _VERSION.match(version):
            raise UpdateError("addon version missing or invalid")

        hotfix = None
        try:
            entries = json.loads(fetch(f"{self.repo}/{HOTFIX_DIR}/hotfix.json", limit=1024 * 1024))
        except (UpdateError, ValueError) as exc:
            current = self.current()
            if current and current.version == version and current.hotfix:
                # Otherwise a passing network fault would take the installed hotfix away.
                raise UpdateError(f"hotfix list not readable: {exc}") from exc
            entries = []  # no hotfix published (or unreadable): the add-on is used as it is
        for entry in entries if isinstance(entries, list) else []:
            if not isinstance(entry, dict) or str(entry.get("destination")) != version:
                continue
            filename = str(entry.get("filename", ""))
            if "/" in filename or "\\" in filename or not filename.endswith(".zip"):
                continue
            try:
                number = int(entry.get("hotfix", 0))
            except (TypeError, ValueError):
                continue
            if hotfix is None or number > hotfix["hotfix"]:
                hotfix = {"hotfix": number, "filename": filename}
        return version, hotfix

    def update(self, force: bool = False, manual: bool = False) -> dict:
        """Installs the latest version. Returns `{"status": ..., "installed": ...}`.

        `manual`: the person asked for it, so the version they had gone back from counts too.
        `force` installs again the version already there.
        """
        try:
            result = self._update(force, manual or force)
            self._remember(checked_at=time.time(), error=None)
        except (UpdateError, OSError) as exc:
            try:
                self._remember(checked_at=time.time(), error=str(exc))
            except OSError:
                pass  # disk full or read-only: the reason is in the exception anyway
            if isinstance(exc, UpdateError):
                raise
            raise UpdateError(f"cannot write: {exc}") from exc
        return result

    def _update(self, force: bool, manual: bool) -> dict:
        version, hotfix = self.latest()
        number = hotfix["hotfix"] if hotfix else 0
        current = self.current()
        if not force and current and (current.version, current.hotfix) == (version, number):
            return {"status": "up_to_date", "installed": asdict(current)}
        skipped = self.skipped()
        if not manual and current and skipped and not _newer((version, number), skipped):
            return {"status": "skipped", "installed": asdict(current)}
        previous = self.previous()

        zip_url = f"{self.repo}/{ADDON_ID}/{ADDON_ID}-{version}.zip"
        addon_zip = fetch(zip_url)
        if not _md5_ok(addon_zip, fetch(zip_url + ".md5", limit=1024)):
            raise UpdateError("addon zip: MD5 does not match")
        hotfix_zip = fetch(f"{self.repo}/{HOTFIX_DIR}/{hotfix['filename']}") if hotfix else None

        runtime = self.root / "runtime"
        runtime.mkdir(parents=True, exist_ok=True)
        work = Path(tempfile.mkdtemp(prefix=".install-", dir=runtime))
        try:
            addon_root = _extract(addon_zip, work / "addon", must_have="addon.xml")
            if hotfix_zip is not None:
                hotfix_root = _extract(hotfix_zip, work / "hotfix", must_have=None)
                _overlay(hotfix_root, addon_root)
            for required in ("broadcaster/__init__.py", "lib/broadcaster_result.py"):
                if not (addon_root / required).is_file():
                    raise UpdateError(f"incomplete addon: missing {required}")
            target = runtime / f"{version}+{number}"
            if target.exists():
                shutil.rmtree(target)
            addon_root.rename(target)
        finally:
            shutil.rmtree(work, ignore_errors=True)

        installed = Installed(version, number, str(target), time.time())
        if current and Path(current.path) != target:
            previous = current
        # First the state, as in `rollback`: previous == current counts as "none".
        self._remember(previous=previous and asdict(previous), skipped=None)
        self._write(self._current_file, asdict(installed))
        self._prune(keep={target} | ({Path(previous.path)} if previous else set()))
        return {"status": "updated", "installed": asdict(installed)}

    def _prune(self, keep: set[Path]) -> None:
        """Keeps the new copy and the previous one (for `rollback`)."""
        for path in (self.root / "runtime").iterdir():
            if path.is_dir() and path not in keep and not path.name.startswith(".install-"):
                shutil.rmtree(path, ignore_errors=True)


def _extract(data: bytes, dest: Path, must_have: str | None) -> Path:
    """Safely extracts a zip and returns the add-on's root folder."""
    import io

    try:
        archive = zipfile.ZipFile(io.BytesIO(data))
    except zipfile.BadZipFile as exc:
        raise UpdateError(f"invalid zip: {exc}") from exc
    infos = archive.infolist()
    if len(infos) > MAX_FILES or sum(i.file_size for i in infos) > MAX_UNPACKED:
        raise UpdateError("zip troppo grande")
    dest.mkdir(parents=True)
    for info in infos:
        name = PurePosixPath(info.filename.replace("\\", "/"))
        if name.is_absolute() or ".." in name.parts or (name.parts and ":" in name.parts[0]):
            raise UpdateError(f"path not allowed in the zip: {info.filename}")
        if stat.S_ISLNK(info.external_attr >> 16):
            raise UpdateError(f"link not allowed in the zip: {info.filename}")
        target = dest.joinpath(*name.parts)
        if info.is_dir():
            target.mkdir(parents=True, exist_ok=True)
            continue
        target.parent.mkdir(parents=True, exist_ok=True)
        with archive.open(info) as src, open(target, "wb") as out:
            shutil.copyfileobj(src, out)

    # The root is the only top-level folder (the name changes between add-on and hotfix).
    entries = [p for p in dest.iterdir() if not p.name.startswith(".")]
    root = entries[0] if len(entries) == 1 and entries[0].is_dir() else dest
    if must_have and not (root / must_have).is_file():
        raise UpdateError(f"zip without {must_have}")
    return root


def _overlay(src: Path, dst: Path) -> None:
    """Copies the hotfix over the add-on, skipping hidden files (e.g. `.gitconfig`)."""
    for path in src.rglob("*"):
        rel = path.relative_to(src)
        if any(part.startswith(".") for part in rel.parts):
            continue
        target = dst / rel
        if path.is_dir():
            target.mkdir(parents=True, exist_ok=True)
        else:
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(path, target)
