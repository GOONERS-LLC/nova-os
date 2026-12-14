#!/bin/bash
# Nova OS (Fedora): adds Linda, Piper (Alan) and Claude Desktop to the official Fedora KDE live ISO.
#   sudo fedora/remaster.sh <fedora-kde.iso> <output.iso> <work-dir>
# Needs squashfs-tools, xorriso, e2fsprogs and zerofree. Runs on any Linux as root.
set -euxo pipefail
iso=$(realpath "$1"); out=$(realpath -m "$2"); work=$(realpath -m "$3")
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$work"

xorriso -osirrox on -indev "$iso" -extract /LiveOS/squashfs.img "$work/squashfs.img"
unsquashfs -s "$work/squashfs.img"
unsquashfs -d "$work/sq" "$work/squashfs.img"
rm "$work/squashfs.img"

# kiwi live images keep an ext4 rootfs.img inside the squashfs; older ones put the root in it directly.
root="$work/sq"
img="$work/sq/LiveOS/rootfs.img"
if [ -f "$img" ]; then
  e2fsck -fy "$img" || true
  truncate -s +20G "$img"
  resize2fs "$img"
  root="$work/root"; mkdir -p "$root"
  mount -o loop "$img" "$root"
fi

mount --bind /proc "$root/proc"; mount --bind /sys "$root/sys"
mount --bind /dev "$root/dev"; mount --bind /dev/pts "$root/dev/pts"
mount -t tmpfs tmpfs "$root/dev/shm"
# Name resolution in the chroot; Fedora's own resolv.conf (a link) goes back afterwards.
mv "$root/etc/resolv.conf" "$root/etc/resolv.conf.nova" 2>/dev/null || true
cat /etc/resolv.conf > "$root/etc/resolv.conf"
grep -q '^nameserver 127' "$root/etc/resolv.conf" && printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' > "$root/etc/resolv.conf"

mkdir -p "$root/tmp/nova"
cp -r "$here/files" "$here/customize.sh" "$root/tmp/nova/"
chroot "$root" /bin/bash /tmp/nova/customize.sh

rm -f "$root/etc/resolv.conf"
mv "$root/etc/resolv.conf.nova" "$root/etc/resolv.conf" 2>/dev/null || true
rm -rf "$root/tmp/nova" "$root"/tmp/nix-*
umount "$root/dev/shm" "$root/dev/pts" "$root/dev" "$root/sys" "$root/proc"
df -h "$root"
if [ -f "$img" ]; then
  umount "$root"
  e2fsck -fy "$img" || true
  resize2fs -M "$img"
  zerofree "$img" || true
fi

# zstd: fast to pack and to read; Fedora's kernel reads it.
mksquashfs "$work/sq" "$work/squashfs.img" -comp zstd -Xcompression-level 15 -noappend -no-progress
rm -rf "$work/sq"

rm -f "$out"
xorriso -indev "$iso" -outdev "$out" \
  -compliance iso_9660_level=3 \
  -map "$work/squashfs.img" /LiveOS/squashfs.img \
  -boot_image any replay
rm -f "$work/squashfs.img"
ls -l "$out"
