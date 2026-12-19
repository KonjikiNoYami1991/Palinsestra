# SPDX-License-Identifier: GPL-3.0-or-later
"""Imitazione di `script.module.inputstreamhelper`: in Palinsestra non installa nulla."""


class Helper:
    def __init__(self, protocol=None, drm=None):
        self.protocol, self.drm = protocol, drm

    def check_inputstream(self):
        return False
