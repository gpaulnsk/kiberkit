#!/bin/sh
# Kiberkit AmneziaWG server via userspace amneziawg-go daemon (no kernel module).
# Runs inside the amnezia-wg container (host network, NET_ADMIN, /dev/net/tun);
# /opt/amnezia is bind-mounted so this script and wg0.conf live on the host.
LOG=/opt/amnezia/start.log
exec > "$LOG" 2>&1
echo "=== start $(date) ==="

IFACE=wg0
ADDR=10.8.2.2/24
PORT=51821
SUBNET=10.8.2.0/24
EXT_IF=${KK_EXT_IF:-$(ip -4 route show default 2>/dev/null | awk '{print $5; exit}')}
if [ -z "$EXT_IF" ]; then
  EXT_IF=eth0
fi
echo "EXT_IF=$EXT_IF"

AWGGO=$(find /usr -name '*wg-go*' -type f 2>/dev/null | head -1)
echo "AWGGO=$AWGGO"
if [ -z "$AWGGO" ]; then
  echo "FATAL: amnezia-wg-go binary not found"
  exit 1
fi

# Free kernel wireguard so the daemon runs in userspace mode
rmmod wireguard 2>/dev/null || true

# Tun device
ip tuntap add dev "$IFACE" mode tun 2>/dev/null || true

# Start userspace daemon (forks to background)
"$AWGGO" "$IFACE"
sleep 3

# Configure (obfuscation + peers) via awg -> userspace daemon socket
awg setconf "$IFACE" /opt/amnezia/wg0.conf
echo "setconf exit=$?"

ip addr flush dev "$IFACE"
ip addr add "$ADDR" dev "$IFACE"
ip link set dev "$IFACE" up
ip link set dev "$IFACE" mtu 1280

if [ "$(cat /proc/sys/net/ipv4/ip_forward 2>/dev/null)" != "1" ]; then
  sysctl -w net.ipv4.ip_forward=1 >/dev/null 2>&1 || true
fi
iptables -t nat -C POSTROUTING -s "$SUBNET" -o "$EXT_IF" -j MASQUERADE 2>/dev/null \
  || iptables -t nat -A POSTROUTING -s "$SUBNET" -o "$EXT_IF" -j MASQUERADE
iptables -C INPUT -p udp --dport "$PORT" -j ACCEPT 2>/dev/null \
  || iptables -A INPUT -p udp --dport "$PORT" -j ACCEPT

# Docker sets FORWARD policy to DROP. Handshake uses INPUT (works),
# but tunnel data must be forwarded wg0 -> eth. Allow VPN subnet.
iptables -C FORWARD -s "$SUBNET" -j ACCEPT 2>/dev/null \
  || iptables -I FORWARD -s "$SUBNET" -j ACCEPT
iptables -C FORWARD -d "$SUBNET" -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT 2>/dev/null \
  || iptables -I FORWARD -d "$SUBNET" -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT

echo "[start.sh] AmneziaWG up on $IFACE ($ADDR), udp/$PORT"
awg show "$IFACE"
tail -f /dev/null
