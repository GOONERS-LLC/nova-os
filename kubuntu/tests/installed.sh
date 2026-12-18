#!/bin/bash
# Runs as root on the installed test machine at every start, in place of nova-selftest, and plays the
# owner: signs in, updates, gets a broken update, and must end up in the version that worked.
. /usr/local/lib/nova/system.sh
out=/dev/ttyS0
say() { echo "NOVA: $*" > "$out"; }
keys() { echo "HOSTKEYS $*" > "$out"; }
p=$(cat /home/nova-test-phase 2>/dev/null || echo 0); v=$(version_of /); s=$(running_subvol)
fail() {
  say "BAD: $* (phase $p)"
  { tail -n 60 $STATE/update.log; systemctl --failed --no-legend --plain; journalctl -b --no-pager -p warning | tail -n 60; } > "$out" 2>/dev/null
  echo "NOVA-INSTALLED-FAIL" > "$out"; sync; sleep 1; systemctl poweroff; exit 1; }
must() { local what=$1; shift; if "$@" >/tmp/must.log 2>&1; then say "ok: $what"; else tail -n 5 /tmp/must.log > "$out"; fail "$what"; fi; }
until_ok() { local n=$1; shift; for _ in $(seq "$n"); do "$@" >/dev/null 2>&1 && return 0; sleep 1; done; return 1; }
is() { [ "$1" = "$2" ] || { echo "is '$1', wanted '$2'"; return 1; }; }
next() { echo "$1" > /home/nova-test-phase; sync; systemctl reboot; exit 0; }
say "phase $p: Nova OS $v in $s, pending=$(env_get nova_pending) tries=$(env_get nova_tries) rescued=$(env_get nova_rescued)"
desktop() { pgrep -u owner -x plasmashell; }
linda() { grep -q "NVDA initialized" /home/owner/.local/state/linda/nvda.log && pgrep -u owner -f 'share/linda/(source/)?linda\.py'; }
sign_in() {     # types the test password on the sign-in screen, as a person does
  until_ok 120 pgrep -f sddm-greeter || fail "the sign-in screen did not come"
  for _ in 1 2 3; do
    sleep 8; keys shift-t e a p o t minus shift-h a r b o u r minus 8 1 ret
    until_ok 60 desktop && return 0
  done
  fail "could not sign in"
}
settled() { [ "$(env_get nova_pending)" != 1 ] && [ "$(env_get nova_tries)" != 1 ]; }
works() {
  sign_in; say "ok: signed in"
  until_ok 240 linda; must "Linda runs" linda
  must "Linda has the keyboard" systemctl is-active linda-keyd
  must "the dock and the menu bar are made" until_ok 90 test -e /home/owner/.config/nova-os/desktop-made
}
mkdir -p /run/rel; mount -o ro LABEL=NOVAREL /run/rel || fail "no update disk"
update() { NOVA_RELEASE_DIR=/run/rel/$1 timeout 3000 nova-update > /tmp/update.txt 2>&1; local r=$?; sed 's/^/NOVA: update: /' /tmp/update.txt > "$out"; return $r; }
V1=20991231.1 V2=20991231.2
case $p in
0) must "the system is on Btrfs in @" is "$(findmnt -no FSTYPE /) $s" "btrfs @"
   must "the files are in @home" sh -c "findmnt -no OPTIONS /home | grep -q 'subvol=/@home'"
   must "swap is on its own" sh -c "swapon --show=NAME --noheadings | grep -v '^/swapfile'"
   must "it calls itself Nova OS" sh -c '. /etc/os-release; [ "$PRETTY_NAME" = "Nova OS" ]'
   must "the boot menu is on the EFI partition" grep -q 'menuentry "Nova OS"' /boot/efi/EFI/ubuntu/grub.cfg
   must "Windows is in the boot menu" grep -q 'menuentry "Windows"' /boot/efi/EFI/ubuntu/grub.cfg
   must "the boot menu has its pictures" test -s /boot/efi/EFI/nova/theme/background.png
   must "the Nova boot screen is chosen" sh -c "readlink -f /usr/share/plymouth/themes/default.plymouth | grep -q nova-os"
   must "no installer is left" sh -c '! command -v calamares'
   must "nothing starts Orca" sh -c '! dpkg -s orca 2>/dev/null | grep -q "^Status: install ok installed"'
   works
   must "Nova Settings is the settings app" is "$(readlink -f "$(command -v nova-settings)") $(command -v systemsettings)" "/usr/local/bin/nova-settings /usr/local/bin/systemsettings"
   must "this version is marked as working" until_ok 180 settled
   runuser -u owner -- sh -c 'echo "my work" > /home/owner/document'
   must "the update installs" update 1
   must "the running system is untouched" is "$(version_of /)" "$v"
   next 1 ;;
1) must "the update started" is "$v $s" "$V1 @"
   works
   must "the document is there" is "$(cat /home/owner/document)" "my work"
   must "it is marked as working" until_ok 180 settled
   must "the boot menu offers the version before" sh -c '. /usr/local/lib/nova/system.sh; mount_top; test -e $TOP/@nova-good/boot/vmlinuz; r=$?; umount_top; exit $r'
   must "no service fails" sh -c 'f=$(systemctl --failed --no-legend --plain); echo "$f"; [ -z "$f" ]'
   must "a version whose Linda is broken installs" update 2
   next 2 ;;
2|3) must "the broken version started" is "$v $s" "$V2 @"
   sign_in; sleep 60
   must "it is not marked as working" is "$(env_get nova_pending)" 1
   next $((p + 1)) ;;
4) must "the third start is the version that worked" is "$v $s" "$V1 @nova-good"
   works
   must "it repairs itself" until_ok 240 test -e /run/nova-os-rescued
   must "the document is there" is "$(cat /home/owner/document)" "my work"
   next 5 ;;
5) must "the version that worked is the system again" is "$v $s" "$V1 @"
   works
   echo "NOVA-INSTALLED-PASS" > "$out"; sync; sleep 1; systemctl poweroff ;;
esac
