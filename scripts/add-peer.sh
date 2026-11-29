#!/usr/bin/env bash
# Add a WireGuard client peer and write its .conf for import on Mac/iOS/etc.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WG_CONF="$ROOT/wireguard-server/config/wg_confs/wg0.conf"
ENV_FILE="$ROOT/.env"

NAME="${1:-}"
OCTET="${2:-}"

if [[ -z "$NAME" || -z "$OCTET" ]]; then
  echo "Usage: $0 <peer-name> <vpn-last-octet>"
  echo "Example: $0 mac 2    # 10.13.13.2 (peer1 already uses 2 — use 4, 5, … for new devices)"
  exit 1
fi

if [[ ! -f "$WG_CONF" ]]; then
  echo "Missing $WG_CONF — start the stack once so linuxserver creates wg_confs/"
  exit 1
fi

# shellcheck source=/dev/null
[[ -f "$ENV_FILE" ]] && source "$ENV_FILE"
ENDPOINT_HOST="${SERVERURL:-192.168.1.40}"
ENDPOINT_PORT="${SERVERPORT:-51820}"

SERVER_PUB="$(grep -m1 '^PrivateKey' "$WG_CONF" | awk '{print $3}' | wg pubkey)"
CLIENT_PRIV="$(wg genkey)"
CLIENT_PUB="$(echo "$CLIENT_PRIV" | wg pubkey)"
VPN_IP="10.13.13.${OCTET}"

if grep -q "AllowedIPs = ${VPN_IP}/32" "$WG_CONF"; then
  echo "Error: ${VPN_IP}/32 is already assigned in $WG_CONF"
  exit 1
fi

PEER_DIR="$ROOT/wireguard-server/config/${NAME}"
CONF="$PEER_DIR/${NAME}.conf"
mkdir -p "$PEER_DIR"

cat >>"$WG_CONF" <<EOF

# $NAME — added $(date +%Y-%m-%d)
[Peer]
PublicKey = ${CLIENT_PUB}
AllowedIPs = ${VPN_IP}/32
EOF

cat >"$CONF" <<EOF
[Interface]
PrivateKey = ${CLIENT_PRIV}
Address = ${VPN_IP}/32
DNS = 10.13.13.1

[Peer]
PublicKey = ${SERVER_PUB}
Endpoint = ${ENDPOINT_HOST}:${ENDPOINT_PORT}
AllowedIPs = 10.13.13.0/24, 172.28.200.0/24
EOF

chmod 600 "$CONF"

echo "Wrote: $CONF"
echo "Restart WireGuard server: docker compose -f $ROOT/docker-compose.yml restart wireguard"
echo "Import on Mac: open -a WireGuard \"$CONF\"   (or WireGuard → Import tunnel(s) from file)"