#!/bin/sh
# step2: caps CPU speed when hot (same steps as the vendor's cpu_UsageRate.sh), one check every 10 s.
F=/sys/devices/system/cpu/cpu0/cpufreq/scaling_max_freq
T=/sys/class/thermal/thermal_zone0/temp
cur=$(cat $F)
while true; do
  t=$(cat $T)
  if   [ $t -ge 100000 ]; then want=396000
  elif [ $t -ge  90000 ]; then want=528000
  elif [ $t -ge  80000 ]; then want=792000
  elif [ $t -lt  75000 ]; then want=900000
  else want=$cur; fi
  if [ "$want" != "$cur" ]; then echo $want > $F; cur=$want; fi
  sleep 10
done
