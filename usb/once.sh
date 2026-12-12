#!/bin/sh
# BattleCat USB installer, part 1. Carlinkit's own updater (update_box.sh) decrypts U2W_*_Update.img from the USB
# stick and runs this as root before it copies anything. It only checks for the BattleCat folder on the stick and
# hands over to battlecat/install.sh, which does the work and restarts the dongle itself.
S=/mnt/UPAN/battlecat
if [ -e /etc/battlecat_version ]; then
  echo "already BattleCat; nothing to do" >> $S/install-log.txt 2>/dev/null; sync; exit 1
fi
[ -f $S/install.sh ] || { echo "BattleCat: no battlecat/install.sh on the stick" > /dev/console; exit 1; }
sed -i 's/\r$//' $S/install.sh 2>/dev/null
mkdir -p /tmp/bc && cp $S/install.sh /tmp/bc/install.sh && sync
trap '' HUP
/bin/sh /tmp/bc/install.sh
exit 1   # only reached when install.sh stopped before writing; Carlinkit's updater then marks the update failed
