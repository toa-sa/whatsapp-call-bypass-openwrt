#!/bin/sh
# wa-bypass-run.sh — arm the TUN route table and keep sing-box alive.
#
# 1. sing-box creates wa-tun (see /etc/sing-box/config.json).
# 2. Meta prefixes (AS32934) are installed in table 100, dev wa-tun.
# 3. Every LAN bridge gets: ip rule iif <bridge> lookup 100 (pref 1000).
#
# The iif scope keeps router-originated traffic out of table 100, so
# ciadpi's own outbound sockets cannot loop back into wa-tun.

META4="31.13.24.0/21 31.13.64.0/18 45.64.40.0/22 57.141.0.0/21 57.141.8.0/22 57.141.12.0/23 57.144.0.0/14 66.220.144.0/20 69.63.176.0/20 69.171.224.0/19 74.119.76.0/22 102.132.96.0/20 103.4.96.0/22 129.134.0.0/16 147.75.208.0/20 157.240.0.0/16 163.70.128.0/17 163.77.128.0/17 173.252.64.0/18 179.60.192.0/22 185.60.216.0/22 185.89.216.0/22 204.15.20.0/22"
META6="2a03:2880::/32 2620:0:1cff::/48"

sing-box run -c /etc/sing-box/config.json &
SB=$!

i=0
while [ $i -lt 30 ]; do
	ip link show wa-tun >/dev/null 2>&1 && break
	i=$((i+1)); sleep 1
done

for r in $META4; do ip route replace "$r" dev wa-tun table 100 2>/dev/null; done
for r in $META6; do ip -6 route replace "$r" dev wa-tun table 100 2>/dev/null; done

for BR in $(ip -o link show 2>/dev/null | grep -oE 'br-[a-z0-9]+' | sort -u); do
	ip rule del iif "$BR" lookup 100 2>/dev/null
	ip rule add iif "$BR" lookup 100 pref 1000 2>/dev/null
	ip -6 rule del iif "$BR" lookup 100 2>/dev/null
	ip -6 rule add iif "$BR" lookup 100 pref 1000 2>/dev/null
done

wait $SB
