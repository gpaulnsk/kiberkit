package main

import (
	"crypto/ecdh"
	"crypto/rand"
	"encoding/base64"
	"errors"
	"flag"
	"fmt"
	"os"
	"strings"
)

const keySize = 32

func usage() {
	fmt.Fprintln(os.Stderr, "usage:")
	fmt.Fprintln(os.Stderr, "  kk-keygen generate --private <path> [--public <path>]")
	fmt.Fprintln(os.Stderr, "  kk-keygen pubkey --private <path>")
	fmt.Fprintln(os.Stderr, "  kk-keygen check --private <path> --public <path>")
}

func newPrivateKey() ([keySize]byte, error) {
	var raw [keySize]byte
	if _, err := rand.Read(raw[:]); err != nil {
		return raw, err
	}
	key, err := ecdh.X25519().NewPrivateKey(raw[:])
	if err != nil {
		return raw, err
	}
	copy(raw[:], key.Bytes())
	return raw, nil
}

func publicFromPrivate(raw []byte) ([]byte, error) {
	if len(raw) != keySize {
		return nil, fmt.Errorf("private key must be %d bytes, got %d", keySize, len(raw))
	}
	key, err := ecdh.X25519().NewPrivateKey(raw)
	if err != nil {
		return nil, err
	}
	return key.PublicKey().Bytes(), nil
}

func readBase64(path string) ([]byte, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	text := strings.TrimSpace(string(data))
	raw, err := base64.StdEncoding.DecodeString(text)
	if err != nil {
		return nil, fmt.Errorf("invalid base64 in %s: %w", path, err)
	}
	return raw, nil
}

func writeBase64(path string, raw []byte) error {
	if err := os.WriteFile(path, []byte(base64.StdEncoding.EncodeToString(raw)+"\n"), 0600); err != nil {
		return err
	}
	return nil
}

func cmdGenerate(args []string) error {
	fs := flag.NewFlagSet("generate", flag.ContinueOnError)
	privatePath := fs.String("private", "", "path to write private key")
	publicPath := fs.String("public", "", "optional path to write public key")
	if err := fs.Parse(args); err != nil {
		return err
	}
	if *privatePath == "" {
		return errors.New("--private is required")
	}
	priv, err := newPrivateKey()
	if err != nil {
		return err
	}
	pub, err := publicFromPrivate(priv[:])
	if err != nil {
		return err
	}
	if err := writeBase64(*privatePath, priv[:]); err != nil {
		return err
	}
	if *publicPath != "" {
		if err := writeBase64(*publicPath, pub); err != nil {
			return err
		}
	}
	fmt.Println("public_key=" + base64.StdEncoding.EncodeToString(pub))
	return nil
}

func cmdPubkey(args []string) error {
	fs := flag.NewFlagSet("pubkey", flag.ContinueOnError)
	privatePath := fs.String("private", "", "path to private key")
	if err := fs.Parse(args); err != nil {
		return err
	}
	if *privatePath == "" {
		return errors.New("--private is required")
	}
	priv, err := readBase64(*privatePath)
	if err != nil {
		return err
	}
	pub, err := publicFromPrivate(priv)
	if err != nil {
		return err
	}
	fmt.Println(base64.StdEncoding.EncodeToString(pub))
	return nil
}

func cmdCheck(args []string) error {
	fs := flag.NewFlagSet("check", flag.ContinueOnError)
	privatePath := fs.String("private", "", "path to private key")
	publicPath := fs.String("public", "", "path to public key")
	if err := fs.Parse(args); err != nil {
		return err
	}
	if *privatePath == "" || *publicPath == "" {
		return errors.New("--private and --public are required")
	}
	priv, err := readBase64(*privatePath)
	if err != nil {
		return err
	}
	want, err := readBase64(*publicPath)
	if err != nil {
		return err
	}
	got, err := publicFromPrivate(priv)
	if err != nil {
		return err
	}
	if len(want) != len(got) {
		return errors.New("public key length mismatch")
	}
	for i := range want {
		if want[i] != got[i] {
			return errors.New("public key does not match private key")
		}
	}
	fmt.Println("keypair=ok")
	return nil
}

func main() {
	if len(os.Args) < 2 {
		usage()
		os.Exit(2)
	}
	var err error
	switch os.Args[1] {
	case "generate":
		err = cmdGenerate(os.Args[2:])
	case "pubkey":
		err = cmdPubkey(os.Args[2:])
	case "check":
		err = cmdCheck(os.Args[2:])
	default:
		usage()
		os.Exit(2)
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, "error:", err)
		os.Exit(1)
	}
}
