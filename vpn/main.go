// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// palinsestra-vpn porta parte del traffico di Palinsestra dentro una VPN
// (WireGuard o OpenVPN) senza toccare la rete del computer: apre un proxy HTTP
// su 127.0.0.1 e quello che ci passa esce dal tunnel. Il tunnel si collega
// alla prima richiesta e si scollega da solo quando non serve più.
//
// Lo avvia l'app, uno per configurazione. Riceve una riga JSON dall'ingresso
// (mai la configurazione sulla riga di comando o in un file: contiene la chiave
// privata), scrive una riga JSON per evento e si chiude quando l'ingresso si
// chiude.
//
//	{"config": "[Interface]…"}                 apre il proxy
//	{"config": "[Interface]…", "check": true}  controlla e basta
//	{"config": "client…", "username": "…", "password": "…", "block": true}
//
// Dopo la prima riga: {"connect": true} collega subito, {"connect": false}
// scollega.
package main

import (
	"bufio"
	"context"
	"encoding/json"
	"io"
	"net"
	"net/netip"
	"os"
	"time"
)

type request struct {
	Config   string `json:"config"`
	Username string `json:"username"`
	Password string `json:"password"`
	Block    bool   `json:"block"`
	Check    bool   `json:"check"`
	// Non una VPN: l'installatore per le TV (install.go).
	Install bool `json:"install"`
}

type command struct {
	Connect *bool `json:"connect"`
}

// summary descrive una configurazione senza le sue chiavi.
type summary struct {
	Event    string         `json:"event"`
	Kind     string         `json:"kind"`
	Login    bool           `json:"login"`
	Port     int            `json:"port,omitempty"`
	Endpoint string         `json:"endpoint"`
	Full     bool           `json:"full"`
	Private  []netip.Prefix `json:"private"`
}

type statusEvent struct {
	Event string `json:"event"`
	Status
	// Con la VPN giù si sta usando la rete normale.
	Direct bool `json:"direct"`
}

func main() { os.Exit(run(os.Stdin, os.Stdout)) }

func run(in io.Reader, out io.Writer) int {
	encoder := json.NewEncoder(out)
	fail := func(message string) int {
		_ = encoder.Encode(map[string]string{"event": "error", "message": message})
		return 1
	}
	reader := bufio.NewReader(in)
	line, err := reader.ReadBytes('\n')
	var req request
	if err != nil && len(line) == 0 || json.Unmarshal(line, &req) != nil {
		return fail("richiesta non valida")
	}
	if req.Install {
		return runInstaller(reader, encoder)
	}
	p, err := makePlan(req.Config, req.Username, req.Password)
	if err != nil {
		return fail(err.Error())
	}
	about := summary{Kind: p.kind, Login: p.login, Endpoint: p.endpoint, Full: p.full, Private: p.private}
	if req.Check {
		about.Event = "checked"
		_ = encoder.Encode(about)
		return 0
	}
	listener, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		return fail("non riesco ad aprire una porta locale")
	}
	defer listener.Close()
	about.Event, about.Port = "ready", listener.Addr().(*net.TCPAddr).Port
	if encoder.Encode(about) != nil {
		return 1
	}
	link := newLink(p, req.Block)
	defer link.close()
	go func() { _ = serveProxy(listener, link.Dial) }()

	// L'app si è chiusa, anche male: niente tunnel orfani.
	ctx, cancel := context.WithCancel(context.Background())
	go func() {
		defer cancel()
		for {
			line, err := reader.ReadBytes('\n')
			if err != nil {
				return
			}
			var c command
			if json.Unmarshal(line, &c) != nil || c.Connect == nil {
				continue
			}
			link.sleep()
			if *c.Connect {
				link.wake()
			}
		}
	}()
	watch(ctx, link, func(e statusEvent) { _ = encoder.Encode(e) })
	return 0
}

// watch tiene vivo il collegamento e ne racconta lo stato.
func watch(ctx context.Context, l *Link, emit func(statusEvent)) {
	const report = 5 * time.Second
	ticker := time.NewTicker(time.Second)
	defer ticker.Stop()
	var last statusEvent
	var reported time.Time
	for {
		now := time.Now()
		l.tick(now)
		l.mu.Lock()
		changed := l.changed
		l.mu.Unlock()
		e := statusEvent{Event: "status"}
		e.Status, e.Direct = l.current()
		if e.State != last.State || e.Problem != last.Problem || e.Direct != last.Direct ||
			e.State != "idle" && now.Sub(reported) >= report {
			emit(e)
			last, reported = e, now
		}
		select {
		case <-ctx.Done():
			return
		case <-changed:
		case <-ticker.C:
		}
	}
}
