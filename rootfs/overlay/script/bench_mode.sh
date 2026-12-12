#!/bin/sh
# kit bench mode v7 (1.0.2vB): v7 removes CatPlay's fake-iPhone device (/sys/class/iphone/remove) before
# unloading its driver; in v6 the device kept the driver busy (rmmod: Resource temporarily unavailable).
# v6: logs every step, stops CatPlay
# for certain (kill -9, waits), never reboots on a failed switch (puts CatPlay back instead).
# (v5 header follows)
# kit bench mode v5 (1.0.2vB, CatPlay + USB role switch). Started by /script/custom_late.sh at every boot.
# Turns the USB plug into the "kit Bench" serial + network link (ssh root@192.168.77.1) for the Mac.
# Two ways in:
#  1. knock: the Mac's firmware-work/tools/bench_knock.py sends vendor request 0x42 value 0xBC47 to the
#     dongle's iPhone gadget (CatPlay's driver logs "iPhone: setup bmReq=0x40 bReq=0x42 wValue=0xbc47").
#     A car never sends it. Switches at >= 40 s uptime, unless CatPlay already has a car session (role = host).
#  2. safety net (new in v5; 2.0d: sooner): if CatPlay's USB gadget is not on the plug at all for 30 s straight
#     after 60 s uptime (CatPlay failed; it is normally there by 11 s), the plug becomes the bench link anyway, so the Mac can always get in.
#     In this case it does not reboot when nothing is plugged in (so a car doesn't loop).
# vB difference from v4: the plug's role is set through /sys/class/usb_role (no real VBUS sensing), so
# the script sets "device" itself before taking the plug.
# Off switch: create /script/no_bench.
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
[ -e /script/no_bench ] && exit 0
L=/script/blackbox/bench_mode.log
mkdir -p /script/blackbox; [ -f $L ] && [ $(wc -c < $L) -gt 8192 ] && tail -n 40 $L > $L.new && mv $L.new $L
UDC=ci_hdrc.1
ST=/sys/class/udc/$UDC/state
RS=/sys/class/usb_role/$UDC-role-switch/role
up() { read u r < /proc/uptime; echo ${u%.*}; }
say() { echo "$(up)s $*" >> $L; }
role() { cat $RS 2>/dev/null; }
gadget() { cat /sys/class/udc/$UDC/function 2>/dev/null; }

say "bench mode watcher v7 (vB) started"
sleep 20
why=""; nog=0
while true; do
  now=$(up); st=$(cat $ST 2>/dev/null)
  [ "$(role)" = host ] && { say "CatPlay switched the plug to host (car session): staying in car mode for this boot"; exit 0; }
  knock=$(dmesg | grep "bReq=0x42 wValue=0xbc47" | tail -n 1 | sed 's/^\[ *\([0-9]*\).*/\1/')
  if [ -n "$knock" ] && [ $((now - knock)) -le 20 ]; then
    say "knock from the Mac's bench tool received (usb=$st)"
    [ $now -lt 40 ] && sleep $((40 - now))
    [ "$(role)" = host ] && { say "car session started meanwhile: staying in car mode"; exit 0; }
    why=knock; break
  fi
  if [ $now -ge 60 ] && [ -z "$(gadget)" ]; then
    [ $nog -eq 0 ] && say "no CatPlay gadget on the plug (role=$(role)): watching 30 s"
    nog=$((nog + 3))
  else nog=0; fi
  [ $nog -ge 30 ] && { why=safetynet; break; }
  sleep 3
done

say "switching to bench mode ($why)"
echo "bench $why" > /tmp/bench_mode_active
back_to_car() { say "bench switch FAILED ($1): putting CatPlay back (no reboot)"; cd /; rm -f /tmp/bench_mode_active; rmdir /tmp/cfg/usb_gadget/bc/configs/c.1/strings/0x409 2>/dev/null; /script/catplay_run.sh run >/dev/null 2>&1 & exit 1; }
kill -9 $(cat /tmp/cp/supervisor.pid 2>/dev/null) 2>/dev/null
n=0; while pidof catplay_c2a >/dev/null && [ $n -lt 10 ]; do killall -9 catplay_c2a 2>/dev/null; sleep 1; n=$((n+1)); done
pidof catplay_c2a >/dev/null && say "CatPlay still running after 10 s" || say "CatPlay stopped"
for d in /sys/class/iphone/*; do n=${d##*/}; case $n in create|remove) ;; *) [ -d "$d" ] && { echo "$n" > /sys/class/iphone/remove 2>>$L; say "removed CatPlay device '$n'"; };; esac; done
sleep 1
for t in 1 2 3; do for m in g_iphone iap2_hid iap2_scan iap2_usb_bulk iap2_char; do lsmod | grep -q "^$m " && rmmod $m 2>>$L; done; lsmod | grep -qE "^(g_iphone|iap2_)" || break; sleep 1; done
say "USB drivers left: $(lsmod | grep -E '^(g_iphone|iap2_)' | awk '{print $1}' | tr '\n' ' ')"
lsmod | grep -q "^g_iphone " && back_to_car "CatPlay's driver would not unload"
say "plug function now '$(gadget)', role $(role)"
echo device > $RS 2>>$L; say "role now $(role)"
mkdir -p /tmp/cfg; grep -q " /tmp/cfg " /proc/mounts || mount -t configfs none /tmp/cfg
G=/tmp/cfg/usb_gadget/bc
mkdir -p $G 2>>$L && cd $G || back_to_car "configfs not available"
echo 0x1d6b > idVendor; echo 0x0103 > idProduct
echo 0xEF > bDeviceClass; echo 0x02 > bDeviceSubClass; echo 0x01 > bDeviceProtocol; echo 0x0200 > bcdUSB
mkdir -p strings/0x409; echo "u2w-catplay-kit" > strings/0x409/manufacturer; echo "CatPlay kit bench" > strings/0x409/product; echo 0001 > strings/0x409/serialnumber
mkdir -p functions/acm.usb0 configs/c.1/strings/0x409
echo "serial" > configs/c.1/strings/0x409/configuration; echo 250 > configs/c.1/MaxPower
[ -e configs/c.1/acm.usb0 ] || ln -s $G/functions/acm.usb0 configs/c.1/
if mkdir -p functions/ncm.usb0 2>/dev/null; then
  echo 02:bc:77:00:00:01 > functions/ncm.usb0/dev_addr; echo 02:bc:77:00:00:02 > functions/ncm.usb0/host_addr
  [ -e configs/c.1/ncm.usb0 ] || ln -s $G/functions/ncm.usb0 configs/c.1/
fi
tries=0
while [ "$(cat UDC)" != "$UDC" ] && [ $tries -lt 5 ]; do echo $UDC > UDC 2>>$L; sleep 2; tries=$((tries+1)); done
[ "$(cat UDC)" = "$UDC" ] || back_to_car "could not take the USB plug (function now '$(gadget)')"
echo device > $RS 2>/dev/null
say "bench mode on: serial command line on the USB plug (role $(role))"
NIF=$(cat functions/ncm.usb0/ifname 2>/dev/null)
if [ -n "$NIF" ] && [ -e /sys/class/net/$NIF ]; then
  ifconfig $NIF 192.168.77.1 netmask 255.255.255.0 up
  printf 'start 192.168.77.2\nend 192.168.77.2\ninterface %s\nmax_leases 1\nlease_file /tmp/bench_leases\npidfile /tmp/bench_udhcpd.pid\noption subnet 255.255.255.0\noption lease 86400\n' $NIF > /tmp/bench_udhcpd.conf
  touch /tmp/bench_leases; udhcpd /tmp/bench_udhcpd.conf
  say "bench mode network on $NIF: ssh root@192.168.77.1"
else say "bench mode network not available (serial only)"; fi
setsid sh -c 'while true; do (stty -echo -onlcr 2>/dev/null; exec cat) </dev/ttyGS0 | sh >/dev/ttyGS0 2>&1; sleep 1; done' </dev/null >/dev/null 2>&1 &

# knock mode: back to normal (reboot) once the computer lets go. Safety-net mode: stay (no reboot loop in a car).
[ "$why" = knock ] || exit 0
sleep 10; gone=0
while true; do
  st=$(cat $ST 2>/dev/null)
  if [ "$st" = configured ]; then gone=0; else gone=$((gone + 2)); fi
  [ $gone -ge 6 ] && { say "computer let go of the plug (usb=$st): rebooting into normal mode"; sync; reboot; exit 0; }
  sleep 2
done
