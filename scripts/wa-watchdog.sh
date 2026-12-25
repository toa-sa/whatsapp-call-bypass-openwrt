#!/bin/sh
# wa-watchdog.sh — guard against the ciadpi (ByeDPI 0.17) connection leak.
#
# Sockets accumulate in CLOSE_WAIT until ciadpi reaches --max-conn and starts
# rejecting every SOCKS request. This watchdog restarts ciadpi (procd brings it
# back) when the open-descriptor count gets high, or when rejection errors start
# growing. A cooldown prevents restart loops.
#
# Smart: a restart is POSTPONED while a call is active (STUN 3478/3479 flows
# present), unless the descriptor count reaches HARD_FDS.
#
# cron: * * * * * /root/wa-watchdog.sh

LOG=/tmp/wa-watchdog.log
STATE=/tmp/wa-watchdog.state
LAST=/tmp/wa-watchdog.last
LIMIT_FDS="${LIMIT_FDS:-8192}"   # restart threshold (~4096 connections — half of --max-conn)
HARD_FDS="${HARD_FDS:-12288}"     # restart even during a call above this
CALL_STUN="${CALL_STUN:-10}"      # STUN flow count that counts as "a call is active"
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
STUN=$(awk '{for(i=1;i<=NF;i++) if($i=="dport=3478"||$i=="dport=3479"){c++; break}} END{print c+0}' /proc/net/nf_conntrack 2>/dev/null)

if [ "$FDS" -ge "$LIMIT_FDS" ] || [ "$DELTA" -ge 5 ]; then
	if [ "$FDS" -lt "$HARD_FDS" ] && [ "$STUN" -ge "$CALL_STUN" ]; then
		echo "$(date '+%F %T') postpone: fds=$FDS stun=$STUN pid=$P" >> $LOG
		exit 0
	fi
	echo "$(date '+%F %T') reset: fds=$FDS errDelta=$DELTA stun=$STUN pid=$P" >> $LOG
	echo "$NOW" > $LAST
	kill $P 2>/dev/null
fi
