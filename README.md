# BattleCat - u2w-catplay-kit

**Unofficial.** A build kit that turns an old **Carlinkit U2W** (i.MX6ULL, **Broadcom BCM4335** Wi-Fi/Bluetooth)
wireless CarPlay dongle into a [CatPlay](https://github.com/catplay-labs/catplay) dongle running a modern Linux
kernel. CatPlay is by **ninja-** (catplay-labs). The kernel port is by **ludwig-v**
([wireless-carplay-dongle-reverse-engineering](https://github.com/ludwig-v/wireless-carplay-dongle-reverse-engineering)).
This kit only adds patches, scripts and settings on top of their work. Please don't report problems with this
kit to either of them. Use this repository's issues instead.

The kit ships **no** Carlinkit or CatPlay files. You build the image yourself from your own clones of the two
projects and a flash dump of **your own** dongle. Your dongle's identity files (MFi signature data, serial,
Bluetooth pairing, hotspot name and password) come from your dump and stay as they are.

## What you get

- Linux 6.18 (ludwig-v's port), with the open `brcmfmac` Wi-Fi driver and Bluetooth through `hci_uart`.
- CatPlay in place of Carlinkit's CarPlay programs, with BlueZ 5 for Bluetooth. CatPlay runs from compressed,
  read-only images.
- Fixes for head units that dropped or stalled CarPlay sessions (found on a Jeep Wrangler with Uconnect):
  - keep-alive `/feedback`;
  - self-invite;
  - a longer frame timeout;
  - a keyframe after the reverse camera;
  - no stale modes during a hand-over.
  The same fixes were offered upstream as catplay-labs/catplay#78.
- A new loading screen: CatPlay's icon with an animated bar and a small "CatPlay by ninja-" credit.
  There is also a matching pairing screen.
- Faster start-up: no U-Boot countdown, and Bluetooth and Wi-Fi start early.
- Steadier hotspot settings: WPA2-CCMP, 802.11n at 20 MHz, no drops on missed acks, and voice traffic first.
- A black box (`/script/blackbox`) that keeps the logs of the last few start-ups, a self-test
  (`/script/vb_selftest.sh`) and a status light (`bcstatus`).

## Will it work on my dongle?

It is for the **Carlinkit U2W hardware with a Broadcom Wi-Fi/Bluetooth chip** (i.MX6ULL board, BCM4335).
Realtek units (RTL8822BS/CS) should use ludwig-v's bundle directly. Other models (U2AW, U2AC, CPC200, newer
boards) are **not** supported.

**Firmware version doesn't matter.** The same U2W hardware has shipped with, and been updated to, many
Carlinkit firmware versions, and you don't need to change yours. The kit brings its own start-up, including
finished copies of the few Carlinkit Wi-Fi/Bluetooth scripts it uses (these are already public in ludwig-v's
repository). From your dump it only takes what belongs to your dongle or comes with every Broadcom firmware:
your identity file, your hotspot name and password, the Broadcom chip firmware, and standard tools (hostapd,
udhcpd, the Bluetooth tools). The build checks for each one and stops with a clear message if any are missing.

It was developed and tested on one dongle in one car (Jeep Wrangler, Uconnect 8.4" at 988×554). Other head
units should work with CatPlay, but they are untested with this kit. The screens are drawn at 988×554, and
CatPlay scales them to fit.

## Easiest: install from a USB stick (stock dongles)

> **Tested on a real U2W (2026-12-12):** from stock 2023.10.31.1425, the stick installed BattleCat in about
> 2 minutes (every part read back and checked), it worked in a Jeep Wrangler, and `RESTORE.txt` put the stock
> firmware back from the stick's backup. Under ARM emulation it builds exactly the same BattleCat as the
> computer build.

No computer setup, no SSH: a stock U2W installs BattleCat from a FAT32 stick through Carlinkit's own updater.
1. Copy everything in `BattleCat-USB-<version>.zip` to the top of a FAT32 stick (40 MB free).
2. Power the dongle from a charger (not the car), wait a minute, plug the stick into its second USB port.
3. Wait about 5 minutes (green light blinking). It saves a full backup of your dongle onto the stick and checks
   it, builds BattleCat from your dongle's own firmware (your identity and hotspot settings stay), writes it,
   reads every part back and restarts. Any problem before writing: red light, nothing changed, log on the stick.
4. To go back: put an empty `battlecat/RESTORE.txt` on that stick and plug it into the BattleCat dongle. It only
   uses the backup made from that dongle.

The zip's `README.txt` has the full steps. How it works: `usb/once.sh` (inside the encrypted
`U2W_AUTOKIT_Update.img`, made with ludwig-v's `FirmwareU2W.sh`) hands over to `usb/install.sh` on the stick.
Maintainers make the zip with `usb/make_usb_update.sh <stock dump> <kit image from that dump> <ludwig clone>`.

## Risks, in plain words

- Flashing replaces the bootloader, kernel and root file system. A failed or interrupted flash can leave the
  dongle unable to start. At that point the only way back is a **SPI flash clip** and your dump.
- `tools/flash.sh` checks every piece before and after writing, and puts the old flash back if a write fails.
  It cannot help if power is lost during the write.
- **Make and keep a dump before anything else.** It is your only way back to your own firmware.
- Root SSH is open on the dongle's hotspot, the same as on ludwig-v's custom firmware. Anyone who knows your
  hotspot password can log in as root. Change the hotspot password if that matters to you.
- This is hobby work with no warranty. CarPlay is Apple's; MFi authentication uses the chip already in your
  dongle.

## What you need

- Root SSH to your dongle. A stock dongle doesn't have it, so install ludwig-v's custom firmware first
  (see his repository). Alternatively, use a SPI clip and a programmer.
- A computer with Docker (Docker Desktop on a Mac works) and about 2 GB free.
- This kit: `git clone https://github.com/quasimog/u2w-catplay-kit && cd u2w-catplay-kit`

That's all. The ready-built parts (kernel, CatPlay, Bluetooth, screens and ludwig-v's image tool, about 10 MB)
are downloaded by the build from this kit's GitHub release, and their checksum is checked.

## Steps

1. Join the dongle's Wi-Fi hotspot, then dump its flash. Keep the file somewhere safe.
   ```bash
   tools/dump.sh my_u2w_full.bin
   ```
   Set `DONGLE=root@<ip>` and `SSH_OPTS="-i <key>"` if yours differ from the default `root@192.168.50.2`.
2. Build your image. It takes about a minute (a few more the first time, while Docker gets its tools).
   ```bash
   ./build.sh --dump my_u2w_full.bin
   ```
   The output is `build/out/u2w-catplay-<version>.bin` plus its `.sha256`. It is made from your dump, so it
   keeps your dongle's identity: don't share it.
3. Do a dry run. It copies the image and checks everything on the dongle, but writes nothing.
   ```bash
   tools/flash.sh dry build/out/u2w-catplay-<version>.bin
   ```
4. Flash. Keep the dongle powered from a stable USB port, not the car. Don't unplug it until it has restarted.
   ```bash
   tools/flash.sh real build/out/u2w-catplay-<version>.bin
   ```
   The first start-up takes longer than later ones. The bootloader converts the kernel for your chip, and the
   dongle saves its own Wi-Fi and Bluetooth addresses and its fake-iPhone serial.
5. In the car: plug the dongle in, then on the iPhone open Settings → Bluetooth and pair with
   **BattleCat**. If the phone still lists the dongle's old name, choose "Forget This Device" first: the old
   pairing keys are gone. The car screen shows a pairing code: check it matches the iPhone, then tap the car screen. To choose another name, build
   with `KIT_BT_NAME="My Name" ./build.sh ...`, or edit `/etc/bluetooth_name` on the dongle and restart it.

## Building every part from source

If you'd rather not use the ready-built parts, clone CatPlay and ludwig-v's repository and give both to the
build. It compiles the kernel, CatPlay (Rust) and OpenSSL, takes about an hour and needs about 15 GB.
```bash
git clone https://github.com/catplay-labs/catplay
git clone https://github.com/ludwig-v/wireless-carplay-dongle-reverse-engineering
./build.sh --dump my_u2w_full.bin --catplay catplay --ludwig wireless-carplay-dongle-reverse-engineering
```
A full build also writes the parts file (`build/out/battlecat-parts-<version>.tar.gz`, made by
`tools/make_parts.sh`); that is how the release file is made. A custom Bluetooth name (`KIT_BT_NAME`) is
shown on the loading screen only with a full build; the quick build uses it for Bluetooth but its screen says
BattleCat.

## Going back

Flash your dump: `tools/flash.sh real my_u2w_full.bin`. You can do this from the kit firmware too, because SSH
works the same way.

## What the build does

| Step | What |
|---|---|
| kernel | NXP linux-imx 6.18.37 (`6e694eda`, checksum pinned), with ludwig-v's bundle (`b437135`, applied with rctphone's `apply-bundle.py`) and the Broadcom additions from ludwig-v PR #235 (`kernel/ludwig-pr235.patch`). It also adds two small kernel patches (USB role switch without OTG hand-off for CatPlay, and CDC-NCM bind timing), a device tree where both USB ports use a role switch, and `kernel/kit.config`. |
| CatPlay | `ba5e8fc`, with `src/catplay/*.patch` applied (`git am`) and a slim OpenSSL 3.3.1. CatPlay's own USB drivers (`g_iphone`, `iap2_*`) are built against this kernel. |
| screens | `screens/make_screens.py` draws them from CatPlay's logo and Exo 2 font (OFL), both from your CatPlay clone. CatPlay itself encodes the bar animation (`--bc-encode-loop`, QP 26, run under qemu). |
| Bluetooth | BlueZ 5 `bluetoothd` and `dbus-daemon` with exactly the libraries they need, from Alpine 3.21 armv7 packages (`bluetooth/fetch_alpine.py`). |
| rootfs | `rootfs/hook.sh` runs on the root file system from your dump, inside ludwig-v's `update_flash_dump.sh`. It removes Carlinkit's CarPlay programs (`rootfs/remove.txt`), checks the dump has the parts the kit needs, sets the hotspot settings it changes (your hotspot name and password stay), adds `rootfs/overlay` (the kit's start-up, plus Carlinkit's Wi-Fi/Bluetooth scripts from 2023.10.31.1425, already edited) and installs CatPlay. |
| image | ludwig-v's repacker with `SANITIZE_ROOTFS=0` (your identity stays), `UBOOT_BOOTDELAY=0` and the kit device tree. |

## Credits and licences

- CatPlay © ninja- / catplay-labs. Kit patches to CatPlay are offered back upstream. CatPlay has no published
  licence. The ready-built parts in the release include a CatPlay program built from its source with this
  kit's patches. We've asked the author about this (catplay-labs/catplay#79) and will take it down if asked.
- The release's parts file also holds ludwig-v's image tool (GPL-3.0, licence included) and BlueZ/D-Bus from
  Alpine Linux packages. Its `SOURCES.txt` says where each part comes from.
- Linux kernel port © ludwig-v and contributors, GPL-2.0. Kernel patches in `kernel/` are GPL-2.0.
- `kernel/apply-bundle.py` is from rctphone's [carlinkit-entware](https://github.com/rctphone/carlinkit-entware), GPL-2.0.
- Exo 2 font: SIL Open Font License.
- Everything else in this kit: MIT (see LICENSE, which lists the exceptions).
