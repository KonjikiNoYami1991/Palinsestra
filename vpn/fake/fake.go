// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Package fake is two fake servers for the tests, WireGuard and OpenVPN: behind the tunnel there
// are a DNS and a site that do not exist from outside. If a test reaches them,
// the traffic really went through the tunnel.
package fake

import (
	"crypto/ecdh"
	"crypto/rand"
	"encoding/base64"
	"encoding/hex"
	"fmt"
	"net"
	"net/netip"
	"strings"
	"sync/atomic"

	"golang.org/x/net/dns/dnsmessage"
	"golang.zx2c4.com/wireguard/conn"
	"golang.zx2c4.com/wireguard/device"
	"golang.zx2c4.com/wireguard/tun/netstack"
)

const (
	// Host is the name of the site, known only to the DNS in the tunnel.
	Host = "canale.prova.test"
	// Outside is a name that leads outside narrow AllowedIPs.
	Outside = "altrove.prova.test"
	site    = "203.0.113.10"
	gateway = "10.9.0.1"
	client  = "10.9.0.2"
)

// Server is the remote end of the tunnel.
type Server struct {
	Net     *netstack.Net
	Queries atomic.Int64 // questions that reached the DNS
	stop    func()
	conf    func(allowed string) string
}

func pair() (secret, public []byte) {
	k, err := ecdh.X25519().GenerateKey(rand.Reader)
	if err != nil {
		panic(err)
	}
	return k.Bytes(), k.PublicKey().Bytes()
}

// Start opens the WireGuard server on a free local UDP port.
func Start() (*Server, error) {
	own, ownPublic := pair()
	peer, peerPublic := pair()
	tun, stack, err := netstack.CreateNetTUN(
		[]netip.Addr{netip.MustParseAddr(gateway), netip.MustParseAddr(site)}, nil, 1420)
	if err != nil {
		return nil, err
	}
	// Port chosen here: without IPv6 wireguard-go does not say which one it took.
	free, err := net.ListenPacket("udp", "127.0.0.1:0")
	if err != nil {
		return nil, err
	}
	port := free.LocalAddr().(*net.UDPAddr).Port
	free.Close()
	dev := device.NewDevice(tun, conn.NewDefaultBind(), device.NewLogger(device.LogLevelSilent, ""))
	err = dev.IpcSet(fmt.Sprintf("private_key=%s\nlisten_port=%d\npublic_key=%s\nallowed_ip=%s/32\n",
		hex.EncodeToString(own), port, hex.EncodeToString(peerPublic), client))
	if err == nil {
		err = dev.Up()
	}
	if err != nil {
		return nil, err
	}
	return serve(stack, dev.Close, func(allowed string) string {
		return fmt.Sprintf("[Interface]\nPrivateKey = %s\nAddress = %s/32\nDNS = %s\n\n"+
			"[Peer]\nPublicKey = %s\nEndpoint = 127.0.0.1:%d\nAllowedIPs = %s\n",
			base64.StdEncoding.EncodeToString(peer), client, gateway,
			base64.StdEncoding.EncodeToString(ownPublic), port, allowed)
	})
}

func serve(stack *netstack.Net, stop func(), conf func(string) string) (*Server, error) {
	s := &Server{Net: stack, stop: stop, conf: conf}
	dns, err := stack.ListenUDPAddrPort(netip.MustParseAddrPort(gateway + ":53"))
	if err != nil {
		return nil, err
	}
	go s.answer(dns)
	return s, nil
}

// Config is the file to connect with, with the given networks (WireGuard only).
func (s *Server) Config(allowed string) string { return s.conf(allowed) }

// Listen opens a TCP port of the site, inside the tunnel.
func (s *Server) Listen(port uint16) (net.Listener, error) {
	return s.Net.ListenTCPAddrPort(netip.AddrPortFrom(netip.MustParseAddr(site), port))
}

func (s *Server) Close() { s.stop() }

func (s *Server) answer(c net.PacketConn) {
	buf := make([]byte, 1500)
	for {
		n, from, err := c.ReadFrom(buf)
		if err != nil {
			return
		}
		var q dnsmessage.Message
		if q.Unpack(buf[:n]) != nil || len(q.Questions) == 0 {
			continue
		}
		s.Queries.Add(1)
		q.Response, q.Additionals = true, nil
		name := strings.TrimSuffix(q.Questions[0].Name.String(), ".")
		address, known := map[string]string{Host: site, Outside: "198.51.100.5"}[name]
		if !known {
			q.RCode = dnsmessage.RCodeNameError
		} else if q.Questions[0].Type == dnsmessage.TypeA {
			q.Answers = []dnsmessage.Resource{{
				Header: dnsmessage.ResourceHeader{
					Name: q.Questions[0].Name, Type: dnsmessage.TypeA, Class: dnsmessage.ClassINET, TTL: 60,
				},
				Body: &dnsmessage.AResource{A: netip.MustParseAddr(address).As4()},
			}}
		}
		if out, err := q.Pack(); err == nil {
			_, _ = c.WriteTo(out, from)
		}
	}
}
