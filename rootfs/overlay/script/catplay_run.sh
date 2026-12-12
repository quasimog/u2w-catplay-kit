#!/bin/sh
# : CatPlay launcher (3.4.1: black box trim) (2.0e: safety restarts also reset the USB link to the car;
#   2.0d: CatPlay and BlueZ run from squashfs images, no unpacking;
#   2.0c: black-screen recovery, black box lasts the whole drive).  catplay_run.sh unpack | run
#   unpack: CatPlay + its BlueZ 5 / D-Bus kit from /usr/lib/catplay (lzma) into RAM (/tmp/cp), checked by md5.
#   run:    message bus, BlueZ 5, CatPlay's USB drivers, CatPlay; restarts CatPlay if it stops.
# Never runs in bench mode. Logs: /tmp/cp/*.log (RAM), a short summary on flash in /script/blackbox/catplay_vb.log
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
# CatPlay's built-in D-Bus library looks for /usr/var/run/dbus/...; our bus listens at /var/run/dbus/...
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/var/run/dbus/system_bus_socket
C=/tmp/cp; S=/usr/lib/catplay; K=/lib/modules/$(uname -r)/extra
F=/script/blackbox/catplay_vb.log; mkdir -p $C /script/blackbox
[ -f $F ] && [ $(wc -c < $F) -gt 16384 ] && tail -n 60 $F > $F.new && mv $F.new $F
up() { read u r < /proc/uptime; echo ${u%.*}; }
say() { echo "$(up)s $*" >> $C/run.log; }
flog() { echo "$(up)s $*" >> $F; say "$*"; [ -n "$BF" ] && [ -f $BF ] && echo "!! $(up)s $*" >> $BF; }
LDM="$C/lib/ld-musl-armhf.so.1 --library-path $C/lib"
# kit: each dongle makes its own 40-hex serial for the fake iPhone the car sees, once, and keeps it
if [ ! -s /etc/device_serial ]; then hexdump -n 20 -e '20/1 "%02x"' /dev/urandom > /etc/device_serial && sync; fi
SERIAL=$(cat /etc/device_serial)

# Speed matters: the car power-cycles its USB port if no device shows up within ~15 s of power-on
# (1.0.2's fake iPhone was ready at 7 s). So CatPlay is unpacked and started first; BlueZ comes after.
# 2.0d speed: instead of unpacking 13 MB of CatPlay and 3.4 MB of BlueZ into memory at every power-up
# (about 5 s each, fighting each other for the processor), both live in read-only compressed images
# (squashfs) that Linux reads piece by piece as the programs need them. CatPlay: xz (catplay.sqfs),
# BlueZ kit: zstd (btkit.sqfs, the fastest to read). The squashfs driver is 4 small modules in extra/.
# If an image is missing, the old .lzma files are used as before.
sq_mods() {
  grep -q squashfs /proc/filesystems && return 0
  for m in xxhash zstd_common zstd_decompress squashfs; do [ -d /sys/module/$m ] || insmod $K/$m.ko || { flog "insmod $m FAILED"; return 1; }; done
}
sq_mount() {  # sq_mount <image> <dir>
  grep -q " $2 squashfs " /proc/mounts && return 0
  mkdir -p $2; sq_mods && mount -t squashfs -o loop,ro $1 $2 || { flog "MOUNT FAILED $1"; return 1; }
}
unpack_cp() {
  if [ -f $S/catplay.sqfs ]; then
    sq_mount $S/catplay.sqfs /tmp/sq_cp || return 1
    ln -sf /tmp/sq_cp/catplay_c2a $C/catplay_c2a; say "CatPlay image mounted"; return 0
  fi
  nice -n -10 lzcat $S/catplay_c2a.lzma > $C/catplay_c2a || { flog "UNPACK FAILED catplay"; return 1; }
  chmod 755 $C/catplay_c2a
  [ "$(md5sum $C/catplay_c2a | cut -c1-32)" = "$(grep ' ./catplay_c2a$' $S/md5sums | cut -c1-32)" ] || { flog "UNPACK CHECK FAILED (catplay md5)"; return 1; }
  say "CatPlay unpacked"
}
unpack_kit() {
  if [ -f $S/btkit.sqfs ]; then
    sq_mount $S/btkit.sqfs /tmp/sq_kit || return 1
    ln -sf /tmp/sq_kit/bluetoothd /tmp/sq_kit/dbus-daemon $C/; ln -sfn /tmp/sq_kit/lib $C/lib
    touch $C/.unpacked; say "Bluetooth kit image mounted"; return 0
  fi
  # (2.0b tried lzmadec here: no measurable gain at boot, where the processor is shared, so back to lzcat)
  lzcat $S/alpine.tar.lzma | tar -xf - -C $C || { flog "UNPACK FAILED alpine kit"; return 1; }
  chmod 755 $C/bluetoothd $C/dbus-daemon $C/lib/ld-musl-armhf.so.1
  # (CatPlay itself was already checked by unpack_cp)
  (cd $C && grep -v ' ./catplay_c2a$' $S/md5sums | md5sum -c - > $C/md5check.log 2>&1) || { flog "UNPACK CHECK FAILED (md5)"; return 1; }
  touch $C/.unpacked; say "Bluetooth kit unpacked"
}
unpack() { unpack_cp && unpack_kit; }

config() {
  PW=$(sed -n 's/^wpa_passphrase=//p' /etc/hostapd.conf)
  SSID=$(sed -n 's/^ssid=//p' /etc/hostapd.conf); CH=$(sed -n 's/^channel=//p' /etc/hostapd.conf)
  BTNAME=$(cat /etc/bluetooth_name 2>/dev/null); [ -n "$BTNAME" ] || BTNAME="BattleCat"
  mkdir -p /var/lib/catplay /var/run/dbus /var/lib/bluetooth
  printf '[General]\nName = %s\nDiscoverableTimeout = 0\nPairableTimeout = 0\nFastConnectable = true\n[Policy]\nAutoEnable = true\n' "$BTNAME" > $C/main.conf
  cat > $C/c2a.toml <<T
debug = true
persist_dir = "/var/lib/catplay/"

[mfi]
selftest = false

[mfi.i2c]
bus_offset = 1
dev_addr = 0x11
timeout_ms = 1000

[mfi.server]
enabled = false
bind = "127.0.0.1:9000"

[bluetooth]
enabled = false
device = "hci0"
name = "$BTNAME"

[wifi]
enabled = false
device = "wlan0"

[wifi_network]
ssid = "$SSID"
password = "$PW"
wpa = true
channel = $CH

[gadget]
enabled = true
pinned = false
udc_car = "ci_hdrc.1"
T
  chmod 600 $C/c2a.toml
  say "settings written (bt name '$BTNAME', ssid '$SSID', ch $CH, car plug ci_hdrc.1)"
}

modules() {
  [ -d /sys/module/g_iphone ] && { [ -d /sys/module/iap2_char ] && return 0; rmmod g_iphone; }  # 3.1 speed: built-in checks
  for m in iap2_char iap2_usb_bulk iap2_scan iap2_hid; do
    [ -d /sys/module/$m ] || insmod $K/$m.ko || { flog "insmod $m FAILED"; return 1; }
  done
  insmod $K/g_iphone.ko iphone_serial="$SERIAL" || { flog "insmod g_iphone FAILED"; return 1; }
  say "CatPlay USB drivers loaded"
}

alive() { [ -f $1 ] && read ap < $1 && kill -0 $ap 2>/dev/null; }  # 2.7 speed: no extra program per check
start_bus() {
  [ -e $C/.unpacked ] || return 0
  alive $C/dbus.pid || { rm -f /var/run/dbus/system_bus_socket $C/dbus.pid; $LDM $C/dbus-daemon --config-file=$S/dbus.conf --fork && say "dbus-daemon started"; }
}
start_bt() {
  [ -e $C/.unpacked ] || return 0
  hciconfig hci0 >/dev/null 2>&1 || return 0
  alive $C/bluetoothd.pid && return 0
  $LDM $C/bluetoothd -n -f $C/main.conf >> $C/bluetoothd.log 2>&1 &
  echo $! > $C/bluetoothd.pid; say "bluetoothd started pid $!"
}
# --- flash black box (survives power-off): CatPlay + BlueZ + kernel USB/Bluetooth lines, repeats collapsed
# (each distinct message kept at most 3 times; CatPlay's message dumps left out, lines cut at 240 characters),
# 60 KB per start-up, then status lines (on every change and every 5 minutes) up to 90 KB; last 6 start-ups;
# saved every 3 s for the first minute (the car cuts short power-ups), then every 15 s: /script/blackbox/catplay_boot_N.log
BB=/script/blackbox
NOISE='(Outgoing|Incoming) packet|catplay_fb::renderer|trace_time|rtsp_transmitter\] (Sending request|Received response)|rtsp_receiver\] (Received request|Sending response): *$|\] Late frame \('
# 3.4.1 black box trim (2026-12-11): the 60 KB filled in 68 s on a car drive with music, because lines whose only
# difference is a number ("answered in 142 us", "late frame 12 ms, 37 total") each counted as new. Repeats are now
# compared with the numbers left out, the empty request/response lines are dropped, and late picture frames are
# counted instead of logged (one line every 30 s or more while they happen).
# Screen hand-overs (reverse camera, CarPlay button) are always kept, however often they repeat.
KEEP='Proxying car command (ChangeModes|RequestUI)|Scheduling screen|first video frame|asking the iPhone for a keyframe|Progressing -> |Peer rejected|still borrows|ERROR|panicked'
bb_init() {
  n=$(cat $BB/catplay_boot.idx 2>/dev/null); n=$(( ${n:-0} + 1 )); echo $n > $BB/catplay_boot.idx
  rm -f $BB/catplay_boot_$((n-6)).log $BB/catplay_boot_$((n-7)).log $BB/catplay_boot_$((n-8)).log; BF=$BB/catplay_boot_$n.log
  { echo "== start-up $n, $(cat /etc/battlecat_version | cut -c1-40), clock $(date '+%H:%M:%S'), uptime $(up)s"; } > $BF
  rm -f $C/.bb_*; sync
}
bb_take() {  # bb_take <tag> : new lines on stdin -> black box (2.0c: never past 60 KB)
  room=$((60000 - $(wc -c < $BF))); [ $room -gt 0 ] || { cat > /dev/null; return 0; }
  # 2.0c: CatPlay lines must start with its time stamp: drops the hex dumps, CSeq and plist lines that filled
  # the whole black box in 50 s on the 2026-12-09 drive home
  if [ "$1" = "[catplay]" ]; then K='^\[ *[0-9]+\.[0-9]+s '; else K=.; fi
  tr -d '\033' | sed 's/\[[0-9;]*m//g' | grep -E "$K" | grep -vE "$NOISE" | cut -c1-240 | awk -v KF=$C/.bb_keys -v T="$1" -v KEEP="$KEEP" '
    BEGIN { while ((getline l < KF) > 0) { i = index(l, "\t"); c[substr(l, i+1)] = substr(l, 1, i-1) } }
    { k = $0; sub(/^\[ *[0-9.]+s? */, "", k); gsub(/[0-9]+/, "#", k)
      if ($0 ~ KEEP || c[k] < 3) print T " " $0; c[k]++ }
    END { for (k in c) print c[k] "\t" k > KF }' | awk -v R=$room '{ n += length($0) + 1; if (n > R) exit; print }' >> $BF
}
bb_line() { echo "-- $(up)s: catplay $(alive $C/catplay.pid && echo up || echo DOWN), state $(cat $C/.sw_state 2>/dev/null), bluetoothd $(alive $C/bluetoothd.pid && echo up || echo DOWN), role $(cat /sys/class/usb_role/ci_hdrc.1-role-switch/role 2>/dev/null), plug $(cat /sys/class/udc/ci_hdrc.1/state 2>/dev/null), phones on wifi $(grep -c wlan0 /proc/net/arp), mem free $(free | awk '/Mem/{print $4}')"; }
bb_tick() {
  [ -n "$BF" ] && [ -f $BF ] || return 0
  # 3.1 speed: first save once the hotspot is up (or 15 s); each save starts ~40 small programs. Start-up
  # problems still go straight in (flog), and nothing is lost: the first save picks up everything so far.
  [ -e /tmp/wifi_status ] || [ $(up) -ge 15 ] || return 0
  if [ $(wc -c < $BF) -ge 59000 ]; then
    [ -e $C/.bb_full ] || { echo "== black box full at $(up)s (status lines only from here)" >> $BF; touch $C/.bb_full; }
    bb_status; return 0
  fi
  for src in catplay bluetoothd; do
    f=$C/$src.log; [ -f $f ] || continue
    sz=$(wc -c < $f); off=$(cat $C/.bb_off_$src 2>/dev/null); off=${off:-0}; [ $sz -lt $off ] && off=0
    if [ $sz -gt $off ]; then
      tail -c +$((off + 1)) $f | head -c $((sz - off)) > $C/.bb_chunk
      if [ $src = catplay ]; then
        l=$(grep -c "\] Late frame (" $C/.bb_chunk); lt=$(cat $C/.bb_late 2>/dev/null); echo $(( ${lt:-0} + l )) > $C/.bb_late
      fi
      bb_take "[$src]" < $C/.bb_chunk; rm -f $C/.bb_chunk
    fi
    echo $sz > $C/.bb_off_$src
  done
  # late picture frames: one count line, at most every 30 s, only while new ones arrive
  lt=$(cat $C/.bb_late 2>/dev/null); lt=${lt:-0}; lp=$(cat $C/.bb_late_p 2>/dev/null); lp=${lp:-0}; lw=$(cat $C/.bb_late_t 2>/dev/null); lw=${lw:-0}
  if [ $lt -gt $lp ] && [ $(( $(up) - lw )) -ge 30 ] && [ $(wc -c < $BF) -lt 90000 ]; then
    echo "-- $(up)s: late picture frames: $((lt - lp)) in the last $(( $(up) - lw )) s ($lt in all)" >> $BF
    echo $lt > $C/.bb_late_p; up > $C/.bb_late_t
  fi
  last=$(cat $C/.bb_dmesg 2>/dev/null); last=${last:-0}
  dmesg | grep -E "iPhone|role|udc|ci_hdrc|ncm|cdc|usb [0-9]|USB disconnect|new high-speed|Bluetooth|hci|brcmf|wlan0|Oops|BUG" | awk -v L=$last '{ t = $0; sub(/^\[ */, "", t); sub(/\].*/, "", t); if (t + 0 > L + 0) print }' > $C/.bb_new
  if [ -s $C/.bb_new ]; then bb_take "[kernel]" < $C/.bb_new; tail -n 1 $C/.bb_new | sed 's/^\[ *//; s/\].*//' > $C/.bb_dmesg; fi
  bb_status
}
# status line on every change (mem free left out of the comparison) and every 5 minutes, up to 90 KB
bb_status() {
  [ $(wc -c < $BF) -lt 90000 ] || return 0
  bb_line > $C/.bb_status
  sed 's/-- [0-9]*s//; s/, mem free.*//' $C/.bb_status > $C/.bb_s1
  hb=$(cat $C/.bb_hb 2>/dev/null); hb=${hb:-0}
  if ! cmp -s $C/.bb_s1 $C/.bb_s2 2>/dev/null || [ $(( $(up) - hb )) -ge 300 ]; then
    cat $C/.bb_status >> $BF; cp $C/.bb_s1 $C/.bb_s2; up > $C/.bb_hb
  fi
  sync
}

# --- swap recorder: the moment the car plug turns "host" (CatPlay's role swap with the car), save every new
# kernel line + plug state to flash every 0.3 s for 8 s: /script/blackbox/swap_N.log (N = start-up number)
swapwatch() {
  R=/sys/class/usb_role/ci_hdrc.1-role-switch/role; n=$(cat $BB/catplay_boot.idx); W=$BB/swap_$n.log
  rm -f $BB/swap_$((n-4)).log $BB/swap_$((n-5)).log $BB/swap_$((n-6)).log $BB/swap_$((n-7)).log $BB/swap_$((n-8)).log; k=0
  # early window: the car's start-ups have ended between 3 and 11 s, between black-box saves,
  # so from 3 s to 20 s after power-on also save every new kernel line every 0.3 s
  echo "== early window from $(cut -d" " -f1 /proc/uptime)s" >> $W; last=0
  while false; do  # early window off (test)
    dmesg | awk -v L=$last '{ t = $0; sub(/^\[ */, "", t); sub(/\].*/, "", t); if (t + 0 > L + 0) print }' | grep -vE "brcmf|sdhci|Bluetooth: (HCI|L2CAP|SCO|RFCOMM|Core)|usbcore: registered" > /tmp/cp/.sw_new
    if [ -s /tmp/cp/.sw_new ]; then cat /tmp/cp/.sw_new >> $W; last=$(tail -n 1 /tmp/cp/.sw_new | sed 's/^\[ *//; s/\].*//'); fi
    [ "$last" = 0 ] && last=$(dmesg | tail -n 1 | sed 's/^\[ *//; s/\].*//')
    if [ -f $C/catplay.log ]; then csz=$(wc -c < $C/catplay.log); coff=${coff:-0}
      [ $csz -gt $coff ] && tail -c +$((coff + 1)) $C/catplay.log | head -c $((csz - coff)) | tr -d '\033' | sed 's/\[[0-9;]*m//g' | grep -vE "$NOISE" | sed 's/^/[catplay] /' >> $W; coff=$csz; fi
    echo "-- $(cut -d" " -f1 /proc/uptime)s catplay $(alive $C/catplay.pid && echo up || echo not-yet) role $(cat $R 2>/dev/null) plug $(cat /sys/class/udc/ci_hdrc.1/state 2>/dev/null)" >> $W
    sync; usleep 300000
  done
  while [ ! -e /tmp/bench_mode_active ]; do
    role=; read role < $R 2>/dev/null  # 2.7 speed: built-in read
    if [ "$role" = host ]; then
      k=$((k+1)); t0=$(cut -d" " -f1 /proc/uptime); echo "== swap $k to host at ${t0}s" >> $W
      last=$(dmesg | tail -n 60 | grep -E "setting usb role.*host" | tail -n 1 | sed 's/^\[ *//; s/\].*//'); last=${last:-0}
      last=$(awk -v l=$last 'BEGIN{printf "%.6f", l-0.001}')
      j=0; while [ $j -lt 5 ]; do  # 3.1 speed: 8 s window kept, saved every 2 s (was every 0.3 s; kernel lines carry their own times)
        dmesg | awk -v L=$last '{ t = $0; sub(/^\[ */, "", t); sub(/\].*/, "", t); if (t + 0 > L + 0) print }' > /tmp/cp/.sw_new
        if [ -s /tmp/cp/.sw_new ]; then cat /tmp/cp/.sw_new >> $W; last=$(tail -n 1 /tmp/cp/.sw_new | sed 's/^\[ *//; s/\].*//'); fi
        echo "-- $(cut -d" " -f1 /proc/uptime)s role $(cat $R) plug $(cat /sys/class/udc/ci_hdrc.1/state 2>/dev/null) usb $(ls /sys/bus/usb/devices 2>/dev/null | tr '\n' ' ')" >> $W
        sync; sleep 2; j=$((j+1))
      done
      tr -d '\033' < $C/catplay.log | sed 's/\[[0-9;]*m//g' | tail -n 25 | sed 's/^/[catplay] /' >> $W; sync
      while [ "$(cat $R 2>/dev/null)" = host ] && [ ! -e /tmp/bench_mode_active ]; do sleep 1; done
      [ $k -ge 3 ] && return 0
    fi
    usleep 500000  # 2.7 speed: was every 0.2 s
  done
}

# --- 2.0b safety restart. car run 2 on 2026-12-09: the car offered CarPlay over USB (its "CarPlay" service
# found on eth0) while CatPlay waited for that offer, but CatPlay never answered and sat there until unplugged.
# Good runs answer within 0.5 s. If 4 s pass with no answer, restart CatPlay (at most twice per power-up).
# Only acts while CatPlay's car side says WaitingForInvite, so it can never interrupt a running CarPlay.
invitewatch() {
  off=0; st=; found=0; n=0
  while [ ! -e /tmp/bench_mode_active ] && [ $n -lt 2 ]; do
    if [ -f $C/catplay.log ]; then
      sz=$(wc -c < $C/catplay.log); [ $sz -lt $off ] && off=0
      if [ $sz -gt $off ]; then
        tail -c +$((off + 1)) $C/catplay.log | head -c $((sz - off)) | grep -oE "carplay_tx_gadget::client.{0,12} Progressing -> [A-Za-z]+|Found new service CarPlay._airplay._tcp.local. on iface eth0" | while read l; do
          case "$l" in Found*) echo F;; *) echo "S ${l##*-> }";; esac; done > $C/.iw_new
        off=$sz
        while read k v; do
          if [ "$k" = S ]; then st=$v; found=0; elif [ "$st" = WaitingForInvite ] && [ $found = 0 ]; then found=$(cut -d" " -f1 /proc/uptime | tr -d .); fi
        done < $C/.iw_new
      fi
    fi
    if [ $found != 0 ] && [ "$st" = WaitingForInvite ] && [ $(( $(cut -d" " -f1 /proc/uptime | tr -d .) - found )) -ge 800 ]; then
      n=$((n + 1)); restart_fresh "car offered CarPlay but CatPlay did not answer in 8 s (#$n)"; found=0; st=
    fi
    if [ $(up) -lt 120 ]; then sleep 1; else sleep 2; fi  # 2.7 speed: was every 0.5 s (the limit is 8 s)
  done
}

# --- 2.0c black-screen recovery. Drive home 2026-12-09: CarPlay stayed up on the car but went black and
# never came back; nothing on the phone. The car link was fine; the iPhone link had dropped and CatPlay never
# got it back. CatPlay's own state (prod_gadget) is Running only while both the car and the iPhone are connected.
# Two signs the iPhone link is gone: CatPlay leaves Running while the car is still connected (plug role host),
# or CatPlay still says Running but almost nothing arrives over Wi-Fi (fewer than 20 packets in 10 s; a live
# CarPlay picture is hundreds a second). Either way, if it isn't fixed within 15 s, restart CatPlay. After a
# restart, if the iPhone isn't back within 60 s, try again: at most 3 per power-up.
# Never acts during start-up (only after CatPlay has been Running) or once the car has gone (first time).
screenwatch() {
  off=0; st=; lost=0; n=0; R=/sys/class/usb_role/ci_hdrc.1-role-switch/role; W=/sys/class/net/wlan0/statistics/rx_packets
  pk=0; pt=0; quiet=0
  while [ ! -e /tmp/bench_mode_active ]; do
    if [ -f $C/catplay.log ]; then
      sz=$(wc -c < $C/catplay.log); [ $sz -lt $off ] && off=0
      if [ $sz -gt $off ]; then
        tail -c +$((off + 1)) $C/catplay.log | head -c $((sz - off)) | grep -oE "catplay_c2a::prod_gadget.{0,12} Progressing -> [A-Za-z]+" | sed 's/.*-> //' > $C/.sw_new
        off=$sz
        while read v; do
          if [ "$v" = Running ]; then
            [ $lost != 0 ] && flog "iPhone back: CarPlay running again"
            lost=0
          elif [ "$st" = Running ]; then
            lost=$(up); flog "iPhone link lost (CatPlay $v) while the car is connected"
          fi
          st=$v
        done < $C/.sw_new
        [ -n "$st" ] && echo $st > $C/.sw_state
      fi
    fi
    # Wi-Fi traffic check every 10 s while CatPlay says Running
    if [ "$st" = Running ] && [ $(( $(up) - pt )) -ge 10 ]; then
      p=$(cat $W 2>/dev/null); p=${p:-0}
      if [ $pt != 0 ] && [ $((p - pk)) -lt 20 ]; then
        [ $lost = 0 ] && { lost=$(up); quiet=1; flog "iPhone picture stopped: only $((p - pk)) Wi-Fi packets in 10 s (CatPlay still says Running)"; }
      elif [ $quiet = 1 ]; then flog "Wi-Fi traffic back ($((p - pk)) packets in 10 s)"; lost=0; quiet=0; fi
      pk=$p; pt=$(up)
    elif [ "$st" != Running ]; then pt=0; quiet=0; fi
    if [ $lost != 0 ]; then
      if [ $n = 0 ] && [ "$(cat $R 2>/dev/null)" != host ]; then lost=0; flog "car disconnected too: no restart"
      elif [ $(( $(up) - lost )) -ge $([ $n = 0 ] && echo 15 || echo 60) ]; then
        if [ $n -ge 3 ]; then flog "iPhone still not back after 3 restarts: giving up this power-up"; lost=0
        else n=$((n + 1)); restart_fresh "Black screen: iPhone not back in $(( $(up) - lost )) s (#$n)"; lost=$(up); st=; pt=0; quiet=0; fi
      fi
    fi
    sleep 2
  done
}

# --- 2.0e: a safety restart must also make the car start over. car test 2026-12-09 (start-up 91): CatPlay
# was restarted but the USB link stayed up, the car never redid its side and showed "No Device" until unplugged.
# So: stop CatPlay, remove its fake-iPhone USB device (as bench mode does) and let go of the plug for 1 s. To the
# car that is an unplug; the supervisor then starts CatPlay, which creates the device again like at power-up.
restart_fresh() {  # restart_fresh <reason>
  flog "$1: restarting CatPlay with a fresh USB link"
  touch $C/.resetting   # the supervisor waits until the USB link is reset
  kill $(cat $C/catplay.pid) 2>/dev/null
  rw=0; while alive $C/catplay.pid && [ $rw -lt 10 ]; do usleep 200000; rw=$((rw+1)); done
  alive $C/catplay.pid && kill -9 $(cat $C/catplay.pid) 2>/dev/null
  for rd in /sys/class/iphone/*; do rk=${rd##*/}; case $rk in create|remove) ;; *) [ -d "$rd" ] && echo "$rk" > /sys/class/iphone/remove 2>/dev/null;; esac; done
  echo none > /sys/class/usb_role/ci_hdrc.1-role-switch/role 2>/dev/null
  sleep 1
  flog "USB link reset (role $(cat /sys/class/usb_role/ci_hdrc.1-role-switch/role 2>/dev/null))"
  rm -f $C/.resetting
}

trim() { for l in $C/catplay.log $C/bluetoothd.log; do [ -f $l ] && [ $(wc -c < $l) -gt 3000000 ] && { tail -c 600000 $l > $l.t; cat $l.t > $l; rm -f $l.t; }; done; }

run() {
  [ -e /tmp/bench_mode_active ] && exit 0
  echo $$ > $C/supervisor.pid; rm -f $C/.resetting
  bb_init
  swapwatch &
  invitewatch &
  screenwatch &
  [ -f /script/usbreset_test.sh ] && { mv /script/usbreset_test.sh /tmp/usbreset_test.sh; sh /tmp/usbreset_test.sh & }
  modules
  if [ ! -x $C/catplay_c2a ] || [ -e $C/.cp_bad ]; then unpack_cp || { touch $C/.cp_bad; flog "CatPlay not started: unpack failed"; exit 1; }; fi
  # vB speed: the BlueZ kit unpacks alongside CatPlay's start and the Wi-Fi start (it used to wait until after)
  config
  (cd $C && RUST_LOG=${RUST_LOG:-$(cat /script/catplay_rust_log 2>/dev/null || echo info)} exec nice -n -10 $C/catplay_c2a >> $C/catplay.log 2>&1) &
  echo $! > $C/catplay.pid; flog "CatPlay started (vB, boot at $(up)s)"
  # 2.0d: the Bluetooth kit after CatPlay's start (CatPlay is what the car needs first), alongside it
  [ -e $C/.unpacked ] || ( sh $0 unpack_kit ) &
  bb_tick
  restarts=0; last=0; tick=0
  while [ ! -e /tmp/bench_mode_active ]; do
    start_bus; start_bt
    if ! alive $C/catplay.pid && [ ! -e $C/.resetting ]; then
      if true; then restarts=$((restarts+1)); flog "CatPlay stopped, restart #$restarts"; echo $restarts > $C/restarts; fi
      [ $restarts -gt 30 ] && { flog "CatPlay restarted 30 times: giving up this boot"; exit 1; }
      [ $restarts -gt 5 ] && sleep 10
      (cd $C && RUST_LOG=${RUST_LOG:-$(cat /script/catplay_rust_log 2>/dev/null || echo info)} exec nice -n -10 $C/catplay_c2a >> $C/catplay.log 2>&1) &
      echo $! > $C/catplay.pid
    fi
    trim; tick=$((tick + 1)); { [ $(up) -lt 60 ] && [ $((tick % 2)) -eq 1 ] || [ $((tick % 5)) -eq 1 ]; } && bb_tick  # 2.7 speed: every other pass in the first minute
    # vB speed: look every half second until Bluetooth is running (it used to wait up to 3 s per look)
    # 2.0b: still one pass every 3 s, but a stopped CatPlay is noticed within 0.5 s
    if alive $C/bluetoothd.pid || [ $(up) -gt 45 ]; then n=0; while [ $n -lt 6 ] && alive $C/catplay.pid; do usleep 500000; n=$((n+1)); done; else n=0; while [ $n -lt 6 ] && ! { [ -e $C/.unpacked ] && [ -e /sys/class/bluetooth/hci0 ]; }; do usleep 500000; n=$((n+1)); done; fi
  done
  bb_tick; echo "== bench mode at $(up)s: CatPlay stopped on purpose" >> $BF; sync
}

case "$1" in resettest) restart_fresh "bench test of the USB reset";; unpack) unpack;; unpack_kit) unpack_kit || flog "Bluetooth kit unpack failed: CatPlay runs without Bluetooth";; run) run;; *) echo "usage: $0 unpack|run"; exit 1;; esac
