# WireGuard + local DNS zone (Docker)

Private VPN with **CoreDNS** serving **`vpn.lan`** so you can open Docker services by name when connected (e.g. `http://whoami.vpn.lan`).

**New to the networking?** Read **[docs/NETWORKING.md](docs/NETWORKING.md)** — plain-English explanation of IPs, tunnels, DNS, and routing.

## What runs

| Service | Role |
|---------|------|
| `wireguard` | VPN server (`10.13.13.0/24`), UDP `51820` |
| `dns` (CoreDNS) | Same network stack as WireGuard; clients use **`10.13.13.1`** as DNS |
| `whoami` | Demo app at `172.28.200.10` → `whoami.vpn.lan` |
| `wg-test-client` | Optional automated test (`--profile test`) |

Lab keys live under `wireguard-server/config/` and `test/payload/`. Rotate before real use (`scripts/regenerate-keys.sh`).

## Quick start

```bash
cp .env.example .env   # if needed
docker compose up -d
```

### Automated test

```bash
docker compose --profile test run --rm wg-test-client
```

### Mac that runs Docker

```bash
open -a WireGuard "wireguard-server/config/peer1/peer1-local.conf"
# toggle tunnel ON, then:
./scripts/mac-check.sh
curl -s http://whoami.vpn.lan
```

Use **`peer1-local.conf`** (`Endpoint = 127.0.0.1:51820`), not `peer1.conf`.

### Phone / other device on same Wi‑Fi

```bash
open -a WireGuard "wireguard-server/config/peer1/peer1.conf"
```

Endpoint is **`192.168.1.40:51820`** (see `.env` `SERVERURL`).

## Custom domain / zone

1. Edit `coredns/Corefile` and `coredns/zones/vpn.lan.db` (or copy and rename the zone).
2. Add `A` records pointing at `172.28.200.x` on `vpnet`.
3. `docker compose restart dns`

Keep those names **out of public DNS** if you only want them on VPN.

## More clients

```bash
./scripts/add-peer.sh myphone 5
docker compose restart wireguard
```

Import `wireguard-server/config/myphone/myphone.conf`.

## Adding services

See [docs/NETWORKING.md §10](docs/NETWORKING.md#10-adding-a-new-app).

## Notes

- Docker Desktop: published `51820/udp` on the host; Mac clients should use `peer1-local.conf`.
- Do not use **`.home`** for the zone on macOS — use **`vpn.lan`** or your own suffix.
- `test/payload/keys.env` is documentation only; do not use lab keys in production.# wireguard-local-zone
# wireguard-local-zone
