// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

//go:build noinstaller

package main

import (
	"bufio"
	"encoding/json"
)

// L'app della TV LG porta con sé solo la VPN: installare non tocca a lei.
func runInstaller(_ *bufio.Reader, encoder *json.Encoder) int {
	_ = encoder.Encode(map[string]string{"event": "error", "message": "qui non si installa"})
	return 1
}
