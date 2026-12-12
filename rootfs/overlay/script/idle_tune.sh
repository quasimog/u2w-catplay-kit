#!/bin/sh
# step12: keep the processor out of its deepest sleep (LOW-POWER-IDLE, 2.1 ms to wake up) so Wi-Fi and USB
# data are handled at once. Started by /script/custom_late.sh at every boot.
# Heat safety net: at 85 C or more, deep sleep is allowed again (it cools the chip); below 75 C it goes off again.
# Changes are logged to /script/orig_step12/idle.log (only when something changes).
O=/script/orig_step12; LOG=$O/idle.log; T=/sys/class/thermal/thermal_zone0/temp
mkdir -p $O
up() { cut -d. -f1 /proc/uptime; }
S=""
for s in /sys/devices/system/cpu/cpu0/cpuidle/state*; do
  [ "$(cat $s/name 2>/dev/null)" = LOW-POWER-IDLE ] && S=$s
done
[ -n "$S" ] && [ -w $S/disable ] || { echo "boot $(up)s: no LOW-POWER-IDLE state found, doing nothing" >> $LOG; exit 0; }
set_off() { echo $1 > $S/disable; echo "$(up)s deep sleep $([ $1 = 1 ] && echo OFF || echo ON) (temp $(( $(cat $T) / 1000 ))C)" >> $LOG; }
set_off 1
while true; do
  t=$(cat $T)
  d=$(cat $S/disable)
  if [ $t -ge 85000 ] && [ "$d" = 1 ]; then set_off 0
  elif [ $t -lt 75000 ] && [ "$d" = 0 ]; then set_off 1; fi
  sleep 30
done
