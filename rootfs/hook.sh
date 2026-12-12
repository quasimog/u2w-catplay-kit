#!/bin/bash
# Turns a stock Carlinkit U2W rootfs (Broadcom BCM4335, any firmware version) into the CatPlay kit rootfs.
# Called by ludwig-v's update_flash_dump.sh as ROOTFS_HOOK, after the new kernel's modules are installed and
# before mkfs.jffs2:   hook.sh <rootfs-dir> <kernel-release>
# Needs (set by build.sh): KIT (this repo), OUT (build outputs: catplay.sqfs, btkit.sqfs, md5sums,
# catplay modules, catplay_pulse.loop, bcstatus), FWVER (YYYY.MM.DD.HHMM).
# Every step checks what it changes and stops the build otherwise. Nothing here reads or writes the dongle's
# identity (uuid_sign, serial_number, Bluetooth pairing, hotspot name/password): those stay as in your own dump.
set -euo pipefail
R=$1; KR=$2
: "${KIT:?}" "${OUT:?}" "${FWVER:?}"
say() { echo "  kit: $*"; }
die() { echo "kit hook: $*" >&2; exit 1; }
M=$R/lib/modules/$KR

# 0. the donor: any Carlinkit U2W firmware on Broadcom hardware. The kit brings its own start-up scripts
#    (Carlinkit's, from 2023.10.31.1425, already edited), so it only needs these standard pieces from the dump.
v=$(cat "$R/etc/software_version" 2>/dev/null) || die "no /etc/software_version (is this a Carlinkit dump?)"
[ -s "$R/lib/firmware/bcm/fw_bcm4354a1_ag_apsta.bin" ] || die "no Broadcom Wi-Fi firmware in the dump (Realtek unit? use ludwig-v's bundle)"
ls "$R"/lib/firmware/bcm/*.hcd >/dev/null 2>&1 || die "no Broadcom Bluetooth firmware (.hcd) in the dump"
[ -s "$R/etc/uuid_sign" ] || die "dump has no /etc/uuid_sign (use a dump of your own dongle)"
miss=""
for f in bin/bash bin/busybox usr/sbin/hostapd usr/sbin/brcm_patchram_plus usr/sbin/hciattach etc/hostapd.conf etc/wifi_name; do
  [ -e "$R/$f" ] || miss="$miss /$f"
done
for c in hciconfig udhcpd; do
  [ -e "$R/usr/sbin/$c" ] || [ -e "$R/usr/bin/$c" ] || [ -e "$R/sbin/$c" ] || [ -e "$R/bin/$c" ] || miss="$miss $c"
done
[ -z "$miss" ] || die "the dump is missing parts the start-up needs:$miss"
U0=$(md5sum "$R/etc/uuid_sign" | cut -c1-32)
echo "$FWVER" | grep -qE '^[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[0-9]{4}$' || die "bad FWVER"
say "donor: Carlinkit $v, Broadcom"
[ "$v" = 2023.10.31.1425 ] || say "note: tested with 2023.10.31.1425; $v has every part the kit needs"

# 1. Carlinkit's CarPlay programs and what only they used (CatPlay replaces them; frees flash for CatPlay)
while read -r f; do [ -n "$f" ] && rm -rf "${R:?}/$f"; done < "$KIT/rootfs/remove.txt"
say "removed $(grep -c . "$KIT/rootfs/remove.txt") Carlinkit files"

# 3. settings files: only setting lines change; your hotspot name and password stay
python3 - "$R" <<'PY'
import re, sys
r = sys.argv[1]
def edit(path, fn):
    p = r + path; s = open(p).read(); t = fn(s); open(p, 'w').write(t)
def hostapd(s):
    # drop the lines the kit sets (whatever this firmware version had), then add the kit's values
    keys = ('wpa_pairwise', 'ieee80211ac', 'require_vht', 'ht_capab', 'country_code', 'disassoc_low_ack',
            'dtim_period', 'wmm_ac_vo_aifs', 'wmm_ac_vo_cwmin', 'wmm_ac_vo_txop_limit')
    s = re.sub(r'(?m)^#?\s*(%s)=.*\n?' % '|'.join(keys), '', s)
    if not re.search(r'(?m)^ssid=', s) or not re.search(r'(?m)^wpa_passphrase=', s):
        sys.exit("kit hook: hostapd.conf has no ssid/wpa_passphrase")
    return s.rstrip('\n') + ('\n\n# kit: WPA2-CCMP, 2.4 GHz HT20 (country_code off: 5 s delay with brcmfmac)\n'
                'wpa_pairwise=CCMP\nht_capab=[SHORT-GI-20]\n'
                '\n# kit: never drop the phone for a burst of missed acks; deliver queued frames every beacon\n'
                'disassoc_low_ack=0\ndtim_period=1\n\n# kit: voice-class packets first (Carlinkit 2025 values)\n'
                'wmm_ac_vo_aifs=1\nwmm_ac_vo_cwmin=1\nwmm_ac_vo_txop_limit=94\n')
edit('/etc/hostapd.conf', hostapd)
def riddle(s):
    return re.sub(r'("UDiskPassThrough"\s*:\s*)1', r'\g<1>0', s)
import os
if os.path.exists(r + '/etc/riddle.conf'):
    edit('/etc/riddle.conf', riddle)
PY
say "hotspot settings (CCMP, 802.11ac off, HT20, steadier links) and USB-disk pass-through off"

# 2. our start-up (with Carlinkit's Wi-Fi/Bluetooth scripts from 2023.10.31.1425, edited) and the status light
cp -a "$KIT/rootfs/overlay/." "$R/"
chmod 755 "$R"/script/*.sh
install -m 755 "$OUT/bcstatus" "$R/usr/bin/bcstatus"
say "start-up, CatPlay launcher, black box, bench mode, self-test and status light installed"

# 5. open Broadcom driver: firmware under the names brcmfmac asks for; Bluetooth UART driver from the new kernel
mkdir -p "$R/lib/firmware/brcm"
ln -sfn ../bcm/fw_bcm4354a1_ag_apsta.bin "$R/lib/firmware/brcm/brcmfmac4335-sdio.bin"
ln -sfn ../bcm/nvram_bcm4354_m.txt "$R/lib/firmware/brcm/brcmfmac4335-sdio.txt"
[ -f "$M/kernel/drivers/bluetooth/hci_uart.ko" ] || die "hci_uart.ko missing from the module tree"
T=$(mktemp -d); ln -s "/lib/modules/$KR/kernel/drivers/bluetooth/hci_uart.ko" "$T/hci_uart.ko"
tar --owner=0 --group=0 --numeric-owner -czf "$R/lib/firmware/bcm/bcm4354_ko.tar.gz" -C "$T" hci_uart.ko; rm -rf "$T"
say "brcmfmac firmware links; Bluetooth driver archive points at the new hci_uart.ko"

# 6. CatPlay: images, USB drivers (+ squashfs driver) in extra/, loading-screen loop
D="$R/usr/lib/catplay"; mkdir -p "$D" "$M/extra" "$R/var/lib/catplay"
for f in catplay.sqfs btkit.sqfs md5sums; do install -m 644 "$OUT/$f" "$D/$f"; done
find "$M/kernel" -name g_iphone.ko -delete
for m in g_iphone iap2_char iap2_usb_bulk iap2_scan iap2_hid; do install -m 644 "$OUT/modules/$m.ko" "$M/extra/$m.ko"; done
for m in squashfs xxhash zstd_common zstd_decompress; do
  k=$(find "$M/kernel" -name "$m.ko" | head -1); [ -n "$k" ] || die "$m.ko missing (kernel config needs SQUASHFS=m)"
  mv "$k" "$M/extra/$m.ko"   # one copy only, in extra/ (CatPlay's launcher insmods it from there)
  sed -i "\#/$m.ko\$#d" "$M/modules.order"
done
find "$M/kernel" -depth -type d -empty -delete
depmod -b "$R" "$KR"
grep -q "extra/g_iphone.ko" "$M/modules.dep" || die "depmod did not record CatPlay's g_iphone"
install -m 644 "$OUT/catplay_pulse.loop" "$R/var/lib/catplay/catplay_pulse.loop"
say "CatPlay $(stat -c %s "$D/catplay.sqfs") B + BlueZ kit $(stat -c %s "$D/btkit.sqfs") B, USB drivers, loading loop"

# 7. Bluetooth name the iPhone sees (default "BattleCat"; set KIT_BT_NAME to change, or edit
#    /etc/bluetooth_name on the dongle later). Carlinkit's start-up copies /etc/.custom_bluetooth_name over it,
#    so that file gets the same name when it exists.
BTN=${KIT_BT_NAME:-BattleCat}
printf '%s\n' "$BTN" > "$R/etc/bluetooth_name"
[ -e "$R/etc/.custom_bluetooth_name" ] && printf '%s\n' "$BTN" > "$R/etc/.custom_bluetooth_name"
say "Bluetooth name: $BTN"

# 8. version
printf '%s' "$FWVER" > "$R/etc/software_version"
printf 'u2w-catplay-kit %s (%s): Linux %s + USB role switch, open Broadcom driver, CatPlay (catplay-labs, built from source) + BlueZ 5\n' \
  "${KIT_VERSION:-dev}" "$FWVER" "$KR" > "$R/etc/battlecat_version"
[ "$(md5sum "$R/etc/uuid_sign" | cut -c1-32)" = "$U0" ] || die "uuid_sign changed!"
say "firmware version $FWVER; your uuid_sign is unchanged"
