#!/bin/bash
# A disk like the laptop's: Windows' EFI partition, its own and one with files, then a blank partition.
#   sudo install-disk.sh <disk.img>
set -euxo pipefail
img=$(realpath -m "$1"); m=$(mktemp -d)
truncate -s 64G "$img"
sgdisk -n1:0:+300M -t1:ef00 -c1:"EFI system partition" -n2:0:+16M -t2:0c01 -c2:"Microsoft reserved partition" \
  -n3:0:+4G -t3:0700 -c3:"Basic data partition" -n4:0:0 -t4:0700 -c4:"Blank" "$img"
loop=$(losetup -Pf --show "$img"); trap 'umount "$m" 2>/dev/null || true; losetup -d "$loop"' EXIT
udevadm settle
mkfs.vfat -F32 "${loop}p1" >/dev/null
mkfs.ntfs -Q -L Windows "${loop}p3" >/dev/null
mount "${loop}p1" "$m"; mkdir -p "$m/EFI/Microsoft/Boot"; echo "stands in for Windows" > "$m/EFI/Microsoft/Boot/bootmgfw.efi"; umount "$m"
mount -t ntfs-3g "${loop}p3" "$m"; echo "a file of the owner" > "$m/document.txt"; umount "$m"
