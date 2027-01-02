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

// Status is what the app shows.
type Status struct {
	State string `json:"state"` // idle, connecting, up, down, failed
	// Seconds since the last handshake with the server (-1 = never).
	Handshake int64  `json:"handshake"`
	Received  uint64 `json:"rx"`
	Sent      uint64 `json:"tx"`
	Problem   string `json:"problem,omitempty"`
	// Of a "failed" that can pass: the server ended the session, or refused user name and password.
	ended, refused bool
}

// Tunnel is a WireGuard connection entirely inside this process: no network card, no driver, no
// administrator permission.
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
	// Log off: it would contain addresses and public keys.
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
		return nil, errors.New(tr("configuration refused", "configurazione rifiutata"))
	}
	if err := dev.Up(); err != nil {
		dev.Close()
		return nil, errors.New(tr("a UDP port cannot be opened", "non riesco ad aprire una porta UDP"))
	}
	go t.resolve()
	return t, nil
}

func (t *Tunnel) Close() { t.dev.Close() }

// resolveEndpoints looks up the servers' addresses with the system's DNS:
// it is the only thing that necessarily goes outside the tunnel. To be repeated when the connection
// is missing: the network may arrive late, or the server may change address.
func (t *Tunnel) resolveEndpoints(ctx context.Context) error {
	var failed error
	for _, p := range t.config.Peers {
		host, port, _ := net.SplitHostPort(p.Endpoint)
		addrs, err := net.DefaultResolver.LookupNetIP(ctx, "ip", host)
		if err != nil || len(addrs) == 0 {
			failed = errors.New(tr("VPN server not found", "server della VPN non trovato"))
			continue
		}
		// First IPv4: it is the one that is almost always there.
		addr := addrs[0].Unmap()
		for _, a := range addrs {
			if a = a.Unmap(); a.Is4() {
				addr = a
				break
			}
		}
		n, _ := strconv.Atoi(port)
		// The keepalive turned on after the address starts the handshake right away.
		err = t.dev.IpcSet(fmt.Sprintf(
			"public_key=%s\nupdate_only=true\nendpoint=%s\npersistent_keepalive_interval=0\npersistent_keepalive_interval=%d\n",
			p.publicKey, netip.AddrPortFrom(addr, uint16(n)), p.keepalive))
		if err != nil {
			failed = errors.New(tr("VPN server not reachable", "server della VPN non raggiungibile"))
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

// recover also reopens the UDP port: after a suspension or a network change the old one may stay
// tied to a card that no longer exists.
func (t *Tunnel) recover() bool {
	_ = t.dev.BindUpdate()
	go t.resolve()
	return false
}

// probe is not needed: if the server goes silent, WireGuard redoes the handshake by itself.
func (t *Tunnel) probe() {}

func (t *Tunnel) network() (*netstack.Net, []netip.Addr) { return t.net, t.config.Addresses }

func (t *Tunnel) allows(addr netip.Addr) bool { return t.config.allows(addr) }

// Status reads the counters and the last handshake.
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

// health decides whether the tunnel is alive by looking at the counters.
type health struct {
	rx, txAtRx uint64
	rxAt       time.Time
}

const (
	// Beyond this, WireGuard itself throws the keys away (REJECT_AFTER_TIME).
	handshakeExpiry = 180
	// Silence from the server while transmitting here.
	silence = 20 * time.Second
	// More than just the "I am alive" signals (32 bytes each): real data, or an attempted new
	// handshake.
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
