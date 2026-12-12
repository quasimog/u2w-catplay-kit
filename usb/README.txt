BattleCat USB installer - for a STOCK Carlinkit U2W with a Broadcom Wi-Fi/Bluetooth chip

Unofficial hobby work, no warranty. Read the whole page before you start.

You need: a USB stick formatted FAT32 with at least 40 MB free, and a phone charger or computer USB port to power
the dongle (NOT the car).

1. Copy EVERYTHING from this zip to the top of the USB stick: the two U2W_..._Update.img files and the battlecat
   folder. Don't put them inside another folder.
2. Power the dongle from a charger or computer. Wait about a minute, until it has fully started.
3. Plug the USB stick into the dongle's second USB port.
4. Wait. The green light blinks while BattleCat works (about 5 minutes). Do NOT unplug the dongle or the stick.
   It saves a full backup of your dongle onto the stick first, then builds BattleCat from your dongle's own
   firmware (your settings and identity stay), then writes it and checks every part.
5. When it is done the dongle restarts by itself into BattleCat. Then you can remove the stick.
   If the red light stays on instead, it stopped before changing anything and restarts into its old firmware.
   The file battlecat/install-log.txt on the stick says why.

Afterwards, in the car: on the iPhone open Settings > Bluetooth and pair with "BattleCat". If the phone lists the
dongle's old name, choose "Forget This Device" on it first.

KEEP the backup file (battlecat/backup-....bin) from the stick somewhere safe, and keep a copy on the stick. It is
your way back, and it holds your dongle's identity, so don't share it.

GOING BACK to the old firmware: on the stick that holds the backup, make an empty file battlecat/RESTORE.txt. Power
the BattleCat dongle from a charger, plug the stick in and wait (green light blinking, about 3 minutes). It only
uses the backup made from that same dongle, checks every part, and restarts into the old firmware.

If the dongle loses power while it is writing (the last minute or so), it may not start again; then the only way
back is a SPI flash clip and that backup.

Not for: Realtek units (the installer checks and stops), U2AW, U2AC or other models.
More: https://github.com/quasimog/u2w-catplay-kit
