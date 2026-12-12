#!/bin/sh
# step2: local mods, started at the end of /script/start_main_service.sh
# Network settings suited to a one-hop Wi-Fi link on a 128 MB box (vendor values are in /etc/init.d/rcS).
echo 1 > /proc/sys/net/ipv4/tcp_sack
echo 0 > /proc/sys/net/ipv4/tcp_tw_recycle
echo "6144 8192 12288" > /proc/sys/net/ipv4/tcp_mem
echo 4194304 > /proc/sys/net/core/rmem_max
echo 4194304 > /proc/sys/net/core/wmem_max
echo 262144 > /proc/sys/net/core/rmem_default
echo 262144 > /proc/sys/net/core/wmem_default
echo "4096 87380 4194304" > /proc/sys/net/ipv4/tcp_rmem
echo "4096 65536 4194304" > /proc/sys/net/ipv4/tcp_wmem
echo 2000 > /proc/sys/net/core/netdev_max_backlog
# Light heat protection in place of cpu_UsageRate.sh
/script/thermal_guard.sh &
test -x /script/blackbox.sh && /script/blackbox.sh >/dev/null 2>&1 &
test -x /script/bench_mode.sh && /script/bench_mode.sh >/dev/null 2>&1 &
test -x /script/idle_tune.sh && /script/idle_tune.sh >/dev/null 2>&1 &
