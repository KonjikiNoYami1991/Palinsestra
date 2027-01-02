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
	errNotAllowed = errors.New(tr("address outside the VPN's networks", "indirizzo fuori dalle reti della VPN"))
	errNotLocal   = errors.New(tr("local name with a public address", "nome locale con indirizzo pubblico"))
	errDown       = errors.New(tr("the VPN is not connected", "la VPN non è collegata"))
	errNoServer   = errors.New(tr("VPN server not found", "server della VPN non trovato"))
	errSilent     = errors.New(tr("the server does not answer", "il server non risponde"))
)

const (
	// Unused for this long it disconnects by itself: just enough not to do so between one piece of
	// a channel and the next.
	idleAfter = 30 * time.Second
	// An open connection nothing passes through (a paused channel) counts as use up to here.
	silentAfter = 10 * time.Minute
	// How long to wait for a tunnel that is connecting.
	patience = 12 * time.Second
	// How often to start afresh if the server does not answer.
	retryEvery = 15 * time.Second
	// Silence after which the server is asked whether it is still there.
	quiet = 8 * time.Second
)

var (
	// The server ended the session (maintenance, time limit): it usually takes a new one.
	endedAfter = 30 * time.Second
	// User name and password refused, perhaps only because the previous session still counts. Twice
	// as long from the second time: insisting can lock the account.
	refusedAfter = 5 * time.Minute
)

// engine is an open tunnel, WireGuard or OpenVPN.
type engine interface {
	Status(now time.Time) Status
	// network is the network inside the tunnel (nil = not ready yet), with the addresses it has here.
	network() (*netstack.Net, []netip.Addr)
	allows(addr netip.Addr) bool
	probe()
	// recover retries; true = better to start afresh with a new tunnel.
	recover() bool
	Close()
}

// plan is a checked configuration, ready to connect.
type plan struct {
	kind     string // wireguard, openvpn
	endpoint string
	full     bool
	login    bool // user name and password are needed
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

// Link connects the VPN when it is needed and disconnects it when it no longer is.
type Link struct {
	plan *plan
	// If the VPN does not work: true stops everything, false goes through the normal network.
	block bool
	idle  time.Duration

	mu     sync.Mutex
	engine engine
	status Status
	// Since when it has been trying to connect without success.
	since    time.Time
	tried    time.Time
	lastUse  time.Time
	lastRx   uint64
	rxAt     time.Time
	txAtRx   uint64
	direct   bool // the last connection went through the normal network
	refusals int  // attempts repeated after a refused password
	conns    map[*tracked]struct{}
	// Connections on the normal network only because the VPN was not working.
	outside  map[*tracked]struct{}
	changed  chan struct{}
	finished bool
}

func newLink(p *plan, block bool) *Link {
	return &Link{
		plan: p, block: block, idle: idleAfter,
		status:  Status{State: "idle", Handshake: -1},
		conns:   map[*tracked]struct{}{},
		outside: map[*tracked]struct{}{},
		changed: make(chan struct{}),
	}
}

// wake marks that the VPN is needed and, if it is off, starts it.
func (l *Link) wake() {
	l.mu.Lock()
	defer l.mu.Unlock()
	now := time.Now()
	l.lastUse = now
	if l.engine != nil || l.finished {
		return
	}
	l.since, l.tried, l.rxAt, l.lastRx, l.txAtRx, l.refusals = now, now, now, 0, 0, 0
	e, err := l.plan.open()
	if err != nil {
		l.set(Status{State: "failed", Handshake: -1, Problem: err.Error()})
		return
	}
	l.engine = e
	l.set(Status{State: "connecting", Handshake: -1})
}

// connect starts the VPN right away, afresh if it is not working. One that is up is left alone:
// somebody may be watching or recording through it.
func (l *Link) connect() {
	if s, _ := l.current(); s.State != "up" {
		l.off()
	}
	l.wake()
}

// sleep closes the tunnel (ready again at the next use).
func (l *Link) sleep() {
	l.off()
	l.mu.Lock()
	// With nobody left to retry they would stay outside for good: whoever uses them asks again.
	l.drop(l.outside)
	l.mu.Unlock()
}

// off closes the tunnel and leaves alone what goes through the normal network meanwhile.
func (l *Link) off() {
	l.mu.Lock()
	e := l.engine
	l.engine = nil
	l.direct = false
	l.drop(l.conns)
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

// set must be called with mu held.
func (l *Link) set(s Status) {
	was := l.status.State
	l.status = s
	if was != s.State {
		close(l.changed)
		l.changed = make(chan struct{})
	}
}

// drop closes the connections in set: whoever uses them starts again right away, by the way that is
// right now, instead of waiting for data that will not arrive. With mu held.
func (l *Link) drop(set map[*tracked]struct{}) {
	for c := range set {
		delete(set, c)
		go c.Conn.Close()
	}
}

// tick updates the state, once a second.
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
			l.drop(l.conns)
		}
		switch s.State {
		case "up":
			l.since, l.direct, l.refusals = time.Time{}, false, 0
			l.drop(l.outside)
		case "failed":
			l.tried = now
		}
	}
	if s.State == "connecting" && s.Problem == "" && !l.since.IsZero() && now.Sub(l.since) >= patience {
		s.Problem = errSilent.Error()
	}
	if s.Received != l.lastRx {
		l.lastRx, l.rxAt, l.txAtRx = s.Received, now, s.Sent
	}
	l.set(s)
	probe := s.State == "up" && now.Sub(l.rxAt) > quiet && s.Sent > l.txAtRx
	wait := l.retryAfter(s)
	again := wait > 0 && now.Sub(l.tried) > wait
	if again {
		l.tried = now
		if s.refused {
			l.refusals++
		}
	}
	limit := l.idle
	if len(l.conns)+len(l.outside) > 0 {
		limit = max(limit, silentAfter)
	}
	unused := now.Sub(l.lastUse) > limit
	l.mu.Unlock()
	switch {
	case unused:
		// After a refusal too: it retries at the next use.
		l.sleep()
	case again:
		if s.State == "failed" || e.recover() {
			l.reopen(e)
		}
	case probe:
		e.probe()
	}
}

// retryAfter says how long after the last attempt to try again (0 = not needed, or useless: the
// configuration is at fault). With mu held.
func (l *Link) retryAfter(s Status) time.Duration {
	switch {
	case s.State == "down", s.State == "connecting":
		return retryEvery
	case s.ended:
		return endedAfter
	case s.refused && l.refusals > 0:
		return 2 * refusedAfter
	case s.refused:
		return refusedAfter
	}
	return 0
}

func (l *Link) current() (s Status, direct bool) {
	l.mu.Lock()
	defer l.mu.Unlock()
	return l.status, l.direct || len(l.outside) > 0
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

// ready waits for the tunnel to be connected, but not for ever: after a few failed attempts it
// answers no right away.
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

// Dial opens a TCP connection: through the tunnel, or direct for the home network. Outside the
// tunnel towards the Internet only if [block] is off and the VPN does not work, or does not lead to
// that address.
func (l *Link) Dial(ctx context.Context, address string) (net.Conn, error) {
	host, portText, err := net.SplitHostPort(address)
	if err != nil {
		return nil, err
	}
	n, err := strconv.ParseUint(portText, 10, 16)
	if err != nil || n == 0 {
		return nil, errors.New(tr("invalid port", "porta non valida"))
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
		// The tunnel dropped while trying.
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
	if !errors.Is(err, errDown) {
		return c, nil // the VPN does not lead there: it would be no different later
	}
	l.mu.Lock()
	if l.status.State != "up" {
		defer l.mu.Unlock()
		l.direct = true
		return l.hold(c, l.outside), nil
	}
	l.mu.Unlock()
	// It came back in the meantime.
	c.Close()
	return l.Dial(ctx, address)
}

// whileUp ends early if the tunnel drops.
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

// dialInside stops as soon as ctx ends: on its own netstack's name lookup would go on until its
// deadline.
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
		// An address that does not answer leaves time for the others.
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

// speaks: without an IPv6 address in the tunnel IPv6 goes nowhere.
func speaks(own []netip.Addr, addr netip.Addr) bool {
	for _, a := range own {
		if a.Is4() == addr.Is4() {
			return true
		}
	}
	return false
}

// tracked is a connection inside the tunnel, or outside for want of it: as long as something passes
// through it the VPN is needed.
type tracked struct {
	net.Conn
	link *Link
	set  map[*tracked]struct{} // Link.conns or Link.outside
	once sync.Once
}

func (l *Link) track(c net.Conn) net.Conn {
	l.mu.Lock()
	defer l.mu.Unlock()
	return l.hold(c, l.conns)
}

// hold must be called with mu held.
func (l *Link) hold(c net.Conn, set map[*tracked]struct{}) net.Conn {
	t := &tracked{Conn: c, link: l, set: set}
	set[t] = struct{}{}
	l.lastUse = time.Now()
	return t
}

func (t *tracked) used(n int) {
	if n > 0 {
		t.link.mu.Lock()
		t.link.lastUse = time.Now()
		t.link.mu.Unlock()
	}
}

func (t *tracked) Read(b []byte) (int, error) {
	n, err := t.Conn.Read(b)
	t.used(n)
	return n, err
}

func (t *tracked) Write(b []byte) (int, error) {
	n, err := t.Conn.Write(b)
	t.used(n)
	return n, err
}

func (t *tracked) Close() error {
	t.once.Do(func() {
		t.link.mu.Lock()
		delete(t.set, t)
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

// isLocal follows the same rules as NetworkOptions.isLocal in the app. private are the home
// networks on the other side of the tunnel.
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
