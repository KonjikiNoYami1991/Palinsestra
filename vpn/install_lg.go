// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

//go:build !noinstaller

package main

import (
	"context"
	"crypto/md5"
	"crypto/x509"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"net"
	"net/http"
	"os"
	"slices"
	"strings"
	"time"

	"golang.org/x/crypto/ssh"
)

// The ports of LG's developer mode: SSH and, only while "Key Server" is on, the key to get in,
// encrypted with the code shown on the TV.
const lgPort = "9922"

var lgKeyPort = "9991"

const lgTemp = "/media/developer/temp"

func (in *installer) installLG(ctx context.Context, address string, o order) error {
	app := choosePackage(o.Files, func(p *appPackage) bool { return p.Kind == "lg" })
	if app == nil {
		return &problem{"file", tr("LG TVs need Palinsestra's .ipk file", "Per le TV LG serve il file .ipk di Palinsestra")}
	}
	in.step("connect", 0)
	signer, err := lgKey(ctx, address, strings.TrimSpace(o.Code))
	if err != nil {
		return err
	}
	tv, err := dialLG(ctx, address, signer)
	if err != nil {
		return err
	}
	defer tv.Close()
	defer context.AfterFunc(ctx, func() { tv.Close() })()

	before, _ := lgRun(tv, "/bin/ls -d /media/developer/apps/usr/palm/applications/"+lgID, nil)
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
	remote := lgTemp + "/palinsestra.ipk"
	sum := md5.New()
	last := 0
	source := &counted{r: io.TeeReader(f, sum), each: func(n int64) {
		if p := int(n * 100 / stat.Size()); p != last {
			last = p
			in.step("send", p)
		}
	}}
	if _, err := lgRun(tv, "/bin/mkdir -p "+lgTemp+" && /bin/cat > "+remote, source); err != nil {
		return &problem{"refused", tr("The file cannot be copied to the TV: perhaps there is no space", "Non riesco a copiare il file sulla TV: forse non c'è spazio")}
	}
	// ares-install compares what arrived in the same way.
	if out, err := lgRun(tv, "/usr/bin/md5sum "+remote, nil); err == nil {
		if got, _, _ := strings.Cut(out, " "); len(got) == 32 && got != hex.EncodeToString(sum.Sum(nil)) {
			return &problem{"failed", tr("The file arrived damaged: try again", "Il file è arrivato rovinato: riprova")}
		}
	}
	in.step("install", 0)
	err = lgInstall(tv, remote)
	_, _ = lgRun(tv, "/bin/rm -f "+remote, nil)
	if err != nil {
		return err
	}
	out, err := lgRun(tv, `/usr/bin/luna-send-pub -n 1 luna://com.webos.applicationManager/launch '{"id":"`+lgID+`"}'`, nil)
	in.emit(doneEvent{
		Event: "done", Name: "TV LG", Version: app.Version, Updated: strings.Contains(before, lgID),
		Opened: err == nil && lunaOK(out),
	})
	return nil
}

func lunaOK(out string) bool {
	var answer struct {
		OK bool `json:"returnValue"`
	}
	return json.NewDecoder(strings.NewReader(out)).Decode(&answer) == nil && answer.OK
}

type counted struct {
	r    io.Reader
	n    int64
	each func(int64)
}

func (c *counted) Read(b []byte) (int, error) {
	n, err := c.r.Read(b)
	c.n += int64(n)
	c.each(c.n)
	return n, err
}

// lgKey asks the TV for the key and opens it with the code.
func lgKey(ctx context.Context, address, code string) (ssh.Signer, error) {
	host, _, _ := net.SplitHostPort(address)
	client := &http.Client{Timeout: 8 * time.Second, Transport: &http.Transport{}}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, "http://"+net.JoinHostPort(host, lgKeyPort)+"/webos_rsa", nil)
	if err != nil {
		return nil, err
	}
	off := &problem{"keyserver", tr("The TV does not give the key: in Developer Mode turn on “Key Server” and leave the app open", "La TV non dà la chiave: in Developer Mode accendi «Key Server» e lascia l'app aperta")}
	res, err := client.Do(req)
	if err != nil {
		return nil, off
	}
	defer res.Body.Close()
	data, err := io.ReadAll(io.LimitReader(res.Body, 1<<16))
	if err != nil || res.StatusCode != http.StatusOK {
		return nil, off
	}
	signer, err := ssh.ParsePrivateKeyWithPassphrase(data, []byte(code))
	if err != nil && errors.Is(err, x509.IncorrectPasswordError) || code == "" {
		return nil, &problem{"code", tr("The code is not right: it is the six-character “Passphrase” in Developer Mode, capitals included", "Il codice non va: è la «Passphrase» di sei caratteri in Developer Mode, maiuscole comprese")}
	}
	if err != nil {
		// With a wrong password decryption sometimes "succeeds" with garbage.
		return nil, &problem{"code", tr("The key does not open with this code: check the “Passphrase” again, capitals included", "Con questo codice la chiave non si apre: ricontrolla la «Passphrase», maiuscole comprese")}
	}
	return signer, nil
}

func dialLG(ctx context.Context, address string, signer ssh.Signer) (*ssh.Client, error) {
	d := net.Dialer{Timeout: 6 * time.Second}
	conn, err := d.DialContext(ctx, "tcp4", address)
	if err != nil {
		return nil, &problem{"unreachable", tr("The TV does not answer: is it on, on the same network and with “Dev Mode Status” on?", "La TV non risponde: è accesa, nella stessa rete e con «Dev Mode Status» acceso?")}
	}
	config := &ssh.ClientConfig{
		User: "prisoner",
		Auth: []ssh.AuthMethod{ssh.PublicKeys(signer)},
		// The TV gives no way to know its key beforehand: the same as LG's tool.
		HostKeyCallback: ssh.InsecureIgnoreHostKey(),
		Timeout:         10 * time.Second,
	}
	// Older TVs only speak algorithms no longer used elsewhere.
	good, old := ssh.SupportedAlgorithms(), ssh.InsecureAlgorithms()
	config.KeyExchanges = slices.Concat(good.KeyExchanges, old.KeyExchanges)
	config.Ciphers = slices.Concat(good.Ciphers, old.Ciphers)
	config.MACs = slices.Concat(good.MACs, old.MACs)
	config.HostKeyAlgorithms = slices.Concat(good.HostKeys, old.HostKeys)
	_ = conn.SetDeadline(time.Now().Add(15 * time.Second))
	c, channels, requests, err := ssh.NewClientConn(conn, address, config)
	if err != nil {
		conn.Close()
		return nil, &problem{"code", tr("The TV does not accept the key: turn “Key Server” off and on again and try again", "La TV non accetta la chiave: spegni e riaccendi «Key Server» e riprova")}
	}
	_ = conn.SetDeadline(time.Time{})
	return ssh.NewClient(c, channels, requests), nil
}

func lgRun(tv *ssh.Client, command string, in io.Reader) (string, error) {
	s, err := tv.NewSession()
	if err != nil {
		return "", err
	}
	defer s.Close()
	s.Stdin = in
	timer := time.AfterFunc(5*time.Minute, func() { s.Close() })
	defer timer.Stop()
	out, err := s.Output(command)
	return strings.TrimSpace(string(out)), err
}

// lgInstall asks the system for the installation and follows its state.
func lgInstall(tv *ssh.Client, file string) error {
	s, err := tv.NewSession()
	if err != nil {
		return err
	}
	defer s.Close()
	// luna-send keeps listening as long as the input is open.
	stdin, err := s.StdinPipe()
	if err != nil {
		return err
	}
	defer stdin.Close()
	out, err := s.StdoutPipe()
	if err != nil {
		return err
	}
	timer := time.AfterFunc(5*time.Minute, func() { s.Close() })
	defer timer.Stop()
	if err := s.Start(`/usr/bin/luna-send-pub -i luna://com.webos.appInstallService/dev/install '{"id":"com.ares.defaultName","ipkUrl":"` + file + `","subscribe":true}'`); err != nil {
		return err
	}
	answers := json.NewDecoder(out)
	for {
		var a struct {
			OK      *bool  `json:"returnValue"`
			Error   string `json:"errorText"`
			Details struct {
				State  string `json:"state"`
				Reason string `json:"reason"`
			} `json:"details"`
		}
		if err := answers.Decode(&a); err != nil {
			return &problem{"refused", tr("The TV did not say how it ended: see whether Palinsestra is among the apps", "La TV non ha detto com'è finita: guarda se tra le app c'è Palinsestra")}
		}
		state := strings.ToLower(a.Details.State)
		switch {
		case a.OK != nil && !*a.OK:
			return lgProblem(a.Error)
		case strings.Contains(state, "failed"):
			return lgProblem(a.Details.Reason)
		case strings.Contains(state, "installed"), strings.HasPrefix(state, "success"):
			return nil
		}
	}
}

func lgProblem(reason string) error {
	message := tr("The TV refused the file", "La TV ha rifiutato il file")
	if reason != "" {
		message += " (" + string([]rune(reason)[:min(len([]rune(reason)), 120)]) + ")"
	}
	return &problem{"refused", message}
}
