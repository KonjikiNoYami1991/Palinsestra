// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

//go:build !noinstaller

package main

import (
	"archive/tar"
	"archive/zip"
	"bufio"
	"bytes"
	"compress/gzip"
	"context"
	"crypto/md5"
	"crypto/rand"
	"crypto/rsa"
	"crypto/tls"
	"crypto/x509"
	"encoding/base64"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"encoding/pem"
	"fmt"
	"io"
	"math/big"
	"net"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"
	"unicode/utf16"

	"golang.org/x/crypto/ssh"
	"golang.org/x/net/dns/dnsmessage"
)

// ------------------------------------------------------------------ una TV finta

// fakeTV parla la parte del debug che sta sulla TV. Con PALINSESTRA_TEST_ADB
// (il programma adb di Google) la stessa TV finta si prova anche con quello.
type fakeTV struct {
	t        *testing.T
	key      *adbKey
	wireless bool
	refuse   bool
	sdk      string
	answer   string // risposta all'installazione
	code     string

	mu        sync.Mutex
	known     map[string]bool
	commands  []string
	installed []byte
	listener  net.Listener
	pairing   net.Listener
	open      sync.WaitGroup
}

func newFakeTV(t *testing.T) *fakeTV {
	key, err := newADBKey()
	if err != nil {
		t.Fatal(err)
	}
	return &fakeTV{t: t, key: key, sdk: "30", answer: "Success\n", known: map[string]bool{}, code: "123456"}
}

func listen(t *testing.T) net.Listener {
	l, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { l.Close() })
	return l
}

func (f *fakeTV) start() {
	f.listener = listen(f.t)
	go serve(f.listener, f.debug)
	f.pairing = listen(f.t)
	go serve(f.pairing, f.pair)
}

func serve(l net.Listener, each func(net.Conn)) {
	for {
		c, err := l.Accept()
		if err != nil {
			return
		}
		go func() { defer c.Close(); each(c) }()
	}
}

func readAndroidKey(text string) *rsa.PublicKey {
	text, _, _ = strings.Cut(strings.TrimRight(text, "\x00"), " ")
	b, err := base64.StdEncoding.DecodeString(text)
	if err != nil || len(b) != 524 {
		return nil
	}
	n := make([]byte, 256)
	for i := range n {
		n[i] = b[8+255-i]
	}
	return &rsa.PublicKey{N: new(big.Int).SetBytes(n), E: int(binary.LittleEndian.Uint32(b[520:]))}
}

func (f *fakeTV) trust(k *rsa.PublicKey) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.known[k.N.String()] = true
}

func (f *fakeTV) server() *tls.Config {
	return &tls.Config{Certificates: []tls.Certificate{f.key.cert}, MinVersion: tls.VersionTLS13, ClientAuth: tls.RequireAnyClientCert}
}

func (f *fakeTV) pair(c net.Conn) {
	conn := tls.Server(c, f.server())
	if conn.Handshake() != nil {
		return
	}
	info, err := exchange(conn, false, f.code, append([]byte{1}, "guid"...))
	if err != nil {
		return
	}
	if k := readAndroidKey(string(bytes.TrimRight(info[1:], "\x00"))); info[0] == 0 && k != nil {
		f.trust(k)
	}
}

func (f *fakeTV) debug(c net.Conn) {
	m, err := readADB(c)
	if err != nil || m.command != cmdCNXN {
		return
	}
	if f.wireless {
		_ = writeADB(c, adbMessage{cmdSTLS, adbTLSVersion, 0, nil})
		if m, err = readADB(c); err != nil || m.command != cmdSTLS {
			return
		}
		s := tls.Server(c, f.server())
		if s.Handshake() != nil {
			return
		}
		k, _ := s.ConnectionState().PeerCertificates[0].PublicKey.(*rsa.PublicKey)
		f.mu.Lock()
		ok := k != nil && f.known[k.N.String()]
		f.mu.Unlock()
		if !ok {
			return
		}
		c = s
	} else {
		token := make([]byte, 20)
		_, _ = rand.Read(token)
		for {
			_ = writeADB(c, adbMessage{cmdAUTH, authToken, 0, token})
			m, err := readADB(c)
			if err != nil || m.command != cmdAUTH {
				return
			}
			if m.arg0 == authPublicKey {
				k := readAndroidKey(string(m.data))
				if k == nil || f.refuse {
					return
				}
				f.trust(k)
				break
			}
			ok := false
			f.mu.Lock()
			for n := range f.known {
				number, _ := new(big.Int).SetString(n, 10)
				ok = ok || rsa.VerifyPKCS1v15(&rsa.PublicKey{N: number, E: 65537}, sha1Hash, token, m.data) == nil
			}
			f.mu.Unlock()
			if ok {
				break
			}
		}
	}
	_ = writeADB(c, adbMessage{cmdCNXN, adbVersion, adbMaxData, []byte("device::ro.product.model=Finta;features=cmd")})
	f.serve(c)
}

func (f *fakeTV) serve(c net.Conn) {
	type stream struct {
		remote uint32
		want   int
		data   []byte
	}
	open := map[uint32]*stream{}
	next := uint32(100)
	for {
		m, err := readADB(c)
		if err != nil {
			return
		}
		switch m.command {
		case cmdOPEN:
			service := strings.TrimRight(string(m.data), "\x00")
			f.mu.Lock()
			f.commands = append(f.commands, service)
			f.mu.Unlock()
			next++
			_ = writeADB(c, adbMessage{cmdOKAY, next, m.arg0, nil})
			if rest, ok := strings.CutPrefix(service, "exec:cmd package"); ok {
				fields := strings.Fields(strings.ReplaceAll(rest, "'", ""))
				size, _ := strconv.Atoi(fields[len(fields)-1])
				open[next] = &stream{remote: m.arg0, want: size}
				continue
			}
			answer := ""
			switch {
			case strings.Contains(service, "getprop"):
				answer = f.sdk + "\r\nFinta TV\r\narmeabi-v7a,armeabi\r\n"
			case strings.Contains(service, "am start"):
				answer = "Starting: Intent\n"
			case strings.Contains(service, "adb_enabled 0"):
				f.listener.Close()
				return
			}
			if answer != "" {
				_ = writeADB(c, adbMessage{cmdWRTE, next, m.arg0, []byte(answer)})
			}
			_ = writeADB(c, adbMessage{cmdCLSE, next, m.arg0, nil})
		case cmdWRTE:
			s := open[m.arg1]
			if s == nil {
				continue
			}
			s.data = append(s.data, m.data...)
			_ = writeADB(c, adbMessage{cmdOKAY, m.arg1, s.remote, nil})
			if len(s.data) >= s.want {
				f.mu.Lock()
				f.installed = s.data
				f.mu.Unlock()
				_ = writeADB(c, adbMessage{cmdWRTE, m.arg1, s.remote, []byte(f.answer)})
				_ = writeADB(c, adbMessage{cmdCLSE, m.arg1, s.remote, nil})
				delete(open, m.arg1)
			}
		}
	}
}

// ---------------------------------------------------------------------- file finti

// makeManifest scrive l'XML binario di Android con ciò che serve.
func makeManifest(id string, code, minSDK int) []byte {
	texts := []string{"manifest", "package", "versionCode", "versionName", "uses-sdk", "minSdkVersion", id, "0.1.0"}
	le := binary.LittleEndian
	chunk := func(kind, header uint16, body []byte) []byte {
		for len(body)%4 != 0 {
			body = append(body, 0)
		}
		b := le.AppendUint16(nil, kind)
		b = le.AppendUint16(b, header)
		return append(le.AppendUint32(b, uint32(8+len(body))), body...)
	}
	var offsets, data []byte
	for _, t := range texts {
		offsets = le.AppendUint32(offsets, uint32(len(data)))
		units := utf16.Encode([]rune(t))
		data = le.AppendUint16(data, uint16(len(units)))
		for _, u := range append(units, 0) {
			data = le.AppendUint16(data, u)
		}
	}
	var pool []byte
	for _, v := range []int{len(texts), 0, 0, 28 + len(offsets), 0} {
		pool = le.AppendUint32(pool, uint32(v))
	}
	element := func(name int, attributes ...[3]int) []byte {
		b := make([]byte, 8)
		b = le.AppendUint32(b, 0xffffffff)
		b = le.AppendUint32(b, uint32(name))
		for _, v := range []int{20, 20, len(attributes), 0, 0, 0} {
			b = le.AppendUint16(b, uint16(v))
		}
		for _, a := range attributes {
			b = le.AppendUint32(b, 0xffffffff)
			b = le.AppendUint32(b, uint32(a[0]))
			b = le.AppendUint32(b, 0xffffffff)
			b = append(b, 8, 0, 0, byte(a[1]))
			b = le.AppendUint32(b, uint32(a[2]))
		}
		return chunk(0x0102, 16, b)
	}
	body := chunk(0x0001, 28, append(append(pool, offsets...), data...))
	body = append(body, element(0, [3]int{1, 3, 6}, [3]int{2, 0x10, code}, [3]int{3, 3, 7})...)
	body = append(body, element(4, [3]int{5, 0x10, minSDK})...)
	return chunk(0x0003, 8, body)
}

func makeAPK(t *testing.T, name, id string, code, minSDK, size int) string {
	path := filepath.Join(t.TempDir(), name)
	f, err := os.Create(path)
	if err != nil {
		t.Fatal(err)
	}
	z := zip.NewWriter(f)
	w, _ := z.Create("AndroidManifest.xml")
	_, _ = w.Write(makeManifest(id, code, minSDK))
	w, _ = z.CreateHeader(&zip.FileHeader{Name: "peso", Method: zip.Store})
	_, _ = io.CopyN(w, rand.Reader, int64(size))
	if z.Close() != nil || f.Close() != nil {
		t.Fatal("apk")
	}
	return path
}

func makeIPK(t *testing.T, id, version string) string {
	var packed bytes.Buffer
	z := gzip.NewWriter(&packed)
	w := tar.NewWriter(z)
	text := "Package: " + id + "\nVersion: " + version + "\n"
	_ = w.WriteHeader(&tar.Header{Name: "./control", Mode: 0o644, Size: int64(len(text))})
	_, _ = w.Write([]byte(text))
	w.Close()
	z.Close()
	out := bytes.NewBufferString("!<arch>\n")
	for name, data := range map[string][]byte{"debian-binary": []byte("2.0\n")} {
		fmt.Fprintf(out, "%-16s%-12d%-6d%-6d%-8s%-10d`\n%s", name, 0, 0, 0, "100644", len(data), data)
	}
	fmt.Fprintf(out, "%-16s%-12d%-6d%-6d%-8s%-10d`\n", "control.tar.gz", 0, 0, 0, "100644", packed.Len())
	out.Write(packed.Bytes())
	path := filepath.Join(t.TempDir(), "app.ipk")
	if err := os.WriteFile(path, out.Bytes(), 0o644); err != nil {
		t.Fatal(err)
	}
	return path
}

// ---------------------------------------------------------------------- conversazione

type talk struct {
	t      *testing.T
	in     io.WriteCloser
	events *bufio.Scanner
}

func newTalk(t *testing.T) *talk {
	inR, inW := io.Pipe()
	outR, outW := io.Pipe()
	go func() { run(inR, outW); outW.Close() }()
	t.Cleanup(func() { inW.Close(); outR.Close() })
	c := &talk{t, inW, bufio.NewScanner(outR)}
	c.say(map[string]any{"install": true})
	c.until("ready")
	return c
}

func (c *talk) say(o any) {
	b, _ := json.Marshal(o)
	if _, err := c.in.Write(append(b, '\n')); err != nil {
		c.t.Fatal(err)
	}
}

// until legge fino a uno degli eventi chiesti e restituisce anche i passi visti.
func (c *talk) until(names ...string) (map[string]any, []string) {
	c.t.Helper()
	var steps []string
	for c.events.Scan() {
		var e map[string]any
		if json.Unmarshal(c.events.Bytes(), &e) != nil {
			c.t.Fatalf("riga non valida: %s", c.events.Text())
		}
		if s, ok := e["step"].(string); ok && (len(steps) == 0 || steps[len(steps)-1] != s) {
			steps = append(steps, s)
		}
		for _, n := range names {
			if e["event"] == n {
				return e, steps
			}
		}
		if e["event"] == "error" {
			c.t.Fatalf("errore inatteso: %v", e)
		}
	}
	c.t.Fatalf("finito senza %v", names)
	return nil, nil
}

// ------------------------------------------------------------------------------ prove

func TestInstallWithDebug(t *testing.T) {
	tv := newFakeTV(t)
	tv.start()
	small := makeAPK(t, "legacy.apk", androidID, 4, 26, 700_000)
	large := makeAPK(t, "standard.apk", androidID, 4, 29, 700_000)
	other := makeAPK(t, "altro.apk", "org.example", 9, 21, 10)
	c := newTalk(t)
	c.say(order{Do: "install", Kind: "android", Address: tv.listener.Addr().String(), Files: []string{small, other, large}, Off: true})
	e, steps := c.until("done")
	if got := strings.Join(steps, " "); got != "connect authorize send install off" {
		t.Errorf("passi: %s", got)
	}
	if e["name"] != "Finta TV" || e["off"] != true || e["opened"] != true || e["updated"] != false {
		t.Errorf("fine: %v", e)
	}
	want, _ := os.ReadFile(large)
	if !bytes.Equal(tv.installed, want) {
		t.Errorf("arrivati %d byte invece di %d", len(tv.installed), len(want))
	}
}

func TestInstallChoosesOldAndroid(t *testing.T) {
	tv := newFakeTV(t)
	tv.sdk = "28"
	tv.start()
	small := makeAPK(t, "legacy.apk", androidID, 4, 26, 10)
	large := makeAPK(t, "standard.apk", androidID, 4, 29, 10)
	c := newTalk(t)
	o := order{Do: "install", Kind: "android", Address: tv.listener.Addr().String(), Files: []string{large}}
	c.say(o)
	if e, _ := c.until("error"); e["code"] != "file" {
		t.Errorf("errore: %v", e)
	}
	o.Files = []string{large, small}
	c.say(o)
	// La seconda volta la TV conosce già la chiave: niente domanda.
	e, steps := c.until("done")
	if strings.Contains(strings.Join(steps, " "), "authorize") || e["off"] != false {
		t.Errorf("fine: %v %v", e, steps)
	}
	if want, _ := os.ReadFile(small); !bytes.Equal(tv.installed, want) {
		t.Error("file sbagliato")
	}
}

func TestInstallProblems(t *testing.T) {
	apk := makeAPK(t, "a.apk", androidID, 4, 26, 10)
	for name, x := range map[string]struct {
		change func(*fakeTV)
		code   string
	}{
		"rifiutata":   {func(f *fakeTV) { f.refuse = true }, "unauthorized"},
		"spazio":      {func(f *fakeTV) { f.answer = "Failure [INSTALL_FAILED_INSUFFICIENT_STORAGE]" }, "refused"},
		"vecchio":     {func(f *fakeTV) { f.sdk = "25" }, "old"},
		"da abbinare": {func(f *fakeTV) { f.wireless = true }, "pair"},
	} {
		t.Run(name, func(t *testing.T) {
			tv := newFakeTV(t)
			x.change(tv)
			tv.start()
			c := newTalk(t)
			c.say(order{Do: "install", Kind: "android", Address: tv.listener.Addr().String(), Files: []string{apk}})
			if e, _ := c.until("error", "done"); e["code"] != x.code {
				t.Errorf("errore: %v", e)
			}
		})
	}
	c := newTalk(t)
	c.say(order{Do: "install", Kind: "android", Address: "8.8.8.8:5555", Files: []string{apk}})
	if e, _ := c.until("error"); e["code"] != "address" {
		t.Errorf("fuori casa: %v", e)
	}
}

func TestInstallWireless(t *testing.T) {
	tv := newFakeTV(t)
	tv.wireless = true
	tv.start()
	c := newTalk(t)
	c.say(order{Do: "pair", Address: tv.pairing.Addr().String(), Code: "000000"})
	if e, _ := c.until("error", "paired"); e["code"] != "code" {
		t.Fatalf("codice sbagliato: %v", e)
	}
	c.say(order{Do: "pair", Address: tv.pairing.Addr().String(), Code: "123 456"})
	c.until("paired")
	c.say(order{Do: "install", Kind: "android", Address: tv.listener.Addr().String(),
		Files: []string{makeAPK(t, "a.apk", androidID, 4, 29, 300_000)}, Off: true})
	if e, _ := c.until("done"); e["off"] != true {
		t.Errorf("fine: %v", e)
	}
}

func TestInspect(t *testing.T) {
	c := newTalk(t)
	c.say(order{Do: "inspect", Files: []string{
		makeAPK(t, "a.apk", androidID, 4, 29, 10), makeIPK(t, lgID, "0.8.2"), makeIPK(t, "org.example", "1"), "/non/esiste"}})
	e, _ := c.until("package")
	if e["kind"] != "android" || e["code"] != 4.0 || e["minSdk"] != 29.0 || e["version"] != "0.1.0" {
		t.Errorf("apk: %v", e)
	}
	if e, _ = c.until("package"); e["kind"] != "lg" || e["version"] != "0.8.2" {
		t.Errorf("ipk: %v", e)
	}
	for range 2 {
		if e, _ = c.until("package"); e["message"] == nil {
			t.Errorf("accettato: %v", e)
		}
	}
	// I file veri, se ci sono: PALINSESTRA_TEST_PACKAGES=/percorso/*.apk
	files, _ := filepath.Glob(os.Getenv("PALINSESTRA_TEST_PACKAGES"))
	for _, f := range files {
		p, err := inspectPackage(f)
		t.Logf("%s: %+v %v", filepath.Base(f), p, err)
		if err != nil {
			t.Error(err)
		}
	}
}

// Una TV che annuncia solo il nome del servizio: la porta va chiesta a parte.
func TestScanWireless(t *testing.T) {
	conn, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close()
	previous := mdnsPort
	mdnsPort = conn.LocalAddr().(*net.UDPAddr).Port
	defer func() { mdnsPort = previous }()
	go func() {
		buffer := make([]byte, 2000)
		for {
			n, from, err := conn.ReadFromUDP(buffer)
			if err != nil {
				return
			}
			var m dnsmessage.Message
			if m.Unpack(buffer[:n]) != nil {
				continue
			}
			answer := dnsmessage.Message{Header: dnsmessage.Header{Response: true}}
			for _, q := range m.Questions {
				name := q.Name.String()
				h := dnsmessage.ResourceHeader{Name: q.Name, Type: q.Type, Class: dnsmessage.ClassINET, TTL: 10}
				if q.Type == dnsmessage.TypePTR {
					answer.Answers = append(answer.Answers, dnsmessage.Resource{Header: h, Body: &dnsmessage.PTRResource{PTR: dnsmessage.MustNewName("adb-1." + name)}})
					continue
				}
				port := uint16(37001)
				if strings.HasSuffix(name, mdnsPair) {
					port = 37002
				}
				answer.Answers = append(answer.Answers, dnsmessage.Resource{Header: h, Body: &dnsmessage.SRVResource{Port: port, Target: dnsmessage.MustNewName("tv.local.")}})
			}
			b, _ := answer.Pack()
			_, _ = conn.WriteToUDP(b, from)
		}
	}()
	c := newTalk(t)
	c.say(order{Do: "scan", Hosts: []string{"127.0.0.1", "8.8.8.8"}})
	got := map[string]any{}
	for {
		e, _ := c.until("found", "scanned")
		if e["event"] == "scanned" {
			break
		}
		if e["wireless"] == true {
			for _, k := range []string{"port", "pair"} {
				if e[k] != nil {
					got[k] = e[k]
				}
			}
		}
	}
	if got["port"] != 37001.0 || got["pair"] != 37002.0 {
		t.Errorf("trovato: %v", got)
	}
}

func TestNewer(t *testing.T) {
	a, b := &appPackage{Version: "0.8.10"}, &appPackage{Version: "0.8.2"}
	if !a.newer(b) || b.newer(a) {
		t.Error("0.8.10 viene dopo 0.8.2")
	}
}

// fakeLG è la modalità sviluppatore di una TV LG.
func fakeLG(t *testing.T, passphrase string, states []string) (address string, received func() []byte) {
	private, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		t.Fatal(err)
	}
	//nolint:staticcheck // È il formato che usa la TV.
	block, err := x509.EncryptPEMBlock(rand.Reader, "RSA PRIVATE KEY", x509.MarshalPKCS1PrivateKey(private), []byte(passphrase), x509.PEMCipherAES128)
	if err != nil {
		t.Fatal(err)
	}
	keys := listen(t)
	go func() {
		_ = http.Serve(keys, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Path != "/webos_rsa" {
				http.NotFound(w, r)
				return
			}
			_, _ = w.Write(pem.EncodeToMemory(block))
		}))
	}()
	_, port, _ := net.SplitHostPort(keys.Addr().String())
	previous := lgKeyPort
	lgKeyPort = port
	t.Cleanup(func() { lgKeyPort = previous })

	signer, _ := ssh.NewSignerFromKey(private)
	config := &ssh.ServerConfig{PublicKeyCallback: func(c ssh.ConnMetadata, k ssh.PublicKey) (*ssh.Permissions, error) {
		if c.User() == "prisoner" && bytes.Equal(k.Marshal(), signer.PublicKey().Marshal()) {
			return nil, nil
		}
		return nil, fmt.Errorf("chiave sconosciuta")
	}}
	config.AddHostKey(signer)
	var mu sync.Mutex
	var file []byte
	l := listen(t)
	go serve(l, func(c net.Conn) {
		_, channels, requests, err := ssh.NewServerConn(c, config)
		if err != nil {
			return
		}
		go ssh.DiscardRequests(requests)
		for n := range channels {
			ch, reqs, err := n.Accept()
			if err != nil {
				return
			}
			go func() {
				for r := range reqs {
					if r.Type != "exec" {
						_ = r.Reply(false, nil)
						continue
					}
					_ = r.Reply(true, nil)
					command := string(r.Payload[4:])
					go func() {
						status := byte(0)
						switch {
						case strings.Contains(command, "cat >"):
							data, _ := io.ReadAll(ch)
							mu.Lock()
							file = data
							mu.Unlock()
						case strings.Contains(command, "md5sum"):
							mu.Lock()
							sum := md5.Sum(file)
							mu.Unlock()
							fmt.Fprintf(ch, "%s  %s\n", hex.EncodeToString(sum[:]), lgTemp)
						case strings.Contains(command, "/dev/install"):
							for _, s := range states {
								fmt.Fprintln(ch, s)
							}
							_, _ = io.Copy(io.Discard, ch)
						case strings.Contains(command, "/launch"):
							fmt.Fprintln(ch, `{"returnValue":true}`)
						case strings.Contains(command, "ls -d"):
							status = 1
						}
						_, _ = ch.SendRequest("exit-status", false, []byte{0, 0, 0, status})
						ch.Close()
					}()
				}
			}()
		}
	})
	return l.Addr().String(), func() []byte { mu.Lock(); defer mu.Unlock(); return file }
}

func TestInstallLG(t *testing.T) {
	address, received := fakeLG(t, "A1b2C3", []string{
		`{"returnValue":true,"subscribed":true}`,
		`{"id":"com.ares.defaultName","statusValue":22,"details":{"state":"ipk parsing"}}`,
		`{"id":"com.ares.defaultName","statusValue":30,"details":{"state":"installed","packageId":"org.palinsestra.tv"}}`,
	})
	ipk := makeIPK(t, lgID, "0.8.2")
	c := newTalk(t)
	o := order{Do: "install", Kind: "lg", Address: address, Code: "a1b2c3", Files: []string{ipk}}
	c.say(o)
	if e, _ := c.until("error", "done"); e["code"] != "code" {
		t.Fatalf("codice sbagliato: %v", e)
	}
	o.Code = "A1b2C3"
	c.say(o)
	e, _ := c.until("done")
	if e["version"] != "0.8.2" || e["opened"] != true || e["updated"] != false {
		t.Errorf("fine: %v", e)
	}
	if want, _ := os.ReadFile(ipk); !bytes.Equal(received(), want) {
		t.Error("file diverso")
	}
}

func TestInstallLGRefused(t *testing.T) {
	address, _ := fakeLG(t, "A1b2C3", []string{`{"returnValue":true}`, `{"details":{"state":"install failed","reason":"FAILED_IPKG_INSTALL"}}`})
	c := newTalk(t)
	c.say(order{Do: "install", Kind: "lg", Address: address, Code: "A1b2C3", Files: []string{makeIPK(t, lgID, "0.8.2")}})
	if e, _ := c.until("error", "done"); e["code"] != "refused" || !strings.Contains(e["message"].(string), "FAILED_IPKG") {
		t.Errorf("errore: %v", e)
	}
}

// La TV finta deve convincere anche il programma vero di Google: se lui ci si
// abbina e ci installa, anche la nostra metà del protocollo è quella giusta.
// PALINSESTRA_TEST_ADB=/percorso/adb go test -run TestRealADB
func TestRealADB(t *testing.T) {
	adb := os.Getenv("PALINSESTRA_TEST_ADB")
	if adb == "" {
		t.Skip("senza PALINSESTRA_TEST_ADB")
	}
	call := func(args ...string) string {
		ctx, cancel := context.WithTimeout(context.Background(), 40*time.Second)
		defer cancel()
		c := exec.CommandContext(ctx, adb, append([]string{"-P", "5099"}, args...)...)
		c.Env = append(os.Environ(), "HOME="+t.TempDir())
		out, _ := c.CombinedOutput()
		return string(out)
	}
	defer call("kill-server")
	call("start-server")
	apk := makeAPK(t, "a.apk", androidID, 4, 26, 900_000)
	for _, wireless := range []bool{false, true} {
		tv := newFakeTV(t)
		tv.wireless = wireless
		tv.start()
		address := tv.listener.Addr().String()
		if wireless {
			if out := call("pair", tv.pairing.Addr().String(), "654321"); strings.Contains(out, "Successfully") {
				t.Errorf("abbinata col codice sbagliato: %s", out)
			}
			if out := call("pair", tv.pairing.Addr().String(), tv.code); !strings.Contains(out, "Successfully paired") {
				t.Fatalf("abbinamento: %s", out)
			}
		}
		out := call("connect", address)
		// Col debug via cavo la prima risposta arriva prima che la TV dica di sì.
		if !strings.Contains(out, "connected to") && (wireless || !strings.Contains(out, "failed to authenticate")) {
			t.Fatalf("collegamento (senza fili: %v): %s", wireless, out)
		}
		time.Sleep(time.Second)
		if out := call("-s", address, "install", "-r", apk); !strings.Contains(out, "Success") {
			t.Errorf("installazione: %s\n%v", out, tv.commands)
		}
		if want, _ := os.ReadFile(apk); !bytes.Equal(tv.installed, want) {
			t.Error("file diverso")
		}
		t.Logf("comandi di adb: %q", tv.commands)
		call("disconnect", address)
	}
}
