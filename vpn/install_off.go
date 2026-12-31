// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

//go:build noinstaller

package main

import (
	"bufio"
	"encoding/json"
)

// The LG TV app only brings the VPN with it: installing is not its job.
func runInstaller(_ *bufio.Reader, encoder *json.Encoder) int {
	_ = encoder.Encode(map[string]string{"event": "error", "message": tr("installing is not possible here", "qui non si installa")})
	return 1
}
