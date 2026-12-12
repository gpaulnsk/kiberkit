// Package mobile exposes a minimal AmneziaWG tunnel to Android.
package mobile

import (
	"errors"

	"github.com/amnezia-vpn/amneziawg-go/v3/conn"
	"github.com/amnezia-vpn/amneziawg-go/v3/device"
	"github.com/amnezia-vpn/amneziawg-go/v3/tun"
)

// Tunnel owns one userspace AmneziaWG device bound to a VpnService TUN fd.
type Tunnel struct {
	device *device.Device
}

// NewTunnel takes ownership of fd, applies the UAPI config and brings the
// device up. The caller must not close fd after this call.
func NewTunnel(fd int, uapiConfig string) (*Tunnel, error) {
	if fd < 0 {
		return nil, errors.New("invalid tun fd")
	}
	if uapiConfig == "" {
		return nil, errors.New("empty uapi config")
	}

	tunDevice, _, err := tun.CreateUnmonitoredTUNFromFD(fd)
	if err != nil {
		return nil, err
	}

	logger := device.NewLogger(device.LogLevelError, "awg: ")
	dev := device.NewDevice(tunDevice, conn.NewDefaultBind(), logger)
	if err := dev.IpcSet(uapiConfig); err != nil {
		dev.Close()
		return nil, err
	}
	if err := dev.Up(); err != nil {
		dev.Close()
		return nil, err
	}

	return &Tunnel{device: dev}, nil
}

// Close stops the device and releases the tun.
func (t *Tunnel) Close() {
	if t != nil && t.device != nil {
		t.device.Close()
	}
}

// Version reports the embedded AmneziaWG build.
func Version() string {
	return "awg-mobile/1"
}
