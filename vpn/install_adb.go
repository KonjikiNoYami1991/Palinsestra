// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

//go:build !noinstaller

package main

import (
	"context"
	"crypto/rand"
	"crypto/rsa"
	"crypto/tls"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/base64"
	"encoding/binary"
	"errors"
	"io"
	"math/big"
	"net"
	"os"
	"strconv"
	"strings"
	"time"
)

// Android's debug protocol (ADB), just enough to install a file:
// messages with a 24-byte header, one stream at a time.

const adbPort = "5555"

func adbCommand(name string) uint32 { return binary.LittleEndian.Uint32([]byte(name)) }

var (
	cmdCNXN = adbCommand("CNXN")
	cmdAUTH = adbCommand("AUTH")
	cmdSTLS = adbCommand("STLS")
	cmdOPEN = adbCommand("OPEN")
	cmdOKAY = adbCommand("OKAY")
	cmdWRTE = adbCommand("WRTE")
	cmdCLSE = adbCommand("CLSE")
)

const (
	adbVersion    = 0x01000001
	adbTLSVersion = 0x01000000
	adbMaxData    = 256 << 10
	authToken     = 1
	authSignature = 2
	authPublicKey = 3
)

type adbMessage struct {
	command, arg0, arg1 uint32
	data                []byte
}

func writeADB(w io.Writer, m adbMessage) error {
	b := make([]byte, 24, 24+len(m.data))
	sum := uint32(0)
	for _, x := range m.data {
		sum += uint32(x)
	}
	for i, v := range []uint32{m.command, m.arg0, m.arg1, uint32(len(m.data)), sum, ^m.command} {
		binary.LittleEndian.PutUint32(b[4*i:], v)
	}
	_, err := w.Write(append(b, m.data...))
	return err
}

func readADB(r io.Reader) (m adbMessage, err error) {
	var b [24]byte
	if _, err = io.ReadFull(r, b[:]); err != nil {
		return m, err
	}
	m.command = binary.LittleEndian.Uint32(b[0:])
	m.arg0 = binary.LittleEndian.Uint32(b[4:])
	m.arg1 = binary.LittleEndian.Uint32(b[8:])
	size := binary.LittleEndian.Uint32(b[12:])
	if binary.LittleEndian.Uint32(b[20:]) != ^m.command || size > 1<<20 {
		return m, &problem{"notadb", tr("Android debugging does not answer at this address", "A questo indirizzo non risponde il debug di Android")}
	}
	m.data = make([]byte, size)
	_, err = io.ReadFull(r, m.data)
	return m, err
}

// adbKey is the key we introduce ourselves to the TV with.
type adbKey struct {
	private *rsa.PrivateKey
	cert    tls.Certificate
}

func newADBKey() (*adbKey, error) {
	private, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		return nil, err
	}
	template := &x509.Certificate{
		SerialNumber: big.NewInt(1),
		Subject:      pkix.Name{CommonName: "Palinsestra"},
		NotBefore:    time.Unix(0, 0),
		NotAfter:     time.Now().AddDate(10, 0, 0),
	}
	der, err := x509.CreateCertificate(rand.Reader, template, template, &private.PublicKey, private)
	if err != nil {
		return nil, err
	}
	return &adbKey{private, tls.Certificate{Certificate: [][]byte{der}, PrivateKey: private}}, nil
}

// public is the public key in Android's format: the Montgomery numbers already computed, in base64,
// followed by the name shown on the TV.
func (k *adbKey) public() []byte {
	n := k.private.N
	word := new(big.Int).Lsh(big.NewInt(1), 32)
	inverse := new(big.Int).ModInverse(n, word)
	n0 := uint32(new(big.Int).Sub(word, inverse).Uint64())
	rr := new(big.Int).Exp(big.NewInt(2), big.NewInt(4096), n)
	b := binary.LittleEndian.AppendUint32(nil, 64)
	b = binary.LittleEndian.AppendUint32(b, n0)
	for _, x := range []*big.Int{n, rr} {
		big := x.FillBytes(make([]byte, 256))
		for i := range big {
			b = append(b, big[255-i])
		}
	}
	b = binary.LittleEndian.AppendUint32(b, uint32(k.private.E))
	return []byte(base64.StdEncoding.EncodeToString(b) + " Palinsestra")
}

func (k *adbKey) tls() *tls.Config {
	return &tls.Config{
		MinVersion: tls.VersionTLS13,
		// The TV's certificate is home-made: the proof that it is the right TV comes from the pairing
		// code.
		InsecureSkipVerify: true,
		GetClientCertificate: func(*tls.CertificateRequestInfo) (*tls.Certificate, error) {
			return &k.cert, nil
		},
	}
}

type adbConn struct {
	conn    net.Conn
	max     int
	stream  uint32
	banner  string
	stopped func() bool
}

func (a *adbConn) Close() {
	a.stopped()
	a.conn.Close()
}

var errPairFirst = &problem{"pair", tr("Pair the TV first: choose “Pair device with pairing code” and type the code here", "Prima abbina la TV: scegli «Associa dispositivo con codice di accoppiamento» e scrivi qui il codice")}

// dialADB connects and gets itself authorised; ask is called when it is up to whoever is watching
// the TV to say yes.
func dialADB(ctx context.Context, address string, key *adbKey, ask func()) (*adbConn, error) {
	d := net.Dialer{Timeout: 5 * time.Second}
	conn, err := d.DialContext(ctx, "tcp4", address)
	if err != nil {
		return nil, &problem{"unreachable", tr("The TV does not answer: is it on, on the same network and with debugging enabled?", "La TV non risponde: è accesa, nella stessa rete e con il debug attivo?")}
	}
	a := &adbConn{conn: conn, max: adbMaxData}
	a.stopped = context.AfterFunc(ctx, func() { conn.Close() })
	if err := a.handshake(ctx, key, ask); err != nil {
		a.Close()
		return nil, err
	}
	return a, nil
}

func (a *adbConn) wait(d time.Duration) { _ = a.conn.SetDeadline(time.Now().Add(d)) }

func (a *adbConn) handshake(ctx context.Context, key *adbKey, ask func()) error {
	a.wait(10 * time.Second)
	if err := writeADB(a.conn, adbMessage{cmdCNXN, adbVersion, adbMaxData, []byte("host::\x00")}); err != nil {
		return err
	}
	signed, asked, secure := false, false, false
	for {
		m, err := readADB(a.conn)
		if err != nil {
			var timeout net.Error
			switch {
			case secure: // the certificate is not among the paired ones
				return errPairFirst
			case asked && errors.As(err, &timeout) && timeout.Timeout():
				return &problem{"unauthorized", tr("Nobody said yes on the TV: try again and choose “Allow”", "Sulla TV nessuno ha detto di sì: riprova e scegli «Consenti»")}
			case asked:
				return &problem{"unauthorized", tr("The TV refused: try again and choose “Allow”", "La TV ha rifiutato: riprova e scegli «Consenti»")}
			}
			return err
		}
		switch m.command {
		case cmdCNXN:
			a.max = min(adbMaxData, max(int(m.arg1), 4096))
			a.banner = strings.TrimRight(string(m.data), "\x00")
			return nil
		case cmdSTLS:
			if err := writeADB(a.conn, adbMessage{cmdSTLS, adbTLSVersion, 0, nil}); err != nil {
				return err
			}
			c := tls.Client(a.conn, key.tls())
			if err := c.HandshakeContext(ctx); err != nil {
				return errPairFirst
			}
			a.conn, secure = c, true
		case cmdAUTH:
			if m.arg0 != authToken || asked {
				continue
			}
			if !signed {
				signed = true
				signature, err := rsa.SignPKCS1v15(nil, key.private, sha1Hash, m.data)
				if err != nil {
					return &problem{"notadb", tr("Android debugging does not answer at this address", "A questo indirizzo non risponde il debug di Android")}
				}
				if err := writeADB(a.conn, adbMessage{cmdAUTH, authSignature, 0, signature}); err != nil {
					return err
				}
				continue
			}
			asked = true
			ask()
			a.wait(2 * time.Minute)
			if err := writeADB(a.conn, adbMessage{cmdAUTH, authPublicKey, 0, append(key.public(), 0)}); err != nil {
				return err
			}
		}
	}
}

// run opens a service, passes it in (if any) and returns what it answers.
func (a *adbConn) run(service string, in io.Reader, sent func(n int)) (string, error) {
	a.stream++
	id, remote := a.stream, uint32(0)
	a.wait(time.Minute)
	if err := writeADB(a.conn, adbMessage{cmdOPEN, id, 0, []byte(service + "\x00")}); err != nil {
		return "", err
	}
	var out []byte
	chunk := make([]byte, a.max)
	for {
		m, err := readADB(a.conn)
		if err != nil {
			return string(out), err
		}
		if m.arg1 != id {
			continue
		}
		switch m.command {
		case cmdOKAY:
			remote = m.arg0
			if in == nil {
				continue
			}
			n, err := io.ReadFull(in, chunk)
			if n > 0 {
				a.wait(time.Minute)
				if err := writeADB(a.conn, adbMessage{cmdWRTE, id, remote, chunk[:n]}); err != nil {
					return string(out), err
				}
				sent(n)
			}
			if err != nil {
				in = nil
				// Now the TV is working: on a slow stick it takes time.
				a.wait(5 * time.Minute)
			}
		case cmdWRTE:
			if len(out) < 1<<20 {
				out = append(out, m.data...)
			}
			if err := writeADB(a.conn, adbMessage{cmdOKAY, id, m.arg0, nil}); err != nil {
				return string(out), err
			}
		case cmdCLSE:
			if remote == 0 {
				return "", errors.New(tr("service refused", "servizio rifiutato"))
			}
			_ = writeADB(a.conn, adbMessage{cmdCLSE, id, remote, nil})
			return string(out), nil
		}
	}
}

func (a *adbConn) shell(command string) (string, error) {
	out, err := a.run("shell:"+command, nil, nil)
	return strings.TrimSpace(strings.ReplaceAll(out, "\r", "")), err
}

func (in *installer) installAndroid(ctx context.Context, address string, o order) error {
	in.step("connect", 0)
	tv, err := dialADB(ctx, address, in.key, func() { in.step("authorize", 0) })
	if err != nil {
		return err
	}
	defer tv.Close()
	info, err := tv.shell("getprop ro.build.version.sdk; getprop ro.product.model; getprop ro.product.cpu.abilist")
	if err != nil {
		return err
	}
	lines := append(strings.Split(info, "\n"), "", "", "")
	sdk, _ := strconv.Atoi(strings.TrimSpace(lines[0]))
	if sdk > 0 && sdk < 26 {
		return &problem{"old", tr("This device's Android is too old: Android 8 or later is needed", "Questo dispositivo ha un Android troppo vecchio: serve Android 8 o più recente")}
	}
	if abis := lines[2]; abis != "" && !strings.Contains(abis, "arm") {
		return &problem{"old", tr("This device has no ARM processor: Palinsestra does not start there", "Questo dispositivo non ha un processore ARM: Palinsestra lì non parte")}
	}
	app := choosePackage(o.Files, func(p *appPackage) bool {
		return p.Kind == "android" && (sdk == 0 || p.MinSDK <= sdk)
	})
	if app == nil {
		return &problem{"file", tr("This device needs another file: palinsestra-legacy.apk for Android 8 and 9, palinsestra-standard.apk from Android 10", "Per questo dispositivo serve un altro file: palinsestra-legacy.apk per Android 8 e 9, palinsestra-standard.apk da Android 10")}
	}
	before, err := tv.shell("pm path " + androidID)
	if err != nil {
		return err
	}
	f, err := os.Open(app.File)
	if err != nil {
		return &problem{"file", tr("The file cannot be read", "Non riesco a leggere il file")}
	}
	defer f.Close()
	stat, err := f.Stat()
	if err != nil {
		return err
	}
	in.step("send", 0)
	sent, last := int64(0), 0
	out, err := tv.run("exec:cmd package install -r -S "+strconv.FormatInt(stat.Size(), 10), f, func(n int) {
		sent += int64(n)
		if p := int(sent * 100 / stat.Size()); p != last {
			last = p
			in.step("send", p)
		}
		if sent == stat.Size() {
			in.step("install", 0)
		}
	})
	if err != nil {
		return err
	}
	if !strings.Contains(out, "Success") {
		return androidProblem(out)
	}
	opened := false
	if out, err := tv.shell("am start -n " + androidID + "/.MainActivity"); err == nil {
		opened = !strings.Contains(out, "Error")
	}
	done := doneEvent{
		Event: "done", Name: strings.TrimSpace(lines[1]), Version: app.Version,
		Updated: strings.HasPrefix(before, "package:"), Opened: opened,
	}
	if o.Off {
		in.step("off", 0)
		// The last command closes the port it came from: the connection dropping is the desired result.
		_, _ = tv.shell("settings put global adb_wifi_enabled 0; settings put global adb_enabled 0")
		tv.Close()
		done.Off = closed(ctx, address)
	}
	in.emit(done)
	return nil
}

// closed checks for a few seconds that the port no longer answers.
func closed(ctx context.Context, address string) bool {
	for range 8 {
		time.Sleep(700 * time.Millisecond)
		d := net.Dialer{Timeout: 2 * time.Second}
		c, err := d.DialContext(ctx, "tcp4", address)
		if err != nil {
			return ctx.Err() == nil
		}
		c.Close()
	}
	return false
}

func androidProblem(out string) error {
	for _, k := range [][2]string{
		{"INSUFFICIENT_STORAGE", tr("There is not enough space on the TV: remove an app you do not use and try again", "Sulla TV non c'è abbastanza spazio: togli un'app che non usi e riprova")},
		{"VERSION_DOWNGRADE", tr("A newer version is already on the TV", "Sulla TV c'è già una versione più recente")},
		{"UPDATE_INCOMPATIBLE", tr("The TV has a Palinsestra signed with another key: it must be uninstalled first, and its lists and preferences are lost", "Sulla TV c'è un Palinsestra firmato con un'altra chiave: va prima disinstallato, e lì si perdono liste e preferenze")},
		{"NO_MATCHING_ABIS", tr("This device has a processor Palinsestra is not ready for", "Questo dispositivo ha un processore per cui Palinsestra non è pronta")},
		{"OLDER_SDK", tr("This device's Android is too old for this file", "Questo dispositivo ha un Android troppo vecchio per questo file")},
		{"USER_RESTRICTED", tr("The TV does not allow installing through debugging: see whether there is a request on the screen", "La TV non permette di installare dal debug: guarda se c'è una richiesta sullo schermo")},
		{"VERIFICATION_FAILURE", tr("The TV's security check stopped the installation", "Il controllo di sicurezza della TV ha fermato l'installazione")},
		{"ABORTED", tr("Installation cancelled on the TV", "Installazione annullata sulla TV")},
	} {
		if strings.Contains(out, k[0]) {
			return &problem{"refused", k[1]}
		}
	}
	if i := strings.Index(out, "INSTALL_"); i >= 0 {
		return &problem{"refused", tr("The TV refused the file (", "La TV ha rifiutato il file (") + strings.FieldsFunc(out[i:], func(r rune) bool { return r != '_' && (r < 'A' || r > 'Z') })[0] + ")"}
	}
	return &problem{"refused", tr("The TV refused the file", "La TV ha rifiutato il file")}
}
