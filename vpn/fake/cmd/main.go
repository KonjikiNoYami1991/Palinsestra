// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// VPN finta per provare l'app senza abbonamenti:
//
//	go run ./fake/cmd <cartella> <file.conf>
//
// scrive in file.conf la configurazione da importare e pubblica la cartella,
// solo dentro il tunnel, su http://canale.prova.test/ e https://… (con un
// certificato di prova). Invio o fine dell'ingresso per chiudere.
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
