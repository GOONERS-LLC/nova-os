#!/bin/bash
# Runs inside the Fedora KDE 45 live root file system (chroot), from remaster.sh.
# Adds Linda (Nix), linda-keyd, Piper with Alan and the phrase cache, and Claude Desktop.
set -euxo pipefail
export LANG=C.UTF-8

# Nova files: scripts, services, speech module, Linda settings, autostart.
cp -r --no-preserve=ownership /tmp/nova/files/. /
chmod 755 /usr/local/bin/nova-piper /usr/local/bin/nova-selftest

# --- Packages ------------------------------------------------------------------------------
dnf -y install nix speech-dispatcher speech-dispatcher-utils speech-dispatcher-espeak-ng \
  pipewire-utils alsa-utils binutils zstd uv
dnf -y install --no-gpgchecks https://github.com/Mudb0y/linda/releases/download/linda-keyd/linda-keyd.x86_64.rpm || \
  dnf -y install --nogpgcheck https://github.com/Mudb0y/linda/releases/download/linda-keyd/linda-keyd.x86_64.rpm
# The package skips its SELinux rule when SELinux is off, as in this build. Without the rule systemd
# may not open /dev/uinput for linda-keyd, so Linda gets no keys. -n: store it, the next boot loads it.
semodule -n -i /usr/share/selinux/packages/linda-keyd.cil
semodule -l | grep -x linda-keyd
systemctl enable linda-keyd.service
systemctl enable nova-selftest.service
# Orca would talk over Linda.
rpm -e --nodeps orca 2>/dev/null || true

# --- Linda (Nix flake) ---------------------------------------------------------------------
mkdir -p /etc/nix
grep -q '^experimental-features' /etc/nix/nix.conf 2>/dev/null || \
  echo 'experimental-features = nix-command flakes' >> /etc/nix/nix.conf
nix --option sandbox false --option build-users-group '' --option max-jobs auto --option cores 0 \
  profile install --profile /nix/var/nix/profiles/linda --impure --expr '
    # Tests off: linda-keyd'"'"'s own tests need a real kernel keyboard queue, which a chroot lacks,
    # and skipping them makes the build quicker.
    let p = (builtins.getFlake "github:Mudb0y/linda").packages.x86_64-linux;
        noTests = d: d.overrideAttrs (_: { doCheck = false; doInstallCheck = false; });
    in noTests (p.default.override { libraries = noTests p.linda-libraries; })'
ln -sf /nix/var/nix/profiles/linda/bin/linda /usr/local/bin/linda
nix --option build-users-group '' store gc || true
systemctl enable nix-daemon.service || true

# --- Piper with Alan -----------------------------------------------------------------------
# uv brings its own Python 3.12, so onnxruntime has wheels whatever Fedora's Python is.
export UV_PYTHON_INSTALL_DIR=/opt/piper-python UV_CACHE_DIR=/tmp/uv-cache UV_PYTHON_DOWNLOADS=automatic
uv python install 3.12
uv venv --python 3.12 --managed-python /opt/piper
uv pip install --python /opt/piper/bin/python piper-tts pathvalidate
mkdir -p /opt/piper/voices
base=https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_GB/alan/medium
curl -fL --retry 5 -o /opt/piper/voices/en_GB-alan-medium.onnx "$base/en_GB-alan-medium.onnx"
curl -fL --retry 5 -o /opt/piper/voices/en_GB-alan-medium.onnx.json "$base/en_GB-alan-medium.onnx.json"
echo "Alan says hello" | /opt/piper/bin/piper -m en_GB-alan-medium --data-dir /opt/piper/voices --output-raw | wc -c
rm -rf /tmp/uv-cache
mkdir -p /etc/systemd/user/default.target.wants
ln -sf /etc/systemd/user/nova-piper.service /etc/systemd/user/default.target.wants/nova-piper.service

# Speech Dispatcher: Alan by default, eSpeak NG as the fallback.
conf=/etc/speech-dispatcher/speechd.conf
sed -i -E 's/^[[:space:]]*(DefaultModule|AddModule)[[:space:]].*$/# &/' "$conf"
cat >> "$conf" <<'EOF'

# Nova OS: Alan (Piper) first, eSpeak NG as the fallback.
AddModule "piper" "sd_generic" "piper.conf"
AddModule "espeak-ng" "sd_espeak-ng" "espeak-ng.conf"
DefaultModule piper
EOF

# --- Claude Desktop (Anthropic's Linux build, from their apt repository) -------------------
apt=https://downloads.claude.ai/claude-desktop/apt/stable
deb=$(curl -fsSL "$apt/dists/stable/main/binary-amd64/Packages" | awk '/^Filename:/{f=$2} END{print f}')
mkdir -p /tmp/claude && cd /tmp/claude
curl -fL --retry 5 -o claude.deb "$apt/$deb"
ar x claude.deb
tar -xf data.tar.* -C /
cd / && rm -rf /tmp/claude
[ -f /usr/lib/claude-desktop/chrome-sandbox ] && chown root:root /usr/lib/claude-desktop/chrome-sandbox && chmod 4755 /usr/lib/claude-desktop/chrome-sandbox
# Chromium apps expose nothing to screen readers without this flag.
for f in /usr/share/applications/com.anthropic.Claude*.desktop; do
  [ -f "$f" ] && sed -i -E 's#^Exec=([^ ]*claude-desktop)#Exec=\1 --force-renderer-accessibility#' "$f"
done
command -v claude-desktop

# --- Tidy and relabel ----------------------------------------------------------------------
# First boot runs systemctl preset-all, which dropped our units and default.target.
mkdir -p /usr/lib/systemd/system-preset
printf 'enable linda-keyd.service\nenable nix-daemon.service\nenable nix-daemon.socket\nenable nova-selftest.service\n' \
  > /usr/lib/systemd/system-preset/10-nova.preset
systemctl set-default graphical.target
ls -l /etc/machine-id || true
: > /etc/machine-id
dnf clean all
rm -rf /var/cache/dnf/* /root/.cache
setfiles -F -e /proc -e /sys -e /dev -e /tmp /etc/selinux/targeted/contexts/files/file_contexts / || \
  echo "setfiles failed"
