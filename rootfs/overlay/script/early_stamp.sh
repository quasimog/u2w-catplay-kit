#!/bin/sh
# step16 (2026-12-08): first thing at every power-up (called from /etc/init.d/rcS right after mdev).
# Records WHY the dongle started, from the i.MX6ULL reset-status register SRC_SRSR (0x020D8008), then clears it
# (write-1-to-clear) so the next power-up shows only its own cause. Counts every start, even ones that die before
# the black box begins at ~12 s. File: /script/blackbox/starts.log (last 60 lines). Remove: rm /script/early_stamp.sh
F=/script/blackbox/starts.log
mkdir -p /script/blackbox
r=$(/sbin/devmem 0x020D8008 2>/dev/null); v=$((${r:-0}))
c=""
[ $((v & 0x001)) -ne 0 ] && c="$c power-on"
[ $((v & 0x010)) -ne 0 ] && c="$c restart(watchdog/software)"
[ $((v & 0x008)) -ne 0 ] && c="$c reset-pin"
[ $((v & 0x004)) -ne 0 ] && c="$c security"
[ $((v & 0x080)) -ne 0 ] && c="$c watchdog3"
[ $((v & 0x100)) -ne 0 ] && c="$c over-temperature"
[ $((v & 0x060)) -ne 0 ] && c="$c jtag"
[ $v -ne 0 ] && /sbin/devmem 0x020D8008 32 $v 2>/dev/null
s=$(( $(tail -n 1 $F 2>/dev/null | sed -n 's/^start \([0-9]*\).*/\1/p') + 1 ))
echo "start $s at uptime $(cut -d' ' -f1 /proc/uptime)s reset=${r:-?}${c:- none}" >> $F
[ $(wc -l < $F) -gt 60 ] && { tail -n 60 $F > $F.t && mv $F.t $F; }
sync
