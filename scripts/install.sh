#!/bin/sh
# install.sh — deploy the WhatsApp call bypass on this OpenWrt router.
# Run on the router as root (from a copy of the repository):
#   sh scripts/install.sh
set -e

SRC=$(cd "$(dirname "$0")/.." && pwd)
fail() { echo "error: $*" >&2; exit 1; }

[ "$(id -u)" = "0" ] || fail "run as root (ssh root@router)"
[ -f /etc/openwrt_release ] || fail "this does not look like OpenWrt"

# 0) keep a copy of what we touch
mkdir -p /root/backup
cp -a /etc/config/firewall /root/backup/firewall.pre-wa-bypass 2>/dev/null || true
[ -f /etc/crontabs/root ] && cp -a /etc/crontabs/root /root/backup/crontab.pre-wa-bypass 2>/dev/null || true

# 1) TUN device
if [ ! -e /dev/net/tun ]; then
	echo "installing kmod-tun"
	opkg update >/dev/null 2>&1 || true
	opkg install kmod-tun || true
fi
[ -e /dev/net/tun ] || fail "/dev/net/tun is missing — install kmod-tun"

# 2) sing-box
if ! command -v sing-box >/dev/null 2>&1; then
	echo "installing sing-box from the OpenWrt feed"
	opkg update >/dev/null 2>&1 || true
	opkg install sing-box || fail "could not install sing-box — install it manually (opkg feed or release binary)"
fi

# 3) ciadpi (ByeDPI) — architecture specific, install it yourself
if ! command -v ciadpi >/dev/null 2>&1; then
	cat <<'MSG'

ciadpi is not installed.

  Packages:  https://github.com/spvkgn/ByeDPI-OpenWrt/releases
  Choose the release matching your OpenWrt version and the architecture
  reported by:   opkg print-architecture
  Then:          opkg install /tmp/byedpi_<version>_<arch>.ipk

MSG
	exit 1
fi

# 4) sing-box config
mkdir -p /etc/sing-box
[ -f /etc/sing-box/config.json ] && cp -a /etc/sing-box/config.json /etc/sing-box/config.json.bak
cp "$SRC/config/sing-box.json" /etc/sing-box/config.json
sing-box check -c /etc/sing-box/config.json || fail "sing-box config is invalid"

# 5) scripts + init service
cp "$SRC/scripts/wa-bypass-run.sh" /root/wa-bypass-run.sh
cp "$SRC/scripts/wa-watchdog.sh" /root/wa-watchdog.sh
cp "$SRC/scripts/wa-daily-reset.sh" /root/wa-daily-reset.sh
cp "$SRC/scripts/wa-status.sh" /root/wa-status.sh
cp "$SRC/scripts/wa-bypass.init" /etc/init.d/wa-bypass
chmod 755 /root/wa-bypass-run.sh /root/wa-watchdog.sh /root/wa-daily-reset.sh /root/wa-status.sh /etc/init.d/wa-bypass

# 6) firewall: put wa-tun in the lan zone
LANZONE=$(uci show firewall | sed -n "s/^firewall\.@zone\[\([0-9]*\)\]\.name='lan'\$/\1/p" | head -n 1)
[ -n "$LANZONE" ] || fail "could not find the 'lan' firewall zone"
uci -q del_list "firewall.@zone[$LANZONE].device=wa-tun" 2>/dev/null || true
uci add_list "firewall.@zone[$LANZONE].device=wa-tun"
uci commit firewall
/etc/init.d/firewall reload >/dev/null 2>&1 || true

# 6b) block 1080 from the LAN as belt-and-braces (ciadpi is on loopback anyway)
if ! uci show firewall 2>/dev/null | grep -q 'ciadpi-1080-drop'; then
	uci add firewall rule >/dev/null
	uci set firewall.@rule[-1].name='ciadpi-1080-drop'
	uci set firewall.@rule[-1].src='lan'
	uci set firewall.@rule[-1].proto='tcp udp'
	uci set firewall.@rule[-1].dest_port='1080'
	uci set firewall.@rule[-1].target='DROP'
	uci commit firewall
	/etc/init.d/firewall reload >/dev/null 2>&1 || true
fi

# 7) conntrack headroom
if [ -d /etc/sysctl.d ]; then
	cp "$SRC/scripts/sysctl-99-wa-bypass.conf" /etc/sysctl.d/99-wa-bypass.conf
fi
echo 65536 > /proc/sys/net/netfilter/nf_conntrack_max 2>/dev/null || true

# 8) cron: watchdog every minute + daily reset
mkdir -p /etc/crontabs
[ -f /etc/crontabs/root ] || touch /etc/crontabs/root
grep -q 'wa-watchdog' /etc/crontabs/root || echo '* * * * * /root/wa-watchdog.sh' >> /etc/crontabs/root
grep -q 'wa-daily-reset' /etc/crontabs/root || echo '0 4 * * * /root/wa-daily-reset.sh' >> /etc/crontabs/root
/etc/init.d/cron restart >/dev/null 2>&1 || true

# 9) enable + start
/etc/init.d/wa-bypass enable
/etc/init.d/wa-bypass stop >/dev/null 2>&1 || true
kill $(pidof sing-box) 2>/dev/null || true
sleep 2
/etc/init.d/wa-bypass start
sleep 10

# 10) warn about an old VPN client still enabled
for w in $(uci show network 2>/dev/null | sed -n "s/^network\.\(wgclient[0-9]*\)\.disabled='0'\$/\1/p"); do
	echo
	echo "WARNING: $w is still enabled. Disable it:"
	echo "  uci set network.$w.disabled='1'; uci commit network; /etc/init.d/network reload"
done

# 11) verify
echo
echo "== verify =="
echo -n "wa-tun:      "; ip link show wa-tun 2>/dev/null | head -1 | cut -c1-60 || echo missing
echo -n "routes v4:   "; ip route show table 100 2>/dev/null | grep -c wa-tun
echo -n "routes v6:   "; ip -6 route show table 100 2>/dev/null | grep -c wa-tun
echo -n "rules:       "; ip rule show 2>/dev/null | grep -c 'lookup 100'
echo -n "ciadpi:      "; ps w 2>/dev/null | grep -c '[c]iadpi'
echo -n "sing-box:    "; ps w 2>/dev/null | grep -c '[s]ing-box run'
echo -n "wireguard:   "; ip link show 2>/dev/null | grep -cE 'wgclient|wireguard'
echo -n "wa-tun zone: "; uci show firewall 2>/dev/null | grep -c wa-tun
echo
echo "Done. Test a voice/video call from a device on the LAN."
echo "Status:  sh /root/wa-status.sh"
