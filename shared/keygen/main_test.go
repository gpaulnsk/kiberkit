package main

import (
	"encoding/base64"
	"os"
	"path/filepath"
	"testing"
)

func TestKeypairRoundTrip(t *testing.T) {
	priv, err := newPrivateKey()
	if err != nil {
		t.Fatal(err)
	}
	pub, err := publicFromPrivate(priv[:])
	if err != nil {
		t.Fatal(err)
	}
	dir := t.TempDir()
	privPath := filepath.Join(dir, "private.key")
	pubPath := filepath.Join(dir, "public.key")
	if err := writeBase64(privPath, priv[:]); err != nil {
		t.Fatal(err)
	}
	if err := writeBase64(pubPath, pub); err != nil {
		t.Fatal(err)
	}
	gotPriv, err := readBase64(privPath)
	if err != nil {
		t.Fatal(err)
	}
	gotPub, err := readBase64(pubPath)
	if err != nil {
		t.Fatal(err)
	}
	if base64.StdEncoding.EncodeToString(gotPriv) != base64.StdEncoding.EncodeToString(priv[:]) {
		t.Fatal("private key changed")
	}
	derived, err := publicFromPrivate(gotPriv)
	if err != nil {
		t.Fatal(err)
	}
	if base64.StdEncoding.EncodeToString(derived) != base64.StdEncoding.EncodeToString(gotPub) {
		t.Fatal("public key mismatch")
	}
}

func TestPublicFromPrivateRejectsBadLength(t *testing.T) {
	if _, err := publicFromPrivate([]byte{1, 2, 3}); err == nil {
		t.Fatal("expected error for short key")
	}
}

func TestReadBase64RejectsGarbage(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "bad.key")
	if err := os.WriteFile(path, []byte("not-a-key"), 0600); err != nil {
		t.Fatal(err)
	}
	if _, err := readBase64(path); err == nil {
		t.Fatal("expected error for invalid base64")
	}
}
