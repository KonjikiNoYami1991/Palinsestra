// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

package main

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"net/netip"
	"net/url"
	"strings"
	"testing"
	"time"

	"golang.org/x/net/dns/dnsmessage"
	"golang.zx2c4.com/wireguard/tun/netstack"

	"palinsestra/vpn/fake"
)

const key = "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAE="

func conf(allowed string) string {
	return "\ufeff[Interface]\r\nPrivateKey = " + key + "\r\nAddress = 10.2.0.2/32, fd00::2/128\r\n" +
		"DNS = 10.2.0.1, casa.example # commento\r\nPostUp = rm -rf /\r\n" +
		"[Peer]\r\nPublicKey=" + key + "\r\nEndpoint = vpn.example:51820\r\nAllowedIPs = " + allowed + "\r\n"
}

func TestParseConfig(t *testing.T) {
	c, err := parseConfig(conf("0.0.0.0/0, ::/0"))
	if err != nil {
		t.Fatal(err)
	}
	if len(c.Addresses) != 2 || len(c.DNS) != 1 || c.MTU != 1420 || c.Peers[0].keepalive != 25 {
		t.Fatalf("%+v", c)
	}
	if !c.full() || len(c.privateRanges()) != 0 {
		t.Fatal("all traffic, home network direct")
	}
	for allowed, full := range map[string]bool{
		"0.0.0.0/1, 128.0.0.0/1": true, "192.168.7.0/24": false, "10.2.0.1/32,8.0.0.0/8": false,
	} {
		c, err := parseConfig(conf(allowed))
		if err != nil || c.full() != full {
			t.Errorf("%s: %v %v", allowed, c.full(), err)
		}
	}
}

func TestParseConfigErrors(t *testing.T) {
	good := conf("0.0.0.0/0")
	secret := "QUESTA-NON-SI-DEVE-LEGGERE"
	for name, text := range map[string]string{
		"vuoto":        "",
		"playlist":     "#EXTM3U\nhttp://a.example/x",
		"chiave":       strings.Replace(good, "PrivateKey = "+key, "PrivateKey = "+secret, 1),
		"amnezia":      strings.Replace(good, "[Peer]", "Jc = 4\n[Peer]", 1),
		"senza server": strings.Replace(good, "Endpoint = vpn.example:51820", "", 1),
		"porta":        strings.Replace(good, "51820", "0", 1),
		"reti":         strings.Replace(good, "0.0.0.0/0", "tutto", 1),
	} {
		_, err := parseConfig(text)
		if err == nil {
			t.Errorf("%s: accepted", name)
		} else if strings.Contains(err.Error(), secret) {
			t.Errorf("%s: the message contains the key", name)
		}
	}
}

func TestHealth(t *testing.T) {
	start := time.Unix(1e9, 0)
	var h health
	check := func(sec int, s Status, want string) {
		t.Helper()
		if got := h.next(s, start.Add(time.Duration(sec)*time.Second)); got != want {
			t.Errorf("at %d s: %s instead of %s", sec, got, want)
		}
	}
	check(0, Status{Handshake: -1, Sent: 148}, "connecting")
	check(1, Status{Handshake: 0, Received: 92, Sent: 148}, "up")
	check(60, Status{Handshake: 59, Received: 92, Sent: 212}, "up")    // idle, only signals
	check(61, Status{Handshake: 60, Received: 92, Sent: 2000}, "down") // it asks and nobody answers
	check(62, Status{Handshake: 61, Received: 5000, Sent: 2100}, "up")
	check(63, Status{Handshake: 181, Received: 5100, Sent: 2100}, "down")
}

// client starts the whole program, as the app does.
type client struct {
	t      *testing.T
	in     *io.PipeWriter
	events *json.Decoder
	out    io.Reader
	done   chan int
	port   int
	proxy  *http.Client
}

func start(t *testing.T, config string) *client {
	t.Helper()
	return startWith(t, request{Config: config, Block: true})
}

func startWith(t *testing.T, req request) *client {
	t.Helper()
	in, stdin := io.Pipe()
	stdout, out := io.Pipe()
	c := &client{t: t, in: stdin, out: stdout, events: json.NewDecoder(stdout), done: make(chan int, 1)}
	go func() { c.done <- run(in, out); out.Close() }()
	line, _ := json.Marshal(req)
	if _, err := stdin.Write(append(line, '\n')); err != nil {
		t.Fatal(err)
	}
	var ready summary
	if err := c.events.Decode(&ready); err != nil || ready.Event != "ready" {
		t.Fatalf("%+v %v", ready, err)
	}
	c.port = ready.Port
	at := &url.URL{Scheme: "http", Host: fmt.Sprintf("127.0.0.1:%d", ready.Port)}
	c.proxy = &http.Client{Transport: &http.Transport{Proxy: http.ProxyURL(at)}, Timeout: 25 * time.Second}
	t.Cleanup(func() { stdin.Close(); go io.Copy(io.Discard, stdout) })
	return c
}

// send sends a command, as the app does after the first line.
func (c *client) send(line string) {
	c.t.Helper()
	if _, err := io.WriteString(c.in, line+"\n"); err != nil {
		c.t.Fatal(err)
	}
}

// waitFor starts the connection and waits for it to reach the wanted state.
func (c *client) waitFor(state string) {
	c.t.Helper()
	c.send(`{"connect": true}`)
	for {
		var e statusEvent
		if err := c.events.Decode(&e); err != nil {
			c.t.Fatal(err)
		}
		if e.State == state {
			go func() {
				for c.events.Decode(&e) == nil {
				}
			}()
			return
		}
	}
}

// waitUp waits for the connection and leaves the events to the caller.
func (c *client) waitUp() {
	c.t.Helper()
	c.send(`{"connect": true}`)
	var e statusEvent
	for e.State != "up" {
		if err := c.events.Decode(&e); err != nil {
			c.t.Fatal(err)
		}
	}
}

func (c *client) get(url string) (int, string) {
	c.t.Helper()
	res, err := c.proxy.Get(url)
	if err != nil {
		c.t.Fatal(err)
	}
	defer res.Body.Close()
	body, _ := io.ReadAll(res.Body)
	return res.StatusCode, string(body)
}

func server(t *testing.T) *fake.Server {
	t.Helper()
	s, err := fake.Start()
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(s.Close)
	return s
}

func TestTunnel(t *testing.T) {
	t.Parallel()
	s := server(t)
	l, err := s.Listen(80)
	if err != nil {
		t.Fatal(err)
	}
	var seen http.Header
	go http.Serve(l, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		seen = r.Header.Clone()
		if r.URL.Path == "/lungo" { // in pieces, without Content-Length
			for i := range 3 {
				fmt.Fprintf(w, "%d", i)
				w.(http.Flusher).Flush()
			}
			return
		}
		fmt.Fprint(w, r.Host, " ", strings.Split(r.RemoteAddr, ":")[0], " ", r.URL)
	}))
	c := start(t, s.Config("0.0.0.0/0, ::/0"))
	c.waitFor("up")

	// http, with the DNS that answers only in the tunnel.
	if code, body := c.get("http://" + fake.Host + "/a?b=c"); code != 200 || body != fake.Host+" 10.9.0.2 /a?b=c" {
		t.Fatal(code, body)
	}
	if s.Queries.Load() == 0 {
		t.Fatal("the name did not go through the tunnel's DNS")
	}
	if _, ok := seen["X-Forwarded-For"]; ok || seen.Get("Via") != "" {
		t.Fatal("the proxy is visible", seen)
	}
	if _, body := c.get("http://" + fake.Host + "/lungo"); body != "012" {
		t.Fatal(body)
	}

	// CONNECT, with a lot of data.
	big := bytes.Repeat([]byte("palinsestra "), 200_000)
	tls, err := s.Listen(443)
	if err != nil {
		t.Fatal(err)
	}
	go func() {
		x, err := tls.Accept()
		if err == nil {
			x.Write(big)
			x.Close()
		}
	}()
	raw := c.connect(fake.Host + ":443")
	if got, _ := io.ReadAll(raw); !bytes.Equal(got, big) {
		t.Fatalf("%d bytes arrived out of %d", len(got), len(big))
	}

	// Radios that answer "ICY 200 OK": they pass as they are.
	radio, err := s.Listen(8000)
	if err != nil {
		t.Fatal(err)
	}
	go func() {
		x, err := radio.Accept()
		if err == nil {
			http.ReadRequest(bufio.NewReader(x))
			io.WriteString(x, "ICY 200 OK\r\nicy-name: x\r\n\r\nmusica")
			x.Close()
		}
	}()
	x, err := net.Dial("tcp", fmt.Sprintf("127.0.0.1:%d", c.port))
	if err != nil {
		t.Fatal(err)
	}
	fmt.Fprintf(x, "GET http://%s:8000/ HTTP/1.1\r\nHost: %s:8000\r\n\r\n", fake.Host, fake.Host)
	if got, _ := io.ReadAll(x); string(got) != "ICY 200 OK\r\nicy-name: x\r\n\r\nmusica" {
		t.Fatalf("%q", got)
	}

	// The home network stays reachable, directly.
	home := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { fmt.Fprint(w, "casa") }))
	defer home.Close()
	if _, body := c.get(home.URL); body != "casa" {
		t.Fatal(body)
	}

	// The app closes: the program does too, and the proxy with it.
	c.in.Close()
	select {
	case code := <-c.done:
		if code != 0 {
			t.Fatal(code)
		}
	case <-time.After(5 * time.Second):
		t.Fatal("it stays on")
	}
	if x, err := net.Dial("tcp", fmt.Sprintf("127.0.0.1:%d", c.port)); err == nil {
		x.Close()
		t.Fatal("the proxy still answers")
	}
}

// connect opens a CONNECT and returns the connection.
func (c *client) connect(address string) io.Reader {
	c.t.Helper()
	x, err := net.Dial("tcp", fmt.Sprintf("127.0.0.1:%d", c.port))
	if err != nil {
		c.t.Fatal(err)
	}
	c.t.Cleanup(func() { x.Close() })
	fmt.Fprintf(x, "CONNECT %s HTTP/1.1\r\nHost: %s\r\n\r\n", address, address)
	r := bufio.NewReader(x)
	res, err := http.ReadResponse(r, &http.Request{Method: http.MethodConnect})
	if err != nil || res.StatusCode != 200 {
		c.t.Fatal(res, err)
	}
	return r
}

// Whoever watched has gone, but the site keeps the connection open: the VPN must disconnect anyway.
func TestDisconnectsWhenAbandoned(t *testing.T) {
	near, far := net.Pipe()
	link := newLink(&plan{}, false)
	link.idle = 50 * time.Millisecond
	link.engine = stillUp{}
	link.status.State = "up"
	link.lastUse = time.Now()
	listener, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer listener.Close()
	go serveProxy(listener, func(context.Context, string) (net.Conn, error) { return link.track(near), nil })
	go io.Copy(io.Discard, far) // a site that never closes
	x, err := net.Dial("tcp", listener.Addr().String())
	if err != nil {
		t.Fatal(err)
	}
	fmt.Fprint(x, "CONNECT a.example:443 HTTP/1.1\r\nHost: a.example:443\r\n\r\n")
	if _, err := bufio.NewReader(x).ReadString('\n'); err != nil {
		t.Fatal(err)
	}
	link.tick(time.Now().Add(time.Second))
	if s, _ := link.current(); s.State != "up" {
		t.Fatal("in use: it must stay connected")
	}
	x.Close()
	for limit := time.Now().Add(3 * time.Second); ; time.Sleep(50 * time.Millisecond) {
		link.tick(time.Now().Add(time.Second))
		if s, _ := link.current(); s.State == "idle" {
			return
		}
		if time.Now().After(limit) {
			t.Fatal("still connected, for nobody")
		}
	}
}

// The other side has vanished without closing: silence does not keep the VPN on for ever.
func TestDisconnectsWhenSilent(t *testing.T) {
	near, far := net.Pipe()
	defer far.Close()
	link := newLink(&plan{}, false)
	link.engine = stillUp{}
	link.status.State = "up"
	c := link.track(near)
	go io.Copy(c, strings.NewReader("hello"))
	_, _ = io.ReadFull(far, make([]byte, 5))
	link.tick(time.Now().Add(idleAfter + time.Second))
	if s, _ := link.current(); s.State != "up" {
		t.Fatal("a short pause must not cut a connection")
	}
	link.tick(time.Now().Add(silentAfter + time.Second))
	if s, _ := link.current(); s.State != "idle" {
		t.Fatal("still connected, in silence")
	}
}

// stillUp is a tunnel that always works.
type stillUp struct{}

func (stillUp) Status(time.Time) Status                { return Status{State: "up"} }
func (stillUp) network() (*netstack.Net, []netip.Addr) { return nil, nil }
func (stillUp) allows(netip.Addr) bool                 { return true }
func (stillUp) probe()                                 {}
func (stillUp) recover() bool                          { return false }
func (stillUp) Close()                                 {}

// scripted is a tunnel that says what the test wants.
type scripted struct {
	stillUp
	status *Status
}

func (s scripted) Status(time.Time) Status { return *s.status }

// scriptedLink is in use, with a tunnel whose state is *status; opened counts the attempts.
func scriptedLink(block bool, status *Status) (link *Link, opened *int) {
	opened = new(int)
	link = newLink(&plan{open: func() (engine, error) { *opened++; return scripted{status: status}, nil }}, block)
	link.wake()
	return link, opened
}

// The server ends the session while a channel goes on asking: the VPN comes back by itself, without
// insisting with a password that was refused.
func TestReopensWhatCanPass(t *testing.T) {
	status := &Status{State: "up"}
	link, opened := scriptedLink(true, status)
	link.idle = 1000 * time.Hour // always in use
	now := time.Now()
	after := func(d time.Duration, want int) {
		t.Helper()
		now = now.Add(d)
		link.tick(now)
		if *opened != want {
			t.Fatalf("%v later, %d attempts instead of %d", d, *opened, want)
		}
	}
	after(3*time.Hour, 1)
	*status = Status{State: "failed", ended: true}
	after(time.Second, 1)
	after(endedAfter, 1)
	after(time.Second, 2)
	*status = Status{State: "up"}
	after(time.Hour, 2)
	*status = Status{State: "failed", refused: true}
	after(time.Second, 2)
	after(refusedAfter, 2)
	after(time.Second, 3)
	after(refusedAfter+time.Second, 3)
	after(refusedAfter, 4)
	*status = Status{State: "up"}
	after(time.Second, 4)
	*status = Status{State: "failed", refused: true}
	after(time.Second, 4)
	after(refusedAfter+time.Second, 5)
	// A wrong certificate stays wrong.
	*status = Status{State: "up"}
	after(time.Second, 5)
	*status = Status{State: "failed"}
	after(time.Second, 5)
	after(100*time.Hour, 5)
}

// With the block on nobody else would say why the channels do not open.
func TestSilentServerIsReported(t *testing.T) {
	link, _ := scriptedLink(true, &Status{State: "connecting"})
	link.tick(time.Now())
	if s, _ := link.current(); s.Problem != "" {
		t.Fatal("too early:", s.Problem)
	}
	link.tick(time.Now().Add(patience))
	if s, _ := link.current(); s.State != "connecting" || s.Problem != errSilent.Error() {
		t.Fatalf("%+v", s)
	}
}

// outsideDNS makes every name lead to this computer: a site on the Internet, reachable from the
// normal network too.
func outsideDNS(t *testing.T) {
	t.Helper()
	c, err := net.ListenPacket("udp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	go func() {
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
			q.Response, q.Additionals = true, nil
			if q.Questions[0].Type == dnsmessage.TypeA {
				q.Answers = []dnsmessage.Resource{{
					Header: dnsmessage.ResourceHeader{
						Name: q.Questions[0].Name, Type: dnsmessage.TypeA, Class: dnsmessage.ClassINET, TTL: 1,
					},
					Body: &dnsmessage.AResource{A: [4]byte{127, 0, 0, 1}},
				}}
			}
			if out, err := q.Pack(); err == nil {
				_, _ = c.WriteTo(out, from)
			}
		}
	}()
	old := net.DefaultResolver
	net.DefaultResolver = &net.Resolver{PreferGo: true, Dial: func(ctx context.Context, _, _ string) (net.Conn, error) {
		var d net.Dialer
		return d.DialContext(ctx, "udp", c.LocalAddr().String())
	}}
	t.Cleanup(func() { net.DefaultResolver = old; c.Close() })
}

// A channel that is one long connection started from the normal network while the VPN was down: it
// is said for as long as it lasts, and when the VPN is back it is closed, so that it starts again
// inside.
func TestStreamOutsideComesBackInside(t *testing.T) {
	outsideDNS(t)
	site, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer site.Close()
	go func() {
		c, err := site.Accept()
		for err == nil {
			_, err = c.Write(make([]byte, 100))
			time.Sleep(5 * time.Millisecond)
		}
	}()
	status := &Status{State: "down"}
	link, opened := scriptedLink(false, status)
	link.since = time.Now().Add(-patience) // already waited long enough
	c, err := link.Dial(t.Context(), fmt.Sprintf("canale.example:%d", site.Addr().(*net.TCPAddr).Port))
	if err != nil {
		t.Fatal(err)
	}
	ended := make(chan struct{})
	go func() { _, _ = io.Copy(io.Discard, c); close(ended) }()
	// Without new connections, for longer than it takes to disconnect by itself.
	link.tick(time.Now().Add(idleAfter + time.Second))
	if s, direct := link.current(); !direct || s.State != "down" {
		t.Fatalf("still outside, but %q, direct=%v", s.State, direct)
	}
	// Whoever presses Test does not cut it either, if the VPN still does not work.
	link.connect()
	link.tick(time.Now())
	if _, direct := link.current(); !direct || *opened != 2 {
		t.Fatal("cut by a new attempt")
	}
	select {
	case <-ended:
		t.Fatal("cut with the VPN still down")
	case <-time.After(50 * time.Millisecond):
	}
	status.State = "up"
	link.tick(time.Now())
	if s, direct := link.current(); direct || s.State != "up" {
		t.Fatalf("%q, direct=%v", s.State, direct)
	}
	select {
	case <-ended:
	case <-time.After(3 * time.Second):
		t.Fatal("the VPN is back, but the channel stays outside")
	}
}

// Test, or the search by country for another channel, must not cut what is being recorded through
// the same VPN.
func TestConnectLeavesWhoIsUsingItAlone(t *testing.T) {
	s := server(t)
	l, err := s.Listen(8080)
	if err != nil {
		t.Fatal(err)
	}
	go func() {
		c, err := l.Accept()
		for err == nil {
			_, err = c.Write(make([]byte, 1000))
			time.Sleep(time.Millisecond)
		}
	}()
	c := start(t, s.Config("0.0.0.0/0"))
	c.waitFor("up")
	recording := c.connect(fake.Host + ":8080")
	if _, err := io.ReadFull(recording, make([]byte, 5000)); err != nil {
		t.Fatal(err)
	}
	c.send(`{"connect": true}`)
	if _, err := io.ReadFull(recording, make([]byte, 300_000)); err != nil {
		t.Fatal("cut:", err)
	}
}

func TestOnlyAllowedNetworks(t *testing.T) {
	s := server(t)
	c := start(t, s.Config("10.9.0.1/32"))
	c.waitFor("up")
	if code, _ := c.get("http://" + fake.Outside + "/"); code != http.StatusForbidden {
		t.Fatal("outside the tunnel's networks it must be refused:", code)
	}
}

// The server disappears: nothing must go out in clear, and the state must say so.
func TestServerGone(t *testing.T) {
	t.Parallel()
	outside := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		t.Error("went out in clear")
	}))
	defer outside.Close()
	s := server(t)
	c := start(t, s.Config("0.0.0.0/0, ::/0"))
	c.waitFor("up")
	s.Close()
	go c.proxy.Get("http://" + fake.Host + "/")
	res, err := c.proxy.Get("http://" + fake.Host + "/")
	if err == nil && res.StatusCode < 500 {
		t.Fatal(res.Status)
	}
}

func TestServerGoneStatus(t *testing.T) {
	t.Parallel()
	s := server(t)
	c := start(t, s.Config("0.0.0.0/0"))
	c.send(`{"connect": true}`)
	var e statusEvent
	for e.State != "up" {
		if err := c.events.Decode(&e); err != nil {
			t.Fatal(err)
		}
	}
	s.Close()
	go c.proxy.Get("http://" + fake.Host + "/")
	limit := time.Now().Add(50 * time.Second)
	for e.State != "down" {
		if err := c.events.Decode(&e); err != nil || time.Now().After(limit) {
			t.Fatal("the drop is not visible", e, err)
		}
	}
}

func TestIsLocal(t *testing.T) {
	c, err := parseConfig(conf("0.0.0.0/0, 192.168.7.0/24"))
	if err != nil {
		t.Fatal(err)
	}
	for host, want := range map[string]bool{
		"127.0.0.1": true, "::1": true, "192.168.1.5": true, "nas": true, "tv.lan": true,
		"192.168.7.5": false, "8.8.8.8": false, "example.com": false, "::ffff:8.8.8.8": false,
		"localhost": true, "::ffff:127.0.0.1": true,
	} {
		if isLocal(host, c.privateRanges()) != want {
			t.Errorf("%s: expected %v", host, want)
		}
	}
	if isHome(netip.MustParseAddr("8.8.8.8")) {
		t.Error("a local name cannot lead to a public address")
	}
}
