// Package mobile exposes mihomo's TUN engine to Android VpnService.
package mobile

import (
	"errors"
	"io"

	mihomoAdapter "github.com/metacubex/mihomo/adapter"
	"github.com/metacubex/mihomo/adapter/outbound"
	"github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/hub/executor"
	"github.com/metacubex/mihomo/tunnel"
)

// StartTun applies the mihomo config; tun.file-descriptor must point at the
// VpnService fd. mihomo owns the fd after this call. homeDir is the app
// files directory used for rule-provider caches.
func StartTun(fd int, configYaml string, homeDir string) error {
	if fd <= 0 {
		return errors.New("invalid tun fd")
	}
	if configYaml == "" {
		return errors.New("empty mihomo config")
	}
	if homeDir != "" {
		constant.SetHomeDir(homeDir)
	}

	// A previous config must not leave WireGuard/MASQUE workers behind: a
	// leaked WireGuard device with the same key keeps re-handshaking and
	// breaks the new tunnel.
	closeProxies()

	cfg, err := executor.ParseWithBytes([]byte(configYaml))
	if err != nil {
		return err
	}

	executor.ApplyConfig(cfg, true)
	return nil
}

// Stop shuts mihomo down, closes its listeners and stops outbound workers.
func Stop() {
	executor.Shutdown()
	closeProxies()
}

// Rebind recreates WireGuard outer UDP sockets on the current default network
// and sends a keepalive for a fresh session. mihomo does not rebind WireGuard
// outbounds on interface changes by itself; without this the tunnel stays
// pinned to the old interface/NAT mapping after a network switch or sleep.
func Rebind() {
	for _, proxy := range tunnel.Proxies() {
		wrapped, ok := proxy.(*mihomoAdapter.Proxy)
		if !ok {
			continue
		}
		if wg, ok := wrapped.Adapter().(*outbound.WireGuard); ok {
			wg.Rebind()
		}
	}
}

func closeProxies() {
	for _, proxy := range tunnel.Proxies() {
		if closer, ok := proxy.(io.Closer); ok {
			_ = closer.Close()
		}
	}
	tunnel.UpdateProxies(nil, nil)
}

// Version reports the embedded engine.
func Version() string {
	return "mihomo-mobile/3"
}
