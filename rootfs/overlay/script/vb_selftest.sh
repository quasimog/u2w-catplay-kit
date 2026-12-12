#!/bin/sh
# self-test. Run on the dongle: sh /script/vb_selftest.sh
# Prints PASS / WARN / FAIL per check; a summary copy goes to /script/blackbox/vb_selftest.log.
# Reads only; changes nothing.
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
OUT=/tmp/vb_selftest.txt; : > $OUT
p=0; w=0; f=0
up() { read u r < /proc/uptime; echo ${u%.*}; }
ok()   { echo "PASS  $*" | tee -a $OUT; p=$((p+1)); }
warn() { echo "WARN  $*" | tee -a $OUT; w=$((w+1)); }
bad()  { echo "FAIL  $*" | tee -a $OUT; f=$((f+1)); }
chk()  { d="$1"; shift; if eval "$@" >/dev/null 2>&1; then ok "$d"; else bad "$d"; fi; }
run()  { ps | grep -v grep | grep -q "$1"; }
C=/tmp/cp; U=ci_hdrc.1; RS=/sys/class/usb_role/$U-role-switch/role
BENCH=$(cat /tmp/bench_mode_active 2>/dev/null)
echo "== kit self-test at uptime $(up)s, $(cat /etc/battlecat_version 2>/dev/null | cut -c1-60)" | tee -a $OUT
[ -n "$BENCH" ] && echo "   (bench mode is on: $BENCH; CatPlay is stopped on purpose, so CatPlay checks are skipped)" | tee -a $OUT

echo "-- identity and version" | tee -a $OUT
chk "software version file is a date stamp ($(cat /etc/software_version))" "grep -qE '^[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[0-9]{4}$' /etc/software_version"
chk "kit version label present" "[ -s /etc/battlecat_version ]"
chk "uuid_sign present" "[ -s /etc/uuid_sign ]"
chk "kernel is 6.18.37" "[ \"\$(uname -r)\" = 6.18.37 ]"

echo "-- USB role switch (the vB change)" | tee -a $OUT
chk "car plug has CatPlay's role switch ($RS)" "[ -e $RS ]"
chk "other port has a role switch too" "[ -e /sys/class/usb_role/ci_hdrc.0-role-switch/role ]"
chk "car plug is NOT in the old hand-off (OTG FSM) mode" "[ ! -e /sys/devices/platform/soc/2100000.bus/2184200.usb/$U/inputs/b_bus_req ]"
r=$(cat $RS 2>/dev/null); case "$r" in device|host) ok "car plug role is '$r'";; *) bad "car plug role is '$r' (want device or host)";; esac
chk "debug file system still there (needed since 1.0.2)" "[ -d /sys/kernel/debug ]"

echo "-- Wi-Fi hotspot" | tee -a $OUT
chk "wlan0 exists" "[ -e /sys/class/net/wlan0 ]"
chk "wlan0 has 192.168.50.2" "ifconfig wlan0 | grep -q 'addr:192.168.50.2'"
chk "hostapd (hotspot) running" "run hostapd"
chk "udhcpd (hands out addresses) running" "run 'udhcpd'"
chk "SSH server running (way in over Wi-Fi)" "run dropbear"

echo "-- Bluetooth" | tee -a $OUT
chk "hci0 exists" "hciconfig hci0"
want=$(cat /script/bt_addr 2>/dev/null | tr a-z A-Z)
have=$(hciconfig hci0 2>/dev/null | sed -n 's/.*BD Address: \([0-9A-F:]*\).*/\1/p')
[ -n "$want" ] && [ "$want" = "$have" ] && ok "Bluetooth address is the usual one" || bad "Bluetooth address differs from the usual one"
chk "Carlinkit's Bluetooth program is gone (bluetoothDaemon not running)" "! run bluetoothDaemon"
if [ -z "$BENCH" ]; then
  chk "message bus (Alpine dbus-daemon) running" "[ -f $C/dbus.pid ] && kill -0 \$(cat $C/dbus.pid)"
  chk "BlueZ 5 bluetoothd running" "[ -f $C/bluetoothd.pid ] && kill -0 \$(cat $C/bluetoothd.pid)"
  chk "hci0 is UP (powered by BlueZ 5)" "hciconfig hci0 | grep -q 'UP RUNNING'"
  n=$(hciconfig hci0 name 2>/dev/null | sed -n "s/.*Name: '\(.*\)'/\1/p"); [ "$n" = "$(cat /etc/bluetooth_name)" ] && ok "Bluetooth name is '$n'" || warn "Bluetooth name is '$n' (want '$(cat /etc/bluetooth_name)')"
fi

echo "-- CatPlay" | tee -a $OUT
chk "CatPlay files on flash (images or packed)" "{ [ -s /usr/lib/catplay/catplay.sqfs ] && [ -s /usr/lib/catplay/btkit.sqfs ]; } || { [ -s /usr/lib/catplay/catplay_c2a.lzma ] && [ -s /usr/lib/catplay/alpine.tar.lzma ]; }"
chk "CatPlay ready (unpacked or image) and fingerprints match" "cd $C && md5sum -c /usr/lib/catplay/md5sums"
chk "CatPlay's USB drivers are on flash" "[ -e /lib/modules/\$(uname -r)/extra/g_iphone.ko ] && [ -e /lib/modules/\$(uname -r)/extra/iap2_char.ko ]"
chk "the old built-in USB driver is not in the module tree" "! find /lib/modules/\$(uname -r)/kernel -name g_iphone.ko | grep -q ."
chk "MFi chip bus present (i2c-1)" "[ -e /dev/i2c-1 ]"
if [ -z "$BENCH" ]; then
  chk "CatPlay running" "[ -f $C/catplay.pid ] && kill -0 \$(cat $C/catplay.pid)"
  chk "launcher (restarts CatPlay if needed) running" "[ -f $C/supervisor.pid ] && kill -0 \$(cat $C/supervisor.pid)"
  chk "CatPlay's USB drivers loaded" "lsmod | grep -q '^g_iphone ' && lsmod | grep -q '^iap2_char '"
  fn=$(cat /sys/class/udc/$U/function 2>/dev/null); [ -n "$fn" ] && ok "CatPlay's fake-iPhone gadget is on the car plug ($fn)" || bad "no gadget on the car plug"
  rs=$(cat $C/restarts 2>/dev/null || echo 0); [ "$rs" -eq 0 ] && ok "CatPlay has not crashed this boot" || warn "CatPlay restarted $rs time(s) this boot"
  LG=$C/catplay.log
  tr -d '\033' < $LG 2>/dev/null | sed 's/\[[0-9;]*m//g' > /tmp/vb_cp.log
  st=$(grep -o 'Progressing -> [A-Za-z]*' /tmp/vb_cp.log | tail -n 1 | sed 's/Progressing -> //'); echo "      CatPlay's latest state: ${st:-none}" | tee -a $OUT
  grep -q 'WaitingForCar\|Car[A-Z]\|Connected\|Streaming' /tmp/vb_cp.log && ok "CatPlay got as far as waiting for (or talking to) the car" || bad "CatPlay never reached 'waiting for the car'"
  grep -qi 'role switch.*-2\|cannot open role switch' /tmp/vb_cp.log && bad "CatPlay could not find the role switch" || ok "no role-switch errors from CatPlay"
  dmesg | grep -q 'cannot open role switch' && bad "kernel log: CatPlay driver could not open the role switch" || ok "kernel log: role switch opened fine"
  grep -qi 'mfi.*\(error\|fail\)' /tmp/vb_cp.log && bad "MFi (Apple authentication chip) errors in CatPlay's log" || ok "no MFi errors in CatPlay's log"
  e=$(grep -c 'ERROR' /tmp/vb_cp.log); [ "$e" -eq 0 ] && ok "no ERROR lines in CatPlay's log" || warn "$e ERROR line(s) in CatPlay's log (last: $(grep ERROR /tmp/vb_cp.log | tail -n 1 | cut -c1-140))"
  ws=$(grep -o 'server_wireless.*Progressing -> [A-Za-z]*' /tmp/vb_cp.log | tail -n 1 | sed 's/.*Progressing -> //'); echo "      wireless side state: ${ws:-none}" | tee -a $OUT
  case "$ws" in WaitingForBluetooth|Initial|"") bad "wireless side stuck before Bluetooth (iPhone can't find the dongle)";; *) ok "wireless side got past Bluetooth ($ws)";; esac
  grep -q "Found BT addr" /tmp/vb_cp.log && ok "CatPlay reached BlueZ over the message bus" || bad "CatPlay never reached BlueZ over the message bus"
  grep -q "Starting advertisement of Bonjour" /tmp/vb_cp.log && ok "CatPlay is announcing wireless CarPlay on Wi-Fi" || bad "CatPlay is not announcing wireless CarPlay on Wi-Fi"
fi

echo "-- Carlinkit's CarPlay programs (replaced in vB)" | tee -a $OUT
for x in ARMadb-driver fakeiOSDevice AppleCarPlay ARMiPhoneIAP2 mdnsd; do chk "$x not running" "! run $x"; done

echo "-- safety nets and bench mode" | tee -a $OUT
chk "bench mode watcher is v5-v7" "grep -qE 'v[567] \(1.0.2vB' /script/bench_mode.sh"
[ -n "$BENCH" ] && ok "bench mode active ($BENCH)" || { run bench_mode.sh && ok "bench mode watcher running" || warn "bench mode watcher not running"; }
chk "screen safety net (ui_guard) off in vB" "! grep -q '^test -x /script/ui_guard.sh' /script/custom_late.sh"
chk "step-11 safety net (s11_guard) off in vB" "! grep -q '^test -x /script/s11_guard.sh' /script/custom_late.sh"

echo "-- health" | tee -a $OUT
chk "root file system is JFFS2 and writable" "grep -q ' / jffs2 rw' /proc/mounts"
fr=$(df / | awk 'NR==2{print $4}'); [ "$fr" -ge 500 ] && ok "flash free: ${fr} KB" || warn "flash free only ${fr} KB"
mf=$(free | awk '/Mem/{print $4}'); [ "$mf" -ge 15000 ] && ok "RAM free: ${mf} KB" || warn "RAM free only ${mf} KB"
tf=$(df /tmp | awk 'NR==2{print $4}'); [ "$tf" -ge 10000 ] && ok "RAM disk (/tmp) free: ${tf} KB" || warn "/tmp free only ${tf} KB"
tc=$(cat /sys/class/thermal/thermal_zone0/temp 2>/dev/null); [ -n "$tc" ] && { [ $tc -lt 85000 ] && ok "chip temperature $((tc/1000)) C" || warn "chip temperature $((tc/1000)) C"; }
echo "      load: $(cat /proc/loadavg)" | tee -a $OUT
dmesg | grep -qi 'jffs2.*\(error\|corrupt\)' && bad "flash file system errors in kernel log" || ok "no flash file system errors"
dmesg | grep -qiE 'Oops|BUG:|Kernel panic|Unable to handle' && bad "kernel crash messages in log" || ok "no kernel crash messages"
for g in $(ls /script/orig_*/FALLBACK_USED 2>/dev/null); do warn "a safety net acted: $g ($(cat $g))"; done

echo "== $p passed, $w warnings, $f failed" | tee -a $OUT
mkdir -p /script/blackbox; { echo "$(date) uptime $(up)s: $p pass $w warn $f fail"; grep -E '^(FAIL|WARN)' $OUT; } >> /script/blackbox/vb_selftest.log
L=/script/blackbox/vb_selftest.log; [ $(wc -c < $L) -gt 16384 ] && tail -n 80 $L > $L.n && mv $L.n $L
exit $f
