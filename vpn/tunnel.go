// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

package main

import (
	"context"
	"errors"
	"fmt"
	"net"
	"net/netip"
	"strconv"
	"strings"
	"sync"
	"time"

	"golang.zx2c4.com/wireguard/conn"
	"golang.zx2c4.com/wireguard/device"
	"golang.zx2c4.com/wireguard/tun/netstack"
)

// Status è ciò che l'app mostra.
type Status struct {
	State string `json:"state"` // idle, connecting, up, down, failed
	// Secondi dall'ultimo accordo con il server (-1 = mai).
	Handshake int64  `json:"handshake"`
	Received  uint64 `json:"rx"`
	Sent      uint64 `json:"tx"`
	Problem   string `json:"problem,omitempty"`
}

// Tunnel è un collegamento WireGuard tutto dentro questo processo: nessuna
// scheda di rete, nessun driver, nessun permesso di amministratore.
type Tunnel struct {
	config *Config
	dev    *device.Device
	net    *netstack.Net

	mu      sync.Mutex
	health  health
	problem string
}

func openTunnel(c *Config) (*Tunnel, error) {
	tun, stack, err := netstack.CreateNetTUN(c.Addresses, c.DNS, c.MTU)
	if err != nil {
		return nil, err
	}
	// Registro spento: conterrebbe indirizzi e chiavi pubbliche.
	dev := device.NewDevice(tun, conn.NewDefaultBind(), device.NewLogger(device.LogLevelSilent, ""))
	t := &Tunnel{config: c, dev: dev, net: stack}
	var b strings.Builder
	fmt.Fprintf(&b, "private_key=%s\n", c.privateKey)
	for _, p := range c.Peers {
		fmt.Fprintf(&b, "public_key=%s\n", p.publicKey)
		if p.presharedKey != "" {
			fmt.Fprintf(&b, "preshared_key=%s\n", p.presharedKey)
		}
		for _, a := range p.Allowed {
			fmt.Fprintf(&b, "allowed_ip=%s\n", a)
		}
	}
	if err := dev.IpcSet(b.String()); err != nil {
		dev.Close()
		return nil, errors.New("configurazione rifiutata")
	}
	if err := dev.Up(); err != nil {
		dev.Close()
		return nil, errors.New("non riesco ad aprire una porta UDP")
	}
	go t.resolve()
	return t, nil
}

func (t *Tunnel) Close() { t.dev.Close() }

// resolveEndpoints cerca gli indirizzi dei server con il DNS del sistema:
// è l'unica cosa che per forza esce fuori dal tunnel. Da ripetere quando il
// collegamento manca: la rete può arrivare tardi, o il server cambiare
// indirizzo.
func (t *Tunnel) resolveEndpoints(ctx context.Context) error {
	var failed error
	for _, p := range t.config.Peers {
		host, port, _ := net.SplitHostPort(p.Endpoint)
		addrs, err := net.DefaultResolver.LookupNetIP(ctx, "ip", host)
		if err != nil || len(addrs) == 0 {
			failed = errors.New("server della VPN non trovato")
			continue
		}
		// Prima IPv4: è quello che c'è quasi sempre.
		addr := addrs[0].Unmap()
		for _, a := range addrs {
			if a = a.Unmap(); a.Is4() {
				addr = a
				break
			}
		}
		n, _ := strconv.Atoi(port)
		// Il keepalive acceso dopo l'indirizzo fa partire subito l'accordo.
		err = t.dev.IpcSet(fmt.Sprintf(
			"public_key=%s\nupdate_only=true\nendpoint=%s\npersistent_keepalive_interval=0\npersistent_keepalive_interval=%d\n",
			p.publicKey, netip.AddrPortFrom(addr, uint16(n)), p.keepalive))
		if err != nil {
			failed = errors.New("server della VPN non raggiungibile")
		}
	}
	return failed
}

func (t *Tunnel) resolve() {
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	problem := ""
	if err := t.resolveEndpoints(ctx); err != nil {
		problem = err.Error()
	}
	t.mu.Lock()
	t.problem = problem
	t.mu.Unlock()
}

// recover riapre anche la porta UDP: dopo una sospensione o un cambio di rete
// quella vecchia può restare legata a una scheda che non c'è più.
func (t *Tunnel) recover() bool {
	_ = t.dev.BindUpdate()
	go t.resolve()
	return false
}

// probe non serve: se il server tace, WireGuard rifà l'accordo da sé.
func (t *Tunnel) probe() {}

func (t *Tunnel) network() (*netstack.Net, []netip.Addr) { return t.net, t.config.Addresses }

func (t *Tunnel) allows(addr netip.Addr) bool { return t.config.allows(addr) }

// Status legge contatori e ultimo accordo.
func (t *Tunnel) Status(now time.Time) Status {
	text, _ := t.dev.IpcGet()
	var rx, tx uint64
	var last int64
	for _, line := range strings.Split(text, "\n") {
		key, value, _ := strings.Cut(line, "=")
		switch key {
		case "rx_bytes":
			n, _ := strconv.ParseUint(value, 10, 64)
			rx += n
		case "tx_bytes":
			n, _ := strconv.ParseUint(value, 10, 64)
			tx += n
		case "last_handshake_time_sec":
			n, _ := strconv.ParseInt(value, 10, 64)
			last = max(last, n)
		}
	}
	s := Status{Handshake: -1, Received: rx, Sent: tx}
	if last > 0 {
		s.Handshake = max(0, now.Unix()-last)
	}
	t.mu.Lock()
	defer t.mu.Unlock()
	s.State, s.Problem = t.health.next(s, now), t.problem
	return s
}

// health decide se il tunnel è vivo guardando i contatori.
type health struct {
	rx, txAtRx uint64
	rxAt       time.Time
}

const (
	// Oltre, WireGuard stesso butta via le chiavi (REJECT_AFTER_TIME).
	handshakeExpiry = 180
	// Silenzio del server mentre qui si trasmette.
	silence = 20 * time.Second
	// Più dei soli segnali di "sono vivo" (32 byte l'uno): dati veri, o un
	// nuovo accordo tentato.
	realTraffic = 140
)

func (h *health) next(s Status, now time.Time) string {
	if s.Received != h.rx || h.rxAt.IsZero() {
		h.rx, h.txAtRx, h.rxAt = s.Received, s.Sent, now
	}
	switch {
	case s.Handshake < 0:
		return "connecting"
	case s.Handshake > handshakeExpiry,
		now.Sub(h.rxAt) > silence && s.Sent-h.txAtRx > realTraffic:
		return "down"
	}
	return "up"
}
