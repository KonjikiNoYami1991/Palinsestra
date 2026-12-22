# SPDX-License-Identifier: GPL-3.0-or-later
"""Imitazione minima del modulo `xbmcvfs` di Kodi (vedi `_kodi.py`)."""

import os
import shutil

from _kodi import module_getattr, translate_path

__getattr__ = module_getattr(__name__)


def translatePath(path):
    return translate_path(path)


def exists(path):
    return os.path.exists(translate_path(path))


def mkdir(path):
    try:
        os.mkdir(translate_path(path))
        return True
    except OSError:
        return False


def mkdirs(path):
    os.makedirs(translate_path(path), exist_ok=True)
    return True


def delete(path):
    try:
        os.remove(translate_path(path))
        return True
    except OSError:
        return False


def rmdir(path, force=False):
    try:
        if force:
            shutil.rmtree(translate_path(path))
        else:
            os.rmdir(translate_path(path))
        return True
    except OSError:
        return False


def copy(src, dst):
    try:
        shutil.copyfile(translate_path(src), translate_path(dst))
        return True
    except OSError:
        return False


def rename(src, dst):
    try:
        os.replace(translate_path(src), translate_path(dst))
        return True
    except OSError:
        return False


def listdir(path):
    path = translate_path(path)
    dirs, files = [], []
    for name in sorted(os.listdir(path)):
        (dirs if os.path.isdir(os.path.join(path, name)) else files).append(name)
    return dirs, files


class File:
    def __init__(self, path, mode="r"):
        binary = "b" in mode
        real = "wb" if "w" in mode else "rb"
        self._binary = binary
        self._f = open(translate_path(path), real)

    def read(self, *args):
        data = self._f.read(*args)
        return data if self._binary else data.decode("utf-8", errors="replace")

    def readBytes(self, *args):
        return self._f.read(*args)

    def write(self, data):
        self._f.write(data.encode("utf-8") if isinstance(data, str) else data)
        return True

    def size(self):
        return os.fstat(self._f.fileno()).st_size

    def close(self):
        self._f.close()

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.close()
