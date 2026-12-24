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
	State string `json:"state"` // connecting, up, down
	// Secondi dall'ultimo accordo con il server (-1 = mai).
	Handshake int64  `json:"handshake"`
	Received  uint64 `json:"rx"`
	Sent      uint64 `json:"tx"`
}

// Tunnel è un collegamento WireGuard tutto dentro questo processo: nessuna
// scheda di rete, nessun driver, nessun permesso di amministratore.
type Tunnel struct {
	config *Config
	dev    *device.Device
	net    *netstack.Net

	mu     sync.Mutex
	health health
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

// rebind riapre la porta UDP: dopo una sospensione o un cambio di rete quella
// vecchia può restare legata a una scheda che non c'è più.
func (t *Tunnel) rebind() { _ = t.dev.BindUpdate() }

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
	s.State = t.health.next(s, now)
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

var (
	errNotAllowed = errors.New("indirizzo fuori dalle reti della VPN")
	errNotLocal   = errors.New("nome locale con indirizzo pubblico")
)

// Dial apre un collegamento TCP: dal tunnel, oppure diretto per la rete di
// casa. Nessun altro indirizzo esce mai direttamente.
func (t *Tunnel) Dial(ctx context.Context, address string) (net.Conn, error) {
	host, portText, err := net.SplitHostPort(address)
	if err != nil {
		return nil, err
	}
	port, err := strconv.ParseUint(portText, 10, 16)
	if err != nil || port == 0 {
		return nil, errors.New("porta non valida")
	}
	if t.isLocal(host) {
		return dialLocal(ctx, host, uint16(port))
	}
	names, err := t.net.LookupContextHost(ctx, host)
	if err != nil {
		return nil, err
	}
	failure := errNotAllowed
	for i, name := range names {
		addr, err := netip.ParseAddr(name)
		if err != nil || !t.config.allows(addr) || !t.speaks(addr) {
			continue
		}
		// Un indirizzo che non risponde lascia tempo agli altri.
		one, cancel := ctx, context.CancelFunc(func() {})
		if deadline, ok := ctx.Deadline(); ok {
			one, cancel = context.WithTimeout(ctx, time.Until(deadline)/time.Duration(len(names)-i))
		}
		c, err := t.net.DialContextTCPAddrPort(one, netip.AddrPortFrom(addr, uint16(port)))
		cancel()
		if err == nil {
			return c, nil
		}
		failure = err
	}
	return nil, failure
}

// speaks: senza un indirizzo IPv6 nel tunnel l'IPv6 non va da nessuna parte.
func (t *Tunnel) speaks(addr netip.Addr) bool {
	for _, a := range t.config.Addresses {
		if a.Is4() == addr.Is4() {
			return true
		}
	}
	return false
}

// isLocal segue le stesse regole di NetworkOptions.isLocal nell'app.
func (t *Tunnel) isLocal(host string) bool {
	addr, err := netip.ParseAddr(host)
	if err != nil {
		h := strings.ToLower(strings.TrimSuffix(host, "."))
		return !strings.Contains(h, ".") || strings.HasSuffix(h, ".local") || strings.HasSuffix(h, ".lan")
	}
	addr = addr.Unmap()
	for _, p := range t.config.privateRanges() {
		if p.Contains(addr) {
			return false
		}
	}
	return isHome(addr)
}

func isHome(addr netip.Addr) bool {
	addr = addr.Unmap()
	return addr.IsLoopback() || addr.IsPrivate() || addr.IsLinkLocalUnicast()
}

func dialLocal(ctx context.Context, host string, port uint16) (net.Conn, error) {
	addrs, err := net.DefaultResolver.LookupNetIP(ctx, "ip", host)
	if err != nil {
		return nil, err
	}
	failure := errNotLocal
	for _, addr := range addrs {
		if !isHome(addr) {
			continue
		}
		var d net.Dialer
		c, err := d.DialContext(ctx, "tcp", netip.AddrPortFrom(addr.Unmap(), port).String())
		if err == nil {
			return c, nil
		}
		failure = err
	}
	return nil, failure
}
