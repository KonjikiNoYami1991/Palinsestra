// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

package main

import (
	"fmt"
	"net/netip"
	"strconv"
	"strings"
	"sync/atomic"
	"time"

	openvpn "github.com/sagernet/sing-openvpn"
)

// ovpnConfig is an .ovpn file already checked.
type ovpnConfig struct {
	options openvpn.ClientOptions
	// The server asks for user name and password (auth-user-pass).
	needsLogin bool
	private    []netip.Prefix
	// DNS servers written in the file; those sent by the server win.
	dns []netip.Addr
	// "remote" blocks without port or protocol: the file's apply.
	port     uint16
	protocol string
	// Which of the servers to begin with: the last one tried, or that answered.
	first *atomic.Int32
}

// Directives whose content is in a <name>…</name> block.
var ovpnBlocks = map[string]bool{
	"ca": true, "cert": true, "key": true, "extra-certs": true, "tls-auth": true, "tls-crypt": true,
	"tls-crypt-v2": true, "secret": true, "auth-user-pass": true, "peer-fingerprint": true,
	"connection": true, "dh": true, "crl-verify": true, "pkcs12": true,
}

// isOpenVPN recognises an .ovpn file: a WireGuard .conf has its sections in square brackets, an
// .ovpn never does.
func isOpenVPN(text string) bool {
	found := false
	inBlock := ""
	for _, line := range strings.Split(text, "\n") {
		line = strings.TrimSpace(line)
		if inBlock != "" {
			if strings.EqualFold(line, "</"+inBlock+">") {
				inBlock = ""
			}
			continue
		}
		if strings.EqualFold(line, "[interface]") {
			return false
		}
		if name, ok := blockStart(line); ok {
			found = found || name == "ca" || name == "connection"
			inBlock = name
			continue
		}
		word, _, _ := strings.Cut(line, " ")
		switch word {
		case "client", "remote", "tls-client", "dev":
			found = true
		}
	}
	return found
}

func blockStart(line string) (string, bool) {
	if !strings.HasPrefix(line, "<") || !strings.HasSuffix(line, ">") || strings.HasPrefix(line, "</") {
		return "", false
	}
	name := strings.ToLower(line[1 : len(line)-1])
	return name, ovpnBlocks[name]
}

// ovpnFields splits a line as OpenVPN does: double quotes, single quotes, backslash, comments with
// # or ;.
func ovpnFields(line string) ([]string, error) {
	var out []string
	var word strings.Builder
	var quote rune
	started, escaped := false, false
	flush := func() {
		if started {
			out = append(out, word.String())
			word.Reset()
			started = false
		}
	}
	for _, r := range line {
		switch {
		case escaped:
			word.WriteRune(r)
			escaped = false
		case r == '\\' && quote != '\'':
			escaped, started = true, true
		case quote != 0:
			if r == quote {
				quote = 0
			} else {
				word.WriteRune(r)
			}
		case r == '"' || r == '\'':
			quote, started = r, true
		case r == ' ' || r == '\t':
			flush()
		case (r == '#' || r == ';') && !started:
			return out, nil
		default:
			word.WriteRune(r)
			started = true
		}
	}
	if quote != 0 || escaped {
		return nil, configError(tr("unclosed quotes", "virgolette non chiuse"))
	}
	flush()
	return out, nil
}

// parseOpenVPN reads an .ovpn file. The scripts (up, down, …) and the network card options are not
// run and are not needed: there is no card here.
func parseOpenVPN(text, username, password string) (*ovpnConfig, error) {
	c := &ovpnConfig{port: 1194, protocol: "udp", first: new(atomic.Int32)}
	o := &c.options
	o.Mode = openvpn.ModeTLS
	o.KeyDirection = -1
	o.Pull.Enabled = true
	o.Tunnel.DevType = "tun"
	o.Authentication.AuthRetry = "none"

	lines := strings.Split(strings.ReplaceAll(strings.TrimPrefix(text, "\ufeff"), "\r\n", "\n"), "\n")
	remotes, err := c.read(lines, username != "")
	if err != nil {
		return nil, err
	}
	for i := range remotes {
		if remotes[i].Port == 0 {
			remotes[i].Port = c.port
		}
		if remotes[i].Protocol == "" {
			remotes[i].Protocol = c.protocol
		}
	}
	o.Transport.Remotes = remotes
	o.Transport.Protocol = c.protocol
	if username != "" {
		o.Authentication.Username, o.Authentication.Password = username, password
	}
	return c, c.check()
}

func (c *ovpnConfig) read(lines []string, haveLogin bool) ([]openvpn.Remote, error) {
	var remotes []openvpn.Remote
	for i := 0; i < len(lines); i++ {
		at := i + 1
		line := strings.TrimSpace(lines[i])
		fail := func(err error) error { return configError(fmt.Sprintf(tr("line %d: %v", "riga %d: %v"), at, err)) }
		if strings.HasPrefix(line, "<") {
			name, known := blockStart(line)
			if !known {
				return nil, fail(configError(tr("unknown block", "blocco sconosciuto")))
			}
			end := i + 1
			for end < len(lines) && !strings.EqualFold(strings.TrimSpace(lines[end]), "</"+name+">") {
				end++
			}
			if end == len(lines) {
				return nil, fail(configError(tr("missing </", "manca </") + name + ">"))
			}
			body := lines[i+1 : end]
			i = end
			if name == "connection" {
				inner := *c
				more, err := inner.read(body, haveLogin)
				if err != nil {
					return nil, err
				}
				for j := range more {
					if more[j].Port == 0 {
						more[j].Port = inner.port
					}
					if more[j].Protocol == "" {
						more[j].Protocol = inner.protocol
					}
				}
				remotes = append(remotes, more...)
				continue
			}
			if err := c.block(name, strings.Join(body, "\n")+"\n", haveLogin); err != nil {
				return nil, fail(err)
			}
			continue
		}
		words, err := ovpnFields(line)
		if err != nil {
			return nil, fail(err)
		}
		if len(words) == 0 {
			continue
		}
		name, args := strings.TrimPrefix(words[0], "--"), words[1:]
		if name == "remote" {
			remote, err := parseRemote(args)
			if err != nil {
				return nil, fail(err)
			}
			remotes = append(remotes, remote)
			continue
		}
		if err := c.set(name, args); err != nil {
			return nil, fail(err)
		}
	}
	return remotes, nil
}

func parseProtocol(value string) (string, error) {
	p := strings.TrimSuffix(strings.ToLower(value), "-client")
	switch p {
	case "udp", "udp4", "udp6", "tcp", "tcp4", "tcp6":
		return p, nil
	}
	return "", configError(tr("protocol not supported", "protocollo non gestito"))
}

func parseRemote(args []string) (r openvpn.Remote, err error) {
	if len(args) == 0 {
		return r, configError(tr("remote without a server", "remote senza server"))
	}
	r.Host = strings.Trim(args[0], "[]")
	if len(args) > 1 {
		n, err := numberIn(tr("the server's port", "la porta del server"), args[1], 1, 65535)
		if err != nil {
			return r, err
		}
		r.Port = uint16(n)
	}
	if len(args) > 2 {
		r.Protocol, err = parseProtocol(args[2])
	}
	return r, err
}

func (c *ovpnConfig) block(name, body string, haveLogin bool) error {
	o := &c.options
	material := openvpn.Material{Content: []byte(body)}
	switch name {
	case "ca":
		o.TLS.CertificateAuthority = material
	case "cert":
		o.TLS.Certificate = material
	case "key":
		if strings.Contains(body, "ENCRYPTED") {
			return configError(tr("the private key is protected by a password: not supported", "la chiave privata è protetta da una password: non è gestita"))
		}
		o.TLS.Key = material
	case "extra-certs":
		o.TLS.Certificate.Content = append(o.TLS.Certificate.Content, material.Content...)
	case "tls-auth":
		o.TLS.Auth = material
	case "tls-crypt":
		o.TLS.Crypt = material
	case "tls-crypt-v2":
		o.TLS.CryptV2 = material
	case "secret":
		o.StaticKey = material
	case "auth-user-pass":
		c.needsLogin = true
		login := strings.SplitN(strings.TrimSpace(body), "\n", 3)
		if len(login) > 1 && !haveLogin {
			o.Authentication.Username = strings.TrimSpace(login[0])
			o.Authentication.Password = strings.TrimSpace(login[1])
		}
	case "peer-fingerprint":
		for _, f := range strings.Fields(body) {
			o.TLS.PeerFingerprint = append(o.TLS.PeerFingerprint, strings.ToLower(strings.ReplaceAll(f, ":", "")))
		}
	case "pkcs12":
		return configError(tr("PKCS#12 certificates are not supported: a file with <ca>, <cert> and <key> is needed", "certificati PKCS#12 non gestiti: serve un file con <ca>, <cert> e <key>"))
	case "crl-verify":
		return configError(tr("crl-verify is not supported", "crl-verify non gestito"))
	}
	return nil
}

func upperList(value string) []string {
	var out []string
	for _, s := range strings.Split(value, ":") {
		// "?" = optional.
		if s = strings.ToUpper(strings.TrimPrefix(strings.TrimSpace(s), "?")); s != "" {
			out = append(out, s)
		}
	}
	return out
}

func (c *ovpnConfig) set(name string, args []string) (err error) {
	o := &c.options
	arg := func(i int) string {
		if i < len(args) {
			return args[i]
		}
		return ""
	}
	number := func(high int) int {
		var n int
		if err == nil {
			n, err = numberIn(name, arg(0), 0, high)
		}
		return n
	}
	seconds := func() time.Duration { return time.Duration(number(1<<31-1)) * time.Second }
	switch name {
	case "ca", "cert", "key", "extra-certs", "tls-auth", "tls-crypt", "tls-crypt-v2", "secret", "pkcs12", "crl-verify":
		if arg(0) == "[inline]" {
			if name == "tls-auth" && arg(1) != "" {
				o.KeyDirection, err = numberIn("key-direction", arg(1), 0, 1)
			}
			return err
		}
		// The content is in another file, which is not here.
		return configError(fmt.Sprintf(tr("%s is in another file: an .ovpn with everything inside is needed (block <%s>)", "%s sta in un altro file: serve un .ovpn con tutto dentro (blocco <%s>)"), name, name))
	case "key-direction":
		o.KeyDirection = number(1)
	case "dev":
		if strings.HasPrefix(arg(0), "tap") {
			return configError(tr("\"tap\" VPNs are not supported, only \"tun\"", "le VPN di tipo \"tap\" non sono gestite, solo \"tun\""))
		}
	case "dev-type":
		if arg(0) == "tap" {
			return configError(tr("\"tap\" VPNs are not supported, only \"tun\"", "le VPN di tipo \"tap\" non sono gestite, solo \"tun\""))
		}
	case "proto":
		c.protocol, err = parseProtocol(arg(0))
	case "port", "rport":
		c.port = uint16(number(65535))
	case "remote-random":
		o.Transport.RemoteRandom = true
	case "explicit-exit-notify":
		o.Transport.ExplicitExitNotify = 1
	case "auth-user-pass":
		c.needsLogin = true
	case "static-challenge":
		return configError(tr("two-step verification is not supported", "la verifica in due passaggi non è gestita"))
	case "http-proxy", "socks-proxy":
		return configError(name + tr(" is not supported", " non è gestito"))
	// Encryption.
	case "cipher":
		o.DataChannel.Cipher = strings.ToUpper(arg(0))
	case "data-ciphers", "ncp-ciphers":
		o.DataChannel.Ciphers = upperList(arg(0))
	case "data-ciphers-fallback":
		o.DataChannel.FallbackCipher = strings.ToUpper(arg(0))
	case "auth":
		o.DataChannel.Auth = strings.TrimPrefix(strings.ToUpper(arg(0)), "RSA-")
		if o.DataChannel.Auth == "[NULL-DIGEST]" {
			o.DataChannel.Auth = "NONE"
		}
	case "comp-lzo":
		o.DataChannel.CompressionLZO = arg(0)
		if len(args) == 0 {
			o.DataChannel.CompressionLZO = "adaptive"
		}
	case "compress":
		o.DataChannel.Compression = arg(0)
		if len(args) == 0 {
			o.DataChannel.Compression = "stub"
		}
	case "allow-compression":
		o.DataChannel.AllowCompression = arg(0)
	case "tun-mtu":
		o.DataChannel.MTU = uint32(number(9000))
	case "mssfix":
		if len(args) > 0 {
			o.DataChannel.MSSFix = uint32(number(9000))
			o.DataChannel.MSSFixDisabled = o.DataChannel.MSSFix == 0
			switch arg(1) {
			case "mtu":
				o.DataChannel.MSSFixMode = openvpn.MSSFixModeMTU
			case "fixed":
				o.DataChannel.MSSFixMode = openvpn.MSSFixModeFixed
			}
		}
	case "fragment":
		o.DataChannel.Fragment = uint32(number(9000))
	// Server verification.
	case "remote-cert-tls":
		o.TLS.RemoteCertificateTLS = arg(0)
	case "remote-cert-ku":
		o.TLS.RemoteCertificateKU = args
	case "remote-cert-eku":
		o.TLS.RemoteCertificateEKU = arg(0)
	case "ns-cert-type":
		o.TLS.NSCertificateType = arg(0)
	case "verify-x509-name":
		o.TLS.VerifyX509Name, o.TLS.VerifyX509Type = arg(0), arg(1)
		if o.TLS.VerifyX509Type == "" {
			o.TLS.VerifyX509Type = "subject"
		}
	case "peer-fingerprint":
		o.TLS.PeerFingerprint = append(o.TLS.PeerFingerprint, strings.ToLower(strings.ReplaceAll(arg(0), ":", "")))
	case "tls-version-min":
		o.TLS.VersionMin = arg(0)
	case "tls-version-max":
		o.TLS.VersionMax = arg(0)
	case "tls-cert-profile":
		o.TLS.CertificateProfile = arg(0)
	// Timings. The file's ping-restart is ignored: if the server goes silent this program notices
	// first.
	case "reneg-sec":
		o.Timing.RenegotiationInterval = seconds()
		o.Timing.RenegotiationDisabled = o.Timing.RenegotiationInterval == 0
	case "hand-window":
		o.Timing.HandWindow = seconds()
	case "ping":
		o.Timing.PingInterval = seconds()
	// Networks.
	case "route-nopull":
		o.Pull.RouteNoPull = true
	case "pull-filter":
		o.Pull.Filters = append(o.Pull.Filters, openvpn.PullFilter{Action: arg(0), Text: arg(1)})
	case "redirect-gateway":
		o.Tunnel.RedirectGateway, o.Tunnel.RedirectGatewayFlags = true, args
	case "route":
		if p, ok := parseRoute(arg(0), arg(1)); ok {
			o.Tunnel.Routes = append(o.Tunnel.Routes, openvpn.TunnelRoute{Prefix: p})
			if p.Bits() > 0 && p.Addr().IsPrivate() {
				c.private = append(c.private, p)
			}
		}
	case "dhcp-option":
		if strings.EqualFold(arg(0), "DNS") || strings.EqualFold(arg(0), "DNS6") {
			if a, e := netip.ParseAddr(arg(1)); e == nil {
				c.dns = append(c.dns, a)
			}
		}
	}
	return err
}

func parseRoute(network, mask string) (netip.Prefix, bool) {
	a, err := netip.ParseAddr(network)
	if err != nil || !a.Is4() {
		return netip.Prefix{}, false
	}
	bits := 32
	if m, err := netip.ParseAddr(mask); err == nil && m.Is4() {
		bits = 0
		for _, b := range m.As4() {
			for ; b&0x80 != 0; b <<= 1 {
				bits++
			}
		}
	}
	p, err := a.Prefix(bits)
	return p, err == nil
}

func (c *ovpnConfig) check() error {
	o := &c.options
	if len(o.Transport.Remotes) == 0 {
		return configError(tr("the server is missing (remote)", "manca il server (remote)"))
	}
	if o.StaticKey.IsSet() {
		return configError(tr("static key (secret) VPNs are not supported: certificates are needed", "le VPN a chiave statica (secret) non sono gestite: servono i certificati"))
	}
	if !o.TLS.CertificateAuthority.IsSet() && len(o.TLS.PeerFingerprint) == 0 {
		return configError(tr("the server's certificate is missing (<ca>)", "manca il certificato del server (<ca>)"))
	}
	d := &o.DataChannel
	// Many services' files only have "cipher": modern ciphers are offered too, and the written one
	// stays for servers that cannot negotiate.
	if len(d.Ciphers) == 0 {
		d.Ciphers = []string{"AES-256-GCM", "AES-128-GCM", "CHACHA20-POLY1305"}
		if d.Cipher != "" && d.Cipher != "AES-256-GCM" && d.Cipher != "AES-128-GCM" && d.Cipher != "CHACHA20-POLY1305" {
			d.Ciphers = append(d.Ciphers, d.Cipher)
		}
	}
	if d.FallbackCipher == "" {
		d.FallbackCipher = d.Cipher
	}
	// Dress rehearsal: what the engine cannot do is found out now.
	client, err := openvpn.NewClient(*o)
	if err != nil {
		return configError(tr("option not supported: ", "opzione non gestita: ") + err.Error())
	}
	_ = client.Close()
	return nil
}

func (c *ovpnConfig) endpoint() string {
	r := c.options.Transport.Remotes[0]
	return r.Host + ":" + strconv.Itoa(int(r.Port))
}
