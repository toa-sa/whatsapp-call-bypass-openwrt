#!/bin/sh
# wa-status.sh — one-shot health summary.
P=$(pidof ciadpi | awk '{print $1}')
FDS=$(ls /proc/$P/fd 2>/dev/null | wc -l)
CT=$(cat /proc/sys/net/netfilter/nf_conntrack_count 2>/dev/null)
CM=$(cat /proc/sys/net/netfilter/nf_conntrack_max 2>/dev/null)
ER=$(grep -c 'request rejected' /tmp/singbox.log 2>/dev/null)
TZ=/sys/class/thermal/thermal_zone0/temp
T=$(cat $TZ 2>/dev/null)

echo "ciadpi:   pid=${P:-DOWN} fds=$FDS"
echo "sing-box: $(pidof sing-box | wc -w) process(es) | rejects=$ER"
echo "conntrack: $CT / $CM"
echo "wa-tun:   $(ip link show wa-tun 2>/dev/null | grep -c LOWER_UP) | routes=$(ip route show table 100 2>/dev/null | grep -c wa-tun) | rules=$(ip rule show 2>/dev/null | grep -c 'lookup 100')"
[ -n "$T" ] && echo "temp:     $((T/1000)) C"
free -m 2>/dev/null | awk '/Mem:/{print "mem:      free="$4"MB avail="$7"MB"}'
cat /proc/loadavg
