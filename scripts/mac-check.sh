#!/usr/bin/env bash
set -euo pipefail

echo "=== Docker stack ==="
docker compose -f "$(dirname "$0")/../docker-compose.yml" ps 2>/dev/null || {
  echo "Run from project dir: docker compose up -d"
  exit 1
}

echo
echo "=== Routes (expect utun* for 10.13.13.0/24 and 172.28.200.0/24 when VPN is ON) ==="
netstat -rn | grep -E '10\.13\.13|172\.28\.200' || echo "(no VPN routes — turn on WireGuard tunnel)"

echo
echo "=== DNS over VPN (only works with tunnel ON) ==="
dig @10.13.13.1 whoami.vpn.lan +short +time=2 +tries=1 || echo "DNS via 10.13.13.1 failed"

echo
echo "=== HTTP to service IP (tunnel ON) ==="
curl -fsS --connect-timeout 3 http://172.28.200.10/ 2>/dev/null | head -5 || echo "curl to 172.28.200.10 failed"

echo
echo "Tip: on the Mac that runs Docker, import peer1-local.conf (Endpoint 127.0.0.1), not peer1.conf."