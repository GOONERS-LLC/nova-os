#!/bin/bash
# Pictures of the stick's menu and boot screen, without remaking the system (see nova-start.yml).
#   sudo start-screens.sh <kubuntu.iso> <out.iso>
set -euxo pipefail
iso=$(realpath "$1"); out=$(realpath -m "$2"); repo=$(realpath "$(dirname "$0")/../.."); w=$(mktemp -d); r=$w/root
xorriso -osirrox on -indev "$iso" -extract /casper/initrd "$w/initrd"; chmod u+w "$w/initrd"
mkdir -p "$r/usr/share/plymouth/themes/nova-os" "$r/usr/share/nova-os"
cp "$repo"/nixos/files/plymouth/nova-os/* "$r/usr/share/plymouth/themes/nova-os/"
sed -i 's#@out@/share#/usr/share#' "$r/usr/share/plymouth/themes/nova-os/nova-os.plymouth"
docker run --rm -v "$w:/w" ubuntu:26.04 sh -c 'cd /tmp && apt-get update -qq && apt-get download -qq plymouth && dpkg-deb -x plymouth_*.deb p && cp -r --parents $(cd p && find . -name script.so | sed "s#^#p/#") /w/'
cp -r "$w/p/." "$r/"
cp -r "$repo/nixos/files/grub/nova-os" "$r/usr/share/nova-os/grub"
eval "$(grep -E '^(ranges|fonts)=' "$repo/kubuntu/apply.sh")"; menu=$r/usr/share/nova-os/grub
eval "$(grep '^grub-mkfont' "$repo/kubuntu/apply.sh")"
bash "$repo/kubuntu/live-start.sh" "$w" "$r"
grub-script-check "$w/grub.cfg"
xorriso -indev "$iso" -outdev "$out" -compliance iso_9660_level=3 -map "$w/initrd" /casper/initrd \
  -map "$w/grub.cfg" /boot/grub/grub.cfg -map "$w/grub-theme" /boot/grub/nova-os -boot_image any replay
# The same stick, but its menu says what each step of the theme does.
{ echo 'set pager=0'; echo 'echo "root=$root prefix=$prefix cfg=$config_file lockdown=$lockdown shim=$shim_lock"'; echo 'ls /boot/grub/nova-os/'
  sed -n '/^set default/,/^menuentry/p' "$w/grub.cfg" | sed '$d' | while IFS= read -r line; do
    case "$line" in '  insmod'*|'  terminal_output'*|'  set theme'*|loadfont*|'  for f'*) echo "echo 'step: $(echo "$line" | tr -d "'\"")'"; echo "$line"; echo 'echo "  result $?"' ;; *) echo "$line" ;; esac
  done
  echo 'echo "theme=$theme gfxmode=$gfxmode"'; echo 'videoinfo'; echo 'sleep 60'; } > "$w/debug.cfg"
cat "$w/debug.cfg"; grub-script-check "$w/debug.cfg"
xorriso -indev "$out" -outdev "${out%.iso}-debug.iso" -compliance iso_9660_level=3 -map "$w/debug.cfg" /boot/grub/grub.cfg -boot_image any replay
