// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

//go:build !noinstaller

package main

import (
	"archive/tar"
	"archive/zip"
	"bufio"
	"compress/gzip"
	"encoding/binary"
	"errors"
	"io"
	"os"
	"strconv"
	"strings"
	"unicode/utf16"
)

const (
	androidID = "org.palinsestra.palinsestra"
	lgID      = "org.palinsestra.tv"
)

// appPackage is a Palinsestra installation file.
type appPackage struct {
	Event   string `json:"event"`
	File    string `json:"file"`
	Kind    string `json:"kind"` // android or lg
	Version string `json:"version"`
	Code    int    `json:"code,omitempty"`
	MinSDK  int    `json:"minSdk,omitempty"`
}

// newer: first the internal number, then (Android) the version for the most recent system, then the
// written number.
func (p *appPackage) newer(q *appPackage) bool {
	if p.Code != q.Code {
		return p.Code > q.Code
	}
	if p.MinSDK != q.MinSDK {
		return p.MinSDK > q.MinSDK
	}
	a, b := strings.Split(p.Version, "."), strings.Split(q.Version, ".")
	for i := 0; i < len(a) && i < len(b); i++ {
		x, _ := strconv.Atoi(a[i])
		y, _ := strconv.Atoi(b[i])
		if x != y {
			return x > y
		}
	}
	return len(a) > len(b)
}

var errNotOurs = errors.New(tr("It is not a Palinsestra installation file (.apk or .ipk)", "Non è un file d'installazione di Palinsestra (.apk o .ipk)"))

func inspectPackage(file string) (*appPackage, error) {
	f, err := os.Open(file)
	if err != nil {
		return nil, errors.New(tr("The file cannot be read", "Non riesco a leggere il file"))
	}
	defer f.Close()
	head := make([]byte, 8)
	if _, err := io.ReadFull(f, head); err != nil {
		return nil, errNotOurs
	}
	p := &appPackage{Event: "package", File: file}
	if string(head) == "!<arch>\n" {
		err = p.readIPK(f)
	} else {
		err = p.readAPK(file)
	}
	if err != nil {
		return nil, errNotOurs
	}
	return p, nil
}

// readIPK looks for the `control` file in the ar archive.
func (p *appPackage) readIPK(f io.Reader) error {
	r := bufio.NewReader(f)
	head := make([]byte, 60)
	for {
		if _, err := io.ReadFull(r, head); err != nil {
			return err
		}
		size, err := strconv.ParseInt(strings.TrimSpace(string(head[48:58])), 10, 64)
		if err != nil || size < 0 {
			return errNotOurs
		}
		if !strings.HasPrefix(string(head), "control.tar.gz") {
			if _, err := io.CopyN(io.Discard, r, size+size%2); err != nil {
				return err
			}
			continue
		}
		z, err := gzip.NewReader(io.LimitReader(r, size))
		if err != nil {
			return err
		}
		t := tar.NewReader(z)
		for {
			h, err := t.Next()
			if err != nil {
				return err
			}
			if strings.TrimPrefix(h.Name, "./") != "control" {
				continue
			}
			text, err := io.ReadAll(io.LimitReader(t, 1<<16))
			if err != nil {
				return err
			}
			id := ""
			for _, line := range strings.Split(string(text), "\n") {
				if v, ok := strings.CutPrefix(line, "Package:"); ok {
					id = strings.TrimSpace(v)
				}
				if v, ok := strings.CutPrefix(line, "Version:"); ok {
					p.Version = strings.TrimSpace(v)
				}
			}
			if id != lgID || p.Version == "" {
				return errNotOurs
			}
			p.Kind = "lg"
			return nil
		}
	}
}

func (p *appPackage) readAPK(file string) error {
	z, err := zip.OpenReader(file)
	if err != nil {
		return err
	}
	defer z.Close()
	f, err := z.Open("AndroidManifest.xml")
	if err != nil {
		return err
	}
	defer f.Close()
	data, err := io.ReadAll(io.LimitReader(f, 4<<20))
	if err != nil {
		return err
	}
	attributes, err := manifestAttributes(data)
	if err != nil {
		return err
	}
	if attributes["manifest package"] != androidID {
		return errNotOurs
	}
	p.Kind = "android"
	p.Version = attributes["manifest versionName"]
	p.Code, _ = strconv.Atoi(attributes["manifest versionCode"])
	p.MinSDK, _ = strconv.Atoi(attributes["uses-sdk minSdkVersion"])
	return nil
}

// manifestAttributes reads Android's binary XML: for each "element attribute" the first value it
// finds.
func manifestAttributes(data []byte) (found map[string]string, err error) {
	// The file may be damaged: an index out of place is an error, not a crash.
	defer func() {
		if recover() != nil {
			err = errNotOurs
		}
	}()
	u16 := func(at int) int { return int(binary.LittleEndian.Uint16(data[at:])) }
	u32 := func(at int) int { return int(binary.LittleEndian.Uint32(data[at:])) }
	if u16(0) != 0x0003 {
		return nil, errNotOurs
	}
	var texts []string
	text := func(i int) string {
		if i < 0 || i >= len(texts) {
			return ""
		}
		return texts[i]
	}
	found = map[string]string{}
	for at := u16(2); at+8 <= len(data); {
		kind, header, size := u16(at), u16(at+2), u32(at+4)
		if size < 8 {
			return nil, errNotOurs
		}
		switch kind {
		case 0x0001: // texts
			count, flags, start := u32(at+8), u32(at+16), at+u32(at+20)
			if count > len(data) {
				return nil, errNotOurs
			}
			for i := range count {
				s := start + u32(at+header+4*i)
				if flags&0x100 != 0 { // UTF-8: two lengths of one or two bytes
					if data[s]&0x80 != 0 {
						s++
					}
					s++
					n := int(data[s])
					if n&0x80 != 0 {
						n = (n&0x7f)<<8 | int(data[s+1])
						s++
					}
					texts = append(texts, string(data[s+1:s+1+n]))
					continue
				}
				n := u16(s)
				s += 2
				if n&0x8000 != 0 {
					n = (n&0x7fff)<<16 | u16(s)
					s += 2
				}
				units := make([]uint16, n)
				for j := range units {
					units[j] = uint16(u16(s + 2*j))
				}
				texts = append(texts, string(utf16.Decode(units)))
			}
		case 0x0102: // start of an element
			body := at + header
			element := text(u32(body + 4))
			first, each, count := body+u16(body+8), u16(body+10), u16(body+12)
			for i := range count {
				a := first + i*each
				key := element + " " + text(u32(a+4))
				if _, ok := found[key]; ok {
					continue
				}
				if data[a+15] == 0x03 {
					found[key] = text(u32(a + 16))
				} else {
					found[key] = strconv.Itoa(u32(a + 16))
				}
			}
		}
		at += size
	}
	return found, nil
}
