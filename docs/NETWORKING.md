# How this VPN + DNS setup works (plain English)

This document explains the **ideas behind the project**, not every Docker detail. After reading it, you should know *why* each IP, config line, and container exists.

---

## 1. What you are trying to do

You run apps in Docker on your Mac. You want to reach them **by name** (for example `whoami.vpn.lan`) **only when you are on the VPN**, not from the whole internet.

That needs two things working together:

1. **WireGuard** — a private encrypted “pipe” between your phone/Mac and the machine running Docker.
2. **A private DNS zone** — a small phone book that says “`whoami.vpn.lan` → this internal IP”, visible **only** to people using that DNS server (on the VPN).

Public DNS (Google, your ISP) never needs to know about `whoami.vpn.lan`.

---

## 2. Three different “networks” (do not mix them up)

Your setup uses **three separate IP ranges**. Each has a different job.

| Name | IP range | What it is |
|------|----------|------------|
| **Home LAN** | e.g. `192.168.1.x` | Normal Wi‑Fi at home. Your Mac is `192.168.1.40`. |
| **VPN (WireGuard)** | `10.13.13.x` | Virtual addresses **inside** the encrypted tunnel only. |
| **Docker services** | `172.28.200.x` | Addresses of containers on the “services” bridge (`vpnet`). |

Think of it like floors in a building:

- **LAN** — the street address (how devices find your Mac on Wi‑Fi).
- **VPN** — a private corridor only ticket-holders can enter (WireGuard tunnel).
- **Docker** — rooms behind the server where apps live (`whoami`, future apps).

Your laptop on the VPN gets address **`10.13.13.2`**. The VPN server is **`10.13.13.1`**. The demo app is **`172.28.200.10`** on Docker’s network—not on your Wi‑Fi directly.

---

## 3. WireGuard in simple terms

### What it does

WireGuard creates a **virtual network interface** (on Mac you see something like `utun4`). Packets you send to certain IP ranges are **encrypted**, sent over the internet (or LAN) to the **server**, decrypted there, and forwarded if needed.

No WireGuard app running or tunnel off → your Mac does **not** treat `10.13.13.x` or `172.28.200.x` as “go through the tunnel”. That is why `dig @10.13.13.1` fails when the tunnel is off: your Mac sends that traffic to the normal router instead.

### Keys (who trusts whom)

Each side has a **private key** (secret) and **public key** (shareable).

- The **server** config (`wg_confs/wg0.conf`) lists each client’s **public key** and which VPN IP that client may use.
- Each **client** config (`peer1.conf`) has its own private key and the server’s public key.

If keys do not match, the tunnel will not work.

### Main lines in your client config

```ini
[Interface]
Address = 10.13.13.2/32    # Your address on the VPN
DNS = 10.13.13.1           # Use VPN server as DNS while tunnel is on

[Peer]
PublicKey = ...            # The server's public key
Endpoint = ...:51820       # Where to knock to reach the server (UDP port)
AllowedIPs = 10.13.13.0/24, 172.28.200.0/24
PersistentKeepalive = 25   # Keeps NAT/firewalls from dropping idle tunnels
```

**Address** — your identity on the virtual VPN network.

**Endpoint** — real-world address where the server listens:

- **`127.0.0.1:51820`** — same Mac that runs Docker (`peer1-local.conf`). Traffic goes to Docker’s published port on localhost.
- **`192.168.1.40:51820`** — other devices on home Wi‑Fi (`peer1.conf`). They send UDP to your Mac’s LAN IP.

**AllowedIPs** — the routing rule: “send these IP ranges **through the tunnel**”.

- `10.13.13.0/24` — VPN itself (includes DNS at `.1`).
- `172.28.200.0/24` — Docker app network so you can open `http://172.28.200.10` or names that resolve to those IPs.

This is **split tunneling**: only those ranges use the VPN; normal browsing can still use your regular internet (unless you add `0.0.0.0/0`).

**DNS** — tells the WireGuard app to use `10.13.13.1` for DNS while connected so names like `whoami.vpn.lan` are looked up on **your** CoreDNS, not the public internet.

---

## 4. What happens when you open `http://whoami.vpn.lan`

Step by step (tunnel **on**):

```mermaid
sequenceDiagram
    participant Mac as Your Mac (10.13.13.2)
    participant WG as WireGuard server (10.13.13.1)
    participant DNS as CoreDNS (port 53)
    participant App as whoami (172.28.200.10)

    Mac->>WG: Encrypted: DNS query whoami.vpn.lan
    WG->>DNS: Query on 10.13.13.1:53
    DNS-->>WG: Answer: 172.28.200.10
    WG-->>Mac: Encrypted DNS reply
    Mac->>WG: Encrypted: HTTP to 172.28.200.10
    WG->>App: Forward to Docker network
    App-->>WG: HTTP response
    WG-->>Mac: Encrypted reply
```

1. Your browser asks for `whoami.vpn.lan`.
2. The system sends DNS to **10.13.13.1** (because of `DNS =` in the tunnel config).
3. That query goes **inside the tunnel** to the WireGuard container.
4. **CoreDNS** answers: `whoami.vpn.lan` → `172.28.200.10`.
5. Your browser connects to `172.28.200.10`. Because that IP is in **AllowedIPs**, traffic again goes through the tunnel.
6. The WireGuard container **forwards** traffic onto the Docker bridge `vpnet` where `whoami` lives.
7. The response travels back the same path.

If any step is wrong (tunnel off, wrong Endpoint, DNS not `10.13.13.1`, missing route to `172.28.200.0/24`), the name or the page will fail.

---

## 5. Docker layout in this project

```mermaid
flowchart TB
    subgraph lan [Your home LAN]
        Phone[Phone / other laptop]
        Mac[Mac host 192.168.1.40]
    end

    subgraph docker [Docker on Mac]
        subgraph vpnet [Network vpnet 172.28.200.0/24]
            WG[wireguard 172.28.200.2]
            Who[whoami 172.28.200.10]
        end
        DNS[CoreDNS shares wireguard network namespace]
        WG -.- DNS
    end

    Mac -->|UDP 51820 published| WG
    Phone -->|UDP to 192.168.1.40:51820| WG
    Mac -->|peer1-local 127.0.0.1| WG
```

### `wireguard` container

- Runs the VPN server (`10.13.13.1` on interface `wg0`).
- Connected to **vpnet** (`172.28.200.2`) so it can forward traffic to apps.
- Also on **clientnet** (`192.168.250.2`) for automated tests only.
- Publishes **UDP 51820** to the Mac host (`0.0.0.0:51820`).

### `dns` (CoreDNS)

Uses `network_mode: service:wireguard`. That means CoreDNS does **not** get its own container IP on Docker—it shares the **same network stack** as the WireGuard container. So when you ask for DNS at **10.13.13.1**, you are talking to CoreDNS in that shared stack. That is intentional: VPN clients only need to remember one address for both “VPN gateway” and “DNS”.

### `whoami` container

- Only on **vpnet**, fixed IP **172.28.200.10**.
- Not exposed on your LAN directly; reachable over VPN paths and forwarding.

### `wg-test-client` (optional, `profile: test`)

Simulates a VPN client in Alpine. It uses a **separate** Docker network so test routes do not collide with real ones. On Docker Desktop, tests often use `host.docker.internal:51820` to reach the published UDP port.

---

## 6. Private DNS zone (`vpn.lan`)

### Zone file

File: `coredns/zones/vpn.lan.db`

It is a small list:

- `whoami.vpn.lan` → `172.28.200.10`
- `api.vpn.lan` → same IP (example alias)

### Why `vpn.lan` and not `vpn.home`

On macOS, names ending in **`.home`** clash with Apple’s local-network behaviour. **`vpn.lan`** avoids that. You can use another suffix you control (e.g. `internal.myname.net`) as long as CoreDNS is authoritative for it and clients use `10.13.13.1` as DNS.

### “Split DNS”

- **Public DNS** — does not know `whoami.vpn.lan`.
- **VPN DNS (CoreDNS)** — knows it.

So the name only resolves when you are on the VPN and using `DNS = 10.13.13.1`. That is how you keep services “invisible” from the open internet without hiding the whole machine.

### Forwarding other queries

In `coredns/Corefile`, queries **outside** `vpn.lan` are **forwarded** to `1.1.1.1` / `8.8.8.8` so normal sites still work when your client sends all DNS through the tunnel’s DNS setting (depending on the WireGuard app’s behaviour).

---

## 7. Routing and forwarding (why `AllowedIPs` matters)

The WireGuard **server** turns on IP forwarding and `iptables` rules (see `PostUp` in `wg0.conf`):

- Allow traffic to pass **from** `wg0` **to** Ethernet/Docker interfaces.
- **NAT (masquerade)** so return traffic from Docker apps can find its way back to the VPN client.

Your **client** must list `172.28.200.0/24` in **AllowedIPs**. Without that, after DNS resolves `172.28.200.10`, your Mac would try to reach that IP via normal Wi‑Fi—but that subnet only exists inside Docker behind the server, so the connection would fail.

---

## 8. Mac vs other devices

| Device | Config file | Endpoint | Why |
|--------|-------------|----------|-----|
| **This Mac** (runs Docker) | `peer1-local.conf` | `127.0.0.1:51820` | Avoids “hairpin”: sending to your own LAN IP from the same machine is unreliable. |
| **Phone / other laptop on Wi‑Fi** | `peer1.conf` | `192.168.1.40:51820` | They reach your Mac’s real LAN address. |
| **Away from home** | Update Endpoint | Your public IP or DDNS | Port-forward UDP 51820 on the router to this Mac. |

Always **re-import** the file in the WireGuard app after changes.

Check with:

```bash
./scripts/mac-check.sh
```

With tunnel **on**, you should see routes for `10.13.13.x` and `172.28.200.x` on a `utun` interface.

---

## 9. Files you touch most often

| File | Purpose |
|------|---------|
| `docker-compose.yml` | Defines containers and networks |
| `wireguard-server/config/wg_confs/wg0.conf` | VPN server: private key, listen port, **list of clients** |
| `wireguard-server/config/peer1/peer1-local.conf` | Import on the Mac that hosts Docker |
| `wireguard-server/config/peer1/peer1.conf` | Import on other LAN devices |
| `coredns/Corefile` + `coredns/zones/vpn.lan.db` | Private DNS names |
| `.env` | `SERVERURL` (LAN IP for new peers), `SERVERPORT`, zone name |
| `scripts/add-peer.sh` | Generate another client device |
| `scripts/mac-check.sh` | Quick routing/DNS/HTTP checks |

---

## 10. Adding a new app

1. In `docker-compose.yml`, attach the service to **vpnet** with a fixed IP, e.g. `172.28.200.20`.
2. In `vpn.lan.db`, add: `myapp IN A 172.28.200.20`
3. `docker compose up -d` and `docker compose restart dns`.
4. Over VPN: `http://myapp.vpn.lan` (if you map port 80/443 on that container).

Every client config must still include `172.28.200.0/24` in **AllowedIPs** (already there for `peer1`).

---

## 11. Adding another phone or laptop

```bash
./scripts/add-peer.sh ipad 5    # uses VPN IP 10.13.13.5 — pick an unused last number
docker compose restart wireguard
```

Import the new `.conf` from `wireguard-server/config/ipad/`. Set **Endpoint** to LAN or public IP as in section 8.

Do **not** reuse the same client private key on two devices.

---

## 12. Troubleshooting checklist

| Symptom | Likely cause |
|---------|----------------|
| Nothing works | Tunnel off, or Docker not running (`docker compose up -d`) |
| `dig @10.13.13.1` times out | Tunnel off, or wrong Endpoint; on host Mac use `peer1-local.conf` |
| Handshake works, no HTTP | Missing `172.28.200.0/24` in AllowedIPs, or DNS resolves but route wrong |
| Name does not resolve | Wrong DNS server (not 10.13.13.1); still using `.home` instead of `vpn.lan` |
| Works on phone, not on host Mac | Host should use `127.0.0.1`, not `192.168.1.40` |
| IP changed after DHCP | Update `Endpoint` and `.env` `SERVERURL` |

On the server (with tunnel active from a client):

```bash
docker exec wireguard wg show
```

You should see **latest handshake** and growing **transfer** for your peer’s public key.

---

## 13. Security basics (lab vs real use)

- Keys in this repo are for **testing**. Run `./scripts/regenerate-keys.sh` and restart before trusting the setup long term.
- VPN gives access to **`172.28.200.0/24`**; protect who has a client config.
- Exposing UDP 51820 to the internet requires keeping WireGuard updated and using strong unique keys per device.

---

## 14. One-paragraph summary

Your Mac runs a **WireGuard server** in Docker and a **private DNS** on the same address **`10.13.13.1`**. Clients connect with a **.conf** file, get a VPN IP like **`10.13.13.2`**, and send traffic for **`10.13.13.0/24`** and **`172.28.200.0/24`** through the tunnel. DNS answers for **`*.vpn.lan`** point at Docker containers on **`172.28.200.x`**. The server forwards and NATs between the tunnel and Docker. Names stay off public DNS; only VPN users with the right config and DNS setting see them.

For operational commands, see the main [README](../README.md).