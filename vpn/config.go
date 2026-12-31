// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

package main

import (
	"encoding/base64"
	"encoding/hex"
	"fmt"
	"net"
	"net/netip"
	"strconv"
	"strings"
)

// Peer is a server in the configuration.
type Peer struct {
	publicKey    string // hexadecimal, as wireguard-go wants it
	presharedKey string
	Endpoint     string // host:port
	Allowed      []netip.Prefix
	keepalive    int
}

// Config is a WireGuard file (.conf) already checked.
type Config struct {
	privateKey string
	Addresses  []netip.Addr
	DNS        []netip.Addr
	MTU        int
	Peers      []Peer
}

// wg-quick's default when the underlying network is not known.
const defaultMTU = 1420

// Used, always inside the tunnel, if the configuration does not say which DNS servers.
var fallbackDNS = []netip.Addr{
	netip.MustParseAddr("9.9.9.9"),
	netip.MustParseAddr("1.1.1.1"),
}

// configError is a message for the user: never with the value of a key.
type configError string

func (e configError) Error() string { return string(e) }

func parseKey(name, value string) (string, error) {
	raw, err := base64.StdEncoding.DecodeString(value)
	if err != nil || len(raw) != 32 {
		return "", configError(name + tr(" is not a valid WireGuard key", " non è una chiave WireGuard valida"))
	}
	return hex.EncodeToString(raw), nil
}

func parsePrefix(s string) (netip.Prefix, error) {
	if p, err := netip.ParsePrefix(s); err == nil {
		return p, nil
	}
	a, err := netip.ParseAddr(s)
	if err != nil {
		return netip.Prefix{}, err
	}
	return a.Prefix(a.BitLen())
}

func splitList(value string) []string {
	var out []string
	for _, s := range strings.Split(value, ",") {
		if s = strings.TrimSpace(s); s != "" {
			out = append(out, s)
		}
	}
	return out
}

func numberIn(name, value string, low, high int) (int, error) {
	n, err := strconv.Atoi(value)
	if err != nil || n < low || n > high {
		return 0, configError(fmt.Sprintf(tr("%s must be a number between %d and %d", "%s deve essere un numero tra %d e %d"), name, low, high))
	}
	return n, nil
}

// parseConfig reads a WireGuard .conf file. PostUp and the like are commands for wg-quick: here
// they are never run.
func parseConfig(text string) (*Config, error) {
	c := &Config{MTU: defaultMTU}
	section := ""
	for i, line := range strings.Split(strings.TrimPrefix(text, "\ufeff"), "\n") {
		if at := strings.IndexByte(line, '#'); at >= 0 {
			line = line[:at]
		}
		line = strings.TrimSpace(line)
		if line == "" {
			continue
		}
		if strings.HasPrefix(line, "[") {
			section = strings.ToLower(line)
			switch section {
			case "[interface]":
			case "[peer]":
				c.Peers = append(c.Peers, Peer{})
			default:
				return nil, configError(fmt.Sprintf(tr("line %d: unknown section", "riga %d: sezione sconosciuta"), i+1))
			}
			continue
		}
		key, value, ok := strings.Cut(line, "=")
		if !ok || section == "" {
			return nil, configError(fmt.Sprintf(tr("line %d: it is not a WireGuard file", "riga %d: non è un file WireGuard"), i+1))
		}
		key, value = strings.ToLower(strings.TrimSpace(key)), strings.TrimSpace(value)
		var err error
		if section == "[interface]" {
			err = c.setInterface(key, value)
		} else {
			err = c.Peers[len(c.Peers)-1].set(key, value)
		}
		if err != nil {
			return nil, configError(fmt.Sprintf(tr("line %d: %v", "riga %d: %v"), i+1, err))
		}
	}
	return c, c.check()
}

func (c *Config) setInterface(key, value string) (err error) {
	switch key {
	case "privatekey":
		c.privateKey, err = parseKey("PrivateKey", value)
	case "address":
		for _, s := range splitList(value) {
			p, err := parsePrefix(s)
			if err != nil {
				return configError(tr("invalid Address", "Address non valido"))
			}
			c.Addresses = append(c.Addresses, p.Addr())
		}
	case "dns":
		for _, s := range splitList(value) {
			// There may be search domains too: they are not needed here.
			if a, err := netip.ParseAddr(s); err == nil {
				c.DNS = append(c.DNS, a)
			}
		}
	case "mtu":
		c.MTU, err = numberIn("MTU", value, 576, 9000)
	case "jc", "jmin", "jmax", "s1", "s2", "h1", "h2", "h3", "h4":
		return configError(tr("it is an AmneziaWG configuration: the ordinary WireGuard one is needed", "è una configurazione AmneziaWG: serve quella WireGuard normale"))
	}
	return err
}

func (p *Peer) set(key, value string) (err error) {
	switch key {
	case "publickey":
		p.publicKey, err = parseKey("PublicKey", value)
	case "presharedkey":
		p.presharedKey, err = parseKey("PresharedKey", value)
	case "endpoint":
		host, port, e := net.SplitHostPort(value)
		if e != nil || host == "" {
			return configError(tr("Endpoint must be address:port", "Endpoint deve essere indirizzo:porta"))
		}
		if _, err = numberIn(tr("the port of Endpoint", "la porta di Endpoint"), port, 1, 65535); err == nil {
			p.Endpoint = value
		}
	case "allowedips":
		for _, s := range splitList(value) {
			prefix, err := parsePrefix(s)
			if err != nil {
				return configError(tr("invalid AllowedIPs", "AllowedIPs non valido"))
			}
			p.Allowed = append(p.Allowed, prefix.Masked())
		}
	case "persistentkeepalive":
		if strings.EqualFold(value, "off") {
			return nil
		}
		p.keepalive, err = numberIn("PersistentKeepalive", value, 0, 65535)
	}
	return err
}

func (c *Config) check() error {
	switch {
	case c.privateKey == "":
		return configError(tr("PrivateKey is missing", "manca PrivateKey"))
	case len(c.Addresses) == 0:
		return configError(tr("Address is missing", "manca Address"))
	case len(c.Peers) == 0:
		return configError(tr("the [Peer] section is missing", "manca la sezione [Peer]"))
	}
	for i := range c.Peers {
		p := &c.Peers[i]
		if p.publicKey == "" {
			return configError(tr("PublicKey is missing", "manca PublicKey"))
		}
		if p.Endpoint == "" {
			return configError(tr("Endpoint is missing: without it there is nothing to connect to", "manca Endpoint: senza non si sa a chi collegarsi"))
		}
		if len(p.Allowed) == 0 {
			return configError(tr("AllowedIPs is missing", "manca AllowedIPs"))
		}
		// Always on: it keeps the connection alive and tells right away if it dropped.
		if p.keepalive == 0 || p.keepalive > 25 {
			p.keepalive = 25
		}
	}
	if len(c.DNS) == 0 {
		c.DNS = fallbackDNS
	}
	return nil
}

// allows says whether the configuration carries addr into the tunnel.
func (c *Config) allows(addr netip.Addr) bool {
	addr = addr.Unmap()
	for _, p := range c.Peers {
		for _, a := range p.Allowed {
			if a.Contains(addr) {
				return true
			}
		}
	}
	return false
}

// privateRanges are the private networks named on purpose in AllowedIPs (e.g. the home network
// reached from outside): those go through the tunnel, while with "everything" (0.0.0.0/0) the local
// network stays direct.
func (c *Config) privateRanges() []netip.Prefix {
	out := []netip.Prefix{}
	for _, p := range c.Peers {
		for _, a := range p.Allowed {
			if a.Bits() > 0 && a.Addr().IsPrivate() {
				out = append(out, a)
			}
		}
	}
	return out
}

// full says whether the whole Internet goes through, or only some networks. A few scattered
// addresses are checked: "everything" is written in many different ways.
func (c *Config) full() bool {
	for _, s := range []string{"1.1.1.1", "8.8.8.8", "80.0.0.1", "151.0.0.1", "200.0.0.1"} {
		if !c.allows(netip.MustParseAddr(s)) {
			return false
		}
	}
	return true
}
