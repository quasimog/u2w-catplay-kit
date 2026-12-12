# shared by dump.sh and flash.sh. Set DONGLE (default root@192.168.50.2, the dongle on its own Wi-Fi hotspot)
# and SSH_OPTS (e.g. "-i ~/.ssh/my_key") as needed. Old dongles only speak ssh-rsa.
DONGLE=${DONGLE:-root@192.168.50.2}
SSH_OPTS=${SSH_OPTS:-}
r() { ssh -o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedAlgorithms=+ssh-rsa -o ConnectTimeout=10 -o LogLevel=ERROR \
          $SSH_OPTS "$DONGLE" "export PATH=/usr/sbin:/usr/bin:/sbin:/bin; $1"; }
md() { if command -v md5sum >/dev/null; then md5sum "$1" | cut -c1-32; else md5 -q "$1"; fi; }
