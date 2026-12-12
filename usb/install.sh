#!/bin/sh
# BattleCat USB installer, part 2: runs ON THE DONGLE as root, started by once.sh from Carlinkit's USB updater.
# Uses the dongle's own flash as the base, so its identity (uuid_sign, hotspot name and password, addresses) stays.
#   1. checks the stick files, the hardware and the parts the kit needs     (any problem: stop, nothing written)
#   2. stops Carlinkit's programs, makes / read-only, copies the whole flash to RAM
#   3. saves that copy to the stick as a backup and checks it                (problem: stop, nothing written)
#   4. builds the BattleCat file system in RAM from the dongle's own one     (problem: stop, nothing written)
#   5. writes kernel, file system and bootloader; reads each back; on any mismatch puts the old flash back
#   6. restarts into BattleCat
# Green light blinking = working, leave it alone. Red light on = stopped (the log on the stick says why); the
# dongle then restarts into its old firmware. Log: battlecat/install-log.txt on the stick.
# Test mode (for the kit's own checks under emulation): BC_TEST=1 does steps 1 and 4 only, building from the copy in
# $BC_SRC, and saves the packed file system in the stick dir.
S=${BC_STICK:-/mnt/UPAN/battlecat}
W=/tmp/bc
LOG=$S/install-log.txt
mkdir -p $W/bin
# our own RAM copy of busybox and libc: the file system on flash gets replaced under us
if [ ! -x $W/bin/busybox ]; then
  cp -L /bin/busybox $W/bin/busybox && cp -L /lib/ld-linux.so.3 /lib/libc.so.6 /lib/libm.so.6 /lib/libresolv.so.2 $W/bin/ || exit 1
fi
B() { $W/bin/ld-linux.so.3 --library-path $W/bin $W/bin/busybox "$@"; }
MK() { $W/mk/lib/ld-musl-armhf.so.1 --library-path $W/mk/lib $W/mk/mkfs.jffs2 "$@"; }
say() { echo "$(B cut -d' ' -f1 /proc/uptime)s $*" >> $LOG; echo "BattleCat: $*" > /dev/console 2>/dev/null; B sync; }
led() { [ -n "$BC_TEST" ] && return; for g in 2 9; do [ -e /sys/class/gpio/gpio$g ] || echo $g > /sys/class/gpio/export 2>/dev/null
        echo out > /sys/class/gpio/gpio$g/direction 2>/dev/null; done; echo $1 > /sys/class/gpio/gpio2/value; echo $2 > /sys/class/gpio/gpio9/value; }  # 0 = on
blink_start() { [ -n "$BC_TEST" ] && return; B touch $W/blink
  ( while [ -e $W/blink ]; do led 1 0; B sleep 0.4; led 1 1; B sleep 0.4; done ) & }
blink_stop() { B rm -f $W/blink; B sleep 1; }
WROTE=0
stop() {  # stop before anything was written: say why, show red, restart into the old firmware
  say "STOPPED: $*"; blink_stop; led 0 1
  [ -n "$BC_TEST" ] && exit 1
  say "nothing was written; restarting into the old firmware in 20 s"; B sleep 20; B sync; B reboot -f; exit 1
}

say "==== BattleCat USB installer $(B cat $S/VERSION 2>/dev/null)"
[ -n "$BC_TEST" ] || B killall -9 colorLightDaemon 2>/dev/null   # Carlinkit's light program blinks too: the light is ours from here
blink_start

# ---- 1. checks ----
cd $S || stop "no battlecat folder on the stick"
B sha256sum -c SHA256SUMS > $W/sums.log 2>&1 || { B grep -v ': OK$' $W/sums.log >> $LOG; stop "stick files damaged: copy the BattleCat folder again"; }
say "stick files ok"
. $S/kit.txt     # KR (kernel release), FWVER, P0_SIZE, P1_SIZE, P2_SIZE
[ -e /etc/battlecat_version ] && stop "this dongle already runs BattleCat"
say "dongle: Carlinkit $(B cat /etc/software_version 2>/dev/null), $(B cat /etc/box_product_type 2>/dev/null), kernel $(B uname -r)"
[ -s /lib/firmware/bcm/fw_bcm4354a1_ag_apsta.bin ] || stop "no Broadcom Wi-Fi chip files: this is not a Broadcom U2W (Realtek units: use ludwig-v's firmware)"
B ls /lib/firmware/bcm/*.hcd > /dev/null 2>&1 || stop "no Broadcom Bluetooth chip file (.hcd)"
[ -s /etc/uuid_sign ] || stop "no /etc/uuid_sign"
miss=""
for f in bin/busybox usr/sbin/hostapd usr/sbin/brcm_patchram_plus usr/sbin/hciattach etc/hostapd.conf etc/wifi_name; do
  [ -e /$f ] || miss="$miss /$f"; done
for c in hciconfig udhcpd; do
  [ -e /usr/sbin/$c ] || [ -e /usr/bin/$c ] || [ -e /sbin/$c ] || [ -e /bin/$c ] || miss="$miss $c"; done
[ -z "$miss" ] || stop "the dongle is missing parts BattleCat needs:$miss"
B grep -q '^ssid=' /etc/hostapd.conf && B grep -q '^wpa_passphrase=' /etc/hostapd.conf || stop "hotspot settings file has no name or password"
if [ -z "$BC_TEST" ]; then
  for n in 0 1 2; do eval want=\$P${n}_SIZE
    [ "$(B cat /sys/class/mtd/mtd$n/size)" = "$want" ] || stop "flash layout differs from a U2W (mtd$n)"; done
  free_kb=$(B df -k /mnt/UPAN | B awk 'NR==2{print $4}')
  [ "${free_kb:-0}" -gt 20000 ] || stop "the stick needs 20 MB free for the backup"
fi
say "hardware and parts ok"

# ---- 2 + 3. stop programs, copy flash, save backup ----
U0=$(B md5sum /etc/uuid_sign | B cut -c1-32)
if [ -z "$BC_TEST" ]; then
  B killall -9 ARMadb-driver ARMiPhoneIAP2 AppleCarPlay fakeiOSDevice ARMAndroidAuto ARMHiCar fakeAADevice fakeCarLifeDevice \
    iccoa boa hostapd udhcpd mdnsd bluetoothDaemon hcid hwSecret colorLightDaemon hfpd wpa_supplicant crond 2>/dev/null
  for p in phone_link_deamon.sh cpu_UsageRate.sh check_log_size.sh; do
    for pid in $(B ps | B grep "$p" | B grep -v grep | B awk '{print $1}'); do B kill -9 $pid 2>/dev/null; done; done
  B sync; B sleep 1; echo 3 > /proc/sys/vm/drop_caches
  B mount -o remount,size=100M /tmp 2>/dev/null   # RAM disk default is half the 128 MB; the build needs ~46 MB
  B mount -o remount,ro / || { B sleep 2; B sync; B mount -o remount,ro /; }
  B grep -q " / jffs2 ro" /proc/mounts || stop "could not make the file system read-only"
  say "Carlinkit programs stopped, file system read-only, RAM free $(B free | B awk '/Mem/{print $4}') KB"
  for n in 0 1 2; do B dd if=/dev/mtd$n of=$W/o$n bs=65536 2>/dev/null || stop "could not read mtd$n"; done
  for n in 0 1 2; do [ "$(B md5sum < /dev/mtd$n | B cut -c1-32)" = "$(B md5sum < $W/o$n | B cut -c1-32)" ] || stop "flash read twice gave different results (mtd$n)"; done
  BK=$S/backup-$(B cat /etc/software_version 2>/dev/null)-$(echo $U0 | B cut -c1-8).bin   # the id lets BattleCat restore only its own backup
  B cat $W/o0 $W/o1 $W/o2 > $BK && B sync || stop "could not write the backup to the stick"
  echo 3 > /proc/sys/vm/drop_caches
  [ "$(B md5sum < $BK | B cut -c1-32)" = "$(B cat $W/o0 $W/o1 $W/o2 | B md5sum | B cut -c1-32)" ] || stop "backup on the stick did not read back correctly"
  say "backup saved and checked: battlecat/$(B basename $BK) (keep it: it is the way back)"
fi

# ---- 4. build BattleCat's file system in RAM ----
[ -n "$BC_TEST" ] || [ "$(B awk '/^MemFree/{print $2}' /proc/meminfo)" -gt 36000 ] || stop "not enough free memory to build ($(B awk '/^MemFree/{print $2}' /proc/meminfo) KB)"
B mkdir -p $W/mk/lib $W/ro $W/root
B cp $S/mkfs/mkfs.jffs2 $W/mk/ && B cp $S/mkfs/lib/* $W/mk/lib/ || stop "could not copy the packing tool"
B chmod 755 $W/mk/mkfs.jffs2 $W/mk/lib/ld-musl-armhf.so.1
if [ -n "$BC_SRC" ]; then B cp -a $BC_SRC/. $W/root/ || stop "could not copy the test file system"
else
  B mount --bind / $W/ro || stop "could not see the file system"
  B cp -a $W/ro/. $W/root/ || { B umount $W/ro; stop "could not copy the file system to RAM (out of memory?)"; }
  B umount $W/ro
fi
R=$W/root
while read -r f; do [ -n "$f" ] && B rm -rf "$R/$f"; done < $S/remove.txt
for d in $R/lib/modules/*; do [ "$(B basename "$d")" = "$KR" ] || B rm -rf "$d"; done
B gunzip -c $S/payload.tar.gz | B tar x -C $R || stop "could not unpack BattleCat's files (out of memory?)"
# hotspot settings: drop the lines BattleCat sets, then add its values; the hotspot name and password stay
B sed -i -E '/^#?[[:space:]]*(wpa_pairwise|ieee80211ac|require_vht|ht_capab|country_code|disassoc_low_ack|dtim_period|wmm_ac_vo_aifs|wmm_ac_vo_cwmin|wmm_ac_vo_txop_limit)=/d' $R/etc/hostapd.conf
B cat $S/hostapd-add.txt >> $R/etc/hostapd.conf
[ -f $R/etc/riddle.conf ] && B sed -i -E 's/("UDiskPassThrough"[[:space:]]*:[[:space:]]*)1/\10/' $R/etc/riddle.conf
[ -e $R/etc/.custom_bluetooth_name ] && B cp $R/etc/bluetooth_name $R/etc/.custom_bluetooth_name
[ "$(B md5sum $R/etc/uuid_sign | B cut -c1-32)" = "$U0" ] || stop "identity file changed while building"
[ -f $R/lib/modules/$KR/modules.dep ] && [ -f $R/usr/lib/catplay/catplay.sqfs ] && [ -f $R/etc/battlecat_version ] || stop "BattleCat files missing after unpacking"
say "file system built ($(B du -sk $R | B cut -f1) KB); packing"
MK --little-endian --root=$R --eraseblock=0x10000 --pagesize=4096 --compression-mode=priority --pad=$P2_SIZE --output=$W/p2 \
  > $W/mkfs.log 2>&1 || { B tail -3 $W/mkfs.log >> $LOG; stop "packing failed (does it fit in the flash?)"; }
[ "$(B stat -c %s $W/p2)" = "$P2_SIZE" ] || stop "packed file system is $(B stat -c %s $W/p2) bytes, needs $P2_SIZE (too big for the flash?)"
B rm -rf $R
say "file system packed"
if [ -n "$BC_TEST" ]; then B cp $W/p2 $S/test-rootfs.jffs2; say "TEST: packed file system saved; stopping before the flash steps"; exit 0; fi
B dd if=$S/prerootfs.bin of=$W/p0 bs=65536 count=$((P0_SIZE / 65536)) 2>/dev/null
B dd if=$S/prerootfs.bin of=$W/p1 bs=65536 skip=$((P0_SIZE / 65536)) count=$((P1_SIZE / 65536)) 2>/dev/null
[ "$(B stat -c %s $W/p0)" = "$P0_SIZE" ] && [ "$(B stat -c %s $W/p1)" = "$P1_SIZE" ] || stop "bootloader/kernel file has the wrong size"

# ---- 5. write, read back, roll back on failure ----
say "writing the new firmware now: do not unplug the dongle"
write_one() {  # write_one <n> <file>; 0 when the flash matches
  n=$1; f=$2; want=$(B md5sum < $f | B cut -c1-32)
  for try in 1 2 3; do
    B dd if=$f of=/dev/mtdblock$n bs=65536 conv=fsync 2>/dev/null; B sync; B blockdev --flushbufs /dev/mtdblock$n 2>/dev/null
    got=$(B md5sum < /dev/mtd$n | B cut -c1-32)
    [ "$got" = "$want" ] && { say "mtd$n written and checked (try $try)"; return 0; }
    say "mtd$n check mismatch on try $try"
  done
  return 1
}
done_list=""
for n in 1 2 0; do
  WROTE=1
  if write_one $n $W/p$n; then done_list="$done_list $n"
  else
    say "FAILED on mtd$n: putting the old flash back"
    ok=1; for m in $done_list $n; do write_one $m $W/o$m || { ok=0; say "PUTTING BACK mtd$m ALSO FAILED"; }; done
    blink_stop; led 0 1
    if [ $ok = 1 ]; then say "old firmware restored and checked; restarting into it in 20 s"; B sleep 20; B reboot -f
    else say "FLASH IS IN A MIXED STATE. Do not unplug. The backup on this stick is the way back (SPI clip)."; fi
    exit 1
  fi
done
for f in /mnt/UPAN/*_Update.img; do [ -f "$f" ] && B mv "$f" "$f.done"; done   # so it does not run again
say "ALL THREE PARTS WRITTEN AND CHECKED. BattleCat is installed. Restarting now; you can remove the stick."
blink_stop; led 1 0; B sync; B sleep 2; B reboot -f
