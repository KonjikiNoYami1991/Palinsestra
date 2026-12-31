// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

//go:build !noinstaller

package main

import (
	"context"
	"net"
	"net/netip"
	"strconv"
	"strings"
	"sync"
	"time"

	"golang.org/x/net/dns/dnsmessage"
)

// foundEvent is a device ready to have an app installed. More than one may arrive for the same
// address, as more is discovered.
type foundEvent struct {
	Event   string `json:"event"`
	Kind    string `json:"kind"`
	Address string `json:"address"`
	Name    string `json:"name,omitempty"`
	// Debug port (Android).
	Port int `json:"port,omitempty"`
	// Pairing port, if it is showing the code.
	Pair int `json:"pair,omitempty"`
	// Wireless debugging of Android 11+: it must be paired first.
	Wireless bool `json:"wireless,omitempty"`
	// The LG TV is giving out the key ("Key Server" on).
	Keys bool `json:"keys,omitempty"`
}

const (
	mdnsConnect = "_adb-tls-connect._tcp.local."
	mdnsPair    = "_adb-tls-pairing._tcp.local."
)

var mdnsPort = 5353

func (in *installer) scan(ctx context.Context, nets, hosts []string) {
	var all []string
	add := func(text string) {
		if a, err := netip.ParseAddr(text); err == nil && a.Is4() && isHome(a) {
			all = append(all, text)
		}
	}
	for _, h := range hosts {
		add(h)
	}
	for _, n := range nets[:min(len(nets), 4)] {
		for i := 1; i < 255; i++ {
			add(n + strconv.Itoa(i))
		}
	}
	var work sync.WaitGroup
	work.Go(func() { in.askNames(ctx, all) })
	queue := make(chan string)
	for range min(len(all), 96) {
		work.Go(func() {
			for host := range queue {
				in.look(ctx, host)
			}
		})
	}
	for _, h := range all {
		select {
		case queue <- h:
		case <-ctx.Done():
		}
	}
	close(queue)
	work.Wait()
	in.emit(map[string]string{"event": "scanned"})
}

// look knocks on the ports TVs open on purpose.
func (in *installer) look(ctx context.Context, host string) {
	d := net.Dialer{Timeout: 1200 * time.Millisecond}
	open := func(port string) net.Conn {
		c, err := d.DialContext(ctx, "tcp4", net.JoinHostPort(host, port))
		if err != nil {
			return nil
		}
		_ = c.SetDeadline(time.Now().Add(2 * time.Second))
		return c
	}
	var both sync.WaitGroup
	defer both.Wait()
	both.Go(func() {
		c := open(adbPort)
		if c == nil {
			return
		}
		defer c.Close()
		// The greeting makes nothing appear on the TV.
		if writeADB(c, adbMessage{cmdCNXN, adbVersion, adbMaxData, []byte("host::\x00")}) != nil {
			return
		}
		m, err := readADB(c)
		if err != nil {
			return
		}
		port, _ := strconv.Atoi(adbPort)
		in.emit(foundEvent{Event: "found", Kind: "android", Address: host, Port: port,
			Wireless: m.command == cmdSTLS, Name: nameOf(ctx, host)})
	})
	c := open(lgPort)
	if c == nil {
		return
	}
	defer c.Close()
	banner := make([]byte, 4)
	if _, err := c.Read(banner); err != nil || string(banner) != "SSH-" {
		return
	}
	k := open(lgKeyPort)
	if k != nil {
		k.Close()
	}
	in.emit(foundEvent{Event: "found", Kind: "lg", Address: host, Keys: k != nil, Name: nameOf(ctx, host)})
}

// nameOf is the name the router gives the device, if it gives one.
func nameOf(ctx context.Context, host string) string {
	ctx, cancel := context.WithTimeout(ctx, time.Second)
	defer cancel()
	names, err := net.DefaultResolver.LookupAddr(ctx, host)
	if err != nil || len(names) == 0 {
		return ""
	}
	name, _, _ := strings.Cut(names[0], ".")
	return name
}

// askNames looks for wireless debugging, which uses ever-changing ports and announces them with
// mDNS. The question also goes to each address: phones and containers often do not receive the
// announcements made to everyone.
func (in *installer) askNames(ctx context.Context, hosts []string) {
	conn, err := net.ListenUDP("udp4", nil)
	if err != nil {
		return
	}
	defer conn.Close()
	question := func(kind dnsmessage.Type, names ...string) []byte {
		m := dnsmessage.Message{}
		for _, n := range names {
			name, err := dnsmessage.NewName(n)
			if err != nil {
				return nil
			}
			m.Questions = append(m.Questions, dnsmessage.Question{Name: name, Type: kind, Class: dnsmessage.ClassINET})
		}
		b, _ := m.Pack()
		return b
	}
	ask := question(dnsmessage.TypePTR, mdnsConnect, mdnsPair)
	allowed := map[string]bool{}
	for _, h := range hosts {
		allowed[h] = true
	}
	go func() {
		for range 2 {
			_, _ = conn.WriteToUDP(ask, &net.UDPAddr{IP: net.IPv4(224, 0, 0, 251), Port: mdnsPort})
			for _, h := range hosts {
				_, _ = conn.WriteToUDP(ask, &net.UDPAddr{IP: net.ParseIP(h), Port: mdnsPort})
			}
			time.Sleep(700 * time.Millisecond)
		}
	}()
	_ = conn.SetReadDeadline(time.Now().Add(3 * time.Second))
	seen, asked := map[string]bool{}, map[string]bool{}
	buffer := make([]byte, 9000)
	for ctx.Err() == nil {
		n, from, err := conn.ReadFromUDP(buffer)
		if err != nil {
			return
		}
		host := from.IP.String()
		if !allowed[host] {
			continue
		}
		var m dnsmessage.Message
		if m.Unpack(buffer[:n]) != nil {
			continue
		}
		for _, r := range append(append(m.Answers, m.Additionals...), m.Authorities...) {
			switch b := r.Body.(type) {
			case *dnsmessage.PTRResource:
				instance := b.PTR.String()
				if (strings.HasSuffix(instance, mdnsConnect) || strings.HasSuffix(instance, mdnsPair)) && !asked[host+instance] {
					asked[host+instance] = true
					_, _ = conn.WriteToUDP(question(dnsmessage.TypeSRV, instance), from)
				}
			case *dnsmessage.SRVResource:
				name := r.Header.Name.String()
				e := foundEvent{Event: "found", Kind: "android", Address: host, Wireless: true}
				switch {
				case strings.HasSuffix(name, mdnsConnect):
					e.Port = int(b.Port)
				case strings.HasSuffix(name, mdnsPair):
					e.Pair = int(b.Port)
				default:
					continue
				}
				if key := host + name + strconv.Itoa(int(b.Port)); !seen[key] {
					seen[key] = true
					in.emit(e)
				}
			}
		}
	}
}
