# Architecture

[العربية](architecture.ar.md) · English

This document explains what each piece does, why it is placed where it is, and what was measured on the reference router (GL.iNet GL-MT6000).

## Goal and non-goals

**Goal** — on an ISP that drops the media path of WhatsApp calls (UDP), let the calls work on an OpenWrt network *without* wrapping the whole network in a VPN.

**Non-goals** — privacy, anonymity, changing your egress IP, unblocking arbitrary services, or bypassing ISP filtering for non-WhatsApp traffic.

## Components

| Piece | Where it lives | Job |
|---|---|---|
| `ip rule iif <bridge> lookup 100` | kernel, IPv4 + IPv6 | Packets arriving from LAN bridges consult table 100 first. `iif`-scoped so router-originated traffic is untouched. |
| Table 100 | kernel routing table | 23 IPv4 + 2 IPv6 Meta prefixes (`dev wa-tun`). No default route — non-matching packets fall through to `main`. |
| `wa-tun` | kernel TUN device, created by sing-box | Virtual interface that carries **only** Meta-bound packets. `172.19.0.1/30` · `fdfe:dcba:9876::1/126` · MTU 1500 · `auto_route: false` · `stack: system`. |
| `sing-box` | process (procd instance `wa-tun`) | Reads packets from `wa-tun`; route rule `ip_cidr → ciadpi`; `final: direct`. No real "proxy" logic — it just hands the flow to the local SOCKS proxy and closes the loop. |
| `ciadpi` (ByeDPI) | process (procd instance `ciadpi`), listens on `127.0.0.1:1080` | Listens as a SOCKS5 server, applies the DPI-desync strategy on the first packets, and opens the real connection from the router to the destination. |
| `wa-bypass-run.sh` | `/root` | Starts `sing-box`, waits for `wa-tun`, fills table 100, adds the `ip rule`s, then waits on sing-box. |
| `/etc/init.d/wa-bypass` | procd service | Two instances: `ciadpi` and `wa-tun` (the run script). `respawn` is enabled for both. |
| watchdog | `/root/wa-watchdog.sh` (cron, every minute) | Works around the known ByeDPI connection leak. |
| daily reset | `/root/wa-daily-reset.sh` (cron, 04:00) | Clean slate once a day. |

## Packet walk

```
phone (br-lan) ──▶ prerouting ──▶ ip rule: iif br-lan lookup 100
                                     │
                     dst ∈ Meta CIDRs ──▶ dev wa-tun ──▶ sing-box (TUN inbound)
                     │                                      │  route rule: ip_cidr → ciadpi
                     │                                      ▼
                     │                               SOCKS5 127.0.0.1:1080
                     │                                      ▼
                     │                                  ciadpi: desync first packets
                     │                                      ▼
                     │                            socket → WAN (eth1) → destination
                     │
                     └── dst not in table 100 ──▶ main table ──▶ WAN (eth1) — unchanged
```

## Why the table is scoped with `iif`

A policy route that points at a TUN device must **not** catch the router's own traffic, or `ciadpi`'s outbound sockets would be routed back into `wa-tun` and loop (this was observed: the tunnel counters exploded, the fd pool filled in seconds).

Guard: `ip rule add iif br-lan lookup 100 pref 1000`. Because the rule is scoped to packets arriving on the LAN bridge, only forwarded LAN traffic is steered. `ip route get 157.240.17.62` run on the router still reports the WAN — proof that the router's own traffic is outside the tunnel.

IPv6 uses the same construction (`ip -6 rule … lookup 100` and `ip -6 route … table 100` with `2a03:2880::/32` and `2620:0:1cff::/48`).

## Why ByeDPI and not the alternatives

- **VPN (WireGuard)**: solved the call, but it sends the whole network to a foreign exit, changes the public IP, and removes the ISP's filtering. Not acceptable when the requirement is "*only WhatsApp*".
- **zapret / nfqws**: tried with the common WhatsApp strategy (TCP split + UDP fake rules + STUN filter). The call still rang without audio on this ISP. Not pursued further.
- **ByeDPI (ciadpi)**: a local SOCKS5 proxy with the same desync ideas plus `--udp-fake`. It worked; the call audio passed.

The final strategy:

```
--split 1 --disorder 3+s --auto=torst --tlsrec 1+s --udp-fake 3 --debug 1 --max-conn 8192 --port 1080
```

- `--split 1` — split the TCP stream after byte 1.
- `--disorder 3+s` — split at `SNI+3` and send the pieces in reverse order.
- `--tlsrec 1+s` — place a TLS record boundary at `SNI+1`.
- `--auto=torst` — fall back to the next desync parameter set on timeout/RST.
- `--udp-fake 3` — send 3 fake UDP datagrams before the real one.
- Routing is by **destination address**, not by port: every port to a Meta IP hits the same path. (The well-known WhatsApp ports — TCP 443/5222, UDP 3478/3482/590–1400 — are not filtered here; that list is just what the app usually uses.)

`--udp-fake 3` is what makes the voice path pass; before the UDP desync the call would ring and then stay silent.

## The connection leak and the watchdog

`ciadpi` (ByeDPI 0.17) leaks connections over time: sockets stay in `CLOSE_WAIT` and the count keeps growing. On a busy home network (60+ DHCP leases) it reached the old default `--max-conn 512` after a few hours. Then every new SOCKS request returned:

```
ERROR [...] inbound/tun[tun-in]: socks5: request rejected, code=1
```

(the total rejection count was 21k when it was first noticed) — WhatsApp/Instagram/Facebook stopped opening.

Mitigation, in three layers:

1. `--max-conn 8192` and `nofile="32768 32768"` (16× the old ceiling).
2. **Watchdog** (`/root/wa-watchdog.sh`, every minute):
   - reads `ls /proc/<pid ciadpi>/fd | wc -l`
   - if it is `>= 8192`, or the kernel log count of `request rejected` grew by 5, it runs `kill <pid>` (the restart is postponed while STUN flows indicate an active call, unless fds reach 12288) — procd respawns `ciadpi` in a few seconds
   - a 180-second cooldown prevents restart loops
   - log: `/tmp/wa-watchdog.log`
3. Daily reset at 04:00 (kills `ciadpi` once) as a safety net.

Also raised: `net.netfilter.nf_conntrack_max` from 16384 to 65536 (`/etc/sysctl.d/99-wa-bypass.conf`), because the old value would have filled with the new `--max-conn` headroom.

## Firewall

`wa-tun` is added to the `lan` zone (`uci add_list firewall.@zone[0].device='wa-tun'`). Without this the forwarded packets hit the `wan`/`guest` zone policy and the tunnel counters never move.

## What was verified

```sh
ip link show wa-tun
ip route show table 100 | grep -c wa-tun         # 23
ip -6 route show table 100 | grep -c wa-tun      # 2
ip rule show | grep 'lookup 100'                 # iif br-lan, iif br-iot
ip link show | grep -cE 'wgclient|wireguard'     # 0
ip route get 157.240.17.62                        # via <WAN gateway> dev eth1
curl --socks5-hostname 127.0.0.1:1080 -o /dev/null -w '%{http_code}\n' https://www.whatsapp.com/   # 200
```

Calls: voice and video between two phones on the same LAN — and across two different networks — both worked. Ping from the router to the Meta edges listed below: 56.1 / 88.3 / 96.7 / 98.7 ms.

| Address | Edge | ipinfo | reverse hostname |
|---|---|---|---|
| 31.13.69.60 | WhatsApp CDN | Palermo, IT | `whatsapp-cdn-shv-01-pmo1.fbcdn.net` |
| 157.240.17.62 | call relay (`edgeray`) | Zürich, CH | `edgeray-shv-01-zrh1.facebook.com` |
| 157.240.27.52 | call relay | Düsseldorf, DE | `edgeray-shv-01-dus1.facebook.com` |
| 179.60.195.48 | call relay | Brussels, BE | `edgeray-shv-01-bru2.facebook.com` |

(Geo info is from `ipinfo.io` — an estimate, not a physical trace.)
