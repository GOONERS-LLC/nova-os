#!/bin/bash
# Runs inside the Kubuntu 26.04 live root file system (chroot), from remaster.sh.
# Adds Linda (Nix), linda-keyd, Piper with Alan and the phrase cache, and Claude Desktop.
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
chmod 755 /usr/local/bin/nova-piper /usr/local/bin/nova-selftest /usr/local/bin/nova-install /usr/local/bin/orca
systemctl enable linda-keyd.service nova-selftest.service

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
