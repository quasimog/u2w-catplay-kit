# Runs ON THE DONGLE from RAM (/tmp/nk), started by tools/flash.sh on your computer:
#   /tmp/nk/ld-linux.so.3 --library-path /tmp/nk /tmp/nk/busybox sh /tmp/nk/flash_on_dongle.sh dry|real
# Uses only its own RAM copy of busybox and libc, because the root file system on flash gets replaced.
# dry  = check everything, stop nothing, write nothing.
# real = check, stop the programs that write to flash, make / read-only, write kernel, rootfs, bootloader,
#        read each back and compare; on any failure put the old copies back; when all match, reboot.
MODE=$1
NK=/tmp/nk
B() { $NK/ld-linux.so.3 --library-path $NK $NK/busybox "$@"; }
. $NK/expected.txt        # IMG_MD5 P0_MD5 P1_MD5 P2_MD5 (from the Mac)
say() { echo "$(B cut -d. -f1 /proc/uptime)s $*"; }
fail() { say "STOP: $*"; exit 1; }

say "mode=$MODE"
[ "$(B md5sum $NK/img.bin | B cut -c1-32)" = "$IMG_MD5" ] || fail "image fingerprint wrong"
say "image fingerprint ok"
B dd if=$NK/img.bin of=$NK/p0 bs=65536 count=4 2>/dev/null
B dd if=$NK/img.bin of=$NK/p1 bs=65536 skip=4 count=52 2>/dev/null
B dd if=$NK/img.bin of=$NK/p2 bs=65536 skip=56 count=200 2>/dev/null
for n in 0 1 2; do
  eval want=\$P${n}_MD5
  [ "$(B md5sum $NK/p$n | B cut -c1-32)" = "$want" ] || fail "piece $n fingerprint wrong"
  [ "$(B cat /sys/class/mtd/mtd$n/size)" = "$(B stat -c %s $NK/p$n)" ] || fail "piece $n size does not match mtd$n"
done
B rm -f $NK/img.bin
say "pieces ok: p0 $(B stat -c %s $NK/p0) p1 $(B stat -c %s $NK/p1) p2 $(B stat -c %s $NK/p2) bytes"
for n in 0 1 2; do B dd if=/dev/mtd$n of=$NK/o$n bs=65536 2>/dev/null; done
say "current flash copied to RAM for rollback: $(B md5sum $NK/o0 $NK/o1 $NK/o2 | B cut -c1-32 | B tr '\n' ' ')"
B grep -q " / jffs2 rw" /proc/mounts && say "root is read-write now (will be made read-only)"
say "RAM free: $(B free | B awk '/Mem/{print $4}') KB"
if [ "$MODE" != real ]; then say "DRY RUN OK: nothing stopped, nothing written"; exit 0; fi

# ---- real ----
for p in blackbox.sh thermal_guard.sh idle_tune.sh check_log_size.sh bench_mode.sh nk_status.sh ui_guard.sh catplay_run.sh; do
  for pid in $(B ps | B grep "$p" | B grep -v grep | B awk '{print $1}'); do B kill -9 $pid 2>/dev/null; done
done
for pf in /tmp/cp/supervisor.pid /tmp/cp/catplay.pid /tmp/cp/bluetoothd.pid /tmp/cp/dbus.pid; do [ -f $pf ] && B kill -9 $(B cat $pf) 2>/dev/null; done   # CatPlay, BlueZ 5, its message bus
B killall -9 boa hostapd udhcpd mdnsd bluetoothDaemon hcid hwSecret colorLightDaemon dbus-daemon brcm_patchram_plus crond ARMadb-driver fakeiOSDevice ARMiPhoneIAP2 AppleCarPlay 2>/dev/null
B sync; B sleep 1
B mount -o remount,ro / || { B sleep 2; B sync; B mount -o remount,ro /; }
B grep -q " / jffs2 ro" /proc/mounts || fail "could not make the root file system read-only; nothing written"
say "programs stopped, root read-only"

write_one() {  # write_one <n> <file> ; returns 0 when flash matches
  n=$1; f=$2; want=$(B md5sum $f | B cut -c1-32)
  for try in 1 2 3; do
    B dd if=$f of=/dev/mtdblock$n bs=65536 conv=fsync 2>/dev/null; B sync; B blockdev --flushbufs /dev/mtdblock$n 2>/dev/null
    got=$(B md5sum /dev/mtd$n | B cut -c1-32)
    [ "$got" = "$want" ] && { say "mtd$n written and verified (try $try)"; return 0; }
    say "mtd$n verify mismatch on try $try ($got)"
  done
  return 1
}
done_list=""
for n in 1 2 0; do
  if write_one $n $NK/p$n; then done_list="$done_list $n"
  else
    say "FAILED on mtd$n: putting the old flash back"
    for m in $done_list $n; do write_one $m $NK/o$m || say "ROLLBACK OF mtd$m ALSO FAILED"; done
    fail "new image not installed; old one restored (reboot by hand after checking)"
  fi
done
say "ALL THREE VERIFIED. Rebooting into the new firmware. Do not unplug during the first start-up."
B sync; B sleep 2; B reboot -f
