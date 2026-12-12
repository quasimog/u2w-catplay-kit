#!/usr/bin/env bash
# Packs the parts a full build made (kernel, drivers, CatPlay, Bluetooth kit, screens, ludwig-v's image tool)
# into build/out/battlecat-parts-<version>.tar.gz, so others can make their image with `./build.sh --dump` alone.
# build.sh runs this at the end of a full build. Usage: tools/make_parts.sh <build-dir> [docker-volume]
set -euo pipefail
KIT=$(cd "$(dirname "$0")/.." && pwd)
B=$(cd "${1:?build dir}" && pwd); VOL=${2:-${KIT_VOLUME:-u2w-kit-work}}
V=$(cat "$KIT/VERSION"); N=battlecat-parts-$V
docker run --rm -v $VOL:/v -v "$B":/b -v "$KIT":/kit:ro u2w-kit-tools bash -euc '
  P=/tmp/'$N'; O=/v/kernel/build; rm -rf $P; mkdir -p $P/kernel/build/include/generated $P/kernel/build/include/config $P/tools
  cp $O/arch/arm/boot/zImage $O/arch/arm/boot/dts/nxp/imx/imx6ull-carlinkit-kit.dtb $P/kernel/
  cd $O
  cp modules.order modules.builtin modules.builtin.modinfo $P/kernel/build/
  cp include/generated/utsrelease.h $P/kernel/build/include/generated/
  cp include/config/kernel.release $P/kernel/build/include/config/
  for m in $(sed "s/\.o\$/.ko/" modules.order) drivers/net/usb/cdc_ncm.ko drivers/usb/gadget/function/f_ptp.ko drivers/usb/gadget/legacy/g_iphone.ko; do
    [ -f $P/kernel/build/$m ] && continue
    mkdir -p $P/kernel/build/$(dirname $m); arm-linux-gnueabi-strip --strip-debug -o $P/kernel/build/$m $m
  done
  cp -a /b/out/catplay $P/catplay
  mkdir -p $P/tools/ludwig/Kernel; cp -a /b/src/ludwig/Kernel/tools $P/tools/ludwig/Kernel/
  cp /b/src/ludwig/LICENSE $P/tools/ludwig/LICENSE
  cp /b/kit/versions.txt $P/catplay/bluez-versions.txt
  cat > $P/SOURCES.txt <<EOF
battlecat-parts '$V' - built by u2w-catplay-kit build.sh (full build). Everything here can be rebuilt from source:
  kernel/      Linux $(cat $O/include/config/kernel.release): NXP linux-imx 6e694eda40aabd6671fca82b5416dbd76beeebb9 + ludwig-v bundle
               b437135 + the patches and config in kernel/ of the kit (GPL-2.0)
  catplay/     CatPlay (github.com/catplay-labs/catplay ba5e8fc + src/catplay/*.patch of the kit), OpenSSL 3.3.1 (Apache-2.0),
               BlueZ + D-Bus from Alpine Linux packages (versions in catplay/bluez-versions.txt; sources at alpinelinux.org),
               bcstatus (kit, MIT), screens drawn by screens/make_screens.py (CatPlay logo, Exo 2 font, OFL)
  tools/ludwig ludwig-v/wireless-carplay-dongle-reverse-engineering Kernel/tools at b437135 + ludwig-pr235.patch +
               ludwig-bootdelay.patch of the kit (GPL-3.0, see tools/ludwig/LICENSE)
EOF
  (cd $P && find . -type f ! -name SHA256SUMS | sort | xargs sha256sum > SHA256SUMS)
  tar -C /tmp --owner=0 --group=0 --numeric-owner -czf /b/out/'$N'.tar.gz '$N'
  ls -l /b/out/'$N'.tar.gz'
shasum -a 256 "$B/out/$N.tar.gz" | tee "$B/out/$N.tar.gz.sha256"
