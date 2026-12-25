# WhatsApp Call Bypass for OpenWrt

[العربية](README.ar.md) · English

![Platform](https://img.shields.io/badge/platform-OpenWrt-0D3B2E) ![License](https://img.shields.io/badge/license-MIT-C79A2E) ![Tested](https://img.shields.io/badge/tested-GL--MT6000-8A6A1E)

**Make WhatsApp voice and video calls work on an OpenWrt router without a full-tunnel VPN.**

Only WhatsApp/Meta destination prefixes are routed through a local DPI-desync proxy (ByeDPI `ciadpi` + `sing-box`). Every other packet leaves directly through your ISP connection — same public IP, same ISP filtering, no remote server, and no client-side configuration.

![Table 100](docs/screenshots/04-table-100.png)

---

## What it does

- Routes **only** Meta prefixes (AS32934 — 23 IPv4 + 2 IPv6 CIDRs) into a local TUN interface (`wa-tun`).
- Runs **ByeDPI (ciadpi)** on the router to get call media past the ISP's DPI: TCP desync + **UDP fake**.
- Uses **sing-box** purely as a local traffic director: `wa-tun` → SOCKS `127.0.0.1:1080` → `ciadpi` → WAN.
- **No VPN, no VPS, no third party.** The connection still leaves through the ISP with the same public IP.
- **Zero client configuration** — every device behind the LAN bridges is covered automatically.
- Runs as a procd service and survives reboots.
- Ships a **watchdog** that restarts `ciadpi` before its known connection leak (`CLOSE_WAIT` accumulation) can fill `--max-conn`.

## Requirements

| | |
|---|---|
| Router | OpenWrt with `/dev/net/tun` (`kmod-tun`) |
| Tested on | **GL.iNet GL-MT6000 (Flint 2)** — OpenWrt 21.02-SNAPSHOT, kernel 5.4.238, aarch64<br>**GL.iNet GL-E5800** — OpenWrt 23.05.4, kernel 5.15.170, aarch64 |
| Software | `sing-box` (opkg or release binary) · `ciadpi` from [ByeDPI-OpenWrt](https://github.com/spvkgn/ByeDPI-OpenWrt) |
| Access | Root SSH |

> `ciadpi` is an architecture-specific binary. Install the ByeDPI-OpenWrt package that matches your OpenWrt release and `opkg print-architecture` output.

## Installation

```sh
git clone https://github.com/toa-sa/whatsapp-call-bypass-openwrt.git
cd whatsapp-call-bypass-openwrt

scp -r . root@192.168.8.1:/tmp/wa-bypass
ssh root@192.168.8.1 'sh /tmp/wa-bypass/scripts/install.sh'
```

`scripts/install.sh` runs on the router and:

1. installs `sing-box` from the OpenWrt feed if it is missing (otherwise stops with a link to the ByeDPI-OpenWrt releases);
2. writes `/etc/sing-box/config.json` from `config/sing-box.json`;
3. installs `/root/wa-bypass-run.sh`, `/root/wa-watchdog.sh`, `/root/wa-daily-reset.sh`, `/root/wa-status.sh` and the procd service `/etc/init.d/wa-bypass`;
4. adds `wa-tun` to the `lan` firewall zone;
5. sets `nf_conntrack_max=65536` persistently (`/etc/sysctl.d/99-wa-bypass.conf`);
6. adds the cron entries (watchdog every minute, daily reset at 04:00);
7. starts the service and prints the verification checks.

Before installing, disable any old VPN client you may still have enabled (the original router state in this project had `wgclient5`):

```sh
uci set network.wgclient5.disabled='1'; uci commit network; /etc/init.d/network reload
```

## How it works

```
                     ┌─────────────────────────── OpenWrt router ───────────────────────────┐
 LAN devices ─┬─► ip rule: iif br-lan  lookup 100 ─► wa-tun ─► sing-box ─► 127.0.0.1:1080 ─► ciadpi ─► WAN (ISP)
              │     (table 100: 23 IPv4 + 2 IPv6 Meta routes)                            split/disorder/udp-fake
              └─► everything else ─────────────────────────────────────────────────────────────────────► WAN (ISP)
```

1. **`ip rule iif br-lan lookup 100`** (plus `br-iot`, or any bridge present): packets coming from the LAN consult table 100 first.
2. **Table 100** contains only the 23 IPv4 + 2 IPv6 Meta prefixes, all pointing at `wa-tun`. Anything else falls through to `main` and leaves directly.
3. **`sing-box`** reads those packets from the TUN interface and forwards them to the local SOCKS5 proxy, where **`ciadpi`** listens.
4. **`ciadpi` (ByeDPI)** rewrites the first packets of the stream (split / disorder / TLS record / fake UDP) so the ISP's inspector does not recognise the flow, then connects to the real destination from the router.
5. The router's own traffic never enters table 100 — the rules are `iif`-scoped to the LAN bridges — so `ciadpi`'s outbound connections cannot loop back into the TUN.

More detail — packet walk, component breakdown, design decisions: [docs/architecture.md](docs/architecture.md) · [العربية](docs/architecture.ar.md)

## Key configuration

`config/sing-box.json`:

- TUN: `wa-tun`, `172.19.0.1/30`, `fdfe:dcba:9876::1/126`, MTU 1500, `auto_route: false`, `strict_route: false`, `stack: system`
- Outbounds: `socks → 127.0.0.1:1080` (tag `ciadpi`) and `direct`
- Route: rule `ip_cidr → ciadpi`, `final: direct`, `auto_detect_interface: true`

`ciadpi` flags (from `scripts/wa-bypass.init`):

```
--split 1 --disorder 3+s --auto=torst --tlsrec 1+s --udp-fake 3 --debug 1 --max-conn 8192 --port 1080
```

- `--udp-fake 3` is what gets the **call audio** through — voice runs over UDP.
- Routing is **by destination IP, not by port**; every port to a Meta address takes the same path.
- `--max-conn 8192` with `nofile=32768` gives 16× the default headroom; the watchdog fires at 8192 open descriptors (and postpones the restart while a call is active — STUN flows present — unless it reaches a hard limit of 12288).

## Verify

```sh
ip link show wa-tun
ip route show table 100 | grep -c wa-tun            # 23
ip -6 route show table 100 | grep -c wa-tun         # 2
ip rule show | grep 'lookup 100'
ps | grep -E 'ciadpi|sing-box'
ip route get 157.240.17.62                          # must go out of the WAN (eth1), not a wg interface
curl --socks5-hostname 127.0.0.1:1080 -o /dev/null -w '%{http_code}\n' https://www.whatsapp.com/   # 200
sh /root/wa-status.sh
```

Then make a voice/video call from a phone connected to the router.

## Measured results (GL-MT6000)

| Measurement | Value |
|---|---|
| Voice call, phone↔phone on the same LAN | works |
| Video call, same LAN | works |
| Voice + video across two networks (LAN ↔ remote) | works |
| RTT to Meta edges, from the router (`ping -c 3`) | 56.1 / 88.3 / 96.7 / 98.7 ms |
| Meta edge locations (via `ipinfo.io`) | Palermo IT · Zürich CH · Düsseldorf DE · Brussels BE |
| Routes | 23 IPv4 + 2 IPv6 in table 100 |
| WireGuard interfaces | 0 |

## Limitations (read this)

- **Meta destinations only.** The whole design is scoped to the AS32934 prefix list; other apps are untouched.
- It applies to devices behind the router's LAN bridges (`br-lan`, `br-iot` in the original setup).
- Tested against one ISP (`stc`, Saudi Arabia). Other ISPs may need a different desync strategy.
- The prefix list is **static**. If Meta changes its ranges, edit `config/sing-box.json` and `scripts/wa-bypass-run.sh`; the current list is the official AS32934 set.
- **ByeDPI has a connection leak.** In the original run the number of `CLOSE_WAIT` sockets grew until `ciadpi` hit its connection cap and started rejecting SOCKS requests (`socks5: request rejected, code=1`). That is why the watchdog exists: at 2048 open descriptors (or on any growth of rejections) it restarts `ciadpi` via procd.
- **Not a privacy tool.** It does not change your IP and does not add encryption — WhatsApp's own end-to-end encryption is untouched; the desync only alters the shape/order of the first packets.

## Security notes

- `ciadpi` binds **127.0.0.1:1080 only** (`--ip 127.0.0.1`) and runs as `nobody` — no LAN device can reach the SOCKS port, and the process has no root privileges.
- A firewall rule drops `lan → 1080` as a second layer.
- Nothing else listens: the only network service this setup adds is that local SOCKS port.

## Uninstall

```sh
sh scripts/uninstall.sh
```

(stops and disables the service, removes the files, the cron entries and the routing rule, and removes `wa-tun` from the firewall zone; the old `wgclient*` config is not touched — re-enable it if you want the previous state back.)

## Credits

- [hufrea/byedpi](https://github.com/hufrea/byedpi) — ByeDPI · `ciadpi`
- [spvkgn/ByeDPI-OpenWrt](https://github.com/spvkgn/ByeDPI-OpenWrt) — OpenWrt packages
- [SagerNet/sing-box](https://github.com/SagerNet/sing-box) — sing-box
- [OpenWrt](https://openwrt.org) — the router platform

## License

[MIT](LICENSE)
