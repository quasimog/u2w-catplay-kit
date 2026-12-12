#!/usr/bin/env bash
# Write a kit image to the dongle over ssh. Every piece is checked before and after writing; if a write fails
# the old flash is put back from a RAM copy. Make a dump first (tools/dump.sh) and keep it.
#   tools/flash.sh dry  build/out/u2w-catplay-X.bin    copy + check everything on the dongle, write nothing
#   tools/flash.sh real build/out/u2w-catplay-X.bin    the same, then write flash and reboot
set -euo pipefail
H=$(cd "$(dirname "$0")" && pwd); . "$H/common.sh"
MODE=${1:-}; IMG=${2:-}
{ [ "$MODE" = dry ] || [ "$MODE" = real ]; } && [ -f "$IMG" ] || { sed -n 2,6p "$0"; exit 1; }
[ "$(wc -c < "$IMG" | tr -d ' ')" = 16777216 ] || { echo "not a 16 MiB image" >&2; exit 1; }
push() { r "cat > $2" < "$1"; [ "$(r "md5sum $2" </dev/null | cut -c1-32)" = "$(md "$1")" ] || { echo "copy of $1 failed its check" >&2; exit 1; }; echo "copied $(basename "$1") ok"; }
S=$(mktemp -d); trap 'rm -rf "$S"' EXIT
dd if="$IMG" of=$S/p0 bs=65536 count=4 2>/dev/null; dd if="$IMG" of=$S/p1 bs=65536 skip=4 count=52 2>/dev/null; dd if="$IMG" of=$S/p2 bs=65536 skip=56 count=200 2>/dev/null
printf 'IMG_MD5=%s\nP0_MD5=%s\nP1_MD5=%s\nP2_MD5=%s\n' $(md "$IMG") $(md $S/p0) $(md $S/p1) $(md $S/p2) > $S/expected.txt
echo "== 1. dongle"; r 'cat /proc/uptime; uname -r; cat /etc/software_version; echo' </dev/null
echo "== 2. RAM copies of busybox + libc"
r 'mkdir -p /tmp/nk && rm -f /tmp/nk/p? /tmp/nk/o? /tmp/nk/img.bin && cp -L /bin/busybox /tmp/nk/busybox && cp -L /lib/ld-linux.so.3 /tmp/nk/ld-linux.so.3 && cp -L /lib/libc.so.6 /lib/libm.so.6 /lib/libresolv.so.2 /tmp/nk/ && /tmp/nk/ld-linux.so.3 --library-path /tmp/nk /tmp/nk/busybox echo "ram busybox ok"' </dev/null
echo "== 3. scripts"; push "$H/flash_on_dongle.sh" /tmp/nk/flash_on_dongle.sh; push $S/expected.txt /tmp/nk/expected.txt
echo "== 4. image (16 MiB)"; push "$IMG" /tmp/nk/img.bin
if [ "$MODE" = real ]; then
  read -r -p "Write the new firmware now? Do not unplug the dongle until it has restarted. Type yes: " a
  [ "$a" = yes ] || { echo "stopped; nothing written"; exit 1; }
fi
echo "== 5. on the dongle: $MODE"
r "(setsid /tmp/nk/ld-linux.so.3 --library-path /tmp/nk /tmp/nk/busybox sh /tmp/nk/flash_on_dongle.sh $MODE > /tmp/nk/flash.log 2>&1 </dev/null &) ; echo started" </dev/null
out=""
for i in $(seq 1 120); do
  sleep 5
  out=$(r '/tmp/nk/ld-linux.so.3 --library-path /tmp/nk /tmp/nk/busybox cat /tmp/nk/flash.log' </dev/null 2>/dev/null || echo "$out")
  echo "$out" | tail -1
  echo "$out" | grep -q -E "DRY RUN OK|STOP:|Rebooting" && break
done
echo "== full log"; echo "$out"
