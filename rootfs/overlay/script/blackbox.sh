#!/bin/sh
# step6: black box recorder v13 (v13: audio_NNNN.log program log after 60/150 s of CarPlay) v9 (v7: AUDIO lines; v8: 'stuck' snapshot when a phone is on Wi-Fi but CarPlay doesn't start;
#        v9: one honest car= reading: the car's USB network link usb0 when it exists, else the car port's gadget state;
#        v10: 'alive' mark so the next boot knows how long this one REALLY ran, kernel USB moments from before the
#        recorder started (with kernel times), the real clock once the phone sets it, self-reset messages;
#        v12: Bluetooth snapshots at 30 s and 60 s (bt_NNNN.log);
#        v11: car capture also lists which shared libraries the running programs have loaded). Started by /script/custom_late.sh at every boot.
# Writes what happens (programs starting/stopping, car USB link, phone on Wi-Fi, heat, memory)
# to /script/blackbox/boot_NNNN.log on flash, so it survives the car being switched off.
# Light: one check every 3 s, writes only when something changes plus one line a minute.
export PATH=/tmp/bin:/usr/sbin:/usr/bin:/sbin:/bin
D=/script/blackbox; KEEP=8; CAP=49152
mkdir -p $D
n=$(cat $D/count 2>/dev/null); n=$((${n:-0} + 1)); echo $n > $D/count
L=$D/boot_$(printf %04d $n).log
i=$((n - KEEP)); while [ $i -gt 0 ] && [ -e $D/boot_$(printf %04d $i).log ]; do rm -f $D/boot_$(printf %04d $i).log; i=$((i - 1)); done
PREV=$D/boot_$(printf %04d $((n - 1))).log
ALIVE=$D/alive; PREV_ALIVE=$(cat $ALIVE 2>/dev/null)   # v10: "<boot> <uptime>" of the last alive mark

up() { read u r < /proc/uptime; echo ${u%.*}; }
full() { [ $(wc -c < $L) -ge $CAP ]; }
log() { full || echo "$(up)s $*" >> $L; }
rd() { [ -r "$1" ] && { read v < "$1"; echo "$v"; } || echo "-"; }
# v9: the car plug is controller ci_hdrc.1 (v4-v8 read ci_hdrc.0, the internal one, so it always said "not attached").
# The car first sees the dongle as a gadget (gadget-configured), then swaps roles (do_hnp): the dongle becomes USB host
# and the real car link is the network usb0 (cdc_ncm). So car= is usb0-<up|down> when usb0 exists, else gadget-<state>.
CARF=/sys/class/udc/ci_hdrc.1/state
car() { if [ -e /sys/class/net/usb0/operstate ]; then echo usb0-$(cat /sys/class/net/usb0/operstate)
        elif [ -r $CARF ]; then echo gadget-$(cat $CARF | tr ' ' '_'); else echo none; fi; }
# The dongle's "wl" tool doesn't work (answers "AIDEN 2 ..."), so count phones from the address table
wifi() { awk '$6=="wlan0" && $3=="0x2"' /proc/net/arp | wc -l | tr -d ' '; }
# v4: CarPlay programs' own trouble messages (audio re-buffering, link timeouts) from the RAM log, saved to flash
TTY=/tmp/ttyLog; [ -e $TTY ] || TTY=/tmp/userspace.log
WPAT='Re-buffering|Buffering issues|JB buffer is empty|JB buffer not enough|Jitter Buffer pop overtime|Send to Host timeout|Connect HU timeout|Idle timeout|reset connection|buffer overrun|UNDERRUN|Pop input Audio buffer not enough|Network Read Timeout|Network Connect Timeout|ResetBoxPower|ThenReboot|Reboot by|reboot now'
# v7: CarPlay audio-channel events (main/alt audio set up / torn down, mode changes, ducking), to find the skip beep
APAT='audio setting up|audio torn down|audio start failed|audio setup failed|Modes changed|ucking audio|BOX_TMP_DATA_AUDIO_TYPE|AUDIO_PHONECALL'
off=$(wc -c < $TTY 2>/dev/null); off=${off:-0}; warns=0; wmin=0; wlogged=0; amin=0; alogged=0; atotal=0
[ "$(echo abc | head -c 1 2>/dev/null)" = "a" ] && HEADC=1 || HEADC=0
warn_scan() {
  sz=$(wc -c < $TTY 2>/dev/null); sz=${sz:-0}
  [ $sz -lt $off ] && off=0                    # log was trimmed: start again from the top
  [ $sz -eq $off ] && return
  if [ $((sz - off)) -gt 262144 ]; then log "warn scan: skipped $((sz - off)) bytes (log grew too fast)"; off=$sz; return; fi
  if [ $HEADC -eq 1 ]; then tail -c +$((off + 1)) $TTY 2>/dev/null | head -c $((sz - off)) | grep -E "$WPAT|$APAT" > /tmp/.bb_scan 2>/dev/null
  else tail -c +$((off + 1)) $TTY 2>/dev/null | grep -E "$WPAT|$APAT" > /tmp/.bb_scan 2>/dev/null; fi
  grep -E "$WPAT" /tmp/.bb_scan > /tmp/.bb_warn 2>/dev/null
  grep -E "$APAT" /tmp/.bb_scan 2>/dev/null | grep -v -E "$WPAT" > /tmp/.bb_aud
  m=$(( $(up) / 60 )); [ $m -ne $amin ] && { amin=$m; alogged=0; }
  while read -r line; do                       # v7: at most 15 audio lines a minute go to flash
    [ $alogged -ge 15 ] || [ $atotal -ge 120 ] && break   # and at most 120 per power-up, so health lines always fit
    log "AUDIO $(echo "$line" | cut -c1-180)"; alogged=$((alogged + 1)); atotal=$((atotal + 1))
  done < /tmp/.bb_aud
  off=$sz
  nw=$(wc -l < /tmp/.bb_warn | tr -d ' '); [ "$nw" -gt 0 ] 2>/dev/null || return
  warns=$((warns + nw))
  m=$(( $(up) / 60 )); [ $m -ne $wmin ] && { wmin=$m; wlogged=0; }
  while read -r line; do                       # at most 6 warning lines a minute go to flash; all are counted
    [ $wlogged -ge 6 ] && break
    log "WARN $(echo "$line" | cut -c1-180)"; wlogged=$((wlogged + 1))
  done < /tmp/.bb_warn
}
# Live network connections: from Wi-Fi devices over IPv4 (192.168.50.x) and over IPv6 (CarPlay uses both)
sess() { echo "v4=$(awk '$4=="01" && substr($3,3,6)=="32A8C0"' /proc/net/tcp | wc -l | tr -d ' ') v6=$(awk 'NR>1 && $4=="01"' /proc/net/tcp6 2>/dev/null | wc -l | tr -d ' ')"; }
procs() { ps | awk '{n=$5; sub(/.*\//,"",n)} n~/^(ARMadb-driver|fakeiOSDevice|AppleCarPlay|ARMiPhoneIAP2|bluetoothDaemon|hostapd|mdnsd|hwSecret|udhcpd|hcid|boa)$/ && !(n in s) {s[n]=$1} END {for (k in s) print k":"s[k]}' | sort | tr '\n' ' '; }
# v4: phone signal (dBm, weakest connected device) from our own wlx tool, if installed
if [ -x /script/wlx ]; then rssi() { /script/wlx stations 2>/dev/null | awk 'NF>=2 && $2 ~ /^-[0-9]+$/ {if (m=="" || $2<m) m=$2} END {print (m=="" ? "-" : m)}'; }
else rssi() { echo "-"; }; fi
cpu_t() { read c a b d e f g h i < /proc/stat; echo "$((a+b+d+g+h)) $((a+b+d+e+f+g+h))"; }
last_snap=0
snap() {   # recent program log + kernel messages, at most once every 20 s
  ts=$(up); [ $((ts - last_snap)) -ge 20 ] || return; last_snap=$ts; full && return
  { echo "----- $1: last program log lines"; tail -n 40 /tmp/ttyLog 2>/dev/null; echo "----- last kernel lines"; dmesg | tail -n 12; echo "-----"; } >> $L
}
# v5 "car capture": how the car introduces itself over USB (role swap, certificate, network). Separate small file,
# newest 4 capture files kept (v6: old ones are only removed when a new capture is written), at most 3 per boot, 16 KB cap.
J=$D/jeep_$(printf %04d $n).log; cap_at=0; caps=0
jeep_cap() {
  why=$1; [ $caps -ge 3 ] && return; caps=$((caps + 1)); [ -e $J ] && [ $(wc -c < $J) -ge 16384 ] && return
  { echo "===== car capture $caps ($1) at $(up)s, car=$(car)"
    echo "--- kernel: USB / role swap / network"
    dmesg | grep -i -E "otg|hnp|role|ncm|gadget|iphone|iap|ci_hdrc|cdc|usb0|b_host|a_host|b_peripheral" | tail -n 80 | cut -c1-200
    echo "--- programs: iAP2 handshake / certificate / session"
    grep -i -E "iap2|ident|certif|challenge|auth|role|ncm|hnp|accessory|HU |carplay|session|usb0" $TTY 2>/dev/null | tail -n 100 | cut -c1-200
    echo "--- network: $(ls /sys/class/net | tr '\n' ' ')"
    echo "--- libraries loaded (v11: which shared files the running programs really use)"
    for pid in $(ls /proc | grep -E '^[0-9]+$'); do nm=$(cat /proc/$pid/comm 2>/dev/null); awk -v n="$nm" '$6 ~ /\.so/ {print n": "$6}' /proc/$pid/maps 2>/dev/null; done | sort -u | awk -F': ' '{a[$2]=a[$2]" "$1} END {for (l in a) print l" <-"a[l]}' | sort
  } >> $J 2>/dev/null
  set -- $(ls $D/jeep_*.log 2>/dev/null); while [ $# -gt 4 ]; do rm -f $1; shift; done
  log "car capture $caps saved ($why)"
}
# v8 "stuck" snapshot: a device on the dongle's Wi-Fi for 45 s but no CarPlay. Separate file, at most 2 per boot
# (the second 3 min after the first), 24 KB cap, newest 3 files kept.
SF=$D/stuck_$(printf %04d $n).log; stuck_since=0; stucks=0; stuck_next=0
stuck_cap() {
  stucks=$((stucks + 1)); stuck_next=$(( $(up) + 180 ))
  [ -e $SF ] && [ $(wc -c < $SF) -ge 24576 ] && return
  { echo "===== stuck $stucks at $(up)s: device on Wi-Fi $(( $(up) - stuck_since ))s, no CarPlay. programs: $(procs)"
    echo "--- Wi-Fi devices (arp)"; awk '$6=="wlan0"' /proc/net/arp
    echo "--- signal"; /script/wlx stations 2>/dev/null
    echo "--- connections: $(sess)"
    echo "--- Bluetooth"; hciconfig -a 2>&1 | head -20; hcitool con 2>&1
    echo "--- wlan0 IPv6"; grep wlan0 /proc/net/if_inet6 2>/dev/null
    echo "--- program log (last 120 lines)"; tail -n 120 $TTY 2>/dev/null | cut -c1-160
    echo "--- kernel (last 25 lines)"; dmesg | tail -n 25 | cut -c1-160
  } >> $SF 2>/dev/null
  set -- $(ls $D/stuck_*.log 2>/dev/null); while [ $# -gt 3 ]; do rm -f $1; shift; done
  log "stuck snapshot $stucks saved (device on Wi-Fi, no CarPlay)"
}

{ echo "===== boot $n  $(cat /etc/software_version)  started at uptime $(up)s"
  echo "settings: MediaLatency=$(riddleBoxCfg -g MediaLatency 2>/dev/null) VideoBitRate=$(riddleBoxCfg -g VideoBitRate 2>/dev/null) CustomFrameRate=$(riddleBoxCfg -g CustomFrameRate 2>/dev/null) WiFiChannel=$(riddleBoxCfg -g WiFiChannel 2>/dev/null)"
  echo "watchdog held by: $(ls -l /proc/[0-9]*/fd 2>/dev/null | grep -c watchdog) open handle(s)"
  [ -e $PREV ] && echo "previous boot: last log line at $(tail -n 1 $PREV | cut -d' ' -f1)"
  set -- $PREV_ALIVE; [ "$1" = $((n - 1)) ] && echo "previous boot ran at least: ${2}s (alive mark; real end within 3 s if under 120 s, else within 30 s)" || echo "previous boot ran at least: unknown (no alive mark)"
  echo "ui safety net: $(tail -n 1 /script/orig_ui/guard.log 2>/dev/null)"
  echo "this power-up: $(tail -n 1 $D/starts.log 2>/dev/null)"   # v10: from /script/early_stamp.sh (reset cause, counts every start)
} >> $L

# v10: kernel USB moments (also the ones before this recorder started, with the kernel's own times), first 180 s only
KPAT='zero ready|iph_ctrlrequest (c0.53|40.51)|do_hnp|USB disconnect|new high-speed USB|renamed from|rx_max|register .cdc_ncm|OTG status|Function Disabled|cdc_ncm.*(error|fail)'
kseen=0; klogged=0
kern_scan() {
  [ $klogged -ge 60 ] && return
  dmesg | grep -E "$KPAT" > /tmp/.bb_k 2>/dev/null; kn=$(wc -l < /tmp/.bb_k | tr -d ' ')
  [ "$kn" -gt $kseen ] 2>/dev/null || return
  tail -n $((kn - kseen)) /tmp/.bb_k | while read -r line; do log "KERNEL $(echo "$line" | cut -c1-150)"; done
  klogged=$((klogged + kn - kseen)); kseen=$kn
}
clock_done=0
clock_check() { [ $clock_done -eq 1 ] && return; y=$(date +%Y); [ "$y" -ge 2025 ] 2>/dev/null && { clock_done=1; log "clock set by phone: $(date '+%Y-%m-%d %H:%M:%S')"; }; }
alive_next=0
alive() { a=$(up); [ $a -ge $alive_next ] || return; echo "$n $a" > $ALIVE.new && mv $ALIVE.new $ALIVE; [ $a -lt 120 ] && alive_next=$((a + 3)) || alive_next=$((a + 30)); }
kern_scan; alive

p_old=""; u_old=""; w_old=""; s_old=""; t_old=""; f_old=""; hb=0; weak=0; r=-; set -- $(cpu_t); cb=$1; ct=$2
while true; do
  p=$(procs); u=$(car); w=$(wifi)
  t=$(rd /sys/class/thermal/thermal_zone0/temp); t=$((${t:-0} / 1000))
  f=$(rd /sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq)
  if [ "$p" != "$p_old" ]; then
    for e in $p_old; do case " $p " in *" $e "*) ;; *) nm=${e%%:*}
      case " $p " in *" $nm:"*) log "RESTARTED $nm (was ${e#*:})";; *) log "STOPPED $nm (${e#*:})";; esac
      case $nm in ARMadb-driver|fakeiOSDevice|bluetoothDaemon|hostapd) snap "$nm stopped";; esac;; esac; done
    for e in $p; do case " $p_old " in *" ${e%%:*}:"*) ;; *) log "started ${e%%:*} (${e#*:})";; esac; done
    p_old=$p
  fi
  [ "$u" != "$u_old" ] && { log "car USB link: $u"; [ "$u_old" = usb0-up ] && snap "car USB link lost"; [ "$u" = usb0-up ] && [ "$u_old" != usb0-up ] && cap_at=$(( $(up) + 20 )); u_old=$u; }
  case " $p " in *" AppleCarPlay:"*) [ "$cp_seen" = 1 ] || { cp_seen=1; cap_at=$(( $(up) + 15 )); };; *) cp_seen=0;; esac
  # v11: library list again after 3 and 10 min of CarPlay (music / calls / Siri load more), separate file
  if [ "$cp_seen" = 1 ]; then [ "${cp_t0:-0}" -eq 0 ] && cp_t0=$(up)
    for lm in 180 600; do eval d=\${lib_$lm:-0}; if [ $d -eq 0 ] && [ $(( $(up) - cp_t0 )) -ge $lm ]; then eval lib_$lm=1
      { echo "===== libraries after ${lm}s of CarPlay (uptime $(up)s)"; for pid in $(ls /proc | grep -E '^[0-9]+$'); do nm=$(cat /proc/$pid/comm 2>/dev/null); awk -v n="$nm" '$6 ~ /\.so/ {print n": "$6}' /proc/$pid/maps 2>/dev/null; done | sort -u | awk -F': ' '{a[$2]=a[$2]" "$1} END {for (l in a) print l" <-"a[l]}' | sort; } >> $D/libs_$(printf %04d $n).log
      log "library list saved (${lm}s of CarPlay)"; fi; done
    # v13: audio start-up record after 60 s and 150 s of CarPlay: the whole program log minus packet noise, to see who starts/stops the music (car button, phone, Siri)
    for am in 60 150; do eval d=\${aud_$am:-0}; if [ $d -eq 0 ] && [ $(( $(up) - cp_t0 )) -ge $am ]; then eval aud_$am=1
      [ -e /tmp/bench_mode_active ] || { { echo "===== program log after ${am}s of CarPlay (uptime $(up)s, CarPlay from ${cp_t0}s)"
        grep -v -E "iAP2Server\]|_diff_sequence|^pop$|Still not connect|mDNSResponder|video frame rate|^ *[0-9]+ root " $TTY 2>/dev/null | tail -n 450 | cut -c1-200
      } >> $D/audio_$(printf %04d $n).log 2>&1
      set -- $(ls $D/audio_*.log 2>/dev/null); while [ $# -gt 3 ]; do rm -f $1; shift; done
      log "audio start-up record saved (${am}s of CarPlay)"; }; fi; done
  else cp_t0=0; fi
  [ $cap_at -gt 0 ] && [ $(up) -ge $cap_at ] && { cap_at=0; [ -e /tmp/bench_mode_active ] || jeep_cap "car=$u carplay=$cp_seen"; }
  r_last=$r; r=-; [ "${w:-0}" -gt 0 ] 2>/dev/null && r=$(rssi)
  [ "$w" != "$w_old" ] && { log "devices on Wi-Fi: $w"; [ "${w_old:-0}" -gt 0 ] 2>/dev/null && [ "$w" -lt "$w_old" ] && snap "device left Wi-Fi"; w_old=$w; }
  if [ "${w:-0}" -gt 0 ] 2>/dev/null && [ "$cp_seen" != 1 ]; then   # v8: phone on Wi-Fi, CarPlay not running
    [ $stuck_since -eq 0 ] && stuck_since=$(up)
    [ $(( $(up) - stuck_since )) -ge 45 ] && [ $stucks -lt 2 ] && [ $(up) -ge $stuck_next ] && stuck_cap
  else stuck_since=0; fi
  case $r in -[0-9]*) if [ $weak -eq 0 ] && [ $r -lt -75 ]; then log "weak Wi-Fi signal: $r dBm"; weak=1; elif [ $weak -eq 1 ] && [ $r -gt -70 ]; then log "Wi-Fi signal back to $r dBm"; weak=0; fi;; esac
  sn=$(sess); [ "$sn" != "$s_old" ] && { log "network connections: $sn"; s_old=$sn; }
  warn_scan
  # v12: Bluetooth snapshot at 30 s and 60 s of every non-bench power-up (is it connectable, did the phone connect, BT program messages)
  for bt in 30 60; do eval d=\${bts_$bt:-0}; if [ $d -eq 0 ] && [ $(up) -ge $bt ]; then eval bts_$bt=1
    [ -e /tmp/bench_mode_active ] || { { echo "===== Bluetooth at $(up)s: programs $(procs) wifi=$(wifi) car=$(car)"
      hciconfig -a 2>&1 | head -6; echo "--- connections"; hcitool con 2>&1
      echo "--- kernel"; dmesg | grep -i -E "bluetooth|rfcomm|hci|l2cap" | tail -15 | cut -c1-150
      echo "--- program log (Bluetooth / iAP2 / pairing)"; grep -i -E "bluetooth|blue|hci|rfcomm|iap2|pair|link ?key|sdp|scan|discover|connect|wifi|ReqWifi" $TTY 2>/dev/null | grep -v -E "Still not connect|mDNSResponder" | tail -n 120 | cut -c1-170
    } >> $D/bt_$(printf %04d $n).log 2>&1; log "Bluetooth snapshot saved (${bt}s)"; }; fi; done
  [ $(up) -le 180 ] && kern_scan
  clock_check; alive
  [ "$f" != "$f_old" ] && { log "cpu speed: $((${f:-0} / 1000)) MHz (temp ${t}C)"; f_old=$f; }
  tb=$((t / 5))   # log heat in 10 C steps
  if [ -z "$t_old" ]; then t_old=$tb; elif [ $((tb - t_old)) -ge 2 -o $((t_old - tb)) -ge 2 ]; then log "temp ${t}C"; t_old=$tb; fi
  hb=$((hb + 1))
  if [ $hb -ge 20 ]; then hb=0
    m=$(awk '/MemFree/{f=$2} /^Cached/{c=$2} END{print f+c}' /proc/meminfo)
    set -- $(cpu_t); busy=$(( ($1 - cb) * 100 / ($2 - ct + 1) )); cb=$1; ct=$2
    log "ok temp=${t}C cpu=$((${f:-0} / 1000))MHz busy=${busy}% mem_free=$((m / 1024))MB load=$(cut -d' ' -f1 /proc/loadavg) car=$u wifi=$w signal=$r conns=$(sess | tr ' ' ',') warns=$warns log=$(( $(wc -c < $TTY 2>/dev/null || echo 0) / 1024 ))KB"
    [ $m -lt 15000 ] && snap "low memory"
  fi
  sleep 3
done
