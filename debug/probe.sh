#!/bin/bash
exec >/dev/ttyS0 2>&1
echo "PROBE start"
for i in $(seq 1 100); do pid=$(pgrep -x plasmashell | head -1); [ -n "$pid" ] && break; sleep 5; done
sleep 60
user=$(ps -o user= -p "$pid"); uid=$(id -u "$user"); home=/home/$user
mapfile -d '' -t envs < <(grep -zE '^(DISPLAY|WAYLAND_DISPLAY|XAUTHORITY|DBUS_SESSION_BUS_ADDRESS|LANG|PATH|XDG_[A-Z_]+|QT_[A-Z_]+)=' /proc/$pid/environ)
printf 'ENV %s\n' "${envs[@]}"
as_user() { runuser -u "$user" -- env "${envs[@]}" HOME="$home" "$@"; }
bus=unix:path=/run/user/$uid/bus
sudo --version | head -2; cat /etc/sudoers.d/casper
echo "== a11y address as user and as root"
a=$(as_user gdbus call --session --dest org.a11y.Bus --object-path /org/a11y/bus --method org.a11y.Bus.GetAddress); echo "$a"
DBUS_SESSION_BUS_ADDRESS=$bus gdbus call --session --dest org.a11y.Bus --object-path /org/a11y/bus --method org.a11y.Bus.GetAddress
addr=$(echo "$a" | sed -E "s/^\('(.*)',\)$/\1/")
gdbus call --address "$addr" --dest org.a11y.atspi.Registry --object-path /org/a11y/atspi/accessible/root --method org.freedesktop.DBus.Peer.Ping
gdbus call --address "$addr" --dest org.freedesktop.DBus --object-path / --method org.freedesktop.DBus.Hello | head -2
ls -la /run/user/$uid /run/user/$uid/at-spi
ps aux | grep -E "dbus|at-spi" | grep -v grep
cat > /tmp/list.py <<'PY'
import gi
gi.require_version("Atspi", "2.0")
from gi.repository import Atspi
d = Atspi.get_desktop(0)
print("APPS", [(d.get_child_at_index(i).get_name(), d.get_child_at_index(i).get_child_count()) for i in range(d.get_child_count()) if d.get_child_at_index(i)])
PY
try() {
  name=$1; shift
  echo "=== TRY $name: $*"
  as_user "$@" >/tmp/try.log 2>&1 &
  for s in 15 15 30 30; do sleep $s; as_user timeout 20 python3 /tmp/list.py; done
  p=$(pgrep -x calamares || pgrep -x kdialog); p=${p%%$'\n'*}
  [ -n "$p" ] && { ps -o pid,user,args -p $p; tr '\0' '\n' < /proc/$p/environ | grep -E "BUS|ACCESS|DISPLAY|XDG_RUN|QT|HOME|AT_SPI"; ss -xp 2>/dev/null | grep "pid=$p," | head; }
  grep -iE "access|atspi|at-spi|dbus|qt\." /tmp/try.log | head -20; head -12 /tmp/try.log
  pkill -x calamares; pkill -x kdialog; sleep 4
}
V="DBUS_SESSION_BUS_ADDRESS=$bus QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1 QT_LOGGING_RULES=qt.accessibility.*=true"
try kdialog-user kdialog --msgbox hello
try kdialog-root sudo $V kdialog --msgbox hello
try shipped /usr/local/bin/nova-install
try calamares-log sudo $V calamares -D8
try calamares-atspi sudo $V AT_SPI_BUS_ADDRESS="$addr" calamares -D8
try calamares-wayland sudo $V AT_SPI_BUS_ADDRESS="$addr" XDG_RUNTIME_DIR=/run/user/$uid WAYLAND_DISPLAY=wayland-0 QT_QPA_PLATFORM=wayland calamares -D8
journalctl -b --no-pager | grep -iE "dbus|at-spi|apparmor.*DENIED" | tail -40
echo "PROBE end"; sync; sleep 2; systemctl poweroff
