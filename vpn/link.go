// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

package main

import (
	"context"
	"errors"
	"net"
	"net/netip"
	"strconv"
	"strings"
	"sync"
	"time"

	"golang.zx2c4.com/wireguard/tun/netstack"
)

var (
	errNotAllowed = errors.New("indirizzo fuori dalle reti della VPN")
	errNotLocal   = errors.New("nome locale con indirizzo pubblico")
	errDown       = errors.New("la VPN non è collegata")
	errNoServer   = errors.New("server della VPN non trovato")
)

const (
	// Senza traffico per questo tempo ci si scollega da soli.
	idleAfter = 3 * time.Minute
	// Quanto si aspetta un tunnel che si sta collegando.
	patience = 12 * time.Second
	// Ogni quanto si ricomincia da capo se il server non risponde.
	retryEvery = 15 * time.Second
	// Silenzio dopo il quale si chiede al server se c'è ancora.
	quiet = 8 * time.Second
)

// engine è un tunnel aperto, WireGuard oppure OpenVPN.
type engine interface {
	Status(now time.Time) Status
	// network è la rete dentro il tunnel (nil = non ancora pronta), con gli
	// indirizzi che ha qui.
	network() (*netstack.Net, []netip.Addr)
	allows(addr netip.Addr) bool
	probe()
	// recover ritenta; true = meglio ricominciare con un tunnel nuovo.
	recover() bool
	Close()
}

// plan è una configurazione controllata, pronta da collegare.
type plan struct {
	kind     string // wireguard, openvpn
	endpoint string
	full     bool
	login    bool // servono nome utente e password
	private  []netip.Prefix
	open     func() (engine, error)
}

func makePlan(config, username, password string) (*plan, error) {
	if isOpenVPN(config) {
		c, err := parseOpenVPN(config, username, password)
		if err != nil {
			return nil, err
		}
		private := c.private
		if private == nil {
			private = []netip.Prefix{}
		}
		return &plan{
			kind: "openvpn", endpoint: c.endpoint(), private: private, full: !c.options.Pull.RouteNoPull,
			login: c.needsLogin && c.options.Authentication.Username == "",
			open:  func() (engine, error) { return openOVPN(c) },
		}, nil
	}
	c, err := parseConfig(config)
	if err != nil {
		return nil, err
	}
	return &plan{
		kind: "wireguard", endpoint: c.Peers[0].Endpoint, full: c.full(), private: c.privateRanges(),
		open: func() (engine, error) { return openTunnel(c) },
	}, nil
}

// Link collega la VPN quando serve e la scollega quando non serve più.
type Link struct {
	plan *plan
	// Se la VPN non va: true ferma tutto, false passa dalla rete normale.
	block bool
	idle  time.Duration

	mu     sync.Mutex
	engine engine
	status Status
	// Da quando si prova a collegarsi senza riuscirci.
	since    time.Time
	tried    time.Time
	lastUse  time.Time
	lastRx   uint64
	rxAt     time.Time
	txAtRx   uint64
	direct   bool // l'ultimo collegamento è andato dalla rete normale
	conns    map[*tracked]struct{}
	changed  chan struct{}
	finished bool
}

func newLink(p *plan, block bool) *Link {
	return &Link{
		plan: p, block: block, idle: idleAfter,
		status:  Status{State: "idle", Handshake: -1},
		conns:   map[*tracked]struct{}{},
		changed: make(chan struct{}),
	}
}

// wake segna che la VPN serve e, se è spenta, la fa partire.
func (l *Link) wake() {
	l.mu.Lock()
	defer l.mu.Unlock()
	now := time.Now()
	l.lastUse = now
	if l.engine != nil || l.finished {
		return
	}
	l.since, l.tried, l.rxAt, l.lastRx, l.txAtRx = now, now, now, 0, 0
	e, err := l.plan.open()
	if err != nil {
		l.set(Status{State: "failed", Handshake: -1, Problem: err.Error()})
		return
	}
	l.engine = e
	l.set(Status{State: "connecting", Handshake: -1})
}

// sleep chiude il tunnel (di nuovo pronto al prossimo uso).
func (l *Link) sleep() {
	l.mu.Lock()
	e := l.engine
	l.engine = nil
	l.direct = false
	l.drop()
	l.set(Status{State: "idle", Handshake: -1})
	l.mu.Unlock()
	if e != nil {
		e.Close()
	}
}

func (l *Link) close() {
	l.mu.Lock()
	l.finished = true
	l.mu.Unlock()
	l.sleep()
}

// set va chiamata con mu preso.
func (l *Link) set(s Status) {
	was := l.status.State
	l.status = s
	if was != s.State {
		close(l.changed)
		l.changed = make(chan struct{})
	}
}

// drop chiude i collegamenti dentro il tunnel: chi li usa ricomincia subito,
// invece di aspettare dati che non arriveranno. Con mu preso.
func (l *Link) drop() {
	for c := range l.conns {
		go c.Conn.Close()
	}
}

// tick aggiorna lo stato, una volta al secondo.
func (l *Link) tick(now time.Time) {
	l.mu.Lock()
	e := l.engine
	l.mu.Unlock()
	if e == nil {
		return
	}
	s := e.Status(now)
	l.mu.Lock()
	if l.engine != e {
		l.mu.Unlock()
		return
	}
	if s.State != l.status.State {
		if l.status.State == "up" {
			l.since = now
			l.drop()
		}
		if s.State == "up" {
			l.since, l.direct = time.Time{}, false
		}
	}
	if s.Received != l.lastRx {
		l.lastRx, l.rxAt, l.txAtRx = s.Received, now, s.Sent
	}
	l.set(s)
	probe := s.State == "up" && now.Sub(l.rxAt) > quiet && s.Sent > l.txAtRx
	again := (s.State == "down" || s.State == "connecting") && now.Sub(l.tried) > retryEvery
	if again {
		l.tried = now
	}
	unused := len(l.conns) == 0 && now.Sub(l.lastUse) > l.idle
	l.mu.Unlock()
	switch {
	case unused:
		// Anche dopo un rifiuto: al prossimo uso si riprova.
		l.sleep()
	case again:
		if e.recover() {
			l.reopen(e)
		}
	case probe:
		e.probe()
	}
}

func (l *Link) current() (s Status, direct bool) {
	l.mu.Lock()
	defer l.mu.Unlock()
	return l.status, l.direct
}

func (l *Link) reopen(old engine) {
	e, err := l.plan.open()
	if err != nil {
		return
	}
	l.mu.Lock()
	if l.engine == old {
		l.engine = e
	} else {
		old = e
	}
	l.mu.Unlock()
	old.Close()
}

// ready aspetta che il tunnel sia collegato, ma non all'infinito: dopo un
// po' di tentativi a vuoto risponde subito di no.
func (l *Link) ready(ctx context.Context) (engine, error) {
	l.wake()
	for {
		l.mu.Lock()
		e, state, since, changed := l.engine, l.status.State, l.since, l.changed
		l.mu.Unlock()
		left := time.Until(since.Add(patience))
		switch {
		case state == "up" && e != nil:
			return e, nil
		case state == "failed", state == "idle", state != "up" && left <= 0:
			return nil, errDown
		}
		timer := time.NewTimer(left)
		select {
		case <-changed:
		case <-timer.C:
		case <-ctx.Done():
			timer.Stop()
			return nil, ctx.Err()
		}
		timer.Stop()
	}
}

// Dial apre un collegamento TCP: dal tunnel, o diretto per la rete di casa.
// Fuori dal tunnel verso Internet solo se [block] è spento e la VPN non va, o
// non porta a quell'indirizzo.
func (l *Link) Dial(ctx context.Context, address string) (net.Conn, error) {
	host, portText, err := net.SplitHostPort(address)
	if err != nil {
		return nil, err
	}
	n, err := strconv.ParseUint(portText, 10, 16)
	if err != nil || n == 0 {
		return nil, errors.New("porta non valida")
	}
	port := uint16(n)
	if isLocal(host, l.plan.private) {
		return dialLocal(ctx, host, port)
	}
	e, err := l.ready(ctx)
	if err == nil {
		var c net.Conn
		inside, cancel := l.whileUp(ctx)
		c, err = dialInside(inside, e, host, port)
		cancel()
		if err == nil {
			return l.track(c), nil
		}
		// Il tunnel è caduto mentre ci si provava.
		if s, _ := l.current(); s.State != "up" && !errors.Is(err, errNotAllowed) {
			err = errDown
		}
	}
	if l.block || !errors.Is(err, errDown) && !errors.Is(err, errNotAllowed) {
		return nil, err
	}
	d := net.Dialer{Timeout: 15 * time.Second}
	c, dialErr := d.DialContext(ctx, "tcp", address)
	if dialErr != nil {
		return nil, dialErr
	}
	if errors.Is(err, errDown) {
		l.mu.Lock()
		l.direct = l.status.State != "up"
		l.mu.Unlock()
	}
	return c, nil
}

// whileUp finisce prima se il tunnel cade.
func (l *Link) whileUp(ctx context.Context) (context.Context, context.CancelFunc) {
	inside, cancel := context.WithCancel(ctx)
	l.mu.Lock()
	changed, up := l.changed, l.status.State == "up"
	l.mu.Unlock()
	if !up {
		cancel()
		return inside, cancel
	}
	go func() {
		select {
		case <-changed:
			cancel()
		case <-inside.Done():
		}
	}()
	return inside, cancel
}

// dialInside smette appena ctx finisce: la ricerca dei nomi di netstack da
// sola continuerebbe fino alla sua scadenza.
func dialInside(ctx context.Context, e engine, host string, port uint16) (net.Conn, error) {
	type result struct {
		conn net.Conn
		err  error
	}
	out := make(chan result, 1)
	go func() {
		c, err := lookAndDial(ctx, e, host, port)
		out <- result{c, err}
	}()
	select {
	case r := <-out:
		return r.conn, r.err
	case <-ctx.Done():
		go func() {
			if r := <-out; r.conn != nil {
				r.conn.Close()
			}
		}()
		return nil, ctx.Err()
	}
}

func lookAndDial(ctx context.Context, e engine, host string, port uint16) (net.Conn, error) {
	stack, own := e.network()
	if stack == nil {
		return nil, errDown
	}
	names, err := stack.LookupContextHost(ctx, host)
	if err != nil {
		return nil, err
	}
	failure := errNotAllowed
	for i, name := range names {
		addr, err := netip.ParseAddr(name)
		if err != nil || !e.allows(addr) || !speaks(own, addr) {
			continue
		}
		// Un indirizzo che non risponde lascia tempo agli altri.
		one, cancel := ctx, context.CancelFunc(func() {})
		if deadline, ok := ctx.Deadline(); ok {
			one, cancel = context.WithTimeout(ctx, time.Until(deadline)/time.Duration(len(names)-i))
		}
		c, err := stack.DialContextTCPAddrPort(one, netip.AddrPortFrom(addr, port))
		cancel()
		if err == nil {
			return c, nil
		}
		failure = err
	}
	return nil, failure
}

// speaks: senza un indirizzo IPv6 nel tunnel l'IPv6 non va da nessuna parte.
func speaks(own []netip.Addr, addr netip.Addr) bool {
	for _, a := range own {
		if a.Is4() == addr.Is4() {
			return true
		}
	}
	return false
}

// tracked è un collegamento dentro il tunnel: finché ce n'è uno la VPN serve.
type tracked struct {
	net.Conn
	link *Link
	once sync.Once
}

func (l *Link) track(c net.Conn) net.Conn {
	t := &tracked{Conn: c, link: l}
	l.mu.Lock()
	l.conns[t] = struct{}{}
	l.mu.Unlock()
	return t
}

func (t *tracked) Close() error {
	t.once.Do(func() {
		t.link.mu.Lock()
		delete(t.link.conns, t)
		t.link.lastUse = time.Now()
		t.link.mu.Unlock()
	})
	return t.Conn.Close()
}

func (t *tracked) CloseWrite() error {
	if w, ok := t.Conn.(interface{ CloseWrite() error }); ok {
		return w.CloseWrite()
	}
	return nil
}

// isLocal segue le stesse regole di NetworkOptions.isLocal nell'app. private
// sono le reti di casa che stanno dall'altra parte del tunnel.
func isLocal(host string, private []netip.Prefix) bool {
	addr, err := netip.ParseAddr(host)
	if err != nil {
		h := strings.ToLower(strings.TrimSuffix(host, "."))
		return !strings.Contains(h, ".") || strings.HasSuffix(h, ".local") || strings.HasSuffix(h, ".lan")
	}
	addr = addr.Unmap()
	for _, p := range private {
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
