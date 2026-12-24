#!/bin/sh
# Quiet daily restart to clear any accumulated socket state.
# cron: 0 4 * * * /root/wa-daily-reset.sh
kill $(pidof ciadpi) 2>/dev/null
echo "$(date '+%F %T') daily reset" >> /tmp/wa-watchdog.log
