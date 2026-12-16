#!/bin/bash
exec >/dev/ttyS0 2>&1
echo "PROBE start"
for i in $(seq 1 100); do pid=$(pgrep -x plasmashell | head -1); [ -n "$pid" ] && break; sleep 5; done
sleep 60
user=$(ps -o user= -p "$pid"); uid=$(id -u "$user"); home=/home/$user
mapfile -d '' -t envs < <(grep -zE '^(DISPLAY|WAYLAND_DISPLAY|XAUTHORITY|DBUS_SESSION_BUS_ADDRESS|LANG|PATH|XDG_[A-Z_]+|QT_[A-Z_]+)=' /proc/$pid/environ)
as_user() { runuser -u "$user" -- env "${envs[@]}" HOME="$home" "$@"; }
cp /mnt/probe/nova-install /usr/local/bin/nova-install; chmod 755 /usr/local/bin/nova-install
cp /mnt/probe/drive.py /tmp/drive.py; chmod 644 /tmp/drive.py
cp /mnt/probe/mode /tmp/mode; chmod 644 /tmp/mode
lsblk
as_user /usr/local/bin/linda -l 12 >/dev/null 2>&1 &
sleep 40
log=$home/.local/state/linda/nvda.log; before=$(wc -l < $log)
as_user /usr/local/bin/nova-install >/tmp/inst.log 2>&1 &
sleep 40
echo "== Linda on the installer"; tail -n +$before $log | grep -a "^Speaking" | cut -c1-300
as_user python3 -u /tmp/drive.py
echo "== Everything Linda said"; tail -n +$before $log | grep -a "^Speaking" | cut -c1-260 | head -150
echo "== installer log"; tail -n 60 /root/.cache/calamares/session.log
echo "PROBE end"; sync; sleep 2; systemctl poweroff
