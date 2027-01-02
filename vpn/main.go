// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// palinsestra-vpn carries part of Palinsestra's traffic inside a VPN (WireGuard or OpenVPN) without
// touching the computer's network: it opens an HTTP proxy on 127.0.0.1 and what goes through it
// comes out of the tunnel. The tunnel connects at the first request and disconnects by itself when
// it is no longer needed.
//
// The app starts it, one per configuration. It receives a JSON line from the input (never the
// configuration on the command line or in a file: it contains the private key), writes a JSON line
// per event and closes when the input closes.
//
//	{"config": "[Interface]…"}                 opens the proxy
//	{"config": "[Interface]…", "check": true}  only checks
//	{"config": "client…", "username": "…", "password": "…", "block": true}
//
// After the first line: {"connect": true} connects right away (one already connected stays as it is),
// {"connect": false} disconnects.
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
	// Not a VPN: the installer for TVs (install.go).
	Install bool `json:"install"`
}

type command struct {
	Connect *bool `json:"connect"`
}

// summary describes a configuration without its keys.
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
	// With the VPN down the normal network is being used.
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
		return fail(tr("invalid request", "richiesta non valida"))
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
		return fail(tr("a local port cannot be opened", "non riesco ad aprire una porta locale"))
	}
	defer listener.Close()
	about.Event, about.Port = "ready", listener.Addr().(*net.TCPAddr).Port
	if encoder.Encode(about) != nil {
		return 1
	}
	link := newLink(p, req.Block)
	defer link.close()
	go func() { _ = serveProxy(listener, link.Dial) }()

	// The app has closed, even badly: no orphan tunnels.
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
			if *c.Connect {
				link.connect()
			} else {
				link.sleep()
			}
		}
	}()
	watch(ctx, link, func(e statusEvent) { _ = encoder.Encode(e) })
	return 0
}

// watch keeps the connection alive and reports its state.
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
