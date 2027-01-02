// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

package main

import (
	"context"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	openvpn "github.com/sagernet/sing-openvpn"

	"palinsestra/vpn/fake"
)

func openvpnServer(t *testing.T) *fake.Server {
	t.Helper()
	s, err := fake.StartOpenVPN()
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(s.Close)
	l, err := s.Listen(80)
	if err != nil {
		t.Fatal(err)
	}
	go http.Serve(l, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		fmt.Fprint(w, strings.Split(r.RemoteAddr, ":")[0])
	}))
	return s
}

func login(s *fake.Server) request {
	return request{Config: s.Config(""), Username: fake.User, Password: fake.Password, Block: true}
}

func TestOpenVPN(t *testing.T) {
	t.Parallel()
	s := openvpnServer(t)
	c := startWith(t, login(s))
	go io.Copy(io.Discard, io.MultiReader(c.events.Buffered(), c.out))
	// Nobody connected it: the first request does.
	if code, body := c.get("http://" + fake.Host + "/"); code != 200 || !strings.HasPrefix(body, "10.9.0.") {
		t.Fatal(code, body)
	}
	if s.Queries.Load() == 0 {
		t.Fatal("the name did not go through the tunnel's DNS")
	}
}

func TestOpenVPNWrongPassword(t *testing.T) {
	t.Parallel()
	s := openvpnServer(t)
	req := login(s)
	req.Password = "sbagliata"
	c := startWith(t, req)
	c.send(`{"connect": true}`)
	limit := time.Now().Add(20 * time.Second)
	for {
		var e statusEvent
		if err := c.events.Decode(&e); err != nil || time.Now().After(limit) {
			t.Fatal(e, err)
		}
		if e.State == "failed" {
			if !strings.Contains(e.Problem, "password") {
				t.Fatal(e.Problem)
			}
			return
		}
	}
}

// A time limit on the session: the server closes it, and takes a new one right away.
func TestOpenVPNSessionEnded(t *testing.T) {
	old := endedAfter
	endedAfter = time.Second
	defer func() { endedAfter = old }()
	s, err := fake.StartOpenVPNWith("session-timeout 1")
	if err != nil {
		t.Fatal(err)
	}
	defer s.Close()
	link := newLink(mustPlan(t, login(s)), true)
	defer link.close()
	link.wake()
	connect(t, link)
	for _, want := range []string{"failed", "up"} {
		limit := time.Now().Add(15 * time.Second)
		for state := ""; state != want; time.Sleep(50 * time.Millisecond) {
			if time.Now().After(limit) {
				t.Fatalf("it stays %q instead of %q", state, want)
			}
			link.wake() // the channel goes on asking
			link.tick(time.Now())
			now, _ := link.current()
			state = now.State
		}
	}
}

// withSilentServer puts before the server of config one that never answers.
func withSilentServer(t *testing.T, config string) string {
	t.Helper()
	hole, err := net.ListenPacket("udp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { hole.Close() })
	config = strings.Replace(config, "remote-random\r\n", "", 1)
	return strings.Replace(config, "remote 127.0.0.1",
		fmt.Sprintf("remote 127.0.0.1 %d\r\nremote 127.0.0.1", hole.LocalAddr().(*net.UDPAddr).Port), 1)
}

// The first server of the file is off: the others are tried.
func TestOpenVPNNextServer(t *testing.T) {
	old := handWindow
	handWindow = 2 * time.Second
	defer func() { handWindow = old }()
	req := login(openvpnServer(t))
	req.Config = withSilentServer(t, req.Config)
	link := newLink(mustPlan(t, req), true)
	defer link.close()
	link.wake()
	connect(t, link)
	// The next time it begins with the one that answers.
	link.sleep()
	begun := time.Now()
	link.wake()
	connect(t, link)
	if d := time.Since(begun); d > handWindow {
		t.Fatal("again from the one that is off:", d)
	}
}

// With a long wait of its own in the file it starts afresh from the next one.
func TestOpenVPNNextServerAfterRestart(t *testing.T) {
	req := login(openvpnServer(t))
	req.Config = "hand-window 60\r\n" + withSilentServer(t, req.Config)
	link := newLink(mustPlan(t, req), true)
	defer link.close()
	link.wake()
	time.Sleep(200 * time.Millisecond) // it has begun with the first
	link.engine.(*ovpnTunnel).opened = time.Now().Add(-time.Minute)
	link.tick(time.Now().Add(retryEvery + time.Second))
	connect(t, link)
}

func TestMessagesFollowTheLanguage(t *testing.T) {
	old := italian
	defer func() { italian = old }()
	for _, italian = range []bool{true, false} {
		_, err := parseOpenVPN("client\nremote a 99999\n"+ca, "", "")
		refused := ovpnProblem(openvpn.ErrAuthenticationFailed)
		if err == nil || strings.Contains(err.Error(), "riga 2") != italian || strings.Contains(refused, "rifiutati") != italian {
			t.Errorf("italian %v: %v; %s", italian, err, refused)
		}
	}
}

func TestOpenVPNGone(t *testing.T) {
	t.Parallel()
	s := openvpnServer(t)
	c := startWith(t, login(s))
	c.waitUp()
	s.Close()
	go c.proxy.Get("http://" + fake.Host + "/")
	limit := time.Now().Add(50 * time.Second)
	for {
		var e statusEvent
		if err := c.events.Decode(&e); err != nil || time.Now().After(limit) {
			t.Fatal("the drop is not visible", e, err)
		}
		if e.State != "up" {
			return
		}
	}
}

// Without blocking, what the VPN does not carry goes through the normal network.
func TestFallback(t *testing.T) {
	t.Parallel()
	s := openvpnServer(t)
	req := login(s)
	s.Close()
	link := newLink(mustPlan(t, req), false)
	defer link.close()
	link.wake()
	link.mu.Lock()
	link.since = time.Now().Add(-patience) // already waited long enough
	link.mu.Unlock()
	home := httptest.NewServer(http.NotFoundHandler())
	defer home.Close()
	// A public address that refuses right away on the normal network: what matters is that it tries,
	// not that it answers.
	_, err := link.Dial(t.Context(), "localhost.invalid:1")
	if err == nil || err == errDown {
		t.Fatal("it did not try the normal network:", err)
	}
	link.block = true
	if _, err := link.Dial(t.Context(), "localhost.invalid:1"); err != errDown {
		t.Fatal("blocked, but it went out:", err)
	}
}

// The tunnel drops while connecting to a site: it switches to the normal network right away,
// without waiting for the deadline.
func TestDropWhileDialing(t *testing.T) {
	t.Parallel()
	s := openvpnServer(t)
	link := newLink(mustPlan(t, login(s)), false)
	defer link.close()
	link.wake()
	connect(t, link)
	s.Close()
	go func() {
		time.Sleep(300 * time.Millisecond)
		link.mu.Lock()
		link.set(Status{State: "down"})
		link.mu.Unlock()
	}()
	begun := time.Now()
	ctx, cancel := context.WithTimeout(t.Context(), dialTimeout)
	defer cancel()
	if _, err := link.Dial(ctx, "localhost.invalid:1"); err == nil || err == errDown {
		t.Fatal("it did not try the normal network:", err)
	}
	if d := time.Since(begun); d > 5*time.Second {
		t.Fatal("it waited too long:", d)
	}
}

func connect(t *testing.T, link *Link) {
	t.Helper()
	limit := time.Now().Add(15 * time.Second)
	for {
		link.tick(time.Now())
		if s, _ := link.current(); s.State == "up" {
			return
		}
		if time.Now().After(limit) {
			t.Fatal("it does not connect")
		}
		time.Sleep(50 * time.Millisecond)
	}
}

func TestIdle(t *testing.T) {
	t.Parallel()
	s := openvpnServer(t)
	link := newLink(mustPlan(t, login(s)), true)
	defer link.close()
	link.wake()
	connect(t, link)
	c, err := link.Dial(t.Context(), fake.Host+":80")
	if err != nil {
		t.Fatal(err)
	}
	link.tick(time.Now().Add(silentAfter / 2))
	if s, _ := link.current(); s.State != "up" {
		t.Fatal("disconnected while needed:", s.State)
	}
	c.Close()
	link.tick(time.Now().Add(idleAfter / 2))
	if s, _ := link.current(); s.State != "up" {
		t.Fatal("disconnected too early")
	}
	link.tick(time.Now().Add(2 * idleAfter))
	if s, _ := link.current(); s.State != "idle" {
		t.Fatal("it stays connected:", s.State)
	}
}

func mustPlan(t *testing.T, r request) *plan {
	t.Helper()
	p, err := makePlan(r.Config, r.Username, r.Password)
	if err != nil {
		t.Fatal(err)
	}
	return p
}

const ca = "<ca>\n-----BEGIN CERTIFICATE-----\nAAAA\n-----END CERTIFICATE-----\n</ca>\n"

func TestParseOpenVPN(t *testing.T) {
	text := "\ufeff# commento\r\nclient\r\ndev tun\r\nproto tcp-client\r\nport 443\r\n" +
		"remote uno.example\r\nremote due.example 1195 udp ; fine\r\n" +
		"<connection>\nremote tre.example 80 tcp\n</connection>\n" +
		"verify-x509-name \"CN=il server\" name\nauth sha256\ndata-ciphers AES-256-GCM:?AES-128-CBC\n" +
		"dhcp-option DNS 10.0.0.1\nroute 192.168.7.0 255.255.255.0\nauth-user-pass credenziali.txt\n" +
		"up \"rm -rf /\"\nopzione-inventata 3\n" + ca
	if !isOpenVPN(text) || isOpenVPN(conf("0.0.0.0/0")) || isOpenVPN("#EXTM3U\nhttp://a.example") {
		t.Fatal("type not recognised")
	}
	c, err := parseOpenVPN(text, "", "")
	if err != nil {
		t.Fatal(err)
	}
	r := c.options.Transport.Remotes
	if len(r) != 3 || r[0].Port != 443 || r[0].Protocol != "tcp" || r[1].Port != 1195 || r[1].Protocol != "udp" ||
		r[2].Host != "tre.example" || r[2].Port != 80 {
		t.Fatalf("%+v", r)
	}
	if c.options.TLS.VerifyX509Name != "CN=il server" || c.options.DataChannel.Auth != "SHA256" || !c.needsLogin ||
		len(c.private) != 1 || c.private[0].String() != "192.168.7.0/24" || len(c.dns) != 1 {
		t.Fatalf("%+v", c)
	}
	for name, bad := range map[string]string{
		"senza server": "client\n" + ca,
		"senza ca":     "client\nremote a\n",
		"file esterno": "client\nremote a\nca ca.crt\n",
		"tap":          "client\nremote a\ndev tap\n" + ca,
		"blocco":       "client\nremote a\n<ca>\nAAAA\n",
		"cifrario":     "client\nremote a\ncipher INVENTATO\n" + ca,
		"porta":        "client\nremote a 99999\n" + ca,
	} {
		if _, err := parseOpenVPN(bad, "", ""); err == nil {
			t.Errorf("%s: accepted", name)
		}
	}
}
