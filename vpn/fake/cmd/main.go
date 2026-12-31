// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Fake VPN to try the app without subscriptions:
//
// 	go run ./fake/cmd <folder> <file.conf>
//
// it writes the configuration to import into file.conf and publishes the folder, only inside the
// tunnel, on http://canale.prova.test/ and https://… (with a test certificate). Enter or end of
// input to close.
package main

import (
	"fmt"
	"log"
	"net/http"
	"net/http/httptest"
	"os"
	"time"

	"palinsestra/vpn/fake"
)

func main() {
	if len(os.Args) < 3 {
		log.Fatal("uso: go run ./fake/cmd <cartella> <file.conf> [openvpn]")
	}
	open := fake.Start
	if len(os.Args) > 3 {
		open = fake.StartOpenVPN
	}
	s, err := open()
	if err != nil {
		log.Fatal(err)
	}
	files := http.FileServer(http.Dir(os.Args[1]))
	handler := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		fmt.Println(time.Now().Format("15:04:05"), r.Proto, r.Method, r.TLS != nil, r.URL)
		files.ServeHTTP(w, r)
	})
	plain, err := s.Listen(80)
	if err != nil {
		log.Fatal(err)
	}
	go func() { log.Fatal(http.Serve(plain, handler)) }()
	secure, err := s.Listen(443)
	if err != nil {
		log.Fatal(err)
	}
	site := httptest.NewUnstartedServer(handler)
	site.Listener.Close()
	site.Listener = secure
	site.StartTLS()
	if err := os.WriteFile(os.Args[2], []byte(s.Config("0.0.0.0/0, ::/0")), 0o600); err != nil {
		log.Fatal(err)
	}
	fmt.Println("pronta")
	_, _ = os.Stdin.Read(make([]byte, 1))
}
