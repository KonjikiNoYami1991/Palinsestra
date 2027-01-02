// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

package fake

import (
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/hex"
	"encoding/pem"
	"errors"
	"fmt"
	"math/big"
	"net"
	"net/netip"
	"strings"
	"time"

	openvpn "github.com/sagernet/sing-openvpn"
	"golang.zx2c4.com/wireguard/tun/netstack"
)

const (
	User     = "utente"
	Password = "parola d'ordine"
)

func certificate(template, parent *x509.Certificate, signer *ecdsa.PrivateKey) (cert, key string, own *ecdsa.PrivateKey, err error) {
	own, err = ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		return
	}
	if signer == nil {
		signer = own
	}
	der, err := x509.CreateCertificate(rand.Reader, template, parent, own.Public(), signer)
	if err != nil {
		return
	}
	secret, err := x509.MarshalPKCS8PrivateKey(own)
	return string(pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: der})),
		string(pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: secret})), own, err
}

// StartOpenVPN opens an OpenVPN server on a free local UDP port, made like those of the services:
// user name and password, tls-auth, AES-256-CBC in the file.
func StartOpenVPN() (*Server, error) { return StartOpenVPNWith("") }

// StartOpenVPNWith also sends one more option to whoever connects, such as "session-timeout 2".
func StartOpenVPNWith(option string) (*Server, error) {
	base := x509.Certificate{
		SerialNumber: big.NewInt(1), Subject: pkix.Name{CommonName: "CA di prova"},
		NotBefore: time.Now().Add(-time.Hour), NotAfter: time.Now().Add(24 * time.Hour),
		IsCA: true, BasicConstraintsValid: true, KeyUsage: x509.KeyUsageCertSign,
	}
	ca, _, signer, err := certificate(&base, &base, nil)
	if err != nil {
		return nil, err
	}
	leaf := x509.Certificate{
		SerialNumber: big.NewInt(2), Subject: pkix.Name{CommonName: "server.prova.test"},
		NotBefore: base.NotBefore, NotAfter: base.NotAfter,
		KeyUsage:    x509.KeyUsageDigitalSignature | x509.KeyUsageKeyEncipherment,
		ExtKeyUsage: []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth},
	}
	cert, key, _, err := certificate(&leaf, &base, signer)
	if err != nil {
		return nil, err
	}
	raw := make([]byte, 256)
	_, _ = rand.Read(raw)
	shared := "-----BEGIN OpenVPN Static key V1-----\n"
	for i := 0; i < len(raw); i += 16 {
		shared += hex.EncodeToString(raw[i:i+16]) + "\n"
	}
	shared += "-----END OpenVPN Static key V1-----\n"

	conn, err := net.ListenPacket("udp4", "127.0.0.1:0")
	if err != nil {
		return nil, err
	}
	port := conn.LocalAddr().(*net.UDPAddr).Port
	network := netip.PrefixFrom(netip.MustParseAddr(gateway), 24)
	ctx, cancel := context.WithCancel(context.Background())
	var more []string
	if option != "" {
		// The library has no field for the others: in the message they are separated by commas.
		more = []string{"DOMAIN prova.test," + option}
	}
	material := func(s string) openvpn.Material { return openvpn.Material{Content: []byte(s)} }
	server, err := openvpn.NewServer(openvpn.ServerOptions{
		Context:   ctx,
		Mode:      openvpn.ModeTLS,
		Transport: openvpn.ServerTransportOptions{PacketConn: conn, Protocol: "udp"},
		DataChannel: openvpn.ServerDataChannelOptions{
			FallbackCipher: "AES-256-CBC", Ciphers: []string{"AES-256-GCM", "AES-256-CBC"}, Auth: "SHA512",
		},
		TLS: openvpn.ServerTLSOptions{
			CertificateAuthority: material(ca), Certificate: material(cert), Key: material(key),
			Auth: material(shared), VerifyClientCertificate: "none",
		},
		KeyDirection: 0,
		Authentication: openvpn.ServerAuthenticationOptions{
			Authenticator: func(_ context.Context, user, password string) error {
				if user != User || password != Password {
					return errors.New("no")
				}
				return nil
			},
		},
		Tunnel: openvpn.ServerTunnelOptions{
			AddressPools: []netip.Prefix{network.Masked()}, Topology: "subnet",
			LocalAddress: []netip.Prefix{network}, VPNGateway: network.Addr(),
		},
		Push: openvpn.ServerPushOptions{DNS: []netip.Addr{network.Addr()}, DHCPOptions: more, RedirectGateway: true},
	})
	if err != nil {
		cancel()
		return nil, err
	}
	if err := server.Start(); err != nil {
		cancel()
		return nil, err
	}
	dev, stack, err := netstack.CreateNetTUN(
		[]netip.Addr{network.Addr(), netip.MustParseAddr(site)}, nil, 1500)
	if err != nil {
		cancel()
		return nil, err
	}
	go func() {
		for {
			p, err := server.ReadDataPacket(ctx)
			if err != nil {
				return
			}
			_, _ = dev.Write([][]byte{p.Payload}, 0)
		}
	}()
	go func() {
		packet, sizes := make([]byte, 65536), make([]int, 1)
		for {
			if _, err := dev.Read([][]byte{packet}, sizes, 0); err != nil {
				return
			}
			_ = server.WriteDataPacketByDestination(packet[:sizes[0]])
		}
	}()
	stop := func() { conn.Close(); cancel(); go server.Close() }
	return serve(stack, stop, func(string) string {
		return strings.ReplaceAll(fmt.Sprintf(`client
dev tun
proto udp
remote 127.0.0.1 %d
resolv-retry infinite
remote-random
nobind
tun-mtu 1500
tun-mtu-extra 32
mssfix 1450
persist-key
persist-tun
ping 15
ping-restart 0
ping-timer-rem
reneg-sec 0
verify-x509-name CN=server.prova.test
remote-cert-tls server
auth-user-pass
script-security 2
up /bin/false
verb 3
pull
fast-io
cipher AES-256-CBC
auth SHA512
<ca>
%s</ca>
key-direction 1
<tls-auth>
%s</tls-auth>
`, port, ca, shared), "\n", "\r\n")
	})
}
