#!/bin/bash
# Nova OS (Fedora): adds Linda, Piper (Alan) and Claude Desktop to the official Fedora KDE live ISO.
#   sudo fedora/remaster.sh <fedora-kde.iso> <output.iso> <work-dir>
# Needs xorriso, isomd5sum and Docker (for Fedora's own erofs-utils). Runs on any Linux as root.
# Fedora's live root is an EROFS image (LiveOS/squashfs.img by name only), lzma level 6.
set -euxo pipefail
iso=$(realpath "$1"); out=$(realpath -m "$2"); work=$(realpath -m "$3")
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$work"
erofs() { docker run --rm --privileged -v "$work:$work" fedora:45 bash -c "dnf -q -y install erofs-utils >/dev/null && $*"; }

xorriso -osirrox on -indev "$iso" -extract /LiveOS/squashfs.img "$work/live.img"
erofs "dump.erofs '$work/live.img' | head -20; fsck.erofs --extract='$work/root' --xattrs '$work/live.img'"
rm "$work/live.img"
root="$work/root"
ls "$root"

mount --bind /proc "$root/proc"; mount --bind /sys "$root/sys"
mount --bind /dev "$root/dev"; mount --bind /dev/pts "$root/dev/pts"
mount -t tmpfs tmpfs "$root/dev/shm"
# Name resolution in the chroot; Fedora's own resolv.conf (a link) goes back afterwards.
mv "$root/etc/resolv.conf" "$root/etc/resolv.conf.nova" 2>/dev/null || true
printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' > "$root/etc/resolv.conf"

mkdir -p "$root/tmp/nova"
cp -r "$here/files" "$here/customize.sh" "$root/tmp/nova/"
chroot "$root" /bin/bash /tmp/nova/customize.sh

rm -f "$root/etc/resolv.conf"
mv "$root/etc/resolv.conf.nova" "$root/etc/resolv.conf" 2>/dev/null || true
rm -rf "$root/tmp/nova" "$root"/tmp/nix-* "$root"/tmp/*
umount "$root/dev/shm" "$root/dev/pts" "$root/dev" "$root/sys" "$root/proc"
du -sh "$root"

# Same compression as Fedora's; all cores when this erofs-utils has workers.
erofs "mkfs.erofs --workers=\$(nproc) -zlzma,level=6 -C1048576 '$work/live.img' '$root' || mkfs.erofs -zlzma,level=6 -C1048576 '$work/live.img' '$root'"
rm -rf "$root"
ls -l "$work/live.img"

rm -f "$out"
xorriso -indev "$iso" -outdev "$out" \
  -compliance iso_9660_level=3 \
  -map "$work/live.img" /LiveOS/squashfs.img \
  -boot_image any replay
rm -f "$work/live.img"
# The boot menu's "Test this media" checks this checksum; the old one would fail.
implantisomd5 --force "$out"
ls -l "$out"
