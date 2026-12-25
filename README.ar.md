# تشغيل مكالمات واتساب على راوتر OpenWrt بدون VPN

[English](README.md) · العربية

![المنصة](https://img.shields.io/badge/platform-OpenWrt-0D3B2E) ![الترخيص](https://img.shields.io/badge/license-MIT-C79A2E) ![مجرَّب على](https://img.shields.io/badge/tested-GL--MT6000-8A6A1E)

**مكالمات واتساب صوتًا وفيديو على راوتر OpenWrt — بدون نفق VPN كامل.**

فقط بادئات عناوين ميتا (واتساب) هي اللي تدخل على أداة تمويه فحص محلية على الراوتر (ByeDPI `ciadpi` + `sing-box`). وأي حزمة ثانية تخرج مباشرة من اتصالك — نفس الآي بي العام، ونفس حجب المشغّل، بلا سيرفر خارجي، وبصفر إعداد في الأجهزة.

![جدول 100](docs/screenshots/04-table-100.png)

---

## وش يسوي

- يوجّه **عناوين ميتا فقط** (AS32934 — 23 نطاق IPv4 + نطاقين IPv6) إلى واجهة TUN محلية اسمها `wa-tun`.
- يشغّل **ByeDPI (`ciadpi`)** على الراوتر لعبور وسائط المكالمة من فحص المشغّل: تمويه TCP + **تزييف UDP**.
- يستخدم **`sing-box`** كموجّه محلي فقط: `wa-tun` → SOCKS على `127.0.0.1:1080` → `ciadpi` → WAN.
- **لا VPN، لا VPS، ولا طرف ثالث.** الحزمة تطلع من نفس الاتصال ونفس الآي بي العام.
- **صفر إعداد في الأجهزة** — أي جهاز على جسور الشبكة يشمل تلقائيًا.
- خدمة `procd` تشتغل بعد إعادة التشغيل.
- معه **حارس (watchdog)** يعيد تشغيل `ciadpi` قبل أن يمتلئ `--max-conn` بتسريب الاتصالات المعروف عند ByeDPI (تراكم `CLOSE_WAIT`).

## المتطلبات

| | |
|---|---|
| الراوتر | OpenWrt فيه `/dev/net/tun` (`kmod-tun`) |
| المجرَّب عليه | **GL.iNet GL-MT6000 (Flint 2)** — OpenWrt 21.02-SNAPSHOT، نواة 5.4.238، aarch64<br>**GL.iNet GL-E5800** — OpenWrt 23.05.4، نواة 5.15.170، aarch64 |
| البرامج | `sing-box` (من opkg أو ملف تنفيذي) · `ciadpi` من [ByeDPI-OpenWrt](https://github.com/spvkgn/ByeDPI-OpenWrt) |
| الوصول | SSH بصلاحية root |

> `ciadpi` ملف تنفيذي خاص بالمعمارية. نزّل حزمة ByeDPI-OpenWrt المطابقة لإصدار OpenWrt عندك ولمخرجات `opkg print-architecture`.

## التركيب

```sh
git clone https://github.com/toa-sa/whatsapp-call-bypass-openwrt.git
cd whatsapp-call-bypass-openwrt

scp -r . root@192.168.8.1:/tmp/wa-bypass
ssh root@192.168.8.1 'sh /tmp/wa-bypass/scripts/install.sh'
```

`scripts/install.sh` ينفَّذ على الراوتر و:

1. يثبّت `sing-box` من فيد OpenWrt لو ناقص (وإلا يتوقف ويعطي رابط إصدارات ByeDPI-OpenWrt)؛
2. ينسخ `/etc/sing-box/config.json` من `config/sing-box.json`؛
3. ينسخ `/root/wa-bypass-run.sh` و`/root/wa-watchdog.sh` و`/root/wa-daily-reset.sh` و`/root/wa-status.sh` وخدمة `procd` إلى `/etc/init.d/wa-bypass`؛
4. يضيف `wa-tun` إلى منطقة `lan` في الجدار؛
5. يرفع `nf_conntrack_max=65536` بشكل دائم (`/etc/sysctl.d/99-wa-bypass.conf`)؛
6. يضيف سطرَي الكرون (الحارس كل دقيقة، وإعادة يومية 04:00)؛
7. يشغّل الخدمة ويطبع فحوص التحقق.

قبل التركيب، أوقف أي عميل VPN قديم ما زال شغّالًا (في الإعداد الأصلي كان اسمه `wgclient5`):

```sh
uci set network.wgclient5.disabled='1'; uci commit network; /etc/init.d/network reload
```

## كيف يشتغل

```
                     ┌─────────────────────────── OpenWrt router ───────────────────────────┐
 LAN devices ─┬─► ip rule: iif br-lan  lookup 100 ─► wa-tun ─► sing-box ─► 127.0.0.1:1080 ─► ciadpi ─► WAN (ISP)
              │     (table 100: 23 IPv4 + 2 IPv6 Meta routes)                            split/disorder/udp-fake
              └─► everything else ─────────────────────────────────────────────────────────────────────► WAN (ISP)
```

1. **`ip rule iif br-lan lookup 100`** (وكذلك `br-iot`، وأي جسر موجود): الحزم القادمة من الشبكة المحلية تراجع الجدول 100 أولًا.
2. **الجدول 100** فيه فقط بادئات ميتا الـ 23 IPv4 + 2 IPv6، وكلها إلى `wa-tun`. أي شي ثاني يفوت على `main` ويخرج مباشر.
3. **`sing-box`** يقرأ هذي الحزم من واجهة TUN ويمرّرها إلى وسيط SOCKS المحلي اللي يستمع عليه **`ciadpi`**.
4. **`ciadpi` (ByeDPI)** يعيد شكل أول حزم الاتصال (split / disorder / tlsrec / udp-fake) عشان المفتّش عند المشغّل ما يميّز التدفق، ثم يتصل بالوجهة من الراوتر.
5. حركة الراوتر نفسه ما تدخل الجدول 100 — القواعد مقيّدة بـ `iif` على جسور الشبكة — فاتصالات `ciadpi` ما ترجع تدخل النفق أبدًا.

التفاصيل (مسار الحزمة، شرح المكوّنات، قرارات التصميم): [docs/architecture.ar.md](docs/architecture.ar.md) · [English](docs/architecture.md)

## الإعداد في سطور

`config/sing-box.json`:

- TUN: `wa-tun` · `172.19.0.1/30` · `fdfe:dcba:9876::1/126` · MTU 1500 · `auto_route: false` · `strict_route: false` · `stack: system`
- المخارج: `socks → 127.0.0.1:1080` (بالاسم `ciadpi`) و`direct`
- التوجيه: قاعدة `ip_cidr → ciadpi`، و`final: direct`، و`auto_detect_interface: true`

خصائص `ciadpi` (في `scripts/wa-bypass.init`):

```
--split 1 --disorder 3+s --auto=torst --tlsrec 1+s --udp-fake 3 --debug 1 --max-conn 8192 --port 1080
```

- `--udp-fake 3` هو اللي يعدّي **صوت المكالمة** — الصوت يمشي على UDP.
- التوجيه **بالعنوان لا بالمنفذ**؛ كل المنافذ لعنوان ميتا تاخذ نفس المسار.
- `--max-conn 8192` مع `nofile=32768` = 16 ضعف الافتراضي؛ والحارس يشتغل عند 8192 مقبضًا (ويؤجّل الإعادة أثناء مكالمة جارية — وجود جلسات STUN — إلا إذا وصل الحد الصارم 12288).

## التحقق

```sh
ip link show wa-tun
ip route show table 100 | grep -c wa-tun            # 23
ip -6 route show table 100 | grep -c wa-tun         # 2
ip rule show | grep 'lookup 100'
ps | grep -E 'ciadpi|sing-box'
ip route get 157.240.17.62                          # لازم يخرج من WAN (eth1) مو من wg
curl --socks5-hostname 127.0.0.1:1080 -o /dev/null -w '%{http_code}\n' https://www.whatsapp.com/   # 200
sh /root/wa-status.sh
```

بعدها جرّب مكالمة صوت وفيديو من جوال على الشبكة.

## أرقام مقيسة (GL-MT6000)

| القياس | النتيجة |
|---|---|
| مكالمة صوت، جوالين على نفس الشبكة | تشتغل |
| مكالمة فيديو، نفس الشبكة | تشتغل |
| صوت + فيديو بين شبكتين (محلي ↔ بعيد) | تشتغل |
| زمن الوصول لسيرفرات ميتا، من الراوتر (`ping -c 3`) | 56.1 / 88.3 / 96.7 / 98.7 ms |
| مواقع سيرفرات ميتا (من `ipinfo.io`) | باليرمو إيطاليا · زيورخ سويسرا · دوسلدورف ألمانيا · بروكسل بلجيكا |
| عدد المسارات | 23 IPv4 + 2 IPv6 في الجدول 100 |
| واجهات WireGuard | 0 |

## الحدود (اقرأها)

- **وجهات ميتا فقط.** التصميم كله مقيّد بقائمة بادئات AS32934، وباقي التطبيقات ما لها علاقة.
- يخدم الأجهزة اللي خلف جسور الشبكة (`br-lan` و`br-iot` في الإعداد الأصلي).
- مجرَّب مع مشغّل واحد (`stc`). المشغّلون غيرهم قد يحتاجون استراتيجية تمويه مختلفة.
- قائمة البادئات **ثابتة**. لو تغيّرت نطاقات ميتا، عدّل `config/sing-box.json` و`scripts/wa-bypass-run.sh` — القائمة الحالية هي مجموعة AS32934 الرسمية.
- **ByeDPI فيه تسريب اتصالات.** في التشغيل الأصلي كان عدد مقابس `CLOSE_WAIT` يزيد لين وصل `ciadpi` سقف الاتصالات وصار يرفض طلبات SOCKS (`socks5: request rejected, code=1`). لذلك الحارس موجود: عند 2048 مقبضًا (أو أي زيادة في الرفض) يعيد تشغيل `ciadpi` عبر `procd`.
- **مو أداة خصوصية.** ما يغيّر الآي بي ولا يضيف تشفيرًا — التشفير طرفًا لطرف حق واتساب كما هو، والتمويه يغيّر شكل وترتيب أول الحزم فقط.

## ملاحظات أمنية

- `ciadpi` يسمع على **127.0.0.1:1080 فقط** (`--ip 127.0.0.1`) ويشتغل باسم `nobody` — ما يقدر أي جهاز على الشبكة يوصل منفذ SOCKS، والبرنامج بلا صلاحيات root.
- قاعدة جدار ترفض `lan → 1080` كطبقة ثانية.
- لا شيء آخر يستمع: الخدمة الشبكية الوحيدة اللي تضيفها هذه الطريقة هي منفذ SOCKS المحلي نفسه.

## الإزالة

```sh
sh scripts/uninstall.sh
```

(يوقف الخدمة ويعطّلها، ويحذف الملفات وسطور الكرون وقاعدة التوجيه، ويشيل `wa-tun` من منطقة الجدار؛ وإعداد `wgclient*` القديم ما يُلمس — أرجعه إذا تبي حالتك السابقة.)

## المصادر

- [hufrea/byedpi](https://github.com/hufrea/byedpi) — ByeDPI · `ciadpi`
- [spvkgn/ByeDPI-OpenWrt](https://github.com/spvkgn/ByeDPI-OpenWrt) — حزم OpenWrt
- [SagerNet/sing-box](https://github.com/SagerNet/sing-box) — sing-box
- [OpenWrt](https://openwrt.org) — منصة الراوتر

## الترخيص

[MIT](LICENSE)
