# Screenshots — GL-MT6000 (OpenWrt 21.02-SNAPSHOT)

Real command output from the router, re-laid out for the write-up.

| File | Shows |
|---|---|
| `01-environment.png` | OpenWrt 21.02-SNAPSHOT · kernel 5.4.238 · sing-box 1.9.3 · ciadpi 0.17 |
| `02-processes.png` | running `ciadpi` and `sing-box` with their arguments |
| `03-singbox-config.png` | `wa-tun` TUN inbound + local SOCKS outbound + `ip_cidr` rule |
| `04-table-100.png` | table 100: 23 IPv4 + 2 IPv6 routes → `wa-tun` |
| `05-routing-rules.png` | `iif br-lan lookup 100` / `iif br-iot lookup 100` |
| `06-no-vpn-exit.png` | `ip route get` via WAN + zero WireGuard interfaces |
| `07-dns.png` | `whatsapp.com` → 31.13.69.60 + IPv6 |
| `08-service.png` | `/etc/rc.d` entries: `S99wa-bypass` / `K10wa-bypass` |
| `09-ping.png` | RTT from the router: 56.1 / 88.3 / 96.7 / 98.7 ms |
| `10-meta-geo.png` | Meta edge locations via ipinfo: IT · CH · DE · BE |
