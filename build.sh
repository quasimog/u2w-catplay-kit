#!/usr/bin/env bash
# BattleCat - u2w-catplay-kit: make a CatPlay firmware image for YOUR Carlinkit U2W (Broadcom BCM4335).
#
# Quick (most people): only your own full 16 MiB flash dump is needed. The ready-built parts (kernel, CatPlay,
# Bluetooth kit, screens, ludwig-v's image tool) are downloaded from this kit's GitHub release and checked.
#
#   ./build.sh --dump my_u2w_full.bin
#
# Full (rebuild every part from source): also give your clones of CatPlay (github.com/catplay-labs/catplay,
# commit ba5e8fc) and ludwig-v's wireless-carplay-dongle-reverse-engineering (commit b437135).
#
#   ./build.sh --dump my_u2w_full.bin --catplay ~/src/catplay --ludwig ~/src/wireless-carplay-dongle-reverse-engineering
#
# Needs Docker (quick: ~2 GB free; full: ~15 GB). --parts <file> uses a parts file you already have.
# Output: build/out/u2w-catplay-<version>.bin  (flash it with tools/flash.sh; read README.md first)
set -euo pipefail

KIT=$(cd "$(dirname "$0")" && pwd)
KIT_VERSION=$(cat "$KIT/VERSION")
CATPLAY_BASE=ba5e8fc
LUDWIG_BASE=b437135
LINUX_REF=6e694eda40aabd6671fca82b5416dbd76beeebb9   # NXP linux-imx, Linux 6.18.37
LINUX_SHA256=b4f4fefd28583bdec20f4b8b8c798bcfbdb980fc41865f7c03ad9b6eb4c065ab
OPENSSL_VERSION=3.3.1
OPENSSL_SHA256=777cd596284c883375a2a7a11bf5d2786fc5413255efab20c50d6ffe6d020b7e
ALPINE=3.21
LOOP_MS=80
LOOP_QP=26   # must stay 26: the loop's SPS/PPS have to match the still loading screen's

DUMP= CATPLAY= LUDWIG= PARTS= B="$KIT/build" FWVER=$(date -u +%Y.%m.%d.%H%M)
while [ $# -gt 0 ]; do
  case $1 in
    --dump) DUMP=$2; shift 2 ;;
    --catplay) CATPLAY=$2; shift 2 ;;
    --ludwig) LUDWIG=$2; shift 2 ;;
    --parts) PARTS=$2; shift 2 ;;
    --build-dir) B=$2; shift 2 ;;
    *) sed -n 2,16p "$0"; exit 1 ;;
  esac
done
[ -f "$DUMP" ] || { sed -n 2,16p "$0"; exit 1; }
DUMP=$(cd "$(dirname "$DUMP")" && pwd)/$(basename "$DUMP")
[ "$(wc -c < "$DUMP" | tr -d ' ')" = 16777216 ] || { echo "dump must be the whole 16 MiB SPI flash" >&2; exit 1; }
step() { printf '\n== %s\n' "$*"; }
KIMG=u2w-kit-tools
FULL=0; [ -n "$CATPLAY" ] || [ -n "$LUDWIG" ] && FULL=1

if [ $FULL = 0 ]; then
  mkdir -p "$B/dl" "$B/out"; B=$(cd "$B" && pwd)
  step "1/3 tool image"
  docker build -q -t $KIMG "$KIT/docker" >/dev/null
  docker run --rm -v "$KIT":/kit:ro $KIMG test -f /kit/build.sh || { echo "Docker can't see the folder $KIT." \
    "Move the kit under your home folder, or add its folder in Docker Desktop: Settings > Resources > File sharing." >&2; exit 1; }
  step "2/3 ready-built parts"
  read -r PURL PSHA < "$KIT/PARTS"
  if [ -z "$PARTS" ]; then PARTS="$B/dl/$(basename "$PURL")"; [ -s "$PARTS" ] || curl -fL --retry 3 -o "$PARTS" "$PURL"; fi
  echo "$PSHA  $PARTS" | shasum -a 256 -c - >/dev/null || { echo "parts file checksum mismatch: $PARTS" >&2; exit 1; }
  rm -rf "$B/parts"; mkdir -p "$B/parts"; tar xzf "$PARTS" -C "$B/parts" --strip-components=1
  (cd "$B/parts" && shasum -a 256 -c SHA256SUMS >/dev/null) || { echo "parts files damaged" >&2; exit 1; }
  [ -z "${KIT_BT_NAME:-}" ] || [ "$KIT_BT_NAME" = BattleCat ] || \
    echo "note: Bluetooth name will be $KIT_BT_NAME, but the ready-built loading screen says BattleCat (a full build redraws it)"
  step "3/3 flash image from your dump"
  KR=$(cat "$B/parts/kernel/build/include/config/kernel.release")
  IMG="$B/out/u2w-catplay-$KIT_VERSION.bin"
  docker run --rm -v "$B":/b -v "$B/parts":/p:ro -v "$KIT":/kit:ro -v "$DUMP":/dump.bin:ro \
    -e KIT=/kit -e OUT=/p/catplay -e KIT_BT_NAME="${KIT_BT_NAME:-BattleCat}" -e FWVER=$FWVER -e KIT_VERSION=$KIT_VERSION \
    -e ROOTFS_HOOK=/kit/rootfs/hook.sh -e REQUIRE_RTL8822_ARCHIVE=0 -e SANITIZE_ROOTFS=0 -e INSTALL_DIAGNOSTICS=0 \
    -e KERNEL_BOOT_MODULES='drivers/net/usb/cdc_ncm.ko drivers/usb/gadget/function/f_ptp.ko drivers/usb/gadget/legacy/g_iphone.ko' -e INSTALL_MODULE_TREE=1 \
    -e KERNEL_DTB=/p/kernel/imx6ull-carlinkit-kit.dtb \
    -e KERNEL_MTDPARTS_DEVICE=21e0000.spi -e UBOOT_BOOTDELAY=0 $KIMG \
    bash -euc 'bash /p/tools/ludwig/Kernel/tools/update_flash_dump.sh /dump.bin /p/kernel/zImage /p/kernel/build /tmp/img.bin
               cp /tmp/img.bin "/b/out/$0"' "$(basename "$IMG")"   # written in the container first: the tool writes byte by byte
  shasum -a 256 "$IMG" | tee "$IMG.sha256"
  echo "kernel $KR, firmware version $FWVER. Next: README.md, then tools/flash.sh"
  exit 0
fi

[ -d "$CATPLAY/.git" ] && [ -d "$LUDWIG/Kernel" ] || { sed -n 2,16p "$0"; exit 1; }
git -C "$CATPLAY" cat-file -e "$CATPLAY_BASE^{commit}" 2>/dev/null || { echo "CatPlay clone lacks commit $CATPLAY_BASE (git fetch?)" >&2; exit 1; }
git -C "$LUDWIG" cat-file -e "$LUDWIG_BASE^{commit}" 2>/dev/null || { echo "ludwig-v clone lacks commit $LUDWIG_BASE" >&2; exit 1; }
mkdir -p "$B"/{dl,src,out,cp,kit,screens}
B=$(cd "$B" && pwd)
VOL=${KIT_VOLUME:-u2w-kit-work}   # kernel source/build and cargo cache live in a Docker volume (case-sensitive)
docker volume create $VOL >/dev/null

step "1/9 tool images"
docker build -q -t $KIMG "$KIT/docker" >/dev/null
docker image inspect catplay-armv7 >/dev/null 2>&1 || docker build -t catplay-armv7 "$CATPLAY"

step "2/9 sources (pinned): Linux, OpenSSL, CatPlay $CATPLAY_BASE + kit patches, ludwig-v $LUDWIG_BASE + kit patches"
fetch() { [ -s "$B/dl/$2" ] || curl -fL --retry 3 -o "$B/dl/$2" "$1"; echo "$3  $B/dl/$2" | shasum -a 256 -c - >/dev/null || { echo "checksum mismatch: $2" >&2; exit 1; }; }
fetch "https://github.com/nxp-imx/linux-imx/archive/$LINUX_REF.tar.gz" "linux-imx-$LINUX_REF.tar.gz" $LINUX_SHA256
fetch "https://github.com/openssl/openssl/releases/download/openssl-$OPENSSL_VERSION/openssl-$OPENSSL_VERSION.tar.gz" "openssl-$OPENSSL_VERSION.tar.gz" $OPENSSL_SHA256
rm -rf "$B/src/catplay" "$B/src/ludwig"
git clone -q --no-checkout "$CATPLAY" "$B/src/catplay"
git -C "$B/src/catplay" checkout -q -b kit $CATPLAY_BASE
git -C "$B/src/catplay" -c user.name=kit -c user.email=kit@localhost am -q "$KIT"/src/catplay/*.patch
git clone -q --no-checkout "$LUDWIG" "$B/src/ludwig"
git -C "$B/src/ludwig" checkout -q $LUDWIG_BASE
if ! grep -q ROOTFS_HOOK "$B/src/ludwig/Kernel/tools/update_flash_dump.sh"; then
  git -C "$B/src/ludwig" apply "$KIT/kernel/ludwig-pr235.patch"   # Broadcom support + linked-module fix (ludwig-v PR #235)
fi
patch -s -d "$B/src/ludwig" -p1 < "$KIT/kernel/ludwig-bootdelay.patch"

step "3/9 kernel (Linux 6.18.37 + ludwig-v bundle + Broadcom + USB role switch for CatPlay)"
docker run --rm -v $VOL:/v -v "$B":/b -v "$KIT":/kit:ro $KIMG bash -euc '
  S=/v/kernel/src O=/v/kernel/build; rm -rf $S $O; mkdir -p $S $O /v/mods
  tar xzf /b/dl/linux-imx-'$LINUX_REF'.tar.gz -C $S --strip-components=1
  cd $S; L=/b/src/ludwig/Kernel
  cp -a $L/new-files/. .; rm -rf rootfs
  python3 /kit/kernel/apply-bundle.py $S $L | tail -2
  for p in /kit/kernel/0*.patch; do patch -s -p0 < $p; done
  cp /kit/kernel/imx6ull-carlinkit-kit.dts arch/arm/boot/dts/nxp/imx/
  echo "dtb-\$(CONFIG_SOC_IMX6UL) += imx6ull-carlinkit-kit.dtb" >> arch/arm/boot/dts/nxp/imx/Makefile
  cp /kit/kernel/kit.config $O/.config
  M="make -s O=$O ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- LOCALVERSION="
  $M olddefconfig
  grep -q "^CONFIG_DEBUG_FS=y" $O/.config || { echo "CONFIG_DEBUG_FS must stay on" >&2; exit 1; }
  $M -j$(nproc) zImage dtbs modules
  rm -rf /v/mods/src /v/mods/out; cp -r /b/src/catplay/usb/catplay_iap2_usb_host/g_iphone /v/mods/src
  make -s -C /v/mods/src KDIR=$O ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- all
  mkdir -p /v/mods/out; cp /v/mods/src/dist/*.ko /v/mods/out/ 2>/dev/null || find /v/mods/src -maxdepth 1 -name "*.ko" -exec cp {} /v/mods/out/ \;
  for m in g_iphone iap2_char iap2_usb_bulk iap2_scan iap2_hid; do arm-linux-gnueabi-strip --strip-debug /v/mods/out/$m.ko; done
  cat $O/include/config/kernel.release'

step "4/9 screens (CatPlay logo + Exo 2, 988x554)"
docker run --rm -v $VOL:/v -v "$B":/b -v "$KIT":/kit:ro -e KIT_BT_NAME="${KIT_BT_NAME:-BattleCat}" $KIMG python3 /kit/screens/make_screens.py /b/src/catplay /b/screens
cp "$B/screens/kit_wait.jpg" "$B/screens/kit_pair.jpg" "$B/src/catplay/c2a/catplay_c2a/assets/"

step "5/9 CatPlay (slim OpenSSL, armv7 musl)"
docker volume create u2w-kit-cargo >/dev/null
docker run --rm -v $VOL:/v -v "$B":/b -v "$B/dl":/dl:ro -v "$KIT/catplay":/kc:ro -v u2w-kit-cargo:/root/.cargo/registry catplay-armv7 bash -euc '
  [ -f /b/cp/osl/usr/lib/libcrypto.a ] || { rm -rf /osl; mkdir -p /o; bash /kc/openssl-slim.sh; mkdir -p /b/cp/osl; cp -a /osl/. /b/cp/osl/; }
  cd /b/src/catplay/c2a/catplay_c2a
  OPENSSL_DIR=/b/cp/osl/usr OPENSSL_STATIC=1 CARGO_TARGET_DIR=/v/target cargo build -q --release --target armv7-unknown-linux-musleabihf
  arm-linux-musleabihf-strip -o /b/cp/catplay_c2a /v/target/armv7-unknown-linux-musleabihf/release/catplay_c2a'
docker run --rm -v $VOL:/v -v "$B":/b -v "$KIT/src/bcstatus":/s:ro catplay-armv7 \
  arm-linux-musleabihf-gcc -static -Os -mthumb -march=armv7-a -mfpu=neon -mfloat-abi=hard -s -o /b/cp/bcstatus /s/bcstatus.c

step "6/9 loading-bar loop (QP $LOOP_QP, encoded by CatPlay itself under ARM emulation)"
docker run --rm -v "$B":/b $KIMG qemu-arm-static \
  /b/cp/catplay_c2a --bc-encode-loop /b/screens/frames /b/cp/catplay_pulse.loop $LOOP_MS $LOOP_QP

step "7/9 BlueZ 5 + D-Bus kit (Alpine $ALPINE armv7 packages)"
docker run --rm -v "$B":/b -v "$KIT":/kit:ro $KIMG bash -euc '
  rm -rf /b/kit/root; python3 /kit/bluetooth/fetch_alpine.py '$ALPINE' /b/dl/alpine /b/kit/root
  mv /b/kit/root/versions.txt /b/kit/versions.txt'

step "8/9 CatPlay images"
docker run --rm -v $VOL:/v -v "$B":/b $KIMG bash -euc '
  S=/b/cp/sq; rm -rf $S; mkdir -p $S/cp /b/out/catplay
  cp /b/cp/catplay_c2a $S/cp/
  chmod 755 $S/cp/catplay_c2a /b/kit/root/bluetoothd /b/kit/root/dbus-daemon /b/kit/root/lib/ld-musl-armhf.so.1
  O=/b/out/catplay; rm -f $O/*.sqfs
  mksquashfs $S/cp $O/catplay.sqfs -comp xz -Xbcj arm -b 131072 -noappend -all-root -quiet >/dev/null
  mksquashfs /b/kit/root $O/btkit.sqfs -comp zstd -Xcompression-level 22 -b 131072 -noappend -all-root -quiet >/dev/null
  (cd $S/cp && md5sum ./catplay_c2a; cd /b/kit/root && find . -type f | sort | xargs md5sum) | sort -k2 > $O/md5sums
  mkdir -p $O/modules; cp /v/mods/out/*.ko $O/modules/
  cp /b/cp/catplay_pulse.loop /b/cp/bcstatus $O/
  ls -l $O'

step "9/9 flash image from your dump"
KR=$(docker run --rm -v $VOL:/v -v "$B":/b $KIMG cat /v/kernel/build/include/config/kernel.release)
IMG="$B/out/u2w-catplay-$KIT_VERSION.bin"
docker run --rm -v $VOL:/v -v "$B":/b -v "$KIT":/kit:ro -v "$DUMP":/dump.bin:ro \
  -e KIT=/kit -e OUT=/b/out/catplay -e KIT_BT_NAME="${KIT_BT_NAME:-BattleCat}" -e FWVER=$FWVER -e KIT_VERSION=$KIT_VERSION \
  -e ROOTFS_HOOK=/kit/rootfs/hook.sh -e REQUIRE_RTL8822_ARCHIVE=0 -e SANITIZE_ROOTFS=0 -e INSTALL_DIAGNOSTICS=0 \
  -e KERNEL_BOOT_MODULES='drivers/net/usb/cdc_ncm.ko drivers/usb/gadget/function/f_ptp.ko drivers/usb/gadget/legacy/g_iphone.ko' -e INSTALL_MODULE_TREE=1 \
  -e KERNEL_DTB=/v/kernel/build/arch/arm/boot/dts/nxp/imx/imx6ull-carlinkit-kit.dtb \
  -e KERNEL_MTDPARTS_DEVICE=21e0000.spi -e UBOOT_BOOTDELAY=0 $KIMG \
  bash -euc 'bash /b/src/ludwig/Kernel/tools/update_flash_dump.sh /dump.bin /v/kernel/build/arch/arm/boot/zImage /v/kernel/build /tmp/img.bin
             cp /tmp/img.bin "/b/out/$0"' "$(basename "$IMG")"   # written in the container first: the tool writes byte by byte
shasum -a 256 "$IMG" | tee "$IMG.sha256"
"$KIT/tools/make_parts.sh" "$B" $VOL   # the ready-built parts for quick builds (published as a release file)
echo "kernel $KR, firmware version $FWVER. Next: README.md, then tools/flash.sh"
