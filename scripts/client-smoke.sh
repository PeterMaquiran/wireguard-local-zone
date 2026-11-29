#!/bin/sh
set -eu

apk add --no-cache wireguard-tools bind-tools curl iproute2 >/dev/null

wg_up_manual() {
  PRIV=$(grep -m1 '^PrivateKey' /etc/wireguard/wg0.conf | cut -d= -f2- | tr -d ' ')
  PUB=$(grep -m1 '^PublicKey' /etc/wireguard/wg0.conf | cut -d= -f2- | tr -d ' ')
  ADDR=$(grep -m1 '^Address' /etc/wireguard/wg0.conf | cut -d= -f2- | tr -d ' ')
  AIPS=$(grep -m1 '^AllowedIPs' /etc/wireguard/wg0.conf | cut -d= -f2- | tr -d ' ')
  # Docker Desktop: published UDP often works when container-to-container WG UDP does not.
  EP="${WG_ENDPOINT:-host.docker.internal:51820}"

  ip link add dev wg0 type wireguard
  wg set wg0 private-key <(printf '%s' "$PRIV") \
    peer "$PUB" endpoint "$EP" allowed-ips "$AIPS" persistent-keepalive 25
  ip -4 address add "$ADDR" dev wg0
  ip link set mtu 1420 up dev wg0

  OLDIFS=$IFS
  IFS=',
'
  for cidr in $AIPS; do
    IFS=$OLDIFS
    ip route replace "$cidr" dev wg0
  done
  IFS=$OLDIFS
}

wg_down_manual() {
  ip link del dev wg0 2>/dev/null || true
}

echo "==> Bringing up wg0 (test client, endpoint ${WG_ENDPOINT:-host.docker.internal:51820})..."
wg_up_manual

cleanup() { wg_down_manual; }
trap cleanup EXIT

sleep 3

echo "==> WireGuard interface:"
wg show

WHOAMI_IP=$(dig @10.13.13.1 whoami.vpn.lan +short | tail -1)
test -n "$WHOAMI_IP"
echo "==> DNS whoami.vpn.lan => $WHOAMI_IP"

echo "==> HTTP over tunnel"
curl -fsS --connect-timeout 8 "http://${WHOAMI_IP}:80/" && echo

echo "==> Smoke test finished OK"