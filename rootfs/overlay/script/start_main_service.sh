#!/bin/sh
# start-up (replaces Carlinkit's start_main_service.sh; the 1.0.2 copy is kept as
# start_main_service.sh.1.0.2). Same Wi-Fi and Bluetooth bring-up as 1.0.2, then CatPlay instead of
# Carlinkit's CarPlay programs (ARMadb-driver, fakeiOSDevice, AppleCarPlay, bluetoothDaemon, mdnsd).
t() { echo "$(cut -d" " -f1 /proc/uptime)s T:$1" >> /tmp/newkernel.log; }
rm -f /dev/random; ln -s /dev/urandom /dev/random
echo y > /sys/module/printk/parameters/time
echo 4  > /proc/sys/kernel/printk
date -s "2020-01-02 `date +%T`"
t sms-start-vB
/script/init_gpio.sh &
mkdir -p /tmp/bin /tmp/lib /tmp/cp
# CatPlay first: 1.0.2's fake iPhone was on the car plug at ~7 s; vB's first try had it at ~16 s and the
# car kept resetting its USB port (power-ups of 15-30 s), so CatPlay is launched first and unpacks at high
# priority. (catplay_run.sh loads the USB drivers, unpacks CatPlay, starts it, and unpacks/starts BlueZ itself.)
/script/catplay_run.sh run > /tmp/cp/launcher.log 2>&1 &
t catplay-launched
# kit status light (2026-12-11): red/green LED shows the start-up stage; see firmware-work/led/README-bcstatus.txt
test -x /usr/bin/bcstatus && /usr/bin/bcstatus > /dev/null 2>&1 &
# vB speed: Wi-Fi/Bluetooth hardware and the hotspot start as soon as CatPlay is unpacked (they used to wait
# until CatPlay was running and finished at ~21 s). Starting them even earlier made CatPlay itself 3 s late
# (the processor is the limit while CatPlay unpacks), which risks the car's ~15 s USB patience.
# 3.1 test: CatPlay is a mounted image now (no unpacking), so Wi-Fi only waits for CatPlay's USB drivers.
n=0; while ! grep -q "CatPlay USB drivers loaded\|CatPlay image mounted\|CatPlay unpacked\|CatPlay started\|unpack failed" /tmp/cp/run.log 2>/dev/null && [ $n -lt 120 ]; do usleep 100000; n=$((n+1)); done
t catplay-unpacked
if [ -e /usr/sbin/riddleBoxCfg ]; then
	test -e /etc/riddle.conf || cp /etc/riddle_default.conf /etc/riddle.conf
fi
(
t wifi-bt-start
/script/init_bluetooth_wifi.sh
t wifi-bt-done
t hotspot-start
nice -n 10 /script/start_bluetooth_wifi.sh  # 3.1 test: hotspot start yields to CatPlay's own start-up
t hotspot-done
) > /tmp/cp/wifi_start.log 2>&1 &
WIFI=$!
n=0; while [ ! -s /tmp/cp/catplay.pid ] && [ $n -lt 80 ]; do usleep 250000; n=$((n+1)); done
t catplay-up
wait $WIFI
echo 3 > /proc/sys/vm/drop_caches
/script/check_log_size.sh &
test -x /script/custom_late.sh && /script/custom_late.sh &
