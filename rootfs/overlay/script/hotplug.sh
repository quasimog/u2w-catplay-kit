#!/bin/sh
# step14 fix (2026-12-08): the kernel's hotplug helper. Linux 6.18 names the car's CarPlay USB network link
# "eth0"; the old kernel and the Carlinkit programs use "usb0" (they look for names starting ncm/usb/wlan).
# When a network link appears on the car plug (ci_hdrc.1 = 2184200.usb), rename it to usb0, then hand the
# event to busybox mdev exactly as before. Installed by a line in /etc/init.d/rcS after the mdev line.
# : CatPlay finds the car's link by the name the kernel gives it (eth0), so no rename on vB
# (car test 3, 2026-12-09: the rename to usb0 at 10.5 s made CatPlay give up and the car cut the power).
case "$SUBSYSTEM" in module|drivers) exit 0;; esac  # 3.1 speed: these events never make a device node (17+ at start-up)
if [ -d /usr/lib/catplay ]; then
  case "$INTERFACE" in eth*) case "$DEVPATH" in *2184200.usb*) [ "$ACTION" = add ] && echo "$(cut -d' ' -f1 /proc/uptime)s hotplug: car link $INTERFACE kept as is (vB)" >> /tmp/newkernel.log;; esac;; esac
  exec /sbin/mdev "$@"
fi
if [ "$ACTION" = add ] && [ "$SUBSYSTEM" = net ]; then
  case "$INTERFACE" in
    eth*)
      case "$DEVPATH" in
        *2184200.usb*)
          if [ ! -e /sys/class/net/usb0 ]; then
            /sbin/ip link set dev "$INTERFACE" down 2>/dev/null
            if /sbin/ip link set dev "$INTERFACE" name usb0 2>/dev/null; then r=ok; /sbin/ip link set dev usb0 up 2>/dev/null || r="ok, up FAILED"; else r=FAILED; /sbin/ip link set dev "$INTERFACE" up 2>/dev/null; fi
            echo "$(cut -d' ' -f1 /proc/uptime)s hotplug: rename $INTERFACE -> usb0 $r" >> /tmp/newkernel.log
          fi
          ;;
      esac
      ;;
  esac
fi
exec /sbin/mdev "$@"
