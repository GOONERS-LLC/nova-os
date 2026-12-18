#!/bin/bash
# Runs inside the Kubuntu 26.04 live root file system (chroot), from remaster.sh.
# Adds Linda (Nix), linda-keyd, Piper with Alan and the phrase cache, Claude Desktop, the Nova apps, and
# the small Nova OS scripts with their shortcuts, sounds and wallpaper.
set -euxo pipefail
export LANG=C.UTF-8 HOME=/root DEBIAN_FRONTEND=noninteractive
# The commit that passed the Fedora image's boot test on 2026-12-15.
LINDA_REV=453c36303691eb406a374e0f239484ca113d8343

# Package scripts must not start services in the chroot.
printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d
chmod 755 /usr/sbin/policy-rc.d

# The live image lists the disc itself (/cdrom) as a package source; it is not mounted here. It goes back
# at the end, because the installer removes that file by name.
cdrom=/etc/apt/sources.list.d/cdrom.sources
mv "$cdrom" /root/cdrom.sources.nova

# --- Packages ------------------------------------------------------------------------------
apt-get update
apt-get install -y --no-install-recommends nix-bin nix-setup-systemd speech-dispatcher \
  speech-dispatcher-espeak-ng pipewire-bin alsa-utils at-spi2-core python3-gi gir1.2-atspi-2.0 libglib2.0-bin
curl -fL --retry 5 -o /tmp/linda-keyd.deb \
  https://github.com/Mudb0y/linda/releases/download/linda-keyd/linda-keyd_amd64.deb
apt-get install -y --no-install-recommends /tmp/linda-keyd.deb

# Orca would talk over Linda. Plasma's screen reader shortcut runs "orca", so that name starts Linda.
[ "$(apt-get -s purge orca | grep -c '^Purg')" = 1 ]
apt-get purge -y orca

# Nova files: scripts, services, speech module, Linda settings, autostart.
cp -r --no-preserve=ownership /tmp/nova/files/. /
systemctl enable linda-keyd.service nova-selftest.service novaos-copilot-key.service

# --- Nova OS scripts, shortcuts, sounds and wallpaper --------------------------------------
apt-get install -y --no-install-recommends zenity qpdf wl-clipboard playerctl brightnessctl gh \
  tesseract-ocr tesseract-ocr-eng pulseaudio-utils power-profiles-daemon libnotify-bin pciutils git
src=/tmp/nova/nixos
# These run on KDE as they are. The ones that needed KDE versions are in kubuntu/files/usr/local/bin.
for s in volume-up volume-down volume-mute mic-mute media-controls play-sound shortcut-sound \
  low-power-mode game-mode camera-toggle dim-screen pdf-protect recently-used voice-switcher wellness-check \
  novaos-goontionary novaos-startup-sound novaos-shutdown-sound novaos-activity-log novaos-diagnose; do
  [ ! -e "/usr/local/bin/$s" ]
  install -m755 "$src/scripts/$s.sh" "/usr/local/bin/$s"
done
sed -i 's#\$(readlink /run/current-system)#$(. /etc/os-release; echo "$PRETTY_NAME")#' \
  /usr/local/bin/novaos-activity-log /usr/local/bin/novaos-diagnose
find /usr/local/bin -maxdepth 1 -type f -exec chmod 755 {} +      # not the link to Linda in the Nix store
# Nothing from NixOS, MATE or X11 may be left in them.
if grep -lE '/run/current-system|/nix/store|nixos-rebuild|/org/mate|mate-|xdotool|xclip|maim|wmctrl|xprop|screen-reader-toggle\.sh' \
  $(find /usr/local/bin -maxdepth 1 -type f); then exit 1; fi
for f in /usr/local/bin/*; do if head -1 "$f" | grep -q bash; then bash -n "$f"; fi; done
for c in zenity qpdf wl-copy playerctl brightnessctl tesseract pactl powerprofilesctl notify-send lspci spectacle \
  konsole kate dolphin krunner systemsettings plasma-systemmonitor partitionmanager gdbus pw-play \
  plasma-apply-wallpaperimage git gh; do command -v "$c" >/dev/null || { echo "missing: $c"; exit 1; }; done

mkdir -p /usr/share/novaos /usr/share/sounds/nova /usr/share/wallpapers/NovaOS/contents/images
cp "$src/files/goontionary.txt" /usr/share/novaos/
cp -r --no-preserve=ownership "$src/files/sounds/." /usr/share/sounds/nova/
cp "$src/files/wallpapers/default-wallpaper.png" /usr/share/wallpapers/NovaOS/contents/images/3840x2160.png
# The sign-in screen and the lock screen show it too.
[ -d /usr/share/sddm/themes/breeze ]
printf '[General]\nbackground=/usr/share/wallpapers/NovaOS/contents/images/3840x2160.png\ntype=image\n' \
  > /usr/share/sddm/themes/breeze/theme.conf.user
printf '[Greeter][Wallpaper][org.kde.image][General]\nImage=file:///usr/share/wallpapers/NovaOS\n' \
  > /etc/skel/.config/kscreenlockerrc

# The keys KDE gives to these programs are changed in /etc/skel/.config/kglobalshortcutsrc by file name.
for d in org.kde.krunner org.kde.plasma-systemmonitor org.kde.spectacle; do
  [ -e "/usr/share/kglobalaccel/$d.desktop" ] || [ -e "/usr/share/applications/$d.desktop" ]
done
# KDE skips shortcut files with NoDisplay.
if grep -l "^NoDisplay=true" /usr/share/kglobalaccel/nova-*.desktop; then exit 1; fi
mkdir -p /etc/systemd/user/timers.target.wants
for t in novaos-crash-watcher wellness-check; do
  ln -sf "/etc/systemd/user/$t.timer" "/etc/systemd/user/timers.target.wants/$t.timer"
done

# Linda's Nova OS add-on. Updates are in Discover here, and the restart key is another one.
addon=/etc/skel/.config/linda/addons/novaos
mkdir -p "$(dirname "$addon")"
cp -r --no-preserve=ownership "$src/files/linda-addons/novaos" "$addon"
p="$addon/globalPlugins/novaos/__init__.py"
sed -i -e 's/\["nova-settings", "system"\]/["plasma-discover", "--mode", "update"]/' \
  -e 's/Settings is not installed/Discover is not installed/' \
  -e 's/Control Windows Shift R restarts Linda/Control Windows Alt S restarts Linda/' "$p"
grep -q plasma-discover "$p"; grep -q 'Control Windows Alt S' "$p"; grep -q 'Windows T to the top bar' "$p"
python3 -c 'import sys; compile(open(sys.argv[1]).read(), sys.argv[1], "exec")' "$p"

# --- Nova apps: Audio Centre, Soundboard, Clipboard History, Calculator, Player -------------
apt-get install -y --no-install-recommends swh-plugins gstreamer1.0-plugins-base-apps gir1.2-gtk-3.0 file unzip \
  libxdo3 libayatana-appindicator3-1 libgtk-3-0t64 libxkbcommon-x11-0 libxcursor1 libxi6 libxrandr2 libgl1 libegl1
for n in novaos-sound novaos-soundboard novaos-settings-helper; do
  install -m755 "$src/scripts/$n.sh" "/usr/local/bin/$n"
done
cp "$src/files/novaos-louder.conf" /usr/share/novaos/
install -m755 "$src/apps/nova-audio/nova_audio.py" /usr/local/bin/nova-audio
install -m755 "$src/apps/nova-audio/nova_soundboard.py" /usr/local/bin/nova-soundboard
install -m755 "$src/apps/nova-audio/nova_soundpad.py" /usr/local/bin/nova-soundpad
for f in nova-audio nova-soundboard nova-soundpad; do
  python3 -c 'import sys; compile(open(sys.argv[1]).read(), sys.argv[1], "exec")' "/usr/local/bin/$f"
done
for p in fast_lookahead_limiter_1913 sc4_1882 am_pitchshift_1433; do [ -f "/usr/lib/ladspa/$p.so" ]; done
# Noise cancelling for the microphone (RNNoise), which Ubuntu does not package.
curl -fL --retry 5 -o /tmp/rnnoise.zip \
  https://github.com/werman/noise-suppression-for-voice/releases/download/v1.22/linux-rnnoise.zip
echo "df97df45a4ce81709ec20db75d3f771e4fcad33c5b863d1c29a87e9a49f186aa  /tmp/rnnoise.zip" | sha256sum -c -
unzip -q /tmp/rnnoise.zip -d /tmp/rnnoise
install -Dm644 "$(find /tmp/rnnoise -name librnnoise_ladspa.so -print -quit)" /usr/lib/rnnoise-ladspa/librnnoise_ladspa.so

install -m755 /tmp/nova/clipboard/clipboard-history /tmp/nova/clipboard/ch /usr/local/bin/
[ -z "$(ldd /usr/local/bin/clipboard-history | grep 'not found' || true)" ]
icons=/usr/share/icons/hicolor/scalable/apps
mkdir -p "$icons"
cp "$src/apps/clipboard-history/clipboard-history.svg" "$src/files/icons/novaculator.svg" \
  "$src/files/icons/novaplayer.svg" "$icons/"

# One Electron for both Electron apps, at the version they were written for.
curl -fL --retry 5 -o /tmp/electron.zip \
  https://github.com/electron/electron/releases/download/v42.11.18/electron-v42.11.18-linux-x64.zip
echo "c703693e5df41a413dd0464888bbabc8537a7000fb6d6e4f027fea0e90481a96  /tmp/electron.zip" | sha256sum -c -
mkdir -p /opt/nova-electron
unzip -q /tmp/electron.zip -d /opt/nova-electron
chown root:root /opt/nova-electron/chrome-sandbox && chmod 4755 /opt/nova-electron/chrome-sandbox
[ -z "$(ldd /opt/nova-electron/electron | grep 'not found' || true)" ]
while read -r name repo rev; do
  mkdir -p "/opt/$name"
  curl -fL --retry 5 "https://github.com/demon-of-fire/$repo/archive/$rev.tar.gz" | tar -xz -C "/opt/$name" --strip-components=1
  [ -f "/opt/$name/main.js" ]
done <<'APPS'
novaculator accessable-calculator 09f5cc4bdcbef6b1d5e3a962a405e8c3a019467e
novaplayer accessible-media-player eba52a816caca9acec960fd8ca7b6bea0827269d
APPS
rm -rf /tmp/rnnoise /tmp/rnnoise.zip /tmp/electron.zip

# --- Linda (Nix flake) ---------------------------------------------------------------------
mkdir -p /etc/nix
grep -q '^experimental-features' /etc/nix/nix.conf 2>/dev/null || \
  echo 'experimental-features = nix-command flakes' >> /etc/nix/nix.conf
nix --option sandbox false --option build-users-group '' --option max-jobs auto --option cores 0 \
  profile install --profile /nix/var/nix/profiles/linda --impure --expr '
    # Tests off: linda-keyd'"'"'s own tests need a real kernel keyboard queue, which a chroot lacks.
    let p = (builtins.getFlake "github:Mudb0y/linda/'"$LINDA_REV"'").packages.x86_64-linux;
        noTests = d: d.overrideAttrs (_: { doCheck = false; doInstallCheck = false; });
    in noTests (p.default.override { libraries = noTests p.linda-libraries; })'
ln -sf /nix/var/nix/profiles/linda/bin/linda /usr/local/bin/linda
test -x /usr/local/bin/linda
nix --option build-users-group '' store gc || true

# --- Piper with Alan -----------------------------------------------------------------------
# uv brings its own Python 3.12, so onnxruntime has wheels whatever Ubuntu's Python is.
export UV_PYTHON_INSTALL_DIR=/opt/piper-python UV_CACHE_DIR=/tmp/uv-cache UV_PYTHON_DOWNLOADS=automatic
curl -fL --retry 5 https://github.com/astral-sh/uv/releases/download/0.13.16/uv-x86_64-unknown-linux-gnu.tar.gz | \
  tar -xz -C /tmp --strip-components=1
/tmp/uv python install 3.12
/tmp/uv venv --python 3.12 --managed-python /opt/piper
/tmp/uv pip install --python /opt/piper/bin/python piper-tts pathvalidate
mkdir -p /opt/piper/voices
base=https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_GB/alan/medium
curl -fL --retry 5 -o /opt/piper/voices/en_GB-alan-medium.onnx "$base/en_GB-alan-medium.onnx"
curl -fL --retry 5 -o /opt/piper/voices/en_GB-alan-medium.onnx.json "$base/en_GB-alan-medium.onnx.json"
[ "$(echo "Alan says hello" | /opt/piper/bin/piper -m en_GB-alan-medium --data-dir /opt/piper/voices --output-raw | wc -c)" -gt 10000 ]
mkdir -p /etc/systemd/user/default.target.wants
ln -sf /etc/systemd/user/nova-piper.service /etc/systemd/user/default.target.wants/nova-piper.service

# Speech Dispatcher: Alan by default, eSpeak NG as the fallback.
conf=/etc/speech-dispatcher/speechd.conf
sed -i -E 's/^[[:space:]]*(DefaultModule|AddModule)[[:space:]].*$/# &/' "$conf"
cat >> "$conf" <<'CONF'

# Nova OS: Alan (Piper) first, eSpeak NG as the fallback.
AddModule "piper" "sd_generic" "piper.conf"
AddModule "espeak-ng" "sd_espeak-ng" "espeak-ng.conf"
DefaultModule piper
CONF

# --- Claude Desktop (Anthropic's apt repository, so apt updates it) ------------------------
key=/usr/share/keyrings/claude-desktop-archive-keyring.asc
curl -fsSL --retry 5 -o "$key" https://downloads.claude.ai/claude-desktop/key.asc
echo "deb [arch=amd64 signed-by=$key] https://downloads.claude.ai/claude-desktop/apt/stable stable main" \
  > /etc/apt/sources.list.d/claude-desktop.list
apt-get update
apt-get install -y --no-install-recommends claude-desktop
command -v claude-desktop
cat /etc/apt/sources.list.d/claude-desktop*
# Chromium apps expose nothing to screen readers without this flag. A copy in /usr/local survives updates.
mkdir -p /usr/local/share/applications
for f in $(dpkg -L claude-desktop | grep -E '^/usr/share/applications/.*\.desktop$'); do
  sed -E 's#^Exec=([^ ]*claude-desktop)#Exec=\1 --force-renderer-accessibility#' "$f" \
    > "/usr/local/share/applications/$(basename "$f")"
done
grep -rq -- '--force-renderer-accessibility' /usr/local/share/applications

# --- Live session --------------------------------------------------------------------------
# Kubuntu's "Try or Install" screen runs before Plasma, where nothing starts Linda. Go straight to
# the desktop instead, where Linda starts by itself and "Install Kubuntu" is an icon and a menu entry.
live=/usr/libexec/start-kubuntu-live-env
sed -i 's#^\( *\)kwin_wayland --xwayland --no-lockscreen kubuntu-installer-prompt;#\1:#' "$live"
if grep -q 'no-lockscreen kubuntu-installer-prompt' "$live"; then exit 1; fi
bash -n "$live"
# The installer runs as root; nova-install lets it reach the user's accessibility bus.
sed -i 's#^Exec=sudo /usr/bin/calamares-launch-normal$#Exec=/usr/local/bin/nova-install#' \
  /usr/share/applications/kubuntu-calamares.desktop
grep -x 'Exec=/usr/local/bin/nova-install' /usr/share/applications/kubuntu-calamares.desktop

# --- Tidy ----------------------------------------------------------------------------------
rm -f /usr/sbin/policy-rc.d
mv /root/cdrom.sources.nova "$cdrom"
apt-get clean
rm -rf /var/lib/apt/lists/* /root/.cache /root/.local
dpkg --audit
