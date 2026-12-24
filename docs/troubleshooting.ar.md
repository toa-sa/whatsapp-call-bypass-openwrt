# حل المشكلات

[English](troubleshooting.md) · العربية

شغّل أول شي `sh /root/wa-status.sh` — يطبع لك اللي تحتاجه: pid وعدّاد مقابض `ciadpi`، وعدّاد أخطاء sing-box، والـ conntrack، وحالة `wa-tun`، وعدد المسارات، والذاكرة، والحمل.

## المكالمة ترن ثم ما فيه صوت

هذا سلوك DPI الكلاسيكي: الإشارة توصل للطرف الثاني، ووسائط UDP لا.

- تأكد أن `--udp-fake 3` موجود في الأمر الشغّال: `cat /proc/$(pidof ciadpi)/cmdline | tr '\0' ' '`
- تأكد أن الحركة فعلًا توصل النفق: `cat /sys/class/net/wa-tun/statistics/rx_packets` لازم يزيد أثناء محاولة المكالمة.
- جرّب عدد تزييف UDP مختلف (`--udp-fake 5`) أو تركيبة تمويه ثانية؛ الاستراتيجيات تختلف من مشغّل لمشغّل.

## `socks5: request rejected, code=1` في `/tmp/singbox.log`

`ciadpi` رفض طلب SOCKS. عادةً واحد من هذي:

1. **واقف** — `pidof ciadpi` فاضي. شغّله: `/etc/init.d/wa-bypass start` (أو `restart`).
2. **وصل سقف الاتصالات** — تسريب `CLOSE_WAIT` المعروف. تحقق:
   ```sh
   ls /proc/$(pidof ciadpi)/fd | wc -l
   ```
   إذا قريب من 2 × `--max-conn`، أعد تشغيله: `kill $(pidof ciadpi)` (procd يرجّعه) — وتأكد أن سطر الحارس موجود في الكرون:
   ```sh
   cat /etc/crontabs/root
   ```
3. **المنفذ 1080 محجوز** — `netstat -lntp | grep 1080`.

## `wa-tun` مو موجود

- sing-box ما قام. تحقق:
  ```sh
  /usr/bin/sing-box check -c /etc/sing-box/config.json
  tail -20 /tmp/singbox.log
  ```
- `/dev/net/tun` ناقص → `opkg install kmod-tun`.
- سكربت التشغيل ينتظر الواجهة حتى 30 ثانية: `logread | tail`.

## `wa-tun` موجود والعدّادات واقفة صفر

الحركة ما تنوجّه له.

1. القواعد ناقصة أو أسماء الجسور غلط:
   ```sh
   ip rule show | grep 'lookup 100'
   ip -o link show | grep -oE 'br-[a-z0-9]+' | sort -u
   ```
   جسورنا `br-lan` و`br-iot`؛ عدّل `scripts/wa-bypass-run.sh` لو عندك غيرها.
2. المسارات ناقصة: `ip route show table 100 | grep -c wa-tun` → 23.
3. `wa-tun` مو في منطقة الجدار: `uci show firewall | grep wa-tun` — أضفه لمنطقة `lan` وأعد تحميل الجدار.

## `ip route get 157.240.17.62` يطلع من `wgclient…`

عميل VPN قديم لسا مفعّل. عطّله:

```sh
uci set network.wgclient5.disabled='1'; uci commit network; /etc/init.d/network reload
```

## حركة الراوتر نفسه تدخل `wa-tun` (حلقة، والعدّادات تنفجر)

القاعدة انضافت بدون `iif`. لازم تكون:

```
1000: from all iif br-lan lookup 100
```

مو `from all lookup 100`.

## كل شي شغّال، ثم يوقف بعد كم ساعة

هذا تسريب `ciadpi`. راجع قسم الحارس في [architecture.ar.md](architecture.ar.md#تسريب-الاتصالات-والحارس). وتأكد كذلك أن `nf_conntrack_max` = 65536:

```sh
cat /proc/sys/net/netfilter/nf_conntrack_max
```

## التركيب يفشل في خطوة `ciadpi`

`ciadpi` خاص بالمعمارية. شوف `opkg print-architecture`، ثم نزّل إصدار ByeDPI-OpenWrt المطابق **لإصدار OpenWrt عندك** وتلك المعمارية من:
<https://github.com/spvkgn/ByeDPI-OpenWrt/releases>.

## بعد إعادة التشغيل ما فيه شي شغّال

```sh
ls /etc/rc.d/ | grep wa-bypass
/etc/init.d/wa-bypass enable
/etc/init.d/wa-bypass start
```

الخدمة (`S99wa-bypass`) تشغّل `wa-bypass-run.sh`، وهو يعيد إضافة كل المسارات والقواعد بعد ظهور الواجهة.
