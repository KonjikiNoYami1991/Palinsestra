// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

//go:build !noinstaller

package main

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"net"
	"net/netip"
	"sync"
)

// L'installatore: mette Palinsestra su una TV attraverso la rete di casa, con
// le porte che la TV stessa apre quando chi la usa accende il debug (Android
// TV, Fire TV) o la modalità sviluppatore (LG). Installa solo Palinsestra.
//
// Si attiva con {"install": true} come prima riga. Poi, una riga per ordine:
//
//	{"do":"scan","nets":["192.168.1."],"hosts":["192.168.1.50"]}
//	{"do":"inspect","files":["/…/palinsestra.apk"]}
//	{"do":"pair","address":"192.168.1.50:37000","code":"123456"}
//	{"do":"install","kind":"android","address":"192.168.1.50:5555","files":[…],"off":true}
//	{"do":"install","kind":"lg","address":"192.168.1.60","code":"A1B2C3","files":[…]}
//
// Risponde con eventi: found/scanned, package, paired, step, done, error (con
// un `code` per l'interfaccia). Un ordine per volta, tranne la ricerca.

type order struct {
	Do      string   `json:"do"`
	Kind    string   `json:"kind"`
	Address string   `json:"address"`
	Code    string   `json:"code"`
	Files   []string `json:"files"`
	Nets    []string `json:"nets"`
	Hosts   []string `json:"hosts"`
	Off     bool     `json:"off"`
}

// problem è un errore da mostrare così com'è; code dice all'interfaccia quale
// passo rifare.
type problem struct{ code, message string }

func (p *problem) Error() string { return p.message }

type stepEvent struct {
	Event   string `json:"event"`
	Step    string `json:"step"`
	Percent int    `json:"percent"`
}

type doneEvent struct {
	Event string `json:"event"`
	// Nome del dispositivo, se lo dice.
	Name    string `json:"name"`
	Version string `json:"version"`
	Updated bool   `json:"updated"`
	Opened  bool   `json:"opened"`
	// Il debug risulta spento: la porta non risponde più.
	Off bool `json:"off"`
}

type installer struct {
	emit func(any)
	// Vale finché il programma è aperto e non finisce mai su disco: quando si
	// chiude, l'autorizzazione data sulla TV non serve più a nessuno.
	key *adbKey
}

func (in *installer) step(name string, percent int) {
	in.emit(stepEvent{"step", name, percent})
}

func runInstaller(reader *bufio.Reader, encoder *json.Encoder) int {
	var mu sync.Mutex
	in := &installer{emit: func(e any) {
		mu.Lock()
		defer mu.Unlock()
		_ = encoder.Encode(e)
	}}
	fail := func(err error) {
		p := &problem{code: "failed"}
		if !errors.As(err, &p) {
			p.message = "Il collegamento si è interrotto: riprova"
		}
		in.emit(map[string]string{"event": "error", "code": p.code, "message": p.message})
	}
	key, err := newADBKey()
	if err != nil {
		fail(err)
		return 1
	}
	in.key = key
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	orders := make(chan order)
	go func() {
		defer cancel()
		for {
			line, err := reader.ReadBytes('\n')
			if err != nil {
				return
			}
			var o order
			if json.Unmarshal(line, &o) != nil {
				continue
			}
			if o.Do == "scan" {
				go in.scan(ctx, o.Nets, o.Hosts)
				continue
			}
			select {
			case orders <- o:
			case <-ctx.Done():
				return
			}
		}
	}()
	in.emit(map[string]string{"event": "ready"})
	for {
		select {
		case <-ctx.Done():
			return 0
		case o := <-orders:
			if err := in.do(ctx, o); err != nil && ctx.Err() == nil {
				fail(err)
			}
		}
	}
}

func (in *installer) do(ctx context.Context, o order) error {
	switch o.Do {
	case "inspect":
		for _, f := range o.Files {
			p, err := inspectPackage(f)
			if err != nil {
				in.emit(map[string]string{"event": "package", "file": f, "message": err.Error()})
				continue
			}
			in.emit(p)
		}
		in.emit(map[string]string{"event": "inspected"})
		return nil
	case "pair":
		address, err := homeAddress(o.Address, "")
		if err != nil {
			return err
		}
		if err := adbPair(ctx, address, o.Code, in.key); err != nil {
			return err
		}
		in.emit(map[string]string{"event": "paired"})
		return nil
	case "install":
		if o.Kind == "lg" {
			address, err := homeAddress(o.Address, lgPort)
			if err != nil {
				return err
			}
			return in.installLG(ctx, address, o)
		}
		address, err := homeAddress(o.Address, adbPort)
		if err != nil {
			return err
		}
		return in.installAndroid(ctx, address, o)
	}
	return &problem{"failed", "Richiesta non valida"}
}

// homeAddress accetta solo indirizzi della rete di casa: da qui non si tocca
// niente che stia su Internet.
func homeAddress(text, port string) (string, error) {
	host, p, err := net.SplitHostPort(text)
	if err != nil {
		host, p = text, port
	}
	addr, err := netip.ParseAddr(host)
	if err != nil || p == "" || !isHome(addr) {
		return "", &problem{"address", "Serve l'indirizzo della TV nella rete di casa, per esempio 192.168.1.50"}
	}
	return net.JoinHostPort(addr.String(), p), nil
}

// choosePackage sceglie, tra i file, il più adatto e più recente.
func choosePackage(files []string, fits func(*appPackage) bool) *appPackage {
	var best *appPackage
	for _, f := range files {
		p, err := inspectPackage(f)
		if err != nil || !fits(p) {
			continue
		}
		if best == nil || p.newer(best) {
			best = p
		}
	}
	return best
}
