#!/bin/bash
# Builds Nova Settings for Kubuntu 26.04 and opens every page once. /src repository, /out results.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
packages() { apt-get install -y -qq --no-install-recommends "$@" >> /out/apt.log 2>&1 || { tail -n 20 /out/apt.log; exit 1; }; }
apt-get update -qq
# The compiler, and every settings page that Kubuntu has.
packages cmake g++ ninja-build extra-cmake-modules qt6-base-dev libkf6kcmutils-dev libkf6coreaddons-dev \
  plasma-desktop plasma-workspace systemsettings kinfocenter kwin-wayland kwin-style-aurorae kwin-style-breeze kde-style-breeze \
  breeze-icon-theme plasma-nm bluedevil powerdevil plasma-pa kscreen plasma-firewall plasma-disks print-manager kde-config-screenlocker \
  kde-config-sddm kde-config-plymouth plasma-thunderbolt kaccounts-integration dbus-user-session dbus-x11 libgl1-mesa-dri xvfb xdotool imagemagick

cmake -S /src/kubuntu/nova-settings -B /tmp/b -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr > /out/cmake.log 2>&1 || { tail -n 40 /out/cmake.log; exit 1; }
cmake --build /tmp/b > /out/build.log 2>&1 || { grep -E -A6 'error' /out/build.log | head -90; exit 1; }
grep 'warning:' /out/build.log | sort | uniq -c | head -20 || true
DESTDIR=/out/nova-settings cmake --install /tmp/b > /dev/null
cp -r /out/nova-settings/usr/. /usr/

useradd -m nova
install -d -o nova -m 700 /run/user/1500
chown nova /out
cat > /tmp/session.sh <<'S'
kbuildsycoca6 >/dev/null 2>&1
nova-settings --list > /out/pages.txt 2> /out/list.log
timeout 420 nova-settings --self-test > /out/self-test.txt 2> /out/self-test.log; echo "exit $?" >> /out/self-test.txt
nova-settings look 2>/dev/null &
a=1; b=2; sleep 3
for _ in $(seq 30); do a=$b; b=$(DISPLAY=:99 import -window root rgb:- | md5sum); [ "$a" = "$b" ] && break; sleep 0.7; done
DISPLAY=:99 import -window root /out/settings.png
S
# Plasma is drawn into a window on this virtual screen.
install -d -m 1777 /tmp/.X11-unix
runuser -u nova -- Xvfb :99 -screen 0 1600x1000x24 -nolisten tcp > /out/xvfb.log 2>&1 &
for _ in $(seq 50); do [ -S /tmp/.X11-unix/X99 ] && break; sleep 0.1; done
runuser -u nova -- env XDG_RUNTIME_DIR=/run/user/1500 HOME=/home/nova USER=nova QT_QPA_PLATFORM=wayland XDG_CURRENT_DESKTOP=KDE KDE_FULL_SESSION=true \
  KDE_SESSION_VERSION=6 XDG_SESSION_TYPE=wayland LANG=C.UTF-8 LIBGL_ALWAYS_SOFTWARE=1 dbus-run-session -- timeout 600 kwin_wayland --x11-display :99 \
  --width 1600 --height 1000 --no-lockscreen --exit-with-session "bash /tmp/session.sh" > /out/kwin.log 2>&1 || true
[ -e /out/self-test.txt ] || { echo "The test desktop did not start"; tail -n 20 /out/kwin.log; exit 1; }
grep '^BAD' /out/self-test.txt || true
tail -n 3 /out/self-test.txt
grep -q '^exit 0$' /out/self-test.txt
