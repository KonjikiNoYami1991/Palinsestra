// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// palinsestra-vpn porta il traffico di Palinsestra dentro un tunnel WireGuard
// senza toccare la rete del computer: apre un proxy HTTP su 127.0.0.1 e tutto
// quello che ci passa esce dal tunnel.
//
// Lo avvia l'app. Riceve una riga JSON dall'ingresso (mai la configurazione
// sulla riga di comando o in un file: contiene la chiave privata), scrive una
// riga JSON per evento e si chiude quando l'ingresso si chiude.
//
//	{"config": "[Interface]…"}                 collega
//	{"config": "[Interface]…", "check": true}  controlla e basta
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
	Config string `json:"config"`
	Check  bool   `json:"check"`
}

// summary descrive una configurazione senza le sue chiavi.
type summary struct {
	Event    string         `json:"event"`
	Message  string         `json:"message,omitempty"`
	Port     int            `json:"port,omitempty"`
	Endpoint string         `json:"endpoint"`
	Full     bool           `json:"full"`
	Private  []netip.Prefix `json:"private"`
}

type statusEvent struct {
	Event string `json:"event"`
	Status
	Problem string `json:"problem,omitempty"`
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
	config, err := parseConfig(req.Config)
	if err != nil {
		return fail(err.Error())
	}
	about := summary{
		Endpoint: config.Peers[0].Endpoint,
		Full:     config.full(),
		Private:  config.privateRanges(),
	}
	if req.Check {
		about.Event = "checked"
		_ = encoder.Encode(about)
		return 0
	}
	tunnel, err := openTunnel(config)
	if err != nil {
		return fail(err.Error())
	}
	defer tunnel.Close()
	listener, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		return fail("non riesco ad aprire una porta locale")
	}
	defer listener.Close()
	about.Event, about.Port = "ready", listener.Addr().(*net.TCPAddr).Port
	if encoder.Encode(about) != nil {
		return 1
	}
	go func() { _ = serveProxy(listener, tunnel.Dial) }()

	// L'app si è chiusa, anche male: niente tunnel orfani.
	ctx, cancel := context.WithCancel(context.Background())
	go func() {
		_, _ = io.Copy(io.Discard, reader)
		cancel()
	}()
	watch(ctx, tunnel, func(e statusEvent) { _ = encoder.Encode(e) })
	return 0
}

// watch racconta lo stato e, finché il tunnel non c'è, ricomincia da capo la
// ricerca del server.
func watch(ctx context.Context, t *Tunnel, emit func(statusEvent)) {
	const every, report, again = time.Second, 5 * time.Second, 15 * time.Second
	ticker := time.NewTicker(every)
	defer ticker.Stop()
	var last statusEvent
	var reported, tried time.Time
	problem := ""
	resolve := func() {
		look, cancel := context.WithTimeout(ctx, 10*time.Second)
		defer cancel()
		problem, tried = "", time.Now()
		if err := t.resolveEndpoints(look); err != nil {
			problem = err.Error()
		}
	}
	resolve()
	for {
		now := time.Now()
		e := statusEvent{Event: "status", Status: t.Status(now), Problem: problem}
		if e.State != "up" && now.Sub(tried) > again {
			t.rebind()
			resolve()
			e.Problem = problem
		}
		if e.State != last.State || e.Problem != last.Problem || now.Sub(reported) >= report {
			emit(e)
			last, reported = e, now
		}
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
		}
	}
}
