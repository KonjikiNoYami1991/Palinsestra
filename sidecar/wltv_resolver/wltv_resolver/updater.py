# SPDX-License-Identifier: GPL-3.0-or-later
"""Scarica e installa l'addon WorldLiveTV e il suo hotfix dal repository upstream.

Struttura della cartella (`<cache>/wltv`):
    runtime/<versione>+<hotfix>/   copia pronta (addon + hotfix sovrapposto)
    current.json                   quale copia usare (scritto in modo atomico)
Se un aggiornamento fallisce, `current.json` non cambia: resta l'ultima copia valida.
Controlli: MD5 di `addons.xml` e dello zip (pubblicati dal repository), zip senza
percorsi assoluti, `..` o collegamenti, limiti di dimensione.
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
    """Aggiornamento non riuscito: la copia installata resta quella di prima."""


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
    """Certificati del sistema più quelli di `requests` (certifi), se ci sono.

    Il Python di python.org sul Mac parte senza certificati: con i soli suoi l'addon non si
    scaricherebbe mai, e nessun canale si aprirebbe.
    """
    context = ssl.create_default_context()
    try:
        import certifi

        context.load_verify_locations(certifi.where())
    except (ImportError, OSError):
        pass
    return context


def fetch(url: str, limit: int = MAX_DOWNLOAD, timeout: float = 30) -> bytes:
    """Scarica un file (http/https/file) rifiutando quelli troppo grandi."""
    if not url.startswith(("https://", "http://", "file://")):
        raise UpdateError(f"schema non supportato: {url}")
    req = urllib.request.Request(url, headers={"User-Agent": _USER_AGENT})
    try:
        with urllib.request.urlopen(req, timeout=timeout, context=_tls()) as resp:
            data = resp.read(limit + 1)
    except OSError as exc:
        raise UpdateError(f"download non riuscito: {url}: {exc}") from exc
    if len(data) > limit:
        raise UpdateError(f"file troppo grande: {url}")
    return data


def _md5_ok(data: bytes, md5_text: bytes) -> bool:
    expected = md5_text.decode("ascii", errors="replace").strip().split()[:1]
    return bool(expected) and hashlib.md5(data).hexdigest() == expected[0].lower()


class AddonStore:
    def __init__(self, root: Path, repo: str | None = None):
        self.root = Path(root)
        self.repo = (repo or os.environ.get("PALINSESTRA_WLTV_REPO") or DEFAULT_REPO).rstrip("/")

    @property
    def _current_file(self) -> Path:
        return self.root / "current.json"

    def current(self) -> Installed | None:
        """Copia in uso, oppure `None` se non c'è (o è stata cancellata)."""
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

    # --- Aggiornamento -------------------------------------------------------

    def latest(self) -> tuple[str, dict | None]:
        """Versione dell'addon pubblicata e hotfix più recente per quella versione."""
        xml_data = fetch(f"{self.repo}/addons.xml")
        md5 = fetch(f"{self.repo}/addons.xml.md5", limit=1024)
        if not _md5_ok(xml_data, md5):
            raise UpdateError("addons.xml: MD5 non corrispondente")
        try:
            root = ET.fromstring(xml_data)
        except ET.ParseError as exc:
            raise UpdateError(f"addons.xml non valido: {exc}") from exc
        node = next((a for a in root.iter("addon") if a.get("id") == ADDON_ID), None)
        version = node.get("version", "") if node is not None else ""
        if not _VERSION.match(version):
            raise UpdateError("versione dell'addon mancante o non valida")

        hotfix = None
        try:
            entries = json.loads(fetch(f"{self.repo}/{HOTFIX_DIR}/hotfix.json", limit=1024 * 1024))
        except (UpdateError, ValueError):
            entries = []  # nessun hotfix pubblicato (o illeggibile): si usa l'addon com'è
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

    def update(self, force: bool = False) -> dict:
        """Installa l'ultima versione. Restituisce `{"status": ..., "installed": ...}`."""
        version, hotfix = self.latest()
        number = hotfix["hotfix"] if hotfix else 0
        current = self.current()
        if not force and current and (current.version, current.hotfix) == (version, number):
            return {"status": "up_to_date", "installed": asdict(current)}

        zip_url = f"{self.repo}/{ADDON_ID}/{ADDON_ID}-{version}.zip"
        addon_zip = fetch(zip_url)
        if not _md5_ok(addon_zip, fetch(zip_url + ".md5", limit=1024)):
            raise UpdateError("zip dell'addon: MD5 non corrispondente")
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
                    raise UpdateError(f"addon incompleto: manca {required}")
            target = runtime / f"{version}+{number}"
            if target.exists():
                shutil.rmtree(target)
            addon_root.rename(target)
        finally:
            shutil.rmtree(work, ignore_errors=True)

        installed = Installed(version, number, str(target), time.time())
        tmp = self._current_file.with_suffix(".tmp")
        tmp.write_text(json.dumps(asdict(installed)), encoding="utf-8")
        os.replace(tmp, self._current_file)
        self._prune(keep={target, Path(current.path) if current else target})
        return {"status": "updated", "installed": asdict(installed)}

    def _prune(self, keep: set[Path]) -> None:
        """Tiene la copia nuova e la precedente (per un eventuale ritorno indietro)."""
        for path in (self.root / "runtime").iterdir():
            if path.is_dir() and path not in keep and not path.name.startswith(".install-"):
                shutil.rmtree(path, ignore_errors=True)


def _extract(data: bytes, dest: Path, must_have: str | None) -> Path:
    """Estrae uno zip in modo sicuro e restituisce la cartella radice dell'addon."""
    import io

    try:
        archive = zipfile.ZipFile(io.BytesIO(data))
    except zipfile.BadZipFile as exc:
        raise UpdateError(f"zip non valido: {exc}") from exc
    infos = archive.infolist()
    if len(infos) > MAX_FILES or sum(i.file_size for i in infos) > MAX_UNPACKED:
        raise UpdateError("zip troppo grande")
    dest.mkdir(parents=True)
    for info in infos:
        name = PurePosixPath(info.filename.replace("\\", "/"))
        if name.is_absolute() or ".." in name.parts or (name.parts and ":" in name.parts[0]):
            raise UpdateError(f"percorso non ammesso nello zip: {info.filename}")
        if stat.S_ISLNK(info.external_attr >> 16):
            raise UpdateError(f"collegamento non ammesso nello zip: {info.filename}")
        target = dest.joinpath(*name.parts)
        if info.is_dir():
            target.mkdir(parents=True, exist_ok=True)
            continue
        target.parent.mkdir(parents=True, exist_ok=True)
        with archive.open(info) as src, open(target, "wb") as out:
            shutil.copyfileobj(src, out)

    # La radice è l'unica cartella di primo livello (il nome cambia tra addon e hotfix).
    entries = [p for p in dest.iterdir() if not p.name.startswith(".")]
    root = entries[0] if len(entries) == 1 and entries[0].is_dir() else dest
    if must_have and not (root / must_have).is_file():
        raise UpdateError(f"zip senza {must_have}")
    return root


def _overlay(src: Path, dst: Path) -> None:
    """Copia l'hotfix sopra l'addon, saltando i file nascosti (es. `.gitconfig`)."""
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
