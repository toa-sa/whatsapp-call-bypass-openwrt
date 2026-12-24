# Changelog

## v1.0.0 — 2026-12-24

Initial release.

- Route only Meta prefixes (AS32934: 23 IPv4 + 2 IPv6) to a local TUN interface (`wa-tun`).
- `sing-box` (1.9.3) as a local director: TUN → SOCKS `127.0.0.1:1080` → `ciadpi`.
- ByeDPI `ciadpi` (0.17) with TCP desync + UDP fake to pass WhatsApp call media.
- `iif`-scoped `ip rule` (`br-lan`, `br-iot`) so router traffic never enters the tunnel.
- procd service (`wa-bypass`) with respawn.
- Watchdog for the known ciadpi connection leak (`CLOSE_WAIT`), plus a daily reset.
- `nf_conntrack_max=65536` (`/etc/sysctl.d/99-wa-bypass.conf`).
- `install.sh` / `uninstall.sh` and a quick status script.
- Documentation in English and Arabic.
