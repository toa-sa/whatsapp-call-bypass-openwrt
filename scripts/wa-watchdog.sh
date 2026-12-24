#!/bin/sh
# wa-watchdog.sh — guard against the ciadpi (ByeDPI 0.17) connection leak.
#
# Sockets accumulate in CLOSE_WAIT until ciadpi reaches --max-conn and starts
# rejecting every SOCKS request. This watchdog restarts ciadpi (procd brings it
# back) when the open-descriptor count gets high, or when rejection errors start
# growing. A cooldown prevents restart loops.
#
# cron: * * * * * /root/wa-watchdog.sh

LOG=/tmp/wa-watchdog.log
STATE=/tmp/wa-watchdog.state
LAST=/tmp/wa-watchdog.last
LIMIT_FDS="${LIMIT_FDS:-2048}"
COOLDOWN=180

P=$(pidof ciadpi | awk '{print $1}')
[ -z "$P" ] && exit 0

NOW=$(date +%s)
PREVLAST=$(cat $LAST 2>/dev/null); [ -z "$PREVLAST" ] && PREVLAST=0
[ $((NOW - PREVLAST)) -lt $COOLDOWN ] && exit 0

FDS=$(ls /proc/$P/fd 2>/dev/null | wc -l)
ERR=$(grep -c 'request rejected' /tmp/singbox.log 2>/dev/null); [ -z "$ERR" ] && ERR=0
PREVERR=$(cat $STATE 2>/dev/null); [ -z "$PREVERR" ] && PREVERR=$ERR
echo "$ERR" > $STATE
DELTA=$((ERR - PREVERR))

if [ "$FDS" -ge "$LIMIT_FDS" ] || [ "$DELTA" -ge 5 ]; then
	echo "$(date '+%F %T') reset: fds=$FDS errDelta=$DELTA pid=$P" >> $LOG
	echo "$NOW" > $LAST
	kill $P 2>/dev/null
fi
