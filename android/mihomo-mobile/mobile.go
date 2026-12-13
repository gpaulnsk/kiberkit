// Package mobile exposes mihomo's TUN engine to Android VpnService.
package mobile

import (
	"errors"

	"github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/hub/executor"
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

	cfg, err := executor.ParseWithBytes([]byte(configYaml))
	if err != nil {
		return err
	}

	executor.ApplyConfig(cfg, true)
	return nil
}

// Stop shuts mihomo down and closes its listeners.
func Stop() {
	executor.Shutdown()
}

// Version reports the embedded engine.
func Version() string {
	return "mihomo-mobile/2"
}
