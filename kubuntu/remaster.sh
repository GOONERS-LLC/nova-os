#!/bin/bash
# Nova OS (Kubuntu): makes the official Kubuntu live ISO into Nova OS (apply.sh).
#   sudo NOVA_VERSION=20261218.1 kubuntu/remaster.sh <kubuntu.iso> <output.iso> <work-dir> <clipboard> <nova-settings>
# Needs xorriso, squashfs-tools and cpio. The kernel, GRUB and shim stay untouched, so Secure Boot still works.
set -euxo pipefail
iso=$(realpath "$1"); out=$(realpath -m "$2"); work=$(realpath -m "$3"); clipboard=$(realpath "$4"); settings=$(realpath "$5")
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$work"
root="$work/root"

xorriso -osirrox on -indev "$iso" \
  -extract /casper/filesystem.squashfs "$work/live.squashfs" -extract /md5sum.txt "$work/md5sum.txt" \
  -extract /casper/initrd "$work/initrd"
chmod u+w "$work"/{md5sum.txt,initrd}
comp=$(unsquashfs -s "$work/live.squashfs" | awk '/^Compression/{print $2}')
unsquashfs -q -n -d "$root" "$work/live.squashfs"
rm -f "$work/live.squashfs"
kernels=$(ls "$root/usr/lib/modules")

mount --bind /proc "$root/proc"; mount --bind /sys "$root/sys"
mount --bind /dev "$root/dev"; mount --bind /dev/pts "$root/dev/pts"
mount -t tmpfs tmpfs "$root/dev/shm"
# Name resolution in the chroot; Kubuntu's own resolv.conf (a link) goes back afterwards.
mv "$root/etc/resolv.conf" "$root/etc/resolv.conf.nova"
printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' > "$root/etc/resolv.conf"

bash "$here/payload.sh" "$root/tmp/nova" "$clipboard" "$settings"
chroot "$root" /usr/bin/env NOVA_VERSION="${NOVA_VERSION:?}" /bin/bash /tmp/nova/kubuntu/apply.sh image

bash "$here/live-start.sh" "$work" "$root"

rm -f "$root/etc/resolv.conf"
mv "$root/etc/resolv.conf.nova" "$root/etc/resolv.conf"
find "$root/tmp" -mindepth 1 -delete
umount "$root/dev/shm" "$root/dev/pts" "$root/dev" "$root/sys" "$root/proc"
# The installer copies /casper/vmlinuz, so the modules must still be the ones for that kernel.
[ "$kernels" = "$(ls "$root/usr/lib/modules")" ]
du -sh "$root"

mksquashfs "$root" "$work/live.squashfs" -comp "$comp" -b 1M -noappend -no-progress
rm -rf "$root"
ls -l "$work/live.squashfs"

# Kubuntu checks md5sum.txt at every live boot.
resum() {   # resum <path on the disc> <new file>
  local sum; sum=$(md5sum "$2" | cut -d" " -f1)
  grep -qE "  ?\*?\./$1\$" "$work/md5sum.txt"
  sed -i -E "s#^[0-9a-f]{32}(  ?\*?\./$1)\$#$sum\1#" "$work/md5sum.txt"
  grep "$sum" "$work/md5sum.txt"
}
resum casper/filesystem.squashfs "$work/live.squashfs"
resum casper/initrd "$work/initrd"
resum boot/grub/grub.cfg "$work/grub.cfg"

rm -f "$out"
xorriso -indev "$iso" -outdev "$out" \
  -compliance iso_9660_level=3 \
  -map "$work/live.squashfs" /casper/filesystem.squashfs \
  -map "$work/initrd" /casper/initrd -map "$work/grub.cfg" /boot/grub/grub.cfg -map "$work/grub-theme" /boot/grub/nova-os \
  -map "$work/md5sum.txt" /md5sum.txt \
  -boot_image any replay
rm -f "$work/live.squashfs"
xorriso -indev "$out" -report_el_torito plain -report_system_area plain
ls -l "$out"
