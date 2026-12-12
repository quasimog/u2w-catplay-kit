#!/bin/sh
# BattleCat: put this dongle's own backup back from a USB stick (started by update_box.sh when the stick has
# battlecat/RESTORE.txt). Only a backup made from THIS dongle is used: its name ends in the first 8 characters of
# this dongle's identity fingerprint (md5 of /etc/uuid_sign), as the USB installer names it.
# Green light blinking = working, leave it alone. Red light = stopped, nothing written (see battlecat/restore-log.txt).
# Every part is read back after writing; if one does not match, the BattleCat flash is put back.
S=/mnt/UPAN/battlecat
W=/tmp/bcr
LOG=$S/restore-log.txt
mkdir -p $W/bin
cp -L /bin/busybox $W/bin/busybox && cp -L /lib/ld-linux.so.3 /lib/libc.so.6 /lib/libm.so.6 /lib/libresolv.so.2 $W/bin/ || exit 1
B() { $W/bin/ld-linux.so.3 --library-path $W/bin $W/bin/busybox "$@"; }
say() { echo "$(B cut -d' ' -f1 /proc/uptime)s $*" >> $LOG; B sync; }
led() { for g in 2 9; do [ -e /sys/class/gpio/gpio$g ] || echo $g > /sys/class/gpio/export 2>/dev/null
        echo out > /sys/class/gpio/gpio$g/direction 2>/dev/null; done; echo $1 > /sys/class/gpio/gpio2/value; echo $2 > /sys/class/gpio/gpio9/value; }
B killall bcstatus 2>/dev/null; B touch $W/blink
( while [ -e $W/blink ]; do led 1 0; B sleep 0.4; led 1 1; B sleep 0.4; done ) &
stop() { say "STOPPED: $*"; B rm -f $W/blink; B sleep 1; led 0 1; B mv $S/RESTORE.txt $S/RESTORE.stopped 2>/dev/null
         say "nothing was written; restarting in 20 s"; B sleep 20; B reboot -f; exit 1; }

say "==== BattleCat restore from USB"
ID=$(B md5sum /etc/uuid_sign | B cut -c1-8)
BK=$(B ls $S/backup-*-$ID.bin 2>/dev/null | B tail -1)
[ -n "$BK" ] || stop "no backup from THIS dongle on the stick (looked for battlecat/backup-*-$ID.bin)"
[ "$(B stat -c %s $BK)" = 16777216 ] || stop "$(B basename $BK) is not a whole 16 MB backup"
[ "$(B dd if=$BK bs=65536 skip=56 count=1 2>/dev/null | B head -c 2 | B hexdump -v -e '1/1 "%02x"')" = 8519 ] || stop "$(B basename $BK) has no file system where one should be"
say "using $(B basename $BK)"

for p in blackbox.sh thermal_guard.sh idle_tune.sh check_log_size.sh bench_mode.sh catplay_run.sh; do
  for pid in $(B ps | B grep "$p" | B grep -v grep | B awk '{print $1}'); do B kill -9 $pid 2>/dev/null; done; done
for pf in /tmp/cp/supervisor.pid /tmp/cp/catplay.pid /tmp/cp/bluetoothd.pid /tmp/cp/dbus.pid; do [ -f $pf ] && B kill -9 $(B cat $pf) 2>/dev/null; done
B killall -9 hostapd udhcpd mdnsd dbus-daemon brcm_patchram_plus crond catplay_c2a bluetoothd 2>/dev/null
B sync; B sleep 1; echo 3 > /proc/sys/vm/drop_caches
B mount -o remount,ro / || { B sleep 2; B sync; B mount -o remount,ro /; }
B grep -q " / jffs2 ro" /proc/mounts || stop "could not make the file system read-only"
B dd if=$BK of=$W/p0 bs=65536 count=4 2>/dev/null
B dd if=$BK of=$W/p1 bs=65536 skip=4 count=52 2>/dev/null
B dd if=$BK of=$W/p2 bs=65536 skip=56 count=200 2>/dev/null
[ "$(B cat $W/p0 $W/p1 $W/p2 | B md5sum | B cut -c1-32)" = "$(B md5sum < $BK | B cut -c1-32)" ] || stop "could not read the backup from the stick"
for n in 0 1 2; do
  [ "$(B cat /sys/class/mtd/mtd$n/size)" = "$(B stat -c %s $W/p$n)" ] || stop "backup does not fit this flash (mtd$n)"
  B dd if=/dev/mtd$n of=$W/o$n bs=65536 2>/dev/null || stop "could not read mtd$n"
done
say "backup and current flash in RAM; writing now: do not unplug the dongle"
write_one() {
  n=$1; f=$2; want=$(B md5sum < $f | B cut -c1-32)
  for try in 1 2 3; do
    B dd if=$f of=/dev/mtdblock$n bs=65536 conv=fsync 2>/dev/null; B sync; B blockdev --flushbufs /dev/mtdblock$n 2>/dev/null
    [ "$(B md5sum < /dev/mtd$n | B cut -c1-32)" = "$want" ] && { say "mtd$n written and checked (try $try)"; return 0; }
    say "mtd$n check mismatch on try $try"
  done
  return 1
}
done_list=""
for n in 1 2 0; do
  if write_one $n $W/p$n; then done_list="$done_list $n"
  else
    say "FAILED on mtd$n: putting BattleCat back"
    ok=1; for m in $done_list $n; do write_one $m $W/o$m || { ok=0; say "PUTTING BACK mtd$m ALSO FAILED"; }; done
    B rm -f $W/blink; B sleep 1; led 0 1
    [ $ok = 1 ] && { say "BattleCat restored and checked; restarting in 20 s"; B sleep 20; B reboot -f; }
    say "FLASH IS IN A MIXED STATE. Do not unplug. Only a SPI clip and the backup can fix it now."; exit 1
  fi
done
B mv $S/RESTORE.txt $S/RESTORE.done 2>/dev/null
say "BACKUP PUT BACK AND CHECKED. Restarting into the old firmware; you can remove the stick."
B rm -f $W/blink; B sync; B sleep 2; B reboot -f
