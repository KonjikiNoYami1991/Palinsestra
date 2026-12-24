// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

package main

import (
	"bufio"
	"bytes"
	"context"
	"errors"
	"io"
	"net"
	"net/http"
	"strconv"
	"strings"
	"time"
)

// dialFunc apre un collegamento verso host:porta.
type dialFunc func(ctx context.Context, address string) (net.Conn, error)

const (
	dialTimeout = 20 * time.Second
	headTimeout = 30 * time.Second
	maxHead     = 64 << 10
)

// serveProxy è un proxy HTTP essenziale per l'app e per libmpv: CONNECT per
// https, indirizzi interi per http. Una richiesta per collegamento, così le
// risposte passano byte per byte (anche quelle "ICY" delle radio).
func serveProxy(l net.Listener, dial dialFunc) error {
	for {
		c, err := l.Accept()
		if err != nil {
			return err
		}
		go handle(c, dial)
	}
}

func handle(client net.Conn, dial dialFunc) {
	defer client.Close()
	_ = client.SetReadDeadline(time.Now().Add(headTimeout))
	limited := &io.LimitedReader{R: client, N: maxHead}
	reader := bufio.NewReader(limited)
	req, err := http.ReadRequest(reader)
	if err != nil {
		reply(client, http.StatusBadRequest)
		return
	}
	limited.N = 1<<63 - 1
	_ = client.SetReadDeadline(time.Time{})

	address := req.Host
	connect := req.Method == http.MethodConnect
	if !connect {
		if req.URL.Scheme != "http" || req.URL.Host == "" {
			reply(client, http.StatusBadRequest)
			return
		}
		address = req.URL.Host
		if req.URL.Port() == "" {
			address = net.JoinHostPort(req.URL.Hostname(), "80")
		}
	}
	ctx, cancel := context.WithTimeout(context.Background(), dialTimeout)
	server, err := dial(ctx, address)
	cancel()
	if err != nil {
		code := http.StatusBadGateway
		if errors.Is(err, errNotAllowed) || errors.Is(err, errNotLocal) {
			code = http.StatusForbidden
		} else if ctx.Err() != nil {
			code = http.StatusGatewayTimeout
		}
		reply(client, code)
		return
	}
	defer server.Close()
	if connect {
		if _, err := io.WriteString(client, "HTTP/1.1 200 Connection established\r\n\r\n"); err != nil {
			return
		}
		go func() {
			_, _ = io.Copy(server, reader)
			closeWrite(server)
		}()
		_, _ = io.Copy(client, server)
		return
	}
	forward(client, server, reader, req)
}

func forward(client, server net.Conn, reader *bufio.Reader, req *http.Request) {
	for name := range req.Header {
		if strings.HasPrefix(name, "Proxy-") {
			req.Header.Del(name)
		}
	}
	if _, ok := req.Header["User-Agent"]; !ok {
		req.Header["User-Agent"] = nil // niente "Go-http-client"
	}
	req.Close = true
	if err := req.Write(server); err != nil {
		reply(client, http.StatusBadGateway)
		return
	}
	// Se chi chiede se ne va (cambio canale), si lascia subito la sorgente.
	go func() {
		_, _ = io.Copy(io.Discard, reader)
		server.Close()
	}()
	from := bufio.NewReaderSize(server, 32<<10)
	head, err := responseHead(from)
	if err != nil && len(head) == 0 {
		reply(client, http.StatusBadGateway)
		return
	}
	if _, err := client.Write(head); err == nil {
		_, _ = io.Copy(client, from)
	}
}

// responseHead legge le intestazioni della risposta e annuncia che poi il
// collegamento si chiude. Una risposta che non è HTTP passa com'è.
func responseHead(r *bufio.Reader) ([]byte, error) {
	var out bytes.Buffer
	first, err := r.ReadSlice('\n')
	out.Write(first)
	if err != nil || !bytes.HasPrefix(first, []byte("HTTP/")) {
		return out.Bytes(), err
	}
	out.WriteString("Connection: close\r\n")
	for out.Len() < maxHead {
		line, err := r.ReadSlice('\n')
		name, _, _ := bytes.Cut(line, []byte(":"))
		switch strings.ToLower(string(bytes.TrimSpace(name))) {
		case "connection", "keep-alive", "proxy-connection":
		default:
			out.Write(line)
		}
		if err != nil || len(bytes.TrimSpace(line)) == 0 {
			return out.Bytes(), err
		}
	}
	return out.Bytes(), nil
}

func reply(c net.Conn, code int) {
	_, _ = io.WriteString(c, "HTTP/1.1 "+strconv.Itoa(code)+" "+http.StatusText(code)+
		"\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
}

func closeWrite(c net.Conn) {
	if w, ok := c.(interface{ CloseWrite() error }); ok {
		_ = w.CloseWrite()
	}
}
