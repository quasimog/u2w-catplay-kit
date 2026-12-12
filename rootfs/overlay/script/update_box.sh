#!/bin/sh
# BattleCat: what a USB stick in the second port does. Replaces Carlinkit's updater (BattleCat removes its
# decryptor), started by /etc/mdev/udisk_*.sh when a FAT32 stick is mounted on /mnt/UPAN.
#   U2W.sh at the top of the stick       -> run it as root, output in U2W.txt (as on ludwig-v's custom firmware)
#   battlecat/RESTORE.txt on the stick   -> put this dongle's own backup (battlecat/backup-*-<id>.bin, made by the
#                                           USB installer) back: the way back to the old firmware without a computer
U=/mnt/UPAN
if [ -f $U/U2W.sh ]; then
  sed -i 's/\r$//' $U/U2W.sh; sh $U/U2W.sh > $U/U2W.txt 2>&1; sync
fi
[ -f $U/battlecat/RESTORE.txt ] && exec /bin/sh /script/bc_restore.sh
exit 0
