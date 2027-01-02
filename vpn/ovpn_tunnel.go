// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

package main

import (
	"context"
	"errors"
	"math/rand/v2"
	"net"
	"net/netip"
	"slices"
	"strconv"
	"sync"
	"sync/atomic"
	"time"

	openvpn "github.com/sagernet/sing-openvpn"
	"github.com/sagernet/sing/common/logger"
	"golang.zx2c4.com/wireguard/tun"
	"golang.zx2c4.com/wireguard/tun/netstack"
)

// ovpnTunnel is an OpenVPN connection entirely inside this process, like the WireGuard one: the
// packets go to a fake network in memory.
type ovpnTunnel struct {
	config *ovpnConfig
	client *openvpn.Client
	cancel context.CancelFunc
	ctx    context.Context
	opened time.Time
	first  int32 // server it began with

	rx, tx atomic.Uint64

	mu      sync.Mutex
	stack   *netstack.Net
	dev     tun.Device
	address []netip.Addr
	dns     []netip.Addr
	last    error // last failed attempt
	health  health
	probing bool
}

// handWindow is how long a server has to answer when the file lists others: with OpenVPN's minute
// the next one would come too late for whoever is waiting.
var handWindow = 10 * time.Second

func openOVPN(c *ovpnConfig) (*ovpnTunnel, error) {
	ctx, cancel := context.WithCancel(context.Background())
	t := &ovpnTunnel{config: c, ctx: ctx, cancel: cancel, opened: time.Now(), first: c.first.Load()}
	options := c.options
	options.Context = ctx
	if all := options.Transport.Remotes; len(all) > 1 {
		options.Transport.Remotes = slices.Concat(all[t.first:], all[:t.first])
		if options.Timing.HandWindow == 0 {
			options.Timing.HandWindow = handWindow
		}
	}
	options.Transport.DialContext = t.dial
	options.OnTunnelConfiguration = t.configure
	options.Logger = lastError{ContextLogger: logger.NOP(), t: t}
	client, err := openvpn.NewClient(options)
	if err != nil {
		cancel()
		return nil, errors.New(tr("configuration refused", "configurazione rifiutata"))
	}
	t.client = client
	if err := client.Start(); err != nil {
		cancel()
		return nil, errors.New(tr("connection failed", "collegamento non riuscito"))
	}
	go t.receive()
	return t, nil
}

// lastError keeps the last connection error, to tell the user. Nothing else ends up anywhere.
type lastError struct {
	logger.ContextLogger
	t *ovpnTunnel
}

func (l lastError) DebugContext(_ context.Context, args ...any) {
	if len(args) == 0 {
		return
	}
	if err, ok := args[len(args)-1].(error); ok {
		l.t.mu.Lock()
		l.t.last = err
		l.t.mu.Unlock()
	}
}

// dial remembers which server is being tried: a new client goes on from there.
func (t *ovpnTunnel) dial(ctx context.Context, network, address string) (net.Conn, error) {
	for i, r := range t.config.options.Transport.Remotes {
		if r.Protocol == network && net.JoinHostPort(r.Host, strconv.Itoa(int(r.Port))) == address {
			t.config.first.Store(int32(i))
			break
		}
	}
	return dialRemote(ctx, network, address)
}

// dialRemote looks up the server with the system's DNS. A name can have many addresses: one is
// taken at random, so a server that is off does not block.
func dialRemote(ctx context.Context, network, address string) (net.Conn, error) {
	host, port, err := net.SplitHostPort(address)
	if err != nil {
		return nil, err
	}
	addrs, err := net.DefaultResolver.LookupNetIP(ctx, "ip", host)
	if err != nil || len(addrs) == 0 {
		return nil, errNoServer
	}
	four := slices.DeleteFunc(slices.Clone(addrs), func(a netip.Addr) bool { return !a.Unmap().Is4() })
	if len(four) > 0 && network[len(network)-1] != '6' {
		addrs = four
	}
	d := net.Dialer{Timeout: 10 * time.Second}
	return d.DialContext(ctx, network, net.JoinHostPort(addrs[rand.IntN(len(addrs))].Unmap().String(), port))
}

// configure arrives at every connection, with the addresses chosen by the server.
func (t *ovpnTunnel) configure(e openvpn.TunnelConfigurationEvent) error {
	var address []netip.Addr
	for _, p := range append(slices.Clone(e.Configuration.LocalIPv4), e.Configuration.LocalIPv6...) {
		address = append(address, p.Addr())
	}
	if len(address) == 0 {
		return errors.New(tr("the server gave no address", "il server non ha dato un indirizzo"))
	}
	dns := slices.Clone(e.Configuration.DNS)
	for _, s := range e.Configuration.DNSServers {
		for _, a := range s.Addresses {
			if a.Port() == 53 || a.Port() == 0 {
				dns = append(dns, a.Addr())
			}
		}
	}
	if len(dns) == 0 {
		dns = t.config.dns
	}
	if len(dns) == 0 {
		dns = fallbackDNS
	}
	t.mu.Lock()
	defer t.mu.Unlock()
	if t.stack != nil && slices.Equal(address, t.address) && slices.Equal(dns, t.dns) {
		return nil
	}
	mtu := int(e.Configuration.TunMTU)
	if mtu < 576 || mtu > 1500 {
		mtu = 1500
	}
	dev, stack, err := netstack.CreateNetTUN(address, dns, mtu)
	if err != nil {
		return err
	}
	if t.dev != nil {
		_ = t.dev.Close()
	}
	t.dev, t.stack, t.address, t.dns = dev, stack, address, dns
	go t.send(dev)
	return nil
}

// receive takes what arrives from the server to the fake network.
func (t *ovpnTunnel) receive() {
	for {
		packet, err := t.client.ReadDataPacket(t.ctx)
		if err != nil {
			return
		}
		t.rx.Add(uint64(len(packet)))
		t.mu.Lock()
		dev := t.dev
		t.mu.Unlock()
		if dev != nil && len(packet) > 0 {
			_, _ = dev.Write([][]byte{packet}, 0)
		}
	}
}

// send takes what comes out of the fake network to the server.
func (t *ovpnTunnel) send(dev tun.Device) {
	packet := make([]byte, 65536)
	sizes := make([]int, 1)
	for {
		if _, err := dev.Read([][]byte{packet}, sizes, 0); err != nil {
			return
		}
		t.tx.Add(uint64(sizes[0]))
		// Without a connection the packet is lost: TCP takes care of it.
		_ = t.client.WriteDataPacket(packet[:sizes[0]])
	}
}

func (t *ovpnTunnel) network() (*netstack.Net, []netip.Addr) {
	t.mu.Lock()
	defer t.mu.Unlock()
	return t.stack, t.address
}

// allows: routing only certain networks (without redirect-gateway) is rare; then the listed ones
// apply.
func (t *ovpnTunnel) allows(addr netip.Addr) bool {
	c := t.client.TunnelConfiguration()
	routes := append(slices.Clone(c.IPv4Routes), c.IPv6Routes...)
	if c.RedirectGateway || len(routes) == 0 || addr.Unmap().Is6() {
		return true
	}
	for _, r := range routes {
		if r.Prefix.Contains(addr.Unmap()) {
			return true
		}
	}
	return false
}

func (t *ovpnTunnel) Status(now time.Time) Status {
	s := Status{Received: t.rx.Load(), Sent: t.tx.Load()}
	// A context already finished: it says how things are now, without waiting.
	done, cancel := context.WithCancel(context.Background())
	cancel()
	err := t.client.WaitReady(done)
	t.mu.Lock()
	defer t.mu.Unlock()
	switch {
	case err == nil && t.stack != nil:
		s.State = t.health.next(s, now)
	case err == nil:
		s.State = "connecting"
	case errors.Is(err, context.Canceled):
		s.State = "connecting"
		t.health = health{}
		if t.last != nil {
			s.Problem = ovpnProblem(t.last)
		}
	default:
		s.State, s.Problem = "failed", ovpnProblem(err)
		s.refused = errors.Is(err, openvpn.ErrAuthenticationFailed)
		s.ended = errors.Is(err, openvpn.ErrServerHalt) || errors.Is(err, openvpn.ErrPingExitTimeout) ||
			errors.Is(err, openvpn.ErrInactiveTimeout) || errors.Is(err, openvpn.ErrSessionTimeout)
	}
	if err == nil {
		t.last = nil
	}
	return s
}

// ovpnProblem translates the most common reasons; the server's text can contain anything, so it is
// not repeated.
func ovpnProblem(err error) string {
	var auth *openvpn.AuthFailedTerminalError
	switch {
	case errors.Is(err, errNoServer):
		return errNoServer.Error()
	case errors.As(err, &auth), errors.Is(err, openvpn.ErrAuthenticationFailed):
		return tr("user name or password refused by the server", "nome utente o password rifiutati dal server")
	case errors.Is(err, openvpn.ErrPeerCertificateVerification), errors.Is(err, openvpn.ErrPeerCertificateName),
		errors.Is(err, openvpn.ErrPeerCertificateExtUsage), errors.Is(err, openvpn.ErrPeerCertificateKeyUsage),
		errors.Is(err, openvpn.ErrPeerCertificatePurpose), errors.Is(err, openvpn.ErrPeerCertificateRevoked):
		return tr("the server's certificate is not the one in the configuration", "il certificato del server non è quello della configurazione")
	case errors.Is(err, openvpn.ErrCipherNegotiationFailed):
		return tr("no cipher in common with the server", "nessun cifrario in comune con il server")
	case errors.Is(err, openvpn.ErrCompressionPushRejected):
		return tr("the server demands compression, which is not secure", "il server pretende la compressione, che non è sicura")
	case errors.Is(err, openvpn.ErrHandshakeTimeout):
		return errSilent.Error()
	}
	return tr("connection to the server failed", "collegamento al server non riuscito")
}

// probe: does the server still answer? With OpenVPN a silent site cannot be told apart from a
// dropped tunnel, so the tunnel's DNS is asked.
func (t *ovpnTunnel) probe() {
	t.mu.Lock()
	stack, busy := t.stack, t.probing
	t.probing = true
	t.mu.Unlock()
	if stack == nil || busy {
		return
	}
	go func() {
		ctx, cancel := context.WithTimeout(t.ctx, 6*time.Second)
		// Any answer will do, even "it does not exist".
		_, _ = stack.LookupContextHost(ctx, "palinsestra.invalid")
		cancel()
		t.mu.Lock()
		t.probing = false
		t.mu.Unlock()
	}()
}

// recover: if the engine believes it is connected, it starts afresh. Otherwise it retries by
// itself, but at intervals that reach a minute: a new one starts right away, after having given it
// time to make it.
func (t *ovpnTunnel) recover() bool {
	if t.client.Ready() {
		t.client.RestartSession()
		return false
	}
	if time.Since(t.opened) <= 40*time.Second {
		return false
	}
	if servers := len(t.config.options.Transport.Remotes); t.config.first.Load() == t.first {
		// It never got past the one it began with.
		t.config.first.Store((t.first + 1) % int32(servers))
	}
	return true
}

func (t *ovpnTunnel) Close() {
	t.cancel()
	_ = t.client.Close()
	t.mu.Lock()
	defer t.mu.Unlock()
	if t.dev != nil {
		_ = t.dev.Close()
		t.dev = nil
	}
}
