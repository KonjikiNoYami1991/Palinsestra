// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

package main

import (
	"os"
	"strings"
)

// Whoever starts the program says in which language it wants the messages.
var italian = strings.HasPrefix(strings.ToLower(os.Getenv("PALINSESTRA_LANG")), "it")

// tr returns the text in the language asked for.
func tr(en, it string) string {
	if italian {
		return it
	}
	return en
}
