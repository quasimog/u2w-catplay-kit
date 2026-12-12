#!/usr/bin/env bash
# Read your dongle's whole 16 MiB flash (mtd0 bootloader + mtd1 kernel + mtd2 rootfs) into one file, read-only.
# Keep this file safe: it is your way back to your own firmware, and it holds your dongle's identity.
#   tools/dump.sh my_u2w_full.bin
set -euo pipefail
. "$(dirname "$0")/common.sh"
OUT=${1:?usage: dump.sh <out.bin>}
r 'cat /etc/software_version; echo; cat /proc/mtd' </dev/null
# Each part is copied to the dongle's RAM first and checked there, so a running dongle writing its logs
# cannot change it between reading and checking.
for n in 0 1 2; do
  want=$(r "cat /dev/mtd$n > /tmp/dump_mtd$n && md5sum /tmp/dump_mtd$n" </dev/null | cut -c1-32)
  r "cat /tmp/dump_mtd$n; rm -f /tmp/dump_mtd$n" </dev/null > "$OUT.p$n"
  [ "$(md "$OUT.p$n")" = "$want" ] || { echo "mtd$n read did not match the dongle; try again" >&2; exit 1; }
  echo "mtd$n ok ($(wc -c < "$OUT.p$n" | tr -d ' ') bytes)"
done
cat "$OUT.p0" "$OUT.p1" "$OUT.p2" > "$OUT"; rm -f "$OUT".p?
[ "$(wc -c < "$OUT" | tr -d ' ')" = 16777216 ] || { echo "dump is not 16 MiB: unexpected flash layout, stop" >&2; exit 1; }
echo "wrote $OUT ($(md "$OUT"))"
