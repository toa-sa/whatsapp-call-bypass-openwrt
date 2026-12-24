# Troubleshooting

[العربية](troubleshooting.ar.md) · English

Run `sh /root/wa-status.sh` first — it prints the pieces you need: `ciadpi` pid + open descriptors, the sing-box error counter, conntrack, `wa-tun` state, number of routes, free memory and load.

## Calls ring, then no audio

This is the classic DPI behaviour: the signalling reaches the other side, the UDP media does not.

- Check that `--udp-fake 3` is in the running command: `cat /proc/$(pidof ciadpi)/cmdline | tr '\0' ' '`
- Make sure the traffic actually reaches the tunnel: `cat /sys/class/net/wa-tun/statistics/rx_packets` should increase while a call is attempted.
- Try a different UDP fake count (`--udp-fake 5`) or another desync combination; strategies are ISP-specific.

## `socks5: request rejected, code=1` in `/tmp/singbox.log`

`ciadpi` refused the SOCKS request. Usually one of:

1. **It is down** — `pidof ciadpi` empty. Start it: `/etc/init.d/wa-bypass start` (or `restart`).
2. **It hit its connection cap** — the known `CLOSE_WAIT` leak. Check:
   ```sh
   ls /proc/$(pidof ciadpi)/fd | wc -l
   ```
   If it is near 2 × `--max-conn`, restart it: `kill $(pidof ciadpi)` (procd brings it back) — and make sure the watchdog cron line exists:
   ```sh
   crontab -l   # or: cat /etc/crontabs/root
   ```
3. **Port 1080 is taken** — `netstat -lntp | grep 1080`.

## `wa-tun` does not exist

- sing-box failed to start. Check:
  ```sh
  /usr/bin/sing-box check -c /etc/sing-box/config.json
  tail -20 /tmp/singbox.log
  ```
- `/dev/net/tun` missing → `opkg install kmod-tun`.
- The run script waits up to 30 s for the interface: `logread | tail`.

## `wa-tun` exists but counters stay at zero

Traffic is not being steered into it.

1. Rules missing or wrong bridge names:
   ```sh
   ip rule show | grep 'lookup 100'
   ip -o link show | grep -oE 'br-[a-z0-9]+' | sort -u
   ```
   Our bridges are `br-lan` and `br-iot`; adjust `scripts/wa-bypass-run.sh` if yours differ.
2. Routes missing: `ip route show table 100 | grep -c wa-tun` → 23.
3. `wa-tun` not in the firewall zone: `uci show firewall | grep wa-tun` — add it to the `lan` zone and reload the firewall.

## `ip route get 157.240.17.62` shows `wgclient…`

An old VPN client is still enabled. Disable it (it only routes now, the tunnel is gone):

```sh
uci set network.wgclient5.disabled='1'; uci commit network; /etc/init.d/network reload
```

## Router's own traffic goes into `wa-tun` (loop, counters explode)

The rule was added without `iif`. It must look like:

```
1000: from all iif br-lan lookup 100
```

not `from all lookup 100`.

## Everything works, then stops after a few hours

That is the `ciadpi` leak. See the watch-dog section above and in [architecture.md](architecture.md#the-connection-leak-and-the-watchdog). Also check that `nf_conntrack_max` is 65536:

```sh
cat /proc/sys/net/netfilter/nf_conntrack_max
```

## Install fails on the `ciadpi` step

`ciadpi` is architecture-specific. Check `opkg print-architecture`, then download the ByeDPI-OpenWrt release matching **your OpenWrt version** and that architecture from:
<https://github.com/spvkgn/ByeDPI-OpenWrt/releases>.

## After reboot nothing is up

```sh
ls /etc/rc.d/ | grep wa-bypass
/etc/init.d/wa-bypass enable
/etc/init.d/wa-bypass start
```

The service (`S99wa-bypass`) runs `wa-bypass-run.sh`, which re-adds all routes and rules after the interface appears.
