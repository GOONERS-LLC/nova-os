#!/bin/bash
# Turns a Kubuntu 26.04 root file system into Nova OS. Runs in a chroot, and can run again over an
# older Nova OS: every step gives the same result however often it runs.
#   apply.sh image     the live root file system, from remaster.sh
#   apply.sh update    a copy of an installed system, from nova-update. NOVA_PACKAGES is the moment
#                      (20261218T000000Z) whose Ubuntu packages were tested with this version.
# The folder above this one is the payload that payload.sh makes.
set -euxo pipefail
mode=$1
case "$mode" in image|update) ;; *) echo "apply.sh image|update" >&2; exit 2 ;; esac
export LANG=C.UTF-8 HOME=/root DEBIAN_FRONTEND=noninteractive
here=$(cd "$(dirname "$0")" && pwd)
base=$(dirname "$here")
src=$base/nixos
# The commit that passed the Fedora image's boot test on 2026-12-15.
LINDA_REV=453c36303691eb406a374e0f239484ca113d8343

# once <part> <version> <function>: big downloads are only made again when their version changes.
parts=/usr/local/share/nova-os/parts
once() {
  if [ "$(cat "$parts/$1" 2>/dev/null)" = "$2" ]; then echo "$1 is already $2"; return 0; fi
  rm -f "$parts/$1"
  "$3"
  mkdir -p "$parts"; echo "$2" > "$parts/$1"
}
download() { curl -fL --retry 5 -o "$1" "$2"; }

apt_options=(-y --no-install-recommends -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold)
[ "$mode" = image ] || apt_options+=(-o "APT::Snapshot=${NOVA_PACKAGES:?}")
packages() { apt-get install "${apt_options[@]}" "$@"; }

# Package scripts must not start services in the chroot.
printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d
chmod 755 /usr/sbin/policy-rc.d

cdrom=/etc/apt/sources.list.d/cdrom.sources
if [ "$mode" = image ]; then
  # The live image lists the disc itself (/cdrom) as a package source; it is not mounted here. It goes
  # back at the end, because the installer removes that file by name.
  mv "$cdrom" /root/cdrom.sources.nova
  apt-get update
else
  # The boot loader is on the EFI partition, which both versions share, so it must not change before
  # this version was seen working. nova-boot-check runs the real grub-install then.
  real=/usr/sbin/grub-install.nova-real
  [ -e "$real" ] || dpkg-divert --local --rename --divert "$real" --add /usr/sbin/grub-install
  printf '#!/bin/sh\nmkdir -p /var/lib/nova-os\ntouch /var/lib/nova-os/grub-install-wanted\n' > /usr/sbin/grub-install
  chmod 755 /usr/sbin/grub-install
  dpkg --configure -a
  apt-get update -o "APT::Snapshot=$NOVA_PACKAGES"
  apt-get -f install "${apt_options[@]}"
  apt-get dist-upgrade "${apt_options[@]}"
fi

# --- Packages ------------------------------------------------------------------------------
packages nix-bin nix-setup-systemd speech-dispatcher speech-dispatcher-espeak-ng pipewire-bin alsa-utils at-spi2-core \
  python3-gi gir1.2-atspi-2.0 libglib2.0-bin curl zstd btrfs-progs gdisk parted dosfstools fonts-inter fonts-dejavu-core kwin-style-aurorae appmenu-gtk3-module \
  zenity qpdf wl-clipboard playerctl brightnessctl gh tesseract-ocr tesseract-ocr-eng pulseaudio-utils power-profiles-daemon \
  libnotify-bin pciutils git swh-plugins gstreamer1.0-plugins-base-apps gir1.2-gtk-3.0 file unzip libxdo3 \
  libayatana-appindicator3-1 libgtk-3-0t64 libxkbcommon-x11-0 libxcursor1 libxi6 libxrandr2 libgl1 libegl1
linda_keyd() {
  download /tmp/linda-keyd.deb https://github.com/Mudb0y/linda/releases/download/linda-keyd/linda-keyd_amd64.deb
  packages /tmp/linda-keyd.deb
  rm -f /tmp/linda-keyd.deb
}
once linda-keyd "$LINDA_REV" linda_keyd

# Orca would talk over Linda. Plasma's screen reader shortcut runs "orca", so that name starts Linda.
if dpkg-query -W -f '${db:Status-Abbrev}' orca 2>/dev/null | grep -q '^ii'; then
  [ "$(apt-get -s purge orca | grep -c '^Purg')" = 1 ]
  apt-get purge -y orca
fi

# --- Nova files: scripts, services, theme, dock, speech module, Linda settings, autostart ---
cp -r --no-preserve=ownership "$here/files/." /
chmod 755 /usr/local/sbin/nova-* /etc/grub.d/09_nova
systemctl enable linda-keyd.service nova-selftest.service novaos-copilot-key.service nova-boot-check.service \
  nova-first-start.service nova-update.timer

# These run on KDE as they are. The ones that needed KDE versions are in kubuntu/files/usr/local/bin.
for s in volume-up volume-down volume-mute mic-mute media-controls play-sound shortcut-sound \
  low-power-mode game-mode camera-toggle dim-screen pdf-protect recently-used voice-switcher wellness-check \
  novaos-goontionary novaos-startup-sound novaos-shutdown-sound novaos-activity-log novaos-diagnose \
  novaos-sound novaos-soundboard novaos-settings-helper; do
  [ ! -e "$here/files/usr/local/bin/$s" ]
  install -m755 "$src/scripts/$s.sh" "/usr/local/bin/$s"
done
sed -i 's#\$(readlink /run/current-system)#$(. /etc/os-release; echo "$PRETTY_NAME")#' \
  /usr/local/bin/novaos-activity-log /usr/local/bin/novaos-diagnose
# Nothing from NixOS, MATE or X11 may be left in them.
mine=$(for f in "$here"/files/usr/local/bin/* "$src"/scripts/*.sh; do n=$(basename "$f" .sh); [ ! -f "/usr/local/bin/$n" ] || echo "/usr/local/bin/$n"; done | sort -u)
chmod 755 $mine
if grep -lE '/run/current-system|/nix/store|nixos-rebuild|/org/mate|mate-|xdotool|xclip|maim|wmctrl|xprop|screen-reader-toggle\.sh' $mine; then exit 1; fi
for f in $mine; do if head -1 "$f" | grep -q bash; then bash -n "$f"; fi; done
for c in zenity qpdf wl-copy playerctl brightnessctl tesseract pactl powerprofilesctl notify-send lspci spectacle \
  konsole kate dolphin krunner systemsettings plasma-systemmonitor partitionmanager gdbus pw-play \
  plasma-apply-wallpaperimage git gh btrfs grub-mkfont; do command -v "$c" >/dev/null || { echo "missing: $c"; exit 1; }; done

mkdir -p /usr/share/novaos /usr/share/sounds/nova /usr/share/wallpapers/NovaOS/contents/images
cp "$src/files/goontionary.txt" "$src/files/novaos-louder.conf" /usr/share/novaos/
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
mkdir -p /etc/systemd/user/timers.target.wants /etc/systemd/user/default.target.wants
for t in novaos-crash-watcher wellness-check; do
  ln -sf "/etc/systemd/user/$t.timer" "/etc/systemd/user/timers.target.wants/$t.timer"
done
ln -sf /etc/systemd/user/nova-piper.service /etc/systemd/user/default.target.wants/nova-piper.service

# Linda's Nova OS add-on: "open updates" goes to Nova Settings, and the restart key is another one here.
addon=/etc/skel/.config/linda/addons/novaos
rm -rf "$addon"; mkdir -p "$(dirname "$addon")"
cp -r --no-preserve=ownership "$src/files/linda-addons/novaos" "$addon"
p="$addon/globalPlugins/novaos/__init__.py"
sed -i -e 's/\["nova-settings", "system"\]/["nova-settings", "update"]/' \
  -e 's/Control Windows Shift R restarts Linda/Control Windows Alt S restarts Linda/' "$p"
grep -q '"nova-settings", "update"' "$p"; grep -q 'Control Windows Alt S' "$p"; grep -q 'Windows T to the top bar' "$p"
python3 -c 'import sys; compile(open(sys.argv[1]).read(), sys.argv[1], "exec")' "$p"

# --- Nova Settings, the one settings app ----------------------------------------------------
install -m755 "$base/nova-settings/usr/bin/nova-settings" /usr/local/bin/nova-settings
install -m644 "$base/nova-settings/usr/share/applications/nova-settings.desktop" /usr/share/applications/nova-settings.desktop
[ -z "$(ldd /usr/local/bin/nova-settings | grep 'not found' || true)" ]
# KDE programs run "systemsettings <page>". /usr/local/bin comes first, so that opens Nova Settings.
printf '#!/bin/sh\nexec /usr/local/bin/nova-settings "$@"\n' > /usr/local/bin/systemsettings
chmod 755 /usr/local/bin/systemsettings
mkdir -p /usr/local/share/applications
for d in systemsettings kdesystemsettings org.kde.kinfocenter; do
  [ ! -e "/usr/share/applications/$d.desktop" ] || \
    { sed '/^NoDisplay=/d; s/^\[Desktop Entry\]$/&\nNoDisplay=true/' "/usr/share/applications/$d.desktop" > "/usr/local/share/applications/$d.desktop"; }
done

# --- Nova apps: Audio Centre, Soundboard, Clipboard History, Calculator, Player -------------
install -m755 "$src/apps/nova-audio/nova_audio.py" /usr/local/bin/nova-audio
install -m755 "$src/apps/nova-audio/nova_soundboard.py" /usr/local/bin/nova-soundboard
install -m755 "$src/apps/nova-audio/nova_soundpad.py" /usr/local/bin/nova-soundpad
for f in nova-audio nova-soundboard nova-soundpad; do
  python3 -c 'import sys; compile(open(sys.argv[1]).read(), sys.argv[1], "exec")' "/usr/local/bin/$f"
done
for p in fast_lookahead_limiter_1913 sc4_1882 am_pitchshift_1433; do [ -f "/usr/lib/ladspa/$p.so" ]; done
# Noise cancelling for the microphone (RNNoise), which Ubuntu does not package.
rnnoise() {
  download /tmp/rnnoise.zip https://github.com/werman/noise-suppression-for-voice/releases/download/v1.22/linux-rnnoise.zip
  echo "df97df45a4ce81709ec20db75d3f771e4fcad33c5b863d1c29a87e9a49f186aa  /tmp/rnnoise.zip" | sha256sum -c -
  rm -rf /tmp/rnnoise; unzip -q /tmp/rnnoise.zip -d /tmp/rnnoise
  install -Dm644 "$(find /tmp/rnnoise -name librnnoise_ladspa.so -print -quit)" /usr/lib/rnnoise-ladspa/librnnoise_ladspa.so
  rm -rf /tmp/rnnoise /tmp/rnnoise.zip
}
once rnnoise 1.22 rnnoise

install -m755 "$base/clipboard/clipboard-history" "$base/clipboard/ch" /usr/local/bin/
[ -z "$(ldd /usr/local/bin/clipboard-history | grep 'not found' || true)" ]
icons=/usr/share/icons/hicolor/scalable/apps
mkdir -p "$icons"
cp "$src/apps/clipboard-history/clipboard-history.svg" "$src/files/icons/novaculator.svg" \
  "$src/files/icons/novaplayer.svg" "$icons/"

# One Electron for both Electron apps, at the version they were written for.
electron() {
  download /tmp/electron.zip https://github.com/electron/electron/releases/download/v42.11.18/electron-v42.11.18-linux-x64.zip
  echo "c703693e5df41a413dd0464888bbabc8537a7000fb6d6e4f027fea0e90481a96  /tmp/electron.zip" | sha256sum -c -
  rm -rf /opt/nova-electron; mkdir -p /opt/nova-electron
  unzip -q /tmp/electron.zip -d /opt/nova-electron
  chown root:root /opt/nova-electron/chrome-sandbox; chmod 4755 /opt/nova-electron/chrome-sandbox
  rm -f /tmp/electron.zip
}
once electron 42.11.18 electron
[ -z "$(ldd /opt/nova-electron/electron | grep 'not found' || true)" ]
electron_app() {
  rm -rf "/opt/$name"; mkdir -p "/opt/$name"
  curl -fL --retry 5 "https://github.com/demon-of-fire/$repo/archive/$rev.tar.gz" | tar -xz -C "/opt/$name" --strip-components=1
  [ -f "/opt/$name/main.js" ]
}
name=novaculator repo=accessable-calculator rev=09f5cc4bdcbef6b1d5e3a962a405e8c3a019467e
once $name $rev electron_app
name=novaplayer repo=accessible-media-player rev=eba52a816caca9acec960fd8ca7b6bea0827269d
once $name $rev electron_app

# --- Linda (Nix flake) ---------------------------------------------------------------------
mkdir -p /etc/nix
grep -q '^experimental-features' /etc/nix/nix.conf 2>/dev/null || \
  echo 'experimental-features = nix-command flakes' >> /etc/nix/nix.conf
linda() {
  nix --option sandbox false --option build-users-group '' --option max-jobs auto --option cores 0 \
    build --no-link --print-out-paths --impure --expr '
      # Tests off: linda-keyd'"'"'s own tests need a real kernel keyboard queue, which a chroot lacks.
      let p = (builtins.getFlake "github:Mudb0y/linda/'"$LINDA_REV"'").packages.x86_64-linux;
          noTests = d: d.overrideAttrs (_: { doCheck = false; doInstallCheck = false; });
      in noTests (p.default.override { libraries = noTests p.linda-libraries; })' > /tmp/linda.path
  nix-env --option build-users-group '' --profile /nix/var/nix/profiles/linda --set "$(head -n 1 /tmp/linda.path)"
  rm -f /tmp/linda.path
  nix-env --profile /nix/var/nix/profiles/linda --delete-generations old
  nix --option build-users-group '' store gc || true
}
once linda "$LINDA_REV" linda
ln -sfn /nix/var/nix/profiles/linda/bin/linda /usr/local/bin/linda
test -x /usr/local/bin/linda

# --- Piper with Alan -----------------------------------------------------------------------
# uv brings its own Python 3.12, so onnxruntime has wheels whatever Ubuntu's Python is.
piper() {
  export UV_PYTHON_INSTALL_DIR=/opt/piper-python UV_CACHE_DIR=/tmp/uv-cache UV_PYTHON_DOWNLOADS=automatic
  curl -fL --retry 5 https://github.com/astral-sh/uv/releases/download/0.13.16/uv-x86_64-unknown-linux-gnu.tar.gz | \
    tar -xz -C /tmp --strip-components=1
  rm -rf /opt/piper /opt/piper-python
  /tmp/uv python install 3.12
  /tmp/uv venv --python 3.12 --managed-python /opt/piper
  /tmp/uv pip install --python /opt/piper/bin/python piper-tts pathvalidate
  mkdir -p /opt/piper/voices
  local voice=https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_GB/alan/medium
  download /opt/piper/voices/en_GB-alan-medium.onnx "$voice/en_GB-alan-medium.onnx"
  download /opt/piper/voices/en_GB-alan-medium.onnx.json "$voice/en_GB-alan-medium.onnx.json"
  rm -rf /tmp/uv /tmp/uvx /tmp/uv-cache
}
once piper 1 piper
[ "$(echo "Alan says hello" | /opt/piper/bin/piper -m en_GB-alan-medium --data-dir /opt/piper/voices --output-raw | wc -c)" -gt 10000 ]

# Speech Dispatcher: Alan by default, eSpeak NG as the fallback.
conf=/etc/speech-dispatcher/speechd.conf
sed -i -e '/^# Nova OS: Alan/,$d' -e '/^DefaultModule piper$/d' "$conf"
sed -i -E 's/^[[:space:]]*(DefaultModule|AddModule)[[:space:]].*$/# &/' "$conf"
cat >> "$conf" <<'CONF'
# Nova OS: Alan (Piper) first, eSpeak NG as the fallback.
AddModule "piper" "sd_generic" "piper.conf"
AddModule "espeak-ng" "sd_espeak-ng" "espeak-ng.conf"
DefaultModule piper
CONF

# --- Claude Desktop (Anthropic's apt repository) -------------------------------------------
key=/usr/share/keyrings/claude-desktop-archive-keyring.asc
curl -fsSL --retry 5 -o "$key" https://downloads.claude.ai/claude-desktop/key.asc
list=/etc/apt/sources.list.d/claude-desktop.list
if ! dpkg -s claude-desktop >/dev/null 2>&1; then
  echo "deb [arch=amd64 signed-by=$key] https://downloads.claude.ai/claude-desktop/apt/stable stable main" > "$list"
  apt-get update "${apt_options[@]:6}"
  packages claude-desktop
fi
command -v claude-desktop
# Chromium apps expose nothing to screen readers without this flag. A copy in /usr/local survives updates.
for f in $(dpkg -L claude-desktop | grep -E '^/usr/share/applications/.*\.desktop$'); do
  sed -E 's#^Exec=([^ ]*claude-desktop)#Exec=\1 --force-renderer-accessibility#' "$f" \
    > "/usr/local/share/applications/$(basename "$f")"
done
grep -rq -- '--force-renderer-accessibility' /usr/local/share/applications

# --- Nova OS name, logos, boot screen and boot menu -----------------------------------------
# ID stays ubuntu: apt sources, drivers and the installer go by it.
rm -f /etc/os-release
sed -E -e 's/^NAME=.*/NAME="Nova OS"/' -e 's/^PRETTY_NAME=.*/PRETTY_NAME="Nova OS"/' -e '/^LOGO=/d' /usr/lib/os-release > /etc/os-release
echo 'LOGO=nova-os' >> /etc/os-release
logo=/usr/share/icons/hicolor/scalable/places/nova-os.svg
[ -s "$logo" ]
printf '[General]\nName=Nova OS\nLogoPath=%s\nWebsite=https://github.com/GOONERS-LLC/nova-os\nVariant=on Kubuntu\n' "$logo" > /etc/xdg/kcm-about-distrorc
# KDE's welcome window shows KDE's logo at the first sign-in; Nova OS has its own desktop there.
printf '[General]\nLastSeenVersion=99.0.0\nShowUpdatePage=false\nLiveEnvironment=false\n' > /etc/xdg/plasma-welcomerc
# Packages come with Nova OS Update, where they were tested together.
printf 'APT::Periodic::Update-Package-Lists "0";\nAPT::Periodic::Unattended-Upgrade "0";\n' > /etc/apt/apt.conf.d/99nova-os
mkdir -p /etc/xdg/autostart
printf '[Desktop Entry]\nType=Application\nName=Discover Notifier\nHidden=true\n' > /etc/xdg/autostart/org.kde.discover.notifier.desktop

splash=/usr/share/plymouth/themes/nova-os
rm -rf "$splash"; mkdir -p "$splash"
cp "$src"/files/plymouth/nova-os/* "$splash/"
sed -i 's#@out@/share#/usr/share#' "$splash/nova-os.plymouth"
if grep -q '@out@' "$splash/nova-os.plymouth"; then exit 1; fi
ls /usr/lib/*/plymouth/script.so
update-alternatives --install /usr/share/plymouth/themes/default.plymouth default.plymouth "$splash/nova-os.plymouth" 500
update-alternatives --set default.plymouth "$splash/nova-os.plymouth"

# nova-boot-menu copies this to the EFI partition.
menu=/usr/share/nova-os/grub
rm -rf "$menu"; mkdir -p "$menu"
cp -r --no-preserve=ownership "$src/files/grub/nova-os/." "$menu/"
ranges=0x20-0x7E,0xA0-0xFF,0x2022-0x2022,0x2190-0x2193,0x25B2-0x25B2,0x25BC-0x25BC
fonts=/usr/share/fonts/truetype/dejavu
grub-mkfont -s 130 -r "$ranges" -o "$menu/dejavu-bold-130.pf2" $fonts/DejaVuSans-Bold.ttf
grub-mkfont -s 30 -r "$ranges" -o "$menu/dejavu-30.pf2" $fonts/DejaVuSans.ttf
# The theme says which fonts it wants; a name that differs shows tiny letters.
for f in "DejaVu Sans Bold 130" "DejaVu Sans Regular 30"; do grep -q "$f" "$menu/theme.txt"; grep -qa "$f" "$menu"/*.pf2; done

mkdir -p /etc/nova-os
[ -z "${NOVA_VERSION:-}" ] || echo "$NOVA_VERSION" > /etc/nova-os/version

# --- Live session and installer ------------------------------------------------------------
if [ "$mode" = image ]; then
  # Kubuntu's "Try or Install" screen runs before Plasma, where nothing starts Linda. Go straight to
  # the desktop instead, where Linda starts by itself and "Install Nova OS" is an icon and a menu entry.
  live=/usr/libexec/start-kubuntu-live-env
  sed -i 's#^\( *\)kwin_wayland --xwayland --no-lockscreen kubuntu-installer-prompt;#\1:#' "$live"
  if grep -q 'no-lockscreen kubuntu-installer-prompt' "$live"; then exit 1; fi
  bash -n "$live"
  # The installer runs as root; nova-install lets it reach the user's accessibility bus.
  app=/usr/share/applications/kubuntu-calamares.desktop
  sed -i -e 's#^Exec=sudo /usr/bin/calamares-launch-normal$#Exec=/usr/local/bin/nova-install#' \
    -e '/^\(Name\|GenericName\)/s/Kubuntu\( 26\.04\)\?/Nova OS/; /^\(Name\|GenericName\)/s/كوبونتو\( 26\.04\)\?/Nova OS/' "$app"
  grep -x 'Exec=/usr/local/bin/nova-install' "$app"; grep -x 'Name=Install Nova OS' "$app"

  # The disk layout that updates and the rescue need, the Nova OS boot menu, and Nova OS pictures.
  cp -r --no-preserve=ownership "$here/live/." /
  cal=/etc/calamares
  # The partition page works with a mouse only. nova-install asks instead, and novadisk does its work.
  chmod 755 /usr/local/bin/nova-install
  sed -i -e "/^ *- partition$/{x;s/^/x/;/^x$/{x;d};x;s/partition/novadisk/}" -e "s#^modules-search:.*#modules-search: [ local, /usr/local/lib/calamares/modules ]#" "$cal/settings.conf"
  [ "$(grep -cE "^ *- partition$" "$cal/settings.conf")" = 0 ]; [ "$(grep -cE "^ *- novadisk$" "$cal/settings.conf")" = 1 ]
  python3 -m py_compile /usr/local/lib/nova/nova_disks.py /usr/local/lib/calamares/modules/novadisk/main.py
  for c in sgdisk sfdisk partprobe wipefs mkfs.btrfs mkfs.vfat; do command -v $c >/dev/null || { echo "missing: $c"; exit 1; }; done
  sed -i -e 's/^- id: rmcdrom$/- id: nova_boot\n  module: shellprocess\n  config: shellprocess_nova_boot.conf\n&/' \
    -e 's/^\( *\)- shellprocess@rmcdrom$/\1- shellprocess@nova_boot\n&/' "$cal/settings.conf"
  [ "$(grep -c nova_boot "$cal/settings.conf")" = 3 ]
  brand=$cal/branding/kubuntu
  sed -i -E -e 's/^( *(productName|shortProductName|versionedName|shortVersionedName): *).*/\1Nova OS/' \
    -e 's#^( *(productUrl|supportUrl): *).*#\1https://github.com/GOONERS-LLC/nova-os#' \
    -e 's/SidebarBackground: .*/SidebarBackground:    "\#12121c"/; s/SidebarTextCurrent: .*/SidebarTextCurrent:   "\#b9a6ff"/' "$brand/branding.desc"
  for f in logo icon welcome; do cp "$splash/logo-large.png" "$brand/$f.png"; done
  rm -f "$brand"/0[1-9]-*.png
fi

# --- Tidy ----------------------------------------------------------------------------------
if [ "$mode" = image ]; then
  mv /root/cdrom.sources.nova "$cdrom"
else
  rm -f /usr/sbin/grub-install
  dpkg-divert --local --rename --remove /usr/sbin/grub-install
  test -x /usr/sbin/grub-install
  apt-get autoremove -y --purge
  update-initramfs -u -k all
fi
rm -f /usr/sbin/policy-rc.d
apt-get clean
rm -rf /var/lib/apt/lists/* /root/.cache
[ "$mode" = update ] || rm -rf /root/.local
[ -z "$(dpkg --audit)" ]
