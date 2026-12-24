#!/bin/sh
# uninstall.sh — remove the bypass from the router (run as root on the router).

/etc/init.d/wa-bypass stop 2>/dev/null || true
/etc/init.d/wa-bypass disable 2>/dev/null || true
kill $(pidof sing-box) 2>/dev/null || true
kill $(pidof ciadpi) 2>/dev/null || true

rm -f /etc/init.d/wa-bypass \
      /root/wa-bypass-run.sh \
      /root/wa-watchdog.sh \
      /root/wa-daily-reset.sh \
      /root/wa-status.sh

sed -i '/wa-watchdog/d;/wa-daily-reset/d' /etc/crontabs/root 2>/dev/null || true
/etc/init.d/cron restart >/dev/null 2>&1 || true

for BR in $(ip -o link show 2>/dev/null | grep -oE 'br-[a-z0-9]+' | sort -u); do
	ip rule del iif "$BR" lookup 100 2>/dev/null || true
	ip -6 rule del iif "$BR" lookup 100 2>/dev/null || true
done
ip route flush table 100 2>/dev/null || true
ip -6 route flush table 100 2>/dev/null || true

LANZONE=$(uci show firewall 2>/dev/null | sed -n "s/^firewall\.@zone\[\([0-9]*\)\]\.name='lan'\$/\1/p" | head -n 1)
if [ -n "$LANZONE" ]; then
	uci -q del_list "firewall.@zone[$LANZONE].device=wa-tun" 2>/dev/null || true
	uci commit firewall
	/etc/init.d/firewall reload >/dev/null 2>&1 || true
fi

IDX=$(uci show firewall 2>/dev/null | sed -n "s/^firewall\.@rule\[\([0-9]*\)\]\.name='ciadpi-1080-drop'\$/\1/p" | head -n 1)
if [ -n "$IDX" ]; then
	uci -q delete firewall.@rule[$IDX] 2>/dev/null || true
	uci commit firewall
	/etc/init.d/firewall reload >/dev/null 2>&1 || true
fi

rm -f /etc/sysctl.d/99-wa-bypass.conf 2>/dev/null || true

echo "Bypass removed. Left untouched: /etc/sing-box/config.json, /etc/sing-box/config.json.bak, /root/backup/*"
