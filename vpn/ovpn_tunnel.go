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
	"sync"
	"sync/atomic"
	"time"

	openvpn "github.com/sagernet/sing-openvpn"
	"github.com/sagernet/sing/common/logger"
	"golang.zx2c4.com/wireguard/tun"
	"golang.zx2c4.com/wireguard/tun/netstack"
)

// ovpnTunnel è un collegamento OpenVPN tutto dentro questo processo, come
// quello WireGuard: i pacchetti vanno a una rete finta in memoria.
type ovpnTunnel struct {
	config *ovpnConfig
	client *openvpn.Client
	cancel context.CancelFunc
	ctx    context.Context
	opened time.Time

	rx, tx atomic.Uint64

	mu      sync.Mutex
	stack   *netstack.Net
	dev     tun.Device
	address []netip.Addr
	dns     []netip.Addr
	last    error // ultimo tentativo fallito
	health  health
	probing bool
}

func openOVPN(c *ovpnConfig) (*ovpnTunnel, error) {
	ctx, cancel := context.WithCancel(context.Background())
	t := &ovpnTunnel{config: c, ctx: ctx, cancel: cancel, opened: time.Now()}
	options := c.options
	options.Context = ctx
	options.Transport.DialContext = dialRemote
	options.OnTunnelConfiguration = t.configure
	options.Logger = lastError{ContextLogger: logger.NOP(), t: t}
	client, err := openvpn.NewClient(options)
	if err != nil {
		cancel()
		return nil, errors.New("configurazione rifiutata")
	}
	t.client = client
	if err := client.Start(); err != nil {
		cancel()
		return nil, errors.New("collegamento non riuscito")
	}
	go t.receive()
	return t, nil
}

// lastError tiene l'ultimo errore di collegamento, per dirlo all'utente. Nient'altro
// finisce da qualche parte.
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

// dialRemote cerca il server con il DNS del sistema. Un nome può avere tanti
// indirizzi: se ne prende uno a caso, così un server spento non blocca.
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

// configure arriva a ogni collegamento, con gli indirizzi scelti dal server.
func (t *ovpnTunnel) configure(e openvpn.TunnelConfigurationEvent) error {
	var address []netip.Addr
	for _, p := range append(slices.Clone(e.Configuration.LocalIPv4), e.Configuration.LocalIPv6...) {
		address = append(address, p.Addr())
	}
	if len(address) == 0 {
		return errors.New("il server non ha dato un indirizzo")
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

// receive porta alla rete finta ciò che arriva dal server.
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

// send porta al server ciò che esce dalla rete finta.
func (t *ovpnTunnel) send(dev tun.Device) {
	packet := make([]byte, 65536)
	sizes := make([]int, 1)
	for {
		if _, err := dev.Read([][]byte{packet}, sizes, 0); err != nil {
			return
		}
		t.tx.Add(uint64(sizes[0]))
		// Senza collegamento il pacchetto si perde: ci pensa TCP.
		_ = t.client.WriteDataPacket(packet[:sizes[0]])
	}
}

func (t *ovpnTunnel) network() (*netstack.Net, []netip.Addr) {
	t.mu.Lock()
	defer t.mu.Unlock()
	return t.stack, t.address
}

// allows: instradare solo certe reti (senza redirect-gateway) è raro; allora
// valgono quelle elencate.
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
	// Un contesto già finito: dice com'è adesso, senza aspettare.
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
	}
	if err == nil {
		t.last = nil
	}
	return s
}

// ovpnProblem traduce i motivi più comuni; il testo del server può contenere
// di tutto, quindi non si riporta.
func ovpnProblem(err error) string {
	var auth *openvpn.AuthFailedTerminalError
	switch {
	case errors.Is(err, errNoServer):
		return errNoServer.Error()
	case errors.As(err, &auth), errors.Is(err, openvpn.ErrAuthenticationFailed):
		return "nome utente o password rifiutati dal server"
	case errors.Is(err, openvpn.ErrPeerCertificateVerification), errors.Is(err, openvpn.ErrPeerCertificateName),
		errors.Is(err, openvpn.ErrPeerCertificateExtUsage), errors.Is(err, openvpn.ErrPeerCertificateKeyUsage),
		errors.Is(err, openvpn.ErrPeerCertificatePurpose), errors.Is(err, openvpn.ErrPeerCertificateRevoked):
		return "il certificato del server non è quello della configurazione"
	case errors.Is(err, openvpn.ErrCipherNegotiationFailed):
		return "nessun cifrario in comune con il server"
	case errors.Is(err, openvpn.ErrCompressionPushRejected):
		return "il server pretende la compressione, che non è sicura"
	case errors.Is(err, openvpn.ErrHandshakeTimeout):
		return "il server non risponde"
	}
	return "collegamento al server non riuscito"
}

// probe: il server risponde ancora? Con OpenVPN un sito che tace non si
// distingue da un tunnel caduto, quindi lo si chiede al DNS del tunnel.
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
		// Qualunque risposta va bene, anche "non esiste".
		_, _ = stack.LookupContextHost(ctx, "palinsestra.invalid")
		cancel()
		t.mu.Lock()
		t.probing = false
		t.mu.Unlock()
	}()
}

// recover: se il motore si crede collegato, ricomincia. Altrimenti ritenta da
// sé, ma a intervalli che arrivano al minuto: uno nuovo riparte subito, dopo
// avergli lasciato il tempo di farcela.
func (t *ovpnTunnel) recover() bool {
	if t.client.Ready() {
		t.client.RestartSession()
		return false
	}
	return time.Since(t.opened) > 40*time.Second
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
