// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

//go:build !noinstaller

package main

import (
	"context"
	"crypto"
	"crypto/aes"
	"crypto/cipher"
	"crypto/hkdf"
	"crypto/rand"
	"crypto/sha256"
	"crypto/sha512"
	"crypto/tls"
	"encoding/binary"
	"encoding/hex"
	"errors"
	"io"
	"net"
	"regexp"
	"strings"
	"time"

	"filippo.io/edwards25519"
)

const sha1Hash = crypto.SHA1

// Wireless pairing of Android 11 and later: a TLS connection, a SPAKE2 exchange in which the
// six-digit code acts as the password, and the public keys encrypted with what comes out of it.

const (
	pairClient  = "adb pair client\x00"
	pairServer  = "adb pair server\x00"
	pairLabel   = "adb-label\x00"
	pairKeyInfo = "adb pairing_auth aes-128-gcm key"
	peerSize    = 8192
)

// The two fixed SPAKE2 points BoringSSL uses on Ed25519.
var (
	spakeM = spakePoint("5ada7e4bf6ddd9adb6626d32131c6b5c51a1e347a3478f53cfcf441b88eed12e")
	spakeN = spakePoint("10e3df0ae37d8e7a99b5fe74b44672103dbddcbd06af680d71329a11693bc778")
)

func spakePoint(text string) *edwards25519.Point {
	b, _ := hex.DecodeString(text)
	p, err := new(edwards25519.Point).SetBytes(b)
	if err != nil {
		panic(err)
	}
	return p
}

type spake struct {
	client   bool
	secret   *edwards25519.Scalar
	password *edwards25519.Scalar
	hash     [64]byte
	message  []byte
}

func newSpake(client bool, password []byte) (*spake, error) {
	s := &spake{client: client, hash: sha512.Sum512(password)}
	random := make([]byte, 64)
	if _, err := rand.Read(random); err != nil {
		return nil, err
	}
	var err error
	if s.secret, err = new(edwards25519.Scalar).SetUniformBytes(random); err != nil {
		return nil, err
	}
	if s.password, err = new(edwards25519.Scalar).SetUniformBytes(s.hash[:]); err != nil {
		return nil, err
	}
	base := new(edwards25519.Point).ScalarBaseMult(s.secret)
	base.MultByCofactor(base)
	s.message = base.Add(base, s.mask(client)).Bytes()
	return s, nil
}

// mask is the password times M (whoever starts) or N. BoringSSL uses a multiple of 8 equivalent to
// the password: here the scalar is divided and the point is multiplied.
func (s *spake) mask(client bool) *edwards25519.Point {
	eight, _ := new(edwards25519.Scalar).SetCanonicalBytes(append([]byte{8}, make([]byte, 31)...))
	scalar := new(edwards25519.Scalar).Multiply(s.password, eight.Invert(eight))
	point := spakeN
	if client {
		point = spakeM
	}
	return new(edwards25519.Point).ScalarMult(scalar, new(edwards25519.Point).MultByCofactor(point))
}

func (s *spake) finish(theirs []byte) ([]byte, error) {
	q, err := new(edwards25519.Point).SetBytes(theirs)
	if err != nil {
		return nil, err
	}
	q.Subtract(q, s.mask(!s.client))
	shared := q.ScalarMult(s.secret, q.MultByCofactor(q))
	first, second := s.message, theirs
	if !s.client {
		first, second = second, first
	}
	h := sha512.New()
	for _, part := range [][]byte{[]byte(pairClient), []byte(pairServer), first, second, shared.Bytes(), s.hash[:]} {
		var size [8]byte
		binary.LittleEndian.PutUint64(size[:], uint64(len(part)))
		h.Write(size[:])
		h.Write(part)
	}
	return h.Sum(nil), nil
}

// pairCipher encrypts and decrypts the two final messages.
func pairCipher(material []byte) (cipher.AEAD, error) {
	key, err := hkdf.Key(sha256.New, material, nil, pairKeyInfo, 16)
	if err != nil {
		return nil, err
	}
	block, err := aes.NewCipher(key)
	if err != nil {
		return nil, err
	}
	return cipher.NewGCM(block)
}

func writePair(w io.Writer, kind byte, data []byte) error {
	b := binary.BigEndian.AppendUint32([]byte{1, kind}, uint32(len(data)))
	_, err := w.Write(append(b, data...))
	return err
}

func readPair(r io.Reader, kind byte) ([]byte, error) {
	var b [6]byte
	if _, err := io.ReadFull(r, b[:]); err != nil {
		return nil, err
	}
	size := binary.BigEndian.Uint32(b[2:])
	if b[0] != 1 || b[1] != kind || size == 0 || size > 2*peerSize {
		return nil, errors.New(tr("unexpected answer", "risposta inattesa"))
	}
	data := make([]byte, size)
	_, err := io.ReadFull(r, data)
	return data, err
}

// exchange does the pairing over an already open TLS connection and returns what the other says
// about itself.
func exchange(conn *tls.Conn, client bool, code string, mine []byte) ([]byte, error) {
	state := conn.ConnectionState()
	material, err := state.ExportKeyingMaterial(pairLabel, nil, 64)
	if err != nil {
		return nil, err
	}
	s, err := newSpake(client, append([]byte(code), material...))
	if err != nil {
		return nil, err
	}
	if err := writePair(conn, 0, s.message); err != nil {
		return nil, err
	}
	theirs, err := readPair(conn, 0)
	if err != nil {
		return nil, err
	}
	secret, err := s.finish(theirs)
	if err != nil {
		return nil, err
	}
	aead, err := pairCipher(secret)
	if err != nil {
		return nil, err
	}
	// Each side counts its own messages from zero, and here there is only one each.
	nonce := make([]byte, 12)
	info := make([]byte, peerSize)
	copy(info, mine)
	if err := writePair(conn, 1, aead.Seal(nil, nonce, info, nil)); err != nil {
		return nil, err
	}
	sealed, err := readPair(conn, 1)
	if err != nil {
		return nil, err
	}
	return aead.Open(nil, nonce, sealed, nil)
}

var sixDigits = regexp.MustCompile(`^\d{6}$`)

func adbPair(ctx context.Context, address, code string, key *adbKey) error {
	code = strings.ReplaceAll(code, " ", "")
	if !sixDigits.MatchString(code) {
		return &problem{"code", tr("The code has six digits", "Il codice ha sei cifre")}
	}
	d := net.Dialer{Timeout: 5 * time.Second}
	raw, err := d.DialContext(ctx, "tcp4", address)
	if err != nil {
		return &problem{"unreachable", tr("The TV does not answer: is the box with the code still open?", "La TV non risponde: il riquadro con il codice è ancora aperto?")}
	}
	defer raw.Close()
	defer context.AfterFunc(ctx, func() { raw.Close() })()
	_ = raw.SetDeadline(time.Now().Add(20 * time.Second))
	conn := tls.Client(raw, key.tls())
	if err := conn.HandshakeContext(ctx); err != nil {
		return &problem{"unreachable", tr("The TV does not accept the pairing: close the box with the code, open it again and try again", "La TV non accetta l'abbinamento: chiudi il riquadro con il codice, riaprilo e riprova")}
	}
	// 0 = public key.
	if _, err := exchange(conn, true, code, append([]byte{0}, key.public()...)); err != nil {
		return &problem{"code", tr("The code is not right: check the one on the TV now and try again", "Il codice non va: controlla quello che c'è adesso sulla TV e riprova")}
	}
	return nil
}
