#!/usr/bin/env bash
# Makes the BattleCat USB-stick installer for STOCK dongles: build/out/BattleCat-USB-<version>.zip
#   usb/make_usb_update.sh <stock-dump.bin> <kit-image-built-from-that-dump.bin> <ludwig-clone> [build-dir]
# The stock dump is only a reference: the installer carries the files BattleCat adds or replaces (generic: CatPlay,
# drivers, start-up) and the list of files it removes. Files that hold a dongle's own settings (hotspot, riddle.conf)
# are never carried; the installer edits the dongle's own copies. Needs Docker and the u2w-kit-tools image.
set -euo pipefail
KIT=$(cd "$(dirname "$0")/.." && pwd)
STOCK=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); IMG=$(cd "$(dirname "$2")" && pwd)/$(basename "$2")
LUD=$(cd "$3" && pwd); B=$(mkdir -p "${4:-$KIT/build}" && cd "${4:-$KIT/build}" && pwd)
V=$(cat "$KIT/VERSION"); N=BattleCat-USB-$V
[ -f "$LUD/Firmware_Tools/FirmwareU2W.sh" ] || { echo "no Firmware_Tools/FirmwareU2W.sh in $LUD" >&2; exit 1; }
mkdir -p "$B/out" "$B/dl/alpine"
docker run --rm -v "$STOCK":/stock.bin:ro -v "$IMG":/kit.bin:ro -v "$KIT":/kit:ro -v "$LUD/Firmware_Tools":/ft:ro -v "$B":/b \
  u2w-kit-tools bash -euc '
  N='$N'; V='$V'
  J() { PYTHONPATH=/opt/tool/jefferson_carlinkit/.deps python3 -c "from jefferson.cli import main; import sys; sys.argv=[\"j\",\"-d\",sys.argv[2],sys.argv[1]]; main()" "$@" >/dev/null; }
  cd /tmp; for x in stock kit; do dd if=/$x.bin of=$x.jffs2 bs=64k skip=56 count=200 status=none; J $x.jffs2 /tmp/$x; done
  [ "$(cat /tmp/stock/etc/software_version)" = 2023.10.31.1425 ] || echo "note: reference dump is $(cat /tmp/stock/etc/software_version)"
  O=/tmp/$N; S=$O/battlecat; rm -rf $O; mkdir -p $S/mkfs
  python3 - /tmp/stock /tmp/kit $S <<"PY"
import os, stat, hashlib, sys, tarfile
a, b, out = sys.argv[1:4]
KEEP = {"etc/hostapd.conf", "etc/riddle.conf"}          # the dongle keeps its own; install.sh edits them
def walk(root):
    m = {}
    for d, ds, fs in os.walk(root):
        for n in ds + fs:
            p = os.path.join(d, n); r = os.path.relpath(p, root); st = os.lstat(p)
            if r == "dev" or r.startswith("dev/"): continue
            if stat.S_ISLNK(st.st_mode): m[r] = ("L", os.readlink(p))
            elif stat.S_ISDIR(st.st_mode): m[r] = ("D", st.st_mode & 0o7777)
            else: m[r] = ("F", hashlib.md5(open(p, "rb").read()).hexdigest(), st.st_mode & 0o7777)
    return m
A, Bm = walk(a), walk(b)
rem = sorted(set(A) - set(Bm))
put = sorted(k for k in Bm if (k not in A or A[k] != Bm[k]) and k not in KEEP)
for k in KEEP:
    if k not in Bm: sys.exit("kit image lacks " + k)
open(os.path.join(out, "remove.txt"), "w").write("".join(r + "\n" for r in rem if not any(r.startswith(x + "/") for x in rem)))
with tarfile.open(os.path.join(out, "payload.tar.gz"), "w:gz", format=tarfile.GNU_FORMAT) as t:
    for k in put:
        i = t.gettarinfo(os.path.join(b, k), k); i.uid = i.gid = 0; i.uname = i.gname = "root"
        if i.isreg():
            with open(os.path.join(b, k), "rb") as f: t.addfile(i, f)
        else: t.addfile(i)
print(f"installer: {len(put)} files to add or replace, {len(rem)} to remove")
PY
  # hotspot lines BattleCat sets (the same values rootfs/hook.sh writes)
  grep -A20 "^# kit: WPA2-CCMP" /tmp/kit/etc/hostapd.conf > /tmp/add.txt || true
  [ -s /tmp/add.txt ] || { python3 - <<"PY"
import re
s = open("/tmp/kit/etc/hostapd.conf").read()
i = s.index("\n# kit:"); open("/tmp/add.txt", "w").write(s[i:])
PY
  }
  { echo; cat /tmp/add.txt; } > $S/hostapd-add.txt
  dd if=/kit.bin of=$S/prerootfs.bin bs=64k count=56 status=none
  printf "KR=%s\nFWVER=%s\nP0_SIZE=262144\nP1_SIZE=3407872\nP2_SIZE=13107200\n" \
    "$(ls /tmp/kit/lib/modules)" "$(cat /tmp/kit/etc/software_version)" > $S/kit.txt
  python3 /kit/bluetooth/fetch_alpine.py 3.21 /b/dl/alpine $S/mkfs mtd-utils-jffs:usr/sbin/mkfs.jffs2=mkfs.jffs2 >/dev/null
  cp /kit/usb/install.sh $S/install.sh; echo $V > $S/VERSION; cp /kit/usb/README.txt $O/README.txt
  { echo "BattleCat USB installer $V - where the parts come from"
    echo "  install.sh, once.sh: u2w-catplay-kit (MIT). payload.tar.gz + prerootfs.bin: a BattleCat image made by the kit"
    echo "  (see SOURCES.txt in the kit release parts file). mkfs/: mkfs.jffs2 from Alpine Linux packages, with musl, zlib"
    echo "  and lzo (versions below; GPL-2.0 / MIT / zlib licences; sources at alpinelinux.org)."
    sed "s/^/    /" $S/mkfs/versions.txt; } > $S/SOURCES.txt
  (cd $S && find . -type f ! -name SHA256SUMS ! -name install-log.txt | sort | xargs sha256sum > SHA256SUMS)
  # the encrypted update file Carlinkit'"'"'s own updater installs: just once.sh, which hands over to battlecat/install.sh
  P=/tmp/pkg; rm -rf $P; mkdir -p $P/tmp; install -m 755 /kit/usb/once.sh $P/tmp/once.sh
  tar --owner=1000 --group=1000 --numeric-owner -czf /tmp/upd.tar.gz -C $P .
  bash /ft/FirmwareU2W.sh encrypt /tmp/upd.tar.gz $O/U2W_AUTOKIT_Update.img >/dev/null
  bash /ft/FirmwareU2W.sh decrypt $O/U2W_AUTOKIT_Update.img /tmp/check.tar.gz >/dev/null
  cmp -s /tmp/upd.tar.gz /tmp/check.tar.gz || { echo "update file does not decrypt back" >&2; exit 1; }
  cp $O/U2W_AUTOKIT_Update.img $O/U2W_Update.img
  rm -f /b/out/$N.zip
  python3 -c "
import os, zipfile, sys
o = sys.argv[1]; z = zipfile.ZipFile(sys.argv[2], \"w\", zipfile.ZIP_DEFLATED)
for d, _, fs in os.walk(o):
    for f in sorted(fs): p = os.path.join(d, f); z.write(p, os.path.relpath(p, o))
z.close()" $O /b/out/$N.zip
  rm -rf /b/out/$N; cp -a $O /b/out/$N
  ls -l /b/out/$N.zip; du -sh $O'
shasum -a 256 "$B/out/$N.zip" | tee "$B/out/$N.zip.sha256"
