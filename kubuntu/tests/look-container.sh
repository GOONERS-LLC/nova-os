#!/bin/bash
# Draws the Nova OS desktop in a Kubuntu 26.04 container, without an ISO (see nova-look.yml).
# /src is the repository, /out takes the pictures and logs.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq --no-install-recommends plasma-desktop plasma-workspace kwin-wayland kwin-style-aurorae kwin-style-breeze \
  kde-style-breeze breeze-icon-theme breeze-cursor-theme fonts-inter kate konsole dolphin xvfb xdotool imagemagick dbus-user-session dbus-x11 \
  libglib2.0-bin python3-gi gir1.2-atspi-2.0 at-spi2-core libgl1-mesa-dri > /out/apt.log 2>&1 || { tail -n 20 /out/apt.log; exit 1; }
command -v plasmashell kwin_wayland import xdotool konsole >/dev/null
cp -r --no-preserve=ownership /src/kubuntu/files/usr/share/. /usr/share/
cp -r --no-preserve=ownership /src/kubuntu/files/etc/xdg/kdeglobals /etc/xdg/
install -m755 /src/kubuntu/files/usr/local/bin/nova-desktop /usr/local/bin/
install -Dm644 /src/nixos/files/wallpapers/default-wallpaper.png /usr/share/wallpapers/NovaOS/contents/images/3840x2160.png
gtk-update-icon-cache -qf /usr/share/icons/hicolor 2>/dev/null || true
useradd -m nova
install -d -o nova -m 700 /run/user/1500
chown nova /out
mkdir -p /usr/share/icons/hicolor/scalable/apps; cp /src/nixos/files/icons/*.svg /src/nixos/apps/clipboard-history/clipboard-history.svg /usr/share/icons/hicolor/scalable/apps/ 2>/dev/null || true
# What a real sign-in (startplasma) does before KWin starts.
session=(XDG_RUNTIME_DIR=/run/user/1500 HOME=/home/nova XDG_CURRENT_DESKTOP=KDE KDE_FULL_SESSION=true KDE_SESSION_VERSION=6 XDG_SESSION_TYPE=wayland
  LANG=C.UTF-8 XDG_MENU_PREFIX=plasma- XDG_CONFIG_DIRS=/home/nova/.config/kdedefaults:/etc/xdg LIBGL_ALWAYS_SOFTWARE=1)
runuser -u nova -- env "${session[@]}" QT_QPA_PLATFORM=offscreen dbus-run-session -- sh -c "kbuildsycoca6; plasma-apply-lookandfeel -a org.novaos.desktop" > /out/prepare.log 2>&1 || true
# Plasma is drawn into a window on this virtual screen.
install -d -m 1777 /tmp/.X11-unix
runuser -u nova -- Xvfb :99 -screen 0 1920x1200x24 -nolisten tcp > /out/xvfb.log 2>&1 &
for _ in $(seq 50); do [ -S /tmp/.X11-unix/X99 ] && break; sleep 0.1; done
runuser -u nova -- env "${session[@]}" QT_QPA_PLATFORM=wayland QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1 \
  dbus-run-session -- timeout 600 kwin_wayland --x11-display :99 --width 1920 --height 1200 --xwayland --no-lockscreen \
  --exit-with-session "bash /src/kubuntu/tests/look-session.sh" > /out/kwin.log 2>&1 || true
[ -e /out/PASS ]
