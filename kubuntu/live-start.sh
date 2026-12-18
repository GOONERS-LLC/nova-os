#!/bin/bash
# What the stick shows before the desktop: the Nova OS menu and the Nova OS boot screen.
#   live-start.sh <work-dir with Kubuntu's initrd> <system folder after apply.sh>
# Changes <work>/initrd, writes <work>/grub.cfg and <work>/grub-theme (for /boot/grub/nova-os on the stick).
set -euxo pipefail
work=$(realpath "$1"); root=$(realpath "$2")

# A second archive behind the initrd adds the boot screen. Kubuntu's initrd has only the modules of its own
# screen, so the module that runs ours comes along; without it Plymouth shows Kubuntu's.
extra="$work/extra"; rm -rf "$extra"; mkdir -p "$extra/usr/share/plymouth/themes" "$extra/etc/plymouth"
cp -r "$root/usr/share/plymouth/themes/nova-os" "$extra/usr/share/plymouth/themes/"
printf '[Daemon]\nTheme=nova-os\n' > "$extra/etc/plymouth/plymouthd.conf"
module=$(cd "$root" && ls usr/lib/*/plymouth/script.so)
mkdir -p "$extra/$(dirname "$module")"; cp -L "$root/$module" "$extra/$module"
truncate -s %512 "$work/initrd"
( cd "$extra" && find "$module" usr/share/plymouth etc/plymouth -print0 | LC_ALL=C sort -z | cpio --null -o -H newc --owner 0:0 --quiet ) >> "$work/initrd"

rm -rf "$work/grub-theme"; cp -r "$root/usr/share/nova-os/grub" "$work/grub-theme"
ls "$work"/grub-theme/*.pf2
cat > "$work/grub.cfg" <<'G'
set default=0
set timeout=10
loadfont unicode
set menu_color_normal=white/black
set menu_color_highlight=black/light-gray
if [ -f /boot/grub/nova-os/theme.txt ]; then
  for f in /boot/grub/nova-os/*.pf2; do loadfont $f; done
  # Otherwise the terminal takes the last font, the huge one, and stays in text mode.
  set gfxterm_font="DejaVu Sans Regular 30"
  set gfxmode=1920x1200,1920x1080,auto
  set gfxpayload=keep
  insmod all_video
  insmod gfxterm
  insmod png
  insmod gfxmenu
  terminal_output gfxterm
  set theme=/boot/grub/nova-os/theme.txt
  export theme
fi
menuentry "Nova OS" --class nixos {
  set gfxpayload=keep
  linux /casper/vmlinuz --- quiet splash
  initrd /casper/initrd
}
menuentry "Safe graphics" --class oldversion {
  set gfxpayload=keep
  linux /casper/vmlinuz nomodeset --- quiet splash
  initrd /casper/initrd
}
grub_platform
if [ "$grub_platform" = "efi" ]; then
menuentry "PC settings" --class uefi {
  fwsetup
}
fi
G
