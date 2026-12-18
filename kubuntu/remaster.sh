#!/bin/bash
# Nova OS (Kubuntu): adds Linda, Piper (Alan) and Claude Desktop to the official Kubuntu live ISO.
#   sudo kubuntu/remaster.sh <kubuntu.iso> <output.iso> <work-dir>
# Needs xorriso and squashfs-tools. The kernel, GRUB and shim stay untouched, so Secure Boot still works.
set -euxo pipefail
iso=$(realpath "$1"); out=$(realpath -m "$2"); work=$(realpath -m "$3")
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$work"
root="$work/root"

xorriso -osirrox on -indev "$iso" \
  -extract /casper/filesystem.squashfs "$work/live.squashfs" -extract /md5sum.txt "$work/md5sum.txt"
chmod u+w "$work/md5sum.txt"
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

mkdir -p "$root/tmp/nova"
cp -r "$here/files" "$here/customize.sh" "$root/tmp/nova/"
# The small Nova OS scripts, sounds and wallpaper that KDE uses as they are (listed in customize.sh).
mkdir -p "$root/tmp/nova/nixos"
cp -r "$here/../nixos/scripts" "$here/../nixos/files" "$root/tmp/nova/nixos/"
mkdir -p "$root/tmp/nova/nixos/apps"
cp -r "$here/../nixos/apps/nova-audio" "$here/../nixos/apps/clipboard-history" "$root/tmp/nova/nixos/apps/"
# Clipboard History, built by .github/workflows/nova-clipboard.yml.
cp -r "$here/../clipboard" "$root/tmp/nova/"
chroot "$root" /bin/bash /tmp/nova/customize.sh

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
sum=$(md5sum "$work/live.squashfs" | cut -d' ' -f1)
grep -q 'casper/filesystem\.squashfs$' "$work/md5sum.txt"
sed -i -E "s#^[0-9a-f]{32}(  ?\*?\./casper/filesystem\.squashfs)\$#$sum\1#" "$work/md5sum.txt"
grep "$sum" "$work/md5sum.txt"

rm -f "$out"
xorriso -indev "$iso" -outdev "$out" \
  -compliance iso_9660_level=3 \
  -map "$work/live.squashfs" /casper/filesystem.squashfs \
  -map "$work/md5sum.txt" /md5sum.txt \
  -boot_image any replay
rm -f "$work/live.squashfs"
xorriso -indev "$out" -report_el_torito plain -report_system_area plain
ls -l "$out"
